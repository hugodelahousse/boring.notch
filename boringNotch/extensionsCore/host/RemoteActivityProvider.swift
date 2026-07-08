//
//  RemoteActivityProvider.swift
//  boringNotch
//
//  Bridges an extension's presented activity into the live-activity arbiter.
//  Content renders declaratively (host-side text/symbols from the request) or
//  as remote scenes framed to the declared widths.
//

import BoringNotchKit
import ExtensionFoundation
import SwiftUI

@MainActor
final class RemoteActivityProvider: NotchLiveActivityProvider, ObservableObject {
    let id: String
    let surface: NotchActivitySurface = .inlineChin

    /// Published so slot views observing this provider re-render on updates
    /// even when SwiftUI skips re-evaluating ancestor views (the provider
    /// reference itself never changes, so parent diffing can't see updates).
    @Published private(set) var request: NotchActivityRequest
    fileprivate let identity: AppExtensionIdentity
    private var expiryTask: Task<Void, Never>?
    private let onExpire: (String) -> Void
    @Published private(set) var isPresented = true

    init(
        id: String,
        identity: AppExtensionIdentity,
        request: NotchActivityRequest,
        onExpire: @escaping (String) -> Void
    ) {
        self.id = id
        self.identity = identity
        self.request = request
        self.onExpire = onExpire
        scheduleExpiry()
    }

    /// Extension priorities are clamped to at most `.notification` so remote
    /// content can never preempt OSD feedback.
    var priority: NotchActivityPriority {
        switch request.priority {
        case .fallback: return .fallback
        case .ambient: return .ambient
        case .notification: return .notification
        }
    }

    /// Re-post: replace payload and restart the expiry clock. Animated like
    /// the coordinator's original sneak-peek toggles.
    func update(request: NotchActivityRequest) {
        withAnimation(.smooth) {
            self.request = request
            isPresented = true
            NotchActivityArbiter.shared.remoteActivitiesChanged()
        }
        scheduleExpiry()
    }

    func withdraw() {
        expiryTask?.cancel()
        withAnimation(.smooth) {
            isPresented = false
            NotchActivityArbiter.shared.remoteActivitiesChanged()
        }
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard let durationMs = request.durationMs else { return }
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(durationMs))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.smooth) {
                self.isPresented = false
                NotchActivityArbiter.shared.remoteActivitiesChanged()
            }
            self.onExpire(self.id)
        }
    }

    // MARK: - NotchLiveActivityProvider

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        isPresented && ctx.vm.notchState == .closed && !ctx.vm.hideOnClosed
    }

    /// Chin width can only be derived for remote scenes with declared widths;
    /// intrinsic declarative content falls back to the standard chin (same as
    /// the inline OSD does).
    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? {
        guard let leftWidth = request.leftWidth, let rightWidth = request.rightWidth else {
            return nil
        }
        return ctx.vm.closedNotchSize.width + leftWidth + rightWidth + 2 * liveActivityEdgeMargin
    }

    /// Same straddle width as the music live activity, so slot content clears
    /// the hardware notch by the standard edge margin instead of sitting flush
    /// against (and clipped by) it.
    func centerContent(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(
            Rectangle()
                .fill(.black)
                .frame(width: ctx.vm.closedNotchSize.width - 4 + 2 * liveActivityEdgeMargin)
        )
    }

    func leftContent(_ ctx: NotchRenderContext) -> AnyView {
        AnyView(RemoteSlotView(provider: self, side: .left, ctx: ctx))
    }

    func rightContent(_ ctx: NotchRenderContext) -> AnyView {
        AnyView(RemoteSlotView(provider: self, side: .right, ctx: ctx))
    }

    func slotSpacing(_ ctx: NotchRenderContext) -> CGFloat? { 0 }
}

/// One side of a remote activity. Observes the provider directly so request
/// updates re-render regardless of ancestor view diffing. The window is
/// centered on the hardware notch and the slot row centers within it, so the
/// straddle only stays over the notch when both sides occupy equal width —
/// each side reserves the larger of the two intrinsic widths (a hidden twin
/// of the opposite content) with its own content centered in that space.
private struct RemoteSlotView: View {
    @ObservedObject var provider: RemoteActivityProvider
    let side: Side
    let ctx: NotchRenderContext

    enum Side { case left, right }

    var body: some View {
        ZStack {
            balancer(opposite: side == .left ? .right : .left)
            slotContent(side: side)
        }
    }

    /// Reserves the opposite side's width so both slots match (keeping the
    /// straddle centered over the notch). Declarative content balances with a
    /// hidden twin; remote scenes must NOT be instantiated twice, so their
    /// declared width is reserved with a clear spacer instead.
    @ViewBuilder
    private func balancer(opposite: Side) -> some View {
        if isDeclarative(side: opposite) {
            slotContent(side: opposite).hidden()
        } else {
            let request = provider.request
            let width = opposite == .left ? request.leftWidth : request.rightWidth
            Color.clear.frame(width: width ?? 30, height: 1)
        }
    }

    private func isDeclarative(side: Side) -> Bool {
        let request = provider.request
        let text = side == .left ? request.leftText : request.rightText
        let symbol = side == .left ? request.leftSymbol : request.rightSymbol
        let timerEnd = side == .right ? request.timerEndDate : nil
        return request.prefersDeclarativeRendering || text != nil || symbol != nil || timerEnd != nil
    }

    @ViewBuilder
    private func slotContent(side: Side) -> some View {
        let request = provider.request
        let height = max(0, ctx.displayClosedNotchHeight - 8)
        let text = side == .left ? request.leftText : request.rightText
        let symbol = side == .left ? request.leftSymbol : request.rightSymbol
        let declaredWidth = side == .left ? request.leftWidth : request.rightWidth
        let timerEnd = side == .right ? request.timerEndDate : nil

        if request.prefersDeclarativeRendering || text != nil || symbol != nil || timerEnd != nil {
            // Declarative content: intrinsic width, exactly the space it needs.
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(.white)
                }
                if let timerEnd {
                    // Host-rendered live countdown: ticks without any XPC.
                    // A range with a past end date traps, so clamp: re-renders
                    // can race the activity's expiry withdrawal.
                    let end = Date(timeIntervalSince1970: timerEnd)
                    Group {
                        if end > Date.now {
                            Text(timerInterval: Date.now...end, countsDown: true)
                        } else {
                            Text("0:00")
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(.white)
                } else if let text {
                    Text(text)
                        .font(.caption)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                }
            }
            .fixedSize()
            .frame(height: height)
        } else {
            // Remote scene: host cannot measure remote content, so the
            // extension-declared width applies (default keeps it modest).
            RemoteSceneView(
                identity: provider.identity,
                sceneID: side == .left
                    ? NotchExtensionScenes.activityLeft
                    : NotchExtensionScenes.activityRight
            )
            .frame(width: declaredWidth ?? 30, height: height)
        }
    }
}

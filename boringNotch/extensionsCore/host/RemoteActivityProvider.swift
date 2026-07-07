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
final class RemoteActivityProvider: NotchLiveActivityProvider {
    let id: String
    let surface: NotchActivitySurface = .inlineChin

    private(set) var request: NotchActivityRequest
    private let identity: AppExtensionIdentity
    private var expiryTask: Task<Void, Never>?
    private let onExpire: (String) -> Void
    private(set) var isPresented = true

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

    /// The window is centered on the hardware notch and the slot row centers
    /// within it, so the straddle only stays over the notch when both sides
    /// occupy equal width. Each side therefore reserves the larger of the two
    /// intrinsic widths (a hidden twin of the opposite content), with its own
    /// content hugging the notch edge.
    func leftContent(_ ctx: NotchRenderContext) -> AnyView {
        AnyView(
            ZStack {
                slotContent(side: .right, ctx: ctx).hidden()
                slotContent(side: .left, ctx: ctx)
            }
        )
    }

    func rightContent(_ ctx: NotchRenderContext) -> AnyView {
        AnyView(
            ZStack {
                slotContent(side: .left, ctx: ctx).hidden()
                slotContent(side: .right, ctx: ctx)
            }
        )
    }

    func slotSpacing(_ ctx: NotchRenderContext) -> CGFloat? { 0 }

    private enum Side { case left, right }

    @ViewBuilder
    private func slotContent(side: Side, ctx: NotchRenderContext) -> some View {
        let height = max(0, ctx.displayClosedNotchHeight - 8)
        let text = side == .left ? request.leftText : request.rightText
        let symbol = side == .left ? request.leftSymbol : request.rightSymbol
        let declaredWidth = side == .left ? request.leftWidth : request.rightWidth

        if request.prefersDeclarativeRendering || text != nil || symbol != nil {
            // Declarative content: intrinsic width, exactly the space it needs.
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(.white)
                }
                if let text {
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
                identity: identity,
                sceneID: side == .left
                    ? NotchExtensionScenes.activityLeft
                    : NotchExtensionScenes.activityRight
            )
            .frame(width: declaredWidth ?? 30, height: height)
        }
    }
}

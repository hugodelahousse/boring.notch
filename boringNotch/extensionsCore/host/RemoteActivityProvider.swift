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

    /// Re-post: replace payload and restart the expiry clock.
    func update(request: NotchActivityRequest) {
        self.request = request
        isPresented = true
        scheduleExpiry()
    }

    func withdraw() {
        isPresented = false
        expiryTask?.cancel()
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard let durationMs = request.durationMs else { return }
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(durationMs))
            guard !Task.isCancelled, let self else { return }
            self.isPresented = false
            self.onExpire(self.id)
        }
    }

    // MARK: - NotchLiveActivityProvider

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        isPresented && ctx.vm.notchState == .closed && !ctx.vm.hideOnClosed
    }

    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? {
        ctx.vm.closedNotchSize.width + request.leftWidth + request.rightWidth
            + 2 * liveActivityEdgeMargin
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
        slotContent(
            width: request.leftWidth,
            text: request.leftText,
            symbol: request.leftSymbol,
            sceneID: NotchExtensionScenes.activityLeft,
            ctx: ctx
        )
    }

    func rightContent(_ ctx: NotchRenderContext) -> AnyView {
        slotContent(
            width: request.rightWidth,
            text: request.rightText,
            symbol: request.rightSymbol,
            sceneID: NotchExtensionScenes.activityRight,
            ctx: ctx
        )
    }

    func slotSpacing(_ ctx: NotchRenderContext) -> CGFloat? { 0 }

    private func slotContent(
        width: Double, text: String?, symbol: String?, sceneID: String, ctx: NotchRenderContext
    ) -> AnyView {
        let height = max(0, ctx.displayClosedNotchHeight - 8)
        if request.prefersDeclarativeRendering || text != nil || symbol != nil {
            return AnyView(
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
                .frame(width: width, height: height)
            )
        }
        return AnyView(
            RemoteSceneView(identity: identity, sceneID: sceneID)
                .frame(width: width, height: height)
        )
    }
}

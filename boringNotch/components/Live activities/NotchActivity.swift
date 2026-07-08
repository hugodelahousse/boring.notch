//
//  NotchActivity.swift
//  boringNotch
//
//  Core types for the closed-notch live-activity system: a provider supplies
//  eligibility, priority, and slot views; the arbiter picks who is displayed.
//

import SwiftUI

/// Priority bands for closed-notch occupants. Higher wins; ties break by recency.
/// OSD sits above notifications so volume/brightness feedback is never hidden
/// behind a battery banner.
enum NotchActivityPriority: Int, Comparable {
    case fallback = -50      // idle face
    case ambient = 0         // music playback
    case notification = 50   // battery status, track-change peek
    case osd = 75            // volume / brightness / backlight / mic
    case critical = 100      // reserved

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The two closed-notch render surfaces: content in the chin row straddling the
/// hardware notch, and content rendered below the notch shape.
enum NotchActivitySurface {
    case inlineChin
    case belowNotch
}

/// Everything a provider needs to evaluate eligibility and build its views for
/// one specific notch window. Selection uses the model/coordinator fields;
/// interaction bindings are only consumed by content builders (the debug bridge
/// evaluates selection without them).
@MainActor
struct NotchRenderContext {
    let vm: BoringViewModel
    let coordinator: BoringViewCoordinator
    let displayClosedNotchHeight: CGFloat
    let cornerRadiusScaleFactor: CGFloat?
    var albumArtNamespace: Namespace.ID?
    var isHovering: Binding<Bool> = .constant(false)
    var gestureProgress: Binding<CGFloat> = .constant(0)
}

/// A closed-notch occupant. Providers wrap the state that drives them (managers,
/// coordinator sneak peeks) and expose either slot views composed by the shared
/// host (left / center straddle / right) or a self-contained full view.
@MainActor
protocol NotchLiveActivityProvider: AnyObject {
    var id: String { get }
    var priority: NotchActivityPriority { get }
    var surface: NotchActivitySurface { get }

    /// Full eligibility for this window right now (state, Defaults, notch state,
    /// per-screen and hideOnClosed checks included).
    func isActive(_ ctx: NotchRenderContext) -> Bool

    /// Chin width required while this occupant is displayed; nil = standard width.
    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat?

    /// Slot views. Providers using the composed layout return left/center/right;
    /// `center` nil means the host draws the plain black straddle rectangle.
    func leftContent(_ ctx: NotchRenderContext) -> AnyView
    func centerContent(_ ctx: NotchRenderContext) -> AnyView?
    func rightContent(_ ctx: NotchRenderContext) -> AnyView

    /// Spacing of the composed HStack; nil = SwiftUI default (some legacy layouts
    /// rely on the default 8pt spacing).
    func slotSpacing(_ ctx: NotchRenderContext) -> CGFloat?

    /// Self-contained view bypassing slot composition (used by OSD views that
    /// manage their own layout and transitions). Non-nil wins over slots.
    func fullView(_ ctx: NotchRenderContext) -> AnyView?
}

extension NotchLiveActivityProvider {
    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? { nil }
    func leftContent(_ ctx: NotchRenderContext) -> AnyView { AnyView(EmptyView()) }
    func centerContent(_ ctx: NotchRenderContext) -> AnyView? { nil }
    func rightContent(_ ctx: NotchRenderContext) -> AnyView { AnyView(EmptyView()) }
    func slotSpacing(_ ctx: NotchRenderContext) -> CGFloat? { 0 }
    func fullView(_ ctx: NotchRenderContext) -> AnyView? { nil }
}

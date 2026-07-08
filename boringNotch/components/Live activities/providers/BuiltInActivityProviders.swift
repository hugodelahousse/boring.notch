//
//  BuiltInActivityProviders.swift
//  boringNotch
//
//  First-party closed-notch occupants expressed as live-activity providers.
//  Each provider owns exactly the eligibility predicate its old NotchLayout
//  branch had; display order now comes from priority + recency instead of
//  if/else position. One deliberate change: OSD outranks the battery
//  notification (previously battery won by branch order).
//

import Defaults
import SwiftUI

@MainActor
enum BuiltInActivityProviders {
    static func registerAll() {
        let arbiter = NotchActivityArbiter.shared
        arbiter.register(BatteryActivityProvider())
        arbiter.register(InlineOSDActivityProvider())
        arbiter.register(StandardOSDActivityProvider())
        arbiter.register(MusicActivityProvider())
        arbiter.register(TrackChangePeekProvider())
        arbiter.register(FaceActivityProvider())
    }
}

/// Battery/power notification (transient, driven by the coordinator's global
/// expanding view, which owns its auto-hide timing).
final class BatteryActivityProvider: NotchLiveActivityProvider {
    let id = "battery.status"
    let priority: NotchActivityPriority = .notification
    let surface: NotchActivitySurface = .inlineChin

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        ctx.coordinator.expandingView.type == .battery
            && ctx.coordinator.expandingView.show
            && ctx.vm.notchState == .closed
            && Defaults[.showPowerStatusNotifications]
    }

    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? { 640 }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(BatteryActivityView(ctx: ctx))
    }
}

/// Volume/brightness/backlight/mic OSD rendered inside the chin row.
final class InlineOSDActivityProvider: NotchLiveActivityProvider {
    let id = "osd.inline"
    let priority: NotchActivityPriority = .osd
    let surface: NotchActivitySurface = .inlineChin

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        let peek = ctx.coordinator.sneakPeekState(for: ctx.vm.screenUUID)
        return ctx.coordinator.shouldShowSneakPeek(on: ctx.vm.screenUUID)
            && Defaults[.inlineOSD]
            && peek.type != .music
            && peek.type != .battery
            && ctx.vm.notchState == .closed
    }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        // Observe the coordinator in a leaf view: subsequent OSD value changes
        // don't alter ClosedNotchActivityHostView's inputs, so it gets diffed
        // out and this fullView isn't re-invoked — the display would freeze on
        // the first value. An observing leaf re-renders on every sneakPeekStates
        // change regardless of ancestor diffing (same pattern as RemoteSlotView).
        AnyView(InlineOSDSlot(ctx: ctx))
    }
}

/// Volume/brightness/backlight/mic OSD rendered below the notch (standard style).
final class StandardOSDActivityProvider: NotchLiveActivityProvider {
    let id = "osd.standard"
    let priority: NotchActivityPriority = .osd
    let surface: NotchActivitySurface = .belowNotch

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        let peek = ctx.coordinator.sneakPeekState(for: ctx.vm.screenUUID)
        return ctx.coordinator.shouldShowSneakPeek(on: ctx.vm.screenUUID)
            && peek.type != .music
            && peek.type != .battery
            && !Defaults[.inlineOSD]
            && ctx.vm.notchState == .closed
    }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(StandardOSDSlot(ctx: ctx))
    }
}

// MARK: - Observing OSD slots
//
// The OSD value lives in BoringViewCoordinator.sneakPeekStates (@Published), but
// ClosedNotchActivityHostView doesn't observe it and its inputs don't change
// between value updates, so SwiftUI diffs it out and the provider's fullView is
// not re-invoked after the first post. These leaves @ObservedObject the
// coordinator so they re-render on every value change regardless of ancestor
// diffing (mirrors RemoteSlotView, the fix for the remote-activity freeze).

private struct InlineOSDSlot: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    let ctx: NotchRenderContext

    var body: some View {
        let binding = coordinator.binding(for: ctx.vm.screenUUID)
        InlineOSD(
            type: binding.type,
            value: binding.value,
            icon: binding.icon,
            accent: binding.accent,
            hoverAnimation: ctx.isHovering,
            gestureProgress: ctx.gestureProgress
        )
        .transition(.opacity)
    }
}

private struct StandardOSDSlot: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    let ctx: NotchRenderContext

    var body: some View {
        let screenUUID = ctx.vm.screenUUID
        let binding = coordinator.binding(for: screenUUID)
        SystemEventIndicatorModifier(
            eventType: binding.type,
            value: binding.value,
            icon: binding.icon,
            accent: binding.accent,
            sendEventBack: { newVal in
                switch coordinator.sneakPeekState(for: screenUUID).type {
                case .volume:
                    VolumeManager.shared.setAbsolute(Float32(newVal))
                case .brightness:
                    BrightnessManager.shared.setAbsolute(value: Float32(newVal))
                default:
                    break
                }
            }
        )
        .padding(.bottom, 10)
        .padding(.leading, 4)
        .padding(.trailing, 8)
    }
}

/// Persistent music live activity (album art + spectrum straddling the notch).
final class MusicActivityProvider: NotchLiveActivityProvider {
    let id = "media.playback"
    let priority: NotchActivityPriority = .ambient
    let surface: NotchActivitySurface = .inlineChin

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        let musicManager = MusicManager.shared
        return ctx.vm.notchState == .closed
            && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && ctx.coordinator.musicLiveActivityEnabled
            && !ctx.vm.hideOnClosed
    }

    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? {
        ctx.vm.closedNotchSize.width
            + (2 * max(0, ctx.displayClosedNotchHeight - 12) + 20 + 2 * liveActivityEdgeMargin + 2)
    }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(MusicActivityView(ctx: ctx).frame(alignment: .center))
    }
}

/// Transient below-notch marquee on track change (standard sneak-peek style).
final class TrackChangePeekProvider: NotchLiveActivityProvider {
    let id = "media.trackChange"
    let priority: NotchActivityPriority = .notification
    let surface: NotchActivitySurface = .belowNotch

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        ctx.coordinator.shouldShowSneakPeek(on: ctx.vm.screenUUID)
            && ctx.coordinator.sneakPeekState(for: ctx.vm.screenUUID).type == .music
            && ctx.vm.notchState == .closed
            && !ctx.vm.hideOnClosed
            && Defaults[.sneakPeekStyles] == .standard
    }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(TrackChangePeekView())
    }
}

/// Idle "not human face" fallback: surfaces automatically whenever every
/// higher-priority activity is inactive.
final class FaceActivityProvider: NotchLiveActivityProvider {
    let id = "face.idle"
    let priority: NotchActivityPriority = .fallback
    let surface: NotchActivitySurface = .inlineChin

    func isActive(_ ctx: NotchRenderContext) -> Bool {
        let musicManager = MusicManager.shared
        return !ctx.coordinator.expandingView.show
            && ctx.vm.notchState == .closed
            && (!musicManager.isPlaying && musicManager.isPlayerIdle)
            && Defaults[.showNotHumanFace]
            && !ctx.vm.hideOnClosed
    }

    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat? {
        ctx.vm.closedNotchSize.width + (2 * max(0, ctx.displayClosedNotchHeight - 12) + 20)
    }

    func fullView(_ ctx: NotchRenderContext) -> AnyView? {
        AnyView(FaceActivityView(ctx: ctx))
    }
}

//
//  NotchActivityArbiter.swift
//  boringNotch
//
//  Single decision point for what occupies the closed notch: replaces the
//  ordered if/else chain, the parallel sneak-peek block, and the duplicated
//  chin-width predicates that previously each re-derived the same state.
//

import Foundation
import SwiftUI

@MainActor
final class NotchActivityArbiter: ObservableObject {
    static let shared = NotchActivityArbiter()

    private(set) var providers: [any NotchLiveActivityProvider] = []

    /// Recency stamps: when a provider last flipped inactive -> active.
    /// Breaks priority ties in favor of the most recent activation
    /// ("a mix of latest to update and priority").
    private var lastActivated: [String: Date] = [:]
    private var wasActive: Set<String> = []

    private init() {}

    func register(_ provider: any NotchLiveActivityProvider) {
        guard !providers.contains(where: { $0.id == provider.id }) else { return }
        providers.append(provider)
    }

    func unregister(id: String) {
        providers.removeAll { $0.id == id }
        lastActivated[id] = nil
        wasActive.remove(id)
    }

    /// First-party providers piggyback on already-observed state (managers,
    /// coordinator); remote activities have no observed backing store, so
    /// their mutations announce themselves here. Callers wrap state changes
    /// in withAnimation(.smooth) to match the app's original show/hide feel.
    func remoteActivitiesChanged() {
        objectWillChange.send()
    }

    /// The winning occupant for the chin row of the given window, or nil when
    /// nothing is eligible (empty notch / open notch).
    func inlineOccupant(_ ctx: NotchRenderContext) -> (any NotchLiveActivityProvider)? {
        occupant(for: .inlineChin, ctx)
    }

    /// The winning occupant for the below-notch surface of the given window.
    func belowOccupant(_ ctx: NotchRenderContext) -> (any NotchLiveActivityProvider)? {
        occupant(for: .belowNotch, ctx)
    }

    /// Chin width for the current inline occupant (standard width when idle).
    func chinWidth(_ ctx: NotchRenderContext) -> CGFloat {
        inlineOccupant(ctx)?.chinWidth(ctx) ?? ctx.vm.closedNotchSize.width
    }

    private func occupant(
        for surface: NotchActivitySurface, _ ctx: NotchRenderContext
    ) -> (any NotchLiveActivityProvider)? {
        var best: (any NotchLiveActivityProvider)?
        var bestStamp = Date.distantPast

        for provider in providers where provider.surface == surface {
            let active = provider.isActive(ctx)
            if active, !wasActive.contains(provider.id) {
                lastActivated[provider.id] = Date()
                wasActive.insert(provider.id)
            } else if !active {
                wasActive.remove(provider.id)
            }
            guard active else { continue }

            let stamp = lastActivated[provider.id] ?? .distantPast
            if best == nil
                || provider.priority > best!.priority
                || (provider.priority == best!.priority && stamp > bestStamp)
            {
                best = provider
                bestStamp = stamp
            }
        }
        return best
    }
}

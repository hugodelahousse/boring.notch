//
//  ClosedNotchActivityHostView.swift
//  boringNotch
//
//  Shared renderer for the closed-notch surfaces. Providers either supply a
//  self-contained view or left/center/right slots that this host composes
//  around the black rectangle straddling the hardware notch.
//

import SwiftUI

struct ClosedNotchActivityHostView: View {
    let provider: any NotchLiveActivityProvider
    let ctx: NotchRenderContext

    var body: some View {
        // A ZStack keeps this a single, stable child of the enclosing VStack.
        // The .id swap below otherwise lets the outgoing and incoming occupants
        // briefly coexist as two VStack children, stacking vertically and shoving
        // the closed-notch content downward (the OSD's "slide in from the top").
        // Overlapping them in a ZStack cross-fades in place — the same fix the
        // open-notch tab switch uses.
        ZStack {
            Group {
                if let full = provider.fullView(ctx) {
                    full
                } else {
                    HStack(spacing: provider.slotSpacing(ctx)) {
                        provider.leftContent(ctx)
                        if let center = provider.centerContent(ctx) {
                            center
                        } else {
                            Rectangle()
                                .fill(.black)
                                .frame(width: ctx.vm.closedNotchSize.width)
                        }
                        provider.rightContent(ctx)
                    }
                    .frame(height: ctx.displayClosedNotchHeight, alignment: .center)
                }
            }
            // Occupant switches change view identity so insert/remove transitions
            // fire; .transition(.opacity) cross-fades in place (matching the
            // original inline-OSD branch) instead of defaulting to a stacked move.
            .id(provider.id)
            .transition(.opacity)
        }
    }
}

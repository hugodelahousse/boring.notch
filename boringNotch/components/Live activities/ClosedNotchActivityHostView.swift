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
        // Occupant switches must change view identity so insert/remove
        // transitions fire exactly as the old if/else branches did.
        .id(provider.id)
    }
}

//
//  ClosedNotchActivityViews.swift
//  boringNotch
//
//  Closed-notch content views, moved verbatim from ContentView's NotchLayout
//  branches so each occupant's pixels live next to its provider.
//

import Defaults
import SwiftUI

/// Album art + straddle marquee + audio spectrum (formerly ContentView.MusicLiveActivity).
struct MusicActivityView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    let ctx: NotchRenderContext

    var body: some View {
        HStack(spacing: 0) {
            // Closed-mode album art: scale padding and corner radius according to cornerRadiusScaleFactor
            let baseArtSize = ctx.displayClosedNotchHeight - 12
            let scaledArtSize: CGFloat = {
                if let scale = ctx.cornerRadiusScaleFactor {
                    return ctx.displayClosedNotchHeight - 12 * scale
                }
                return baseArtSize
            }()

            let closedCornerRadius: CGFloat = {
                let base = MusicPlayerImageSizes.cornerRadiusInset.closed
                if let scale = ctx.cornerRadiusScaleFactor {
                    return max(0, base * scale)
                }
                return base
            }()

            Group {
                if let namespace = ctx.albumArtNamespace {
                    Image(nsImage: musicManager.albumArt)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: closedCornerRadius))
                        .matchedGeometryEffect(id: "albumArt", in: namespace)
                } else {
                    Image(nsImage: musicManager.albumArt)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: closedCornerRadius))
                }
            }
            .frame(width: scaledArtSize, height: scaledArtSize)

            Rectangle()
                .fill(.black)
                .overlay(
                    HStack(alignment: .top) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music
                        {
                            MarqueeText(
                                musicManager.songTitle,
                                color: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                delayDuration: 0.4,
                                frameWidth: 100
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: ctx.vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                )
                .frame(
                    width: (coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline)
                        ? 380
                        : ctx.vm.closedNotchSize.width - 4 + (2 * liveActivityEdgeMargin)
                )

            HStack {
                AudioSpectrumView(
                    isPlaying: musicManager.isPlaying,
                    tintColor: Defaults[.coloredSpectrogram]
                    ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.5)
                    : Color.gray
                )
                .frame(width: 18, height: 12)
            }
            .frame(
                width: max(
                    0,
                    ctx.displayClosedNotchHeight - 12
                        + ctx.gestureProgress.wrappedValue / 2
                ),
                height: max(
                    0,
                    ctx.displayClosedNotchHeight - 12
                ),
                alignment: .center
            )
        }
        .frame(
            height: ctx.displayClosedNotchHeight,
            alignment: .center
        )
    }
}

/// Battery status text + straddle + battery icon (formerly the battery branch
/// of NotchLayout).
struct BatteryActivityView: View {
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    let ctx: NotchRenderContext

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                Text(batteryModel.statusText)
                    .font(.subheadline)
                    .foregroundStyle(.white)
            }

            Rectangle()
                .fill(.black)
                .frame(width: ctx.vm.closedNotchSize.width + 10)

            HStack {
                BoringBatteryView(
                    batteryWidth: 30,
                    isCharging: batteryModel.isCharging,
                    isInLowPowerMode: batteryModel.isInLowPowerMode,
                    isPluggedIn: batteryModel.isPluggedIn,
                    levelBattery: batteryModel.levelBattery,
                    isForNotification: true
                )
            }
            .frame(width: 76, alignment: .trailing)
        }
        .frame(height: ctx.displayClosedNotchHeight, alignment: .center)
    }
}

/// Idle face (formerly ContentView.BoringFaceAnimation). Keeps the legacy
/// default HStack spacing.
struct FaceActivityView: View {
    let ctx: NotchRenderContext

    var body: some View {
        HStack {
            Rectangle()
                .fill(.black)
                .frame(width: ctx.vm.closedNotchSize.width + 20)
            let faceScale = min(1.0, ctx.displayClosedNotchHeight / 30.0)
            MinimalFaceFeatures(height: 24.0 * faceScale, width: 30.0 * faceScale)
        }.frame(
            height: ctx.displayClosedNotchHeight,
            alignment: .center
        )
    }
}

/// Standard (below-notch) music sneak peek marquee (formerly the "old sneak
/// peek music" block of NotchLayout).
struct TrackChangePeekView: View {
    @ObservedObject var musicManager = MusicManager.shared

    var body: some View {
        HStack(alignment: .center) {
            Image(systemName: "music.note")
            GeometryReader { geo in
                MarqueeText(musicManager.songTitle + " - " + musicManager.artistName,  color: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, delayDuration: 1.0, frameWidth: geo.size.width)
            }
        }
        .foregroundStyle(.gray)
        .padding(.bottom, 10)
    }
}

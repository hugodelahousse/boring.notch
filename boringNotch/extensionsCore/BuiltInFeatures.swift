//
//  BuiltInFeatures.swift
//  boringNotch
//
//  Registers the first-party features as feature descriptors. Enable state
//  maps onto each feature's existing Defaults key, and each card deep-links to
//  the feature's existing settings pane. Registration order defines home-view
//  widget order (media, calendar, camera — matching the legacy layout).
//

import Defaults
import SwiftUI

@MainActor
enum BuiltInFeatures {
    static func registerAll() {
        let registry = FeatureRegistry.shared

        // The Home tab itself: the container every feature contributes widgets to.
        registry.register(NotchFeatureDescriptor(
            id: "core.home",
            name: "Home",
            icon: "house.fill",
            isToggleable: false,
            tabs: [
                NotchTabDescriptor(id: .home, label: "Home", icon: "house.fill") { ctx in
                    AnyView(NotchHomeView(
                        albumArtNamespace: ctx.albumArtNamespace,
                        horizontalMediaGestureFeedback: ctx.horizontalMediaGestureFeedback,
                        isHoveringMusicArea: ctx.isHoveringMusicArea
                    ))
                }
            ]
        ))

        registry.register(NotchFeatureDescriptor(
            id: "media",
            name: "Media",
            icon: "play.laptopcomputer",
            isToggleable: false,   // no single master switch exists for media today
            settingsView: { AnyView(Media()) },
            homeWidgets: [
                NotchHomeWidgetDescriptor(
                    id: "media.player",
                    isVisible: { _ in true }
                ) { ctx in
                    AnyView(MusicPlayerView(
                        albumArtNamespace: ctx.albumArtNamespace,
                        horizontalMediaGestureFeedback: ctx.horizontalMediaGestureFeedback,
                        isHoveringMusicArea: ctx.isHoveringMusicArea
                    ))
                }
            ]
        ))

        registry.register(NotchFeatureDescriptor(
            id: "calendar",
            name: "Calendar",
            icon: "calendar",
            isEnabled: { Defaults[.showCalendar] },
            setEnabled: { Defaults[.showCalendar] = $0 },
            settingsView: { AnyView(CalendarSettings()) },
            homeWidgets: [
                NotchHomeWidgetDescriptor(
                    id: "calendar.events",
                    isVisible: { _ in true },
                    width: { ctx in ctx.visibleWidgetIDs.contains("mirror.camera") ? 170 : 215 }
                ) { ctx in
                    AnyView(
                        CalendarView()
                            .onHover { isHovering in
                                ctx.vm.isHoveringCalendar = isHovering
                            }
                            .environmentObject(ctx.vm)
                            .transition(.opacity)
                    )
                }
            ]
        ))

        registry.register(NotchFeatureDescriptor(
            id: "battery",
            name: "Battery",
            icon: "battery.100.bolt",
            isEnabled: { Defaults[.showBatteryIndicator] },
            setEnabled: { Defaults[.showBatteryIndicator] = $0 },
            settingsView: { AnyView(Charge()) }
        ))

        registry.register(NotchFeatureDescriptor(
            id: "osd",
            name: "OSD Replacement",
            icon: "dial.medium.fill",
            isEnabled: { Defaults[.osdReplacement] },
            setEnabled: { Defaults[.osdReplacement] = $0 },
            settingsView: { AnyView(OSDSettings()) }
            // Start/stop side effects stay in BoringViewCoordinator.applyOSDSources,
            // which must also react to window-configuration changes.
        ))

        registry.register(NotchFeatureDescriptor(
            id: "shelf",
            name: "Shelf",
            icon: "books.vertical",
            isEnabled: { Defaults[.boringShelf] },
            setEnabled: { Defaults[.boringShelf] = $0 },
            settingsView: { AnyView(Shelf()) },
            tabs: [
                NotchTabDescriptor(id: .shelf, label: "Shelf", icon: "tray.fill") { _ in
                    AnyView(ShelfView())
                }
            ]
        ))

        registry.register(NotchFeatureDescriptor(
            id: "mirror",
            name: "Camera Mirror",
            icon: "camera",
            isEnabled: { Defaults[.showMirror] },
            setEnabled: { Defaults[.showMirror] = $0 },
            settingsView: { AnyView(MirrorSettings()) },
            homeWidgets: [
                NotchHomeWidgetDescriptor(
                    id: "mirror.camera",
                    isVisible: { ctx in
                        WebcamManager.shared.cameraAvailable && ctx.vm.isCameraExpanded
                    }
                ) { ctx in
                    AnyView(
                        CameraPreviewView(webcamManager: WebcamManager.shared)
                            .scaledToFit()
                            .opacity(ctx.vm.notchState == .closed ? 0 : 1)
                            .blur(radius: ctx.vm.notchState == .closed ? 20 : 0)
                            .animation(
                                .interactiveSpring(response: 0.32, dampingFraction: 0.76, blendDuration: 0),
                                value: ctx.vm.isCameraExpanded
                            )
                    )
                }
            ]
        ))
    }
}

//
//  SettingsView.swift
//  boringNotch
//
//  Created by Richard Kunkli on 07/08/2024.
//

import Sparkle
import SwiftUI
import SwiftUIIntrospect

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case appearance
    case extensions
    case media
    case calendar
    case osd
    case battery
    case shelf
    case mirror
    case shortcuts
    case advanced
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .extensions: "Extensions"
        case .media: "Media"
        case .calendar: "Calendar"
        case .osd: "OSD"
        case .battery: "Battery"
        case .shelf: "Shelf"
        case .mirror: "Mirror"
        case .shortcuts: "Shortcuts"
        case .advanced: "Advanced"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gear"
        case .appearance: "eye"
        case .extensions: "puzzlepiece.extension"
        case .media: "play.laptopcomputer"
        case .calendar: "calendar"
        case .osd: "dial.medium.fill"
        case .battery: "battery.100.bolt"
        case .shelf: "books.vertical"
        case .mirror: "camera"
        case .shortcuts: "keyboard"
        case .advanced: "gearshape.2"
        case .about: "info.circle"
        }
    }
}

/// Sidebar selection: a built-in pane or an extension's remote settings pane.
private enum SettingsSelection: Hashable {
    case builtin(SettingsTab)
    case extensionFeature(String)
}

struct SettingsView: View {
    @State private var selection: SettingsSelection = .builtin(.general)
    @State private var accentColorUpdateTrigger = UUID()
    @ObservedObject private var registry = FeatureRegistry.shared

    let updaterController: SPUStandardUpdaterController?

    init(updaterController: SPUStandardUpdaterController? = nil) {
        self.updaterController = updaterController
    }

    /// Extension-provided settings panes get their own sidebar section.
    private var extensionSettingsFeatures: [NotchFeatureDescriptor] {
        registry.features.filter { !$0.isBuiltIn && $0.settingsView != nil }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.systemImage)
                        .tag(SettingsSelection.builtin(tab))
                }
                if !extensionSettingsFeatures.isEmpty {
                    Section("Extensions") {
                        ForEach(extensionSettingsFeatures) { feature in
                            Label(feature.name, systemImage: feature.icon)
                                .tag(SettingsSelection.extensionFeature(feature.id))
                        }
                    }
                }
            }
            .listStyle(SidebarListStyle())
            .tint(.effectiveAccent)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(200)
        } detail: {
            Group {
                switch selection {
                case .extensionFeature(let featureID):
                    if let feature = registry.feature(id: featureID), let settingsView = feature.settingsView {
                        settingsView()
                    } else {
                        // Extension disappeared or withdrew its settings.
                        GeneralSettings()
                    }
                case .builtin(let selectedTab):
                    builtinPane(selectedTab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("")
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 700)
        .background(Color(NSColor.windowBackgroundColor))
        .tint(.effectiveAccent)
        .id(accentColorUpdateTrigger)
        .onReceive(NotificationCenter.default.publisher(for: .accentColorChanged)) { _ in
            accentColorUpdateTrigger = UUID()
        }
    }

    @ViewBuilder
    private func builtinPane(_ selectedTab: SettingsTab) -> some View {
        Group {
                switch selectedTab {
                case .general:
                    GeneralSettings()
                case .appearance:
                    Appearance()
                case .extensions:
                    ExtensionsSettingsPane()
                case .media:
                    Media()
                case .calendar:
                    CalendarSettings()
                case .osd:
                    OSDSettings()
                case .battery:
                    Charge()
                case .shelf:
                    Shelf()
                case .mirror:
                    MirrorSettings()
                case .shortcuts:
                    Shortcuts()
                case .advanced:
                    Advanced()
                case .about:
                    if let controller = updaterController {
                        About(updaterController: controller)
                    } else {
                        // Fallback with a default controller
                        About(
                            updaterController: SPUStandardUpdaterController(
                                startingUpdater: false, updaterDelegate: nil,
                                userDriverDelegate: nil))
                    }
                }
        }
    }
}

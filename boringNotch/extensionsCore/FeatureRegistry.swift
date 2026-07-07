//
//  FeatureRegistry.swift
//  boringNotch
//
//  Central registry of notch features. Tabs, home widgets, and the Extensions
//  settings pane all derive from what is registered here instead of hard-coded
//  lists, so extension-provided features slot in uniformly.
//

import Combine
import Defaults
import SwiftUI

@MainActor
final class FeatureRegistry: ObservableObject {
    static let shared = FeatureRegistry()

    @Published private(set) var features: [NotchFeatureDescriptor] = []

    private init() {}

    func register(_ feature: NotchFeatureDescriptor) {
        guard !features.contains(where: { $0.id == feature.id }) else { return }
        features.append(feature)
        objectWillChange.send()
    }

    func unregister(id: String) {
        guard let index = features.firstIndex(where: { $0.id == id }) else { return }
        features[index].lifecycle?.stop()
        features.remove(at: index)
    }

    func feature(id: String) -> NotchFeatureDescriptor? {
        features.first { $0.id == id }
    }

    /// Tabs from enabled features, Home always first.
    var visibleTabs: [NotchTabDescriptor] {
        var tabs: [NotchTabDescriptor] = []
        for feature in features where feature.isEnabled() {
            tabs.append(contentsOf: feature.tabs)
        }
        return tabs.sorted { lhs, rhs in
            if lhs.id == .home { return true }
            if rhs.id == .home { return false }
            return false   // otherwise keep registration order (stable sort)
        }
    }

    func tab(for id: NotchTabID) -> NotchTabDescriptor? {
        visibleTabs.first { $0.id == id }
    }

    /// Home-view widgets from enabled features, in registration order.
    var homeWidgets: [NotchHomeWidgetDescriptor] {
        features.filter { $0.isEnabled() }.flatMap(\.homeWidgets)
    }

    // MARK: - Extension-owned tabs

    /// Replace the tabs contributed by a feature (used by the extension host
    /// when an extension registers its tabs over XPC).
    func setTabs(_ tabs: [NotchTabDescriptor], ownedBy featureID: String) {
        guard let index = features.firstIndex(where: { $0.id == featureID }) else {
            NSLog("[FeatureRegistry] setTabs: no feature registered with id %@", featureID)
            return
        }
        features[index].tabs = tabs
        objectWillChange.send()
    }

    func removeTabs(ownedBy featureID: String) {
        setTabs([], ownedBy: featureID)
    }

    /// Attach or remove a settings view on an extension-owned feature (used
    /// when an extension announces a remote settings scene).
    func setSettingsView(_ view: (() -> AnyView)?, ownedBy featureID: String) {
        guard let index = features.firstIndex(where: { $0.id == featureID }) else { return }
        features[index].settingsView = view
        objectWillChange.send()
    }

    func updatePanelHeight(_ height: CGFloat, tabID: NotchTabID, ownerID: String) {
        guard let featureIndex = features.firstIndex(where: { $0.id == ownerID }),
              let tabIndex = features[featureIndex].tabs.firstIndex(where: { $0.id == tabID })
        else { return }
        features[featureIndex].tabs[tabIndex].panelHeight = height
        objectWillChange.send()
    }
}

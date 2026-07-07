//
//  NotchFeatureDescriptor.swift
//  boringNotch
//
//  Describes a feature (built-in or extension-provided) and the notch surfaces
//  it contributes: open-notch tabs, home-view widgets, and a settings pane.
//  Enable state maps onto each feature's existing Defaults key so descriptors
//  add no second source of truth.
//

import SwiftUI

/// Values open-notch tab content needs from the hosting window.
@MainActor
struct NotchTabContext {
    let albumArtNamespace: Namespace.ID
    let horizontalMediaGestureFeedback: CGFloat
    var isHoveringMusicArea: Binding<Bool>
}

/// An open-notch tab contributed by a feature.
@MainActor
struct NotchTabDescriptor: Identifiable {
    let id: NotchTabID
    let label: String
    let icon: String
    /// Open-notch panel height override; nil = the standard notch size.
    var panelHeight: CGFloat?
    let content: (NotchTabContext) -> AnyView
}

/// Values home-view widgets need from the hosting window.
@MainActor
struct HomeWidgetContext {
    let vm: BoringViewModel
    let albumArtNamespace: Namespace.ID
    let horizontalMediaGestureFeedback: CGFloat
    var isHoveringMusicArea: Binding<Bool>
    /// IDs of all widgets visible in the current layout pass, so widgets can
    /// size themselves relative to their neighbors.
    var visibleWidgetIDs: Set<String> = []
}

/// A section of the open-notch home view contributed by a feature.
@MainActor
struct NotchHomeWidgetDescriptor: Identifiable {
    let id: String
    /// Whether the widget participates in the current layout pass.
    let isVisible: (HomeWidgetContext) -> Bool
    /// Fixed width for the widget, or nil to let content size itself.
    var width: (HomeWidgetContext) -> CGFloat? = { _ in nil }
    let content: (HomeWidgetContext) -> AnyView
}

/// A feature registered with the notch: metadata, enable state, and the
/// surfaces it contributes.
@MainActor
struct NotchFeatureDescriptor: Identifiable {
    let id: String
    let name: String
    let icon: String
    var developer: String?
    var version: String?
    var isBuiltIn: Bool = true
    /// Features without a single master switch (e.g. Media today) hide the
    /// enable toggle in the Extensions pane.
    var isToggleable: Bool = true
    var isEnabled: () -> Bool = { true }
    var setEnabled: (Bool) -> Void = { _ in }
    /// Deep link into the feature's settings pane, shown from its card.
    var settingsView: (() -> AnyView)?
    var tabs: [NotchTabDescriptor] = []
    var homeWidgets: [NotchHomeWidgetDescriptor] = []
    /// Real start/stop side effects (event taps, observers). Most features are
    /// purely Defaults-gated and leave this nil.
    var lifecycle: (start: () -> Void, stop: () -> Void)?

    var enabledBinding: Binding<Bool> {
        Binding(get: isEnabled, set: setEnabled)
    }
}

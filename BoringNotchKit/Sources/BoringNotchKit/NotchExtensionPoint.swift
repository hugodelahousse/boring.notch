//
//  NotchExtensionPoint.swift
//  BoringNotchKit
//
//  Shared identifiers for the boring.notch extension point and its scenes.
//

import Foundation

public enum NotchExtensionPoint {
    /// The ExtensionKit extension point identifier boring.notch hosts.
    /// Extensions declare this in their Info.plist under
    /// EXAppExtensionAttributes/EXExtensionPointIdentifier.
    public static let identifier = "theboringteam.boringnotch.extension"
}

/// Scene IDs an extension may expose. The host requests these by name.
public enum NotchExtensionScenes {
    /// Content shown left of the hardware notch in a closed-notch activity.
    public static let activityLeft = "activity.left"
    /// Content shown right of the hardware notch in a closed-notch activity.
    public static let activityRight = "activity.right"
    /// The extension's open-notch tab content.
    public static let tabMain = "tab.main"
    /// The extension's settings pane, shown from its card in the host's
    /// Extensions settings (announce with setSettingsSceneAvailable).
    public static let settingsMain = "settings.main"
}

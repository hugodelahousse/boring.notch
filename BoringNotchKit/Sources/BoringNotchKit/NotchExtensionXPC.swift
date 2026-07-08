//
//  NotchExtensionXPC.swift
//  BoringNotchKit
//
//  XPC control-channel protocols between boring.notch (host) and extensions.
//  Payloads are JSON-encoded DTOs so both sides can evolve compatibly.
//

import Foundation

/// Exported by the host on the control connection; called by extensions.
@objc public protocol NotchExtensionHostXPC {
    /// Present or update a closed-notch activity (JSON NotchActivityRequest).
    func presentActivity(_ requestJSON: Data, reply: @escaping (Bool) -> Void)
    func withdrawActivity(_ activityID: String)
    /// Ask the host to open/close the notch, optionally switching to a tab.
    /// Host policy may deny.
    func requestNotch(open: Bool, tabID: String?, reply: @escaping (Bool) -> Void)
    /// Register the extension's tabs (JSON [NotchTabInfo]).
    func registerTabs(_ tabsJSON: Data)
    /// Panel height for a tab (points). Host clamps.
    func setPanelHeight(_ height: Double, forTab tabID: String)
    /// Suppress the host's notch pan/scroll gestures while extension content
    /// needs scroll input (e.g. a scrolling list in its tab).
    func setGestureSuppression(_ suppressed: Bool)
    /// Announce that the extension provides a settings scene
    /// (NotchExtensionScenes.settingsMain); the host adds a configure button
    /// to the extension's card in its Extensions settings pane.
    func setSettingsSceneAvailable(_ available: Bool)
}

/// Exported by the extension on the control connection; called by the host.
@objc public protocol NotchExtensionClientXPC {
    /// Host state snapshot (JSON NotchHostContext); sent on connect and on change.
    func hostContextDidChange(_ contextJSON: Data)
    /// A transient activity posted by this extension expired.
    func activityDidExpire(_ activityID: String)
}

public enum NotchXPCInterfaces {
    public static func host() -> NSXPCInterface {
        NSXPCInterface(with: NotchExtensionHostXPC.self)
    }
    public static func client() -> NSXPCInterface {
        NSXPCInterface(with: NotchExtensionClientXPC.self)
    }
}

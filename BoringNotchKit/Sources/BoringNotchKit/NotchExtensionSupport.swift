//
//  NotchExtensionSupport.swift
//  BoringNotchKit
//
//  Extension-side helpers: control-channel wiring and an async host client.
//  An extension's @main type calls `NotchExtensionControl.shared.accept(_:)`
//  from its `accept(connection:)` override for non-scene connections.
//

import ExtensionFoundation
import Foundation

/// The extension-side configuration handling the host's UI-less control
/// connection. Pass as the inner `configuration:` of an
/// AppExtensionSceneConfiguration (UI extensions) or use directly as the
/// extension's `configuration` (headless extensions).
public struct NotchExtensionConfiguration: AppExtensionConfiguration {
    public init(clientHandler: NotchExtensionClientXPC) {
        NotchExtensionControl.shared.setClientHandler(clientHandler)
    }

    public func accept(connection: NSXPCConnection) -> Bool {
        NotchExtensionControl.shared.accept(connection)
    }
}

/// Extension-side control channel. Accepts the host's UI-less XPC connection,
/// exports the client protocol, and vends a typed proxy for host calls.
public final class NotchExtensionControl: NSObject, @unchecked Sendable {
    public static let shared = NotchExtensionControl()

    private let lock = NSLock()
    private var connection: NSXPCConnection?
    private var clientHandler: NotchExtensionClientXPC?
    private var connectedHandler: (@Sendable () -> Void)?

    /// Set before connections arrive (from the extension's init) to receive
    /// host callbacks.
    public func setClientHandler(_ handler: NotchExtensionClientXPC) {
        lock.lock(); defer { lock.unlock() }
        clientHandler = handler
    }

    /// Invoked once the host's control connection is live. Register tabs and
    /// present initial activities from here — do not wait for a host push.
    public func onControlConnected(_ handler: @escaping @Sendable () -> Void) {
        lock.lock(); defer { lock.unlock() }
        connectedHandler = handler
        if connection != nil {
            handler()
        }
    }

    /// Accept a control connection from the host. Returns true if configured.
    public func accept(_ connection: NSXPCConnection) -> Bool {
        lock.lock()
        connection.exportedInterface = NotchXPCInterfaces.client()
        if let clientHandler {
            connection.exportedObject = clientHandler
        }
        connection.remoteObjectInterface = NotchXPCInterfaces.host()
        connection.resume()
        self.connection = connection
        let connected = connectedHandler
        lock.unlock()
        connected?()
        return true
    }

    /// Typed proxy to the host, or nil when not connected.
    public var host: NotchExtensionHostXPC? {
        lock.lock(); defer { lock.unlock() }
        return connection?.remoteObjectProxy as? NotchExtensionHostXPC
    }

    // MARK: - Convenience wrappers

    public func presentActivity(_ request: NotchActivityRequest) async -> Bool {
        guard let host, let data = try? JSONEncoder().encode(request) else { return false }
        return await withCheckedContinuation { continuation in
            host.presentActivity(data) { accepted in
                continuation.resume(returning: accepted)
            }
        }
    }

    public func withdrawActivity(id: String) {
        host?.withdrawActivity(id)
    }

    public func requestNotch(open: Bool, tabID: String? = nil) async -> Bool {
        guard let host else { return false }
        return await withCheckedContinuation { continuation in
            host.requestNotch(open: open, tabID: tabID) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    public func registerTabs(_ tabs: [NotchTabInfo]) {
        guard let host, let data = try? JSONEncoder().encode(tabs) else { return }
        host.registerTabs(data)
    }

    public func setPanelHeight(_ height: Double, forTab tabID: String) {
        host?.setPanelHeight(height, forTab: tabID)
    }

    public func setGestureSuppression(_ suppressed: Bool) {
        host?.setGestureSuppression(suppressed)
    }

    public func setSettingsSceneAvailable(_ available: Bool = true) {
        host?.setSettingsSceneAvailable(available)
    }
}

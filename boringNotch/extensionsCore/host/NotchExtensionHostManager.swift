//
//  NotchExtensionHostManager.swift
//  boringNotch
//
//  Host side of the extension point: discovers installed extensions, lists
//  them in the feature registry, and — when enabled — runs a UI-less control
//  connection over which extensions post activities, tabs, and notch requests.
//

import BoringNotchKit
import Combine
import Defaults
import ExtensionFoundation
import ExtensionKit
import SwiftUI

@MainActor
final class NotchExtensionHostManager: ObservableObject {
    static let shared = NotchExtensionHostManager()

    @Published private(set) var discovered: [AppExtensionIdentity] = []
    private var sessions: [String: ExtensionSession] = [:]
    private weak var appDelegate: AppDelegate?
    private var discoveryTask: Task<Void, Never>?
    private var contextObservers: [AnyCancellable] = []

    private init() {}

    func start(delegate: AppDelegate) {
        appDelegate = delegate
        discoveryTask = Task { [weak self] in
            do {
                // The extension point is declared via the .appextensionpoint
                // plist in Contents/Extensions/. Discovery uses the original
                // ExtensionFoundation API; extensions appear once the user has
                // enabled them (System Settings or EXAppExtensionBrowser).
                // (The macOS 26 AppExtensionPoint.Monitor API requires a host
                // entitlement that is not obtainable with local signing.)
                let stream = try AppExtensionIdentity.matching(
                    appExtensionPointIDs: NotchExtensionPoint.identifier
                )
                for await identities in stream {
                    await MainActor.run {
                        self?.updateDiscovered(identities)
                    }
                }
            } catch {
                NSLog("[ExtensionHost] discovery failed: %@", "\(error)")
            }
        }
    }

    private func updateDiscovered(_ identities: [AppExtensionIdentity]) {
        discovered = identities
        NSLog("[ExtensionHost] discovered %d extension(s): %@",
              identities.count, identities.map(\.bundleIdentifier).joined(separator: ", "))

        for identity in identities {
            registerFeature(for: identity)
            if isEnabled(identity) {
                connect(identity)
            }
        }

        // Drop sessions for extensions that disappeared.
        let liveIDs = Set(identities.map(\.bundleIdentifier))
        for (id, session) in sessions where !liveIDs.contains(id) {
            session.tearDown()
            sessions[id] = nil
            FeatureRegistry.shared.unregister(id: id)
        }
    }

    private func isEnabled(_ identity: AppExtensionIdentity) -> Bool {
        Defaults[.enabledNotchExtensions][identity.bundleIdentifier] ?? false
    }

    private func registerFeature(for identity: AppExtensionIdentity) {
        guard FeatureRegistry.shared.feature(id: identity.bundleIdentifier) == nil else { return }
        let identityID = identity.bundleIdentifier
        FeatureRegistry.shared.register(NotchFeatureDescriptor(
            id: identityID,
            name: identity.localizedName,
            icon: "puzzlepiece.extension.fill",
            developer: identity.bundleIdentifier,
            isBuiltIn: false,
            isEnabled: { Defaults[.enabledNotchExtensions][identityID] ?? false },
            setEnabled: { enabled in
                Defaults[.enabledNotchExtensions][identityID] = enabled
                Task { @MainActor in
                    if enabled {
                        NotchExtensionHostManager.shared.connectByID(identityID)
                    } else {
                        NotchExtensionHostManager.shared.disconnect(identityID)
                    }
                }
            }
        ))
    }

    func connectByID(_ id: String) {
        guard let identity = discovered.first(where: { $0.bundleIdentifier == id }) else { return }
        connect(identity)
    }

    private func connect(_ identity: AppExtensionIdentity) {
        guard sessions[identity.bundleIdentifier] == nil, let appDelegate else { return }
        Task { @MainActor in
            do {
                let session = try await ExtensionSession(identity: identity, appDelegate: appDelegate)
                self.sessions[identity.bundleIdentifier] = session
                self.observeNotchState()
            } catch {
                NSLog("[ExtensionHost] connect %@ failed: %@", identity.bundleIdentifier, "\(error)")
            }
        }
    }

    func disconnect(_ id: String) {
        sessions[id]?.tearDown()
        sessions[id] = nil
    }

    /// Pushes fresh host context into every session when notch state changes.
    private func observeNotchState() {
        contextObservers.removeAll()
        guard let appDelegate else { return }
        var viewModels = Array(appDelegate.viewModels.values)
        if viewModels.isEmpty { viewModels = [appDelegate.vm] }
        for vm in viewModels {
            vm.$notchState
                .removeDuplicates()
                .sink { [weak self] _ in
                    guard let self else { return }
                    for session in self.sessions.values {
                        session.pushContext()
                    }
                }
                .store(in: &contextObservers)
        }
    }

    // MARK: - Debug introspection

    var debugSnapshot: [[String: Any]] {
        discovered.map { identity in
            [
                "id": identity.bundleIdentifier,
                "bundle": identity.bundleIdentifier,
                "name": identity.localizedName,
                "enabled": isEnabled(identity),
                "connected": sessions[identity.bundleIdentifier] != nil,
                "activities": sessions[identity.bundleIdentifier]?.activityIDs ?? [],
            ]
        }
    }
}

/// One enabled extension: its process, control connection, and contributed UI.
@MainActor
private final class ExtensionSession: NSObject {
    let identity: AppExtensionIdentity
    private var process: AppExtensionProcess?
    private var connection: NSXPCConnection?
    private weak var appDelegate: AppDelegate?
    private var activityProviders: [String: RemoteActivityProvider] = [:]

    var activityIDs: [String] { Array(activityProviders.keys) }

    init(identity: AppExtensionIdentity, appDelegate: AppDelegate) async throws {
        self.identity = identity
        self.appDelegate = appDelegate
        super.init()

        let configuration = AppExtensionProcess.Configuration(appExtensionIdentity: identity)
        let process = try await AppExtensionProcess(configuration: configuration)
        self.process = process

        let connection = try process.makeXPCConnection()
        connection.exportedInterface = NotchXPCInterfaces.host()
        connection.exportedObject = self
        connection.remoteObjectInterface = NotchXPCInterfaces.client()
        connection.resume()
        self.connection = connection

        pushContext()
    }

    func tearDown() {
        for provider in activityProviders.values {
            provider.withdraw()
            NotchActivityArbiter.shared.unregister(id: provider.id)
        }
        activityProviders.removeAll()
        FeatureRegistry.shared.removeTabs(ownedBy: identity.bundleIdentifier)
        connection?.invalidate()
        process?.invalidate()
    }

    private var client: NotchExtensionClientXPC? {
        connection?.remoteObjectProxy as? NotchExtensionClientXPC
    }

    private var primaryViewModel: BoringViewModel? {
        guard let appDelegate else { return nil }
        if appDelegate.viewModels.isEmpty { return appDelegate.vm }
        let selected = BoringViewCoordinator.shared.selectedScreenUUID
        return appDelegate.viewModels[selected] ?? appDelegate.viewModels.values.first
    }

    func pushContext() {
        guard let vm = primaryViewModel else { return }
        let context = NotchHostContext(
            notchState: vm.notchState == .open ? "open" : "closed",
            closedNotchWidth: vm.closedNotchSize.width,
            closedNotchHeight: vm.closedNotchSize.height,
            screenUUID: vm.screenUUID ?? "",
            hostVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        )
        guard let data = try? JSONEncoder().encode(context) else { return }
        client?.hostContextDidChange(data)
    }

    /// Activity ids are namespaced per extension so extensions cannot collide
    /// with each other or with built-in providers.
    private func namespaced(_ activityID: String) -> String {
        "\(identity.bundleIdentifier)/\(activityID)"
    }
}

extension ExtensionSession: NotchExtensionHostXPC {
    nonisolated func presentActivity(_ requestJSON: Data, reply: @escaping (Bool) -> Void) {
        Task { @MainActor in
            guard let request = try? JSONDecoder().decode(NotchActivityRequest.self, from: requestJSON) else {
                reply(false)
                return
            }
            let providerID = self.namespaced(request.id)
            if let existing = self.activityProviders[providerID] {
                existing.update(request: request)
            } else {
                let provider = RemoteActivityProvider(
                    id: providerID,
                    identity: self.identity,
                    request: request
                ) { [weak self] expiredID in
                    Task { @MainActor in
                        self?.client?.activityDidExpire(expiredID)
                    }
                }
                self.activityProviders[providerID] = provider
                withAnimation(.smooth) {
                    NotchActivityArbiter.shared.register(provider)
                    NotchActivityArbiter.shared.remoteActivitiesChanged()
                }
            }
            reply(true)
        }
    }

    nonisolated func withdrawActivity(_ activityID: String) {
        Task { @MainActor in
            let providerID = self.namespaced(activityID)
            self.activityProviders[providerID]?.withdraw()
        }
    }

    nonisolated func requestNotch(open: Bool, tabID: String?, reply: @escaping (Bool) -> Void) {
        Task { @MainActor in
            guard Defaults[.allowExtensionsToOpenNotch], let vm = self.primaryViewModel else {
                reply(false)
                return
            }
            if open {
                if let tabID, FeatureRegistry.shared.tab(for: NotchTabID(rawValue: tabID)) != nil {
                    BoringViewCoordinator.shared.currentView = NotchTabID(rawValue: tabID)
                }
                reply(vm.open())
            } else {
                vm.close()
                reply(true)
            }
        }
    }

    nonisolated func registerTabs(_ tabsJSON: Data) {
        Task { @MainActor in
            guard let tabs = try? JSONDecoder().decode([NotchTabInfo].self, from: tabsJSON) else {
                NSLog("[ExtensionHost] registerTabs: decode failed (%d bytes)", tabsJSON.count)
                return
            }
            NSLog("[ExtensionHost] registerTabs: %@", tabs.map(\.id).joined(separator: ", "))
            let identity = self.identity
            let descriptors = tabs.map { tab in
                NotchTabDescriptor(
                    id: NotchTabID(rawValue: tab.id),
                    label: tab.label,
                    icon: tab.icon,
                    panelHeight: tab.panelHeight.map { min(CGFloat($0), 500) }
                ) { _ in
                    AnyView(
                        RemoteSceneView(identity: identity, sceneID: NotchExtensionScenes.tabMain)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    )
                }
            }
            FeatureRegistry.shared.setTabs(descriptors, ownedBy: identity.bundleIdentifier)
        }
    }

    nonisolated func setPanelHeight(_ height: Double, forTab tabID: String) {
        Task { @MainActor in
            FeatureRegistry.shared.updatePanelHeight(
                min(CGFloat(height), 500), tabID: NotchTabID(rawValue: tabID), ownerID: self.identity.bundleIdentifier
            )
        }
    }

    nonisolated func setGestureSuppression(_ suppressed: Bool) {
        Task { @MainActor in
            BoringViewCoordinator.shared.extensionGestureSuppression = suppressed
        }
    }

    nonisolated func setSettingsSceneAvailable(_ available: Bool) {
        Task { @MainActor in
            let identity = self.identity
            FeatureRegistry.shared.setSettingsView(
                available
                    ? {
                        AnyView(
                            RemoteSceneView(identity: identity, sceneID: NotchExtensionScenes.settingsMain)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        )
                    }
                    : nil,
                ownedBy: identity.bundleIdentifier
            )
        }
    }
}

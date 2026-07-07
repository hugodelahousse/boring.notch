//
//  DebugBridge.swift
//  boringNotch
//
//  Dev-only control channel for the visual verification harness (scripts/notchctl).
//  Compiled only into Debug builds; receives JSON commands over a distributed
//  notification and writes JSON replies into the sandbox container's tmp directory.
//

#if DEBUG

import AppKit
import Defaults
import SwiftUI

@MainActor
final class DebugBridge {
    static let shared = DebugBridge()

    private static let commandName = Notification.Name("theboringteam.boringnotch.debug.command")
    private weak var appDelegate: AppDelegate?
    private var observerToken: NSObjectProtocol?
    private var osdHideTasks: [String: Task<Void, Never>] = [:]
    private var batteryHideTask: Task<Void, Never>?

    private var replyURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("tmp/notch-debug-reply.json")
    }

    private init() {}

    func start(delegate: AppDelegate) {
        appDelegate = delegate
        observerToken = DistributedNotificationCenter.default().addObserver(
            forName: Self.commandName, object: nil, queue: .main
        ) { notification in
            let payload = notification.object as? String
            Task { @MainActor in
                DebugBridge.shared.handle(payload)
            }
        }
        NSLog("[DebugBridge] listening on %@", Self.commandName.rawValue)
    }

    // MARK: - Dispatch

    private func handle(_ payload: String?) {
        guard let payload,
              let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let command = object as? [String: Any],
              let cmd = command["cmd"] as? String
        else {
            NSLog("[DebugBridge] unparseable command payload")
            return
        }
        let seq = command["seq"] as? String ?? ""

        switch cmd {
        case "open":
            for vm in targetViewModels { _ = vm.open() }
            reply(seq: seq)
        case "close":
            for vm in targetViewModels { vm.close() }
            reply(seq: seq)
        case "selectTab":
            handleSelectTab(command, seq: seq)
        case "music":
            handleMusic(command, seq: seq)
        case "hud":
            handleHUD(command, seq: seq)
        case "battery":
            handleBattery(command, seq: seq)
        case "animations":
            handleAnimations(command, seq: seq)
        case "defaults":
            handleDefaults(command, seq: seq)
        case "state":
            replyState(seq: seq)
        case "windowInfo":
            replyWindowInfo(seq: seq)
        case "openSettings":
            SettingsWindowController.shared.showWindow()
            reply(seq: seq)
        case "extensions":
            if let action = command["action"] as? String,
               action == "enable" || action == "disable",
               let id = command["id"] as? String
            {
                if let feature = FeatureRegistry.shared.feature(id: id) {
                    feature.setEnabled(action == "enable")
                } else {
                    reply(seq: seq, extra: ["ok": false, "error": "unknown feature id"])
                    return
                }
            }
            reply(seq: seq, extra: ["extensions": NotchExtensionHostManager.shared.debugSnapshot])
        default:
            reply(seq: seq, extra: ["ok": false, "error": "unknown cmd \(cmd)"])
        }
    }

    // MARK: - Commands

    private func handleSelectTab(_ command: [String: Any], seq: String) {
        guard let rawID = command["id"] as? String else {
            reply(seq: seq, extra: ["ok": false, "error": "need tab id"])
            return
        }
        let tabID = NotchTabID(rawValue: rawID)
        guard FeatureRegistry.shared.tab(for: tabID) != nil else {
            reply(seq: seq, extra: [
                "ok": false,
                "error": "unknown tab",
                "available": FeatureRegistry.shared.visibleTabs.map(\.id.rawValue),
            ])
            return
        }
        BoringViewCoordinator.shared.currentView = tabID
        reply(seq: seq)
    }

    private func handleMusic(_ command: [String: Any], seq: String) {
        let manager = MusicManager.shared
        switch command["action"] as? String {
        case "play":
            withAnimation(.smooth) {
                manager.songTitle = command["title"] as? String ?? "Golden Song"
                manager.artistName = command["artist"] as? String ?? "Test Artist"
                manager.album = "Golden Album"
                manager.albumArt = Self.deterministicAlbumArt
                manager.avgColor = NSColor(red: 0.27, green: 0.27, blue: 0.53, alpha: 1)
                manager.usingAppIconForArtwork = false
                manager.songDuration = 240
                manager.elapsedTime = 60
                manager.playbackRate = 0   // freeze progress for pixel-stable captures
                manager.timestampDate = Date(timeIntervalSince1970: 0)
                manager.isPlaying = true
                manager.isPlayerIdle = false
            }
        case "stop":
            withAnimation(.smooth) {
                manager.isPlaying = false
                manager.isPlayerIdle = true
            }
        default:
            reply(seq: seq, extra: ["ok": false, "error": "unknown music action"])
            return
        }
        reply(seq: seq)
    }

    private func handleHUD(_ command: [String: Any], seq: String) {
        let coordinator = BoringViewCoordinator.shared

        if command["show"] as? Bool == false {
            for (uuid, task) in osdHideTasks { task.cancel(); osdHideTasks[uuid] = nil }
            withAnimation(.smooth) {
                for uuid in coordinator.sneakPeekStates.keys {
                    coordinator.sneakPeekStates[uuid]?.show = false
                    coordinator.sneakPeekStates[uuid]?.type = .music
                }
            }
            reply(seq: seq)
            return
        }

        let type: SneakContentType
        switch command["type"] as? String {
        case "volume": type = .volume
        case "brightness": type = .brightness
        case "backlight": type = .backlight
        case "mic": type = .mic
        default:
            reply(seq: seq, extra: ["ok": false, "error": "unknown hud type"])
            return
        }
        let value = CGFloat((command["value"] as? Double) ?? 0.5)
        let duration = ((command["durationMs"] as? Double) ?? 1500) / 1000

        // Inject per-screen state directly: bypasses the osdReplacement gate so the
        // harness never starts MediaKeyInterceptor or triggers accessibility prompts.
        let uuids = NSScreen.screens.compactMap { $0.displayUUID }
        withAnimation(.smooth) {
            for uuid in uuids {
                var state = coordinator.sneakPeekStates[uuid] ?? sneakPeek(targetScreenUUID: uuid)
                state.show = true
                state.type = type
                state.value = value
                state.icon = ""
                state.targetScreenUUID = uuid
                coordinator.sneakPeekStates[uuid] = state
            }
        }
        for uuid in uuids {
            osdHideTasks[uuid]?.cancel()
            osdHideTasks[uuid] = Task { [weak coordinator] in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled, let coordinator else { return }
                withAnimation(.smooth) {
                    coordinator.sneakPeekStates[uuid]?.show = false
                    coordinator.sneakPeekStates[uuid]?.type = .music
                }
            }
        }
        reply(seq: seq)
    }

    private func handleBattery(_ command: [String: Any], seq: String) {
        let coordinator = BoringViewCoordinator.shared
        batteryHideTask?.cancel()

        if command["show"] as? Bool == true {
            let duration = ((command["durationMs"] as? Double) ?? 3000) / 1000
            BatteryStatusViewModel.shared.debugInject(
                level: Float((command["level"] as? Double) ?? 80),
                isCharging: command["charging"] as? Bool ?? false,
                isPluggedIn: command["charging"] as? Bool ?? false,
                isInLowPowerMode: command["lowPower"] as? Bool ?? false
            )
            coordinator.debugSuspendExpandingAutoHide = duration > 3
            coordinator.toggleExpandingView(status: true, type: .battery)
            batteryHideTask = Task { [weak coordinator] in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled, let coordinator else { return }
                coordinator.debugSuspendExpandingAutoHide = false
                coordinator.toggleExpandingView(status: false, type: .battery)
            }
        } else {
            coordinator.debugSuspendExpandingAutoHide = false
            coordinator.toggleExpandingView(status: false, type: .battery)
        }
        reply(seq: seq)
    }

    private func handleAnimations(_ command: [String: Any], seq: String) {
        let scale = (command["scale"] as? Double) ?? 1.0
        if scale <= 0 {
            Defaults[.enableOpeningAnimation] = false
        } else {
            Defaults[.enableOpeningAnimation] = true
            Defaults[.animationSpeedMultiplier] = scale
        }
        reply(seq: seq)
    }

    private func handleDefaults(_ command: [String: Any], seq: String) {
        guard let key = command["key"] as? String, let value = command["bool"] as? Bool else {
            reply(seq: seq, extra: ["ok": false, "error": "need key + bool"])
            return
        }
        let writable: [String: Defaults.Key<Bool>] = [
            "inlineOSD": .inlineOSD,
            "showNotHumanFace": .showNotHumanFace,
            "showCalendar": .showCalendar,
            "boringShelf": .boringShelf,
            "enableSneakPeek": .enableSneakPeek,
            "showPowerStatusNotifications": .showPowerStatusNotifications,
            "enableLyrics": .enableLyrics,
            "showMirror": .showMirror,
            "enableOpeningAnimation": .enableOpeningAnimation,
        ]
        guard let defaultsKey = writable[key] else {
            reply(seq: seq, extra: ["ok": false, "error": "key not in whitelist"])
            return
        }
        Defaults[defaultsKey] = value
        reply(seq: seq)
    }

    private func replyState(seq: String) {
        let coordinator = BoringViewCoordinator.shared
        let vm = primaryViewModel
        let peek = coordinator.sneakPeekState(for: vm?.screenUUID)
        var inlineActivity = ""
        var belowActivity = ""
        if let vm {
            let ctx = NotchRenderContext(
                vm: vm,
                coordinator: coordinator,
                displayClosedNotchHeight: vm.effectiveClosedNotchHeight == 0 ? 10 : vm.effectiveClosedNotchHeight,
                cornerRadiusScaleFactor: nil
            )
            inlineActivity = NotchActivityArbiter.shared.inlineOccupant(ctx)?.id ?? ""
            belowActivity = NotchActivityArbiter.shared.belowOccupant(ctx)?.id ?? ""
        }
        reply(seq: seq, extra: [
            "inlineActivity": inlineActivity,
            "belowActivity": belowActivity,
            "notchState": vm.map { String(describing: $0.notchState) } ?? "unknown",
            "tab": coordinator.currentView.rawValue,
            "sneakPeek": ["show": peek.show, "type": String(describing: peek.type)],
            "expandingView": [
                "show": coordinator.expandingView.show,
                "type": String(describing: coordinator.expandingView.type),
            ],
            "musicPlaying": MusicManager.shared.isPlaying,
            "screenUUID": vm?.screenUUID ?? "",
        ])
    }

    private func replyWindowInfo(seq: String) {
        guard let delegate = appDelegate else {
            reply(seq: seq, extra: ["ok": false, "error": "no app delegate"])
            return
        }
        var windows: [[String: Any]] = []
        if let window = delegate.window {
            windows.append(["windowID": window.windowNumber, "screenUUID": delegate.vm.screenUUID ?? ""])
        }
        for (uuid, window) in delegate.windows {
            windows.append(["windowID": window.windowNumber, "screenUUID": uuid])
        }
        reply(seq: seq, extra: [
            "windows": windows,
            "selectedScreenUUID": BoringViewCoordinator.shared.selectedScreenUUID,
        ])
    }

    // MARK: - Helpers

    private var targetViewModels: [BoringViewModel] {
        guard let delegate = appDelegate else { return [] }
        return delegate.viewModels.isEmpty ? [delegate.vm] : Array(delegate.viewModels.values)
    }

    private var primaryViewModel: BoringViewModel? {
        guard let delegate = appDelegate else { return nil }
        if delegate.viewModels.isEmpty { return delegate.vm }
        let selected = BoringViewCoordinator.shared.selectedScreenUUID
        return delegate.viewModels[selected] ?? delegate.viewModels.values.first
    }

    private func reply(seq: String, extra: [String: Any] = [:]) {
        var payload: [String: Any] = ["seq": seq, "ok": true]
        payload.merge(extra) { _, new in new }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let directory = replyURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: replyURL, options: .atomic)
    }

    private static let deterministicAlbumArt: NSImage = {
        let size = NSSize(width: 300, height: 300)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(red: 0.27, green: 0.27, blue: 0.53, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.white.setFill()
        NSRect(x: 120, y: 120, width: 60, height: 60).fill()
        image.unlockFocus()
        return image
    }()
}

#endif

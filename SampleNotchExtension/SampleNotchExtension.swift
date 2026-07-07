//
//  SampleNotchExtension.swift
//  SampleNotchExtension
//
//  Reference extension for the boring.notch extension point: a notch timer.
//  Idle: renders nothing. Running: a closed-notch countdown activity. The
//  open-notch tab picks a duration, and pauses/stops a running timer. On
//  completion a transient notification shows briefly, then everything
//  collapses back.
//

import BoringNotchKit
import ExtensionFoundation
import ExtensionKit
import SwiftUI

@main
struct SampleExtension: AppExtension {
    var configuration: AppExtensionSceneConfiguration {
        AppExtensionSceneConfiguration(
            SampleScenes(),
            configuration: NotchExtensionConfiguration(clientHandler: SampleClientHandler.shared)
        )
    }

    init() {
        NotchExtensionControl.shared.onControlConnected {
            SampleClientHandler.shared.controlConnected()
        }
    }
}

/// The remote scenes this extension offers to the host.
struct SampleScenes: AppExtensionScene {
    @AppExtensionSceneBuilder
    var body: some AppExtensionScene {
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.activityLeft) {
            EmptyView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.activityRight) {
            EmptyView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.tabMain) {
            TimerTabView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
    }
}

/// Host callbacks + one-time tab registration once the control channel is live.
final class SampleClientHandler: NSObject, NotchExtensionClientXPC, @unchecked Sendable {
    static let shared = SampleClientHandler()
    private let lock = NSLock()
    private var didRegister = false

    func controlConnected() {
        lock.lock()
        let alreadyRegistered = didRegister
        didRegister = true
        lock.unlock()
        guard !alreadyRegistered else { return }

        NotchExtensionControl.shared.registerTabs([
            NotchTabInfo(
                id: "sample.tab",
                label: "Timer",
                icon: "timer"
            )
        ])
    }

    func hostContextDidChange(_ contextJSON: Data) {
        controlConnected()
    }

    func activityDidExpire(_ activityID: String) {}
}

// MARK: - Timer engine

@MainActor
final class TimerEngine: ObservableObject {
    static let shared = TimerEngine()

    enum Phase: Equatable {
        case idle
        case running
        case paused
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var remaining: TimeInterval = 0
    @Published var selectedMinutes: Int = 5

    private var tickTask: Task<Void, Never>?

    private init() {}

    var remainingLabel: String {
        let total = max(0, Int(remaining.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func start() {
        remaining = TimeInterval(selectedMinutes * 60)
        phase = .running
        publishActivity()
        startTicking()
    }

    func pause() {
        guard phase == .running else { return }
        phase = .paused
        tickTask?.cancel()
        publishActivity()
    }

    func resume() {
        guard phase == .paused else { return }
        phase = .running
        publishActivity()
        startTicking()
    }

    func stop() {
        tickTask?.cancel()
        phase = .idle
        remaining = 0
        NotchExtensionControl.shared.withdrawActivity(id: "sample.timer")
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        guard phase == .running else { return }
        remaining -= 1
        if remaining <= 0 {
            finish()
        } else {
            publishActivity()
        }
    }

    private func finish() {
        tickTask?.cancel()
        phase = .idle
        remaining = 0
        Task {
            NotchExtensionControl.shared.withdrawActivity(id: "sample.timer")
            // Standard transient notification: shows briefly, then collapses.
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.timer.done",
                    priority: .notification,
                    durationMs: 3000,
                    rightText: "Timer done!",
                    leftSymbol: "checkmark.circle.fill",
                    prefersDeclarativeRendering: true
                )
            )
        }
    }

    /// Persistent countdown activity, updated once per second.
    private func publishActivity() {
        let label = phase == .paused ? "⏸ \(remainingLabel)" : remainingLabel
        Task {
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.timer",
                    priority: .ambient,
                    rightText: label,
                    leftSymbol: "timer",
                    prefersDeclarativeRendering: true
                )
            )
        }
    }
}

// MARK: - Tab UI

struct TimerTabView: View {
    @ObservedObject var engine = TimerEngine.shared

    var body: some View {
        Group {
            if engine.phase == .idle {
                DurationPickerView()
            } else {
                RunningTimerView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}

private struct DurationPickerView: View {
    @ObservedObject var engine = TimerEngine.shared
    private let presets = [1, 5, 10, 25]

    var body: some View {
        VStack(spacing: 14) {
            Text("Start a timer")
                .font(.headline)
                .foregroundStyle(.white)

            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { minutes in
                    Button {
                        engine.selectedMinutes = minutes
                    } label: {
                        Text("\(minutes)m")
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(
                                    engine.selectedMinutes == minutes
                                        ? Color.accentColor
                                        : Color.white.opacity(0.1)
                                )
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                engine.start()
            } label: {
                Label("Start \(engine.selectedMinutes) min", systemImage: "play.fill")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding()
    }
}

private struct RunningTimerView: View {
    @ObservedObject var engine = TimerEngine.shared

    var body: some View {
        VStack(spacing: 12) {
            Text(engine.remainingLabel)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)

            Text(engine.phase == .paused ? "Paused" : "Running")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    engine.phase == .paused ? engine.resume() : engine.pause()
                } label: {
                    Label(
                        engine.phase == .paused ? "Resume" : "Pause",
                        systemImage: engine.phase == .paused ? "play.fill" : "pause.fill"
                    )
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    engine.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.red.opacity(0.75)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
    }
}

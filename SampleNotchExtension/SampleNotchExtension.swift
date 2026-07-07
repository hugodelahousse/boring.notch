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

    /// The host withdrew the countdown at zero: post the completion
    /// notification. Delivered over XPC, so it wakes the extension process
    /// even if it was suspended during a long timer.
    func activityDidExpire(_ activityID: String) {
        guard activityID.hasSuffix("sample.timer") else { return }
        Task { @MainActor in
            TimerEngine.shared.handleTimerCompleted()
        }
    }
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
    @Published var selectedMinutes: Int = 5
    /// While running: the countdown target. While paused: nil (remaining holds).
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval = 0

    private init() {}

    var remaining: TimeInterval {
        switch phase {
        case .idle: return 0
        case .paused: return pausedRemaining
        case .running: return max(0, endDate?.timeIntervalSinceNow ?? 0)
        }
    }

    var remainingLabel: String {
        let total = max(0, Int(remaining.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func start() {
        beginRunning(duration: TimeInterval(selectedMinutes * 60))
    }

    func pause() {
        guard phase == .running else { return }
        pausedRemaining = remaining
        endDate = nil
        phase = .paused
        Task {
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.timer",
                    priority: .ambient,
                    rightText: "⏸ \(remainingLabel)",
                    leftSymbol: "timer",
                    prefersDeclarativeRendering: true
                )
            )
        }
    }

    func resume() {
        guard phase == .paused else { return }
        beginRunning(duration: pausedRemaining)
    }

    func stop() {
        phase = .idle
        endDate = nil
        NotchExtensionControl.shared.withdrawActivity(id: "sample.timer")
    }

    /// Called when the host reports the countdown activity expired at zero.
    func handleTimerCompleted() {
        guard phase == .running else { return }
        phase = .idle
        endDate = nil
        Task {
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

    /// Posts the countdown ONCE: the host renders the live ticking natively
    /// (timerEndDate) and auto-withdraws at zero (durationMs), notifying us
    /// via activityDidExpire. No per-second traffic, and the countdown keeps
    /// running even if this process is suspended.
    private func beginRunning(duration: TimeInterval) {
        let end = Date.now.addingTimeInterval(duration)
        endDate = end
        phase = .running
        Task {
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.timer",
                    priority: .ambient,
                    durationMs: Int(duration * 1000),
                    leftSymbol: "timer",
                    timerEndDate: end.timeIntervalSince1970,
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
            Group {
                if engine.phase == .running, let end = engine.endDate {
                    Text(timerInterval: Date.now...end, countsDown: true)
                } else {
                    Text(engine.remainingLabel)
                }
            }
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

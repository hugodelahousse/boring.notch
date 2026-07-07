//
//  SampleNotchExtension.swift
//  SampleNotchExtension
//
//  Reference extension for the boring.notch extension point. Doubles as the
//  permanent test fixture: a static closed-notch activity and a trivial tab.
//

import BoringNotchKit
import ExtensionFoundation
import ExtensionKit
import SwiftUI

@main
struct SampleExtension: AppExtension {
    // Scenes provide remote UI (tab content, activity slots); the inner
    // configuration accepts the host's UI-less control connection, over which
    // the extension posts activities and tabs. The extension point declares
    // EXPresentsUserInterface, so the scene configuration is mandatory — the
    // system launches these extensions in UI (viewBridgeUI) mode.
    var configuration: AppExtensionSceneConfiguration {
        AppExtensionSceneConfiguration(
            SampleScenes(),
            configuration: NotchExtensionConfiguration(clientHandler: SampleClientHandler.shared)
        )
    }

    init() {
        NotchExtensionControl.shared.onControlConnected {
            SampleClientHandler.shared.presentInitialContent()
        }
    }
}

/// The remote scenes this extension offers to the host.
struct SampleScenes: AppExtensionScene {
    @AppExtensionSceneBuilder
    var body: some AppExtensionScene {
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.activityLeft) {
            SampleActivityLeftView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.activityRight) {
            SampleActivityRightView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.tabMain) {
            SampleTabView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
    }
}

/// Receives host callbacks; presents the sample activity once connected.
final class SampleClientHandler: NSObject, NotchExtensionClientXPC, @unchecked Sendable {
    static let shared = SampleClientHandler()
    private let presentOnce = NSLock()
    private var didPresent = false

    func presentInitialContent() {
        presentOnce.lock()
        let alreadyPresented = didPresent
        didPresent = true
        presentOnce.unlock()
        guard !alreadyPresented else { return }

        Task {
            NotchExtensionControl.shared.registerTabs([
                NotchTabInfo(
                    id: "sample.tab",
                    label: "Sample",
                    icon: "star.fill"
                )
            ])
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.activity",
                    priority: .ambient,
                    rightText: "Sample",
                    leftSymbol: "star.fill",
                    prefersDeclarativeRendering: true
                )
            )
            await self.notificationLoop()
        }
    }

    /// Demo notification stream: a transient higher-priority activity every
    /// minute with rotating content. Exercises preemption of the persistent
    /// activity, per-activity expiry, and resurfacing.
    private func notificationLoop() async {
        let messages: [(symbol: String, text: String)] = [
            ("bell.fill", "Ding! A notification"),
            ("envelope.fill", "You have mail"),
            ("cloud.rain.fill", "Rain in 10 minutes"),
            ("bolt.fill", "Build finished"),
            ("flame.fill", "Server on fire (jk)"),
        ]
        var index = 0
        while true {
            try? await Task.sleep(for: .seconds(60))
            let message = messages[index % messages.count]
            index += 1
            _ = await NotchExtensionControl.shared.presentActivity(
                NotchActivityRequest(
                    id: "sample.notification",
                    priority: .notification,
                    durationMs: 5000,
                    rightText: message.text,
                    leftSymbol: message.symbol,
                    prefersDeclarativeRendering: true
                )
            )
        }
    }

    func hostContextDidChange(_ contextJSON: Data) {
        presentInitialContent()
    }

    func activityDidExpire(_ activityID: String) {}
}

struct SampleActivityLeftView: View {
    var body: some View {
        Image(systemName: "star.fill")
            .foregroundStyle(.yellow)
    }
}

struct SampleActivityRightView: View {
    var body: some View {
        Text("Sample")
            .font(.caption)
            .foregroundStyle(.white)
    }
}

struct SampleTabView: View {
    @State private var counter = 0

    var body: some View {
        VStack(spacing: 10) {
            Text("Sample extension tab")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Rendered in the extension process")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Clicked \(counter) times") {
                counter += 1
            }
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(0..<200, id: \.self) { index in
                        Text("Row \(index)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 60)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}

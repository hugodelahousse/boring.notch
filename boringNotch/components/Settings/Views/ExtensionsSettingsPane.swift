//
//  ExtensionsSettingsPane.swift
//  boringNotch
//
//  Settings pane listing every registered feature (built-in today,
//  extension-provided later) with a unified enable toggle and a deep link to
//  the feature's own settings pane.
//

import ExtensionKit
import SwiftUI

struct ExtensionsSettingsPane: View {
    @ObservedObject var registry = FeatureRegistry.shared
    @State private var configuredFeatureID: String?

    var body: some View {
        Form {
            Section {
                ForEach(registry.features) { feature in
                    // Extension settings live in their own sidebar section;
                    // the gear here only deep-links built-in panes.
                    FeatureRow(
                        feature: feature,
                        configure: (feature.settingsView == nil || !feature.isBuiltIn)
                            ? nil
                            : { configuredFeatureID = feature.id }
                    )
                }
            } header: {
                Text("Features")
            } footer: {
                Text("Third-party extensions will appear here once installed.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ExtensionBrowserView()
                    .frame(minHeight: 180)
            } header: {
                Text("Installed Extensions")
            } footer: {
                Text("Extensions from other apps must be enabled here before boring.notch can use them.")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: Binding(
            get: { configuredFeatureID != nil },
            set: { if !$0 { configuredFeatureID = nil } }
        )) {
            if let id = configuredFeatureID, let feature = registry.feature(id: id) {
                VStack(spacing: 0) {
                    HStack {
                        Text(feature.name)
                            .font(.headline)
                        Spacer()
                        Button("Done") { configuredFeatureID = nil }
                    }
                    .padding()
                    Divider()
                    feature.settingsView?()
                        .formStyle(.grouped)
                }
                .frame(width: 560, height: 480)
            }
        }
    }
}

/// System-provided browser where users enable/disable extensions contributed
/// by other apps for our extension point.
private struct ExtensionBrowserView: NSViewControllerRepresentable {
    func makeNSViewController(context: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(_ controller: EXAppExtensionBrowserViewController, context: Context) {}
}

private struct FeatureRow: View {
    let feature: NotchFeatureDescriptor
    let configure: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: feature.icon)
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name)
                if let developer = feature.developer {
                    Text(developer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let configure {
                Button {
                    configure()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Configure \(feature.name)")
            }
            if feature.isToggleable {
                Toggle("", isOn: feature.enabledBinding)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
        .padding(.vertical, 2)
    }
}

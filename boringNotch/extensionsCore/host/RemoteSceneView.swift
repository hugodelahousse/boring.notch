//
//  RemoteSceneView.swift
//  boringNotch
//
//  Hosts a SwiftUI scene rendered in an extension's process. The notch chrome
//  stays host-rendered; only the inner content is remote, framed to the size
//  the extension declared.
//

import ExtensionFoundation
import ExtensionKit
import SwiftUI

struct RemoteSceneView: NSViewControllerRepresentable {
    let identity: AppExtensionIdentity
    let sceneID: String

    func makeNSViewController(context: Context) -> EXHostViewController {
        let controller = EXHostViewController()
        controller.configuration = .init(appExtension: identity, sceneID: sceneID)
        controller.placeholderView = NSView()
        return controller
    }

    func updateNSViewController(_ controller: EXHostViewController, context: Context) {
        let configuration = controller.configuration
        if configuration?.appExtension.id != identity.id || configuration?.sceneID != sceneID {
            controller.configuration = .init(appExtension: identity, sceneID: sceneID)
        }
    }
}

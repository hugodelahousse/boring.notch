//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import SwiftUI

struct TabSelectionView: View {
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var registry = FeatureRegistry.shared
    @Namespace var animation
    var body: some View {
        HStack(spacing: 0) {
            ForEach(registry.visibleTabs) { tab in
                    TabButton(label: tab.label, icon: tab.icon, selected: coordinator.currentView == tab.id) {
                        select(tab)
                    }
                    .frame(height: 26)
                    .foregroundStyle(tab.id == coordinator.currentView ? .white : .gray)
                    .background {
                        if tab.id == coordinator.currentView {
                            Capsule()
                                .fill(coordinator.currentView == tab.id ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                        } else {
                            Capsule()
                                .fill(coordinator.currentView == tab.id ? Color(nsColor: .secondarySystemFill) : Color.clear)
                                .matchedGeometryEffect(id: "capsule", in: animation)
                                .hidden()
                        }
                    }
            }
        }
        .clipShape(Capsule())
    }

    /// Records travel direction (by position in the strip) then switches tab,
    /// so the open-notch content slides the matching horizontal way.
    private func select(_ tab: NotchTabDescriptor) {
        let tabs = registry.visibleTabs
        let oldIndex = tabs.firstIndex { $0.id == coordinator.currentView } ?? 0
        let newIndex = tabs.firstIndex { $0.id == tab.id } ?? 0
        coordinator.lastTabSwitchForward = newIndex >= oldIndex
        withAnimation(.smooth) {
            coordinator.currentView = tab.id
        }
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel())
}

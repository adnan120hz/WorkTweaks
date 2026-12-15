// UI only — feature implementation is not included in this public copy.
// Layout and texts mirror the WorkTweaks menu; controls update local state only.

import SwiftUI

struct RootView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { SandboxView() }
                .tabItem { Label("Sandbox", systemImage: "shippingbox") }
                .tag(0)
            NavigationStack { TweaksView() }
                .tabItem { Label("Tweaks", systemImage: "slider.horizontal.3") }
                .tag(1)
            NavigationStack {
                List {
                    Section("Log") {
                        Text("Activity messages from the app appear here.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Log")
            }
            .tabItem { Label("Log", systemImage: "terminal") }
            .tag(2)
        }
    }
}

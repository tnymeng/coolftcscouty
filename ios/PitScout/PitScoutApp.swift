import SwiftUI

@main
struct PitScoutApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(.brand)
        }
        .onChange(of: phase) { _, p in
            if p != .active {
                store.saveNow()
                Task { await Geo.shared.flush() }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            NavigationStack { HomeView().withRoutes() }
                .tabItem { Label("Scout", systemImage: "magnifyingglass") }.tag(AppTab.home)
            NavigationStack { RankingsView().withRoutes() }
                .tabItem { Label("Rankings", systemImage: "list.number") }.tag(AppTab.rankings)
            NavigationStack { EventsView().withRoutes() }
                .tabItem { Label("Events", systemImage: "calendar") }.tag(AppTab.events)
            NavigationStack { MapScreen().withRoutes() }
                .tabItem { Label("Map", systemImage: "map") }.tag(AppTab.map)
            NavigationStack { PitHome().withRoutes() }
                .tabItem { Label("Pit", systemImage: "wrench.and.screwdriver") }.tag(AppTab.pit)
        }
    }
}

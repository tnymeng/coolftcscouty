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
    @State private var homePath: [Route] = []
    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            NavigationStack(path: $homePath) { HomeView().withRoutes() }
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
        .onAppear(perform: applyLaunchOptions)
    }

    /// Launch arguments used by the automated simulator check (and handy for testing):
    /// -startTab rankings|events|map|pit, -startRoute team:N | event:S:CODE | match:S:CODE:ID | pitTeam:N,
    /// -pitEvent CODE -pitSeason S, -myTeam N, -region CODE
    private func applyLaunchOptions() {
        let d = UserDefaults.standard
        if let n = d.string(forKey: "myTeam").flatMap(Int.init) { store.myTeam = n }
        if let r = d.string(forKey: "region"), Regions.all.contains(r) { store.region = r }
        if let code = d.string(forKey: "pitEvent") {
            let s = d.string(forKey: "pitSeason").flatMap(Int.init) ?? store.season
            store.pitEvent = PitEventRef(season: s, code: code, name: code)
        }
        switch d.string(forKey: "startTab") {
        case "rankings": store.tab = .rankings
        case "events": store.tab = .events
        case "map": store.tab = .map
        case "pit": store.tab = .pit
        default: break
        }
        if let r = d.string(forKey: "startRoute") {
            let p = r.split(separator: ":").map(String.init)
            switch p.first {
            case "team" where p.count == 2: if let n = Int(p[1]) { homePath = [.team(n)] }
            case "pitTeam" where p.count == 2: if let n = Int(p[1]) { homePath = [.pitTeam(n)] }
            case "event" where p.count == 3: if let s = Int(p[1]) { homePath = [.event(s, p[2])] }
            case "match" where p.count == 4: if let s = Int(p[1]), let id = Int(p[3]) { homePath = [.match(s, p[2], id, pit: false)] }
            default: break
            }
        }
    }
}

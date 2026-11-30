import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var results: [TeamSearchItem] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var top: [TepRecord] = []
    @State private var topError: String?
    @State private var topLoading = true

    var body: some View {
        List {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Teams") {
                    if searching && results.isEmpty { ProgressView() }
                    if let searchError { Text(searchError).foregroundStyle(.secondary) }
                    ForEach(results) { t in
                        NavigationLink(value: Route.team(t.number)) { TeamRow(number: t.number, name: t.name, sub: t.location?.text) }
                    }
                    if !searching && results.isEmpty && searchError == nil {
                        Text("No teams match “\(query)”\(store.region == "All" ? "" : " in " + Regions.label(store.region)).").foregroundStyle(.secondary)
                    }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Scout any team before alliance selection.").font(.title2.weight(.heavy))
                        Text("Search by number or name. Use the Pit tab at a competition.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    Button { store.tab = .pit } label: {
                        Label(store.pitEvent.map { "Pit mode: \($0.name)" } ?? "Open Pit mode", systemImage: "wrench.and.screwdriver")
                    }
                }
                if !store.watch.isEmpty {
                    Section("Watchlist") {
                        ForEach(store.watch) { w in
                            NavigationLink(value: Route.team(w.number)) {
                                TeamRow(number: w.number, name: w.name, sub: store.tags(w.number).isEmpty ? w.loc : store.tags(w.number).joined(separator: " · "))
                            }
                        }
                    }
                }
                Section("Top teams by OPR · \(Regions.label(store.region))") {
                    if topLoading { ProgressView() }
                    if let topError { Text(topError).foregroundStyle(.secondary) }
                    ForEach(Array(top.prefix(15).enumerated()), id: \.element.teamNumber) { i, r in
                        NavigationLink(value: Route.team(r.teamNumber)) {
                            TeamRow(number: r.teamNumber, name: r.team?.name ?? "", sub: r.team?.location?.text, trailing: fmt(r.stats?.oprTotal), trailingSub: "#\(i + 1)")
                        }
                    }
                    if !topLoading && top.isEmpty && topError == nil {
                        Text("No scored events in \(Regions.label(store.region)) for \(Seasons.name(store.season)) yet.").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Pit Scout")
        .searchable(text: $query, prompt: "Team number or name")
        .keyboardType(.default)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FiltersMenu() } }
        .task(id: query + store.region) { await search() }
        .task(id: "\(store.season)-\(store.region)") { await loadTop() }
        .refreshable { await loadTop() }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { results = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        searching = true; searchError = nil
        do {
            var list = try await Repo.search(q, region: store.region)
            if let n = Int(q) { list.sort { ($0.number == n ? 0 : 1) < ($1.number == n ? 0 : 1) } }
            if !Task.isCancelled { results = Array(list.prefix(12)) }
        } catch { if !Task.isCancelled { searchError = error.localizedDescription } }
        searching = false
    }

    private func loadTop() async {
        topLoading = true; topError = nil
        do {
            let r = try await Repo.bestRecords(store.season, region: store.region, maxPages: 1)
            top = r.rows.sorted { ($0.stats?.oprTotal ?? -1) > ($1.stats?.oprTotal ?? -1) }
        } catch { topError = error.localizedDescription }
        topLoading = false
    }
}

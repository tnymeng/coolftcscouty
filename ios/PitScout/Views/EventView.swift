import SwiftUI

enum EventTab: String, CaseIterable, Identifiable { case teams = "Teams", matches = "Matches", awards = "Awards"; var id: String { rawValue } }
enum EventTeamSort: String, CaseIterable, Identifiable { case rank = "Event rank", seasonOpr = "Season OPR", eventOpr = "Event OPR", number = "Team number"; var id: String { rawValue } }

struct EventView: View {
    @Environment(AppStore.self) private var store
    let season: Int
    let code: String
    @State private var ev: EventDetail?
    @State private var error: String?
    @State private var tab: EventTab = .teams
    @State private var sort: EventTeamSort = .rank
    @State private var teamFilter = ""
    @State private var updated: Date?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let ev { content(ev) } else { LoadState(error: error) { Task { await load(fresh: true) } } }
            }
            .padding(16)
        }
        .background(Color.screen)
        .navigationTitle(ev?.name ?? code)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(fresh: false); await liveLoop() }
        .refreshable { await load(fresh: true) }
    }

    @ViewBuilder func content(_ ev: EventDetail) -> some View {
        Card {
            HStack { Text(ev.code).font(.caption.monospaced().weight(.bold)).foregroundStyle(.secondary); StatusBadge(status: ev.status) }
            Text(ev.name).font(.title2.weight(.heavy))
            Text("\(dateRange(ev.start, ev.end)) · \(typeLabel(ev.type))").foregroundStyle(.secondary)
            Text([ev.location?.venue, ev.location?.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button {
                    store.pitEvent = PitEventRef(season: season, code: ev.code, name: ev.name)
                    store.tab = .pit
                } label: { Label("Use in Pit mode", systemImage: "wrench.and.screwdriver") }
                .buttonStyle(.borderedProminent).tint(.good)
                if let s = ev.liveStreamURL, s.hasPrefix("https://"), let u = URL(string: s) { Link(destination: u) { Label("Stream", systemImage: "play.tv") }.buttonStyle(.bordered) }
                if let u = URL(string: "https://ftcscout.org/events/\(season)/\(ev.code)") { Link("FTCScout", destination: u).buttonStyle(.bordered) }
            }
            if ev.status == .live { Text(updated.map { "Live · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? "Live · updates every minute").font(.caption).foregroundStyle(Color.good) }
        }
        summary(ev)
        Picker("Section", selection: $tab) { ForEach(EventTab.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
        switch tab {
        case .teams: teams(ev)
        case .matches: matches(ev)
        case .awards: awards(ev)
        }
    }

    func summary(_ ev: EventDetail) -> some View {
        let played = ev.matches.filter(\.played).count
        let seeded = ev.teams.filter { $0.stats != nil }.min { ($0.stats?.rank ?? 999) < ($1.stats?.rank ?? 999) }
        let withOpr = ev.teams.compactMap { $0.team?.quickStats?.tot.value }
        let strongest = ev.teams.max { ($0.team?.quickStats?.tot.value ?? -1) < ($1.team?.quickStats?.tot.value ?? -1) }
        return Card { LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            StatTile(label: "Teams", value: "\(ev.teams.count)", sub: "registered")
            StatTile(label: "Matches played", value: "\(played)", sub: "of \(ev.matches.count) scheduled")
            StatTile(label: "Top seed", value: seeded.map { String($0.teamNumber) } ?? "—", sub: seeded?.team?.name ?? "Not ranked yet")
            StatTile(label: "Strongest (OPR)", value: strongest?.team?.quickStats != nil ? String(strongest!.teamNumber) : "—", sub: strongest?.team?.quickStats.map { "\(strongest?.team?.name ?? "") · \(fmt($0.tot.value))" } ?? "No data yet")
            StatTile(label: "Field avg OPR", value: withOpr.isEmpty ? "—" : fmt(withOpr.reduce(0, +) / Double(withOpr.count)), sub: "\(withOpr.count) of \(ev.teams.count) have played")
        } }
    }

    @ViewBuilder func teams(_ ev: EventDetail) -> some View {
        let anyRank = ev.teams.contains { $0.stats != nil }
        let f = teamFilter.trimmingCharacters(in: .whitespaces).lowercased()
        let list = ev.teams.filter { f.isEmpty || String($0.teamNumber).contains(f) || ($0.team?.name ?? "").lowercased().contains(f) }
            .sorted { a, b in
                switch (anyRank ? sort : (sort == .rank || sort == .eventOpr ? .seasonOpr : sort)) {
                case .rank: return (a.stats?.rank ?? 999) < (b.stats?.rank ?? 999)
                case .seasonOpr: return (a.team?.quickStats?.tot.value ?? -1) > (b.team?.quickStats?.tot.value ?? -1)
                case .eventOpr: return (a.stats?.oprTotal ?? -1) > (b.stats?.oprTotal ?? -1)
                case .number: return a.teamNumber < b.teamNumber
                }
            }
        Card {
            HStack {
                TextField("Filter teams", text: $teamFilter).textFieldStyle(.roundedBorder)
                Menu { Picker("Sort", selection: $sort) { ForEach(EventTeamSort.allCases) { Text($0.rawValue).tag($0) } } } label: { Image(systemName: "arrow.up.arrow.down.circle").font(.title2) }
            }
            ForEach(list) { t in
                NavigationLink(value: Route.team(t.teamNumber)) { EventTeamCell(t: t) }.buttonStyle(.plain)
                Divider()
            }
        }
    }

    @ViewBuilder func matches(_ ev: EventDetail) -> some View {
        let me = store.myTeam
        let n = Int(teamFilter)
        let ms = ev.sortedMatches.filter { n == nil || $0.has(n!) }
        let next = ms.first { !$0.played }
        let calls = ms.map { MatchModel($0, opr: ev.oprOf).predictionRight }.compactMap { $0 }
        TextField("Show one team’s matches (team number)", text: $teamFilter).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
        if ms.isEmpty {
            Card { Text(ev.matches.isEmpty ? "The match schedule hasn’t been published yet. It usually appears the morning of the event." : "No matches for that team.").foregroundStyle(.secondary) }
        } else {
            Text("Predicted scores add up season OPR (small number under each team).\(calls.isEmpty ? "" : " Predictions picked the winner in \(calls.filter { $0 }.count) of \(calls.count) played matches.")")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            LazyVStack(spacing: 8) {
                ForEach(ms) { m in
                    NavigationLink(value: Route.match(season, ev.code, m.id, pit: false)) { MatchRow(event: ev, match: m, me: me, focus: n, isNext: m.id == next?.id) }.buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder func awards(_ ev: EventDetail) -> some View {
        let list = ev.awards.filter { $0.teamNumber != nil }.sorted { $0.type == $1.type ? $0.placement < $1.placement : $0.type < $1.type }
        Card {
            if list.isEmpty { Text("No awards posted yet.").foregroundStyle(.secondary) }
            ForEach(Array(list.enumerated()), id: \.offset) { _, a in
                NavigationLink(value: Route.team(a.teamNumber ?? 0)) {
                    HStack {
                        Image(systemName: a.placement > 1 ? "medal" : "trophy.fill").foregroundStyle(Color.brand)
                        VStack(alignment: .leading) {
                            Text(awardName(a.type) + (a.placement > 1 ? " · \(ordinal(a.placement))" : "")).font(.body.weight(.semibold))
                            Text(verbatim: "\(a.teamNumber ?? 0) \(ev.team(a.teamNumber ?? 0)?.team?.name ?? "")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }.buttonStyle(.plain)
            }
        }
    }

    private func load(fresh: Bool) async {
        do {
            let e = try await Repo.event(season, code, fresh: fresh)
            if let e { ev = e; updated = Date(); error = nil } else { error = "No event \(code) in \(Seasons.name(season)). Check the season menu." }
        } catch { if ev == nil { self.error = error.localizedDescription } }
    }

    /// Refresh every minute while the event is live.
    private func liveLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            if Task.isCancelled { return }
            if ev?.status == .live { await load(fresh: true) }
        }
    }
}

struct EventTeamCell: View {
    @Environment(AppStore.self) private var store
    let t: EventTeam
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(t.teamNumber)).font(.system(.headline, design: .monospaced)).foregroundStyle(Color.brand)
                Text(t.team?.name ?? "").font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                if let r = t.stats?.rank { Text("#\(r)").font(.headline.monospaced()).foregroundStyle(r <= 4 ? Color.brand : .primary) }
            }
            if !store.tags(t.teamNumber).isEmpty { Text(store.tags(t.teamNumber).joined(separator: " · ")).font(.caption).foregroundStyle(Color.brand) }
            HStack(spacing: 0) {
                mini("Record", t.stats?.record ?? "—")
                mini("Event OPR", fmt(t.stats?.oprTotal))
                mini("Season", fmt(t.team?.quickStats?.tot.value))
                mini("World", t.team?.quickStats.map { "#\($0.tot.rank)" } ?? "—")
                mini("Auto", fmt(t.team?.quickStats?.auto.value))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
    func mini(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(l.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            Text(v).font(.system(.caption, design: .monospaced))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

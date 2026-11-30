import SwiftUI
import UniformTypeIdentifiers

enum PitTab: String, CaseIterable, Identifiable { case teams = "Teams", schedule = "Schedule", picks = "Pick list", data = "Export"; var id: String { rawValue } }
enum PitFilter: String, CaseIterable, Identifiable { case all = "All", todo = "To scout", done = "Scouted"; var id: String { rawValue } }
enum PitSort: String, CaseIterable, Identifiable { case number = "Team number", opr = "Season OPR", rank = "Event rank", rating = "Pit rating"; var id: String { rawValue } }

/// Pit tab root: choose an event, then the event dashboard.
struct PitHome: View {
    @Environment(AppStore.self) private var store
    @State private var choosing = false
    var body: some View {
        Group {
            if let pe = store.pitEvent, !choosing { PitDashboard(pe: pe, choose: { choosing = true }) }
            else { PitChooseView(done: { choosing = false }) }
        }
    }
}

struct PitChooseView: View {
    @Environment(AppStore.self) private var store
    var done: () -> Void
    @State private var teamText = ""
    @State private var mine: [EventLite] = []
    @State private var mineMsg: String?
    @State private var upcoming: [EventLite] = []
    @State private var filter = ""
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        List {
            Section {
                Text("At a competition? Pick your event, then visit pits team by team. Everything you enter saves on this iPhone right away, even without signal.").font(.subheadline).foregroundStyle(.secondary)
                if let pe = store.pitEvent { Button("Continue: \(pe.name)") { done() }.bold() }
            }
            Section("Find my team’s events") {
                HStack {
                    TextField("Your team number", text: $teamText).keyboardType(.numberPad)
                    Button("Show") { Task { await loadMine() } }.buttonStyle(.borderedProminent)
                }
                if let mineMsg { Text(mineMsg).foregroundStyle(.secondary) }
                ForEach(mine) { e in pickButton(e) }
            }
            Section("Upcoming & live · \(Regions.label(store.region))") {
                TextField("Search by name, city or code", text: $filter)
                if loading || error != nil { LoadState(error: error) { Task { await loadUpcoming() } } }
                let f = filter.lowercased()
                ForEach(upcoming.filter { f.isEmpty || $0.name.lowercased().contains(f) || ($0.code ?? "").lowercased().contains(f) || ($0.location?.text ?? "").lowercased().contains(f) }.prefix(80)) { e in pickButton(e) }
            }
        }
        .navigationTitle("Pit mode")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FiltersMenu() } }
        .task(id: "\(store.season)-\(store.region)") { await loadUpcoming() }
        .task { if let n = store.myTeam { teamText = String(n); await loadMine() } }
    }

    func pickButton(_ e: EventLite) -> some View {
        Button {
            store.pitEvent = PitEventRef(season: store.season, code: e.code ?? "", name: e.name)
            done()
        } label: { EventCell(e: e) }.foregroundStyle(.primary)
    }

    private func loadMine() async {
        guard let n = Int(teamText), n > 0 else { return }
        store.myTeam = n
        mineMsg = nil
        do {
            mine = try await Repo.teamEvents(n, store.season).sorted { ($0.start ?? "") < ($1.start ?? "") }
            if mine.isEmpty { mineMsg = "Team \(n) isn’t registered for any \(Seasons.name(store.season)) events yet." }
        } catch { mineMsg = error.localizedDescription }
    }
    private func loadUpcoming() async {
        loading = true; error = nil
        do {
            let skip: Set<String> = ["Kickoff", "Workshop", "VolunteerSignup", "DemoExhibition"]
            upcoming = try await Repo.events(store.season, region: store.region, type: "All")
                .filter { $0.status != .done && !skip.contains($0.type ?? "") }
                .sorted { ($0.start ?? "") < ($1.start ?? "") }
        } catch { self.error = error.localizedDescription }
        loading = false
    }
}

struct PitDashboard: View {
    @Environment(AppStore.self) private var store
    let pe: PitEventRef
    var choose: () -> Void
    @State private var ev: EventDetail?
    @State private var error: String?
    @State private var tab: PitTab = .teams
    @State private var myTeamText = ""
    @State private var updated: Date?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let ev { content(ev) } else { LoadState(error: error) { Task { await load(fresh: true) } } }
            }.padding(16)
        }
        .background(Color.screen)
        .navigationTitle("Pit mode")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Change event", systemImage: "arrow.left.arrow.right", action: choose)
                    Button("Refresh live data", systemImage: "arrow.clockwise") { Task { await load(fresh: true) } }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task(id: pe.code) {
            myTeamText = store.myTeam.map(String.init) ?? ""
            await load(fresh: false)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if ev?.status == .live { await load(fresh: true) }
            }
        }
        .refreshable { await load(fresh: true) }
        .tint(.good)
    }

    private func load(fresh: Bool) async {
        do {
            if let e = try await Repo.event(pe.season, pe.code, fresh: fresh) { ev = e; updated = Date(); error = nil }
            else { error = "Event \(pe.code) wasn’t found. Choose another event." }
        } catch { if ev == nil { self.error = error.localizedDescription } }
    }

    @ViewBuilder func content(_ ev: EventDetail) -> some View {
        let done = ev.teams.filter { store.pitDone($0.teamNumber, pe.season) }.count
        Card {
            HStack { Text(ev.name).font(.title3.weight(.heavy)); Spacer(); StatusBadge(status: ev.status) }
            Text("\(dateRange(ev.start, ev.end)) · \(ev.location?.text ?? "")").font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Text("Your team").font(.subheadline)
                TextField("e.g. 19234", text: $myTeamText).keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(maxWidth: 120)
                    .onChange(of: myTeamText) { _, v in store.myTeam = Int(v) }
                Spacer()
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(done)").font(.title.monospaced().bold())
                Text("/ \(ev.teams.count) pit-scouted").foregroundStyle(.secondary)
            }
            ProgressView(value: ev.teams.isEmpty ? 0 : Double(done) / Double(ev.teams.count)).tint(.good)
            if ev.status == .live { Text(updated.map { "Live · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? "Live").font(.caption).foregroundStyle(Color.good) }
        }
        if let me = store.myTeam, tab != .data { NextMatchCard(event: ev, team: me, title: "Your next match", season: pe.season, pit: true) }
        Picker("Section", selection: $tab) { ForEach(PitTab.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
        switch tab {
        case .teams: PitTeamsList(ev: ev, season: pe.season)
        case .schedule: PitSchedule(ev: ev, season: pe.season)
        case .picks: PicksList(ev: ev, season: pe.season)
        case .data: PitDataView(ev: ev, season: pe.season)
        }
    }
}

struct PitTeamsList: View {
    @Environment(AppStore.self) private var store
    let ev: EventDetail
    let season: Int
    @State private var filter: PitFilter = .all
    @State private var sort: PitSort = .number
    @State private var q = ""

    var body: some View {
        let f = q.lowercased()
        let me = store.myTeam
        let list = ev.teams
            .filter { filter == .all || store.pitDone($0.teamNumber, season) == (filter == .done) }
            .filter { f.isEmpty || String($0.teamNumber).contains(f) || ($0.team?.name ?? "").lowercased().contains(f) }
            .sorted { a, b in
                switch sort {
                case .number: return a.teamNumber < b.teamNumber
                case .opr: return (a.team?.quickStats?.tot.value ?? -1) > (b.team?.quickStats?.tot.value ?? -1)
                case .rank: return (a.stats?.rank ?? 999) < (b.stats?.rank ?? 999)
                case .rating: return (store.pit(a.teamNumber, season)["rating"]?.int ?? 0) > (store.pit(b.teamNumber, season)["rating"]?.int ?? 0)
                }
            }
        VStack(spacing: 10) {
            HStack {
                TextField("Find a team", text: $q).textFieldStyle(.roundedBorder)
                Menu { Picker("Sort", selection: $sort) { ForEach(PitSort.allCases) { Text($0.rawValue).tag($0) } } } label: { Image(systemName: "arrow.up.arrow.down.circle").font(.title2) }
            }
            Picker("Filter", selection: $filter) { ForEach(PitFilter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            if ev.teams.isEmpty { Card { Text("No teams are registered yet. Check back closer to the event.").foregroundStyle(.secondary) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                ForEach(list) { t in
                    NavigationLink(value: Route.pitTeam(t.teamNumber)) { PitCard(t: t, ev: ev, season: season, isMe: t.teamNumber == me) }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct PitCard: View {
    @Environment(AppStore.self) private var store
    let t: EventTeam
    let ev: EventDetail
    let season: Int
    let isMe: Bool
    var body: some View {
        let done = store.pitDone(t.teamNumber, season)
        let rating = store.pit(t.teamNumber, season)["rating"]?.int ?? 0
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(String(t.teamNumber)).font(.system(.title2, design: .monospaced).bold())
                Spacer()
                Text(isMe ? "YOU" : done ? "✓ SCOUTED" : "TO SCOUT").font(.system(size: 9, weight: .heavy))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .foregroundStyle(isMe ? Color.brand : done ? Color.good : .secondary)
                    .background((isMe ? Color.brand : done ? Color.good : Color.gray).opacity(0.14), in: Capsule())
            }
            Text(t.team?.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(t.team?.quickStats.map { "OPR \(fmt($0.tot.value)) · #\($0.tot.rank) world" } ?? "No OPR yet").font(.caption).foregroundStyle(.secondary)
            if let s = t.stats { Text("Rank #\(s.rank) here · \(s.record)").font(.caption).foregroundStyle(.secondary) }
            if let line = nextMatchLine(ev, t.teamNumber) { Text(line).font(.caption.monospaced()).foregroundStyle(.secondary) }
            if rating > 0 { Text(String(repeating: "★", count: rating) + String(repeating: "☆", count: 5 - rating)).font(.caption).foregroundStyle(Color.brand) }
            if !store.tags(t.teamNumber).isEmpty { Text(store.tags(t.teamNumber).joined(separator: " · ")).font(.caption2).foregroundStyle(Color.brand).lineLimit(2) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .background(isMe ? Color.brand.opacity(0.12) : Color.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) { Rectangle().fill(done ? Color.good : Color.gray.opacity(0.3)).frame(width: 5).clipShape(RoundedRectangle(cornerRadius: 2)) }
    }
}

struct PitSchedule: View {
    @Environment(AppStore.self) private var store
    let ev: EventDetail
    let season: Int
    @State private var onlyMine = true
    @State private var teamText = ""
    var body: some View {
        let me = store.myTeam
        let other = Int(teamText)
        let ms = ev.sortedMatches.filter { m in
            if let other { return m.has(other) }
            if onlyMine, let me { return m.has(me) }
            return true
        }
        let next = ms.first { !$0.played }
        VStack(spacing: 10) {
            if me != nil { Picker("Matches", selection: $onlyMine) { Text("All matches").tag(false); Text(verbatim: "Team \(me ?? 0)").tag(true) }.pickerStyle(.segmented) }
            TextField("Or any team’s matches (team number)", text: $teamText).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
            if ms.isEmpty {
                Card { Text(ev.matches.isEmpty ? "The match schedule hasn’t been published yet. It usually appears the morning of the event." : "No matches for that team.").foregroundStyle(.secondary) }
            } else {
                Text("Small number = season OPR · ✓ = you’ve pit-scouted them · tap a match for the preview.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                LazyVStack(spacing: 8) {
                    ForEach(ms) { m in
                        NavigationLink(value: Route.match(season, ev.code, m.id, pit: true)) {
                            MatchRow(event: ev, match: m, me: me, focus: other, pitSeason: season, isNext: m.id == next?.id)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct PicksList: View {
    @Environment(AppStore.self) private var store
    let ev: EventDetail
    let season: Int
    @State private var order: [Int] = []
    @State private var status: [Int: String] = [:]
    @State private var by = "opr"
    @State private var hidePicked = false

    static let bases: [(String, String)] = [("opr", "Season OPR"), ("auto", "Auto"), ("dc", "TeleOp"), ("eg", "Endgame"), ("rating", "Pit rating"), ("rank", "Event rank")]

    func metric(_ n: Int, _ b: String) -> Double? {
        let q = ev.team(n)?.team?.quickStats
        switch b {
        case "auto": return q?.auto.value
        case "dc": return q?.dc.value
        case "eg": return q?.eg.value
        case "rating": return store.pit(n, season)["rating"]?.double
        case "rank": return ev.team(n)?.stats.map { -Double($0.rank) }
        default: return q?.tot.value
        }
    }

    var body: some View {
        let me = store.myTeam
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu {
                    ForEach(Self.bases, id: \.0) { b in Button(b.1) { by = b.0; order = ev.teams.map(\.teamNumber).sorted { (metric($0, b.0) ?? -1e9) > (metric($1, b.0) ?? -1e9) }; save() } }
                } label: { Label("Start from: \(Self.bases.first { $0.0 == by }?.1 ?? "OPR")", systemImage: "arrow.up.arrow.down") }
                Spacer()
                Toggle("Hide picked", isOn: $hidePicked).fixedSize()
            }.font(.subheadline)
            Text("Drag to reorder. Swipe or tap to mark teams Picked or DNP during alliance selection.").font(.caption).foregroundStyle(.secondary)
            List {
                ForEach(order.filter { !hidePicked || status[$0] != "picked" }, id: \.self) { n in
                    pickRow(n, me: me)
                        .swipeActions(edge: .trailing) {
                            Button(status[n] == "picked" ? "Unpick" : "Picked") { toggle(n, "picked") }.tint(.gray)
                            Button(status[n] == "dnp" ? "Clear" : "DNP") { toggle(n, "dnp") }.tint(.red)
                        }
                }
                .onMove { from, to in
                    var visible = order.filter { !hidePicked || status[$0] != "picked" }
                    visible.move(fromOffsets: from, toOffset: to)
                    let hidden = order.filter { hidePicked && status[$0] == "picked" }
                    order = visible + hidden
                    save()
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .frame(minHeight: CGFloat(Swift.max(order.count, 1)) * 74)
            .scrollDisabled(true)
        }
        .onAppear(perform: loadPicks)
    }

    func pickRow(_ n: Int, me: Int?) -> some View {
        let t = ev.team(n), q = t?.team?.quickStats, st = status[n] ?? ""
        let pos = order.prefix { $0 != n }.filter { status[$0] != "picked" && status[$0] != "dnp" && $0 != me }.count + 1
        let maxOpr = Swift.max(1, ev.teams.compactMap { $0.team?.quickStats?.tot.value }.max() ?? 1)
        let rating = store.pit(n, season)["rating"]?.int ?? 0
        return HStack(spacing: 10) {
            Text(st.isEmpty && n != me ? "\(pos)" : "–").font(.headline.monospaced()).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(String(n)).font(.headline.monospaced()).foregroundStyle(Color.brand)
                    Text((t?.team?.name ?? "") + (n == me ? " (you)" : "")).font(.subheadline.weight(.semibold)).strikethrough(st == "picked").lineLimit(1)
                }
                Text("OPR \(fmt(q?.tot.value))\(t?.stats.map { " · rank #\($0.rank)" } ?? "")\(rating > 0 ? " · " + String(repeating: "★", count: rating) : "")").font(.caption).foregroundStyle(.secondary)
                if let q {
                    GeometryReader { g in
                        HStack(spacing: 0) {
                            Rectangle().fill(Color.brand).frame(width: g.size.width * Swift.max(0, q.auto.value) / maxOpr)
                            Rectangle().fill(Color.blueAlliance).frame(width: g.size.width * Swift.max(0, q.dc.value) / maxOpr)
                            Rectangle().fill(Color.good).frame(width: g.size.width * Swift.max(0, q.eg.value) / maxOpr)
                            Spacer(minLength: 0)
                        }
                    }.frame(height: 6).clipShape(Capsule())
                }
            }
            Spacer()
            if st == "dnp" { Text("DNP").font(.caption.bold()).foregroundStyle(.red) }
            if st == "picked" { Text("Picked").font(.caption.bold()).foregroundStyle(.secondary) }
        }
        .opacity(st == "picked" ? 0.45 : 1)
        .listRowBackground(st == "dnp" ? Color.red.opacity(0.1) : n == me ? Color.brand.opacity(0.1) : Color.clear)
        .contextMenu {
            Button("Picked", systemImage: "checkmark") { toggle(n, "picked") }
            Button("Do not pick", systemImage: "xmark") { toggle(n, "dnp") }
        }
    }

    func toggle(_ n: Int, _ s: String) { status[n] = status[n] == s ? nil : s; save() }
    func save() { store.setPicks(season, ev.code, order: order, status: status, by: by) }
    func loadPicks() {
        let all = ev.teams.map(\.teamNumber)
        if let p = store.picks(season, ev.code) {
            order = p.order.filter { all.contains($0) } + all.filter { !p.order.contains($0) }
            status = p.status; by = p.by
        } else {
            order = all.sorted { (metric($0, "opr") ?? -1e9) > (metric($1, "opr") ?? -1e9) }
        }
    }
}

struct PitDataView: View {
    @Environment(AppStore.self) private var store
    let ev: EventDetail
    let season: Int
    @State private var importing = false
    @State private var pasted = ""
    @State private var message: String?
    @State private var csvURL: URL?
    @State private var jsonURL: URL?

    var body: some View {
        let scouted = ev.teams.filter { store.hasPit($0.teamNumber, season) }.count
        VStack(spacing: 16) {
            Card(title: "Export") {
                Text("\(scouted) of \(ev.teams.count) teams at this event have pit data on this iPhone.").font(.subheadline)
                if let csvURL { ShareLink(item: csvURL) { Label("Share spreadsheet (.csv)", systemImage: "tablecells") }.buttonStyle(.borderedProminent) }
                if let jsonURL { ShareLink(item: jsonURL) { Label("Share backup (.json)", systemImage: "square.and.arrow.up") }.buttonStyle(.bordered) }
                Text("The spreadsheet has this event’s teams with season stats and your pit answers. The backup has everything you’ve scouted, including photos, notes and pick lists, and works with the Pit Scout website too.").font(.caption).foregroundStyle(.secondary)
            }
            Card(title: "Combine data from other scouts") {
                Text("Each scout shares their backup with one person, who imports them all here. For each team, the most recently edited version wins.").font(.caption).foregroundStyle(.secondary)
                Button { importing = true } label: { Label("Import backup file", systemImage: "square.and.arrow.down") }.buttonStyle(.borderedProminent)
                TextField("…or paste backup text here", text: $pasted, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
                if !pasted.isEmpty { Button("Import pasted text") { run(Data(pasted.utf8)) }.buttonStyle(.bordered) }
                if let message { Text(message).font(.subheadline).foregroundStyle(message.hasPrefix("Imported") ? Color.good : Color.red) }
            }
        }
        .task { makeFiles() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .data]) { result in
            switch result {
            case .success(let url):
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url) { run(d) } else { message = "Couldn’t read that file." }
            case .failure(let e): message = e.localizedDescription
            }
        }
    }

    func run(_ d: Data) {
        do {
            let r = try store.importBackup(d)
            message = "Imported: \(r.added) new, \(r.updated) updated, \(r.kept) already up to date."
            pasted = ""; makeFiles()
        } catch { message = error.localizedDescription }
    }

    func makeFiles() {
        let dir = FileManager.default.temporaryDirectory
        let csv = dir.appendingPathComponent("pit-scout-\(ev.code).csv")
        try? csvText().data(using: .utf8)?.write(to: csv)
        csvURL = csv
        let day = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let js = dir.appendingPathComponent("pit-scout-backup-\(ev.code)-\(day).json")
        try? store.backupData().write(to: js)
        jsonURL = js
    }

    func csvText() -> String {
        func cell(_ v: String) -> String { v.contains(",") || v.contains("\"") || v.contains("\n") ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v }
        func num(_ v: Double?) -> String { v.map { fmt($0) } ?? "" }
        let fields = PitForms.fields(season).filter { $0.kind != .photo }
        var lines = [(["Team", "Name", "Location", "Season OPR", "World rank", "Auto OPR", "TeleOp OPR", "Endgame OPR", "Event rank", "Record", "Scouted"] + fields.map(\.label) + ["Tags", "Scout notes", "Last edited"]).map(cell).joined(separator: ",")]
        for t in ev.teams.sorted(by: { $0.teamNumber < $1.teamNumber }) {
            let q = t.team?.quickStats, d = store.pit(t.teamNumber, season), note = store.note(t.teamNumber)
            let edited = d["updated"]?.double.map { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .shortened) } ?? ""
            var row = [String(t.teamNumber), t.team?.name ?? "", t.team?.location?.text ?? "", num(q?.tot.value), q.map { String($0.tot.rank) } ?? "", num(q?.auto.value), num(q?.dc.value), num(q?.eg.value), t.stats.map { String($0.rank) } ?? "", t.stats?.record ?? "", d["done"]?.bool == true ? "yes" : "no"]
            row += fields.map { f in f.kind == .stars ? (d[f.key]?.int.map { "\($0)/5" } ?? "") : (d[f.key]?.display ?? "") }
            row += [note.tags.joined(separator: "; "), note.text, edited]
            lines.append(row.map(cell).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\n")
    }
}

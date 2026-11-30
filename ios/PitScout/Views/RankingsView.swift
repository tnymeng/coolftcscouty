import SwiftUI

struct RankRow: Identifiable, Hashable {
    let n: Int
    let name: String
    let loc: String
    let opr: Double?
    let auto: Double?
    let dc: Double?
    let avg: Double?
    let max: Double?
    let winPct: Double?
    let record: String
    let evRank: Int?
    var pos = 0
    var id: Int { n }
}

enum RankSort: String, CaseIterable, Identifiable {
    case opr = "OPR", auto = "Auto", dc = "TeleOp", avg = "Avg score", max = "High score", win = "Win %", evRank = "Event rank", number = "Team number"
    var id: String { rawValue }
}

struct RankingsView: View {
    @Environment(AppStore.self) private var store
    @State private var rows: [RankRow] = []
    @State private var loading = true
    @State private var error: String?
    @State private var progress = ""
    @State private var filter = ""
    @State private var sort: RankSort = .opr
    @State private var truncated = false

    var shown: [RankRow] {
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let list = f.isEmpty ? rows : rows.filter { String($0.n).contains(f) || $0.name.lowercased().contains(f) || $0.loc.lowercased().contains(f) }
        func key(_ r: RankRow) -> Double? {
            switch sort {
            case .opr: return r.opr
            case .auto: return r.auto
            case .dc: return r.dc
            case .avg: return r.avg
            case .max: return r.max
            case .win: return r.winPct
            case .evRank: return r.evRank.map { -Double($0) }
            case .number: return -Double(r.n)
            }
        }
        return list.sorted { (key($0) ?? -.infinity) > (key($1) ?? -.infinity) }
    }

    var body: some View {
        List {
            if loading || error != nil {
                LoadState(error: error) { Task { await load() } }
                if loading && !progress.isEmpty { Text(progress).font(.caption).foregroundStyle(.secondary) }
            } else if rows.isEmpty {
                ContentUnavailableView("No rankings yet", systemImage: "list.number", description: Text("No scored events in \(Regions.label(store.region)) for \(Seasons.name(store.season)). Pick another region or season."))
            } else {
                Section {
                    ForEach(shown.prefix(500)) { r in
                        NavigationLink(value: Route.team(r.n)) { RankCell(r: r, sort: sort) }
                    }
                } header: {
                    Text("\(rows.count) teams · best event each\(truncated ? " · top 2,000 results" : "")")
                }
            }
        }
        .navigationTitle("Rankings")
        .searchable(text: $filter, prompt: "Filter by number, name or city")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Sort by", selection: $sort) { ForEach(RankSort.allCases) { Text($0.rawValue).tag($0) } }
                } label: { Label("Sort: \(sort.rawValue)", systemImage: "arrow.up.arrow.down").labelStyle(.titleAndIcon).font(.subheadline) }
            }
            ToolbarItem(placement: .topBarTrailing) { FiltersMenu() }
        }
        .task(id: "\(store.season)-\(store.region)") { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true; error = nil; progress = ""
        do {
            let r = try await Repo.bestRecords(store.season, region: store.region, maxPages: 40) { d, n in
                Task { @MainActor in progress = "Loading \(d) of \(n)…" }
            }
            var out = r.rows.map { x -> RankRow in
                let s = x.stats
                let n = (s?.wins ?? 0) + (s?.losses ?? 0) + (s?.ties ?? 0)
                return RankRow(n: x.teamNumber, name: x.team?.name ?? "", loc: x.team?.location?.text ?? "", opr: s?.oprTotal, auto: s?.opr("autoPoints"), dc: s?.opr("dcPoints"),
                               avg: s?.avg("totalPointsNp"), max: s?.max?["totalPointsNp"] ?? nil, winPct: n > 0 ? (Double(s?.wins ?? 0) + Double(s?.ties ?? 0) / 2) / Double(n) : nil,
                               record: s?.record ?? "", evRank: s?.rank)
            }
            out.sort { ($0.opr ?? -1) > ($1.opr ?? -1) }
            for i in out.indices { out[i].pos = i + 1 }
            rows = out; truncated = r.truncated
        } catch { self.error = error.localizedDescription }
        loading = false
    }
}

struct RankCell: View {
    @Environment(AppStore.self) private var store
    let r: RankRow
    let sort: RankSort
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("#\(r.pos)").font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                Text(String(r.n)).font(.system(.headline, design: .monospaced)).foregroundStyle(Color.brand)
                Text(r.name).font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                if store.isWatched(r.n) { Image(systemName: "star.fill").foregroundStyle(Color.brand).font(.caption) }
            }
            Text(r.loc + (store.tags(r.n).isEmpty ? "" : " · " + store.tags(r.n).joined(separator: ", "))).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 0) {
                cell("OPR", fmt(r.opr), sort == .opr)
                cell("Auto", fmt(r.auto), sort == .auto)
                cell("TeleOp", fmt(r.dc), sort == .dc)
                cell("Avg", fmt(r.avg), sort == .avg)
                cell("Win", r.winPct.map { "\(Int(($0 * 100).rounded()))%" } ?? "—", sort == .win)
                cell("Rank", r.evRank.map { "#\($0)" } ?? "—", sort == .evRank)
            }
        }
        .padding(.vertical, 2)
    }
    func cell(_ l: String, _ v: String, _ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(l.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(on ? Color.brand : .secondary)
            Text(v).font(.system(.subheadline, design: .monospaced).weight(on ? .bold : .regular))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

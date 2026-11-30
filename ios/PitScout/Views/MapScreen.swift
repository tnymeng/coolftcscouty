import SwiftUI
import MapKit

enum MapMode: String, CaseIterable, Identifiable { case season = "This season", all = "All registered", watch = "Watchlist"; var id: String { rawValue } }

struct MapTeam: Hashable, Sendable { let number: Int; let name: String; let location: Loc?; let opr: Double?; let played: Bool }
struct CityPin: Identifiable, Hashable, Sendable {
    let key: String
    let place: String
    let coord: Coord
    let teams: [MapTeam]
    var id: String { key }
}

struct MapScreen: View {
    @Environment(AppStore.self) private var store
    @State private var mode: MapMode = .season
    @State private var pins: [CityPin] = []
    @State private var status = ""
    @State private var progress: Double = 0
    @State private var cuts: [Double] = []
    @State private var selected: CityPin?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        VStack(spacing: 0) {
            Picker("Mode", selection: $mode) { ForEach(MapMode.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
            Map(position: $position) {
                ForEach(pins) { p in
                    Annotation(p.teams.count > 1 ? "\(p.teams.count)" : "", coordinate: .init(latitude: p.coord.lat, longitude: p.coord.lon), anchor: .center) {
                        Button { selected = p } label: { dot(p) }.buttonStyle(.plain)
                    }
                }
            }
            .overlay(alignment: .top) {
                if progress > 0 && progress < 1 { ProgressView(value: progress).tint(.brand).padding(.horizontal) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(status).font(.caption.monospaced()).foregroundStyle(.secondary)
                legend
            }
            .padding(.horizontal).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
        .navigationTitle("Team map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FiltersMenu() } }
        .sheet(item: $selected) { p in CitySheet(pin: p).presentationDetents([.medium, .large]) }
        .task(id: "\(store.season)-\(store.region)-\(mode.rawValue)") { await load() }
    }

    func tierColor(_ v: Double?) -> Color {
        guard let v, cuts.count == 3 else { return .gray }
        return v >= cuts[0] ? .brand : v >= cuts[1] ? .good : v >= cuts[2] ? .blueAlliance : .gray
    }

    func dot(_ p: CityPin) -> some View {
        let size = Swift.min(34, 12 + sqrt(Double(p.teams.count)) * 5)
        let allNew = p.teams.allSatisfy { !$0.played }
        return Circle()
            .fill(allNew ? Color(.systemBackground) : tierColor(p.teams.first?.opr))
            .overlay(Circle().stroke(allNew ? Color.gray : Color.white, lineWidth: allNew ? 2.5 : 1.5))
            .frame(width: size, height: size)
            .shadow(radius: 1)
            .accessibilityLabel("\(p.place), \(p.teams.count) teams")
    }

    var legend: some View {
        HStack(spacing: 10) {
            if cuts.count == 3 {
                key(.brand, "Top 5%"); key(.good, "Top 20%"); key(.blueAlliance, "Top 50%"); key(.gray, "Lower")
            }
            if pins.contains(where: { $0.teams.contains { !$0.played } }) {
                HStack(spacing: 4) { Circle().stroke(Color.gray, lineWidth: 2).frame(width: 10, height: 10); Text("Not played yet") }
            }
        }.font(.caption2)
    }
    func key(_ c: Color, _ t: String) -> some View { HStack(spacing: 4) { Circle().fill(c).frame(width: 10, height: 10); Text(t) } }

    private func load() async {
        pins = []; progress = 0.01; cuts = []
        let s = store.season, region = store.region
        let broad = Regions.broad.contains(region)
        var teams: [MapTeam] = []
        do {
            switch mode {
            case .watch:
                if store.watch.isEmpty { status = "Your watchlist is empty. Star teams on their pages."; progress = 0; return }
                for w in store.watch {
                    if let q = try? await Repo.quick(w.number, s) { teams.append(MapTeam(number: q.number, name: q.name, location: q.location, opr: q.quickStats?.tot.value, played: q.quickStats != nil)) }
                }
            case .all:
                if broad { status = "Pick a specific region to map every registered team."; progress = 0; return }
                status = "Loading teams…"
                async let reg = Repo.regionTeams(region)
                async let best = Repo.bestRecords(s, region: region, maxPages: 40)
                let oprs = Dictionary(((try? await best)?.rows ?? []).map { ($0.teamNumber, $0.stats?.oprTotal) }, uniquingKeysWith: { a, _ in a })
                let regList = try await reg
                teams = regList.prefix(3000).map { MapTeam(number: $0.number, name: $0.name, location: $0.location, opr: oprs[$0.number] ?? nil, played: (oprs[$0.number] ?? nil) != nil) }
            case .season:
                status = "Loading teams…"
                let best = try await Repo.bestRecords(s, region: region, maxPages: broad ? 20 : 40)
                var by: [Int: MapTeam] = [:]
                for r in best.rows { by[r.teamNumber] = MapTeam(number: r.teamNumber, name: r.team?.name ?? "", location: r.team?.location, opr: r.stats?.oprTotal, played: true) }
                if !broad, let entries = try? await Repo.regionEntries(s, region: region) {
                    for (n, t) in entries where by[n] == nil { by[n] = MapTeam(number: n, name: t.name, location: t.location, opr: nil, played: false) }
                }
                teams = Array(by.values)
            }
        } catch { status = "Couldn’t load teams: \(error.localizedDescription)"; progress = 0; return }
        if Task.isCancelled { return }
        let oprs = teams.compactMap(\.opr).sorted(by: >)
        if !oprs.isEmpty { cuts = [0.05, 0.2, 0.5].map { oprs[Swift.min(oprs.count - 1, Int(Double(oprs.count) * $0))] } }
        var groups: [String: [MapTeam]] = [:]
        for t in teams { groups[Geo.key(t.location), default: []].append(t) }
        let byCity = groups
        let keys = Array(byCity.keys)
        status = "Placing \(teams.count) teams in \(keys.count) cities…"
        var placed = 0, unplaced = 0, done = 0
        await withTaskGroup(of: (String, Coord?).self) { g in
            var it = keys.makeIterator()
            for _ in 0..<6 { if let k = it.next() { g.addTask { (k, await Geo.shared.place(byCity[k]?.first?.location)) } } }
            while let r = await g.next() {
                let (k, c) = r
                if Task.isCancelled { g.cancelAll(); break }
                done += 1
                let ts = (byCity[k] ?? []).sorted { ($0.opr ?? -1) > ($1.opr ?? -1) }
                if let c { placed += ts.count; pins.append(CityPin(key: k, place: ts.first?.location?.text ?? k, coord: c, teams: ts)) } else { unplaced += ts.count }
                progress = Double(done) / Double(Swift.max(keys.count, 1))
                if let nk = it.next() { g.addTask { (nk, await Geo.shared.place(byCity[nk]?.first?.location)) } }
            }
        }
        await Geo.shared.flush()
        if Task.isCancelled { return }
        progress = 1
        status = "\(placed) teams in \(pins.count) cities\(unplaced > 0 ? " · \(unplaced) couldn’t be placed" : "")"
        position = fitRegion(pins, trim: Regions.broad.contains(region) ? 0.1 : 0.02).map { MapCameraPosition.region($0) } ?? .automatic
    }

    /// Camera region around where the teams are, weighted by team count. `trim` drops that share
    /// of teams at each edge: 10% worldwide (a world spread can't fit a portrait screen), 2% for one
    /// region (only stragglers, e.g. an Ontario-region team based in Calgary). Outliers are a pan away.
    func fitRegion(_ pins: [CityPin], trim: Double) -> MKCoordinateRegion? {
        var lats: [Double] = [], lons: [Double] = []
        for p in pins { for _ in p.teams { lats.append(p.coord.lat); lons.append(p.coord.lon) } }
        guard !lats.isEmpty else { return nil }
        lats.sort(); lons.sort()
        func q(_ a: [Double], _ f: Double) -> Double { a[Swift.min(a.count - 1, Swift.max(0, Int(Double(a.count - 1) * f)))] }
        let small = lats.count < 12
        let lat0 = small ? lats.first! : q(lats, trim), lat1 = small ? lats.last! : q(lats, 1 - trim)
        let lon0 = small ? lons.first! : q(lons, trim), lon1 = small ? lons.last! : q(lons, 1 - trim)
        let span = MKCoordinateSpan(latitudeDelta: Swift.min(140, Swift.max(0.5, (lat1 - lat0) * 1.4)),
                                    longitudeDelta: Swift.min(300, Swift.max(0.5, (lon1 - lon0) * 1.4)))
        // Worldwide: centre on the median team so the view lands where most teams are.
        let center = trim >= 0.1 && !small ? CLLocationCoordinate2D(latitude: q(lats, 0.5), longitude: q(lons, 0.5))
                                           : CLLocationCoordinate2D(latitude: (lat0 + lat1) / 2, longitude: (lon0 + lon1) / 2)
        return MKCoordinateRegion(center: center, span: span)
    }
}

struct CitySheet: View {
    let pin: CityPin
    var body: some View {
        NavigationStack {
            List(pin.teams, id: \.number) { t in
                NavigationLink(value: Route.team(t.number)) {
                    TeamRow(number: t.number, name: t.name, trailing: t.opr.map { fmt($0) } ?? (t.played ? "—" : "not yet"))
                }
            }
            .navigationTitle(pin.place)
            .navigationBarTitleDisplayMode(.inline)
            .withRoutes()
        }
    }
}

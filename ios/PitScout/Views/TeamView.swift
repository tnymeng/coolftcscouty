import SwiftUI
import Charts
import MapKit

struct PlayedMatch: Identifiable {
    let idx: Int
    let m: Match
    let alliance: String
    let mine: Int
    let opp: Int
    let partners: [Int]
    let opps: [Int]
    let eventName: String
    var id: String { "\(m.eventCode ?? "")-\(m.id)" }
    var result: String { mine > opp ? "Win" : mine < opp ? "Loss" : "Tie" }
}

struct TeamView: View {
    @Environment(AppStore.self) private var store
    let number: Int
    @State private var t: TeamDetail?
    @State private var F: [String] = []
    @State private var error: String?
    @State private var loaded = false
    @State private var bdEvent = ""
    @State private var noteText = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let t { content(t) }
                else if loaded { ContentUnavailableView("No team \(number)", systemImage: "questionmark.circle", description: Text("FTC has no team with that number.")) }
                else { LoadState(error: error) { Task { await load() } } }
            }
            .padding(16)
        }
        .background(Color.screen)
        .navigationTitle(String(number))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let t {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { store.toggleWatch(t.number, name: t.name, loc: t.location?.text ?? "") } label: {
                        Image(systemName: store.isWatched(t.number) ? "star.fill" : "star")
                    }
                    .accessibilityLabel(store.isWatched(t.number) ? "Remove from watchlist" : "Add to watchlist")
                }
            }
        }
        .task(id: store.season) { await load() }
    }

    private func load() async {
        error = nil
        do {
            let (d, f) = try await Repo.team(number, store.season)
            t = d; F = f; loaded = true
            noteText = store.note(number).text
            if let best = d?.events.filter({ $0.stats != nil }).max(by: { ($0.stats?.oprTotal ?? -1) < ($1.stats?.oprTotal ?? -1) }) { bdEvent = best.eventCode }
        } catch { self.error = error.localizedDescription }
    }

    // MARK: Derived data

    func played(_ t: TeamDetail) -> [PlayedMatch] {
        let evs = Dictionary(t.events.map { ($0.eventCode, $0.event) }, uniquingKeysWith: { a, _ in a })
        let list = t.matches.compactMap { p -> (TeamMatch, Match)? in
            guard let m = p.match, m.played else { return nil }
            return (p, m)
        }
        .sorted { a, b in
            let sa = evs[a.1.eventCode ?? ""]??.start ?? "", sb = evs[b.1.eventCode ?? ""]??.start ?? ""
            if sa != sb { return sa < sb }
            return sortMatches([a.1, b.1]).first?.id == a.1.id
        }
        return list.enumerated().map { i, pm in
            let (p, m) = pm
            let red = p.alliance == "Red"
            return PlayedMatch(idx: i, m: m, alliance: p.alliance, mine: (red ? m.redScore : m.blueScore) ?? 0, opp: (red ? m.blueScore : m.redScore) ?? 0,
                               partners: m.side(p.alliance).filter { $0 != t.number }, opps: m.side(red ? "Blue" : "Red"),
                               eventName: evs[m.eventCode ?? ""]??.name ?? (m.eventCode ?? ""))
        }
    }

    // MARK: Sections

    @ViewBuilder func content(_ t: TeamDetail) -> some View {
        let qs = t.quickStats
        let ms = played(t)
        header(t)
        Card(title: "Season OPR · \(Seasons.name(store.season))", trailing: "best event") {
            if let qs {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(label: "Total NP", value: fmt(qs.tot.value), sub: "#\(qs.tot.rank) of \(qs.count)", tint: .brand, progress: 1 - Double(qs.tot.rank - 1) / Double(qs.count))
                    StatTile(label: "Auto", value: fmt(qs.auto.value), sub: "#\(qs.auto.rank)", progress: 1 - Double(qs.auto.rank - 1) / Double(qs.count))
                    StatTile(label: "TeleOp", value: fmt(qs.dc.value), sub: "#\(qs.dc.rank)", progress: 1 - Double(qs.dc.rank - 1) / Double(qs.count))
                    StatTile(label: "Endgame", value: fmt(qs.eg.value), sub: "#\(qs.eg.rank)", progress: 1 - Double(qs.eg.rank - 1) / Double(qs.count))
                }
                Text("OPR = points this team adds to its alliance per match, without penalties.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No scored matches in \(Seasons.name(store.season)) yet. Try an earlier season.").foregroundStyle(.secondary)
            }
        }
        upcoming(t)
        keyNumbers(t, ms)
        breakdown(t)
        chart(ms)
        Group {
            events(t)
            notes(t)
            matchLog(ms)
            awards(t)
            TravelMap(team: t)
        }
    }

    func header(_ t: TeamDetail) -> some View {
        Card {
            HStack(alignment: .top, spacing: 14) {
                Text(String(t.number)).font(.system(size: 40, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(Color.card)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.brand).frame(height: 4) }
                    .lineLimit(1).minimumScaleFactor(0.5)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.name).font(.title2.weight(.heavy)).lineLimit(2)
                    Text([t.location?.text, t.rookieYear.map { "Rookie \($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let tier = tierFor(rank: t.quickStats?.tot.rank, count: t.quickStats?.count) {
                Text(tier.label + " worldwide").font(.caption.weight(.bold)).padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(tier.color).background(tier.color.opacity(0.14), in: Capsule())
            }
            if let sp = t.sponsors, !sp.isEmpty { Text("Sponsors: " + sp.prefix(4).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
            HStack {
                if let u = URL(string: "https://ftcscout.org/teams/\(t.number)") { Link("FTCScout", destination: u).buttonStyle(.bordered) }
                if let w = t.website, w.hasPrefix("http"), let u = URL(string: w) { Link("Website", destination: u).buttonStyle(.bordered) }
            }
        }
    }

    @ViewBuilder func upcoming(_ t: TeamDetail) -> some View {
        let up = t.matches.filter { $0.match.map { !$0.played } ?? false }.sorted { ($0.match?.scheduledStartTime ?? "") < ($1.match?.scheduledStartTime ?? "") }
        if !up.isEmpty {
            Card(title: "Upcoming matches", trailing: "\(up.count)") {
                ForEach(up.prefix(12), id: \.match!.id) { p in
                    let m = p.match!
                    NavigationLink(value: Route.match(store.season, m.eventCode ?? "", m.id, pit: false)) {
                        HStack {
                            Rectangle().fill(p.alliance == "Red" ? Color.redAlliance : Color.blueAlliance).frame(width: 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(m.description) · \(timeText(m))").font(.subheadline.monospaced().weight(.bold))
                                Text("\(p.alliance) with \(m.side(p.alliance).filter { $0 != t.number }.map(String.init).joined(separator: ", ")) vs \(m.side(p.alliance == "Red" ? "Blue" : "Red").map(String.init).joined(separator: ", "))").font(.caption)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    func keyNumbers(_ t: TeamDetail, _ ms: [PlayedMatch]) -> some View {
        let w = ms.filter { $0.result == "Win" }.count, l = ms.filter { $0.result == "Loss" }.count, ti = ms.count - w - l
        let quals = ms.filter { $0.m.tournamentLevel == "Quals" }, playoffs = ms.filter { $0.m.tournamentLevel != "Quals" }
        func rec(_ a: [PlayedMatch]) -> String { a.isEmpty ? "—" : "\(a.filter { $0.result == "Win" }.count)-\(a.filter { $0.result == "Loss" }.count)-\(a.filter { $0.result == "Tie" }.count)" }
        let avg = ms.isEmpty ? nil : Double(ms.reduce(0) { $0 + $1.mine }) / Double(ms.count)
        let hi = ms.map(\.mine).max()
        let sd: Double? = ms.count > 1 && avg != nil ? (ms.reduce(0.0) { $0 + pow(Double($1.mine) - avg!, 2) } / Double(ms.count - 1)).squareRoot() : nil
        let margin = ms.isEmpty ? nil : Double(ms.reduce(0) { $0 + $1.mine - $1.opp }) / Double(ms.count)
        let statEvents = t.events.filter { $0.stats?.opr != nil }.sorted { ($0.event?.start ?? "") < ($1.event?.start ?? "") }
        let best = statEvents.max { ($0.stats?.oprTotal ?? -1) < ($1.stats?.oprTotal ?? -1) }
        let pen = best?.stats?.opr("penaltyPointsCommitted")
        let bestRank = statEvents.min { ($0.stats?.rank ?? 999) < ($1.stats?.rank ?? 999) }
        let series = statEvents.compactMap { $0.stats?.oprTotal }
        let trend = series.count >= 2 ? series.last! - series.first! : nil
        let qm = statEvents.reduce(0) { $0 + ($1.stats?.qualMatchesPlayed ?? 0) }
        let avgRp: Double? = qm > 0 ? statEvents.reduce(0.0) { $0 + ($1.stats?.rp ?? 0) * Double($1.stats?.qualMatchesPlayed ?? 0) } / Double(qm) : nil
        let wins = t.awards.filter { $0.type == "Winner" || $0.type == "DivisionWinner" }.count
        return Card(title: "Key numbers") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTile(label: "Win rate", value: ms.isEmpty ? "—" : "\(Int((Double(w) + Double(ti) / 2) / Double(ms.count) * 100))%", sub: "\(w)-\(l)-\(ti) in \(ms.count)", tint: !ms.isEmpty && Double(w) / Double(ms.count) >= 0.6 ? .good : nil)
                StatTile(label: "Quals record", value: rec(quals), sub: "Qualification")
                StatTile(label: "Playoff record", value: rec(playoffs), sub: "\(wins) event win\(wins == 1 ? "" : "s")", tint: wins > 0 ? .good : nil)
                StatTile(label: "Avg alliance score", value: fmt(avg), sub: hi.map { "High \($0)" } ?? "")
                StatTile(label: "Avg margin", value: margin.map { ($0 > 0 ? "+" : "") + fmt($0) } ?? "—", sub: "Points ahead per match", tint: (margin ?? 0) > 0 ? .good : (margin ?? 0) < 0 ? .redAlliance : nil)
                StatTile(label: "Consistency", value: sd.map { "±" + fmt($0, 0) } ?? "—", sub: sd == nil ? "Needs 2+ matches" : (sd! / Swift.max(avg ?? 1, 1) < 0.25 ? "Steady" : sd! / Swift.max(avg ?? 1, 1) < 0.45 ? "Some swings" : "Streaky"))
                StatTile(label: "Penalties given", value: fmt(pen), sub: "Foul pts to opponents/match", tint: (pen ?? 0) > 5 ? .redAlliance : nil)
                StatTile(label: "Best finish", value: bestRank?.stats.map { "#\($0.rank)" } ?? "—", sub: bestRank?.event?.name ?? "No ranked events")
                StatTile(label: "OPR trend", value: trend.map { ($0 >= 0 ? "+" : "") + fmt($0) } ?? (series.first.map { fmt($0) } ?? "—"), sub: trend == nil ? "Needs 2+ events" : "First to latest event", tint: (trend ?? 0) > 0 ? .good : (trend ?? 0) < 0 ? .redAlliance : nil)
                StatTile(label: "Avg ranking pts", value: fmt(avgRp, 2), sub: "Per qual match")
            }
        }
    }

    @ViewBuilder func breakdown(_ t: TeamDetail) -> some View {
        let statEvents = t.events.filter { $0.stats?.opr != nil }
        if !statEvents.isEmpty {
            let e = statEvents.first { $0.eventCode == bdEvent } ?? statEvents[0]
            let s = e.stats!
            let total = Swift.max(s.oprTotal ?? 1, 1)
            Card(title: "Scoring breakdown") {
                Picker("Event", selection: $bdEvent) { ForEach(statEvents, id: \.eventCode) { Text($0.event?.name ?? $0.eventCode).tag($0.eventCode) } }
                ForEach(fieldCats, id: \.self) { cat in
                    let fs = F.filter { fieldCat($0) == cat && (s.opr($0) != nil || s.avg($0) != nil) }
                    if !fs.isEmpty {
                        Text(cat.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Color.brand).padding(.top, 4)
                        ForEach(fs, id: \.self) { f in
                            HStack {
                                Text(fieldLabel(f)).font(.subheadline)
                                Spacer()
                                if cat == "Ranking points" {
                                    Text(s.avg(f).map { "\(Int(($0 * 100).rounded()))% of matches" } ?? "—").font(.subheadline.monospaced())
                                } else {
                                    if cat != "Penalties" { ProgressView(value: Swift.min(1, Swift.max(0, (s.opr(f) ?? 0) / total))).frame(width: 60) }
                                    Text(fmt(s.opr(f))).font(.subheadline.monospaced().bold()).frame(width: 52, alignment: .trailing)
                                    Text(fmt(s.avg(f))).font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                                }
                            }
                        }
                    }
                }
                Text("Bold = OPR (points this team adds) · grey = alliance average.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder func chart(_ ms: [PlayedMatch]) -> some View {
        if !ms.isEmpty {
            Card(title: "Match timeline", trailing: "\(ms.count) matches") {
                Chart {
                    ForEach(ms) { x in
                        BarMark(x: .value("Match", x.idx), y: .value("Score", x.mine))
                            .foregroundStyle(x.result == "Win" ? Color.good : x.result == "Loss" ? Color.redAlliance : Color.gray)
                    }
                    ForEach(ms) { x in
                        LineMark(x: .value("Match", x.idx), y: .value("Opponent", x.opp), series: .value("S", "opp"))
                            .foregroundStyle(Color.gray.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1.5))
                    }
                }
                .chartXAxis(.hidden)
                .frame(height: 200)
                HStack(spacing: 14) {
                    Label("Win", systemImage: "square.fill").foregroundStyle(Color.good)
                    Label("Loss", systemImage: "square.fill").foregroundStyle(Color.redAlliance)
                    Label("Opponent", systemImage: "line.diagonal").foregroundStyle(.secondary)
                }.font(.caption)
            }
        }
    }

    @ViewBuilder func events(_ t: TeamDetail) -> some View {
        let evs = t.events.sorted { ($0.event?.start ?? "") < ($1.event?.start ?? "") }
        Card(title: "Events", trailing: "\(evs.count)") {
            if evs.isEmpty { Text("Not registered for any events this season.").foregroundStyle(.secondary) }
            ForEach(evs, id: \.eventCode) { e in
                NavigationLink(value: Route.event(store.season, e.eventCode)) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(e.event?.name ?? e.eventCode).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                            Spacer()
                            if let ev = e.event, ev.status != .done { StatusBadge(status: ev.status) }
                        }
                        Text("\(dayText(e.event?.start)) · \(typeLabel(e.event?.type))").font(.caption).foregroundStyle(.secondary)
                        if let s = e.stats {
                            HStack(spacing: 0) {
                                mini("Rank", "#\(s.rank)"); mini("W-L-T", s.record); mini("RP", fmt(s.rp, 2)); mini("OPR", fmt(s.oprTotal))
                                mini("Max", fmt(s.max?["totalPointsNp"] ?? nil, 0)); mini("±Dev", fmt(s.dev?["totalPointsNp"] ?? nil))
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
        }
    }

    func mini(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(l.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            Text(v).font(.system(.caption, design: .monospaced))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    func notes(_ t: TeamDetail) -> some View {
        Card(title: "Scouting notes") {
            TagPicker(team: t.number)
            TextField("Drivetrain, auto, cycle speed, reliability, who to talk to…", text: $noteText, axis: .vertical)
                .lineLimit(3...8).textFieldStyle(.roundedBorder)
                .onChange(of: noteText) { _, v in var n = store.note(t.number); n.text = v; store.setNote(t.number, n) }
            Text("Saved on this iPhone.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder func matchLog(_ ms: [PlayedMatch]) -> some View {
        if !ms.isEmpty {
            Card(title: "Match log", trailing: "\(ms.count)") {
                ForEach(ms.reversed()) { x in
                    NavigationLink(value: Route.match(store.season, x.m.eventCode ?? "", x.m.id, pit: false)) {
                        HStack(spacing: 10) {
                            Rectangle().fill(x.result == "Win" ? Color.good : x.result == "Loss" ? Color.redAlliance : Color.gray).frame(width: 4)
                            Text(x.m.description).font(.subheadline.monospaced().bold()).frame(width: 52, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("with \(x.partners.map(String.init).joined(separator: ", ")) vs \(x.opps.map(String.init).joined(separator: ", "))").font(.caption)
                                Text(x.eventName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text("\(x.mine)–\(x.opp)").font(.subheadline.monospaced().bold())
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder func awards(_ t: TeamDetail) -> some View {
        if !t.awards.isEmpty {
            let names = Dictionary(t.events.map { ($0.eventCode, $0.event?.name ?? $0.eventCode) }, uniquingKeysWith: { a, _ in a })
            Card(title: "Awards", trailing: "\(t.awards.count)") {
                ForEach(Array(t.awards.enumerated()), id: \.offset) { _, a in
                    HStack {
                        Image(systemName: a.placement > 1 ? "medal" : "trophy.fill").foregroundStyle(Color.brand)
                        VStack(alignment: .leading) {
                            Text(awardName(a.type) + (a.placement > 1 ? " · \(ordinal(a.placement)) place" : "")).font(.body.weight(.semibold))
                            Text(names[a.eventCode ?? ""] ?? a.eventCode ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// Home city and every event this season on a map.
struct TravelMap: View {
    let team: TeamDetail
    @State private var home: Coord?
    @State private var spots: [(String, Coord)] = []
    @State private var done = false

    var body: some View {
        Card(title: "Home & travel") {
            Map {
                if let home {
                    Annotation("Home", coordinate: .init(latitude: home.lat, longitude: home.lon)) {
                        Circle().fill(Color.brand).frame(width: 18, height: 18).overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                }
                ForEach(Array(spots.enumerated()), id: \.offset) { _, s in
                    Marker(s.0, coordinate: .init(latitude: s.1.lat, longitude: s.1.lon)).tint(Color.blueAlliance)
                    if let home {
                        MapPolyline(coordinates: [.init(latitude: home.lat, longitude: home.lon), .init(latitude: s.1.lat, longitude: s.1.lon)]).stroke(Color.blueAlliance.opacity(0.5), lineWidth: 2)
                    }
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(done ? (spots.isEmpty ? "No in-person events this season." : "\(spots.count) event\(spots.count == 1 ? "" : "s") · orange = home") : "Placing locations…").font(.caption).foregroundStyle(.secondary)
        }
        .task(id: team.number) {
            home = await Geo.shared.place(team.location)
            var out: [(String, Coord)] = []
            for e in team.events where e.event?.remote != true {
                if let c = await Geo.shared.place(e.event?.location) { out.append((e.event?.name ?? e.eventCode, c)) }
            }
            spots = out; done = true
        }
    }
}

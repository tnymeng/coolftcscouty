import SwiftUI

struct MatchView: View {
    @Environment(AppStore.self) private var store
    let season: Int
    let code: String
    let matchID: Int
    let pit: Bool
    @State private var ev: EventDetail?
    @State private var detail: AllianceDetail?
    @State private var fields: [String] = []
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let ev, let m = ev.matches.first(where: { $0.id == matchID }) { content(ev, m) }
                else if ev != nil { ContentUnavailableView("Match not found", systemImage: "questionmark", description: Text("The schedule may have changed.")) }
                else { LoadState(error: error) { Task { await load() } } }
            }
            .padding(16)
        }
        .background(Color.screen)
        .navigationTitle(ev?.matches.first { $0.id == matchID }?.description ?? "Match")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: matchID) { await load() }
        .refreshable { await load(fresh: true) }
    }

    private func load(fresh: Bool = false) async {
        do {
            let e = try await Repo.event(season, code, fresh: fresh)
            ev = e; error = nil
            if let m = e?.matches.first(where: { $0.id == matchID }), m.played {
                fields = await Repo.matchFields(season)
                detail = try? await Repo.matchDetail(season, code, id: matchID)
            } else { detail = nil }
        } catch { self.error = error.localizedDescription }
    }

    @ViewBuilder func content(_ ev: EventDetail, _ m: Match) -> some View {
        let x = MatchModel(m, opr: ev.oprOf)
        let all = ev.sortedMatches
        let i = all.firstIndex { $0.id == m.id } ?? 0
        let me = store.myTeam
        let myColor: String? = me.flatMap { x.R.contains($0) ? "Red" : x.B.contains($0) ? "Blue" : nil }
        Card {
            HStack {
                if i > 0 { NavigationLink(value: Route.match(season, ev.code, all[i - 1].id, pit: pit)) { Label(all[i - 1].description, systemImage: "chevron.left") }.buttonStyle(.bordered) }
                Spacer()
                if i + 1 < all.count { NavigationLink(value: Route.match(season, ev.code, all[i + 1].id, pit: pit)) { Label(all[i + 1].description, systemImage: "chevron.right").labelStyle(TrailingIcon()) }.buttonStyle(.bordered) }
            }
            Text(m.description).font(.system(size: 44, weight: .heavy, design: .monospaced))
            HStack { Text(ev.name).lineLimit(1); Text(timeText(m)).monospaced(); if !m.played, !relTime(m).isEmpty { Text(relTime(m)).bold().foregroundStyle(Color.good) } }
                .font(.subheadline).foregroundStyle(.secondary)
            if m.played, let r = m.redScore, let b = m.blueScore {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(r)").foregroundStyle(Color.redAlliance); Text("–").foregroundStyle(.secondary); Text("\(b)").foregroundStyle(Color.blueAlliance)
                    Text("FINAL").font(.caption.bold()).foregroundStyle(.secondary)
                }.font(.system(size: 40, weight: .bold, design: .monospaced))
            } else if x.known {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(Int(x.pr.rounded()))").foregroundStyle(Color.redAlliance); Text("–").foregroundStyle(.secondary); Text("\(Int(x.pb.rounded()))").foregroundStyle(Color.blueAlliance)
                    Text("predicted").font(.caption).foregroundStyle(.secondary)
                }.font(.system(size: 40, weight: .bold, design: .monospaced))
                PredictionBar(p: x.p, height: 12)
                HStack { Text("Red \(Int((x.p * 100).rounded()))%").foregroundStyle(Color.redAlliance); Spacer(); Text("Blue \(Int(((1 - x.p) * 100).rounded()))%").foregroundStyle(Color.blueAlliance) }.font(.caption.monospaced())
            } else {
                Text("Not enough data to predict.").foregroundStyle(.secondary)
            }
            let hs = hints(ev, m, x, myColor)
            if !hs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(hs, id: \.self) { h in HStack(alignment: .top) { Text("•"); Text(LocalizedStringKey(h)) }.font(.subheadline) }
                }
            }
            if !m.played, let s = ev.liveStreamURL, s.hasPrefix("https://"), let u = URL(string: s) { Link(destination: u) { Label("Watch livestream", systemImage: "play.tv") }.buttonStyle(.bordered) }
        }
        alliance("Red", x.R, ev, m, x, mine: myColor == "Red")
        alliance("Blue", x.B, ev, m, x, mine: myColor == "Blue")
        if let detail { breakdown(detail) }
    }

    func hints(_ ev: EventDetail, _ m: Match, _ x: MatchModel, _ myColor: String?) -> [String] {
        var h: [String] = []
        if m.played {
            if let ok = x.predictionRight { h.append(ok ? "Prediction was right: \(x.pr > x.pb ? "Red" : "Blue") was favored and won." : "Upset: \(x.pr > x.pb ? "Red" : "Blue") was favored (\(Int(x.pr.rounded()))–\(Int(x.pb.rounded()))) but lost.") }
            return h
        }
        if x.known { h.append("\(x.pr >= x.pb ? "Red" : "Blue") is favored: predicted \(Int(x.pr.rounded()))–\(Int(x.pb.rounded())) (\(Int((Swift.max(x.p, 1 - x.p) * 100).rounded()))% win chance).") }
        guard let myColor, let me = store.myTeam else { return h }
        let mine = myColor == "Red" ? x.R : x.B, opps = myColor == "Red" ? x.B : x.R
        if let threat = opps.compactMap({ n in ev.oprOf(n).map { (n, $0) } }).max(by: { $0.1 < $1.1 }) {
            let tips = store.pit(threat.0, season)["tips"]?.int
            h.append("Biggest threat: **\(threat.0)** (OPR \(fmt(threat.1))\(tips.map { ", ~\($0) TIPS/match" } ?? "")).")
        }
        if pit {
            let un = (mine + opps).filter { $0 != me && !store.pitDone($0, season) }
            if !un.isEmpty { h.append("Not pit-scouted yet: **\(un.map(String.init).joined(separator: ", "))**. Visit their pits before this match.") }
        }
        if season == 2026 {
            let est = PitForms.bioEstimate(mine.map { store.pit($0, season) })
            if let t = est.tips {
                h.append(t >= 7 ? "Your alliance averages ~\(t) TIPS: POLLINATOR 2 is realistic." : t >= 4 ? "Your alliance averages ~\(t) TIPS: POLLINATOR 1 is likely, POLLINATOR 2 needs \(7 - t) more." : "Your alliance averages ~\(t) TIPS: \(4 - t) short of POLLINATOR 1. Feed your best launcher.")
            }
            if let s = est.swarm {
                h.append(s >= 16 ? "SWARM looks safe (~\(s) LEAVE + PARK pts). Don’t forget the end-of-match PARK." : "SWARM is at risk (~\(s) of 16 LEAVE + PARK pts). Both robots should LEAVE and PARK in auto and PARK at the end.")
            }
            let fl = opps.filter { n in (store.pit(n, season)["flower"]?.strings ?? []).contains { $0.contains("Tops FLOWERS") || $0.contains("bottom NECTAR") } }
            if !fl.isEmpty { h.append("Opponent \(fl.map(String.init).joined(separator: ", ")) plays FLOWERS. After 1:00, plan who places your last NECTAR on top.") }
        }
        return h
    }

    func alliance(_ color: String, _ nums: [Int], _ ev: EventDetail, _ m: Match, _ x: MatchModel, mine: Bool) -> some View {
        let c = color == "Red" ? Color.redAlliance : Color.blueAlliance
        let score: String = m.played ? "\((color == "Red" ? m.redScore : m.blueScore) ?? 0)" : (x.known ? "~\(Int((color == "Red" ? x.pr : x.pb).rounded()))" : "")
        let est: (tips: Int?, swarm: Int?) = season == 2026 ? PitForms.bioEstimate(nums.map { store.pit($0, season) }) : (nil, nil)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(color.uppercased()) ALLIANCE\(mine ? " · YOU" : "")").font(.caption.weight(.heavy)).foregroundStyle(c).tracking(1)
                Spacer()
                Text(score).font(.title2.monospaced().bold()).foregroundStyle(c)
            }
            ForEach(nums, id: \.self) { n in AllianceTeamCard(n: n, ev: ev, season: season, pit: pit) }
            if est.0 != nil || est.1 != nil {
                Text("From your pit answers: \(est.0.map { "~\($0) TIPS (POLLINATOR 1 needs 4, 2 needs 7)" } ?? "")\(est.0 != nil && est.1 != nil ? " · " : "")\(est.1.map { "~\($0) LEAVE + PARK pts (SWARM needs 16)" } ?? "")")
                    .font(.caption).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color.screen, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .top) { UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16).fill(c).frame(height: 5) }
    }

    func breakdown(_ d: AllianceDetail) -> some View {
        let skip: Set<String> = ["autoLeave1", "autoLeave2", "autoParkPoints1", "autoParkPoints2", "dcParkPoints1", "dcParkPoints2"]
        let fs = fields.filter { !skip.contains($0) && (d.red[$0] != nil || d.blue[$0] != nil) }
        return Card(title: "Score breakdown") {
            HStack { Spacer(); Text("RED").foregroundStyle(Color.redAlliance).frame(width: 56, alignment: .trailing); Text("BLUE").foregroundStyle(Color.blueAlliance).frame(width: 56, alignment: .trailing) }.font(.caption.bold())
            ForEach(fieldCats, id: \.self) { cat in
                let list = fs.filter { fieldCat($0) == cat }
                if !list.isEmpty {
                    Text(cat.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Color.brand).padding(.top, 6)
                    ForEach(list, id: \.self) { f in
                        let r = d.red[f], b = d.blue[f]
                        HStack {
                            Text(fieldLabel(f)).font(.subheadline)
                            Spacer()
                            Text(r?.display ?? "—").fontWeight((r?.double ?? 0) > (b?.double ?? 0) ? .bold : .regular).frame(width: 56, alignment: .trailing)
                            Text(b?.display ?? "—").fontWeight((b?.double ?? 0) > (r?.double ?? 0) ? .bold : .regular).frame(width: 56, alignment: .trailing)
                        }
                        .font(.subheadline.monospaced())
                        Divider()
                    }
                }
            }
        }
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.title; configuration.icon } }
}

struct AllianceTeamCard: View {
    @Environment(AppStore.self) private var store
    let n: Int
    let ev: EventDetail
    let season: Int
    let pit: Bool
    var body: some View {
        let t = ev.team(n)
        let q = t?.team?.quickStats
        let d = store.pit(n, season)
        let facts = PitForms.facts(d, season: season)
        let note = store.note(n)
        let me = store.myTeam == n
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: pit ? Route.pitTeam(n) : Route.team(n)) {
                HStack {
                    Text(String(n)).font(.system(.title3, design: .monospaced).bold()).foregroundStyle(Color.brand)
                    Text((t?.team?.name ?? "") + (me ? " (you)" : "")).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if let r = d["rating"]?.int, r > 0 { Text(String(repeating: "★", count: r)).foregroundStyle(Color.brand).font(.caption) }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }.buttonStyle(.plain)
            HStack(spacing: 0) {
                stat("OPR", fmt(q?.tot.value)); stat("Auto", fmt(q?.auto.value)); stat("TeleOp", fmt(q?.dc.value)); stat("End", fmt(q?.eg.value)); stat("Rank", t?.stats.map { "#\($0.rank)" } ?? "—")
            }
            if let q { Text("#\(q.tot.rank) of \(q.count) worldwide\(t?.stats.map { " · \($0.record) here" } ?? "")").font(.caption).foregroundStyle(.secondary) }
            if !facts.isEmpty {
                FlowLayout(spacing: 4) { ForEach(facts, id: \.self) { Text($0).font(.caption).padding(.horizontal, 8).padding(.vertical, 3).background(Color.card, in: Capsule()) } }
            } else if pit {
                NavigationLink(value: Route.pitTeam(n)) { Label("Not pit-scouted · scout now", systemImage: "exclamationmark.circle") }.font(.caption.bold()).tint(.orange)
            }
            if !note.tags.isEmpty { Text(note.tags.joined(separator: " · ")).font(.caption).foregroundStyle(Color.brand) }
            if !note.text.isEmpty { Text("“" + String(note.text.prefix(140)) + (note.text.count > 140 ? "…" : "") + "”").font(.caption).italic().foregroundStyle(.secondary) }
        }
        .padding(12)
        .background(me ? Color.brand.opacity(0.12) : Color.screen, in: RoundedRectangle(cornerRadius: 12))
    }
    func stat(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(l.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            Text(v).font(.system(.subheadline, design: .monospaced).bold())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

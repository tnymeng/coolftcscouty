import SwiftUI

enum Route: Hashable {
    case team(Int)
    case event(Int, String)
    case match(Int, String, Int, pit: Bool)
    case pitTeam(Int)
}

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .team(let n): TeamView(number: n)
            case .event(let s, let c): EventView(season: s, code: c)
            case .match(let s, let c, let id, let pit): MatchView(season: s, code: c, matchID: id, pit: pit)
            case .pitTeam(let n): PitTeamView(number: n)
            }
        }
    }
}

struct Card<Content: View>: View {
    var title: String? = nil
    var trailing: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || trailing != nil {
                HStack {
                    if let title { Text(title.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary).tracking(1) }
                    Spacer()
                    if let trailing { Text(trailing).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var sub: String = ""
    var tint: Color? = nil
    var progress: Double? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary).tracking(0.8)
            Text(value).font(.system(.title2, design: .monospaced).weight(.bold)).foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.6)
            if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let progress {
                ProgressView(value: Swift.min(1, Swift.max(0, progress))).tint(.brand)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.screen, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct TeamRow: View {
    let number: Int
    let name: String
    var sub: String? = nil
    var trailing: String? = nil
    var trailingSub: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            Text(String(number)).font(.system(.headline, design: .monospaced)).foregroundStyle(Color.brand).frame(minWidth: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).lineLimit(1)
                if let sub, !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if let trailing {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(trailing).font(.system(.body, design: .monospaced).weight(.bold))
                    if let trailingSub { Text(trailingSub).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
    }
}

struct Chip: View {
    let text: String
    var on: Bool
    var tint: Color = .brand
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? tint : Color.screen, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(on ? tint : Color.secondary.opacity(0.25)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct StatusBadge: View {
    let status: EvStatus
    var body: some View {
        switch status {
        case .live: badge("Live", .good)
        case .upcoming: badge("Upcoming", .brand)
        case .done: badge("Done", .secondary)
        }
    }
    func badge(_ t: String, _ c: Color) -> some View {
        Text(t.uppercased()).font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 3)
            .foregroundStyle(c).background(c.opacity(0.14), in: Capsule())
    }
}

struct FiltersMenu: View {
    @Environment(AppStore.self) private var store
    var showRegion = true
    var body: some View {
        @Bindable var store = store
        Menu {
            Picker("Season", selection: $store.season) {
                ForEach(Seasons.all) { Text($0.name).tag($0.year) }
            }
            if showRegion {
                Picker("Region", selection: $store.region) {
                    ForEach(Regions.groups) { g in
                        Section(g.name) { ForEach(g.codes, id: \.self) { Text(Regions.label($0)).tag($0) } }
                    }
                }
                .pickerStyle(.menu)
            }
        } label: {
            Label(showRegion ? "\(Seasons.short(store.season)) · \(Regions.label(store.region))" : Seasons.short(store.season), systemImage: "line.3.horizontal.decrease.circle")
                .labelStyle(.titleAndIcon).font(.subheadline)
        }
    }
}

struct LoadState: View {
    var error: String?
    var retry: (() -> Void)? = nil
    var body: some View {
        if let error {
            ContentUnavailableView {
                Label("Couldn’t load", systemImage: "wifi.exclamationmark")
            } description: { Text(error) } actions: {
                if let retry { Button("Try again", action: retry).buttonStyle(.borderedProminent) }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        }
    }
}

// MARK: Schedule

struct PredictionBar: View {
    let p: Double
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                Rectangle().fill(Color.redAlliance).frame(width: g.size.width * p)
                Rectangle().fill(Color.blueAlliance)
            }
        }
        .frame(height: height).clipShape(Capsule())
    }
}

struct MatchRow: View {
    @Environment(AppStore.self) private var store
    let event: EventDetail
    let match: Match
    var me: Int? = nil
    var focus: Int? = nil
    var pitSeason: Int? = nil
    var isNext = false

    var body: some View {
        let x = MatchModel(match, opr: event.oprOf)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(match.description).font(.system(.headline, design: .monospaced))
                Text(timeText(match)).font(.caption).foregroundStyle(.secondary)
                if isNext, !relTime(match).isEmpty { Text(relTime(match)).font(.caption.weight(.bold)).foregroundStyle(Color.good) }
                Spacer()
                if match.played, let r = match.redScore, let b = match.blueScore {
                    (Text("\(r)").foregroundColor(Color.redAlliance) + Text("–") + Text("\(b)").foregroundColor(Color.blueAlliance)).font(.system(.headline, design: .monospaced))
                } else if isNext {
                    Text("UP NEXT").font(.caption2.weight(.bold)).foregroundStyle(Color.good)
                }
            }
            HStack(alignment: .top) {
                teams(x.R, .redAlliance)
                Spacer()
                teams(x.B, .blueAlliance)
            }
            if x.known {
                PredictionBar(p: x.p, height: 6)
                HStack {
                    Text("Pred \(Int(x.pr.rounded()))–\(Int(x.pb.rounded())) · red \(Int((x.p * 100).rounded()))%").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    if let ok = x.predictionRight { Text(ok ? "✓ predicted" : "upset").font(.caption2.weight(.semibold)).foregroundStyle(ok ? Color.good : Color.orange) }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.screen))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(me.map { match.has($0) } == true ? Color.brand : (isNext ? Color.good : .clear), lineWidth: 2))
    }

    func teams(_ nums: [Int], _ c: Color) -> some View {
        HStack(spacing: 10) {
            ForEach(nums, id: \.self) { n in
                VStack(spacing: 1) {
                    Text(String(n)).underline(n == focus && n != me).font(.system(.subheadline, design: .monospaced).weight(.bold))
                        .foregroundStyle(n == me ? Color.white : c)
                        .padding(.horizontal, n == me ? 4 : 0)
                        .background(n == me ? Color.brand : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    HStack(spacing: 2) {
                        Text(event.oprOf(n).map { fmt($0, 0) } ?? "?").font(.caption2.monospaced()).foregroundStyle(.secondary)
                        if let s = pitSeason {
                            Text(store.pitDone(n, s) ? "✓" : "•").font(.caption2.bold()).foregroundStyle(store.pitDone(n, s) ? Color.good : Color.orange)
                        }
                    }
                }
            }
        }
    }
}

/// "Your next match" style card. Returns EmptyView when the team has no matches.
struct NextMatchCard: View {
    let event: EventDetail
    let team: Int
    let title: String
    let season: Int
    let pit: Bool

    var body: some View {
        let ms = event.sortedMatches.filter { $0.has(team) }
        if ms.isEmpty {
            if event.matches.isEmpty {
                Card(title: title) { Text("The match schedule isn’t out yet. It usually appears the morning of the event.").foregroundStyle(.secondary) }
            }
        } else if let nx = ms.first(where: { !$0.played }) {
            let x = MatchModel(nx, opr: event.oprOf)
            let red = x.R.contains(team)
            let partners = (red ? x.R : x.B).filter { $0 != team }, opps = red ? x.B : x.R
            let pWin = red ? x.p : 1 - x.p
            NavigationLink(value: Route.match(season, event.code, nx.id, pit: pit)) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(title.uppercased()) · \(ms.filter { !$0.played }.count) LEFT").font(.caption2.weight(.bold)).foregroundStyle(.secondary).tracking(1)
                    HStack(alignment: .firstTextBaseline) {
                        Text(nx.description).font(.system(.title, design: .monospaced).weight(.bold))
                        Text(timeText(nx)).font(.subheadline.monospaced())
                        if !relTime(nx).isEmpty { Text(relTime(nx)).font(.subheadline.bold()).foregroundStyle(Color.good) }
                    }
                    Text("\(red ? "Red" : "Blue") with **\(partners.map(String.init).joined(separator: ", "))** vs **\(opps.map(String.init).joined(separator: ", "))**")
                    if x.known { Text("Predicted \(Int((red ? x.pr : x.pb).rounded()))–\(Int((red ? x.pb : x.pr).rounded())) · \(Int((pWin * 100).rounded()))% to win").font(.subheadline.monospaced()) }
                    Text("Match preview ›").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                }
                .foregroundStyle(.primary)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [(red ? Color.redAlliance : Color.blueAlliance).opacity(0.14), Color.card], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .leading) { Rectangle().fill(red ? Color.redAlliance : Color.blueAlliance).frame(width: 5).clipShape(RoundedRectangle(cornerRadius: 2)) }
            }
            .buttonStyle(.plain)
        } else {
            Card(title: title) {
                let rec = ms.reduce(into: (0, 0, 0)) { acc, m in
                    let red = m.side("Red").contains(team)
                    let mine = (red ? m.redScore : m.blueScore) ?? 0, opp = (red ? m.blueScore : m.redScore) ?? 0
                    if mine > opp { acc.0 += 1 } else if mine < opp { acc.1 += 1 } else { acc.2 += 1 }
                }
                Text("All \(ms.count) matches played · \(rec.0)-\(rec.1)-\(rec.2)").font(.headline)
            }
        }
    }
}

func nextMatchLine(_ ev: EventDetail, _ n: Int) -> String? {
    let ms = ev.sortedMatches.filter { $0.has(n) }
    guard !ms.isEmpty else { return nil }
    if let nx = ms.first(where: { !$0.played }) {
        let t = nx.startDate?.formatted(date: .omitted, time: .shortened) ?? ""
        return "Next: \(nx.description)\(t.isEmpty ? "" : " · " + t)"
    }
    return "All \(ms.count) matches played"
}

struct TagPicker: View {
    @Environment(AppStore.self) private var store
    let team: Int
    var body: some View {
        let note = store.note(team)
        FlowLayout(spacing: 8) {
            ForEach(AppStore.tagOptions, id: \.self) { tag in
                Chip(text: tag, on: note.tags.contains(tag)) {
                    var n = store.note(team)
                    if let i = n.tags.firstIndex(of: tag) { n.tags.remove(at: i) } else { n.tags.append(tag) }
                    store.setNote(team, n)
                }
            }
        }
    }
}

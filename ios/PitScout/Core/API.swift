import Foundation

// MARK: - Models (subsets of the FTCScout GraphQL schema)

struct Loc: Codable, Hashable, Sendable {
    var city: String?
    var state: String?
    var country: String?
    var venue: String?

    var text: String {
        [city, state, country]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

struct SR: Codable, Hashable, Sendable { let value: Double; let rank: Int }

struct QuickStats: Codable, Hashable, Sendable {
    let tot: SR
    let auto: SR
    let dc: SR
    let eg: SR
    let count: Int
}

typealias StatGroup = [String: Double?]

struct EventStats: Codable, Hashable, Sendable {
    let rank: Int
    let rp: Double?
    let wins: Int
    let losses: Int
    let ties: Int
    let qualMatchesPlayed: Int?
    let opr: StatGroup?
    let avg: StatGroup?
    let max: StatGroup?
    let min: StatGroup?
    let dev: StatGroup?

    func opr(_ k: String) -> Double? { opr?[k] ?? nil }
    func avg(_ k: String) -> Double? { avg?[k] ?? nil }
    var oprTotal: Double? { opr("totalPointsNp") }
    var record: String { "\(wins)-\(losses)-\(ties)" }
}

struct EventLite: Codable, Hashable, Sendable, Identifiable {
    let code: String?
    let name: String
    let start: String?
    let end: String?
    let type: String?
    let started: Bool?
    let ongoing: Bool?
    let finished: Bool?
    let remote: Bool?
    let location: Loc?

    var id: String { code ?? name }
    var status: EvStatus { evStatus(started: started, ongoing: ongoing, finished: finished) }
}

struct AllianceTotal: Codable, Hashable, Sendable { let totalPointsNp: Int? }
struct MatchScoresLite: Codable, Hashable, Sendable { let red: AllianceTotal?; let blue: AllianceTotal? }
struct MatchTeam: Codable, Hashable, Sendable { let teamNumber: Int; let alliance: String; let station: String? }

struct Match: Codable, Hashable, Sendable, Identifiable {
    let id: Int
    let matchNum: Int
    let series: Int?
    let description: String
    let tournamentLevel: String
    let hasBeenPlayed: Bool
    let scheduledStartTime: String?
    let eventCode: String?
    let teams: [MatchTeam]
    let scores: MatchScoresLite?

    var played: Bool { hasBeenPlayed && scores?.red?.totalPointsNp != nil && scores?.blue?.totalPointsNp != nil }
    var redScore: Int? { scores?.red?.totalPointsNp }
    var blueScore: Int? { scores?.blue?.totalPointsNp }
    func side(_ alliance: String) -> [Int] {
        teams.filter { $0.alliance == alliance }.sorted { ($0.station ?? "") < ($1.station ?? "") }.map(\.teamNumber)
    }
    func has(_ n: Int) -> Bool { teams.contains { $0.teamNumber == n } }
    var startDate: Date? { parseISO(scheduledStartTime) }
}

struct TeamLite: Codable, Hashable, Sendable {
    let name: String
    let rookieYear: Int?
    let location: Loc?
    let quickStats: QuickStats?
}

struct EventTeam: Codable, Hashable, Sendable, Identifiable {
    let teamNumber: Int
    let team: TeamLite?
    let stats: EventStats?
    var id: Int { teamNumber }
}

struct Award: Codable, Hashable, Sendable {
    let type: String
    let placement: Int
    let teamNumber: Int?
    let eventCode: String?
    let divisionName: String?
}

struct EventDetail: Codable, Hashable, Sendable {
    let code: String
    let name: String
    let start: String?
    let end: String?
    let type: String?
    let started: Bool?
    let ongoing: Bool?
    let finished: Bool?
    let remote: Bool?
    let website: String?
    let liveStreamURL: String?
    let location: Loc?
    let teams: [EventTeam]
    let matches: [Match]
    let awards: [Award]

    var status: EvStatus { evStatus(started: started, ongoing: ongoing, finished: finished) }
    var sortedMatches: [Match] { sortMatches(matches) }
    func oprOf(_ n: Int) -> Double? { teams.first { $0.teamNumber == n }?.team?.quickStats?.tot.value }
    func team(_ n: Int) -> EventTeam? { teams.first { $0.teamNumber == n } }
}

struct TeamEvent: Codable, Hashable, Sendable { let eventCode: String; let event: EventLite?; let stats: EventStats? }
struct TeamMatch: Codable, Hashable, Sendable { let alliance: String; let match: Match? }

struct TeamDetail: Codable, Hashable, Sendable {
    let number: Int
    let name: String
    let schoolName: String?
    let rookieYear: Int?
    let sponsors: [String]?
    let website: String?
    let location: Loc?
    let quickStats: QuickStats?
    let awards: [Award]
    let events: [TeamEvent]
    let matches: [TeamMatch]
}

struct TeamSearchItem: Codable, Hashable, Sendable, Identifiable {
    let number: Int
    let name: String
    let location: Loc?
    var id: Int { number }
}

struct TepRecord: Codable, Hashable, Sendable, Identifiable {
    let teamNumber: Int
    let eventCode: String?
    let event: EventLite?
    let team: TeamLite?
    let stats: EventStats?
    var id: Int { teamNumber }
}

// MARK: - GraphQL client

struct GQLError: Decodable { let message: String }
struct GQLResponse<T: Decodable>: Decodable { let data: T?; let errors: [GQLError]? }

enum APIError: LocalizedError {
    case server(String), http(Int), empty
    var errorDescription: String? {
        switch self {
        case .server(let m): return m
        case .http(let c): return "FTCScout returned HTTP \(c). Try again in a moment."
        case .empty: return "FTCScout returned no data."
        }
    }
}

actor FTCScout {
    static let shared = FTCScout()
    private let url = URL(string: "https://api.ftcscout.org/graphql")!
    private var cache: [String: (Date, Data)] = [:]

    func query<T: Decodable>(_ type: T.Type, _ query: String, _ vars: [String: Any] = [:], maxAge: TimeInterval = 300) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: ["query": query, "variables": vars], options: [.sortedKeys])
        let key = String(decoding: body, as: UTF8.self)
        var data: Data
        if let hit = cache[key], Date().timeIntervalSince(hit.0) < maxAge {
            data = hit.1
        } else {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            req.timeoutInterval = 40
            let (d, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, h.statusCode >= 500 { throw APIError.http(h.statusCode) }
            data = d
        }
        let r = try JSONDecoder().decode(GQLResponse<T>.self, from: data)
        if let e = r.errors?.first { cache[key] = nil; throw APIError.server(e.message) }
        guard let out = r.data else { cache[key] = nil; throw APIError.empty }
        cache[key] = (cache[key]?.0 ?? Date(), data)
        return out
    }

    func drop(containing s: String) {
        for k in cache.keys where k.contains(s) { cache[k] = nil }
    }
}

// MARK: - Queries

enum Q {
    static func team(_ s: Int, _ F: [String]) -> String {
        let f = F.joined(separator: " ")
        return """
        query($n:Int!,$s:Int!){teamByNumber(number:$n){
          number name schoolName rookieYear sponsors website location{city state country}
          quickStats(season:$s){tot{value rank} auto{value rank} dc{value rank} eg{value rank} count}
          awards(season:$s){type placement eventCode divisionName}
          events(season:$s){eventCode event{code name start end type started ongoing finished remote location{city state country venue}}
            stats{... on TeamEventStats\(s){rank rp wins losses ties qualMatchesPlayed opr{\(f)} avg{\(f)} max{totalPointsNp} min{totalPointsNp} dev{totalPointsNp}}}}
          matches(season:$s){alliance match{id matchNum description eventCode tournamentLevel series hasBeenPlayed scheduledStartTime
            teams{teamNumber alliance station}
            scores{... on MatchScores\(s){red{totalPointsNp} blue{totalPointsNp}}}}}
        }}
        """
    }
    static let quick = """
    query($n:Int!,$s:Int!){teamByNumber(number:$n){number name rookieYear location{city state country}
      quickStats(season:$s){tot{value rank} auto{value rank} dc{value rank} eg{value rank} count}}}
    """
    static let search = "query($q:String!,$r:RegionOption){teamsSearch(searchText:$q,region:$r,limit:12){number name location{city state country}}}"
    static let regionTeams = "query($r:RegionOption){teamsSearch(region:$r){number name location{city state country}}}"
    static func rank(_ s: Int) -> String {
        """
        query($s:Int!,$r:RegionOption,$k:Int!){tepRecords(season:$s,region:$r,skip:$k,take:50,sortBy:"opr.totalPointsNp",sortDir:Desc){count data{data{
          teamNumber eventCode event{code name start} team{name location{city state country}}
          stats{... on TeamEventStats\(s){rank wins losses ties qualMatchesPlayed opr{totalPointsNp autoPoints dcPoints} avg{totalPointsNp} max{totalPointsNp}}}}}}}
        """
    }
    static let events = "query($s:Int!,$r:RegionOption,$t:EventTypeOption){eventsSearch(season:$s,region:$r,type:$t,limit:3000){code name start end type started ongoing finished remote location{city state country}}}"
    static let teamEvents = "query($n:Int!,$s:Int!){teamByNumber(number:$n){number name events(season:$s){eventCode event{code name start end type started ongoing finished remote location{city state country}}}}}"
    static let regionEntries = "query($s:Int!,$r:RegionOption){eventsSearch(season:$s,region:$r){code teams{teamNumber team{name location{city state country}}}}}"
    static func event(_ s: Int) -> String {
        """
        query($s:Int!,$c:String!){eventByCode(season:$s,code:$c){code name start end type started ongoing finished remote website liveStreamURL location{venue city state country}
          teams{teamNumber team{name rookieYear location{city state country} quickStats(season:$s){tot{value rank} auto{value rank} dc{value rank} eg{value rank} count}}
            stats{... on TeamEventStats\(s){rank rp wins losses ties qualMatchesPlayed opr{totalPointsNp autoPoints dcPoints} avg{totalPointsNp} max{totalPointsNp}}}}
          matches{id matchNum series description tournamentLevel hasBeenPlayed scheduledStartTime teams{teamNumber alliance station}
            scores{... on MatchScores\(s){red{totalPointsNp} blue{totalPointsNp}}}}
          awards{type placement teamNumber divisionName}}}
        """
    }
    static func matchDetail(_ s: Int, _ F: [String]) -> String {
        let f = F.joined(separator: " ")
        return "query($s:Int!,$c:String!){eventByCode(season:$s,code:$c){matches{id scores{... on MatchScores\(s){red{\(f)} blue{\(f)}}}}}}"
    }
}

// MARK: - Response wrappers

private struct TeamByNumber<T: Decodable>: Decodable { let teamByNumber: T? }
private struct EventByCode: Decodable { let eventByCode: EventDetail? }
private struct TeamsSearch: Decodable { let teamsSearch: [TeamSearchItem] }
private struct EventsSearch: Decodable { let eventsSearch: [EventLite] }
private struct TepPage: Decodable {
    struct W: Decodable { let data: TepRecord }
    struct R: Decodable { let count: Int; let data: [W] }
    let tepRecords: R
}
private struct TeamEventsOnly: Decodable {
    struct E: Decodable { let eventCode: String; let event: EventLite? }
    let number: Int
    let events: [E]
}
private struct EntryEvents: Decodable {
    struct T: Decodable { let teamNumber: Int; let team: TeamLite? }
    struct E: Decodable { let code: String; let teams: [T] }
    let eventsSearch: [E]
}
private struct Introspect: Decodable {
    struct TT: Decodable { let kind: String; let name: String?; let ofType: TT2? }
    struct TT2: Decodable { let kind: String; let name: String? }
    struct F: Decodable { let name: String; let type: TT }
    struct T: Decodable { let fields: [F]? }
    let __type: T?
}
struct AllianceDetail: Hashable, Sendable { let red: [String: JSON]; let blue: [String: JSON] }
private struct MatchDetails: Decodable {
    struct S: Decodable { let red: [String: JSON]?; let blue: [String: JSON]? }
    struct M: Decodable { let id: Int; let scores: S? }
    struct E: Decodable { let matches: [M] }
    let eventByCode: E?
}

// MARK: - Repository

enum Repo {
    static func regionVar(_ r: String) -> Any { r == "All" ? NSNull() : r }

    private static var fieldCache: [String: [String]] = [:]

    /// Season-specific scoring components (e.g. HIVE, FLOWER for BIOBUZZ) read from the schema.
    static func groupFields(_ s: Int) async -> [String] {
        await introspect("TeamEventStats\(s)Group", fallback: ["totalPointsNp", "autoPoints", "dcPoints"]) { _ in true }
    }
    static func matchFields(_ s: Int) async -> [String] {
        await introspect("MatchScores\(s)Alliance", fallback: ["autoPoints", "dcPoints", "totalPointsNp", "totalPoints"]) { f in
            let kind: String? = f.type.kind == "NON_NULL" ? f.type.ofType?.kind : f.type.kind
            let name: String? = f.type.kind == "NON_NULL" ? f.type.ofType?.name : f.type.name
            return kind == "SCALAR" && (name == "Int" || name == "Boolean") && f.name != "season" && f.name != "matchId"
        }
    }
    private static func introspect(_ type: String, fallback: [String], keep: @escaping (Introspect.F) -> Bool) async -> [String] {
        if let c = await MainActor.run(body: { fieldCache[type] }) { return c }
        do {
            let d = try await FTCScout.shared.query(Introspect.self, "query{__type(name:\"\(type)\"){fields{name type{kind name ofType{kind name}}}}}", [:], maxAge: 86400)
            let f = (d.__type?.fields ?? []).filter(keep).map(\.name)
            if !f.isEmpty { await MainActor.run { fieldCache[type] = f }; return f }
        } catch {}
        return fallback
    }

    static func team(_ n: Int, _ s: Int) async throws -> (TeamDetail?, [String]) {
        let F = await groupFields(s)
        let d = try await FTCScout.shared.query(TeamByNumber<TeamDetail>.self, Q.team(s, F), ["n": n, "s": s])
        return (d.teamByNumber, F)
    }
    static func quick(_ n: Int, _ s: Int) async throws -> TeamDetailQuick? {
        try await FTCScout.shared.query(TeamByNumber<TeamDetailQuick>.self, Q.quick, ["n": n, "s": s]).teamByNumber
    }
    static func search(_ q: String, region: String) async throws -> [TeamSearchItem] {
        try await FTCScout.shared.query(TeamsSearch.self, Q.search, ["q": q, "r": regionVar(region)]).teamsSearch
    }
    static func regionTeams(_ region: String) async throws -> [TeamSearchItem] {
        try await FTCScout.shared.query(TeamsSearch.self, Q.regionTeams, ["r": regionVar(region)], maxAge: 3600).teamsSearch
    }
    static func events(_ s: Int, region: String, type: String) async throws -> [EventLite] {
        try await FTCScout.shared.query(EventsSearch.self, Q.events, ["s": s, "r": regionVar(region), "t": type]).eventsSearch
    }
    static func teamEvents(_ n: Int, _ s: Int) async throws -> [EventLite] {
        let d = try await FTCScout.shared.query(TeamByNumber<TeamEventsOnly>.self, Q.teamEvents, ["n": n, "s": s])
        return (d.teamByNumber?.events ?? []).compactMap(\.event)
    }
    static func event(_ s: Int, _ code: String, fresh: Bool = false) async throws -> EventDetail? {
        if fresh { await FTCScout.shared.drop(containing: "\"c\":\"\(code)\"") }
        return try await FTCScout.shared.query(EventByCode.self, Q.event(s), ["s": s, "c": code], maxAge: fresh ? 0 : 120).eventByCode
    }
    static func matchDetail(_ s: Int, _ code: String, id: Int) async throws -> AllianceDetail? {
        let F = await matchFields(s)
        let d = try await FTCScout.shared.query(MatchDetails.self, Q.matchDetail(s, F), ["s": s, "c": code], maxAge: 60)
        guard let m = d.eventByCode?.matches.first(where: { $0.id == id }), let r = m.scores?.red, let b = m.scores?.blue else { return nil }
        return AllianceDetail(red: r, blue: b)
    }
    /// Registered teams for every event in a region this season (includes teams that haven't played).
    static func regionEntries(_ s: Int, region: String) async throws -> [(Int, TeamLite)] {
        let d = try await FTCScout.shared.query(EntryEvents.self, Q.regionEntries, ["s": s, "r": regionVar(region)], maxAge: 1800)
        return d.eventsSearch.flatMap { e in e.teams.compactMap { t in t.team.map { (t.teamNumber, $0) } } }
    }
    /// Each team's best event (by OPR) this season in a region, from up to `maxPages` pages of 50.
    static func bestRecords(_ s: Int, region: String, maxPages: Int = 20, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> (rows: [TepRecord], truncated: Bool) {
        let q = Q.rank(s), r = regionVar(region)
        let first = try await FTCScout.shared.query(TepPage.self, q, ["s": s, "r": r, "k": 0])
        let pages = Swift.max(1, Swift.min(maxPages, Int((Double(first.tepRecords.count) / 50).rounded(.up))))
        var all = first.tepRecords.data.map(\.data)
        if pages > 1 {
            try await withThrowingTaskGroup(of: [TepRecord].self) { g in
                for i in 1..<pages {
                    g.addTask { (try? await FTCScout.shared.query(TepPage.self, q, ["s": s, "r": r, "k": i * 50]).tepRecords.data.map(\.data)) ?? [] }
                }
                var done = 1
                for try await chunk in g { all += chunk; done += 1; progress?(done, pages) }
            }
        }
        var best: [Int: TepRecord] = [:]
        for x in all {
            let v = x.stats?.oprTotal ?? -1
            if let cur = best[x.teamNumber], (cur.stats?.oprTotal ?? -1) >= v { continue }
            best[x.teamNumber] = x
        }
        return (Array(best.values), pages * 50 < first.tepRecords.count)
    }
}

struct TeamDetailQuick: Codable, Hashable, Sendable {
    let number: Int
    let name: String
    let rookieYear: Int?
    let location: Loc?
    let quickStats: QuickStats?
}

import Foundation
import Observation

struct WatchItem: Identifiable, Hashable { let number: Int; let name: String; let loc: String; var id: Int { number } }
struct PitEventRef: Hashable { let season: Int; let code: String; let name: String }
struct Note: Equatable { var text: String = ""; var tags: [String] = [] }

enum AppTab: Hashable { case home, rankings, events, map, pit }

/// All saved data. Keys and value shapes match the Pit Scout website's local storage
/// ("pit:2026:12345", "note:12345", "picks:2026:CODE", ...) so backups are interchangeable.
@Observable
final class AppStore {
    private(set) var kv: [String: JSON] = [:]
    var tab: AppTab = .home

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pitscout.json")
    }()

    init() {
        if let d = try? Data(contentsOf: fileURL), let o = try? JSONDecoder().decode([String: JSON].self, from: d) {
            kv = o
        }
    }

    func put(_ key: String, _ value: JSON?) {
        kv[key] = value
        saveTask?.cancel()
        let snapshot = kv, url = fileURL
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: url, options: .atomic) }
        }
    }

    func saveNow() {
        saveTask?.cancel()
        if let d = try? JSONEncoder().encode(kv) { try? d.write(to: fileURL, options: .atomic) }
    }

    static var nowMs: Double { Date().timeIntervalSince1970 * 1000 }

    // MARK: Settings

    var season: Int {
        get { kv["season"]?.int ?? 2026 }
        set { put("season", .num(newValue)) }
    }
    var region: String {
        get { kv["region"]?.string ?? "All" }
        set { put("region", .string(newValue)) }
    }
    var myTeam: Int? {
        get { kv["myTeam"]?.int }
        set { put("myTeam", newValue.map { JSON.num($0) }) }
    }
    var pitEvent: PitEventRef? {
        get {
            guard let o = kv["pitEvent"], let s = o["season"]?.int, let c = o["code"]?.string else { return nil }
            return PitEventRef(season: s, code: c, name: o["name"]?.string ?? c)
        }
        set {
            put("pitEvent", newValue.map { .object(["season": .num($0.season), "code": .string($0.code), "name": .string($0.name)]) })
        }
    }

    // MARK: Watchlist

    var watch: [WatchItem] {
        (kv["watch"]?.array ?? []).compactMap { j in
            guard let n = j["number"]?.int else { return nil }
            return WatchItem(number: n, name: j["name"]?.string ?? "", loc: j["loc"]?.string ?? "")
        }
    }
    func isWatched(_ n: Int) -> Bool { watch.contains { $0.number == n } }
    func toggleWatch(_ n: Int, name: String, loc: String) {
        var arr = kv["watch"]?.array ?? []
        if let i = arr.firstIndex(where: { $0["number"]?.int == n }) { arr.remove(at: i) }
        else { arr.insert(.object(["number": .num(n), "name": .string(name), "loc": .string(loc)]), at: 0) }
        put("watch", .array(arr))
    }

    // MARK: Notes and tags (shared by Scout and Pit)

    static let tagOptions = ["Strong auto", "Fast cycles", "Consistent", "Good endgame", "Defense", "Breaks down", "Alliance pick", "Avoid"]
    func note(_ n: Int) -> Note {
        let j = kv["note:\(n)"]
        return Note(text: j?["text"]?.string ?? "", tags: j?["tags"]?.strings ?? [])
    }
    func setNote(_ n: Int, _ note: Note) {
        put("note:\(n)", .object(["text": .string(note.text), "tags": .array(note.tags.map { .string($0) }), "updated": .number(Self.nowMs)]))
    }
    func tags(_ n: Int) -> [String] { kv["note:\(n)"]?["tags"]?.strings ?? [] }

    // MARK: Pit scouting

    func pit(_ n: Int, _ s: Int) -> [String: JSON] { kv["pit:\(s):\(n)"]?.object ?? [:] }
    func hasPit(_ n: Int, _ s: Int) -> Bool { kv["pit:\(s):\(n)"] != nil }
    func pitDone(_ n: Int, _ s: Int) -> Bool { pit(n, s)["done"]?.bool == true }
    func setPit(_ n: Int, _ s: Int, _ d: [String: JSON]) {
        var d = d
        d["updated"] = .number(Self.nowMs)
        put("pit:\(s):\(n)", .object(d))
    }

    // MARK: Pick lists

    func picks(_ s: Int, _ code: String) -> (order: [Int], status: [Int: String], by: String)? {
        guard let j = kv["picks:\(s):\(code)"], let order = j["order"]?.array else { return nil }
        var st: [Int: String] = [:]
        for (k, v) in j["status"]?.object ?? [:] { if let n = Int(k), let s = v.string, !s.isEmpty { st[n] = s } }
        return (order.compactMap(\.int), st, j["by"]?.string ?? "opr")
    }
    func setPicks(_ s: Int, _ code: String, order: [Int], status: [Int: String], by: String) {
        var st: [String: JSON] = [:]
        for (k, v) in status { st[String(k)] = .string(v) }
        put("picks:\(s):\(code)", .object(["order": .array(order.map { .num($0) }), "status": .object(st), "by": .string(by), "updated": .number(Self.nowMs)]))
    }

    // MARK: Backup (same format as the website's Export & sync)

    func backupData() -> Data {
        var data: [String: JSON] = [:]
        for (k, v) in kv where k.hasPrefix("pit:") || k.hasPrefix("note:") || k.hasPrefix("picks:") { data[k] = v }
        let out: JSON = .object(["app": .string("pit-scout"), "version": .num(1), "exported": .string(ISO8601DateFormatter().string(from: Date())), "data": .object(data)])
        return (try? JSONEncoder().encode(out)) ?? Data()
    }

    enum ImportError: LocalizedError {
        case notBackup
        var errorDescription: String? { "That isn’t a Pit Scout backup. Choose the .json file a scout exported, or paste its whole text." }
    }

    func importBackup(_ raw: Data) throws -> (added: Int, updated: Int, kept: Int) {
        guard let obj = try? JSONDecoder().decode(JSON.self, from: raw), obj["app"]?.string == "pit-scout", let data = obj["data"]?.object else { throw ImportError.notBackup }
        var added = 0, updated = 0, kept = 0
        let pattern = "^(pit:\\d+:\\d+|note:\\d+|picks:\\d+:[A-Za-z0-9]+)$"
        for (k, v) in data {
            guard k.range(of: pattern, options: .regularExpression) != nil, v.object != nil else { continue }
            if let cur = kv[k] {
                if (cur["updated"]?.double ?? 0) >= (v["updated"]?.double ?? 0) { kept += 1; continue }
                updated += 1
            } else { added += 1 }
            kv[k] = v
        }
        saveNow()
        return (added, updated, kept)
    }
}

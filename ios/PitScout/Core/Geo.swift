import Foundation

struct Coord: Hashable, Sendable, Codable { let lat: Double; let lon: Double }

/// City-level geocoding: Open-Meteo first, Photon (OpenStreetMap) as a fallback for
/// suburbs and former towns such as Kanata or North York. Results are cached on disk;
/// "not found" is retried after 3 days and network failures are never cached.
actor Geo {
    static let shared = Geo()

    private var cache: [String: JSON] = [:]
    private var inflight: [String: Task<Coord?, Never>] = [:]
    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("geo-cache.json")
    }()
    private var dirty = false

    init() {
        if let d = try? Data(contentsOf: fileURL), let o = try? JSONDecoder().decode([String: JSON].self, from: d) { cache = o }
    }

    static let countryCodes: [String: String] = {
        var m: [String: String] = [:]
        let en = Locale(identifier: "en_US")
        for code in Locale.Region.isoRegions.map(\.identifier) where code.count == 2 {
            if let n = en.localizedString(forRegionCode: code) { m[n.lowercased()] = code }
        }
        let aliases = ["usa": "US", "united states": "US", "united kingdom": "GB", "south korea": "KR", "korea": "KR", "türkiye": "TR", "turkey": "TR", "chinese taipei": "TW", "taiwan": "TW", "russia": "RU", "vietnam": "VN", "ivory coast": "CI", "macedonia": "MK", "north macedonia": "MK", "swaziland": "SZ", "eswatini": "SZ", "czech republic": "CZ", "czechia": "CZ", "bosnia-herzegovina": "BA", "laos": "LA", "syria": "SY", "iran": "IR", "north korea": "KP", "palestine": "PS", "democratic republic of the congo": "CD", "cape verde": "CV", "brunei": "BN", "bolivia": "BO", "venezuela": "VE", "moldova": "MD", "tanzania": "TZ", "sint maarten": "SX", "hong kong": "HK"]
        for (k, v) in aliases { m[k] = v }
        return m
    }()

    static func key(_ l: Loc?) -> String {
        [l?.city, l?.state, l?.country].map { ($0 ?? "").trimmingCharacters(in: .whitespaces).lowercased() }.joined(separator: "|")
    }

    func place(_ loc: Loc?) async -> Coord? {
        guard let loc, !(loc.city ?? "").isEmpty || !(loc.country ?? "").isEmpty else { return nil }
        let k = Self.key(loc)
        if let c = cache[k] {
            if let lat = c["lat"]?.double, let lon = c["lon"]?.double { return Coord(lat: lat, lon: lon) }
            if let miss = c["miss"]?.double, Date().timeIntervalSince1970 - miss < 3 * 86400 { return nil }
        }
        if let t = inflight[k] { return await t.value }
        let t = Task { await self.lookup(loc) }
        inflight[k] = t
        let r = await t.value
        inflight[k] = nil
        return r
    }

    func flush() {
        guard dirty, let d = try? JSONEncoder().encode(cache) else { return }
        try? d.write(to: fileURL, options: .atomic)
        dirty = false
    }

    private enum Outcome { case found(Coord), miss, failed }

    private func lookup(_ loc: Loc) async -> Coord? {
        let k = Self.key(loc)
        switch await resolve(loc) {
        case .found(let c):
            cache[k] = .object(["lat": .number(c.lat), "lon": .number(c.lon)]); dirty = true; return c
        case .miss:
            cache[k] = .object(["miss": .number(Date().timeIntervalSince1970)]); dirty = true; return nil
        case .failed:
            return nil
        }
    }

    private func resolve(_ loc: Loc) async -> Outcome {
        let cc = Self.countryCodes[(loc.country ?? "").trimmingCharacters(in: .whitespaces).lowercased()]
        let st = (loc.state ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        let admin = cc == "US" ? Regions.usStates[st] : cc == "CA" ? Regions.caProvinces[st] : nil
        let raw = (loc.city ?? "").trimmingCharacters(in: .whitespaces)
        var variants: [String] = []
        for v in [raw, raw.components(separatedBy: ",").first ?? "", raw.components(separatedBy: ",").last ?? "", raw.replacingOccurrences(of: "or. ", with: "")] {
            let t = v.trimmingCharacters(in: .whitespaces)
            if t.count > 1 && !variants.contains(t) { variants.append(t) }
        }
        var failed = false
        for v in variants {
            guard let res = await openMeteo(v, cc) else { failed = true; continue }
            let want = admin?.lowercased()
            let hit: [String: JSON]?
            if let want { hit = res.first { ($0["admin1"]?.string ?? "").lowercased().contains(want) } }
            else if st.count > 2 { hit = res.first { ($0["admin1"]?.string ?? "").lowercased().contains(st.lowercased()) } ?? res.first }
            else { hit = res.first }
            if let h = hit, let lat = h["latitude"]?.double, let lon = h["longitude"]?.double { return .found(Coord(lat: lat, lon: lon)) }
        }
        // Photon fallback
        let q = [variants.first ?? raw, admin ?? (st.count > 1 ? st : ""), loc.country == "USA" ? "United States" : (loc.country ?? "")].filter { !$0.isEmpty }.joined(separator: ", ")
        guard let feats = await photon(q) else { return failed ? .failed : .miss }
        let city0 = (variants.first ?? raw).lowercased()
        let kinds: Set<String> = ["city", "town", "village", "hamlet", "suburb", "borough", "quarter", "neighbourhood", "locality", "municipality", "administrative", "district", "county"]
        for f in feats {
            let p = f["properties"]?.object ?? [:]
            guard kinds.contains(p["osm_value"]?.string ?? p["type"]?.string ?? "") else { continue }
            if let cc, let fc = p["countrycode"]?.string, fc.uppercased() != cc { continue }
            if let a = admin, (p["state"]?.string ?? "").lowercased() != a.lowercased() { continue }
            let name = (p["name"]?.string ?? "").lowercased()
            guard name.contains(city0) || city0.contains(name), !name.isEmpty else { continue }
            if let c = f["geometry"]?["coordinates"]?.array, c.count == 2, let lon = c[0].double, let lat = c[1].double { return .found(Coord(lat: lat, lon: lon)) }
        }
        return failed ? .failed : .miss
    }

    /// nil = network failure (don't cache), [] = no results.
    private func openMeteo(_ name: String, _ cc: String?) async -> [[String: JSON]]? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "count", value: "10"), .init(name: "language", value: "en"), .init(name: "format", value: "json"), .init(name: "name", value: name)] + (cc.map { [URLQueryItem(name: "countryCode", value: $0)] } ?? [])
        guard let j = await getJSON(c.url!) else { return nil }
        return (j["results"]?.array ?? []).compactMap(\.object)
    }
    private func photon(_ q: String) async -> [JSON]? {
        var c = URLComponents(string: "https://photon.komoot.io/api/")!
        c.queryItems = [.init(name: "limit", value: "5"), .init(name: "lang", value: "en"), .init(name: "q", value: q)]
        guard let j = await getJSON(c.url!) else { return nil }
        return j["features"]?.array ?? []
    }
    private func getJSON(_ url: URL) async -> JSON? {
        for attempt in 0..<3 {
            do {
                let (d, r) = try await URLSession.shared.data(from: url)
                if let h = r as? HTTPURLResponse, h.statusCode == 429 { try? await Task.sleep(for: .seconds(Double(attempt + 1))); continue }
                return try JSONDecoder().decode(JSON.self, from: d)
            } catch {
                try? await Task.sleep(for: .seconds(Double(attempt + 1)))
            }
        }
        return nil
    }
}

import Foundation

enum PitKind: Equatable { case one, many, num(Int, Int), stars, text, area, photo }

struct PitField: Identifiable {
    let key: String
    let label: String
    let kind: PitKind
    var options: [String] = []
    var placeholder: String = ""
    var id: String { key }
}

enum PitItem: Identifiable {
    case section(String, String?)
    case field(PitField)
    var id: String {
        switch self {
        case .section(let t, _): return "sec:" + t
        case .field(let f): return f.key
        }
    }
}

/// Pit questions. Keys and option text match the website so data syncs both ways.
enum PitForms {
    static func items(_ season: Int) -> [PitItem] { season == 2026 ? biobuzz : generic }
    static func fields(_ season: Int) -> [PitField] {
        items(season).compactMap { if case .field(let f) = $0 { return f }; return nil }
    }

    // BIOBUZZ (2026–27), checked against Competition Manual TU11:
    // Table 10-2 point values, Table 10-3 RP thresholds, G407 (max 4 pieces), G408, G410, G418.
    static let biobuzz: [PitItem] = [
        .field(.init(key: "drive", label: "Drivetrain", kind: .one, options: ["Mecanum", "Tank / West Coast", "Swerve", "X-drive", "Other"])),
        .section("Launching into the HIVE", "Launching into the upward-facing CELL is the only way to TIP. Each TIP = 20 pts and unlocks one more NECTAR."),
        .field(.init(key: "launcher", label: "Launcher", kind: .one, options: ["Flywheel shooter", "Catapult / flinger", "Arm / dumper", "Other", "No launcher"])),
        .field(.init(key: "launchFrom", label: "Can launch from", kind: .many, options: ["Right next to the HIVE", "Mid-field", "Anywhere on our half", "While driving"])),
        .field(.init(key: "aim", label: "Aiming", kind: .one, options: ["AprilTag auto-aim", "Fixed shot from a set spot", "Driver aims by eye"])),
        .field(.init(key: "tips", label: "HIVE TIPS per match (their average)", kind: .num(0, 20))),
        .field(.init(key: "cycle", label: "Seconds per launch cycle (collect + launch)", kind: .num(0, 60))),
        .section("Collecting POLLEN and NECTAR", nil),
        .field(.init(key: "intake", label: "Picks up", kind: .many, options: ["POLLEN off the floor", "POLLEN from FLOWER bottoms", "NECTAR from LOADING ZONE", "NECTAR off the floor"])),
        .field(.init(key: "capacity", label: "Pieces held at once (rule max is 4)", kind: .num(0, 4))),
        .field(.init(key: "sort", label: "Handling opponent NECTAR (illegal to control)", kind: .one, options: ["Sorts / rejects by color", "Drivers avoid it", "Sometimes picks it up"])),
        .section("Autonomous (30 s)", "LEAVE 3 · PARK 5 · TIP 20"),
        .field(.init(key: "auto", label: "Auto routine", kind: .one, options: ["None", "LEAVE only", "LEAVE + PARK", "Launches 4 preloads", "Preloads + collects more"])),
        .field(.init(key: "autoTips", label: "TIPS in auto", kind: .num(0, 6))),
        .field(.init(key: "autoStart", label: "Auto start position", kind: .many, options: ["Near the HIVE", "Audience side", "Either side", "Needs a specific spot"])),
        .section("End of match (last 60 s)", "FLOWER: 2 per piece if your NECTAR is top-most, +5 bottom NECTAR bonus · CELL leftovers 2 · GARDEN 1 · PARK 5"),
        .field(.init(key: "flower", label: "FLOWER play", kind: .many, options: ["Tops FLOWERS with our NECTAR", "Goes for bottom NECTAR bonus", "Fills FLOWERS with POLLEN", "Doesn’t play FLOWERS"])),
        .field(.init(key: "garden", label: "GARDEN", kind: .one, options: ["Pushes or drops pieces into our GARDEN", "Ignores GARDEN"])),
        .field(.init(key: "park", label: "Parks in LOADING ZONE at the end", kind: .one, options: ["Every match", "Usually", "Rarely"])),
        .section("Ranking points and strategy", "SWARM: LEAVE + PARK ≥ 16 pts · POLLINATOR 1: 4+ TIPS · POLLINATOR 2: 7+ TIPS"),
        .field(.init(key: "rp", label: "Can help us earn", kind: .many, options: ["SWARM RP", "POLLINATOR 1 RP", "POLLINATOR 2 RP"])),
        .field(.init(key: "role", label: "Preferred role", kind: .many, options: ["HIVE tipper", "FLOWER specialist", "Feeder / GARDEN", "Defense", "Flexible"])),
        .field(.init(key: "hp", label: "Human player loading NECTAR", kind: .one, options: ["Practiced", "Still learning"])),
        .field(.init(key: "driver", label: "Driver experience", kind: .one, options: ["Rookie", "1 season", "2+ seasons"])),
        .field(.init(key: "reliability", label: "Reliability", kind: .one, options: ["Solid", "Some issues", "Fragile"])),
        .field(.init(key: "rating", label: "Overall pit rating", kind: .stars)),
        .field(.init(key: "photo", label: "Robot photo", kind: .photo)),
        .field(.init(key: "contact", label: "Who we talked to", kind: .text, placeholder: "Name / role")),
        .field(.init(key: "notes", label: "Notes", kind: .area, placeholder: "Launcher accuracy, jams, how they handle the 4-piece limit, what they need from a partner…")),
    ]

    static let generic: [PitItem] = [
        .field(.init(key: "drive", label: "Drivetrain", kind: .one, options: ["Mecanum", "Tank / West Coast", "Swerve", "X-drive", "Other"])),
        .field(.init(key: "auto", label: "Autonomous", kind: .one, options: ["None", "Park / leave only", "Scores preload", "2–3 cycles", "4+ cycles"])),
        .field(.init(key: "autoStart", label: "Auto start position", kind: .many, options: ["Near / left", "Far / right", "Either side", "Needs a specific spot"])),
        .field(.init(key: "intake", label: "Picks up game pieces from", kind: .many, options: ["Floor", "Human player", "Field storage", "Preload only"])),
        .field(.init(key: "scoring", label: "Can score", kind: .many, options: ["Low", "Middle", "High", "Specialty goal", "Bonus / pattern tasks"])),
        .field(.init(key: "endgame", label: "Endgame", kind: .one, options: ["None", "Park", "Partial", "Full / top level", "Assists partner"])),
        .field(.init(key: "cycle", label: "Cycle time (seconds per score)", kind: .num(0, 60))),
        .field(.init(key: "capacity", label: "Game pieces held at once", kind: .num(0, 10))),
        .field(.init(key: "software", label: "Software", kind: .many, options: ["Odometry / path following", "Vision", "Field-centric drive", "Auto-align / assist"])),
        .field(.init(key: "role", label: "Preferred role", kind: .many, options: ["Scoring", "Defense", "Flexible"])),
        .field(.init(key: "driver", label: "Driver experience", kind: .one, options: ["Rookie", "1 season", "2+ seasons"])),
        .field(.init(key: "reliability", label: "Reliability", kind: .one, options: ["Solid", "Some issues", "Fragile"])),
        .field(.init(key: "rating", label: "Overall pit rating", kind: .stars)),
        .field(.init(key: "photo", label: "Robot photo", kind: .photo)),
        .field(.init(key: "contact", label: "Who we talked to", kind: .text, placeholder: "Name / role")),
        .field(.init(key: "notes", label: "Notes", kind: .area, placeholder: "Strengths, weaknesses, what they need from a partner, things to watch…")),
    ]

    /// Short facts shown on match previews.
    static func facts(_ d: [String: JSON], season: Int) -> [String] {
        var f: [String] = []
        if season == 2026 {
            if let v = d["launcher"]?.string { f.append(v) }
            if let v = d["tips"]?.int { f.append("\(v) TIPS/match") }
            if let v = d["auto"]?.string { f.append("Auto: " + v) }
            let fl = d["flower"]?.strings ?? []
            if !fl.isEmpty { f.append("FLOWER: " + fl.joined(separator: ", ")) }
            if let v = d["park"]?.string { f.append("Parks: " + v.lowercased()) }
        } else {
            if let v = d["drive"]?.string { f.append(v) }
            if let v = d["auto"]?.string { f.append("Auto: " + v) }
            if let v = d["endgame"]?.string { f.append("Endgame: " + v) }
        }
        if let r = d["reliability"]?.string, r != "Solid" { f.append(r) }
        return f
    }

    /// BIOBUZZ alliance estimates from pit answers, only when every robot has answers.
    static func bioEstimate(_ teams: [[String: JSON]]) -> (tips: Int?, swarm: Int?) {
        let tips = teams.allSatisfy { $0["tips"]?.int != nil } ? teams.reduce(0) { $0 + ($1["tips"]?.int ?? 0) } : nil
        let autoPts = ["None": 0, "LEAVE only": 3, "LEAVE + PARK": 8, "Launches 4 preloads": 3, "Preloads + collects more": 3]
        let parkPts = ["Every match": 5, "Usually": 5, "Rarely": 0]
        let swarm = teams.allSatisfy { $0["auto"]?.string != nil && $0["park"]?.string != nil }
            ? teams.reduce(0) { $0 + (autoPts[$1["auto"]?.string ?? ""] ?? 0) + (parkPts[$1["park"]?.string ?? ""] ?? 0) } : nil
        return (tips, swarm)
    }
}

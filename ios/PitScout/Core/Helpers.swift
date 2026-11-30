import SwiftUI

enum Seasons {
    struct S: Identifiable, Hashable { let year: Int; let name: String; var id: Int { year } }
    static let all: [S] = [
        .init(year: 2026, name: "2026–27 BIOBUZZ"),
        .init(year: 2025, name: "2025–26 DECODE"),
        .init(year: 2024, name: "2024–25 INTO THE DEEP"),
        .init(year: 2023, name: "2023–24 CENTERSTAGE"),
    ]
    static func name(_ y: Int) -> String { all.first { $0.year == y }?.name ?? String(y) }
    static func short(_ y: Int) -> String { "\(y)–\(String(y + 1).suffix(2))" }
}

extension Color {
    static let brand = Color(red: 0.91, green: 0.40, blue: 0.06)
    static let redAlliance = Color(red: 0.82, green: 0.18, blue: 0.24)
    static let blueAlliance = Color(red: 0.12, green: 0.37, blue: 0.84)
    static let good = Color(red: 0.11, green: 0.60, blue: 0.35)
    static let card = Color(.secondarySystemGroupedBackground)
    static let screen = Color(.systemGroupedBackground)
}

func fmt(_ v: Double?, _ d: Int = 1) -> String {
    guard let v, v.isFinite else { return "—" }
    return String(format: "%.\(d)f", v)
}

func winProb(_ r: Double, _ b: Double) -> Double {
    let sd = Swift.max(10, 0.25 * (r + b) / 2 + 8)
    return 1 / (1 + exp(-1.7 * (r - b) / (2.0.squareRoot() * sd)))
}

enum EvStatus { case live, upcoming, done }
func evStatus(started: Bool?, ongoing: Bool?, finished: Bool?) -> EvStatus {
    if finished == true { return .done }
    if started == true || ongoing == true { return .live }
    return .upcoming
}

// MARK: Dates

private let utc = TimeZone(identifier: "UTC")!
private let dayIn: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = utc; f.dateFormat = "yyyy-MM-dd"; return f }()
private let dayOut: DateFormatter = { let f = DateFormatter(); f.timeZone = utc; f.setLocalizedDateFormatFromTemplate("MMMd"); return f }()
private let monthOut: DateFormatter = { let f = DateFormatter(); f.timeZone = utc; f.setLocalizedDateFormatFromTemplate("MMMMyyyy"); return f }()

func dayText(_ s: String?) -> String { guard let s, let d = dayIn.date(from: String(s.prefix(10))) else { return "" }; return dayOut.string(from: d) }
func monthText(_ s: String?) -> String { guard let s, let d = dayIn.date(from: String(s.prefix(10))) else { return "Date TBA" }; return monthOut.string(from: d) }
func dateRange(_ a: String?, _ b: String?) -> String {
    let x = dayText(a), y = dayText(b)
    return y.isEmpty || x == y ? x : "\(x) – \(y)"
}

func parseISO(_ s: String?) -> Date? {
    guard let s else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}
func timeText(_ m: Match) -> String {
    guard let d = m.startDate else { return "" }
    return d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
}
func relTime(_ m: Match) -> String {
    guard let d = m.startDate else { return "" }
    let min = Int((d.timeIntervalSinceNow / 60).rounded())
    if min < -2 { return "" }
    if min <= 1 { return "now" }
    if min < 90 { return "in \(min) min" }
    if min < 36 * 60 { return "in \(Int((Double(min) / 60).rounded())) h" }
    return ""
}

// MARK: Matches

let levelOrder: [String: Int] = ["Quals": 0, "DoubleElim": 1, "Semis": 1, "Finals": 2]
func sortMatches(_ ms: [Match]) -> [Match] {
    ms.sorted {
        let a = levelOrder[$0.tournamentLevel] ?? 1, b = levelOrder[$1.tournamentLevel] ?? 1
        if a != b { return a < b }
        if ($0.series ?? 0) != ($1.series ?? 0) { return ($0.series ?? 0) < ($1.series ?? 0) }
        return $0.matchNum < $1.matchNum
    }
}

struct MatchModel {
    let m: Match
    let R: [Int]
    let B: [Int]
    let known: Bool
    let pr: Double
    let pb: Double
    var p: Double { winProb(pr, pb) }

    init(_ m: Match, opr: (Int) -> Double?) {
        self.m = m
        R = m.side("Red"); B = m.side("Blue")
        known = !m.teams.isEmpty && m.teams.allSatisfy { opr($0.teamNumber) != nil }
        pr = R.reduce(0) { $0 + (opr($1) ?? 0) }
        pb = B.reduce(0) { $0 + (opr($1) ?? 0) }
    }
    /// nil if unplayed or tied; true if the prediction picked the winner.
    var predictionRight: Bool? {
        guard m.played, known, pr != pb, let r = m.redScore, let b = m.blueScore, r != b else { return nil }
        return (pr > pb) == (r > b)
    }
}

// MARK: Labels

let awardNames: [String: String] = ["Inspire": "Inspire Award", "Think": "Think Award", "Connect": "Connect Award", "Innovate": "Innovate Award", "Control": "Control Award", "Motivate": "Motivate Award", "Design": "Design Award", "Reach": "Reach Award", "Sustain": "Sustain Award", "Winner": "Winning Alliance", "Finalist": "Finalist Alliance", "DivisionWinner": "Division Winner", "DivisionFinalist": "Division Finalist", "JudgesChoice": "Judges’ Choice", "DeansListFinalist": "Dean’s List Finalist", "DeansListSemiFinalist": "Dean’s List Semi-Finalist", "DeansListWinner": "Dean’s List Winner", "Compass": "Compass Award", "TopRanked": "Top Ranked"]
func splitCamel(_ s: String) -> String {
    var out = ""
    for (i, ch) in s.enumerated() {
        if i > 0, ch.isUppercase, let prev = out.last, prev.isLowercase || prev.isNumber { out.append(" ") }
        out.append(ch)
    }
    return out
}
func awardName(_ t: String) -> String { awardNames[t] ?? splitCamel(t) }
func typeLabel(_ t: String?) -> String { splitCamel(t ?? "").replacingOccurrences(of: "F I R S T", with: "FIRST") }
func ordinal(_ n: Int) -> String {
    let s = ["th", "st", "nd", "rd"], v = n % 100
    return "\(n)" + (v >= 11 && v <= 13 ? "th" : (n % 10 < 4 ? s[n % 10] : "th"))
}

let fieldLabels: [String: String] = [
    "totalPointsNp": "Total (no penalties)", "totalPoints": "Total incl. penalties", "autoPoints": "Auto total", "dcPoints": "TeleOp total",
    "penaltyPointsCommitted": "Penalty points given away", "penaltyPointsByOpp": "Penalty points received",
    "majorsCommittedPoints": "Major fouls given (pts)", "minorsCommittedPoints": "Minor fouls given (pts)",
    "majorsByOppPoints": "Major fouls received (pts)", "minorsByOppPoints": "Minor fouls received (pts)",
    "minorsCommitted": "Minor fouls committed", "majorsCommitted": "Major fouls committed", "minorsByOpp": "Minor fouls by opponents", "majorsByOpp": "Major fouls by opponents",
    "autoLeavePoints": "LEAVE", "autoLeavePointsIndividual": "LEAVE (this robot)", "autoParkPoints": "PARK", "autoParkPointsIndividual": "PARK (this robot)",
    "autoHiveTips": "HIVE TIPS", "autoHivePoints": "HIVE points", "dcHiveTips": "HIVE TIPS", "dcHivePollenNectar": "Pieces left in CELL", "dcHivePoints": "HIVE points (TIPS + CELL)",
    "dcFlowerPoints": "FLOWER points", "dcGardenPollenNectar": "Pieces in GARDEN", "dcGardenPoints": "GARDEN points", "dcParkPoints": "PARK", "dcParkPointsIndividual": "PARK (this robot)",
    "tips": "Total HIVE TIPS", "swarmRp": "SWARM RP", "pollinator1Rp": "POLLINATOR 1 RP", "pollinator2Rp": "POLLINATOR 2 RP",
]
func fieldLabel(_ f: String) -> String {
    if let l = fieldLabels[f] { return l }
    var x = f
    if x.hasPrefix("auto") { x = String(x.dropFirst(4)) } else if x.hasPrefix("dc") { x = String(x.dropFirst(2)) }
    x = x.replacingOccurrences(of: "Points", with: "").replacingOccurrences(of: "Individual", with: " (this robot)")
    x = splitCamel(x).trimmingCharacters(in: .whitespaces)
    guard let first = x.first else { return f }
    return first.uppercased() + x.dropFirst().lowercased()
}
let fieldCats = ["Totals", "Auto", "TeleOp", "Ranking points", "Penalties", "Other"]
func fieldCat(_ f: String) -> String {
    if f.hasSuffix("Rp") { return "Ranking points" }
    if f.contains("Committed") || f.contains("ByOpp") { return "Penalties" }
    if f.hasPrefix("total") || f == "tips" { return "Totals" }
    if f.hasPrefix("auto") { return "Auto" }
    if f.hasPrefix("dc") { return "TeleOp" }
    return "Other"
}

// MARK: Tiers

struct Tier { let label: String; let color: Color }
func tierFor(rank: Int?, count: Int?) -> Tier? {
    guard let rank, let count, count > 0 else { return nil }
    let top = Double(rank) / Double(count) * 100
    if top <= 2 { return Tier(label: "Elite · Top \(String(format: "%.1f", Swift.max(top, 0.1)))%", color: .brand) }
    if top <= 10 { return Tier(label: "Strong pick · Top \(Int(top.rounded()))%", color: .good) }
    if top <= 35 { return Tier(label: "Solid · Top \(Int(top.rounded()))%", color: .blueAlliance) }
    return Tier(label: "Developing · Top \(Int(top.rounded()))%", color: .secondary)
}

// MARK: Layout

/// Wraps chips onto new lines like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = Swift.max(rowH, s.height)
            width = Swift.max(width, x - spacing)
        }
        return CGSize(width: Swift.min(width, maxW), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = Swift.max(rowH, s.height)
        }
    }
}

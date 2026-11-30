import SwiftUI

enum EventStatusFilter: String, CaseIterable, Identifiable {
    case upcoming = "Upcoming & live", done = "Completed", all = "All"
    var id: String { rawValue }
}

let eventTypes: [(String, String)] = [("All", "All types"), ("Competition", "All competitions"), ("Qualifier", "Qualifiers"), ("LeagueMeet", "League meets"), ("LeagueTournament", "League tournaments"), ("SuperQualifier", "Super qualifiers"), ("Championship", "Championships"), ("Premier", "Premier events"), ("FIRSTChampionship", "FIRST Championship"), ("Scrimmage", "Scrimmages"), ("OffSeason", "Off-season")]

struct EventsView: View {
    @Environment(AppStore.self) private var store
    @State private var events: [EventLite] = []
    @State private var loading = true
    @State private var error: String?
    @State private var filter = ""
    @State private var status: EventStatusFilter = .upcoming
    @State private var type = "Competition"

    var shown: [EventLite] {
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        var list = events.filter {
            switch status {
            case .all: return true
            case .done: return $0.status == .done
            case .upcoming: return $0.status != .done
            }
        }
        if !f.isEmpty { list = list.filter { $0.name.lowercased().contains(f) || ($0.code ?? "").lowercased().contains(f) || ($0.location?.text ?? "").lowercased().contains(f) } }
        return list.sorted { status == .done ? ($0.start ?? "") > ($1.start ?? "") : ($0.start ?? "") < ($1.start ?? "") }
    }

    var body: some View {
        List {
            Section {
                Picker("Status", selection: $status) { ForEach(EventStatusFilter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                Picker("Type", selection: $type) { ForEach(eventTypes, id: \.0) { Text($0.1).tag($0.0) } }
            }
            if loading || error != nil {
                LoadState(error: error) { Task { await load() } }
            } else {
                let list = shown
                if list.isEmpty {
                    ContentUnavailableView("No events", systemImage: "calendar", description: Text("Try “All”, another type, region or season."))
                }
                let months = Dictionary(grouping: list.prefix(400), by: { monthText($0.start) })
                let order = list.prefix(400).map { monthText($0.start) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                ForEach(order, id: \.self) { m in
                    Section(m) {
                        ForEach(months[m] ?? []) { e in
                            NavigationLink(value: Route.event(store.season, e.code ?? "")) { EventCell(e: e) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Events")
        .searchable(text: $filter, prompt: "Event name, city or code")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FiltersMenu() } }
        .task(id: "\(store.season)-\(store.region)-\(type)") { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do { events = try await Repo.events(store.season, region: store.region, type: type) } catch { self.error = error.localizedDescription }
        loading = false
    }
}

struct EventCell: View {
    let e: EventLite
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(dateRange(e.start, e.end)).font(.caption.monospaced().weight(.bold)).frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.name).font(.body.weight(.semibold))
                Text("\(typeLabel(e.type)) · \(e.remote == true ? "Remote" : (e.location?.text ?? "")) · \(e.code ?? "")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            StatusBadge(status: e.status)
        }
    }
}

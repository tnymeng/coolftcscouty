import SwiftUI
import PhotosUI
import UIKit

struct PitTeamView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let number: Int
    @State private var ev: EventDetail?
    @State private var quick: TeamDetailQuick?
    @State private var data: [String: JSON] = [:]
    @State private var saved = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showMatches = false
    @State private var goNext: Int?

    var season: Int { store.pitEvent?.season ?? store.season }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if let ev, ev.team(number) != nil {
                    NextMatchCard(event: ev, team: number, title: "Team \(number)’s next match", season: season, pit: true)
                    let ms = ev.sortedMatches.filter { $0.has(number) }
                    if !ms.isEmpty {
                        DisclosureGroup(isExpanded: $showMatches) {
                            LazyVStack(spacing: 8) {
                                ForEach(ms) { m in
                                    NavigationLink(value: Route.match(season, ev.code, m.id, pit: true)) {
                                        MatchRow(event: ev, match: m, me: store.myTeam, focus: number, pitSeason: season, isNext: m.id == ms.first(where: { !$0.played })?.id)
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.top, 8)
                        } label: { Text(verbatim: "Team \(number)’s matches here (\(ms.count))").font(.headline) }
                        .padding(16).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                form
                Card(title: "Quick tags", trailing: "shared with Scout") { TagPicker(team: number) }
                doneBar
            }
            .padding(16)
        }
        .background(Color.screen)
        .navigationTitle(Text(verbatim: "Team \(number)"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.team(number)) { Text("Profile") }
            }
        }
        .navigationDestination(item: $goNext) { n in PitTeamView(number: n) }
        .task(id: number) { await load() }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) { setPhoto(img) }
                photoItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) { CameraPicker { img in if let img { setPhoto(img) } }.ignoresSafeArea() }
    }

    private func load() async {
        data = store.pit(number, season)
        if let u = data["updated"]?.double { saved = "Last edited " + Date(timeIntervalSince1970: u / 1000).formatted(date: .omitted, time: .shortened) }
        if let pe = store.pitEvent { ev = try? await Repo.event(pe.season, pe.code) }
        if ev?.team(number) == nil { quick = try? await Repo.quick(number, season) }
    }

    private func save() {
        store.setPit(number, season, data)
        data = store.pit(number, season)
        saved = "Saved " + Date().formatted(date: .omitted, time: .standard)
    }

    // MARK: Header with stats

    var header: some View {
        let et = ev?.team(number)
        let name = et?.team?.name ?? quick?.name ?? ""
        let q = et?.team?.quickStats ?? quick?.quickStats
        let loc = et?.team?.location ?? quick?.location
        return Card {
            HStack(alignment: .top, spacing: 12) {
                Text(String(number)).font(.system(size: 34, weight: .heavy, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.title3.weight(.heavy)).lineLimit(2)
                    Text(loc?.text ?? "").font(.caption).foregroundStyle(.secondary)
                    if ev != nil && et == nil { Text("Not on this event’s team list").font(.caption.bold()).foregroundStyle(.orange) }
                }
                Spacer()
                Button { store.toggleWatch(number, name: name, loc: loc?.text ?? "") } label: { Image(systemName: store.isWatched(number) ? "star.fill" : "star").font(.title3) }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                StatTile(label: "OPR", value: fmt(q?.tot.value), sub: q.map { "#\($0.tot.rank)" } ?? "no matches")
                StatTile(label: "Auto", value: fmt(q?.auto.value))
                StatTile(label: "TeleOp", value: fmt(q?.dc.value))
                StatTile(label: "Endgame", value: fmt(q?.eg.value))
                StatTile(label: "Here", value: et?.stats.map { "#\($0.rank)" } ?? "—", sub: et?.stats?.record ?? "")
            }
        }
    }

    // MARK: Form

    var form: some View {
        Card(title: season == 2026 ? "Pit scouting · BIOBUZZ" : "Pit scouting", trailing: saved.isEmpty ? "Not started" : saved) {
            if season == 2026 { CheatSheet() }
            ForEach(PitForms.items(season)) { item in
                switch item {
                case .section(let title, let note):
                    VStack(alignment: .leading, spacing: 2) {
                        Divider().padding(.bottom, 6)
                        Text(title.uppercased()).font(.headline.weight(.heavy)).foregroundStyle(Color.good)
                        if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                    }
                case .field(let f):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(f.label.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary).tracking(0.6)
                        control(f)
                    }
                }
            }
        }
    }

    @ViewBuilder func control(_ f: PitField) -> some View {
        switch f.kind {
        case .one:
            FlowLayout(spacing: 8) {
                ForEach(f.options, id: \.self) { o in
                    Chip(text: o, on: data[f.key]?.string == o) { data[f.key] = data[f.key]?.string == o ? nil : .string(o); save() }
                }
            }
        case .many:
            FlowLayout(spacing: 8) {
                ForEach(f.options, id: \.self) { o in
                    let cur = data[f.key]?.strings ?? []
                    Chip(text: o, on: cur.contains(o)) {
                        var next = cur
                        if let i = next.firstIndex(of: o) { next.remove(at: i) } else { next.append(o) }
                        data[f.key] = .array(next.map { .string($0) }); save()
                    }
                }
            }
        case .num(let lo, let hi):
            let v = data[f.key]?.int
            HStack(spacing: 0) {
                Button { data[f.key] = .num(Swift.max(lo, (v ?? 0) - 1)); save() } label: { Image(systemName: "minus").frame(width: 50, height: 44) }
                Text(v.map(String.init) ?? "—").font(.title3.monospaced().bold()).frame(width: 64)
                Button { data[f.key] = .num(Swift.min(hi, (v ?? 0) + 1)); save() } label: { Image(systemName: "plus").frame(width: 50, height: 44) }
            }
            .background(Color.screen, in: RoundedRectangle(cornerRadius: 10))
        case .stars:
            let r = data[f.key]?.int ?? 0
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { i in
                    Button { data[f.key] = r == i ? nil : .num(i); save() } label: {
                        Image(systemName: i <= r ? "star.fill" : "star").font(.title).foregroundStyle(i <= r ? Color.brand : Color.gray.opacity(0.4))
                    }.accessibilityLabel("\(i) of 5")
                }
            }
        case .text:
            TextField(f.placeholder, text: binding(f.key)).textFieldStyle(.roundedBorder)
        case .area:
            TextField(f.placeholder, text: binding(f.key), axis: .vertical).lineLimit(3...10).textFieldStyle(.roundedBorder)
        case .photo:
            VStack(alignment: .leading, spacing: 8) {
                if let img = photoImage { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 280).clipShape(RoundedRectangle(cornerRadius: 10)) }
                HStack {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { Label("Camera", systemImage: "camera") }.buttonStyle(.bordered)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) { Label(photoImage == nil ? "Choose photo" : "Replace", systemImage: "photo") }.buttonStyle(.bordered)
                    if photoImage != nil { Button("Remove", role: .destructive) { data["photo"] = nil; save() }.buttonStyle(.bordered) }
                }
            }
        }
    }

    func binding(_ key: String) -> Binding<String> {
        Binding(get: { data[key]?.string ?? "" }, set: { data[key] = .string($0); save() })
    }

    var photoImage: UIImage? {
        guard let s = data["photo"]?.string, let comma = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: comma)...])) else { return nil }
        return UIImage(data: d)
    }

    /// Downscale to 640px and store as a JPEG data URL (same format as the website).
    func setPhoto(_ img: UIImage) {
        let maxSide: CGFloat = 640
        let k = Swift.min(1, maxSide / Swift.max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        if let jpg = small.jpegData(compressionQuality: 0.72) {
            data["photo"] = .string("data:image/jpeg;base64," + jpg.base64EncodedString())
            save()
        }
    }

    // MARK: Done → next team

    var doneBar: some View {
        let list = (ev?.teams.map(\.teamNumber) ?? []).sorted()
        return VStack(spacing: 10) {
            Button {
                data["done"] = .bool(true); save()
                let i = list.firstIndex(of: number) ?? -1
                let after = (list.dropFirst(i + 1) + list.prefix(Swift.max(0, i))).first { !store.pitDone($0, season) }
                if let after { goNext = after } else { dismiss() }
            } label: {
                Label(list.isEmpty ? "Done" : "Done – next team", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(.good).controlSize(.large)
            if data["done"]?.bool == true {
                Button("Mark as not scouted") { data["done"] = .bool(false); save() }.font(.subheadline)
            }
        }
    }
}

struct CheatSheet: View {
    @State private var open = false
    let rows: [(String, String, String)] = [
        ("LEAVE", "3", "auto"), ("PARK in LOADING ZONE", "5", "auto and end of match"), ("HIVE TIP", "20", "auto or teleop, unlocks 1 NECTAR"),
        ("Piece left in upward CELL", "2", "end of match"), ("Piece in owned FLOWER", "2", "owner = top-most NECTAR"), ("Bottom NECTAR bonus", "5", "per FLOWER"),
        ("Piece in GARDEN", "1", "any color, counts for GARDEN owner"),
    ]
    var body: some View {
        DisclosureGroup("BIOBUZZ scoring cheat sheet", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows, id: \.0) { r in
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(.subheadline)
                        Spacer()
                        Text(r.1).font(.subheadline.monospaced().bold()).frame(width: 30, alignment: .trailing)
                    }
                    Text(r.2).font(.caption2).foregroundStyle(.secondary)
                }
                Text("RPs: win 3, tie 1, SWARM (LEAVE + PARK ≥ 16) 1, POLLINATOR 1 (4+ TIPS) 1, POLLINATOR 2 (7+ TIPS) 1. FLOWERS open with 1:00 left. Max 4 pieces held. From Competition Manual TU11.")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            }.padding(.top, 6)
        }
        .padding(12)
        .background(Color.screen, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Wraps the system camera.
struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onPick(info[.originalImage] as? UIImage)
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onPick(nil)
            parent.dismiss()
        }
    }
}

import SwiftUI
import SpinwallKit

/// Finds an album in Apple's catalogue, or among those in your listening history.
struct AddAlbumSheet: View {
    enum Tab { case search, recent }
    enum Results { case none, searching, found([AlbumHit]), failed }

    @ObservedObject var model: AppModel
    let openSettings: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.search
    @State private var term = ""
    @State private var results = Results.none
    @State private var played: [PlayedAlbum] = []
    @State private var adding: Set<String> = []
    @FocusState private var typing: Bool

    private var queue: Bool { model.shelf == .queue }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !queue { // history only suggests albums already heard
                    Picker("How to find albums", selection: $tab) {
                        Text("Search").tag(Tab.search)
                        Text("Recently played").tag(Tab.recent)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                }
                if tab == .search { search } else { recent }
            }
            .navigationTitle(queue ? "Add to To listen" : "Add to your wall")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear {
            if !queue, !model.store.history.isEmpty { tab = .recent } else { typing = true }
        }
    }

    // MARK: Search

    private var search: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Album or artist", text: $term)
                    .focused($typing)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("search")
                if !term.isEmpty {
                    Button { term = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 44) }
                        .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 6)

            switch results {
            case .none: ContentUnavailableView("Find an album", systemImage: "opticaldisc", description: Text("Type the name of an album or an artist."))
            case .searching: ProgressView("Searching…").frame(maxHeight: .infinity)
            case .failed: ContentUnavailableView("Can’t search right now", systemImage: "wifi.slash", description: Text("Check your internet connection and try again in a minute."))
            case .found(let hits) where hits.isEmpty:
                ContentUnavailableView("No albums found", systemImage: "magnifyingglass", description: Text("Check the spelling, or try the artist’s name."))
            case .found(let hits):
                List(hits) { hit in
                    AlbumRow(title: hit.title, detail: [hit.artist, hit.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), thumb: hit.thumb,
                             state: adding.contains("\(hit.itunesId)") ? nil : model.store.addButtonState(itunesId: hit.itunesId, viewing: model.shelf)) { add(hit) }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .task(id: term) { await look() }
    }

    private func look() async {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { results = .none; return }
        // Waits for a pause in the typing: Apple answers only some requests a minute.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        if case .found = results {} else { results = .searching }
        do {
            let hits = try await model.catalogue.smartSearch(term)
            guard !Task.isCancelled else { return }
            results = .found(hits)
            AccessibilityNotification.Announcement(hits.isEmpty ? "No albums found" : "\(plural(hits.count, "album")) found").post()
        } catch {
            if !Task.isCancelled { results = .failed }
        }
    }

    private func add(_ hit: AlbumHit) {
        adding.insert("\(hit.itunesId)")
        Task {
            _ = await model.add(hit.itunesId)
            adding.remove("\(hit.itunesId)")
        }
    }

    // MARK: Recently played

    @ViewBuilder private var recent: some View {
        if model.store.history.isEmpty {
            ContentUnavailableView {
                Label("No listening history yet", systemImage: "clock.arrow.circlepath")
            } description: {
                Text("Import your Spotify history in Settings. The albums you play will show up here.")
            } actions: {
                Button("Open Settings", action: openSettings).buttonStyle(WhiteCapsule())
            }
        } else {
            let here = Dictionary(model.store.albums.map { ("\(norm($0.artist))|\(norm($0.title))", $0.shelf) }, uniquingKeysWith: { a, _ in a })
            List(played) { album in
                AlbumRow(title: album.album, detail: "\(album.artist) · \(plural(album.plays, "play")) · \(relative(album.lastDate))", thumb: nil,
                         state: adding.contains(album.id) ? nil : here[album.id].map { $0 == .wall ? .added : .moveToWall } ?? .add) { add(album) }
            }
            .listStyle(.plain)
            .overlay { if played.isEmpty { ProgressView("Finding your albums…") } }
            .task {
                await readHistory()
                await model.resolveRecent()
                await readHistory()
            }
        }
    }

    private func readHistory() async {
        let history = model.store.history
        played = await Task.detached { history.recentAlbums() }.value
    }

    private func add(_ album: PlayedAlbum) {
        adding.insert(album.id)
        Task {
            defer { adding.remove(album.id) }
            if let hit = try? await model.catalogue.findAlbum(artist: album.artist, title: album.album) {
                _ = await model.add(hit.itunesId)
            } else { // not an exact match in the catalogue: let the person pick it
                term = "\(album.artist) \(album.album)"
                tab = .search
            }
        }
    }
}

private struct AlbumRow: View {
    let title: String
    let detail: String
    let thumb: URL?
    /// nil while it is being added.
    let state: AddButtonState?
    let add: () -> Void
    @State private var image: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.white.opacity(0.08)
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "music.note").foregroundStyle(.secondary) }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold).lineLimit(2)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button(action: add) {
                Text(name).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 36)
                    .background(.white.opacity(off ? 0 : 0.16), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(off ? .secondary : .primary)
            .disabled(off)
            .accessibilityLabel("\(name): \(title)")
        }
        .listRowBackground(Color.clear)
        .task(id: thumb) { image = await Covers.shared.image(thumb, size: 200) }
    }

    private var off: Bool { state == nil || state == .added || state == .onWall }
    private var name: String {
        switch state {
        case nil: return "Adding…"
        case .add: return "Add"
        case .added: return "Added"
        case .moveToWall: return "Move to wall"
        case .onWall: return "On your wall"
        }
    }
}

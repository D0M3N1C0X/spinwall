import SwiftUI
import Combine
import SpinwallKit

/// Someone else's wall, opened from a link. Never saved.
struct Visit {
    enum State { case opening, open, failed, damaged }

    let link: SharedWall
    var state: State
    var albums: [Album] = []

    var title: String {
        state == .damaged ? "This link is damaged" : SharedWall.title(name: link.name, queue: link.queue)
    }

    func rating(_ album: Album) -> Int {
        link.ids.firstIndex { $0 == album.itunesId }.map { link.ratings[$0] } ?? 0
    }
}

/// What the screens show and do. Mirrors app.js.
@MainActor
final class AppModel: ObservableObject {
    let store: LibraryStore
    let catalogue: CatalogClient
    let player = PreviewPlayer()
    private let prefs: UserDefaults

    @Published private(set) var shelf: Shelf
    @Published private(set) var sort: SortOrder
    /// The albums on screen, in order. Kept apart from the albums themselves,
    /// so that giving stars does not move a cover away while you look at it.
    @Published private(set) var order: [String] = []
    /// Which cover is in the centre. In between two whole numbers during a drag.
    @Published var position: Double = 0
    @Published var turned = false
    @Published private(set) var visit: Visit?
    @Published private(set) var toast: String?
    @Published private(set) var loadingSongs: Set<String> = []
    @Published private(set) var blurbFailed: Set<String> = []
    @Published private(set) var hintSeen: Bool

    private var blurbLoading: Set<String> = []
    private var previewsAsked: Set<String> = []
    private var statsCache: [String: AlbumStats?] = [:]
    private var watching: Set<AnyCancellable> = []
    private var toastTask: Task<Void, Never>?
    private var visitTask: Task<Void, Never>?

    init(store: LibraryStore, catalogue: CatalogClient = CatalogClient(), prefs: UserDefaults = .standard) {
        self.store = store
        self.catalogue = catalogue
        self.prefs = prefs
        shelf = Shelf(rawValue: prefs.string(forKey: "shelf") ?? "") ?? .wall
        sort = SortOrder(rawValue: prefs.string(forKey: "sort") ?? "") ?? .added
        hintSeen = prefs.bool(forKey: "hintSeen")
        store.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &watching)
        store.$history.dropFirst().sink { [weak self] _ in self?.statsCache = [:] }.store(in: &watching)
        store.$saveFailed.removeDuplicates().filter { $0 }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.say("Your changes aren’t being saved. Free some space on this device.") }.store(in: &watching)
        player.artwork = { await Covers.shared.image($0.artwork, size: 600) }
        player.onFailure = { [weak self] in self?.say("Couldn’t play the preview. Check your internet connection.") }
        refresh(centre: prefs.string(forKey: "centre.\(shelf.rawValue)"))
        if store.damagedFile != nil { say("Your wall couldn’t be read. Open a backup from Settings.") }
    }

    // MARK: The wall

    var albums: [Album] {
        let all = visit?.albums ?? store.albums
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return order.compactMap { byId[$0] }
    }

    var centre: Int { min(max(Int(position.rounded()), 0), max(order.count - 1, 0)) }

    var current: Album? {
        guard order.indices.contains(centre) else { return nil }
        let id = order[centre]
        return (visit?.albums ?? store.albums).first { $0.id == id }
    }

    /// Reads the order again and puts an album in the centre: the one asked for, or the one that was there.
    func refresh(centre id: String? = nil) {
        let wanted = id ?? (order.indices.contains(centre) ? order[centre] : nil)
        order = (visit.map(\.albums) ?? store.albums(on: shelf, sortedBy: sort)).map(\.id)
        turned = false
        position = Double(order.firstIndex { $0 == wanted } ?? min(centre, max(order.count - 1, 0)))
        centreChanged()
    }

    func show(_ new: Shelf) {
        guard new != shelf else { return }
        shelf = new
        prefs.set(new.rawValue, forKey: "shelf")
        reopen()
    }

    func setSort(_ new: SortOrder) {
        sort = new
        prefs.set(new.rawValue, forKey: "sort")
        refresh()
    }

    /// Called when another album has come to the centre.
    func centreChanged() {
        guard let album = current else {
            player.stop()
            return
        }
        if let playing = player.album, playing.id != album.id { player.stop() }
        if visit == nil { prefs.set(album.id, forKey: "centre.\(shelf.rawValue)") }
        loadBlurb(album)
    }

    func seenHint() {
        guard !hintSeen else { return }
        hintSeen = true
        prefs.set(true, forKey: "hintSeen")
    }

    /// Changes the album in the centre, on the wall or on the one being visited.
    func update(_ album: Album, _ change: (inout Album) -> Void) {
        if visit != nil {
            guard let i = visit?.albums.firstIndex(where: { $0.id == album.id }) else { return }
            change(&visit!.albums[i])
        } else {
            store.update(album.id, change)
        }
    }

    func remove(_ album: Album) {
        let at = centre
        store.remove(album.id)
        refresh(centre: neighbour(at))
        say(album.shelf == .queue ? "Removed from your list" : "Removed from your wall")
    }

    func markListened(_ album: Album) {
        let at = centre
        store.markListened(album.id)
        refresh(centre: neighbour(at))
        say("“\(album.title)” is on your wall now")
    }

    // The album that takes the place of one that has gone.
    private func neighbour(_ i: Int) -> String? {
        let next = store.albums(on: shelf, sortedBy: sort)
        return next.isEmpty ? nil : next[min(i, next.count - 1)].id
    }

    func stats(for album: Album) -> AlbumStats? {
        let key = "\(album.id)|\(album.tracks.count)"
        if let known = statsCache[key] { return known }
        let new = store.history.stats(for: album)
        statsCache[key] = .some(new)
        return new
    }

    // MARK: What is looked up as you browse

    private func loadBlurb(_ album: Album) {
        guard album.blurb == nil, !album.blurbTried, !blurbLoading.contains(album.id) else { return }
        blurbLoading.insert(album.id)
        Task {
            defer { blurbLoading.remove(album.id) }
            try? await Task.sleep(for: .milliseconds(250)) // not for every cover that flies past
            guard current?.id == album.id else { return }
            do {
                let blurb = try await catalogue.blurb(title: album.title, artist: album.artist)
                blurbFailed.remove(album.id)
                update(album) { $0.blurb = blurb; $0.blurbTried = true }
            } catch {
                blurbFailed.insert(album.id)
            }
        }
    }

    /// Albums of a shared wall arrive without songs, and those in an old backup
    /// without previews. Both are asked for when the cover is turned.
    func loadSongs(_ album: Album) {
        guard let id = album.itunesId, !album.hasPreviews, !loadingSongs.contains(album.id), !previewsAsked.contains(album.id) else { return }
        loadingSongs.insert(album.id)
        Task {
            defer { loadingSongs.remove(album.id) }
            guard let fresh = try? await catalogue.lookupAlbum(id, country: visit?.link.country) else { return }
            previewsAsked.insert(album.id)
            update(album) {
                $0.tracks = fresh.tracks
                $0.durationMs = fresh.durationMs
                $0.trackCount = fresh.trackCount
            }
        }
    }

    // MARK: Adding

    func add(_ itunesId: Int, to target: Shelf? = nil, country: String? = nil, quiet: Bool = false) async -> Bool {
        let target = target ?? shelf
        if let here = store.album(itunesId: itunesId) {
            let outcome = store.add(here, to: target, lastPlayed: stats(for: here)?.lastDate)
            guard !quiet else { return true }
            if outcome == .movedToWall { say("Moved “\(here.title)” to your wall") }
            refresh(centre: here.id)
            return true
        }
        guard let album = try? await catalogue.lookupAlbum(itunesId, country: country) else {
            if !quiet { say("Couldn’t add the album. Check your internet connection.") }
            return false
        }
        store.add(album, to: target, lastPlayed: stats(for: album)?.lastDate)
        if !quiet {
            if visit == nil { refresh(centre: album.id) }
            say(target == .queue ? "Added “\(album.title)” to To listen" : "Added “\(album.title)”")
        }
        return true
    }

    static let classics = [
        ("Radiohead", "OK Computer"), ("Fleetwood Mac", "Rumours"), ("Miles Davis", "Kind of Blue"),
        ("Amy Winehouse", "Back to Black"), ("Pink Floyd", "The Dark Side of the Moon"), ("Daft Punk", "Random Access Memories"),
        ("Nirvana", "Nevermind"), ("Lauryn Hill", "The Miseducation of Lauryn Hill"), ("Kendrick Lamar", "To Pimp a Butterfly"),
    ]

    func addClassics(progress: (Int) -> Void) async {
        var added = 0
        for (artist, title) in Self.classics {
            progress(added + 1)
            if let hit = try? await catalogue.findAlbum(artist: artist, title: title), await add(hit.itunesId, to: .wall, quiet: true) { added += 1 }
        }
        guard added > 0 else { return say("Couldn’t reach the catalogue. Check your internet connection.") }
        refresh()
        position = Double(order.count / 2)
        centreChanged()
        say("Added \(plural(added, "album")). Swipe to browse!")
    }

    // MARK: Someone else's wall

    func open(_ link: SharedWall) {
        visitTask?.cancel()
        player.stop()
        order = []
        visit = Visit(link: link, state: link.ids.isEmpty ? .damaged : .opening)
        refresh()
        guard !link.ids.isEmpty else { return }
        visitTask = Task {
            let albums = (try? await catalogue.lookupAlbums(link.ids, country: link.country)) ?? []
            guard !Task.isCancelled else { return }
            let opened = Visit(link: link, state: albums.isEmpty ? .failed : .open, albums: albums)
            visit = opened
            refresh()
            announce(albums.isEmpty ? "Couldn’t load the albums" : "\(opened.title), \(plural(albums.count, "album"))")
        }
    }

    func leaveVisit() {
        visitTask?.cancel()
        visit = nil
        reopen()
    }

    // The list as it was left, with the same album in the centre.
    private func reopen() {
        player.stop()
        order = []
        refresh(centre: prefs.string(forKey: "centre.\(shelf.rawValue)"))
    }

    // MARK: History and backup

    func importSpotify(_ urls: [URL]) async {
        let before = store.history
        let (after, added, read, problems) = await Task.detached(priority: .userInitiated) {
            var history = before
            var added = 0, read = 0
            var problems: [String] = []
            for url in urls {
                do {
                    let data = try Self.contents(of: url)
                    let plays = try ListeningHistory.parseSpotify(data)
                    added += history.addSpotify(plays, file: "\(url.lastPathComponent)|\(data.count)")
                    read += 1
                } catch { problems.append((error as? HistoryError ?? .unreadable).localizedDescription) }
            }
            return (history, added, read, problems)
        }.value
        if read > 0 { store.setHistory(after) }
        let left = problems.isEmpty ? "" : ". \(plural(problems.count, "file")) couldn’t be read"
        if added > 0 { say("Imported \(plural(added, "play"))\(left)") }
        else if read > 0 { say("Those plays were already imported\(left)") }
        else if let first = problems.first { say(first) }
    }

    nonisolated static func contents(of url: URL) throws -> Data {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    /// The shorter Spotify file has no album names, so recent songs are looked up a few at a time.
    func resolveRecent() async {
        var history = store.history
        for song in history.unresolved() {
            do {
                let found = try await catalogue.albumOfSong(artist: song.artist, track: song.track)
                history.resolved[song.key] = .init(album: found?.album, artist: found?.artist)
            } catch { break }
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { break }
        }
        if history.resolved.count != store.history.resolved.count, history.spotify == store.history.spotify { store.setHistory(history) }
    }

    func restore(_ backup: Backup) {
        player.stop()
        store.restore(backup)
        visit = nil
        order = []
        refresh()
        say("Backup restored")
    }

    // MARK: Messages

    func say(_ text: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { toast = text }
        announce(text)
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { toast = nil }
        }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}

func plural(_ n: Int, _ word: String) -> String {
    "\(n.formatted(.number.locale(Locale(identifier: "en")))) \(word)\(n == 1 ? "" : "s")"
}

/// "today", "yesterday", "3 days ago", "4 Dec 2026".
func relative(_ date: Date) -> String {
    let days = Int(Date().timeIntervalSince(date) / 86400)
    if days <= 0 { return "today" }
    if days == 1 { return "yesterday" }
    return days < 7 ? "\(days) days ago" : shortDay(date)
}

func shortDay(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB")))
}

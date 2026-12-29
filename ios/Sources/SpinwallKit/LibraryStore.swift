import Foundation
import Combine

/// How the wall is ordered (Settings → Order), as in the web app.
public enum SortOrder: String, CaseIterable, Sendable {
    case added, artist, year, rating
}

/// What happened when an album was added.
public enum AddOutcome: Equatable, Sendable {
    case added
    case movedToWall      // it was on "To listen": adding it to the wall means it has been heard
    case alreadyHere
    case alreadyOnWall    // searching from "To listen" for an album already heard
}

/// What the Add button says next to a search result.
public enum AddButtonState: Equatable, Sendable {
    case add, added, moveToWall, onWall
}

/// The albums on this device, both lists, and the listening history. Two JSON
/// files, because a note is saved as it is typed and a history can be large.
@MainActor
public final class LibraryStore: ObservableObject {
    @Published public private(set) var albums: [Album] = []
    @Published public private(set) var history = ListeningHistory()
    /// The last save failed: what is on screen would be lost on closing the app.
    @Published public private(set) var saveFailed = false
    /// The wall could not be read. The file was put aside, not overwritten.
    public private(set) var damagedFile: URL?

    private let folder: URL?
    private var pending: Task<Void, Never>?
    private var libraryURL: URL? { folder?.appendingPathComponent("library.json") }
    private var historyURL: URL? { folder?.appendingPathComponent("history.json") }

    public init(folder: URL? = LibraryStore.defaultFolder) {
        self.folder = folder
        if let url = libraryURL, FileManager.default.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url), let backup = Backup.read(data) {
                albums = backup.library
            } else {
                let aside = url.deletingLastPathComponent().appendingPathComponent("library-damaged-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: url, to: aside)
                damagedFile = aside
            }
        }
        if let url = historyURL, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(ListeningHistory.self, from: data) {
            history = saved
        }
    }

    public nonisolated static var defaultFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Spinwall", isDirectory: true)
    }

    // MARK: Reading

    public func albums(on shelf: Shelf, sortedBy order: SortOrder = .added) -> [Album] {
        let list = albums.filter { $0.shelf == shelf }
        let order = shelf == .queue && order == .rating ? .added : order
        func byArtist(_ a: Album, _ b: Album) -> ComparisonResult { a.artist.compare(b.artist, options: [.caseInsensitive, .diacriticInsensitive]) }
        switch order {
        case .added:
            return list.sorted { $0.addedAt > $1.addedAt }
        case .artist:
            return list.sorted { let c = byArtist($0, $1); return c == .orderedSame ? ($0.year ?? 0) < ($1.year ?? 0) : c == .orderedAscending }
        case .year:
            return list.sorted { a, b in
                let ya = a.year ?? 9999, yb = b.year ?? 9999
                return ya != yb ? ya < yb : byArtist(a, b) == .orderedAscending
            }
        case .rating:
            return list.sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.addedAt > $1.addedAt }
        }
    }

    public func count(on shelf: Shelf) -> Int { albums.filter { $0.shelf == shelf }.count }

    public func album(itunesId: Int) -> Album? { albums.first { $0.itunesId == itunesId } }

    public func addButtonState(itunesId: Int, viewing shelf: Shelf) -> AddButtonState {
        guard let existing = album(itunesId: itunesId) else { return .add }
        if existing.shelf == shelf { return .added }
        return existing.shelf == .queue ? .moveToWall : .onWall
    }

    // MARK: Changing

    /// Adds a looked-up album to a list. `lastPlayed` (from listening history)
    /// becomes the day it was listened to, otherwise today.
    @discardableResult
    public func add(_ album: Album, to shelf: Shelf, lastPlayed: Date? = nil) -> AddOutcome {
        if let i = albums.firstIndex(where: { $0.itunesId == album.itunesId }) {
            if albums[i].shelf == .queue && shelf == .wall {
                moveToWall(at: i, listenedOn: lastPlayed ?? Date())
                return .movedToWall
            }
            return albums[i].shelf == shelf ? .alreadyHere : .alreadyOnWall
        }
        var new = album
        new.shelf = shelf
        new.addedAt = Date()
        new.listenedOn = Album.day(lastPlayed ?? Date())
        albums.append(new)
        save()
        return .added
    }

    /// "I've listened to it": from "To listen" to the wall, heard today.
    public func markListened(_ id: String, on date: Date = Date()) {
        guard let i = albums.firstIndex(where: { $0.id == id }), albums[i].shelf == .queue else { return }
        moveToWall(at: i, listenedOn: date)
    }

    public func update(_ id: String, _ change: (inout Album) -> Void) {
        guard let i = albums.firstIndex(where: { $0.id == id }) else { return }
        change(&albums[i])
        save()
    }

    public func remove(_ id: String) {
        albums.removeAll { $0.id == id }
        save()
    }

    /// Replaces everything with a backup (from the web app or this app).
    public func restore(_ backup: Backup) {
        albums = backup.library
        save()
        setHistory(backup.history)
    }

    public func setHistory(_ new: ListeningHistory) {
        history = new
        write(try? JSONEncoder().encode(new), to: historyURL)
    }

    public func backup() -> Backup { Backup(library: albums, history: history) }

    /// Saves now what was waiting to be saved: the app is about to be put away.
    public func flush() {
        guard pending != nil else { return }
        pending?.cancel()
        pending = nil
        write(try? Backup(library: albums).encoded(), to: libraryURL)
    }

    // MARK: Private

    private func moveToWall(at i: Int, listenedOn date: Date) {
        albums[i].shelf = .wall
        albums[i].addedAt = Date()     // newly heard albums come first on the wall
        albums[i].listenedOn = Album.day(date)
        save()
    }

    // A short wait, so that typing a note does not write the file at every letter.
    private func save() {
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func write(_ data: Data?, to url: URL?) {
        guard let url else { return }
        do {
            guard let data else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            if saveFailed { saveFailed = false }
        } catch {
            saveFailed = true
        }
    }
}

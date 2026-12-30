import Foundation

/// One play read from a history file.
public struct Play: Hashable, Sendable {
    public var ts: Int      // milliseconds, as in the web app
    public var artist: String
    public var track: String
    public var album: String?

    public init(ts: Int, artist: String, track: String, album: String?) {
        self.ts = ts
        self.artist = artist
        self.track = track
        self.album = album
    }
}

/// All plays of one song. The short names are the web app's, which are also in its backups.
public struct SongPlays: Codable, Hashable, Sendable {
    public var ar: String       // artist
    public var t: String        // song
    public var al: String?      // album
    public var c: Int           // plays
    public var f: Int           // first and last play
    public var l: Int
    public var m: [Int]?        // the minute of each play, by which a second import recognises it

    init(_ play: Play) {
        ar = play.artist
        t = play.track
        al = play.album
        c = 0
        f = play.ts
        l = play.ts
        m = []
    }

    private enum CodingKeys: String, CodingKey { case ar, t, al, c, f, l, m }

    public init(from decoder: Decoder) throws {
        let k = try decoder.container(keyedBy: CodingKeys.self)
        ar = k.text(.ar)
        t = k.text(.t)
        let album = k.text(.al)
        al = album.isEmpty ? nil : album
        c = k.count(.c)
        l = k.count(.l)
        f = k.count(.f)
        if f == 0 { f = l }
        m = try? k.decode([Int].self, forKey: .m)
        guard !ar.isEmpty, !t.isEmpty, c > 0, l > 0 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A song without plays"))
        }
    }
}

/// How often an album was played.
public struct AlbumStats: Hashable, Sendable {
    public var plays = 0
    public var first = Int.max
    public var last = 0
    public var topTitle = ""
    public var topCount = 0
    public var topKey = ""

    public var firstDate: Date { Date(timeIntervalSince1970: Double(first) / 1000) }
    public var lastDate: Date { Date(timeIntervalSince1970: Double(last) / 1000) }
}

/// An album seen in the history, to be suggested for the wall.
public struct PlayedAlbum: Hashable, Sendable, Identifiable {
    public var artist: String
    public var album: String
    public var last: Int
    public var plays: Int
    public var id: String { "\(norm(artist))|\(norm(album))" }
    public var lastDate: Date { Date(timeIntervalSince1970: Double(last) / 1000) }
}

/// Why a history file was refused.
public enum HistoryError: LocalizedError, Sendable {
    case unreadable, notSpotify, noSongs

    public var errorDescription: String? {
        switch self {
        case .unreadable: return "That file couldn’t be read. Pick a .json file from Spotify."
        case .notSpotify: return "This doesn’t look like a Spotify history file."
        case .noSongs: return "No songs found in this file. Pick the files that start with “Streaming_History”."
        }
    }
}

/// Plays imported from Spotify, and those synced from Last.fm by the web app,
/// which are kept so that a backup goes back as it came.
public struct ListeningHistory: Codable, Hashable, Sendable {
    public struct Spotify: Codable, Hashable, Sendable {
        public var tracks: [String: SongPlays] = [:]
        public var files: [String] = []
        public var plays = 0
        public var first = 0
        public var last = 0
        public init() {}
    }

    public struct LastFm: Codable, Hashable, Sendable {
        public var tracks: [String: SongPlays] = [:]
        public var user = ""
        public var plays = 0
        public var last = 0
        public var syncedAt = 0
        public init() {}
    }

    /// The album a song belongs to, looked up for the Spotify files that don't name it. `album` nil: looked for, not found.
    public struct Resolved: Codable, Hashable, Sendable {
        public var album: String?
        public var artist: String?

        public init(album: String?, artist: String?) {
            self.album = album
            self.artist = artist
        }

        private enum CodingKeys: String, CodingKey { case album, artist }

        public init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return } // `false` in the web app
            album = try? c.decode(String.self, forKey: .album)
            artist = try? c.decode(String.self, forKey: .artist)
        }

        public func encode(to encoder: Encoder) throws {
            if let album, let artist {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(album, forKey: .album)
                try c.encode(artist, forKey: .artist)
            } else {
                var c = encoder.singleValueContainer()
                try c.encode(false)
            }
        }
    }

    public var spotify = Spotify()
    public var lastfm = LastFm()
    public var resolved: [String: Resolved] = [:]

    public init() {}

    public var isEmpty: Bool { spotify.tracks.isEmpty && lastfm.tracks.isEmpty }

    // MARK: Reading a file

    private enum CodingKeys: String, CodingKey { case spotify, lastfm, resolved }
    private enum SourceKeys: String, CodingKey { case tracks, files, user, plays, first, last, syncedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func songs(_ k: KeyedDecodingContainer<SourceKeys>) -> [String: SongPlays] {
            ((try? k.decode([String: Lossy<SongPlays>].self, forKey: .tracks)) ?? [:]).compactMapValues(\.value)
        }
        if let k = try? c.nestedContainer(keyedBy: SourceKeys.self, forKey: .spotify) {
            spotify.tracks = songs(k)
            spotify.files = (try? k.decode([String].self, forKey: .files)) ?? []
            spotify.plays = k.count(.plays)
            spotify.first = k.count(.first)
            spotify.last = k.count(.last)
        }
        if let k = try? c.nestedContainer(keyedBy: SourceKeys.self, forKey: .lastfm) {
            lastfm.tracks = songs(k)
            lastfm.user = k.text(.user, max: 100)
            lastfm.plays = k.count(.plays)
            lastfm.last = k.count(.last)
            lastfm.syncedAt = k.count(.syncedAt)
        }
        resolved = ((try? c.decode([String: Lossy<Resolved>].self, forKey: .resolved)) ?? [:]).compactMapValues(\.value)
    }

    // MARK: Spotify

    /// Spotify gives two kinds of files: the "extended" history (with album
    /// names) and the shorter "account data" history (artist and song only).
    public static func parseSpotify(_ data: Data) throws -> [Play] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { throw HistoryError.unreadable }
        guard let entries = json as? [Any] else { throw HistoryError.notSpotify }
        let iso = ISO8601DateFormatter()
        var plays: [Play] = []
        for case let e as [String: Any] in entries {
            if e.keys.contains("master_metadata_track_name") {
                guard let track = e["master_metadata_track_name"] as? String, !track.isEmpty,
                      let artist = e["master_metadata_album_artist_name"] as? String, !artist.isEmpty,
                      (e["ms_played"] as? Double ?? 0) >= 30000,
                      let date = (e["ts"] as? String).flatMap(iso.date(from:)) else { continue }
                let album = e["master_metadata_album_album_name"] as? String
                plays.append(Play(ts: date.milliseconds, artist: artist, track: track, album: album?.isEmpty == false ? album : nil))
            } else if let track = e["trackName"] as? String, let artist = e["artistName"] as? String {
                guard !track.isEmpty, !artist.isEmpty, (e["msPlayed"] as? Double ?? 0) >= 30000, let end = e["endTime"] as? String,
                      let date = iso.date(from: end.replacingOccurrences(of: " ", with: "T") + ":00Z") else { continue }
                plays.append(Play(ts: date.milliseconds, artist: artist, track: track, album: nil))
            }
        }
        if plays.isEmpty && !entries.isEmpty { throw HistoryError.noSongs }
        return plays
    }

    /// Adds only the plays not counted yet, and says how many. The two kinds
    /// of Spotify file, and a newer export, cover the same months; the shorter
    /// kind says only the minute, so a play is recognised by song and minute.
    @discardableResult
    public mutating func addSpotify(_ plays: [Play], file: String) -> Int {
        guard !spotify.files.contains(file) else { return 0 }
        spotify.files.append(file)
        var keys: [String: String] = [:]    // a history repeats the same songs thousands of times
        var seen: [String: Set<Int>] = [:]
        var added = 0
        for p in plays {
            let written = "\(p.artist)\u{0}\(p.track)"
            let key = keys[written] ?? trackKey(artist: p.artist, track: p.track)
            keys[written] = key
            var song = spotify.tracks[key] ?? SongPlays(p)
            if seen[key] == nil { seen[key] = Set(song.m ?? []) }
            guard seen[key]!.insert(p.ts / 60000).inserted else { continue }
            song.c += 1
            song.f = min(song.f, p.ts)
            if p.ts >= song.l { song.l = p.ts; song.al = p.album ?? song.al }
            if song.al == nil { song.al = p.album }
            spotify.tracks[key] = song
            spotify.first = spotify.first == 0 ? p.ts : min(spotify.first, p.ts)
            spotify.last = max(spotify.last, p.ts)
            added += 1
        }
        for (key, minutes) in seen { spotify.tracks[key]?.m = minutes.sorted() }
        spotify.plays += added
        return added
    }

    // MARK: What it says

    /// Plays of an album are plays of its songs. Spotify and Last.fm often
    /// record the same plays, so each song takes the higher count, not the sum.
    public func stats(for album: Album) -> AlbumStats? {
        guard !isEmpty else { return nil }
        var s = AlbumStats()
        var seen = Set<String>()
        for track in album.tracks {
            let key = trackKey(artist: album.artist, track: track.title)
            guard seen.insert(key).inserted else { continue }
            let found = [spotify.tracks[key], lastfm.tracks[key]].compactMap { $0 }
            guard let most = found.map(\.c).max() else { continue }
            s.plays += most
            s.first = min(s.first, found.map(\.f).min()!)
            s.last = max(s.last, found.map(\.l).max()!)
            if most > s.topCount { s.topCount = most; s.topTitle = track.title; s.topKey = key }
        }
        return s.plays > 0 ? s : nil
    }

    /// Albums of the history, the last played first.
    public func recentAlbums(limit: Int = 80) -> [PlayedAlbum] {
        var groups: [String: (album: PlayedAlbum, counts: [String: Int])] = [:]
        for source in [spotify.tracks, lastfm.tracks] {
            for (key, song) in source {
                let known = song.al.map { (album: $0, artist: song.ar) }
                    ?? resolved[key].flatMap { r in r.album.flatMap { a in r.artist.map { (album: a, artist: $0) } } }
                guard let known else { continue }
                let new = PlayedAlbum(artist: known.artist, album: known.album, last: 0, plays: 0)
                var g = groups[new.id] ?? (new, [:])
                g.album.last = max(g.album.last, song.l)
                g.counts[key] = max(g.counts[key] ?? 0, song.c)
                groups[new.id] = g
            }
        }
        return groups.values
            .map { g in
                var album = g.album
                album.plays = g.counts.values.reduce(0, +)
                return album
            }
            .sorted { $0.last != $1.last ? $0.last > $1.last : $0.id < $1.id }
            .prefix(limit).map { $0 }
    }

    /// Songs whose album is not known yet, the last played first.
    public func unresolved(limit: Int = 20) -> [(key: String, artist: String, track: String)] {
        [spotify.tracks, lastfm.tracks].flatMap { $0 }
            .filter { $0.value.al == nil && resolved[$0.key] == nil }
            .sorted { $0.value.l > $1.value.l }
            .prefix(limit)
            .map { ($0.key, $0.value.ar, $0.value.t) }
    }
}

extension Date {
    var milliseconds: Int { Int((timeIntervalSince1970 * 1000).rounded()) }
}

import Foundation

/// One song on an album. `preview` is Apple's free 30-second clip.
public struct Track: Codable, Hashable, Sendable, Identifiable {
    public var n: Int
    public var disc: Int
    public var title: String
    public var ms: Int
    public var preview: URL?

    public var id: String { "\(disc)-\(n)" }

    public init(n: Int, disc: Int, title: String, ms: Int, preview: URL? = nil) {
        self.n = n
        self.disc = disc
        self.title = title
        self.ms = ms
        self.preview = preview
    }
}

/// Two or three sentences from Wikipedia, with the page they came from.
public struct Blurb: Codable, Hashable, Sendable {
    public var text: String
    public var url: URL
}

/// Which list an album is on: the wall of albums you've heard, or "To listen".
public enum Shelf: String, Codable, Sendable, CaseIterable {
    case wall, queue
}

/// An album on the wall. The fields and their names match the web app, so a
/// backup saved from the web app opens in the native app unchanged.
public struct Album: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var itunesId: Int
    public var title: String
    public var artist: String
    public var year: Int?
    public var genre: String
    public var trackCount: Int
    public var durationMs: Int
    public var tracks: [Track]
    public var artwork: URL
    public var appleMusicUrl: URL?
    public var label: String?

    // What the person adds
    public var shelf: Shelf
    public var addedAt: Date
    public var rating: Int
    public var note: String
    public var listenedOn: String   // "YYYY-MM-DD", as in the web app
    public var blurb: Blurb?
    public var blurbTried: Bool

    public init(
        itunesId: Int, title: String, artist: String, year: Int?, genre: String,
        trackCount: Int, tracks: [Track], artwork: URL, appleMusicUrl: URL?, label: String?,
        shelf: Shelf = .wall, addedAt: Date = Date()
    ) {
        self.id = "itunes:\(itunesId)"
        self.itunesId = itunesId
        self.title = title
        self.artist = artist
        self.year = year
        self.genre = genre
        self.trackCount = trackCount
        self.durationMs = tracks.reduce(0) { $0 + $1.ms }
        self.tracks = tracks
        self.artwork = artwork
        self.appleMusicUrl = appleMusicUrl
        self.label = label
        self.shelf = shelf
        self.addedAt = addedAt
        self.rating = 0
        self.note = ""
        self.listenedOn = Album.day(addedAt)
        self.blurb = nil
        self.blurbTried = false
    }

    /// "1 hr 12 min", "53 min", "" — as the web app writes it.
    public var lengthText: String {
        let minutes = Int((Double(durationMs) / 60000).rounded())
        if minutes == 0 { return "" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }

    public var hasPreviews: Bool { tracks.contains { $0.preview != nil } }

    public static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // Backups from older versions miss some fields: fill in sensible defaults.
    private enum CodingKeys: String, CodingKey {
        case id, itunesId, title, artist, year, genre, trackCount, durationMs, tracks, artwork,
             appleMusicUrl, label, shelf, addedAt, rating, note, listenedOn, blurb, blurbTried
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itunesId = try c.decode(Int.self, forKey: .itunesId)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "itunes:\(itunesId)"
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decode(String.self, forKey: .artist)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        genre = try c.decodeIfPresent(String.self, forKey: .genre) ?? ""
        tracks = try c.decodeIfPresent([Track].self, forKey: .tracks) ?? []
        trackCount = try c.decodeIfPresent(Int.self, forKey: .trackCount) ?? tracks.count
        durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs) ?? tracks.reduce(0) { $0 + $1.ms }
        artwork = try c.decode(URL.self, forKey: .artwork)
        appleMusicUrl = try? c.decodeIfPresent(URL.self, forKey: .appleMusicUrl)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        shelf = (try? c.decodeIfPresent(Shelf.self, forKey: .shelf)) ?? .wall
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        rating = try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        listenedOn = try c.decodeIfPresent(String.self, forKey: .listenedOn) ?? Album.day(addedAt)
        blurb = try? c.decodeIfPresent(Blurb.self, forKey: .blurb)
        blurbTried = try c.decodeIfPresent(Bool.self, forKey: .blurbTried) ?? false
    }
}

/// The backup file the web app saves ("Settings → Backup → Save").
public struct Backup: Codable, Sendable {
    public var app: String
    public var version: Int
    public var library: [Album]

    public static func decode(_ data: Data) throws -> Backup {
        let decoder = JSONDecoder()
        // JavaScript writes dates as "2026-10-20T09:41:00.000Z".
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: try d.singleValueContainer(), debugDescription: "Unreadable date \(text)")
        }
        let backup = try decoder.decode(Backup.self, from: data)
        guard backup.app == "spinwall" else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Not a Spinwall backup"))
        }
        return backup
    }

    public init(library: [Album]) {
        app = "spinwall"
        version = 1
        self.library = library
    }

    /// The same JSON the web app writes, so a backup moves both ways.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, e in
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var c = e.singleValueContainer()
            try c.encode(f.string(from: date))
        }
        return try encoder.encode(self)
    }
}

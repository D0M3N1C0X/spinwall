import Foundation

/// One song on an album. `preview` is Apple's free 30-second clip.
public struct Track: Codable, Hashable, Sendable, Identifiable {
    public var n: Int
    public var disc: Int
    public var title: String
    public var ms: Int
    public var preview: URL?

    public var id: String { "\(disc)-\(n)" }

    /// "4:07", rounded to the second first, so 3:59.7 is 4:00.
    public var clock: String {
        let s = Int((Double(ms) / 1000).rounded())
        return ms > 0 ? String(format: "%d:%02d", s / 60, s % 60) : ""
    }

    public init(n: Int, disc: Int, title: String, ms: Int, preview: URL? = nil) {
        self.n = n
        self.disc = disc
        self.title = title
        self.ms = ms
        self.preview = preview
    }
}

extension Track {
    private enum CodingKeys: String, CodingKey { case n, disc, title, ms, preview }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        n = c.count(.n)
        disc = max(1, c.count(.disc))
        title = c.text(.title)
        ms = c.count(.ms)
        preview = c.link(.preview)
    }
}

/// Two or three sentences from Wikipedia, with the page they came from.
public struct Blurb: Codable, Hashable, Sendable {
    public var text: String
    public var url: URL

    public init(text: String, url: URL) {
        self.text = text
        self.url = url
    }
}

/// Which list an album is on: the wall of albums you've heard, or "To listen".
public enum Shelf: String, Codable, Sendable, CaseIterable {
    case wall, queue
}

/// An album on the wall. The fields and their names match the web app, so a
/// backup saved from the web app opens in the native app unchanged.
public struct Album: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var itunesId: Int?       // nil when the album is not in Apple's catalogue
    public var title: String
    public var artist: String
    public var year: Int?
    public var genre: String
    public var trackCount: Int
    public var durationMs: Int
    public var tracks: [Track]
    public var artwork: URL?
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
        trackCount: Int, tracks: [Track], artwork: URL?, appleMusicUrl: URL?, label: String?,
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

    // Always the Gregorian calendar, whichever one the phone shows dates in.
    private static let calendar = Calendar(identifier: .gregorian)

    public static func day(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    private enum CodingKeys: String, CodingKey {
        case id, itunesId, title, artist, year, genre, trackCount, durationMs, tracks, artwork,
             appleMusicUrl, label, shelf, addedAt, rating, note, listenedOn, blurb, blurbTried
    }

    /// A backup may be hand-edited, cut short or written by another version, so
    /// each field is checked as in the web app's backup.js. Only an album
    /// without a title is refused.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let number = c.count(.itunesId)
        itunesId = number > 0 ? number : nil
        title = c.text(.title).trimmingCharacters(in: .whitespacesAndNewlines)
        let written = c.text(.id)
        id = written.isEmpty && number > 0 ? "itunes:\(number)" : written
        guard !title.isEmpty, !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "An album without a title"))
        }
        artist = c.text(.artist)
        let released = c.count(.year)
        year = released > 0 ? released : nil
        genre = c.text(.genre)
        tracks = (try? c.decode([Lossy<Track>].self, forKey: .tracks))?.compactMap(\.value) ?? []
        trackCount = c.count(.trackCount)
        if trackCount == 0 { trackCount = tracks.count }
        durationMs = c.count(.durationMs)
        artwork = c.link(.artwork)
        appleMusicUrl = c.link(.appleMusicUrl)
        label = c.text(.label)
        shelf = (try? c.decode(Shelf.self, forKey: .shelf)) ?? .wall
        addedAt = JSDate.read(c.text(.addedAt)) ?? Date()
        rating = min(5, c.count(.rating))
        note = c.text(.note, max: 20000)
        let day = c.text(.listenedOn)
        listenedOn = day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil ? day : ""
        blurb = (try? c.decodeIfPresent(Blurb.self, forKey: .blurb)).flatMap { $0 }
        if blurb?.url.scheme != "https" || blurb?.text.isEmpty == true { blurb = nil }
        blurbTried = (try? c.decode(Bool.self, forKey: .blurbTried)) ?? false
    }
}

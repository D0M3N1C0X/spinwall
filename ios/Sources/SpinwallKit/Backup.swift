import Foundation

/// The backup file ("Settings → Backup → Save"), the same in the web app and here,
/// so a wall moves both ways with its listening history.
public struct Backup: Sendable {
    public var library: [Album]
    public var history: ListeningHistory
    /// Entries that could not be read and were left out.
    public var skipped = 0

    public init(library: [Album], history: ListeningHistory = ListeningHistory()) {
        self.library = library
        self.history = history
    }

    /// nil when the file isn't a Spinwall backup.
    public static func read(_ data: Data) -> Backup? {
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data), file.app == "spinwall" else { return nil }
        var seen = Set<String>()
        let library = file.library.compactMap(\.value).filter { seen.insert($0.id).inserted }
        var backup = Backup(library: library, history: file.history?.value ?? ListeningHistory())
        backup.skipped = file.library.count - library.count
        return backup
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, e in
            var c = e.singleValueContainer()
            try c.encode(JSDate.write(date))
        }
        return try encoder.encode(BackupFile(library: library, history: history))
    }
}

private struct BackupFile: Codable {
    var app = "spinwall"
    var version = 1
    var exportedAt: String?
    var library: [Lossy<Album>]
    var history: Lossy<ListeningHistory>?

    init(library: [Album], history: ListeningHistory) {
        exportedAt = JSDate.write(Date())
        self.library = library.map { Lossy(value: $0) }
        self.history = Lossy(value: history)
    }

    private enum CodingKeys: String, CodingKey { case app, version, exportedAt, library, history }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = try c.decode(String.self, forKey: .app)
        library = try c.decode([Lossy<Album>].self, forKey: .library)
        history = try? c.decode(Lossy<ListeningHistory>.self, forKey: .history)
    }
}

/// An entry that is nil instead of making the whole file unreadable.
struct Lossy<Value: Codable>: Codable {
    var value: Value?

    init(value: Value?) { self.value = value }
    init(from decoder: Decoder) { value = try? Value(from: decoder) }
    func encode(to encoder: Encoder) throws {
        if let value { try value.encode(to: encoder) } else {
            var c = encoder.singleValueContainer()
            try c.encodeNil()
        }
    }
}

/// Dates as JavaScript writes them: "2026-10-20T09:41:00.000Z".
enum JSDate {
    static func read(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let date = f.date(from: text) { return date }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }

    static func write(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}

/// Fields from a file anyone may have edited: a wrong type counts as missing.
extension KeyedDecodingContainer {
    func text(_ key: Key, max: Int = 500) -> String {
        String(((try? decode(String.self, forKey: key)) ?? "").prefix(max))
    }

    /// A whole number, zero or more.
    func count(_ key: Key) -> Int {
        guard let v = try? decode(Double.self, forKey: key), v.isFinite, v > 0, v < 9e15 else { return 0 }
        return Int(v.rounded())
    }

    /// Only https links are kept.
    func link(_ key: Key) -> URL? {
        guard let url = URL(string: text(key, max: 4000)), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }
}

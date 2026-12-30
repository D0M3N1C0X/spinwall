#if DEBUG
import SwiftUI
import SpinwallKit

/// For the UI tests and the pictures in the README: the app with invented albums,
/// a new empty library at each start and no network. Not in the released app.
///
///     -invented <albums on the wall> [-queue <albums on To listen>] [-offline]
enum TestCatalogue {
    @MainActor static func modelIfAsked() -> AppModel? {
        let prefs = UserDefaults(suiteName: "invented")!
        guard ProcessInfo.processInfo.arguments.contains("-invented") else { return nil }
        prefs.removePersistentDomain(forName: "invented")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("invented-\(UUID().uuidString)")
        let store = LibraryStore(folder: folder)
        let wall = UserDefaults.standard.integer(forKey: "invented"), queue = UserDefaults.standard.integer(forKey: "queue")
        store.restore(Backup(library: (0..<wall + queue).map { album($0, shelf: $0 < wall ? .wall : .queue) }))
        let offline = ProcessInfo.processInfo.arguments.contains("-offline")
        let clip = folder.appendingPathComponent("clip.wav")
        try? silence().write(to: clip)
        let answer: CatalogClient.Fetch = { url in
            if url.host?.hasSuffix("mzstatic.com") == true { return cover(Int(url.pathComponents[url.pathComponents.count - 2]) ?? 0) }
            if offline { throw URLError(.notConnectedToInternet) }
            return try json(url, clip: clip)
        }
        Covers.fetch = answer
        return AppModel(store: store, catalogue: CatalogClient(country: "us", fetch: answer), prefs: prefs)
    }

    static let records: [(String, String, Int, String)] = [
        ("Salt Hours", "Marea Lunga", 2019, "Ambient"), ("Paper Trams", "The Night Porters", 2004, "Indie"),
        ("Low Orange Sun", "Ada Verne", 1977, "Soul"), ("Concrete Garden", "Hollow Kite", 2012, "Electronic"),
        ("Seven Small Rivers", "Imre Solano Quartet", 1961, "Jazz"), ("Glass Weather", "Nord Aveny", 1998, "Pop"),
        ("Postcards from Nowhere in Particular", "Lena Quist & The Long Way Home", 2021, "Folk"), ("Radio Tundra", "Radio Tundra", 1983, "New Wave"),
        ("Copper", "June Okafor", 2016, "R&B"), ("Half a Moon", "Teatro Minimo", 1972, "Progressive"),
        ("Slow Engines", "Veld", 2008, "Post-Rock"), ("Velvet Arithmetic", "Sum of Parts", 2023, "Electronic"),
        ("Atlas of Kitchens", "Bruna Mota", 1968, "Bossa Nova"), ("North Pier", "Eleven Gulls", 1994, "Shoegaze"),
        ("The Good Umbrella", "Marlow & Finch", 1970, "Folk"), ("Bright Machinery", "Kaito Rei", 1981, "Synth-Pop"),
        ("Red Thread", "Sofia Amaral", 2014, "Classical"), ("Minor Holidays", "Coast Road", 2001, "Indie"),
        ("Zero Gravity Tea Room", "Orbital Aunties", 1999, "Electronic"), ("Ferns", "Ferns", 2018, "Ambient"),
        ("Sunday Voltage", "The Capacitors", 1979, "Punk"), ("Dust & Honey", "Clementine Rhodes", 1965, "Country"),
        ("Quarter to Blue", "Imre Solano Quartet", 1959, "Jazz"), ("Tall Grass Choir", "Ode Lind", 2010, "Choral"),
    ]
    static let songs = ["Opening Hours", "The Long Corridor", "Second Window", "Blue Kettle", "Interlude", "Everyone You Know", "Lanterns", "Home by Six"]
    static let firstId = 1440857000

    static func album(_ i: Int, shelf: Shelf) -> Album {
        let r = records[i]
        var a = Album(
            itunesId: firstId + i, title: r.0, artist: r.1, year: r.2, genre: r.3, trackCount: songs.count,
            tracks: songs.enumerated().map { Track(n: $0.offset + 1, disc: 1, title: $0.element, ms: 171000 + $0.offset * 23000) },
            artwork: URL(string: "https://is1-ssl.mzstatic.com/test/\(i)/600x600bb.jpg"), appleMusicUrl: URL(string: "https://music.apple.com/us/album/\(firstId + i)"),
            label: "Invented Records", shelf: shelf, addedAt: Date().addingTimeInterval(Double(-i) * 86400))
        a.rating = (i * 3 + 2) % 6
        if i == 3 { a.note = "Late trains home, window seat." }
        return a
    }

    private static func json(_ url: URL, clip: URL) throws -> Data {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        func value(_ n: String) -> String { q.queryItems?.first { $0.name == n }?.value ?? "" }
        if url.host == "en.wikipedia.org" {
            if q.path == "/w/api.php" {
                let hit = records.first { value("srsearch").hasPrefix($0.0) }
                return try JSONSerialization.data(withJSONObject: ["query": ["search": hit.map { [["title": $0.0]] } ?? []]])
            }
            let r = records.first { $0.0.replacingOccurrences(of: " ", with: "_") == url.lastPathComponent } ?? records[0]
            let text = "\(r.0) is an album by \(r.1), released in \(r.2). It does not exist: it was invented to show how this page looks."
            return try JSONSerialization.data(withJSONObject: ["type": "standard", "extract": text])
        }
        func collection(_ i: Int) -> [String: Any] {
            let r = records[i]
            return ["wrapperType": "collection", "collectionId": firstId + i, "collectionName": r.0, "artistName": r.1, "primaryGenreName": r.3,
                    "releaseDate": "\(r.2)-03-01T08:00:00Z", "trackCount": songs.count, "artworkUrl100": "https://is1-ssl.mzstatic.com/test/\(i)/100x100bb.jpg",
                    "collectionViewUrl": "https://music.apple.com/us/album/\(firstId + i)?uo=4", "copyright": "℗ \(r.2) Invented Records"]
        }
        func tracks(_ i: Int) -> [[String: Any]] {
            songs.enumerated().map { k, name in
                collection(i).merging(["wrapperType": "track", "kind": "song", "trackName": name, "trackNumber": k + 1, "discNumber": 1,
                                       "trackTimeMillis": 171000 + k * 23000, "previewUrl": clip.absoluteString]) { $1 }
            }
        }
        let results: [[String: Any]]
        if q.path == "/lookup" {
            let ids = value("id").split(separator: ",").compactMap { Int($0) }.map { $0 - firstId }.filter(records.indices.contains)
            results = ids.flatMap { [collection($0)] + (value("entity") == "song" ? tracks($0) : []) }
        } else {
            let term = value("term").lowercased()
            let hits = records.indices.filter { "\(records[$0].0) \(records[$0].1)".lowercased().contains(term) }
            results = value("entity") == "song" ? hits.flatMap(tracks) : value("entity") == "album" ? hits.map(collection) : []
        }
        return try JSONSerialization.data(withJSONObject: ["results": results])
    }

    /// Thirty seconds of silence.
    private static func silence() -> Data {
        let rate: UInt32 = 8000, size = rate * 30
        var d = Data("RIFF".utf8)
        func add<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        add(36 + size); d += Data("WAVEfmt ".utf8); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(rate); add(rate); add(UInt16(1)); add(UInt16(8))
        d += Data("data".utf8); add(size); d += Data(repeating: 128, count: Int(size))
        return d
    }

    /// Simple drawings, a different one for each record.
    private static func cover(_ i: Int) -> Data {
        let palettes: [[UInt32]] = [
            [0x0f3d4c, 0xe8b04b, 0xf3ead7], [0xd9482b, 0x1c1b29, 0xf6d9b8], [0xf28c28, 0x5b1a2e, 0xffe2b0], [0x1f5f4a, 0xc9e265, 0x0c1f1a],
            [0x2440c8, 0xf5f0e6, 0xf2b41b], [0xa9d3e6, 0x1b3a57, 0xf7fbfd], [0xc98b6b, 0x2f2a26, 0xefe3d3], [0x5b2a86, 0xff5d73, 0xffd166],
        ]
        let c = palettes[(i * 5 + i / 8) % 8].map { UIColor(red: CGFloat($0 >> 16) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1) }
        let one = UIGraphicsImageRendererFormat()
        one.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600), format: one).jpegData(withCompressionQuality: 0.9) { ctx in
            func fill(_ k: Int, _ path: UIBezierPath) { c[k].setFill(); path.fill() }
            fill(0, UIBezierPath(rect: CGRect(x: 0, y: 0, width: 600, height: 600)))
            switch i % 5 {
            case 0:
                fill(1, UIBezierPath(ovalIn: CGRect(x: 130, y: 150, width: 340, height: 340)))
                fill(2, UIBezierPath(rect: CGRect(x: 0, y: 320, width: 600, height: 280)))
                for y in [400, 460, 530] { fill(0, UIBezierPath(rect: CGRect(x: 0, y: y, width: 600, height: 10))) }
            case 1:
                for k in 0..<7 { fill(k % 2 == 0 ? 1 : 2, UIBezierPath(rect: CGRect(x: 40 + k * 76, y: 90 + (k * 137 + i * 31) % 260, width: 52, height: 600))) }
            case 2:
                for k in 0..<6 { fill([1, 2, 0][k % 3], UIBezierPath(ovalIn: CGRect(x: 30 + k * 44, y: 30 + k * 44, width: 540 - k * 88, height: 540 - k * 88))) }
            case 3:
                let hills = UIBezierPath()
                for (k, p) in [(0, 600), (220, 170), (380, 420), (470, 280), (600, 600)].enumerated() {
                    k == 0 ? hills.move(to: CGPoint(x: p.0, y: p.1)) : hills.addLine(to: CGPoint(x: p.0, y: p.1))
                }
                fill(1, hills)
                fill(2, UIBezierPath(ovalIn: CGRect(x: 388, y: 78, width: 124, height: 124)))
            default:
                for k in 0..<16 { fill((k * 5 + i) % 3, UIBezierPath(roundedRect: CGRect(x: k % 4 * 150, y: k / 4 * 150, width: 150, height: 150), cornerRadius: (k * 7 + i) % 3 == 0 ? 75 : 0)) }
            }
        }
    }
}
#endif

import Foundation

/// A search result: enough to show a row and add the album.
public struct AlbumHit: Hashable, Sendable, Identifiable {
    public var itunesId: Int
    public var title: String
    public var artist: String
    public var year: Int?
    public var trackCount: Int?
    public var thumb: URL?
    public var id: Int { itunesId }
}

/// Apple's public iTunes Search API: free, no account. Mirrors sources.js.
public struct CatalogClient: Sendable {
    /// Asks the network for an address. Replaced by canned answers in the checks.
    public typealias Fetch = @Sendable (URL) async throws -> Data

    public var country: String
    private let fetch: Fetch

    public init(country: String? = nil, fetch: @escaping Fetch = CatalogClient.network) {
        let region = (country ?? Locale.current.region?.identifier ?? "US").lowercased()
        self.country = region.range(of: "^[a-z]{2}$", options: .regularExpression) != nil ? region : "us"
        self.fetch = fetch
    }

    public static let network: Fetch = { url in
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError.unavailable }
        return data
    }

    // MARK: Search

    public func searchAlbums(_ term: String, limit: Int = 25) async throws -> [AlbumHit] {
        let items = try await get("search", ["term": term, "entity": "album", "limit": "\(limit)"])
        return items.filter { $0.wrapperType == "collection" }.compactMap(\.albumHit)
    }

    /// Apple's album search ranks singles above famous albums ("Blonde Frank Ocean"
    /// doesn't find Blonde). Searching songs and grouping them by album does much
    /// better; album results follow, and singles and EPs go last.
    public func smartSearch(_ term: String) async throws -> [AlbumHit] {
        async let songItems = (try? get("search", ["term": term, "entity": "song", "limit": "100"])) ?? []
        async let plain = searchAlbums(term, limit: 50)
        var counts: [Int: (n: Int, hit: AlbumHit)] = [:]
        var order: [Int] = []
        for item in await songItems {
            guard let hit = item.albumHit else { continue }
            if counts[hit.itunesId] == nil { order.append(hit.itunesId); counts[hit.itunesId] = (0, hit) }
            counts[hit.itunesId]!.n += 1
        }
        let fromSongs = order.enumerated()
            .sorted { (counts[$0.element]!.n, -$0.offset) > (counts[$1.element]!.n, -$1.offset) }
            .map { counts[$0.element]!.hit }
        return Self.rank(fromSongs + (try await plain), for: term)
    }

    /// Best match for an album named in someone's listening history. The search
    /// ranks some famous albums surprisingly low, so if the first try misses,
    /// the artist's whole discography is read instead.
    public func findAlbum(artist: String, title: String) async throws -> AlbumHit? {
        let a = norm(artist), t = norm(title)
        func pick(_ list: [AlbumHit]) -> AlbumHit? {
            let theirs = list.filter { norm($0.artist) == a }
            return theirs.first { $0.title.lowercased() == title.lowercased() }
                ?? theirs.first { norm($0.title) == t }
                ?? theirs.first { norm($0.title).hasPrefix(t) || t.hasPrefix(norm($0.title)) }
        }
        if let hit = pick(try await searchAlbums("\(artist) \(title)", limit: 15)) { return hit }
        let artists = try await get("search", ["term": artist, "entity": "musicArtist", "limit": "5"])
        guard let id = artists.first(where: { norm($0.artistName ?? "") == a })?.artistId else { return nil }
        let albums = try await get("lookup", ["id": "\(id)", "entity": "album", "limit": "200"])
        return pick(albums.filter { $0.wrapperType == "collection" }.compactMap(\.albumHit))
    }

    /// The album a song first came out on: not a single, a remix, a compilation
    /// or a special edition, and the earliest release.
    public func albumOfSong(artist: String, track: String) async throws -> (album: String, artist: String)? {
        let a = norm(artist), t = norm(track)
        func score(_ r: ITunesItem) -> Int {
            let name = r.collectionName ?? ""
            return (isSingle(name) || norm(name) == t ? 2 : 0)
                + (name.matches(#"\b(greatest hits|best of|hits|collection|essential|anthology|live|karaoke|tribute)\b"#) ? 2 : 0)
                + (name.matches(#"\b(remix|edition|deluxe|anniversary|remaster(ed)?|drumless|instrumental)\b"#) ? 1 : 0)
        }
        for term in ["\(artist) \(track)", track] {
            let hit = try await get("search", ["term": term, "entity": "song", "limit": "50"])
                .filter { r in
                    r.collectionName != nil && norm(r.trackName ?? "") == t
                        && [r.artistName, r.collectionArtistName].contains { $0.map { norm($0) == a || norm($0).hasPrefix("\(a) ") } ?? false }
                }
                .min { (score($0), $0.releaseDate ?? "9999") < (score($1), $1.releaseDate ?? "9999") }
            if let hit { return (hit.collectionName!, hit.collectionArtistName ?? artist) }
        }
        return nil
    }

    static func rank(_ hits: [AlbumHit], for term: String) -> [AlbumHit] {
        let words = norm(term)
        var seen = Set<Int>()
        let unique = hits.filter { seen.insert($0.itunesId).inserted }
        func score(_ h: AlbumHit, _ i: Int) -> Double {
            let exact = words == "\(norm(h.artist)) \(norm(h.title))" || words == "\(norm(h.title)) \(norm(h.artist))"
            let single = isSingle(h.title)
            return (exact ? 0 : 1) + (single ? 2 : 0) + Double(i) / 1000
        }
        return unique.enumerated()
            .map { (score($1, $0), $1) }
            .sorted { $0.0 < $1.0 }
            .prefix(40)
            .map(\.1)
    }

    // MARK: Album

    /// The album with its songs, each with a 30-second preview when Apple has one.
    public func lookupAlbum(_ itunesId: Int, country: String? = nil) async throws -> Album {
        let items = try await get("lookup", ["id": "\(itunesId)", "entity": "song", "limit": "200"], country: country)
        guard var album = items.first(where: { $0.wrapperType == "collection" })?.album else { throw CatalogError.notFound }
        album.tracks = items
            .filter { $0.wrapperType == "track" && $0.kind == "song" }
            .sorted { ($0.discNumber ?? 1, $0.trackNumber ?? 0) < ($1.discNumber ?? 1, $1.trackNumber ?? 0) }
            .map { Track(n: $0.trackNumber ?? 0, disc: $0.discNumber ?? 1, title: $0.trackName ?? "", ms: $0.trackTimeMillis ?? 0, preview: $0.previewUrl) }
        if album.trackCount == 0 { album.trackCount = album.tracks.count }
        album.durationMs = album.tracks.reduce(0) { $0 + $1.ms }
        return album
    }

    /// Many albums with few requests, because Apple allows only some a minute.
    /// They come without songs, in the order of `ids`; what the catalogue does not have is missing.
    public func lookupAlbums(_ ids: [Int], country: String? = nil) async throws -> [Album] {
        var found: [Int: Album] = [:]
        func ask(_ list: [Int], _ store: String?) async throws {
            for start in stride(from: 0, to: list.count, by: 100) {
                let some = list[start..<min(start + 100, list.count)].map(String.init).joined(separator: ",")
                for item in try await get("lookup", ["id": some], country: store) where item.wrapperType == "collection" {
                    if let id = item.collectionId, let album = item.album { found[id] = album }
                }
            }
        }
        try await ask(ids, country)
        // Not every country's shop sells every edition: try here for what is missing there.
        let missing = ids.filter { found[$0] == nil }
        if !missing.isEmpty, let country, country != self.country { try? await ask(missing, nil) }
        return ids.compactMap { found[$0] }
    }

    // MARK: Networking

    private func get(_ path: String, _ params: [String: String], country: String? = nil) async throws -> [ITunesItem] {
        let url = address("https://itunes.apple.com/\(path)", params.merging(["country": country ?? self.country, "lang": "en_us"]) { a, _ in a })
        return try JSONDecoder().decode(ITunesResponse.self, from: try await fetch(url)).results
    }

    // MARK: Wikipedia

    /// Two or three sentences about the album, or nil when Wikipedia has no page for it.
    public func blurb(title: String, artist: String) async throws -> Blurb? {
        let found = try await fetch(address("https://en.wikipedia.org/w/api.php", [
            "action": "query", "list": "search", "srsearch": "\(title) \(artist) album", "srlimit": "5", "format": "json",
        ]))
        let t = norm(title), a = norm(artist)
        // "In Rainbows" must beat "In Rainbows – From the Basement": pages titled
        // exactly like the album, or "Album (… album)", are tried first.
        let hits = (try JSONDecoder().decode(WikiSearch.self, from: found).query?.search ?? []).map(\.title).filter { norm($0).contains(t) }
        func exact(_ s: String) -> Bool { norm(s) == t || s.matches(#"\balbum\)$"#) }
        for hit in hits.filter(exact) + hits.filter({ !exact($0) }) {
            var allowed = CharacterSet.urlPathAllowed
            allowed.remove(charactersIn: "/")
            let name = hit.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: allowed) ?? hit
            guard let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(name)") else { continue }
            let page = try JSONDecoder().decode(WikiPage.self, from: try await fetch(url))
            let text = page.extract ?? ""
            guard page.type != "disambiguation", norm(text).contains(a), text.matches(#"\b(album|ep|mixtape|soundtrack|record)\b"#) else { continue }
            return Blurb(text: Self.opening(of: text), url: page.content_urls?.desktop?.page ?? URL(string: "https://en.wikipedia.org/wiki/\(name)")!)
        }
        return nil
    }

    /// Whole sentences, up to about 340 characters.
    static func opening(of text: String) -> String {
        var out = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { _, _, range, stop in
            if !out.isEmpty, out.count + text[range].count > 340 { stop = true; return }
            out += text[range]
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private func isSingle(_ title: String) -> Bool { title.matches(#" - (single|ep)$"#) }

/// URLComponents leaves "+" as it is, and servers read it as a space.
private func address(_ base: String, _ params: [String: String]) -> URL {
    var url = URLComponents(string: base)!
    url.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return url.url!
}

private struct WikiSearch: Decodable {
    struct Query: Decodable { var search: [Hit] }
    struct Hit: Decodable { var title: String }
    var query: Query?
}

private struct WikiPage: Decodable {
    struct Links: Decodable { var desktop: Link? }
    struct Link: Decodable { var page: URL? }
    var type: String?
    var extract: String?
    var content_urls: Links?
}

public enum CatalogError: Error, Sendable {
    case notFound, unavailable
}

struct ITunesResponse: Decodable { var results: [ITunesItem] }

struct ITunesItem: Decodable {
    var wrapperType: String?
    var kind: String?
    var collectionId: Int?
    var artistId: Int?
    var collectionName: String?
    var artistName: String?
    var collectionArtistName: String?
    var trackName: String?
    var trackNumber: Int?
    var discNumber: Int?
    var trackTimeMillis: Int?
    var trackCount: Int?
    var previewUrl: URL?
    var artworkUrl100: String?
    var releaseDate: String?
    var primaryGenreName: String?
    var collectionViewUrl: String?
    var copyright: String?

    var year: Int? { releaseDate.flatMap { Int($0.prefix(4)) } }

    func artwork(_ size: Int) -> URL? {
        guard let url = artworkUrl100 else { return nil }
        return URL(string: url.replacingOccurrences(of: #"/\d+x\d+bb\.(jpg|png)$"#, with: "/\(size)x\(size)bb.jpg", options: .regularExpression))
    }

    var albumHit: AlbumHit? {
        guard let id = collectionId, let title = collectionName else { return nil }
        return AlbumHit(itunesId: id, title: title, artist: collectionArtistName ?? artistName ?? "", year: year, trackCount: trackCount, thumb: artwork(120))
    }

    /// The album without its songs.
    var album: Album? {
        guard let id = collectionId, let title = collectionName else { return nil }
        let page = collectionViewUrl?.replacingOccurrences(of: #"\?uo=\d+$"#, with: "", options: .regularExpression)
        return Album(
            itunesId: id, title: title, artist: artistName ?? "", year: year, genre: primaryGenreName ?? "",
            trackCount: trackCount ?? 0, tracks: [], artwork: artwork(600),
            appleMusicUrl: page.flatMap { URL(string: $0) }, label: labelFrom(copyright: copyright)
        )
    }
}

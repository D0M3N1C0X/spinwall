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
    public var country: String
    private let session: URLSession

    public init(country: String? = nil, session: URLSession = .shared) {
        let region = (country ?? Locale.current.region?.identifier ?? "US").lowercased()
        self.country = region.count == 2 ? region : "us"
        self.session = session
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
        let fromSongs = order.sorted { counts[$0]!.n > counts[$1]!.n }.map { counts[$0]!.hit }
        return Self.rank(fromSongs + (try await plain), for: term)
    }

    static func rank(_ hits: [AlbumHit], for term: String) -> [AlbumHit] {
        let words = norm(term)
        var seen = Set<Int>()
        let unique = hits.filter { seen.insert($0.itunesId).inserted }
        func score(_ h: AlbumHit, _ i: Int) -> Double {
            let exact = words == "\(norm(h.artist)) \(norm(h.title))" || words == "\(norm(h.title)) \(norm(h.artist))"
            let single = h.title.range(of: #" - (single|ep)$"#, options: [.regularExpression, .caseInsensitive]) != nil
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
    public func lookupAlbum(_ itunesId: Int) async throws -> Album {
        let items = try await get("lookup", ["id": "\(itunesId)", "entity": "song"])
        guard let a = items.first(where: { $0.wrapperType == "collection" }), let artwork = a.artwork(600) else {
            throw CatalogError.notFound
        }
        let tracks = items
            .filter { $0.wrapperType == "track" && $0.kind == "song" }
            .sorted { ($0.discNumber ?? 1, $0.trackNumber ?? 0) < ($1.discNumber ?? 1, $1.trackNumber ?? 0) }
            .map { Track(n: $0.trackNumber ?? 0, disc: $0.discNumber ?? 1, title: $0.trackName ?? "", ms: $0.trackTimeMillis ?? 0, preview: $0.previewUrl) }
        return Album(
            itunesId: itunesId,
            title: a.collectionName ?? "",
            artist: a.artistName ?? "",
            year: a.year,
            genre: a.primaryGenreName ?? "",
            trackCount: a.trackCount ?? tracks.count,
            tracks: tracks,
            artwork: artwork,
            appleMusicUrl: a.collectionViewUrl.flatMap { URL(string: $0.replacingOccurrences(of: #"\?uo=\d+$"#, with: "", options: .regularExpression)) },
            label: labelFrom(copyright: a.copyright)
        )
    }

    // MARK: Networking

    private func get(_ path: String, _ params: [String: String]) async throws -> [ITunesItem] {
        var url = URLComponents(string: "https://itunes.apple.com/\(path)")!
        url.queryItems = (params.merging(["country": country, "lang": "en_us"]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, response) = try await session.data(from: url.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError.unavailable }
        return try JSONDecoder().decode(ITunesResponse.self, from: data).results
    }
}

public enum CatalogError: Error, Sendable {
    case notFound, unavailable
}

struct ITunesResponse: Decodable { var results: [ITunesItem] }

struct ITunesItem: Decodable {
    var wrapperType: String?
    var kind: String?
    var collectionId: Int?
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
}

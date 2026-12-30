import Foundation

/// A wall written in a link, as in the web app's share.js. There is no server
/// to keep it on: the link holds Apple's number of each album, in order, plus
/// the name and stars if the person chose to add them, all after the `#`.
///
///     #wall=nu4f8g-nu4f8h&from=it&stars=50&name=Ada&list=queue
public struct SharedWall: Hashable, Sendable {
    public static let webApp = "https://d0m3n1c0x.github.io/spinwall/"
    public static let maxAlbums = 200
    public static let maxName = 40

    public var ids: [Int]
    public var ratings: [Int]
    public var name: String
    public var queue: Bool
    public var country: String

    // MARK: Writing

    /// The link, how many albums are in it, and how many did not fit or are not in Apple's catalogue.
    public static func link(
        albums: [Album], name: String = "", stars: Bool = false, queue: Bool = false, country: String = "us"
    ) -> (url: URL, shared: Int, left: Int) {
        let shared = albums.filter { ($0.itunesId ?? 0) > 0 }.prefix(maxAlbums)
        var parts = ["wall=" + shared.map { String($0.itunesId!, radix: 36) }.joined(separator: "-"), "from=\(country)"]
        if stars, shared.contains(where: { $0.rating > 0 }) { parts.append("stars=" + shared.map { String($0.rating) }.joined()) }
        let name = cleanName(name)
        if !name.isEmpty { parts.append("name=" + encode(name)) }
        if queue { parts.append("list=queue") }
        return (URL(string: "\(webApp)#\(parts.joined(separator: "&"))")!, shared.count, albums.count - shared.count)
    }

    // MARK: Reading

    /// nil when the text holds no wall. `ids` is empty when it holds a damaged
    /// one. Anyone can write such a link, so only numbers of the right shape get through.
    public init?(link: String) {
        guard let hash = link.firstIndex(of: "#") else { return nil }
        var values: [String: String] = [:]
        for pair in link[link.index(after: hash)...].trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "&") {
            let p = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if values[p[0]] == nil { values[p[0]] = p.count > 1 ? Self.decode(p[1]) : "" }
        }
        guard let wall = values["wall"] else { return nil }
        let stars = Array(values["stars"] ?? "")
        ids = []
        ratings = []
        for (i, part) in wall.split(separator: "-", omittingEmptySubsequences: false).enumerated() {
            let plain = (1...9).contains(part.utf8.count) && part.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) }
            guard plain, let id = Int(part, radix: 36), id > 0, !ids.contains(id), ids.count < Self.maxAlbums else { continue }
            ids.append(id)
            ratings.append(i < stars.count && "12345".contains(stars[i]) ? Int(String(stars[i]))! : 0)
        }
        name = Self.cleanName(values["name"] ?? "")
        queue = values["list"] == "queue"
        let from = values["from"] ?? ""
        country = from.range(of: "^[a-z]{2}$", options: .regularExpression) != nil ? from : "us"
    }

    // MARK: Words

    /// Control characters go, and so do the marks that turn the direction of
    /// text: a name must not disguise what follows it.
    public static func cleanName(_ s: String) -> String {
        let spaced = s.replacingPattern(#"[\p{Cc}\u200E\u200F\u2028-\u202E\u2066-\u2069]"#, with: " ")
            .replacingPattern(#"\s+"#, with: " ")
            .trimmingCharacters(in: .whitespaces)
        return String(spaced.prefix(maxName)).trimmingCharacters(in: .whitespaces)
    }

    public static func title(name: String, queue: Bool) -> String {
        if queue { return name.isEmpty ? "To listen" : "\(name) wants to listen to" }
        return name.isEmpty ? "A wall of albums" : "\(name)’s wall"
    }

    /// What the picture shows, for whoever posts it and wants to add a description.
    public static func describe(name: String, queue: Bool, albums: [Album], centre: Int) -> String {
        func of(_ a: Album) -> String { a.artist.isEmpty ? a.title : "\(a.title) by \(a.artist)" }
        guard albums.indices.contains(centre) else { return title(name: name, queue: queue) }
        let others = albums.enumerated().filter { $0.offset != centre }.map(\.element)
        var named = others.prefix(8).map(of)
        if others.count > named.count { named.append("\(others.count - named.count) more") }
        let list = named.count > 1 ? "\(named.dropLast().joined(separator: ", ")) and \(named.last!)" : named.first
        let covers = "\(albums.count) album cover\(albums.count == 1 ? "" : "s")"
        return "\(title(name: name, queue: queue)): \(covers). In the centre, \(of(albums[centre]))." + (list.map { " Around it: \($0)." } ?? "")
    }

    // MARK: Private

    // As the browser writes and reads the values: a space is a plus sign.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")
    private static func encode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved.union(CharacterSet(charactersIn: " ")))!.replacingOccurrences(of: " ", with: "+")
    }
    private static func decode(_ s: String) -> String {
        let spaced = s.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }
}

import Foundation

/// Loose form of a title or name, so "OK Computer (Remastered)" matches "OK Computer".
/// Same rules as `norm` in the web app's sources.js.
public func norm(_ s: String) -> String {
    let raw = s.lowercased()
    // The same accents as the web app: other marks (Japanese, Hindi) change the letter and stay.
    var t = raw.decomposedStringWithCanonicalMapping
        .replacingPattern("[\\u0300-\\u036F]", with: "")
        .precomposedStringWithCanonicalMapping
    t = t.replacingPattern(#"\s*[(\[][^)\]]*[)\]]"#, with: "")
    t = t.replacingPattern(#"\s+-\s+.*\b(remaster(ed)?|version|edit|mix|live|mono|stereo|deluxe|edition|anniversary)\b.*$"#, with: "")
    t = t.replacingPattern(#"\s+(feat|ft)\.?\s.*$"#, with: "")
    t = t.replacingOccurrences(of: "&", with: " and ")
    t = t.replacingPattern(#"^the\s+"#, with: "")
    t = t.replacingPattern(#"[^\p{L}\p{M}\p{N}]+"#, with: " ")
        .trimmingCharacters(in: .whitespaces)
    // A name made only of signs ("÷") stays as it is.
    return t.isEmpty ? raw.trimmingCharacters(in: .whitespaces) : t
}

/// Key that identifies a song across Spotify, Last.fm and Apple's catalogue.
public func trackKey(artist: String, track: String) -> String { "\(norm(artist))|\(norm(track))" }

/// "℗ 2013 Daft Life Limited under exclusive license to Columbia Records" → "Columbia Records".
public func labelFrom(copyright: String?) -> String {
    guard var label = copyright, !label.isEmpty else { return "" }
    if let afterMark = label.firstMatch(#"^.*(?:℗|©|\(P\)|\(C\))\s*(?:\d{4})?[\s,]*(.*)$"#) { label = afterMark }
    if let licensee = label.firstMatch(#"under (?:exclusive )?licen[cs]e to (.+)$"#) { label = licensee }
    if let range = label.range(of: #"\.\s"#, options: .regularExpression) { label = String(label[..<range.lowerBound]) }
    return label.trimmingCharacters(in: CharacterSet(charactersIn: ".,").union(.whitespaces))
}

/// Compiled once: importing a history runs the same few patterns over thousands of titles.
private final class Patterns: @unchecked Sendable {
    static let shared = Patterns()
    private let cache = NSCache<NSString, NSRegularExpression>()

    func regex(_ pattern: String) -> NSRegularExpression? {
        if let known = cache.object(forKey: pattern as NSString) { return known }
        guard let new = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        cache.setObject(new, forKey: pattern as NSString)
        return new
    }
}

extension String {
    func replacingPattern(_ pattern: String, with replacement: String) -> String {
        guard let re = Patterns.shared.regex(pattern) else { return self }
        return re.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: replacement)
    }

    func matches(_ pattern: String) -> Bool {
        Patterns.shared.regex(pattern)?.firstMatch(in: self, range: NSRange(startIndex..., in: self)) != nil
    }

    /// First capture group of the first match.
    func firstMatch(_ pattern: String) -> String? {
        guard let re = Patterns.shared.regex(pattern),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: self) else { return nil }
        return String(self[r])
    }
}

// Checks SpinwallKit without Xcode: `swift run kit-check`, or `swift run kit-check --online`
// to also ask Apple's catalogue for a real album and its previews.

import Foundation
import SpinwallKit

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "  ✓ \(name)" : "  ✗ \(name) \(detail())")
    if !ok { failures += 1 }
}

enum JSON {
    static func day(_ ms: Int) -> String { String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ms) / 1000)).prefix(10)) }
}

print("Text matching")
check("strips remaster notes", norm("OK Computer (Remastered)") == "ok computer")
check("strips features", norm("Get Lucky (feat. Pharrell Williams and Nile Rodgers)") == "get lucky")
check("drops a leading The", norm("The Beatles") == "beatles")
check("folds accents and &", norm("Beyoncé & Jay-Z") == "beyonce and jay z", norm("Beyoncé & Jay-Z"))
check("keeps other alphabets", norm("Кино") == "кино" && norm("米津玄師") == "米津玄師" && norm("÷") == "÷")
check("track key", trackKey(artist: "Radiohead", track: "Karma Police") == "radiohead|karma police")

print("Label from copyright")
let labels = [
    ("℗ 1997 XL Recordings Ltd", "XL Recordings Ltd"),
    ("℗ 2013 Daft Life Limited under exclusive license to Columbia Records", "Columbia Records"),
    ("(P) 1959 Columbia Records", "Columbia Records"),
    ("℗ 2006 Universal Island Records Ltd. A Universal Music Company.", "Universal Island Records Ltd"),
    ("This Compilation ℗ 2011 Sony Music", "Sony Music"),
    ("Sub Pop Records", "Sub Pop Records"),
]
for (input, expected) in labels {
    let got = labelFrom(copyright: input)
    check(expected, got == expected, "got “\(got)”")
}

print("Web app backup")
let backupJSON = """
{"app":"spinwall","version":1,"exportedAt":"2026-10-20T10:00:00.000Z","library":[
 {"id":"itunes:1097861387","itunesId":1097861387,"title":"OK Computer","artist":"Radiohead","year":1997,
  "genre":"Alternative","trackCount":12,"durationMs":3220000,
  "tracks":[{"n":1,"disc":1,"title":"Airbag","ms":284000,"preview":"https://audio-ssl.itunes.apple.com/a.m4a"},
            {"n":2,"disc":1,"title":"Paranoid Android","ms":387000}],
  "artwork":"https://is1-ssl.mzstatic.com/image/thumb/x/600x600bb.jpg",
  "appleMusicUrl":"https://music.apple.com/us/album/ok-computer/1097861387",
  "addedAt":"2026-10-20T09:41:12.345Z","rating":5,"note":"Night drives","listenedOn":"2026-10-18",
  "blurb":null,"blurbTried":true,"colors":[[1,2,3]]}
]}
"""
if let backup = Backup.read(Data(backupJSON.utf8)) {
    let a = backup.library[0]
    check("opens the backup", backup.library.count == 1)
    check("keeps rating and note", a.rating == 5 && a.note == "Night drives")
    check("keeps preview links", a.tracks[0].preview != nil && a.tracks[1].preview == nil)
    check("reads JavaScript dates", Calendar(identifier: .gregorian).component(.year, from: a.addedAt) == 2026)
    check("length text", a.lengthText == "54 min", a.lengthText)
} else {
    check("opens the backup", false)
}

print("Damaged backup")
let damaged = """
{"app":"spinwall","library":[
 {"title":"By hand","id":"mine","itunesId":null,"artwork":"","year":null,"rating":99,"listenedOn":"yesterday",
  "tracks":[{"title":"A","ms":"long","preview":"http://example.com/a.m4a"}, 7],"appleMusicUrl":"javascript:alert(1)","shelf":"attic","blurb":{"text":"x","url":"http://a.b"}},
 {"title":"Again","id":"mine"}, {"artist":"No title","itunesId":4}, null, {"title":"Only a number","itunesId":5}],
 "history":{"spotify":{"tracks":{"a|b":{"ar":"A","t":"B","al":null,"c":3,"f":1000,"l":60000,"m":[0,1]},"bad|one":{"c":"x"}},"files":["f.json|10"],"plays":3,"first":1000,"last":60000},
  "lastfm":{"user":"ada","tracks":{},"plays":0},"resolved":{"a|b":false,"c|d":{"album":"X","artist":"C"}}}}
"""
if let b = Backup.read(Data(damaged.utf8)) {
    check("keeps what can be read, once", b.library.map(\.title) == ["By hand", "Only a number"] && b.skipped == 3, "\(b.library.map(\.title)) \(b.skipped)")
    let a = b.library[0]
    check("checks each field", a.rating == 5 && a.listenedOn == "" && a.shelf == .wall && a.blurb == nil && a.tracks.count == 1 && a.tracks[0].ms == 0)
    check("only https links", a.artwork == nil && a.appleMusicUrl == nil && a.tracks[0].preview == nil)
    check("keeps the history", b.history.spotify.tracks.count == 1 && b.history.spotify.files == ["f.json|10"] && b.history.lastfm.user == "ada")
    if let data = try? b.encoded(), let again = Backup.read(data), let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        check("history goes back as it came", again.history == b.history)
        let resolved = (raw["history"] as? [String: Any])?["resolved"] as? [String: Any]
        check("a song not found is `false`, as in the web app", resolved?["a|b"] as? Bool == false)
    } else { check("history goes back as it came", false) }
} else { check("opens a damaged backup", false) }
check("refuses other files", Backup.read(Data("[]".utf8)) == nil && Backup.read(Data("{\"app\":\"other\",\"library\":[]}".utf8)) == nil)

print("Spotify history")
let extended = """
[{"ts":"2026-03-01T10:00:30Z","master_metadata_track_name":"Airbag","master_metadata_album_artist_name":"Radiohead","master_metadata_album_album_name":"OK Computer","ms_played":200000},
 {"ts":"2026-03-01T10:09:00Z","master_metadata_track_name":"Airbag","master_metadata_album_artist_name":"Radiohead","master_metadata_album_album_name":"OK Computer","ms_played":29999},
 {"ts":"2026-04-01T10:00:00Z","master_metadata_track_name":"Paranoid Android - Remastered","master_metadata_album_artist_name":"Radiohead","master_metadata_album_album_name":"OK Computer","ms_played":380000},
 {"ts":"2026-04-02T10:00:00Z","master_metadata_track_name":"Airbag","master_metadata_album_artist_name":"Radiohead","master_metadata_album_album_name":"OK Computer","ms_played":200000},
 {"ts":"2026-04-02T10:00:00Z","master_metadata_track_name":null,"ms_played":900000}]
"""
let short = """
[{"endTime":"2026-03-01 10:00","artistName":"Radiohead","trackName":"Airbag","msPlayed":200000},
 {"endTime":"2026-05-01 08:00","artistName":"Кино","trackName":"Группа крови","msPlayed":200000}]
"""
do {
    var h = ListeningHistory()
    let first = try ListeningHistory.parseSpotify(Data(extended.utf8))
    check("reads the extended file, without skipped songs", first.count == 3, "\(first.count)")
    check("counts them", h.addSpotify(first, file: "a") == 3 && h.spotify.plays == 3)
    check("the same file twice adds nothing", h.addSpotify(first, file: "a") == 0 && h.spotify.plays == 3)
    let second = try ListeningHistory.parseSpotify(Data(short.utf8))
    check("a play in both kinds of file counts once", h.addSpotify(second, file: "b") == 1 && h.spotify.plays == 4)
    let ok = Album(itunesId: 1, title: "OK Computer", artist: "Radiohead", year: 1997, genre: "", trackCount: 2,
                   tracks: [Track(n: 1, disc: 1, title: "Airbag", ms: 1), Track(n: 2, disc: 1, title: "Paranoid Android", ms: 1)],
                   artwork: nil, appleMusicUrl: nil, label: nil)
    let s = h.stats(for: ok)
    check("plays of the album and its top song", s?.plays == 3 && s?.topTitle == "Airbag" && s?.topCount == 2, "\(String(describing: s))")
    check("last day it was played", s.map { JSON.day($0.last) } == "2026-04-02")
    check("suggests the album", h.recentAlbums().map(\.album) == ["OK Computer"] && h.recentAlbums().first?.plays == 3)
    check("asks for the album of other songs", h.unresolved().map(\.track) == ["Группа крови"])
    h.resolved[h.unresolved()[0].key] = .init(album: "Группа крови", artist: "Кино")
    check("then suggests it first", h.recentAlbums().map(\.album) == ["Группа крови", "OK Computer"] && h.unresolved().isEmpty)
} catch { check("reads Spotify files", false, "\(error)") }
func refusal(_ json: String) -> String { do { _ = try ListeningHistory.parseSpotify(Data(json.utf8)); return "" } catch { return error.localizedDescription } }
check("says why a file is refused", refusal("{").contains("couldn’t be read") && refusal("{}").contains("doesn’t look like") && refusal("[{}]").contains("No songs"))

print("Shared links (same cases as tests/share.test.mjs)")
do {
    func a(_ id: Int?, _ title: String, _ artist: String, _ rating: Int) -> Album {
        var x = Album(itunesId: id ?? 1, title: title, artist: artist, year: nil, genre: "", trackCount: 0, tracks: [], artwork: nil, appleMusicUrl: nil, label: nil)
        x.itunesId = id
        x.rating = rating
        return x
    }
    let albums = [a(1440857000, "Salt Hours", "Marea Lunga", 5), a(7, "Paper Trams", "The Night Porters", 0), a(1440857002, "Copper", "June Okafor", 3)]
    check("only the album numbers unless asked", SharedWall.link(albums: albums).url.absoluteString == "\(SharedWall.webApp)#wall=ntukdk-7-ntukdm&from=us")
    let full = SharedWall.link(albums: albums, name: "Zoë & Łukasz", stars: true, queue: true, country: "it").url.absoluteString
    check("writes what the web app writes", full == "\(SharedWall.webApp)#wall=ntukdk-7-ntukdm&from=it&stars=503&name=Zo%C3%AB+%26+%C5%81ukasz&list=queue", full)
    let back = SharedWall(link: full)
    check("comes back as it was", back?.ids == [1440857000, 7, 1440857002] && back?.ratings == [5, 0, 3] && back?.name == "Zoë & Łukasz" && back?.queue == true && back?.country == "it")
    let many = [a(nil, "By hand", "", 0)] + (0..<205).map { a(1440000000 + $0, "T", "", 0) }
    let link = SharedWall.link(albums: many)
    check("200 albums at most, the rest counted", link.shared == 200 && link.left == 6)
    check("not a wall", SharedWall(link: "https://example.com/") == nil && SharedWall(link: "#settings") == nil)
    check("a damaged wall is empty", SharedWall(link: "#wall=")?.ids == [] && SharedWall(link: "#wall=<script>-%00-0--zzzzzzzzzzzz")?.ids == [])
    let odd = SharedWall(link: "#wall=7-x!-7-8&stars=9a47&from=../../x&list=other&name=%E2%80%AEevil%00%0A%20%20name%20" + String(repeating: "x", count: 200))
    check("nothing odd gets in", odd?.ids == [7, 8] && odd?.ratings == [0, 0] && odd?.country == "us" && odd?.queue == false && odd?.name.hasPrefix("evil name x") == true && odd?.name.count == 40, "\(String(describing: odd))")
    check("stars stay with their album", SharedWall(link: "#wall=7-!-8&stars=125")?.ratings == [1, 5])
    let words = SharedWall.describe(name: "Ada", queue: false, albums: albums, centre: 1)
    check("describes the picture", words == "Ada’s wall: 3 album covers. In the centre, Paper Trams by The Night Porters. Around it: Salt Hours by Marea Lunga and Copper by June Okafor.", words)
}

print("Catalogue and Wikipedia (canned answers)")
do {
    let client = CatalogClient(country: "it") { url in
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        func value(_ n: String) -> String { q.queryItems?.first { $0.name == n }?.value ?? "" }
        func collection(_ id: Int, _ name: String) -> String {
            #"{"wrapperType":"collection","collectionId":\#(id),"collectionName":"\#(name)","artistName":"Ed Sheeran","trackCount":2,"artworkUrl100":"https://a.mzstatic.com/x/100x100bb.jpg","collectionViewUrl":"https://music.apple.com/x?uo=4"}"#
        }
        let body: String
        switch (q.path, value("entity")) {
        case ("/lookup", "song"):
            guard value("limit") == "200" else { throw CatalogError.unavailable }
            body = collection(1, "÷") + #",{"wrapperType":"track","kind":"song","trackName":"Dive","trackNumber":2,"trackTimeMillis":60000},{"wrapperType":"track","kind":"song","trackName":"Eraser","trackNumber":1,"trackTimeMillis":60000}"#
        case ("/lookup", "album"): body = collection(9, "Sung Late")
        case ("/lookup", _): body = value("country") == "us" ? collection(1, "One") : collection(2, "Two")
        case ("/search", "musicArtist"): body = #"{"wrapperType":"artist","artistName":"Ed Sheeran","artistId":3}"#
        case ("/search", "song"):
            body = #"{"trackName":"Dive","artistName":"Ed Sheeran","collectionName":"Greatest Hits","collectionId":5,"releaseDate":"2010"},{"trackName":"Dive","artistName":"Ed Sheeran","collectionName":"÷","collectionId":1,"releaseDate":"2017"}"#
        case ("/search", _): body = value("term") == "a + b" ? collection(4, "a + b") : ""
        case ("/w/api.php", _): return Data(#"{"query":{"search":[{"title":"Low – Live"},{"title":"Low (album)"}]}}"#.utf8)
        default:
            guard url.path.hasSuffix("Low_(album)") else { throw CatalogError.notFound }
            return Data(#"{"type":"standard","extract":"Low is an album by Ed Sheeran. It is short.","content_urls":{"desktop":{"page":"https://en.wikipedia.org/wiki/Low"}}}"#.utf8)
        }
        return Data("{\"results\":[\(body)]}".utf8)
    }
    let album = try await client.lookupAlbum(1)
    check("songs in order, with the length", album.tracks.map(\.title) == ["Eraser", "Dive"] && album.lengthText == "2 min")
    check("large cover and clean link", album.artwork?.lastPathComponent == "600x600bb.jpg" && album.appleMusicUrl?.absoluteString == "https://music.apple.com/x")
    let wall = try await client.lookupAlbums([1, 2, 3], country: "us")
    check("a shared wall looks here for what is missing there", wall.map(\.title) == ["One", "Two"], "\(wall.map(\.title))")
    let late = try await client.findAlbum(artist: "Ed Sheeran", title: "Sung Late")
    check("finds an album in the artist's list", late?.itunesId == 9)
    let home = try await client.albumOfSong(artist: "Ed Sheeran", track: "Dive")
    check("a song belongs to its album, not to the hits", home?.album == "÷")
    let plus = try await client.searchAlbums("a + b")
    check("a plus sign reaches the catalogue", plus.first?.itunesId == 4)
    let blurb = try await client.blurb(title: "Low", artist: "Ed Sheeran")
    check("the album's own page first", blurb?.text == "Low is an album by Ed Sheeran. It is short.", blurb?.text ?? "nil")
} catch { check("canned catalogue", false, "\(error)") }

print("My wall and To listen")
@MainActor func libraryChecks() {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("spinwall-kit-check-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    func album(_ id: Int, _ title: String, year: Int) -> Album {
        Album(itunesId: id, title: title, artist: "Radiohead", year: year, genre: "Alternative", trackCount: 1,
              tracks: [Track(n: 1, disc: 1, title: "Song", ms: 200000)],
              artwork: URL(string: "https://example.com/a.jpg")!, appleMusicUrl: nil, label: nil)
    }
    let store = LibraryStore(folder: folder)
    check("adds to the wall", store.add(album(1, "OK Computer", year: 1997), to: .wall) == .added)
    check("adds to To listen", store.add(album(2, "Kid A", year: 2000), to: .queue) == .added)
    check("counts each list", store.count(on: .wall) == 1 && store.count(on: .queue) == 1)
    check("no duplicate on the same list", store.add(album(1, "OK Computer", year: 1997), to: .wall) == .alreadyHere)
    check("an album already heard stays on the wall", store.add(album(1, "OK Computer", year: 1997), to: .queue) == .alreadyOnWall)
    check("button says On your wall", store.addButtonState(itunesId: 1, viewing: .queue) == .onWall)
    check("button says Move to wall", store.addButtonState(itunesId: 2, viewing: .wall) == .moveToWall)

    let heard = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 30))!
    store.markListened("itunes:2", on: heard)
    let kidA = store.album(itunesId: 2)
    check("I've listened moves it to the wall", kidA?.shelf == .wall && store.count(on: .queue) == 0)
    check("…heard on the chosen day", kidA?.listenedOn == "2026-10-30", kidA?.listenedOn ?? "nil")
    check("…and first on the wall", store.albums(on: .wall).first?.itunesId == 2)
    check("year order", store.albums(on: .wall, sortedBy: .year).map(\.year) == [1997, 2000])

    store.add(album(3, "In Rainbows", year: 2007), to: .queue)
    check("adding a listed album to the wall moves it", store.add(album(3, "In Rainbows", year: 2007), to: .wall) == .movedToWall)

    store.flush()
    let reopened = LibraryStore(folder: folder)
    check("saved and reopened", reopened.count(on: .wall) == 3, "\(reopened.albums.count)")
    if let data = try? reopened.backup().encoded(), let back = Backup.read(data) {
        check("backup round trip keeps the list", back.library.allSatisfy { $0.shelf == .wall } && back.library.count == 3)
    } else {
        check("backup round trip", false)
    }

    try? Data("{ cut short".utf8).write(to: folder.appendingPathComponent("library.json"))
    let broken = LibraryStore(folder: folder)
    check("an unreadable wall is put aside, not overwritten", broken.albums.isEmpty && broken.damagedFile.map { FileManager.default.fileExists(atPath: $0.path) } == true)
    check("says when it can't save", { let s = LibraryStore(folder: URL(fileURLWithPath: "/dev/null/x")); s.setHistory(ListeningHistory()); return s.saveFailed }())
}
libraryChecks()

if CommandLine.arguments.contains("--online") {
    print("Apple catalogue (online)")
    let client = CatalogClient(country: "us")
    do {
        let hits = try await client.smartSearch("Blonde Frank Ocean")
        check("smart search finds Blonde first", hits.first?.title == "Blonde", hits.prefix(3).map(\.title).joined(separator: ", "))
        let album = try await client.lookupAlbum(1097861387)
        check("OK Computer has 12 songs", album.tracks.count == 12, "\(album.tracks.count)")
        check("songs have 30-second previews", album.tracks.filter { $0.preview != nil }.count >= 10)
        let blurb = try await client.blurb(title: "OK Computer", artist: "Radiohead")
        check("Wikipedia describes it", blurb?.text.contains("Radiohead") == true)
        check("label from the catalogue", album.label == "XL Recordings Ltd", album.label ?? "nil")
    } catch {
        check("catalogue reachable", false, "\(error)")
    }
}

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)

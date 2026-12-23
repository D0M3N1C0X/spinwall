// Checks SpinwallKit without Xcode: `swift run kit-check`, or `swift run kit-check --online`
// to also ask Apple's catalogue for a real album and its previews.

import Foundation
import SpinwallKit

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "  ✓ \(name)" : "  ✗ \(name) \(detail())")
    if !ok { failures += 1 }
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
do {
    let backup = try Backup.decode(Data(backupJSON.utf8))
    let a = backup.library[0]
    check("opens the backup", backup.library.count == 1)
    check("keeps rating and note", a.rating == 5 && a.note == "Night drives")
    check("keeps preview links", a.tracks[0].preview != nil && a.tracks[1].preview == nil)
    check("reads JavaScript dates", Calendar(identifier: .gregorian).component(.year, from: a.addedAt) == 2026)
    check("length text", a.lengthText == "54 min", a.lengthText)
} catch {
    check("opens the backup", false, "\(error)")
}

print("My wall and To listen")
@MainActor func libraryChecks() {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("spinwall-kit-check-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    func album(_ id: Int, _ title: String, year: Int) -> Album {
        Album(itunesId: id, title: title, artist: "Radiohead", year: year, genre: "Alternative", trackCount: 1,
              tracks: [Track(n: 1, disc: 1, title: "Song", ms: 200000)],
              artwork: URL(string: "https://example.com/a.jpg")!, appleMusicUrl: nil, label: nil)
    }
    let store = LibraryStore(fileURL: file)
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

    let reopened = LibraryStore(fileURL: file)
    check("saved and reopened", reopened.count(on: .wall) == 3, "\(reopened.albums.count)")
    if let data = try? reopened.backupData(), let back = try? Backup.decode(data) {
        check("backup round trip keeps the list", back.library.allSatisfy { $0.shelf == .wall } && back.library.count == 3)
    } else {
        check("backup round trip", false)
    }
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
        check("label from the catalogue", album.label == "XL Recordings Ltd", album.label ?? "nil")
    } catch {
        check("catalogue reachable", false, "\(error)")
    }
}

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)

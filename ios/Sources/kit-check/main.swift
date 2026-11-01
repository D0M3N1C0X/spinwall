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

if CommandLine.arguments.contains("--online") {
    print("Apple catalogue (online)")
    let client = CatalogClient(country: "us")
    let semaphore = DispatchSemaphore(value: 0)
    Task {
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
        semaphore.signal()
    }
    semaphore.wait()
}

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)

<a href="https://d0m3n1c0x.github.io/spinwall/"><img src="site-assets/cover.svg" alt="Flip through the albums you love. No account and no server: everything stays on your device." width="100%"></a>

<p align="center"><a href="https://d0m3n1c0x.github.io/spinwall/"><b>Open Spinwall</b></a></p>

# Spinwall

> **Status: prototype.** The web app works and is online; 32 offline tests and 23 browser checks run on each change. The native iOS app is
> unfinished, and Last.fm sync is off until a key is set. Last checked: 28 December 2026.

[![tests](https://github.com/D0M3N1C0X/spinwall/actions/workflows/test.yml/badge.svg)](https://github.com/D0M3N1C0X/spinwall/actions/workflows/test.yml)
[![CodeQL](https://github.com/D0M3N1C0X/spinwall/actions/workflows/codeql.yml/badge.svg)](https://github.com/D0M3N1C0X/spinwall/actions/workflows/codeql.yml)

Your listened albums, on a wall you can flip through. Cover Flow for iPhone, iPad and Mac, as a web app that runs in the
browser and installs to the Home Screen. No build step and no dependencies: plain HTML, CSS and JavaScript.

| On a computer | On a phone |
|---|---|
| <img src="docs/img/wall-desktop.webp" alt="The wall on a computer: a cover in the centre, others turned away on both sides, and the album's notes below" width="620"> | <img src="docs/img/wall-phone.webp" alt="The same wall on a phone, with the album's stars, date and note" width="200"> |

| Sharing it | The picture |
|---|---|
| <img src="docs/img/share-visit.webp" alt="A shared wall opened from a link: the title says Giulia's wall, 8 albums, and a button keeps the album for later" width="600"> | <img src="docs/img/share-picture.webp" alt="The picture of a wall: the centred cover with its neighbours turned away, its title and stars, and the other covers in two rows" width="220"> |

*The albums and covers in these pictures are invented.*

## Open it

- **Online:** https://d0m3n1c0x.github.io/spinwall/ — open it in Safari and add it to the Home Screen.
- **On your computer:** from this folder run `python3 -m http.server 8642` and open `http://localhost:8642`.

## What it does

- **Cover Flow**: drag, swipe, trackpad, arrow keys, or tap a side cover. The backdrop takes its colours from the centred cover.
- **Turn the cover over** (tap it, press Enter, or use *Show songs*) to see the track list, with links to Apple Music and Spotify.
- **30-second previews**: tap a song on the back of the cover to hear it. The next song follows, and the lock screen controls work.
- **Two lists**: *My wall* for albums you've heard, *To listen* for the ones to discover. *I've listened to it* moves an album to the wall, dated today.
- **Your notes**: star rating, the date you listened, a free note.
- **Your listening**: play counts, most-played song, first and last play, from your imported history.
- **About this album**: two or three sentences from Wikipedia.
- **Add albums** by searching the catalogue, or from *Recently played* in your history.
- **Share a wall**: with a link that opens it on any device, or as a picture for a post or a story, with a written
  description for people who can't see it.
- **Backup**: save the wall to a file and open it on another device.
- **Keyboard and screen readers**: arrow keys browse, Enter turns the cover, Escape turns it back. Checked in Chromium with
  axe and the browser's accessibility tree; not yet tried with VoiceOver on a real device.

## Where your wall lives

There are no accounts and no server. The wall, the notes and the history are kept in this browser (IndexedDB), on this
device. That has a price worth knowing:

- **Clearing the browser's website data deletes the wall**, and so can removing the app. The app asks the browser not
  to evict it, and says so if it cannot save, but the browser has the last word.
- **Save a backup** from *Settings → Backup* now and then. It is a readable JSON file with albums, notes and history.
- **Opening a backup replaces the wall**, after a confirmation. The file is checked first: damaged entries are left out
  and counted, and only `https` links are accepted.
- **A shared link holds the list itself**: Apple's album numbers in order, plus your name and stars if you add them, all
  after the `#`, which browsers don't send to the website. Whoever has the link can open it, and it can't be withdrawn.
  It holds up to 200 albums and stays as it was when you made it. Whoever opens it asks Apple's catalogue for the covers.
- Search terms go to Apple's catalogue, and album and artist names to Wikipedia. Notes and history are never sent.

## Data sources

| What | Source | Account needed |
|---|---|---|
| Covers, year, genre, track list | iTunes Search API | No |
| Description | Wikipedia REST API | No |
| Spotify history | The JSON files from Spotify's privacy page | The user requests them |
| Last.fm scrobbles (coming soon) | Last.fm API, `user.getRecentTracks` | A free API key in `js/config.js`, empty today |

Spotify's Web API is not used for login on purpose. Since 2025 an app in development mode allows only 5 users, and extended access requires a registered business with 250k monthly users.

Search note: Apple's album search ranks singles above famous albums. `smartSearch` searches songs instead, groups them by album, and puts full albums first.

## Files

```
index.html            page structure
styles.css            look and layout
js/coverflow.js       the 3D wall: layout, physics, input
js/app.js             screens, saving, statistics, settings
js/sources.js         catalogue, Wikipedia, Spotify and Last.fm parsing
js/store.js           IndexedDB storage
js/backup.js          checks a backup file before it replaces the wall
js/share.js           a wall as a link, and back
js/picture.js         a wall as a picture
js/preview.js         30-second previews and lock-screen controls
js/config.js          Last.fm key
sw.js                 offline cache
tests/                offline checks for js/sources.js, js/backup.js and js/share.js
tests/browser/        the app in a real browser: keyboard, focus, accessibility, sharing
```

## Tests

`node --test` (Node 22, no install) checks the parts that decide what you see: title matching, the label from the
copyright line, both kinds of Spotify history file, play counts, and search ranking with Apple's catalogue replaced by
canned answers, so the tests need no network. Two more files check what a restored backup and a shared link may bring in. They run on every push in GitHub Actions.

`tests/browser/` opens the app in Chromium with invented albums and checks the keyboard, the focus and what a screen
reader finds. It needs Playwright and axe-core, which the app itself does not use: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Native app (`ios/`)

Unfinished: it needs a Mac with Xcode 26 to become an App Store app. It is a Swift package written feature by feature
alongside the web app:

- `SpinwallKit`: album model (reads and writes web app backups), library store with the two lists, Apple catalogue with smart search, preview player.
- `SpinwallUI`: SwiftUI views (back of the cover, now-playing pill, list switcher, the *I've listened to it* box). Liquid Glass code sits behind `#if compiler(>=6.2)`.
- `ios/check.sh`: compiles the package with the Command Line Tools alone and runs `kit-check` (`--online` also queries Apple's catalogue). The Xcode project is created on a Mac that runs Xcode 26.

## Porting to SwiftUI

| Web | SwiftUI |
|---|---|
| `CoverFlow` (pos, spring, drag) | `ScrollView(.horizontal)` + `.scrollTargetBehavior(.viewAligned)` + `.visualEffect { rotation3DEffect }` |
| Card flip | `rotation3DEffect(.degrees(180))` with two faces |
| `extractColors` | `CIAreaAverage` on the top and bottom halves of the artwork |
| IndexedDB `library` | SwiftData `@Model Album`, synced with CloudKit |
| iTunes Search | Same API via `URLSession`. With the Developer Program, MusicKit `MusicCatalogSearchRequest` |
| Apple Music listening | MusicKit library and recently played (new in the native app) |
| Spotify files, Last.fm | Same parsing in Swift, `fileImporter` for the JSON files |

The album model to keep: `id, itunesId, title, artist, year, genre, trackCount, durationMs, tracks[{n, disc, title, ms}], artwork, appleMusicUrl, addedAt, rating, note, listenedOn, blurb{text, url}`.

## About

Built by **Domenico Perroni**, based in Kraków. [GitHub](https://github.com/D0M3N1C0X) · [Portfolio](https://d0m3n1c0x.github.io/)

MIT licensed, see [LICENSE](LICENSE). To help, see [CONTRIBUTING.md](CONTRIBUTING.md); what changed is in
[CHANGELOG.md](CHANGELOG.md).

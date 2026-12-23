# Changelog

## Unreleased

- **Songs and artists in other alphabets are counted one by one.** Cyrillic, Japanese, Korean and similar titles were all
  treated as the same song. Counts already mixed up are removed when the app opens, and it asks to import the Spotify
  files again.
- **Importing overlapping Spotify files no longer counts a play twice.** A play is recognised by its song and minute. Plays
  imported before this version have no minute stored, so files that overlap those can still add to them.
- One unreadable file no longer stops the others, and the message says how many were left out.
- Albums with more than 50 songs show all of them.
- A preview stops when its album is the last one removed from the wall. A song of 3:59.7 reads 4:00, not 3:00.
- A server error no longer replaces the offline copy of the app.

## 0.2.0 — 2026-12-21

- **A backup is checked before it replaces the wall.** A damaged file used to be stored as it was and could stop the app
  at every start. Now damaged entries are left out and counted, and only `https` links are accepted.
- The app says so when the browser refuses to save.
- Settings say plainly that the wall lives in this browser and that clearing its data deletes it.
- CodeQL, monthly action updates, security policy and contributing guide.

## 0.1.0 — 2026-12-08

- Web app: Cover Flow wall, *To listen* list, song previews, notes, Spotify history, backup, offline use. Offline
  tests in CI. Swift package for a future native app.

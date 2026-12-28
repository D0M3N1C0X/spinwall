# Changelog

## Unreleased

- **Share a wall with a link.** Whoever opens it flips through the covers, sees the stars if you added them, and keeps
  the albums they want to hear. There is still no server: the list is written in the link, after the `#`. Notes, dates
  and play counts are never in it. A visit does not touch the visitor's own wall.
- **Share a wall as a picture**, for a post or a story, drawn in the browser, with a description to paste next to it.
- **The whole app works from the keyboard and with a screen reader.**
  - Songs, *Apple Music* and *Spotify* on the back of a cover sat inside a list option, where screen readers do not
    show buttons. Each cover is now a button of its own, and turning it moves the focus to the side you see.
  - Buttons on the side turned away could still be reached with Tab. They no longer can. Escape turns the cover back.
  - *Import file* and *Open* (a backup) could not be reached without a mouse. *Add album* had no name on phones.
  - Stars and lists follow the arrow keys, the focus is kept when a button or an album goes away, and messages are
    read out also while a sheet is open.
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

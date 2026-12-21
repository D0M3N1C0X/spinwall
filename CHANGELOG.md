# Changelog

## 0.2.0 — 2026-12-21

- **A backup is checked before it replaces the wall.** A damaged file used to be stored as it was and could stop the app
  at every start. Now damaged entries are left out and counted, and only `https` links are accepted.
- The app says so when the browser refuses to save.
- Settings say plainly that the wall lives in this browser and that clearing its data deletes it.
- CodeQL, monthly action updates, security policy and contributing guide.

## 0.1.0 — 2026-12-08

- Web app: Cover Flow wall, *To listen* list, song previews, notes, Spotify history, backup, offline use. Offline
  tests in CI. Swift package for a future native app.

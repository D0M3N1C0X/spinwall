# Contributing

Bug reports and small pull requests are welcome. For anything bigger, open an issue first.

## Run and test

```bash
python3 -m http.server 8642      # then open http://localhost:8642
node --test                      # Node 22, nothing to install, no network
npm install --no-save playwright axe-core && npx playwright install chromium
node --test tests/browser/*.mjs  # the app in a real browser, with a canned catalogue
```

## What keeps it simple

- **No dependencies and no build step.** What is in the repository is what the browser runs.
- **Text from outside is escaped** (`esc`) and links pass through `sicuro` in `js/app.js`. That covers the catalogue,
  Wikipedia, history files and backups.
- **A new field on an album** also goes in `js/backup.js`, with a test: that file decides what a restore brings back.
- **A shared link says only what the sheet says it does.** Notes, dates and history stay out of `js/share.js`.
- **A new file** also goes in `FILES` in `sw.js`, with the `SHELL` number raised, or the app breaks offline.
- **Everything works without a mouse.** A face or panel that cannot be seen cannot take the focus, and a message shown to
  the eye goes through `toast` or `say`, so that it is also read out.
- Try a visual change with touch, keyboard and reduced motion.

## What is unlikely to be merged

Accounts, a server, tracking, or a framework.

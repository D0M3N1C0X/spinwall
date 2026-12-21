# Security

**Spinwall** is a static web app. It has no server, no accounts and no analytics.

## Reporting a problem

Please do not describe it in a public issue. Use **Report a vulnerability** in the
[Security tab](https://github.com/D0M3N1C0X/spinwall/security); if the button is not there, open an issue that says only
that you found a security problem, and you will get a private channel. Say what you did and what happened. It is
maintained by one person: expect an answer within a week. Only the published version is supported.

## What it is built to withstand

- **Files you open.** A backup or a Spotify file is read in the browser and sent nowhere. Backup fields are checked one by
  one, text is escaped before it is shown, and only `https` links are kept.
- **Answers from the catalogue and Wikipedia** are treated as text, never as markup.
- **No third-party code.** The page loads no library, font or script from another site.

## What it does not try to do

- It does not encrypt the wall: anyone who can use your browser profile can read it, and a backup is plain JSON.

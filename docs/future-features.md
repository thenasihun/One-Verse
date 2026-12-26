# Future features and open decisions

Work that is planned but not started, in the order agreed in the design brief of 24 December 2026.
Nothing here ships without Farhan's go-ahead. Design round 1 (Player, Ayah list, Focus, Home, Share studio,
Sudais & Shuraim) is built on the `feature/design-round1` branch.

## Next, in order

| # | Feature | What it needs | Status |
|---|---|---|---|
| 1 | Cache rules | Downloads and the main reciter outside any cap; other reciters' streamed copies capped and kept 30 days. Ask Farhan about PR #7's 400 MB stream-cache cap before changing it. | Waiting for Farhan |
| 2 | everyayah.com as a source | Only after each reciter is mapped and checked against our files (same recording, same timings). Fail over to the current source when a file is missing or wrong. | Not started |
| 3 | Faster downloads | 10–12 files at a time instead of one by one, with the same pause, resume and Wi-Fi rules. | Not started |
| 4 | Video backgrounds from an admin page | A small Firebase admin page to manage the share-video backgrounds and their groups; the app fetches the list and caches the files. How it works: [admin-panel.md](admin-panel.md). | Built on `feature/admin-panel`, not released. To do first: measure an export on a cheap phone |
| 5 | Firebase Analytics, Crashlytics, Performance, BigQuery export | No name or account; a random code for each install. What is counted and who is asked: [analytics.md](analytics.md). | Built on `feature/analytics`, not released |
| 6 | Quran Reels | Last. On its own branch, local or beta builds only. Never deployed unless Farhan says so. | Not started |

## Open decisions for Farhan

- **Player switch:** Player A (the three-icon switch at the top) is built. Player B (two buttons under the controls) is not.
- **Kufi calligraphy:** the surah name in Kufi on the player card stays as a second name, beside the English one.
- **Ayahs tray:** the old "ayah strip" selector was removed from the player (Up next and the ayah seek bar replace it).
- **WhatsApp Status:** the Status button opens WhatsApp's share screen, where "My status" is first. Without WhatsApp
  it falls back to the normal share sheet. There is no public way to post to Status directly.
- **Settings:** the settings button on Home opens a short list (script and reading, reminders, downloads, about).
  A full settings screen can replace it later.
- **"Highlights" on Home:** read as the existing sections (For this moment, favourites, playlists, bookmarks,
  reciters, Start here), which all stay. Say if a new Highlights section is meant.
- **Sudais & Shuraim with Urdu:** QuranicAudio has 95 surahs; 2–9, 11, 12, 18, 25, 27, 29, 33, 36, 39, 41 and 51 are
  missing. The recording has no ayah timings, so it plays as "Listening only". Timings could be measured later.

## Not now (from the brief)

- A player whose ayahs scroll past (the ayah list already does this).
- The 8-tile grid of actions.
- Direct Instagram, Facebook and TikTok buttons.
- New fonts.
- An AI or text-to-speech Urdu voice.

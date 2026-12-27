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
| 4 | Video backgrounds from an admin page | A small Firebase admin page to manage the share-video backgrounds and their groups; the app fetches the list and caches the files. How it works: [admin-panel.md](admin-panel.md). | Built on `feature/admin-panel`, the app's part finished on `feature/share-videos`; not released. To do first: measure an export on a cheap phone |
| 5 | Firebase Analytics, Crashlytics, Performance, BigQuery export | No name or account; a random code for each install. What is counted and who is asked: [analytics.md](analytics.md). | Built on `feature/analytics`, not released |
| 6 | Quran Reels | Last. On its own branch, local or beta builds only. Never deployed unless Farhan says so. | Not started |

## Share studio: text and word by word (26 December 2026)

Built on `feature/design-round1` after the boards on the canvas page "Studio: text aur videos":

- A **Style** tool (between Background and Size) in three parts: Place (Auto, Top, Middle, Bottom; Together or Apart),
  Text size (ayah and meaning, two steps smaller or larger each) and Ink and veil (Auto, Light, Dark, five inks; a soft
  veil behind the text only). One button puts everything back to Auto. The code is in `lib/ui/widgets/card_text.dart`.
- **Word by word** in a video's Audio tool: on by default for reciters with word timings, styles Fill, Colour and Glow,
  a preview that lights one word after another, and a warning before the export when the passage has too many words.
- With nothing changed, a colour card draws the same pixels as before (checked on 144 cards).
- Checked on the emulator (26 December): Place, Apart, Dark ink with its veil, all three word styles, a real word by word
  export of 3:190 (the words light on time) and a reciter without word timings. On the emulator the word video fell
  back from `h264_mediacodec` to `mpeg4`; check once on a phone that the hardware encoder passes.
- Built on `feature/share-videos` (27 December), which joins this branch with `feature/admin-panel`: the videos in
  groups with chips and small pictures, Auto from each video's measured `fit`, and videos that loop by themselves
  played round after round without the dissolve. The panel's list drives all of it. Not tried on a phone yet.

## Boards waiting for approval (canvas page "Aage ke features")

| Board | What it shows |
|---|---|
| Topics, and one topic | Browse by topic from QUL (Tarteel's Quranic Universal Library), passages of 1–5 ayahs, Play all, Save as playlist |
| Studio: matched to this ayah | A first row of videos chosen by the ayah's theme |
| Quran Reels (beta) | The vertical feed and its filter sheet. Never released without Farhan's word |
| Storage and downloads | The cache rules (row 1 above) and a download queue of 10–12 files at a time (row 3) |
| Settings | A full settings screen with a "Share anonymous usage" switch (row 5) |
| Mood (TODO 19), asked for by Farhan on 27 December | A Home card "How is your heart today?"; a screen to pick one of 30 feelings in 5 groups, with a search (list in `datasets.md`), or one of 21 moments from QUL topics on a second tab (nature, times, journeys and places, life; list in `datasets.md`); then the passages one at a time, with Play, Share, Save, Tafseer and Next. Moments use QUL topics and a matching picture; feelings use plain colours |

Open points on these boards: QUL's "ayah themes" needs Tarteel's permission ("ayah topics" is CC BY 4.0); the topic
counts and sizes on the boards are examples. The ayahs for feelings are a short hand-made list (see `datasets.md`)
that a scholar checks before release; nothing plays until the reader taps Play, which is how it differs from Reels.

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

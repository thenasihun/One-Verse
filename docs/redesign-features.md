# One Verse redesign: features and highlights

The goal is a Quran listening app that feels like a top streaming app: simple, fast and steady, with every
choice one tap away. This list matches the interactive prototype.

## 1. Listening and reading

| Feature | Behaviour | Build notes |
|---|---|---|
| Streaming-style Home | Continue listening card, "For this moment" picks, reciter carousel with photos, quick picks, verse of the day | Picks come from local time and day (see section 5) |
| Verse list that follows | The list keeps the current ayah in view. A long ayah that does not fit scrolls through as it is recited. If the user scrolls, following pauses and a "Back to ayah N" button appears. | `ScrollController` driven by playback position; stop following on a user drag (`UserScrollNotification`) |
| Single-verse focus view | One ayah full screen, words lighting up, swipe or arrows for the next ayah, its own text size | Separate route; `PageView` of ayahs |
| Word-exact highlighting | The word being recited is highlighted, from real timestamps where they exist; the UI labels timing as "Word-exact" or "Estimated" | See `audio-timing-and-reciters.md`. Binary search the segment list on every position update. |
| Five Quran scripts | Madani (KFGQPC Hafs), IndoPak Nastaleeq, Tajweed colours, Uthmani (Amiri), Simple Naskh, each shown with a Bismillah preview | Each script is a text edition plus its own font; see `quran-scripts-and-fonts.md` |
| Correct ayah markers | The ayah number uses the Hafs font's own ornament in every script, so it never spills out of the circle | Append Arabic-Indic digits in the Hafs font |
| One-tap translation | A sticky chip bar on every surah: Saheeh, Asad, Urdu, Arabic only, + more | Store the choice; switching keeps the current ayah anchored on screen |
| Tafseer | A sheet over the player (Tafseer in the ayah menu): the ayah on top, half open or at full height (the ayah becomes a thin strip). A book picker by language (9 Quran.com books; the pick stays), A−/A+ text size (kept), Urdu in Nastaliq. Quoted ayahs in their own box with a reference button that opens the ayah, poetry centred, headings. "Covers ayahs 1–5 together" when the book explains a group; Next goes past the group. Loading, offline and error states. Press and hold text: Copy and Share carry the book and ayah; Save and Note keep the lines in Bookmarks | `lib/ui/tafseer_sheet.dart`; the text is Quran.com's own HTML, read in `lib/data/tafsir.dart`. The books shown and the default come from `shownTafsirBooks()` (one place for an admin filter later). A quote's ayah is the book's reference, or found by matching the quote against the surah's text |
| Bookmarks | One list, newest first: ayah bookmarks, a whole tafseer, chosen tafseer lines, each with an optional note. A tafseer card has a Tafseer tag and opens the same book at the same ayah; press and hold to remove (Undo), change the note, or play from an ayah | `BookmarksScreen` in `lib/ui/study.dart`. Stored with the ayah bookmarks in the same format (`s`, `a`, `n`, `t`); a tafseer adds `b` (book) and `l` (lines). Notes stay on the phone |

## 2. Player

- Now Playing with: what you hear (Arabic, Arabic + translation, translation), repeat ayah (off, 1×, 3×, ∞),
  speed (0.75–1.5×), sleep timer (minutes or end of surah), reciter, translation voice, script, share,
  download, up next, and an ayah strip for seeking.
- Reciter picker: photo grid, search, filters (Word sync, Murattal, Mujawwad, Teaching). One tap switches
  the voice without losing the place. Photos, country and a short biography come from QuranHub (197 photos
  for 158 reciters; clear the licence first). Later: shelves by country and riwayah (Hafs, Warsh, Qaloon).
- Word-exact timing for 15 reciters today (12 from Quran Foundation, Maher Al-Muaiqly and Nasser Al-Qatami
  from baklarrrr/quran-timings, Muhammad Al-Luhaidan from its3li/quran-word-timings); the rest use estimated
  timing, and the UI says which.
- Tap a word in focus view to hear it alone (Quran Foundation word audio on `audio.qurancdn.com`).
- Share: a ready-made square image for one to seven ayahs from `POST /media/share-verse`.
- Mini player on every screen.

## 3. Background playback and the notification card

When the app is in the background or the phone is locked, the system media notification shows the full
player: surah artwork, "Al-Mulk · Ayah 12", reciter, the start of the ayah's translation, a seek bar, and
Repeat, Previous, Play/Pause, Next, Stop.

Build with `audio_service` (media session, notification, lock screen, Bluetooth and headset buttons,
Android Auto) on top of the existing `just_audio`:

- `MediaItem` per ayah: `title` = "Al-Mulk · Ayah 12", `artist` = reciter, `artUri` = generated surah artwork
  saved as a PNG file, `extras` = surah and ayah.
- Custom actions for Repeat and Stop; `androidNotificationOngoing` while playing.
- Android 13+: request `POST_NOTIFICATIONS`; Android 14+: declare the `mediaPlayback` foreground service type.

## 4. Resume exactly where you stopped

If the user swipes the app away (or the OS kills it), reopening it shows "Welcome back" with the surah, ayah,
position inside the ayah, and every setting kept: reciter, mode, translation, script, speed and repeat.

- Save `{surah, ayah, positionMs, reciter, translationVoice, mode, textEdition, script, speed, repeat}`
  every few seconds while playing, on every ayah change, and in `AppLifecycleState.paused/detached`.
  `shared_preferences` is enough; Hive or Isar if the history grows.
- On cold start, read it before building Home and offer Resume. Never auto-play.
- Later this is exactly a Quran Foundation **reading session** (see `quran-foundation-api.md`).

## 5. Progress, streaks and reminders

**Progress tab**

- Streak card: the streak, the best streak, this week's seven days (counted, missed, today, days to come;
  days before the first listen are not "missed"), one line saying how much is left to hear today, and
  "Continue <surah>" (or "Choose a surah" when nothing has played yet).
- Daily goal: a ring for minutes against the goal (default 20 minutes), "Change goal", and how many days
  this month met the goal (judged against today's goal: past goals are not kept).
- All time: hours listened, ayahs heard, and surahs heard in full out of 114. A surah counts once each of
  its ayahs has been heard to its end, on any days. This is kept from the Progress redesign on, and only for
  recordings with ayah timings; before the first one, a short line says how a surah comes to count.
- Most listened, last 30 days: the top three reciters and the top three surahs, in two lists.
- When you listen: the two hours with the most listening in the last 30 days, and the next most, over a
  chart of the 24 hours. Until three days have listening, a short line asks to listen for a few days.
- Calendar: one month at a time, back with < to the first month with listening and forward with > to
  this one, coloured by minutes, with a dot on goal days; each day says its minutes and ayahs.
- The minutes chart by Day, Week, Month and Year is gone (the Progress board replaced it).

**Data model** (local first, same shape as the Quran Foundation activity days):

```
ListeningSession { startedAt, endedAt, seconds, surah, fromAyah, toAyah, reciter, mode }
DailyActivity   { date, seconds, ayahs, ranges[] }       // rebuilt from sessions
```

Count only real playback time (playing, not paused, not seeking), and close a session on pause or after
30 seconds without progress.

What the app keeps today (`ListeningLog`, one document per month): for each day the seconds, the ayah
count, seconds by hour, by reciter and by surah, and the ayahs heard to their end by surah as short ranges
(`"1-7,9"`, from the Progress redesign on). Days saved before it have no ranges and still read.

**Reminders** (`flutter_local_notifications` with exact or inexact alarms, timezone-aware):

- Daily reminder at a chosen time, deep-linking to "Continue Al-Mulk, ayah 12".
- Streak saver at 8 PM, only if today's goal is not met.
- Al-Kahf on Friday morning (and a gentle note on Thursday after maghrib).
- Al-Mulk before sleep, opening straight into the focus view.
- Special days: Ramadan, the last ten nights, Day of Arafah, Eid, each with a chosen surah, reciter and time.
  Get the Hijri date from a Hijri package or UmmahAPI's `/api/hijri-date` (Umm al-Qura), and let the user
  adjust by a day for local moon sighting.
- On Progress: the reminder switches, the daily time, and "Next reminder" with when and which. When the
  phone blocks notifications and a reminder is on, a strip says so; "Turn on" asks for permission, and if
  the phone has said no before, opens its notification settings.

**Tone (Quran Foundation gamification guidance):** streaks and reminders must not pressure, shame or imply
spiritual rank. No hasanat counters, no "don't lose your streak" countdowns, no comparing users. Every
reminder is opt-in and easy to turn off. Word the streak saver gently ("A few minutes of Al-Mulk tonight?").

**Later, with accounts (Quran ID):**

- `POST /v1/reading-sessions` with the current surah and ayah (the resume point on every device).
- `POST /v1/activity-days` with `type: "AUDIO"`, `durationSeconds`, `ranges` (for example `67:1-67:12`),
  `mushafId` and the `x-timezone` header. This credits listening toward streaks, goals and the calendar.
- `GET /v1/streaks`, `GET /v1/streaks/current-streak-days`, `POST /v1/goals` with `QURAN_TIME` for the
  daily-minutes goal, `GET /v1/goals/get-todays-plan` for the ring.
- Bookmarks and collections for favourite ayahs, notes for reflections, preferences for reciter,
  translation, script and theme.

## 6. Downloads

- Downloading a surah always includes the selected translation and script, for the complete surah, plus
  word timings when the reciter has them. Other translations and the translation voice are optional extras.
- Files stay organised as `Music/OneVerse/<language>/<reciter>/<surah>/` so content creators can find clips.
- Show total size before downloading and progress per item while downloading.
- The Library tab (Library board): Bookmarks and Playlists at the top; "One Verse uses" with a bar and
  legend of the real sizes per reciter, "Text and timings" and "Auto-saved plays", and the phone's free
  space (Android only, read with `StatFs` on the app's files folder; the pill is hidden when it cannot be
  read); the Complete Quran card with a ring, one big Pause / Resume and Cancel; the saved reciters, the
  one in use first. Offline it says what still plays, and the Complete Quran waits for a connection.
- A reciter's page lists their saved surahs (length when known on the phone, and size); tap to play,
  Select to remove some, "Save the other N surahs" saves the rest as one complete download. The ⋯ menu:
  listen with them, remove all of them, check their files. A reciter the admin panel hid stays listed
  so their files can be removed, but is not chosen or saved.
- Download settings (the gear): Wi-Fi only (also changes a download under way), translation audio too,
  Auto-save what you play (the stream cache, up to 400 MB: off keeps nothing new, and what was kept can
  be cleared), keep the Quran text in sync on Wi-Fi, check saved files, remove all downloads. No quality
  choice: almost every recitation comes in one quality.
- If the text, translations or audio come from Quran Foundation, the offline copy must be kept through
  Content Sync and refreshed at least weekly (see `quran-foundation-api.md`). Fonts may be bundled with
  credit. Audio from alquran.cloud or mp3quran follows those sources' terms.

## 7. Suggested build order

1. Script and font pairing fix (it is a reading bug today), with the script picker.
2. Persisted session and resume.
3. `audio_service` notification and lock-screen controls.
4. New Home, verse list with follow mode, focus view, Now Playing, reciter photos.
5. Register in the Quran Foundation Developer Console (pre-live first), build a small token proxy, and the
   Content Sync engine for text, translations and timings.
6. Word timings and full-surah gapless audio.
7. Progress tab, streaks and reminders (local first).
8. Quran ID sign-in and cloud sync with the User APIs; then apply to the Quran App Store (Connected Apps).

## 8. Playlists

| Feature | Behaviour | Build notes |
|---|---|---|
| Ready lists | Friday, Before sleep, Morning, Protection and Memorise Juz Amma (An-Naba to An-Nas, each surah 3 times) have covers and play with one tap. Their Shuffle and Repeat are kept. "Save a copy" or "Edit" makes one the listener's own; "Saved" on the card says a copy is kept, "It's Friday" shows on Fridays. | `readyLists` and `ReadyPlaylists` in `state/playlists.dart`; modes in the `ready_modes` preference |
| Your playlists | Cover, number of items, total time, and the reminder or "Saved offline" | Covers are drawn (gradient and star lattice), never photos: `widgets/playlist_cover.dart` |
| Real lengths and sizes | Total time and each item's time come from the recording's ayah timings, the saved length of a recording without timings, or the ayah files on the phone; sizes from saved files and the server's file sizes. What is not known yet is not shown, never guessed. | `state/playlist_facts.dart`, one question at a time |
| Play, Shuffle, Repeat | A big Play (Pause while it plays). Shuffle and Repeat are one-tap toggles that stay on until turned off: with Shuffle each round plays every item once in a new order; with both it keeps going. A line under them says what happens at the end. | `Playback._nextIndex`, `runNext`, `runStep` |
| Repeat per item | Each item plays 1, 2, 3, 5 or 7 times before the next; tap its pill to change it | `PlaylistItem.reps`, kept as `x` in the JSON |
| Editing | Tap an item to play from it (again: the player). Hold the handle to move it, swipe left to remove with Undo, More for its ayahs or remove. Rename, duplicate and delete from the page's More. | `ui/playlist_screen.dart` |
| Save offline | Shows what is left to save and its size; while saving, how far it got, and a tap stops it | Saves whole surahs with the voice that recites each one |
| Reminder | On, time and days in a sheet; turning it on asks for notifications first, as Progress does | `Reminders` reschedules on every change |
| Add sheet | Several surahs at once in the order picked; only some ayahs of a surah with From and To pickers (tap the ayah above or below, or turn them); what is playing now in one tap (a second tap takes it out; a passage in the list already says so); a search that finds nothing says what to try | `ui/playlist_add_sheet.dart` |
| Three empty states | No lists of your own yet; a new list with nothing in it (left empty and unnamed, it is not kept); a search that finds no surah | |

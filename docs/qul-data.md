# QUL data on our website

What we take from QUL (the Quranic Universal Library by Tarteel, `qul.tarteel.ai`), where it is kept, and who reads it.
QUL gives files to download, not an API to call from the app, so we keep a copy on a website of ours:
`https://nasihun-one-verse-data.web.app`, a second Hosting site of the Firebase project `nasihun-one-verse`.

## Make it again

The downloads need a free QUL account, signed in once on the computer. The token is kept in `~/.config/qul/` and can only
read.

```sh
npx -y @tarteel-ai/qul auth login
mkdir -p build/qul && cp tool/qul/qul.lock build/qul/ && (cd build/qul && npx -y @tarteel-ai/qul install)
node tool/qul/site.mjs build/qul
npx -y firebase-tools deploy --only hosting --config build/qul-site/firebase.json --project nasihun-one-verse
```

`tool/qul/qul.lock` names the exact files, so `qul install` gets the same ones. `npx -y @tarteel-ai/qul check` in `build/qul`
says when QUL has newer ones; `qul update`, then copy `qul.lock` back to `tool/qul/`. QUL also emails the account when a
downloaded resource changes. Each deployment is the whole site. First deployed on 2026-12-27.

## What is on it

| File | What | From QUL | Licence | Read by |
|---|---|---|---|---|
| `timings/{reciter}/{surah}.json` | Word timings for 8 surahs, in Quran.com's shape, with Quran.com's own audio file | Recitations of Sudais, Shaatree, Tunaiji, Abdul Basit | Copyright, personal use. One Verse is asking Tarteel for permission | The app |
| `qul/topics.json` | 2,512 topics, each with its ayahs | Ayah topics | CC BY 4.0 | The panel's Mood page |
| `qul/similar-ayah.json` | For each ayah, similar ayahs with score and coverage | Similar ayahs | CC BY 4.0 | Nobody yet (TODO 29) |
| `qul/mutashabihat.json` | Repeated phrases and the ayahs they are in | Mutashabihat ul Quran | CC BY 4.0 | Nobody yet (TODO 28) |
| `qul/metadata.json` | Ruku, juz, hizb, manzil, sajda, rub | Quran metadata | CC BY 4.0 | Nobody yet (ruku badge) |
| `qul/wbw-ur/{surah}.json` | Urdu meaning of each word, by ayah. The last entry of an ayah is its number, "(۱)" | Urdu word by word | QUL Licence: free while reading the Quran stays free, never sold on its own, errors reported | Nobody yet (TODO 20) |
| `mood/start.json` | The first lists of the Mood page, from `tool/qul/mood-start.json` | Topic ids only | Ours | The panel, once, when `board/mood` is empty |
| `credits.json`, `index.html` | Who made what, and the licences | | | The app's credits, later |
| `qul.lock` | Which QUL files these are | | | People |

CC BY 4.0 and the QUL Licence both ask for credit where the data is shown: the source, the licence and a link. `credits.json`
has the lines. A feature that uses one of these files puts its line in Settings › About and credits in the same release.

## The word timings

`tool/qul/timings.json` lists the surahs. They are surahs whose Quran.com recording changed after Quran.com timed it, so the
app played another recording of the same reciter with ayah timings only (`docs/reciters-and-sources.md`, 2.6). QUL's timings
were made for Quran.com's current file, and match it:

| Reciter | Surahs | Ayah ends in a pause, QUL | The same, Quran.com's own |
|---|---|---|---|
| Abdur-Rahman As-Sudais | 3, 5, 28 | 0.98, 0.98, 0.98 | 0.86, 0.71, 0.83 |
| Abu Bakr Ash-Shaatree | 10, 17, 59 | 1.00, 1.00, 1.00 | 0.54, 0.60, 0.61 |
| Khalifa Al-Tunaiji | 72 | 1.00 | 0.74 |
| Abdul Basit (Murattal) | 2 | 1.00 | 0.40 |

Checked on 2026-12-27 with `tool/qul/check_timings.py`. A pause is a stretch of 120 ms or more quieter than that recording's
15th percentile plus 3 dB, in 20 ms loudness frames smoothed over 100 ms. The few ends that are not in a pause were looked at
one by one: the reciter joins two ayahs there (5:85, 5:95), except 28:1, where QUL ends ta sin mim at 2.3 s instead of 6.7 s.
That one is fixed by hand in `timings.json`. Four ayahs ran into the next one's start (Shaatree 10:16, 10:26, 17:73, Abdul
Basit 2:174); their words did not, so `site.mjs` ends them where the next begins.

Not taken, because QUL's timings end where Quran.com's file does not: Sudais 4 and 29, Dosari 50 and 92, Rifai 16 and Tunaiji 10. For
Sudais 29 and Dosari 50 and 92, QUL's timings fit Tarteel's own copy of the recording (`audio-cdn.tarteel.ai`). Playing
that copy would need Tarteel's permission for the audio too.

## Also downloaded, not on the site

QUL's surah-by-surah timings of Shuraim, Dosari and Rifai, used only for the check above. Their files stay out of the site.

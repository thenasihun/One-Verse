# Admin page

The private page that controls the app: statistics, the notice on Home, notifications, the important update, deletion requests,
the video backgrounds, Home's suggestions, the Mood lists, and the reciters, translations and tafseer books. Plain HTML, CSS
and JavaScript: no framework, no bundler, no server, nothing to install. Setting up Firebase and putting the page online:
`docs/admin-panel.md`.

| File | |
|---|---|
| `public/index.html`, `style.css`, `app.js` | The frame, the sign-in, and the two pages that write `board/live`: Notice board and App update. They keep its `stamps` as they are |
| `public/common.js` | What every page uses: messages, Firebase, and Google's APIs with the signed-in person's own permission |
| `public/pages/` | The other pages, one `.js` and one `.css` each, loaded when they are opened. What a page exports is described in `app.js` |
| `public/gen/` | Fonts, logo, surah list, the reciters and their recordings, the translation voices, the tafseer books and Home's own suggestions, made from the app's own files by `build.mjs`. Not in git |
| `test/` | `chrome.mjs` drives a real Chrome; the others use the pages with it as a person does |

What each page writes, who reads it in the app, and who checks it:

| Page | Writes | Read by | Rules tested in |
|---|---|---|---|
| Analytics | Nothing in the database | | |
| Notice board, App update | `board/live`, `pictures/` | `lib/data/board.dart` | `tool/rules_test/rules_test.mjs` |
| Notifications | `sent/`, `phones/` | `lib/state/news.dart` gets the messages from Google | `tool/rules_test/sent.mjs` |
| Deletion requests | `deletions/`, which the app adds to | `lib/data/deletion.dart` | `tool/rules_test/lists.mjs` |
| Video backgrounds | `board/videos`, `pictures/` | `lib/data/backgrounds.dart` | `tool/rules_test/lists.mjs` |
| Mood | `board/mood`: the feelings and moments, and their passages | Nothing yet: the app's Mood screen is not built | `tool/rules_test/mood.mjs` |
| Home suggestions | `board/home`, and its stamp in `board/live` (`stamp()` in `common.js`) | `lib/data/recommend.dart`, `lib/state/home_picks.dart` | `tool/rules_test/home.mjs`; the stamp in `rules_test.mjs` |
| Reciters, translations and tafseer | `board/catalog`, and its stamp in `board/live` | `lib/data/catalog_choices.dart`, by way of `lib/state/catalog_board.dart` | `tool/rules_test/catalog.mjs`; the stamp in `rules_test.mjs` |

## On this computer

Needs Node 22 or later, Java 21 or later, and Chrome. Everything stays on this computer: `demo-oneverse` is not a real
project. Run both from the top folder of the repository.

```sh
node admin/build.mjs
npx -y firebase-tools emulators:start --project demo-oneverse
```

The page is at http://127.0.0.1:5055. It has no accounts yet: sign in with any made-up address, and the page says that it is
not on the list. Put it there, in small letters, then press "Use another account" and choose it again:

```sh
curl -X PATCH -H 'Authorization: Bearer owner' -d '{}' \
  'http://127.0.0.1:8185/v1/projects/demo-oneverse/databases/(default)/documents/admins/me@example.com'
```

## Test

```sh
node admin/build.mjs
npx -y firebase-tools emulators:exec --project demo-oneverse "node admin/test/panel.mjs"
```

`panel.mjs` is the frame, the notice and the update; `analytics.mjs`, `notifications.mjs`, `deletion.mjs`, `videos.mjs`,
`home.mjs`, `mood.mjs` and `catalog.mjs` are run the same way. They never reach Google or alquran.cloud: the answers of their
APIs are played by the test. `videos.mjs` needs ffmpeg, to make small videos. `catalog.mjs` needs Dart, to read what it wrote
with the app's own code. `mood.mjs` needs `build/qul-site/` (`tool/qul/site.mjs` makes it), and plays it and alquran.cloud with a
text of its own. Each says where its screenshots are: `OUT=<folder>` keeps them there, `CHROME=<path>` uses another Chrome.

## Good to know

- **A new Firebase version:** change the number in `SDK` in `common.js` and in the three `modulepreload` lines of `index.html`, then run the tests.
- **A new address the page talks to** must be in `Content-Security-Policy` in `firebase.json`, or the browser blocks it. The two
  `127.0.0.1` addresses there are the emulators.
- **Text from people** goes in with `textContent`, never as HTML.

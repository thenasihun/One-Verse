# Admin page

The private page for the notice on Home and the important update. Plain HTML, CSS and JavaScript: no framework, no bundler,
nothing to install. It writes one document, `board/live`; `lib/data/board.dart` reads it and `firestore.rules` checks it.
Setting up Firebase and putting the page online: `docs/admin-panel.md`.

| File | |
|---|---|
| `public/index.html`, `style.css`, `app.js` | The page |
| `public/gen/` | Fonts, surah list and logo, made from the app's own files by `build.mjs`. Not in git |
| `test/panel.mjs` | Uses the page in Chrome as a person does |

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

It says where the screenshots are. `OUT=<folder>` keeps them there, `CHROME=<path>` uses another Chrome.

## Good to know

- **A new Firebase version:** change the number in `SDK` in `app.js`, then run the test.
- **A new address the page talks to** must be in `Content-Security-Policy` in `firebase.json`, or the browser blocks it. The two
  `127.0.0.1` addresses there are the emulators.
- **Text from people** goes in with `textContent`, never as HTML.

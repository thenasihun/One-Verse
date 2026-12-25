# Admin panel

One private web page, `https://nasihun-one-verse.web.app`, that controls what the app shows without an app update. Only
the Google accounts on a short list can use it. What is planned next is in [admin-panel-plan.md](admin-panel-plan.md).

## What it does now

| Page | What it controls |
|---|---|
| Notice board | The card at the top of Home: text in English and Urdu, a picture, a button and what it opens, from and until, who sees it, whether it can be closed. Publish and Take down |
| App update | "Important update": people on a version older than the one entered see Google Play's full-screen update instead of only the card. For a serious bug. They can still refuse it |

People see a change the next time they open the app, but the app looks at most once every 15 minutes. The Notice board
page can make that longer. An important update waits while a recitation plays, and opens once in each start of the app.

## Where the code is

| Part | Where |
|---|---|
| The page | `admin/public/`; `admin/build.mjs` copies the fonts, the logo and the surah list from the app before each deploy |
| What is published, and how the app reads it | `lib/data/board.dart` |
| The notice in the app | `lib/state/notice_board.dart`, `lib/ui/widgets/notice_card.dart` |
| The update card and the important update | `lib/state/app_update.dart`, `lib/ui/widgets/update_card.dart`, `PlayUpdates.kt` |
| Who may read and write | `firestore.rules`, tested by `tool/rules_test/` |
| Hosting, database location, emulators | `firebase.json` |

In the database: `board/live` (the notice and the important update) and `pictures/` can be read by anyone, because the app
has no sign-in. `admins/` is the list of accounts; each person can only look up their own email there. The page cannot
change that list, so a stolen sign-in cannot add another one.

## Set up once

**Done already, on 25 December 2026:**

| | |
|---|---|
| Database | `(default)`, Standard edition, delete protection on |
| Location | `europe-west3`, Frankfurt. [It can never be changed](https://firebase.google.com/docs/firestore/locations) |
| Rules | `firestore.rules` is on the real database. Without a notice the app's request is answered with 404 |
| Web app | `Admin panel`. The page gets its settings from Hosting by itself, there is nothing to copy |
| The page | Online. Until step 1 is done it says that Google sign-in is not switched on |

What is left is for the owner, in the [Firebase console](https://console.firebase.google.com), project
`nasihun-one-verse`. Words in **bold** are the names in Google's documentation on 25 December 2026; the page is linked at
each step. The console changes sometimes, so a button may look a little different.

### 1. Turn on Google sign-in

[Google's page](https://firebase.google.com/docs/auth/web/google-signin#before-you-begin)

1. On the left, open **Security** › **Authentication**. If it is the first time, the console first shows a button to
   start; its name is not in Google's page.
2. Open the tab **Sign-in method** and enable **Google**. The console may ask for a support email here (not in Google's
   page either): choose the Nasihun account.
3. Click **Save**. Leave every other sign-in method off.

### 2. Write the list of admins

Do this by hand, here and nowhere else. [Google's page](https://firebase.google.com/docs/firestore/using-console#add_data)

1. On the left, open **Databases & Storage** › **Firestore** › the tab **Data**.
2. Click **Add collection**, write `admins` and click **Next**.
3. As the document ID, write the email of the Google account, **all in small letters**, exactly as Google shows it, dots
   included. Do not use **Auto ID**.
4. Add one field, for example `name` with the text `Owner`. The panel does not read it.
5. Click **Save**.
6. For the second account, click **Add document** and do the same. Two accounts are better than one: if one is lost, the
   other still works.

An email may have the letters A to Z, numbers and `. _ % + -`. Others are refused.

### 3. Authorised domains: only look

**Security** › **Authentication** › **Settings** › **Authorized domains** lists the addresses that may use the sign-in.
`nasihun-one-verse.web.app` and `nasihun-one-verse.firebaseapp.com` are
[there by themselves](https://firebase.google.com/docs/auth/faq-and-troubleshooting), so there is nothing to add. Do not
add `localhost`. Only if the panel gets an address of its own later: **Add domain**, write it, **Add**.

## Deploy the rules and the page

After each change in `firestore.rules` or `admin/`. From the root of the repository:

1. Test the rules. The command is at the top of `tool/rules_test/rules_test.mjs`.
2. Look that `firebase.json` still says `"location": "europe-west3"` under `firestore`.
3. `npx firebase-tools deploy --only firestore:rules,hosting --project nasihun-one-verse`. It runs `admin/build.mjs` by
   itself first, which needs Node 22 or newer.

> **Never deploy without that location.** If firebase-tools finds no database, it creates one, and without a location in
> `firebase.json` it creates it in `nam5`, in the USA, without asking. That could never be moved. It also makes it without
> delete protection. (Read in the code of firebase-tools, `lib/deploy/firestore/prepare.js`.)

Then check:

| Open | Right | Wrong |
|---|---|---|
| `https://nasihun-one-verse.web.app/__/firebase/init.json` | Shows a `projectId` and an `authDomain` | Empty or an error: the project has no web app any more. Make one (`npx firebase-tools apps:create WEB "Admin panel"`), then deploy again |
| `https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/live` | 404 before the first notice, then the notice | 403: the rules are not there yet. Google says they need [several minutes](https://firebase.google.com/docs/rules/manage-deploy) |
| The panel, with an account on the list | The Notice board page | "This account is not on the list": compare the email it shows with the document's ID, letter by letter |

Two things to remember later:

- If the web API key is ever restricted to web addresses, allow both `nasihun-one-verse.web.app` and
  `nasihun-one-verse.firebaseapp.com`. The sign-in window uses the second one.
- If the page's `authDomain` ever changes, put the new one in `frame-src` in `firebase.json`, or the browser blocks the
  sign-in.

## Test a notice

- **While writing:** the page shows the card as you type.
- **On this computer, without anyone seeing it:** the page runs against Google's emulators. See
  [admin/README.md](../admin/README.md).
- **On a phone, before the first release with the notice board:** publish it. Only test phones have a version that reads it.
- **On a phone, after that release:** everyone gets what is published, there is no "only my phone". Do this only while no
  notice is on, because there is one notice at a time. Make a test copy of the app with a very low version
  (`flutter build apk --build-name=0.0.1`), and publish with "Versions older than…" `0.0.2`. Nobody else has a version that
  old. Take it down afterwards.

The app looks at most every 15 minutes. If nothing changes on the phone, close the app, wait until they have passed, and
open it again.

An important update can only be tried with a copy from Google Play: see "To test it with the real Google Play" in
[admin-panel-plan.md](admin-panel-plan.md#3-update-reminder).

## When someone leaves

1. **Databases & Storage** › **Firestore** › **Data** › `admins` › the document with their email.
2. The menu icon at the top of the document's column › **Delete document**.
   ([Google's page](https://firebase.google.com/docs/firestore/using-console#delete_data))

From then on nothing they publish is accepted, also on a page they still have open. Look also at **Settings** ›
[**Users and permissions**](https://firebase.google.com/docs/projects/iam/overview): someone who is a member of the
Firebase project itself can change everything, with or without this list. Remove them there too.

## What the free plan carries

| | Free | Google's page |
|---|---|---|
| Reads | 50,000 a day. One look by the app is one read, and one more the first time for a picture | [Firestore](https://firebase.google.com/docs/firestore/quotas) |
| Writes, deletes | 20,000 a day each. Publishing takes one or two writes | The same page |
| Stored | 1 GiB | The same page |
| Sent by the database | 10 GiB a month | The same page |
| Hosting, only the panel's page | 10 GB stored, 360 MB sent a day | [Prices](https://firebase.google.com/pricing) |
| Sign-in | 50,000 people a month | The same page |

The day starts again around midnight in California. How many people this carries is worked out in
[admin-panel-plan.md](admin-panel-plan.md#1-notice-board). To see what is used: **Databases & Storage** › **Firestore** ›
[**Usage**](https://firebase.google.com/docs/firestore/pricing). Only one database in a project is free, so do not create
a second one.

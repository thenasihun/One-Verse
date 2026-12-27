# Admin panel

One private web page, `https://nasihun-one-verse.web.app`, that controls what the app shows without an app update. Only
the Google accounts on a short list can use it. It needs no server and no card. Why it is built this way, and what a card
would add, is in [admin-panel-plan.md](admin-panel-plan.md).

## What it does now

| Page | What it does | Works in the app from |
|---|---|---|
| Analytics | The full report from Google Analytics in plain words: people, listening, reciters, surahs, sharing, downloads, phones, errors. 7, 28 or 90 days | The release with statistics |
| Notice board | The card at the top of Home: text in English and Urdu, a picture, a button and what it opens, from and until, who sees it, whether it can be closed. Publish and Take down | The next release |
| Notifications | News to people's phones, first to your own phone, then to everyone who allows it. English and Urdu, a picture, and what a tap opens. More than two a week asks twice | The next release |
| App update | "Important update": people on a version older than the one entered see Google Play's full-screen update instead of only the card. For a serious bug. They can still refuse it | The next release |
| Deletion requests | "Delete my data" from the app arrives here. "Delete at Google" passes a request on; the page shows which ones are due | The next release. Until then people send an email |
| Video backgrounds | The videos in Share › Video › Background: groups, order, on or off, names, and where the text goes on each | The next release |
| Home suggestions | The cards under "For this moment" on Home and the verse of the day: for each part of the day, Friday, each Hijri month and special day, Discover and the verses, the app's own list or one of ours. Order, surah or passage, the small line, title and why | The next release |
| Mood | The feelings and moments of the Mood screen: groups, order, names in English and Urdu, on or off, which are on Home, and the passages of each, checked one by one with a note. Everything in it is public once published, the notes too | When the Mood screen is built |
| Reciters, translations and tafseer | Hide a reciter, a translation voice, a translation or a tafseer book, and choose the recording of a surah that has more than one: as built in, Quran.com with its own timings, Quran.com with QUL's timings, or the other recording. See "Reciters, translations and tafseer" below | The next release |

**Notice board, App update, Home suggestions and Reciters, translations and tafseer:** people see a change the next time they open the app, but
the app looks at most once every 15 minutes. The Notice board page can make that longer. An important update waits while a recitation plays, and opens once in each start of the app.

## Where the code is

| Part | Where |
|---|---|
| The page | `admin/public/`, one file for each page in `admin/public/pages/`; `admin/build.mjs` copies the fonts, the logo and the lists of surahs and reciters from the app before each deploy. More in [admin/README.md](../admin/README.md) |
| What is published, and how the app reads it | `lib/data/board.dart` |
| The notice in the app | `lib/state/notice_board.dart`, `lib/ui/widgets/notice_card.dart` |
| Notifications in the app | `lib/state/news.dart`, and the channel in `lib/state/reminders.dart` |
| The update card and the important update | `lib/state/app_update.dart`, `lib/ui/widgets/update_card.dart`, `PlayUpdates.kt` |
| Deletion requests in the app | `lib/data/deletion.dart`, `lib/ui/stats_sheet.dart` |
| Video backgrounds in the app | `lib/data/backgrounds.dart`, `lib/ui/widgets/background_*.dart`, the end of `lib/data/exporter.dart` |
| Home's suggestions | The app's own lists in `assets/data/home.json`; `lib/data/recommend.dart` chooses from them or from ours, `lib/state/home_picks.dart` looks for ours |
| The website with the videos | `tool/videos/` |
| The first Mood lists, and the QUL topics the Mood page suggests passages from | `tool/qul/site.mjs`, on the website `nasihun-one-verse-data.web.app`. The Mood page needs it online |
| What is hidden, in the app | `lib/data/catalog_choices.dart`, `lib/state/catalog_board.dart`; the reciters, voices and recordings themselves in `lib/data/catalog.dart`, the tafseer books in `lib/data/tafsir.dart` |
| The website with QUL's timings | `tool/qul/` |
| Who may read and write | `firestore.rules`, tested by `tool/rules_test/` |
| Hosting, database location, emulators | `firebase.json` |

In the database:

| Where | What | Who reads it | Who writes it |
|---|---|---|---|
| `board/live` | The notice and the important update, and `stamps`: when Home suggestions and the catalog were last published. See "What the free plan carries" | Anyone: the app has no sign-in | Admins |
| `board/videos` | The list of video backgrounds | Anyone | Admins |
| `board/home` | Our lists of Home's suggestions, one field for each list that is not the app's own | Anyone | Admins |
| `board/mood` | The feelings and moments, with their passages | Anyone | Admins |
| `board/catalog` | The reciters, translation voices, translations and tafseer books hidden, and the recording chosen for a surah | Anyone | Admins |
| `pictures/` | The notice's picture, and a small one of each video | Anyone | Admins |
| `deletions/` | The codes of installs that asked for deletion | Admins | Anyone can add one, nobody can change it but an admin |
| `sent/`, `phones/` | The notifications that were sent, and our own test phones | Admins | Admins |
| `admins/` | The list of accounts | Each person only their own email | Nobody, only by hand in the console: a stolen sign-in cannot add another one |

**Google's side.** Analytics, notifications and "Delete at Google" do not go through our database. The page asks Google
directly, with the permission of the person who is signed in. That is why each of them asks for
it the first time. The permission stays in that browser tab for about an hour and is kept nowhere else.

## Set up once

**Done already, on 25 December 2026:**

| | |
|---|---|
| Database | `(default)`, Standard edition, delete protection on |
| Location | `europe-west3`, Frankfurt. [It can never be changed](https://firebase.google.com/docs/firestore/locations) |
| Rules | `firestore.rules` is on the real database, for all six pages. Without a notice the app's request is answered with 404 |
| Web app | `Admin panel`. The page gets its settings from Hosting by itself, there is nothing to copy |
| The page | Online, all six pages |
| Sign-in, and the first account on the list | Steps 1 and 2 below. The Nasihun account has signed in |

Steps 4 to 6 are left for the owner. Steps 1 to 3 stay here for a second account or a new project. All of it is in the [Firebase console](https://console.firebase.google.com), project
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

### 4. Switch on the Google services

Free. Open each link with the Nasihun account and press **Enable**
([Google's page](https://docs.cloud.google.com/service-usage/docs/enable-disable)). If the panel still says they are off, wait a few
minutes and try again.

| Service | For |
|---|---|
| [Google Analytics Data API](https://console.cloud.google.com/apis/library/analyticsdata.googleapis.com?project=nasihun-one-verse) | The numbers on the Analytics page |
| [Google Analytics Admin API](https://console.cloud.google.com/apis/library/analyticsadmin.googleapis.com?project=nasihun-one-verse) | Finding our app in Google Analytics, switching reports on, and "Delete at Google" |
| [Firebase Cloud Messaging API](https://console.cloud.google.com/apis/library/fcm.googleapis.com?project=nasihun-one-verse) | Sending notifications. Probably on already: then the page says so and there is nothing to press |

### 5. Connect, once in each session

1. Press **Connect Google Analytics** on the Analytics page and choose the same account.
2. Google may show [**Google hasn't verified this app**](https://support.google.com/cloud/answer/7454865). The app is our own
   panel: press **Advanced**, then **Go to …**. Leave the box ticked that lets the page see the statistics.
3. On the Analytics page, press **Switch them on** when it offers that. Google keeps details such as the surah and the
   reciter only from that day on, so do it before the release.

Notifications and "Delete at Google" ask in the same way the first time, each for its own permission.

### 6. The second account

Being on the list of step 2 opens the panel. For Google's side the account also needs a role there:

| Page | Role | Where |
|---|---|---|
| Analytics, only looking | Viewer | Google Analytics › Admin › [Property access management](https://support.google.com/analytics/answer/9305788) |
| "Switch them on", "Delete at Google" | Editor | The same place |
| Sending notifications | [Firebase Cloud Messaging API Admin](https://firebase.google.com/docs/projects/iam/roles-predefined-product) | Google Cloud console › IAM |

The account that owns the Firebase project should have all of them already. If a page says that something is missing, it names
the role.

## Deploy the rules and the page

After each change in `firestore.rules` or `admin/`. From the root of the repository, **on `main`**:

> A rules deploy replaces all the rules at once, and a hosting deploy the whole page. Deploy only from `main`, after its
> branches are merged: from an older branch, the pages and rules it does not have (Mood, Home suggestions, the catalog…)
> would be gone until the next deploy from `main`.

1. Test the rules: `rules_test.mjs`, `sent.mjs`, `lists.mjs`, `mood.mjs`, `home.mjs` and `catalog.mjs` in `tool/rules_test/`. The command is at the top of each. Then the
   page: see [admin/README.md](../admin/README.md#test).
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
| The panel, with an account on the list | The Analytics page | "This account is not on the list": compare the email it shows with the document's ID, letter by letter |

Two things to remember later:

- If the web API key is ever restricted to web addresses, allow both `nasihun-one-verse.web.app` and
  `nasihun-one-verse.firebaseapp.com`. The sign-in window uses the second one.
- If the page's `authDomain` ever changes, put the new one in `frame-src` in `firebase.json`, or the browser blocks the
  sign-in.

**With the first release that has all this:** put the rules online before the release, or "Delete my data" falls back to email.
On the Notifications page, take out the line that says no version in Google Play receives notifications yet.

## Send a notification

1. Once, add your phone. On the phone: Settings › About and credits › press and hold the version until a window opens ›
   **Copy**. Send yourself the code, and put it in **My phones** on the page. It works also while news is off on that phone.
   The code changes when the app is installed again or its data is cleared; then add it again under the same name.
2. Write it, press **Connect** if the page asks, and **Send** to your phone. Look at the phone, and tap the notification.
3. **Send** to everyone. It cannot be taken back.

People get it if notifications are allowed for the app and "News from One Verse" is on (Progress › Reminders). The switch
starts on, but off in Europe. Whoever reads an Urdu translation gets the Urdu, if there is one. For Google these are three
topics: every phone follows `news` and one of `news_en` and `news_ur`.

Keep to what is about One Verse itself:
[no advertising, and nothing for another app or service](https://support.google.com/googleplay/android-developer/answer/9969861).

## Add a video background

The file: an upright MP4 (H.264), 720 × 1280 or larger, 1 to 30 seconds, up to 8 MB. Nature and buildings, no people, and only
videos we have the right to use. At most 100 on the list.

**Our own videos** are on a website of ours, `https://nasihun-one-verse-videos.web.app`, not on GitHub: they would make the
repository very large. The panel knows what is there and offers what is not on the list yet.

1. Put the file in the folder with the others, add it to `backgrounds.json` there, and to a group in `tool/videos/groups.json`.
2. Put the website online:

   ```sh
   node tool/videos/site.mjs <the folder>
   firebase deploy --only hosting --config build/videos-site/firebase.json --project nasihun-one-verse
   ```

3. In the panel, on the page Video backgrounds: **Add all** (or **Add it**, **Take the newer**), look through them, then
   **Publish changes**.

The website's maker also measures where the text reads best on each video (`admin/public/pages/videos-fit.js`, the same as for a
video added by hand). If that changes, the panel offers it as a newer version. A text that was set by hand in the panel stays.

A deployment is the whole website: a video that is no longer in the folder is gone, also for phones that have it on their list.
So remove it in the panel first. Keep a second copy of the folder somewhere: the videos are not in this repository.

**A video from somewhere else:** **Add a video**, choose the file, write its name, group and link. The page checks the file, says
how to correct what is wrong, finds the best place for the text, and compares the link with the file. A YouTube link does not
work, unlisted or not: YouTube gives out a page that plays the video, not the file, and the app needs the file to make the shared
video from it.

### What can be changed without an app update

Press a video to open it. The card there is the app's own, with a real ayah on the video.

| In the panel | In the app |
|---|---|
| Groups: name and order | The row of groups above the videos |
| Order in a group, on or off, remove | What is shown, and in which order |
| Name | Read out by screen readers |
| Place, text, veil, surah's name, credits, for each of the four sizes | What **Auto** does. People can still choose another place or colour |
| Repeats by itself | On: played again as it is. Off: the app lets the end melt into the beginning |

### How much the website can give out

Firebase's free plan gives [10 GB a month](https://firebase.google.com/pricing), for all our websites there together. A video is about 6.6 MB, so
that is about 1,500 downloads. Above it **the videos and this panel are both off until the next month**; an app without videos
shows its colours, and videos already on a phone go on working. See how much is used: Firebase console › Hosting › Usage.
Before many people have the release, move the files to a place without that limit. Only the links change, so the app needs no
update: a different `HOST` in `admin/public/pages/videos.js` and `tool/videos/site.mjs`, then **Take the newer** in the panel.

## Reciters, translations and tafseer

The page has three tabs: **Reciters**, **Translations** and **Tafseer**. Each has a search, a **Shown** switch on every row,
and **Hidden** to see only what is hidden. **Publish changes** writes all three at once, in one document; phones take it the
next time the app looks for news, as for the notice board. One of each kind always stays shown: the page does not hide the
last one, and the app treats a list that hides all of a kind as hiding none.

- **Reciters,** in the order of the app. Only the 16 surahs in section 2.6 of [reciters-and-sources.md](reciters-and-sources.md)
  have more than one recording. Each shows what is built in, and for the 8 on our data site the share of ayah ends that fall
  in a pause of the recording with QUL's timings and with Quran.com's. **As built in** follows `catalog.dart`, also after an
  app update changes it. QUL's timings are offered only where our data site has the file (`tool/qul/timings.json`). A copy
  saved of another recording is no longer counted as saved; its file is kept as a played one, so it still plays offline.
- **Translations:** the voices that read a translation aloud, then alquran.cloud's translations by language, the list the app
  gets. **All languages** narrows it to one. When alquran.cloud does not answer, the page shows only what is hidden, so it
  can still be shown again; **Try again** loads the list. A hidden translation alquran.cloud no longer lists stays under
  "Hidden, not in the list".
- **Tafseer:** the 9 books by language. "Opens first" marks the book a reader of that language gets when they never chose one.

What is hidden leaves every list, picker and chip in the app. Someone who had it chosen gets another one, and is told so
once, in one message for all of them:

| Hidden | Instead |
|---|---|
| Reciter | The first reciter still shown: Mishary Alafasy, unless he is hidden too. What is saved of a hidden reciter stays in Library, to be removed; it does not play until they are shown again |
| Translation voice | The voice of their translation, else the first voice still shown |
| Translation | The app's own one in the same language (Saheeh International, Muhammad Asad, Fateh Muhammad Jalandhry), else Saheeh International, else any one shown. Its voice comes with it |
| Tafseer book | The one that opens first for the language of their translation, else another one shown in that language, else the first one shown |

The database takes at most 100 reciters, 50 voices, 300 translations and 50 books hidden, and 500 recordings chosen.

QUL's timings are on `https://nasihun-one-verse-data.web.app`, made by `tool/qul/site.mjs` (the commands are at its top). When a
phone cannot reach it and has not kept the timings yet, the surah plays the recording built in before them (mp3quran.net, or
Abdul Basit's ayah files) with ayah sync, and saving it waits until the site answers.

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
3. Take their account out of Google Analytics too, and out of the Google Cloud console: these do not look at our list.

From then on nothing they publish is accepted, also on a page they still have open. Look also at **Settings** ›
[**Users and permissions**](https://firebase.google.com/docs/projects/iam/overview): someone who is a member of the
Firebase project itself can change everything, with or without this list. Remove them there too.

## What the free plan carries

| | Free | Google's page |
|---|---|---|
| Reads | 50,000 a day. One look by the app is one read, `board/live`. See below | [Firestore](https://firebase.google.com/docs/firestore/quotas) |
| Writes, deletes | 20,000 a day each. Publishing takes one or two writes | The same page |
| Stored | 1 GiB | The same page |
| Sent by the database | 10 GiB a month | The same page |
| Hosting, only the panel's page | 10 GB stored, 360 MB sent a day | [Prices](https://firebase.google.com/pricing) |
| Sign-in | 50,000 people a month | The same page |
| Notifications | [No limit on price](https://firebase.google.com/pricing) | The same page |
| Reports of Google Analytics | Free, with a [limit for each hour and day](https://developers.google.com/analytics/devguides/reporting/data/v1/quotas) that one or two people do not reach. If they do, the page says so | Data API |

The day starts again around midnight in California. How many people this carries is worked out in
[admin-panel-plan.md](admin-panel-plan.md#1-notice-board): one read for each look, so at three looks a day about 16,000 people.

**The reads of one look.** The app reads `board/live`, and `board/home` and `board/catalog` only when they changed. When the
Home suggestions page or the Reciters, translations and tafseer page publishes, it also sets its stamp in `board/live`
(`stamps.home`, `stamps.catalog`, the time in milliseconds), in the same step. A phone reads one of the two again only when its
stamp is not the one it read it with (`lib/state/stamped_document.dart`):

| When | Reads |
|---|---|
| A look, usually | 1: `board/live` |
| The first look after Home suggestions or the catalog was published | 2, or 3 if both were. Once for each phone |
| The first look on a phone, or after its data was cleared | 3, and one for the notice's picture |
| A new notice with a picture | 1 more, once for each phone |
| `board/live` has no stamps (written by an older panel) or odd ones | `board/home` and `board/catalog` at most once in 6 hours each, until the next publish there sets them again |
| Versions of the app before the stamps | 3 at every look, until people update |

Opening Background for a shared video reads `board/videos` too, at most once in 15 minutes. A publish that fails changes no stamp,
and a read that fails is tried again at the next look. To see what is used: **Databases & Storage** › **Firestore** ›
[**Usage**](https://firebase.google.com/docs/firestore/pricing). Only one database in a project is free, so do not create
a second one.

# Admin panel: plan

Built: the update reminder, the panel with its login, and the notice board; how they work and how to set them up is in
[admin-panel.md](admin-panel.md). The rest is not built. Farhan approved the mockup on 25 December 2026; the card (Blaze)
comes later. One private web page that
controls the notice board, push notifications, the update reminder, data deletion and (item 4 in `future-features.md`)
the video backgrounds.
Checked against Google's own pages on 25 December 2026; the links are the pages that decide each point.

- **Address:** `nasihun-one-verse.web.app`, on Firebase Hosting. Free up to [360 MB sent a day](https://firebase.google.com/pricing),
  plenty for a page two people open. Past the limit [Google switches the site off until the next month](https://firebase.google.com/docs/hosting/usage-quotas-pricing),
  so only the page goes there: no notice pictures and no videos.
- **Login:** Google, for the accounts on a short list: the Nasihun account the app was made with, and Farhan's own as the
  backup. [Free](https://firebase.google.com/pricing). The list is kept in the database, not in this public repository.
  The database rules check it, not only the page: anyone can read the notice and the list of videos, only these accounts
  can change them, and the app can add a deletion request but not read one.

## 1. Notice board

A card at the top of Home. It is on the screen only while a notice is on; otherwise there is no card and no gap.

| Field | Notes |
|---|---|
| Title, subtitle | Up to 40 and 120 characters. English and Urdu; people who read an Urdu translation see the Urdu |
| Picture | Optional. The page shrinks it to about 80 KB and stores it apart from the text |
| Button | Optional. Its text, and what it opens (below) |
| From, until | It goes away by itself at "until", also without internet |
| Who sees it | Everyone, or app versions below a number |
| Can be closed | Closed once, the same notice does not come back |

**What the button opens.** The fields change with the choice, and the preview says where it leads. Notifications use the
same ones.

| Choice | Fields |
|---|---|
| A surah and ayah | The surah from a list of all 114, and the ayah: 1 to the number that surah has. Anything else cannot be published |
| A screen of the app | Surahs, Progress, Library, Playlists or Bookmarks |
| A web link | The whole link, starting with `https://` |
| Nothing | No button. For a notification: a tap opens the app |

The page shows a preview of the card, then Publish and Take down.

**How fast it arrives.** Not in steps, and without an app update. The app looks each time it is opened or comes back to the
screen, at most once every 15 minutes, so everyone sees a new notice (or loses one that was taken down) the next time
they open the app. The number of minutes is part of the notice, so the panel can change it without a new version of the
app. A person who does not open the app sees nothing: that is what notifications are for. The picture is downloaded once
per notice, and the last answer is kept for when there is no internet. Seen, tapped and closed are counted in the
statistics, for people who allow them.

**How many people the free plan carries.** Firestore gives [50,000 reads a day and 10 GiB sent a month](https://firebase.google.com/docs/firestore/quotas).

One look is one read and about 2 KB; the picture is apart.

| Someone opens the app, at least 15 minutes apart | People a day on the free plan |
|---|---|
| 3 times a day | 50,000 ÷ 3 = 16,666 |
| 5 times a day | 50,000 ÷ 5 = 10,000 |
| 10 times a day | 50,000 ÷ 10 = 5,000 |

50,000 looks a day are 3 GB a month. The other 7 GB are about 87,000 downloads of an 80 KB picture a month. If the app grows
past this, the panel raises the 15 minutes to an hour or more.

Past the limit nothing is charged: the app keeps showing the last notice it has until the limit starts again. With a
card, more reads cost [from $0.03 per 100,000](https://cloud.google.com/firestore/pricing), depending on the region.

## 2. Push notifications

Title, text, picture and what a tap opens (the same choices as the notice's button). Send to my own phone first, then to
everyone. Only people who allowed notifications get them, and they can turn off "News from One Verse" without losing
their reminders. A limit of two a week, with a warning, because too many notifications make people uninstall.

- **Free plan:** written in [Firebase's own Messaging page](https://firebase.google.com/docs/cloud-messaging/send/firebase-console):
  picture, date and time, app version, language, country, and a test to one phone by its code, which the app must show us
  somewhere. What a tap opens is typed as a key and a value, and the limit of two a week is ours to remember.
- **Our panel:** Google's documented way needs [a server](https://firebase.google.com/docs/cloud-messaging/server-environment);
  for us that is Cloud Functions, which [need Blaze](https://firebase.google.com/docs/functions/get-started).
- **Permission:** on Android 13 and later notifications are [off until the person allows them](https://developer.android.com/develop/ui/views/notifications/notification-permission).
  The app already asks once, for the reminders. After a second "Don't allow" [Android does not ask again](https://developer.android.com/training/permissions/requesting).
- **Google Play's rule:** only about One Verse itself. [No advertising, and nothing for another app or service](https://support.google.com/googleplay/android-developer/answer/9969861).

## 3. Update reminder

The app asks Google Play whether a newer version is out (Play's own in-app updates). If so, once a day, the first time
the app is opened, a card says so with an Update button, until the update is installed. Play then
[asks once in its own window](https://developer.android.com/guide/playcore/in-app-updates/kotlin-java) and downloads
while the person listens; when it is ready, the app asks before it restarts. Nothing has to be entered in the panel. One
setting there, "important update for versions older than …", shows Play's full-screen update instead, for a serious bug.
People can still refuse it.

It works on [Android 5 and later](https://developer.android.com/guide/playcore/in-app-updates), for copies from Google
Play. Play says that there is a new version, not its name or what is new, so the card does not say either.

**In the app** (built, with "important update"): `lib/state/app_update.dart` decides what is shown and when,
`lib/ui/widgets/update_card.dart` is the card, and `PlayUpdates.kt` talks to Google's own library. The package
`in_app_update` was not used: it gives no answer when a download is cancelled.

| The person | What happens |
|---|---|
| Does nothing | The card stays while the app is open, and comes back the next day |
| "Tomorrow", or "No thanks" in Play's window, or cancels the download | Gone until the next day |
| "Update" | Play's window, then the card shows the progress, then "Restart now" or "Later" |
| Closes the app while it downloads | It goes on, and the card shows "Restart now" at the next opening |
| Has no luck: Play cannot start it or the download fails | The card opens the app's page in Google Play instead |

**To test it with the real Google Play** (it does nothing in a copy installed from a file):
[internal app sharing](https://developer.android.com/guide/playcore/in-app-updates/test). Upload two builds, the second
with a higher version code. Install the first from its link, open the second link without installing, then open the app.

It only reaches versions that contain it: people on 2.3.0 or older are updated by Google Play as today. If a notice is
on as well, the notice waits until the update card is closed.

## 4. Data deletion

"Delete my data" in the app sends the request to the panel instead of by email. With a card, the requests are passed to
Google Analytics automatically each night ([a test version of its API](https://developers.google.com/analytics/devguides/config/admin/v1/rest/v1alpha/properties/submitUserDeletion),
which Google may still change). On the free plan the panel lists them and we delete each one in Google Analytics. Google
then needs [up to 63 days](https://support.google.com/analytics/answer/9283607), so the promise stays "we ask within 7 days".

## 5. Video backgrounds

In the panel: the list with a small picture, name, length and size; the order, on or off, remove, and add. In the app:
Share, Video, Background gets a second choice, "Videos", next to the colours. With no video on the list, or none that is
on, the choice is not there and the screen is as it is today.

- **The list** is one small document, read only when someone opens that choice. It holds the name, the link, the length,
  the size and a small picture of about 10 KB for each video.
- **A video** is downloaded the first time someone picks it, with its progress shown, and kept on the phone. The app looks
  after the space, as it does for its other temporary files.
- **What the panel accepts:** an upright MP4, 720 × 1280 or larger, up to 20 seconds, up to 8 MB. The page checks this and
  makes the small picture when the file is chosen. The app repeats it for longer ayahs, cuts it to the shape for Post,
  Square and Wide, and darkens it a little so that the ayah is easy to read.
- **Sharing:** the app already puts its videos together on the phone with FFmpeg. A moving background means more work for
  the phone: how long it takes on a cheap one is measured before this is built further.
- **What they show:** nature and buildings only, no people, and videos we have the right to use.

**Where the files are without a card.** On [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases)
of this repository: up to 2 GiB a file and no limit on what is downloaded in total. GitHub may still
[slow down or limit an account that uses far more than others](https://docs.github.com/en/site-policy/acceptable-use-policies/github-acceptable-use-policies),
so this is for the start. The panel keeps links, so the files can move to our own website or to Cloud Storage at any time
without a new version of the app.

## Free plan or card

| Part | Free plan (Spark) | With a card (Blaze) |
|---|---|---|
| Notice board | Yes | Yes |
| Update reminder | Yes | Yes |
| Push notifications | Written and sent in Firebase's own Messaging page | Written and sent in our panel |
| Data deletion | We press delete for each request | Automatic, nightly |
| Video backgrounds | Yes, with the files on GitHub or our own website and their links in the panel | The panel uploads them, to Cloud Storage, [which Spark no longer has](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024) |
| BigQuery | Data kept 60 days | Kept as long as we want |

Blaze has the same free amounts first and charges only above them. Also free there: [2 million function calls a month](https://firebase.google.com/pricing)
and [three nightly jobs](https://firebase.google.com/docs/functions/schedule-functions), far more than this needs. A
budget alert only sends an email. [A spend cap stops the service](https://firebase.google.com/docs/projects/billing/avoid-surprise-bills),
but exists for Cloud Functions, not for Firestore or Storage. Both would be set on the first day.

**To try before paying:** the page may be able to send notifications and deletion requests with Farhan's own Google
sign-in, without a server. This is not Google's documented way and has not been tried. If it works, only the nightly
automation and uploading videos from the panel need a card.

## Order

1. Update reminder: built, in the next release. No panel needed, and every release after it benefits. "Important update": built with step 2.
2. Panel with login and the notice board: built.
3. Push notifications. The app needs Firebase Messaging in a release first, also for Firebase's own page.
4. Automatic data deletion.
5. Video backgrounds. The list and the app's part do not need the card.

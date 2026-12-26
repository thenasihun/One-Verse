# Admin panel: why it is built this way

Everything Farhan approved in the mockup on 25 December 2026 is built. How it works, how to set it up and how to use it is in
[admin-panel.md](admin-panel.md); this file keeps the reasons, the limits, and what a card (Blaze) would add.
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

Title, text, picture and what a tap opens (the same choices as the notice's button). To your own phone first, then to
everyone. Only people who allowed notifications get them, and they can turn off "News from One Verse" without losing
their reminders. The third in a week asks twice, because too many notifications make people uninstall.

- **Without a server:** Google writes that sending needs [a server](https://firebase.google.com/docs/cloud-messaging/server-environment),
  because a key must never be in a page or an app. There is no key in ours. Sending is
  [one request](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages/send) with the permission
  `firebase.messaging`, and the page gets that from the person who is signed in, for an hour. A thief of the page has nothing.
- **Three topics, not one:** Google can send to "news and Urdu", but its pages describe no way to say "news and not Urdu". So a
  phone follows `news_ur` or `news_en`, and `news` in any case.
- **The link of a picture must be public.** Google's phones fetch it, and leave out one that is
  [over 1 MB](https://firebase.google.com/docs/cloud-messaging/customize-messages/cross-platform#notification-custom-image).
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

"Delete my data" in the app sends the request to the panel, and by email only if that does not work. The panel passes it to Google
Analytics when we press "Delete at Google", through
[a test version of its API](https://developers.google.com/analytics/devguides/config/admin/v1/rest/v1alpha/properties/submitUserDeletion),
which Google may still change; the page therefore also explains how to do it by hand. With a card it could run by itself each
night. Google then needs [up to 63 days](https://support.google.com/analytics/answer/9283607), so the promise stays "we ask
within 7 days".

Anyone could add made-up codes to the list, because the app has no sign-in. They can do no harm: a code holds nothing, nobody
but us can read the list, and Google simply does not know a made-up one.

## 5. Video backgrounds

In the panel: the videos in groups, as in the app; a group's name and order; for each video the order, on or off, name, and where
the text goes on it. In the app: Share, Video, Background gets a second choice, "Videos", next to the colours. With no video on
the list, or none that is on, the choice is not there and the screen is as it is today.

- **The list** is one small document, read only when someone opens that choice: name, group, link, length, size, and the place
  and colour of the text for each size of card. With 55 videos it is about 30 KB. The small pictures are documents of their own,
  about 10 KB each. A picture never changes, so a phone reads each one once and keeps it.
- **A video** is downloaded the first time someone picks it, with its progress shown, and kept on the phone. The app looks
  after the space, as it does for its other temporary files.
- **What the panel accepts:** an upright MP4, 720 × 1280 or larger, up to 30 seconds, up to 8 MB. The page checks this and
  makes the small picture, and finds the best place for the text, when the file is chosen. The app repeats it for longer ayahs, with its end running into its
  beginning, cuts it to the shape for Post, Square and Wide, and darkens it a little so that the ayah is easy to read.
- **Sharing:** the app puts its videos together on the phone with FFmpeg. A moving background is more work for the phone. If
  a phone cannot do it, the app offers the colour instead. **Not measured yet: how long it takes on a cheap phone.** Do that
  before the first video goes on the list.
- **What they show:** nature and buildings only, no people, and videos we have the right to use.

**Where the files are without a card.** On a second website in the same Firebase project, `nasihun-one-verse-videos.web.app`, made
by `tool/videos/site.mjs`. Not on GitHub: decided on 2026-12-26, to keep the repository small. The free plan gives 10 GB of space
and 10 GB of downloads a month, for all our websites there together, which is about 1,500 videos a month. The panel keeps links,
so the files can move at any time without a new version of the app. Best next place:
[Cloudflare R2](https://developers.cloudflare.com/r2/pricing/), with 10 GB free and no limit on downloads.

## Free plan or card

| Part | Free plan (Spark), as built | What a card (Blaze) would add |
|---|---|---|
| Analytics page | All of it | Nothing |
| Notice board, update reminder | All of it | Nothing |
| Push notifications | Written and sent in our panel | Sending at a set time |
| Data deletion | One press in the panel | By itself, each night |
| Video backgrounds | The files on a second website of ours, 10 GB of downloads a month; their links in the panel | The panel uploads them, to Cloud Storage, [which Spark no longer has](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024) |
| BigQuery | Data kept 60 days | Kept as long as we want |

Blaze has the same free amounts first and charges only above them. Also free there: [2 million function calls a month](https://firebase.google.com/pricing)
and [three nightly jobs](https://firebase.google.com/docs/functions/schedule-functions), far more than this needs. A
budget alert only sends an email. [A spend cap stops the service](https://firebase.google.com/docs/projects/billing/avoid-surprise-bills),
but exists for Cloud Functions, not for Firestore or Storage. Both would be set on the first day.

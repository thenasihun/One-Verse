# Statistics and crash reports

Firebase project `nasihun-one-verse`, Android app `com.nasihun.oneverse`. Analytics, Crashlytics and Performance
Monitoring. Code: `lib/state/analytics.dart` (what and when), `lib/state/analytics_firebase.dart` (Firebase),
`lib/ui/stats_sheet.dart` (the notice and the settings).

The config, `android/app/google-services.json`, is not in the repository because the repository is public. Get it with
`npx firebase-tools apps:sdkconfig ANDROID --project nasihun-one-verse`. A build without it works and sends nothing.
**A release built without it has no statistics:** look for the ⚠ line in the build output.

## Who is counted

| Where | What happens |
|---|---|
| Outside Europe | A notice is shown once. Counting starts when it is closed, unless "Turn off" is tapped |
| EEA, UK, Switzerland | Nothing is counted unless the person taps "Allow". Closing the question means no. The two buttons look the same, so neither is pushed |
| Time zone unknown | Same as Europe |

Europe is told by the phone's time zone, not its language: "English (UK)" is common in Pakistan. Everyone can turn it
off, or delete their data, in Settings › Privacy and statistics.

The time zone is looked at when the app starts and each time it comes to the front, so someone who was only told and
then travels to Europe is no longer counted, and is asked at the next start. One gap is left: Firebase starts with the
last setting before our code runs, so the first seconds of that first start in Europe can still be counted.

Never sent: a name, email or account, the advertising ID, notes, playlist names, search text.

## Events

| Event | When | Parameters |
|---|---|---|
| `screen_view` | A page, tab or sheet opens | `firebase_screen` |
| `recitation_start` | A recitation is heard | `surah`, `reciter`, `listen_mode`, `play_source` (saved, online), `load_ms` |
| `listened` | Every 5 minutes, and when the surah or reciter changes or the app is left | `surah`, `reciter`, `listen_mode`, `seconds`, and the same number as `value` |
| `recitation_error` | The player shows an error | `surah`, `reciter`, `message` |
| `download_done` | A surah is saved | `surah`, `reciter`, `megabytes` |
| `quran_download` | The complete Quran starts or goes on, waits for Wi-Fi, pauses, finishes | `state`, `reciter` |
| `share_made`, `share_failed` | The share studio | `format`, `to`, `ayahs`, `surah`, `reciter`; for a finished video also `background` (colour, video) |
| `setting_change` | Reciter, translation, script, listening mode or theme changes | `setting`, `choice` |
| `tap` | An icon button is tapped | `button`, `screen` |
| `app_update_card` | The update reminder on Home | `step` (shown, update, later, downloaded, restart, failed, store) |
| `notice_card` | The notice on Home, from the [admin panel](admin-panel.md). Shown is counted once for each notice | `step` (shown, tap, closed), `notice` (the notice's id) |
| `api_use` | The app is left | `api`, `calls`, `failed`, `average_ms` |

User properties: `reciter`, `translation`, `script`, `listen_mode`, `theme`. Firebase adds first opens, sessions, updates,
the phone model, the app version and the approximate area by itself, and for news from the panel `notification_receive`,
`notification_open`, `notification_dismiss` and `notification_foreground`; all of it only while the statistics are on.
Performance Monitoring times each JSON request, by address. Audio streams are not in it; `load_ms` shows how long a
recitation took to start. Give a sheet whose title has a name in it a `name:` (see `showOvSheet`), or every surah becomes
a screen of its own in the reports.

The reports are on the Analytics page of the [admin panel](admin-panel.md). It shows what is in this table in plain words.

## Set once in the Google Analytics console

1. The Analytics page of the panel offers to do this step with one button, "Switch them on". By hand: Admin › Custom
   definitions: add `surah`, `reciter`, `listen_mode`, `play_source`, `format`, `to`, `background`, `button`, `screen`,
   `setting`, `choice`, `api`, `message`, `state`, `step` and `notice` as event-scoped dimensions, the five user
   properties as user-scoped dimensions, and `seconds`, `load_ms`, `calls`, `failed`, `average_ms`, `megabytes` and
   `ayahs` as metrics. Reports show a parameter only from the day it is added; BigQuery has all of them without this.
2. Admin › Data collection: Google signals off, granular location and device data off.
3. Admin › Data retention: 14 months, or 2 months to keep less. Do not make `listened` a key event: Google
   [drops its `value`](https://firebase.google.com/docs/analytics/errors) then, and the hours listened are added up from it.
4. Firebase › Project settings › Integrations › BigQuery › Link: Analytics, Crashlytics and Performance. On the free
   plan BigQuery deletes each table after 60 days.

## Deleting someone's data

"Delete my data" turns the statistics off, clears the phone's part and adds the install's code to `deletions/` in
Firestore (`lib/data/deletion.dart`). If that does not work, the app offers an email to us with the code instead. It
works after "off" too: the app keeps the code on the phone (`stats_codes`). Google gives a new code each time someone
turns the statistics on again, so there can be several: one
request for each, or all in the email with commas between them. It also deletes the Firebase installation ID, which crash reports and speed data go by, if the phone is online.
Within 7 days: admin panel › Deletion requests › "Delete at Google". A code that came by email, or if the button does not
work: Google Analytics › Explore › User explorer › that code › delete. Now and then, press "Remove the finished ones":
nothing leaves that list by itself, and the policy says that we remove them. Google stops showing the data within
24 hours and removes it from its servers within 63 days. Crashlytics removes reports after 90 days and Performance after 60.
So the promise is "we ask within 7 days", never "it is gone in 7 days".

## Text to change with the release that has this

The final wording is in the files below. The app's notice, the policy, the Play listing and the Data safety answers must
keep saying the same thing: change one, check the others.

| Text | Where | Then |
|---|---|---|
| Privacy policy | `privacy-policy.html` and `lib/privacy-policy.html` | Copy the first to nasihun.com/privacy-policy, with the day's date |
| Play full description, English and Urdu | `PLAYSTORE_DEPLOY.md`, section 5 | Paste in Play Console with the release, not before |
| Data safety | Below, and `PLAYSTORE_DEPLOY.md`, section 7 | Fill in the form in Play Console |
| README | "Privacy" | Nothing |

What these texts must not say:

- **"Your settings stay on your phone":** the reciter, translation, script, listening mode and theme are sent.
- **"Your data is gone within 7 days":** we pass the request on within 7 days, and Google then needs up to 63 days.
- **"Everything is deleted on request":** the code in the request finds Analytics data only. Crash reports and speed
  measurements carry other codes and run out by themselves, after 90 and 60 days.
- **"Anonymous":** data under a random code is pseudonymous, and Google Play wants pseudonymous data declared.

**Play Console › Data safety:** data is collected, not shared; encrypted in transit; people can ask for deletion.

| Data type in the form | Collected | Shared | Required or optional | Purpose |
|---|---|---|---|---|
| Location › Approximate location (worked out from the IP address) | Yes | No | Optional | Analytics |
| App activity › App interactions | Yes | No | Optional | Analytics |
| App activity › Other actions (the reciter, translation, theme and so on that people choose) | Yes | No | Optional | Analytics |
| App info and performance › Crash logs | Yes | No | Optional | Analytics |
| App info and performance › Diagnostics | Yes | No | Optional | Analytics |
| Device or other IDs (the random codes of the install) | Yes | No | Optional | Analytics, Developer communications |

"Processed ephemerally" is No for each.

| Answer | Why | Google's page |
|---|---|---|
| Collected | Data an SDK sends off the phone counts, also under a random code | [Play: Data safety](https://support.google.com/googleplay/android-developer/answer/10787469) |
| Not shared | Sending data to a service provider that works for us is not sharing | The same page |
| Optional | Allowed only if everyone, in every region, can turn it off or say no. They can | The same page |
| Approximate location | Analytics works out the area from the masked IP address; Performance uses the IP address for the country. Play says a location worked out from an IP address must be declared | [Analytics](https://support.google.com/analytics/answer/11582702), [Firebase](https://firebase.google.com/docs/android/play-data-disclosure) |
| App interactions | Screen views and sessions, and our own events | Analytics, as above |
| Other actions | Play's examples include "dialog options"; `setting_change` sends what was chosen. Our own reading, on the safe side | Play, as above |
| Crash logs, Diagnostics | Crashlytics: stack traces and the state of the app and phone. Performance: request times, memory, processor | Firebase, as above |
| Device or other IDs | Play names the Firebase installation ID; there are also the app-instance ID, Crashlytics' own code, and the address for news (Cloud Messaging), which is why "Developer communications" is ticked | Play, Analytics and Firebase, as above |
| Encrypted in transit | HTTPS / TLS | Analytics and Firebase, as above |
| Deletion request | An in-app button or an email address is enough, even if some data runs out by itself | Play, as above |

These answers and the policy stay true only while:

- Google signals, Google Ads links and the account's "Google products & services" data sharing are off;
- Analytics keeps data for 14 months or less;
- BigQuery, once linked, deletes its tables after 60 days. The free plan does. On the paid plan, set the expiry by hand.

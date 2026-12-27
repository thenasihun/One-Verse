# Reciters, sources and Quran metadata

Everything One Verse uses for the Quran: the reciters, where each recording and its timings come from, and the
sources of the text, translations, tafseer, surah details, fonts and reciter profiles.

Taken from the app code (version 2.3.0+8) and checked against the live APIs on 2026-12-24. The reciter list
itself lives in `lib/data/catalog.dart`; if that file changes, update this one.

## 1. At a glance

| What | Count | Source |
|---|---|---|
| Reciter entries | 51 (47 people; Abdul Basit, Al-Husary and Al-Minshawi appear in more than one style) | Sections 2.1 to 2.5 |
| With word-by-word sync | 16 | Quran.com (12), GitHub timing projects (4) |
| With ayah sync | 31 | mp3quran.net timings (22), one audio file per ayah from AlQuran Cloud (9) |
| Full surah only, ayahs estimated | 4 | mp3quran.net |
| Translation voices | 8 languages | AlQuran Cloud |
| Arabic scripts | 5 | Quran.com |
| Text translations | 118 in 48 languages (list loaded live) | AlQuran Cloud |
| Tafseer books | 9 (4 Urdu, 3 English, 2 Arabic) | Quran.com |
| Surahs whose Quran.com timings do not fit | 16, by 7 reciters: 8 play Quran.com's file with QUL's timings, 8 another recording | Section 2.6 |
| Surahs and ayahs | 114 and 6,236 (86 Meccan, 28 Medinan) | Bundled file, same as AlQuran Cloud's list |

Defaults on first launch: reciter Mishary Alafasy, translation Saheeh International, Madani script.

Quran.com and mp3quran.net list all the recordings used from them as Hafs 'an 'Asim, which matches the Hafs
text shown. AlQuran Cloud does not state the reading.

### How the app chooses the audio

1. If the reciter has a full-surah source, the app plays that one file and follows the timings.
2. If that source has nothing for the surah and the reciter has an ayah-file edition, it plays the ayah files.
3. If there is neither, it says the reciter has no recording of this surah.
4. Recordings without timings get ayah positions estimated from the length of each ayah's text.
5. Translation audio is always one file per ayah.

## 2. Reciters

The number is the reciter's position in the app's list. Arabic names and countries are the ones QuranHub gives;
where it has no entry, the Arabic name is from mp3quran.net and the country is blank.

### 2.1 Quran.com recordings, word sync (12)

- **Audio:** `https://download.quranicaudio.com/` + folder + `1.mp3` to `114.mp3` (Saud Ash-Shuraym and Yasser Al-Dosari use
  three digits, `001.mp3`). The API returns the exact URL, so use that one.
- **Timings:** `https://api.qurancdn.com/api/qdc/audio/reciters/{QDC id}/audio_files?chapter={surah}&segments=true`
- **Exceptions:** 16 surahs whose timings do not fit the file; see 2.6.

| # | Reciter | Arabic name | Country | Style | App id | QDC id | Audio folder | Ayah-file fallback |
|---|---|---|---|---|---|---|---|---|
| 1 | Mishary Alafasy | مشاري العفاسي | Kuwait | Murattal | `ar.alafasy` | 7 | `qdc/mishari_al_afasy/murattal/` | `ar.alafasy` |
| 3 | Abdur-Rahman As-Sudais | عبدالرحمن السديس | Saudi Arabia | Murattal | `ar.abdurrahmaansudais` | 3 | `qdc/abdurrahmaan_as_sudais/murattal/` | `ar.abdurrahmaansudais` |
| 4 | Saud Ash-Shuraym | سعود الشريم | Saudi Arabia | Murattal | `ar.saoodshuraym` | 10 | `qdc/saud_ash-shuraym/murattal/` | `ar.saoodshuraym` |
| 5 | Yasser Al-Dosari | ياسر الدوسري | Saudi Arabia | Murattal | `ov.yasserdossari` | 97 | `quran/yasser_ad-dussary/` | — |
| 24 | Abdul Basit | عبدالباسط عبدالصمد | Egypt | Murattal | `ar.abdulbasitmurattal` | 2 | `qdc/abdul_baset/murattal/` | `ar.abdulbasitmurattal` |
| 25 | Abdul Basit | عبدالباسط عبدالصمد | Egypt | Mujawwad | `ar.abdulsamad` | 1 | `qdc/abdul_baset/mujawwad/` | `ar.abdulsamad` |
| 26 | Mahmoud Al-Husary | محمود خليل الحصري | Egypt | Murattal | `ar.husary` | 6 | `qdc/khalil_al_husary/murattal/` | `ar.husary` |
| 27 | Al-Husary | محمود خليل الحصري | Egypt | Teaching | `ov.husarymuallim` | 12 | `qdc/khalil_al_husary/muallim/` | — |
| 28 | Siddiq Al-Minshawi | محمد صديق المنشاوي | Egypt | Murattal | `ar.minshawi` | 9 | `qdc/siddiq_minshawi/murattal/` | `ar.minshawi` |
| 29 | Abu Bakr Ash-Shaatree | أبو بكر الشاطري | Yemen | Murattal | `ar.shaatree` | 4 | `qdc/abu_bakr_shatri/murattal/` | `ar.shaatree` |
| 30 | Hani Ar-Rifai | هاني الرفاعي | Saudi Arabia | Murattal | `ar.hanirifai` | 5 | `qdc/hani_ar_rifai/murattal/` | `ar.hanirifai` |
| 31 | Khalifa Al-Tunaiji | خليفة الطنيجي | United Arab Emirates | Murattal | `ov.tunaiji` | 161 | `qdc/khalifah_taniji/murattal/` | — |

### 2.2 mp3quran.net recordings with GitHub word timings (4)

- **Audio:** `https://cdn.mp3quran.net/audio/` + folder + `001.mp3` to `114.mp3`
- **its3li timings:** `https://its3li.github.io/quran-word-timings/data/muhammad-al-luhaidan/quran-com/{001-114}.json`
- **baklarrrr timings:** `https://baklarrrr.github.io/quran-timings/timings/{reciter}/{surah}.json`

| # | Reciter | Arabic name | Country | Style | App id | Timings from | Audio folder | Surahs timed | Surahs without timings |
|---|---|---|---|---|---|---|---|---|---|
| 2 | Maher Al-Muaiqly | ماهر المعيقلي | Saudi Arabia | Murattal | `ar.mahermuaiqly` | baklarrrr | `maher-muaiqly/r1/` | 105 | 2, 4, 6, 12, 40, 55, 79, 91, 102 |
| 6 | Muhammad Al-Luhaidan | محمد اللحيدان | Saudi Arabia | Murattal | `ov.luhaidan` | its3li | `muhammad-luhaidan/r1/` | 114 | — |
| 7 | Nasser Al-Qatami | ناصر القطامي | Saudi Arabia | Murattal | `ov.qatami` | baklarrrr | `nasser-qatami/r1/` | 106 | 2, 11, 51, 54, 85, 99, 102, 107 |
| 8 | Islam Sobhi | إسلام صبحي | — | Murattal | `ov.islamsobhi` | baklarrrr | `islam-sobhi/r1/` | 104 | 3, 4, 37, 39, 40, 45, 49, 54, 65, 79 |

For the surahs without timings, Maher Al-Muaiqly falls back to the AlQuran Cloud edition `ar.mahermuaiqly`.
Nasser Al-Qatami and Islam Sobhi have no fallback, so the app reports no recording (see section 7).

### 2.3 mp3quran.net recordings with ayah timings (22)

- **Audio:** `https://cdn.mp3quran.net/audio/` + folder + `001.mp3` to `114.mp3`
- **Timings:** `https://www.mp3quran.net/api/v3/ayat_timing?surah={surah}&read={timing id}`
- **Exceptions:** Idrees Abkar's surahs 63 and 65 play another recording; see 2.6.

| # | Reciter | Arabic name | Country | Style | App id | Timing id (`read`) | Audio folder |
|---|---|---|---|---|---|---|---|
| 9 | Saad Al-Ghamdi | سعد الغامدي | Saudi Arabia | Murattal | `ov.saadghamdi` | 30 | `saad-ghamdi/r1/` |
| 10 | Khalid Al-Jaleel | خالد الجليل | Saudi Arabia | Murattal | `ov.khalidjaleel` | 20 | `khalid-jalil/r1/` |
| 11 | Idrees Abkar | إدريس أبكر | — | Murattal | `ov.idreesabkar` | 12 | `idrees-abkar/r1/` |
| 12 | Fares Abbad | فارس عباد | Yemen | Murattal | `ov.faresabbad` | 81 | `fares-abbad/r1/` |
| 13 | Mansour Al-Salimi | منصور السالمي | Saudi Arabia | Murattal | `ov.mansoursalimi` | 245 | `mansour-salimi/r1/` |
| 14 | Wadee Al-Yamani | وديع اليمني | Yemen | Murattal | `ov.wadeeyamani` | 219 | `wadee-yamani/r1/` |
| 15 | Ahmed Al-Nufais | أحمد النفيس | Kuwait | Murattal | `ov.ahmadnufais` | 259 | `ahmad-nufais/r1/` |
| 17 | Abdullah Al-Juhany | عبدالله عواد الجهني | Saudi Arabia | Murattal | `ov.juhany` | 62 | `abdullah-juhani/r1/` |
| 18 | Bandar Baleela | بندر بليله | Saudi Arabia | Murattal | `ov.bandarbaleela` | 217 | `bandar-baleela/r1/` |
| 19 | Salah Bukhatir | صلاح بو خاطر | United Arab Emirates | Murattal | `ov.bukhatir` | 46 | `salah-bukhatir/r1/` |
| 20 | Ali Jaber | علي جابر | Saudi Arabia | Murattal | `ov.alijaber` | 76 | `ali-jaber/r1/` |
| 21 | Raad Al-Kurdi | رعد محمد الكردي | — | Murattal | `ov.raadkurdi` | 221 | `raad-kurdi/r1/` |
| 41 | Abdulrahman Al-Ossi | عبدالرحمن العوسي | Saudi Arabia | Murattal | `ov.ossi` | 225 | `abdulrahman-oosi/r1/` |
| 42 | Salah Al-Budair | صلاح البدير | Saudi Arabia | Murattal | `ov.budair` | 43 | `salah-budair/r1/` |
| 43 | Abdulmohsen Al-Qasim | عبدالمحسن القاسم | Saudi Arabia | Murattal | `ov.qasim` | 67 | `abdulmohsen-qasim/r1/` |
| 45 | Mustafa Ismail | مصطفى إسماعيل | Egypt | Mujawwad | `ov.mustafaismail` | 288 | `mustafa-ismail/r2/` |
| 46 | Mahmoud Ali Al-Banna | محمود علي البنا | Egypt | Mujawwad | `ov.banna` | 122 | `mahmoud-banna/r2/` |
| 47 | Muhammad Al-Tablawi | محمد الطبلاوي | Egypt | Murattal | `ov.tablawi` | 106 | `muhammad-tablawi/r1/` |
| 48 | Abdullah Khayyat | عبدالله خياط | Saudi Arabia | Murattal | `ov.khayyat` | 61 | `abdullah-khayyat/r1/` |
| 49 | Sahl Yassin | سهل ياسين | Saudi Arabia | Murattal | `ov.sahlyassin` | 32 | `sahl-yassin/r1/` |
| 50 | Nabil Ar-Rifai | نبيل الرفاعي | Saudi Arabia | Murattal | `ov.nabilrifai` | 87 | `nabil-rifai/r1/` |
| 51 | Abdulwadud Haneef | عبدالودود حنيف | Saudi Arabia | Murattal | `ov.haneef` | 71 | `abdulwadood-haneef/r1/` |

### 2.4 mp3quran.net recordings, ayahs estimated (4)

Same audio address as 2.3. The app has no timing id for these four, but mp3quran.net now lists one for each (see
section 7).

| # | Reciter | Arabic name | Country | Style | App id | Audio folder | Timing id now on mp3quran |
|---|---|---|---|---|---|---|---|
| 16 | Bader Al-Turki | بدر التركي | Saudi Arabia | Murattal | `ov.badrturki` | `badr-turki/r1/` | 254 |
| 22 | Muhammad Al-Mohaisany | محمد المحيسني | — | Murattal | `ov.muhaisany` | `muhammad-muhaisni/r1/` | 108 |
| 23 | Yasser Al-Qurashi | ياسر القرشي | Egypt | Murattal | `ov.yasserqurashi` | `yasser-qurashi/r1/` | 93 |
| 44 | Hatem Farid Al-Waer | حاتم فريد الواعر | Egypt | Murattal | `ov.hatemfarid` | `hatem-waer/r1/` | 163 |

### 2.5 AlQuran Cloud, one file per ayah (9)

- **Audio:** `https://cdn.islamic.network/quran/audio/{bitrate}/{edition}/{ayah number 1-6236}.mp3`
- **URL list:** `https://api.alquran.cloud/v1/surah/{surah}/{edition}`

| # | Reciter | Arabic name | Country | Style | App id = edition | Bitrate |
|---|---|---|---|---|---|---|
| 32 | Al-Husary | محمود خليل الحصري | Egypt | Mujawwad | `ar.husarymujawwad` | 128 kbps |
| 33 | Al-Minshawi | محمد صديق المنشاوي | Egypt | Mujawwad | `ar.minshawimujawwad` | 64 kbps |
| 34 | Ahmed Al-Ajamy | أحمد بن علي العجمي | Saudi Arabia | Murattal | `ar.ahmedajamy` | 128 kbps |
| 35 | Ali Al-Hudhaify | علي بن عبدالرحمن الحذيفي | Saudi Arabia | Murattal | `ar.hudhaify` | 128 kbps |
| 36 | Muhammad Ayyoub | محمد أيوب | Saudi Arabia | Murattal | `ar.muhammadayyoub` | 128 kbps |
| 37 | Muhammad Jibreel | محمد جبريل | Egypt | Murattal | `ar.muhammadjibreel` | 128 kbps |
| 38 | Abdullah Basfar | عبد الله بصفر | Saudi Arabia | Murattal | `ar.abdullahbasfar` | 192 kbps |
| 39 | Ibrahim Al-Akhdar | إبراهيم الأخضر | Saudi Arabia | Murattal | `ar.ibrahimakhbar` | 32 kbps |
| 40 | Ayman Suwaid | أيمن سويد | Syria | Teaching | `ar.aymanswoaid` | 64 kbps |

### 2.6 Surahs that play a different recording or other timings (16)

Some recordings do not match their timings, or are not entirely by the named reciter. They are set with `replaced:` in
`lib/data/catalog.dart`: another recording of the same reciter.

For 8 of them, QUL (Tarteel's Quranic Universal Library) has word timings made for Quran.com's file as it is now. Those
surahs are also `hosted:`: they play Quran.com's file word by word, with QUL's timings from our data site,
`https://nasihun-one-verse-data.web.app/timings/{app id}/{surah}.json` (`tool/qul/site.mjs`, in Quran.com's shape). Both
timings were checked on the file on 2026-12-27: the share of ayah ends that fall in a pause, from 20 ms loudness frames,
where a pause is 120 ms or longer below the 15th percentile + 3 dB. QUL's: 98–100%. Quran.com's: 40–86%.

| Reciter | Surah | Ayah ends in a pause, QUL's timings | Quran.com's timings |
|---|---|---|---|
| Abdur-Rahman As-Sudais | 3 | 98.5% | 85.9% |
| Abdur-Rahman As-Sudais | 5 | 98.3% | 71.4% |
| Abdur-Rahman As-Sudais | 28 | 97.7% | 82.8% |
| Abu Bakr Ash-Shaatree | 10 | 100% | 53.7% |
| Abu Bakr Ash-Shaatree | 17 | 100% | 60.0% |
| Abu Bakr Ash-Shaatree | 59 | 100% | 60.9% |
| Khalifa Al-Tunaiji | 72 | 100% | 74.1% |
| Abdul Basit (Murattal) | 2 | 100% | 40.4% |

QUL ends 28:1 (ta sin mim) at 2.3 s; it is recited until 6.7 s, so `tool/qul/timings.json` corrects it by hand. The scores
and the corrections are kept there. For the other 8 (Sudais 4 and 29, Dosari 50 and 92, Rifai 16, Tunaiji 10, Idrees Abkar
63 and 65) QUL's timings end where Quran.com's file does not, or the file has another voice, so they keep the recording below.

| Reciter | Surahs | Problem | Plays instead |
|---|---|---|---|
| Abdur-Rahman As-Sudais | 3, 4, 5, 28, 29 | Quran.com's file changed after it was timed | 4, 29: mp3quran.net, `abdulrahman-sudais/r1/`, timing id 54. 3, 5, 28: QUL's timings; this recording when they cannot be had |
| Yasser Al-Dosari | 50, 92 | Same | mp3quran.net, `yasser-dosari/r1/`, timing id 92 |
| Abu Bakr Ash-Shaatree | 10, 17, 59 | Same, drifting by up to 5 s | QUL's timings; mp3quran.net, `abubakr-shatri/r1/`, timing id 4, when they cannot be had |
| Hani Ar-Rifai | 16 | Same, drifting by up to 10 s | mp3quran.net, `hani-rifai/r1/`, timing id 89 |
| Khalifa Al-Tunaiji | 10, 72 | Same | 10: mp3quran.net, `khalifa-tunaiji/r1/`, timing id 24. 72: QUL's timings; this recording when they cannot be had |
| Abdul Basit (Murattal) | 2 | Same | QUL's timings; AlQuran Cloud ayah files, `ar.abdulbasitmurattal`, when they cannot be had. mp3quran.net's copy is only 32 kbps |
| Idrees Abkar | 63, 65 | 63:8, 63:9 and parts of 65:2 and 65:6 are in another reciter's voice | QuranicAudio, `idrees_abkar/063.mp3` and `065.mp3` (32 kbps), with the ayah times below |

The 8 with QUL's timings have word sync; the other 8 have ayah sync. When the data site cannot be reached and the phone has
not kept QUL's timings yet, a surah of the 8 plays the recording in the table, with ayah sync, and cannot be saved until the
site answers. So a surah that played before still plays.

Each recording of a surah has its own name in the phone's files and caches: `3` is Quran.com's file with Quran.com's
timings, `3_q1` with QUL's, `3_r2` the other recording (`Reciter.recordingName`), so a file is never played with another
one's timings. A saved copy of a recording that is not the one chosen now is no longer counted as saved when the app starts
(the surah can be saved again); its file is kept as a played one, so it still plays offline when it is needed. Saved ayah
files of Abdul Basit's surah 2 are deleted.

The admin panel's page "Reciters, translations and tafseer" can choose another of these recordings for any of the 16, and
hide a reciter, without an app update (`board/catalog`, [admin-panel.md](admin-panel.md#reciters-translations-and-tafseer)).

Ayah times for Idrees Abkar's two surahs, in milliseconds. No API has them; they were measured on these files and are
kept in `catalog.dart`. Each ayah starts where the one before it ends.

| Surah | File | Ayah 1 starts | Ayahs end at |
|---|---|---|---|
| 63 | `https://download.quranicaudio.com/quran/idrees_abkar/063.mp3` | 3767 | 27377, 46738, 59179, 97421, 116542, 137704, 164870, 194100, 225700, 261122, 288200 |
| 65 | `https://download.quranicaudio.com/quran/idrees_abkar/065.mp3` | 3940 | 62672, 103710, 126790, 168160, 192387, 250560, 289223, 315142, 323861, 345380, 417017, 458300 |

How they were found (2026-12-24): the real length of all 1,368 Quran.com files was compared with the end of their
timings. Files that differed were checked for a pause at each ayah boundary. The replacements were checked the same
way and are within half a second.

Idrees Abkar's voice was compared by speaker model on one sample from each of 6,221 ayahs (all that last 2 s or more).
Only 63:8, 63:9, 65:2 and 65:6 matched the other voice. A passage of a few seconds inside a long ayah can be missed
this way. His surah 8 from about ayah 41 scored lower than the rest without matching the other voice; it was listened to
on 2026-12-24 and is fine, so it is unchanged.

## 3. Translation voices (9)

Same addresses as 2.5. Each voice is paired with the text translation the app shows alongside it.

| Language | Voice | Audio edition | Bitrate | Translation text it is paired with |
|---|---|---|---|---|
| English | Ibrahim Walk | `en.walk` | 192 kbps | `en.sahih` |
| Urdu | Shamshad Ali Khan | `ur.khan` | 64 kbps | `ur.jalandhry` |
| French | Youssouf Leclerc | `fr.leclerc` | 128 kbps | `fr.hamidullah` |
| Russian | Elmir Kuliev | `ru.kuliev-audio` | 128 kbps | `ru.kuliev` |
| Persian | Fooladvand | `fa.hedayatfarfooladvand` | 40 kbps | `fa.fooladvand` |
| Chinese | Chinese | `zh.chinese` | 128 kbps | `zh.jian` |
| Uzbek | Muhammad Sodik | `uz.sodik-audio` | 128 kbps | `uz.sodik` |
| Turkish | Diyanet Vakfı | `tr.vakfi-audio` | 128 kbps | `tr.vakfi` |
| Bengali | mp3quran.net (voice not named) | `bn.mp3quran` | 128 kbps | `bn.bengali` |

`bn.mp3quran` is not on AlQuran Cloud: its ayah files come from
`https://cdn.mp3quran.net/translation/bn/{sss}/{sss}-{aaa}.mp3` (`ayahFilePatterns` in `catalog.dart`). 112
surahs: 37:126 and 43:51 return 404, so surahs 37 and 43 are left out. The source does not say which Bengali
translation the voice reads; it is shown with `bn.bengali`.

### 3.1 Recordings with the meaning inside (Arabic, then the translation)

| Recording | id | Source | Surahs | Sync |
|---|---|---|---|---|
| Sudais & Shuraim with Urdu | `ov.sudaisshuraimurdu` | QuranicAudio `sudais_and_shuraim_with_urdu/` | 95 | Full surah, ayahs estimated |
| Hausa Translation (Arabic reciter not named) | `ov.hausa` | `https://cdn.mp3quran.net/translation/ha/{sss}{aaa}.mp3`, 192 kbps | 114 | Ayah sync (one file per ayah) |

Searched in December 2026 and not added:

| Language | Found | Why not |
|---|---|---|
| Hindi | archive.org `hindi-meal` (Sudais), `quranarabichindimp3` (Minshawi), copies of them | Anonymous uploads, no licence, one carries another site's name in every file |
| Tamil | archive.org `alafasy-pj` (Alafasy with P. Jainul Abideen, 114 surahs, all files answer) | Third-party upload, no licence: Farhan to decide |
| Telugu | archive.org `telugumeal` (113 surahs, WMA) | Anonymous upload, WMA |
| Yoruba | 39 surahs on archive.org | Incomplete, origin unknown |
| Bengali (Alafasy with Bangla) | archive.org `AlQuranWithBengaliBanglaTranslation-ReciterMisharyRashidAl-Afasy` (114, by its producer) | Long Arabic file names would need a 114-name list; possible later |

AlQuran Cloud has no audio in Bengali, Hindi, Tamil, Telugu, Hausa or Yoruba, and no Telugu or Yoruba text.

## 4. Text and metadata

### 4.1 Arabic text

Source: `https://api.quran.com/api/v4/verses/by_chapter/{surah}?words=true&word_fields=...`. Every script comes
split into the same word positions, which is what makes word highlighting line up.

| Script in the app | API field | Font |
|---|---|---|
| Madani (default) | `text_qpc_hafs` | UthmanicHafs1 Ver18 |
| IndoPak | `text_indopak` | IndoPak Nastaleeq v4.2.1 |
| Tajweed colours | `text_uthmani_tajweed` | Amiri Quran |
| Uthmani | `text_uthmani` | Amiri Quran |
| Simple | `text_imlaei` | Scheherazade New |

Also kept for each ayah: ayah number, Mushaf page and juz.

### 4.2 Surah details

`assets/data/surahs.json`, bundled in the app: number, Arabic name, English name, English meaning, number of ayahs,
and Meccan or Medinan. It is identical to `https://api.alquran.cloud/v1/surah`.

### 4.3 Translations

- **List:** `https://api.alquran.cloud/v1/edition?format=text&type=translation`
- **Text:** `https://api.alquran.cloud/v1/surah/{surah}/{edition}`
- **Offered first:** `en.sahih` (Saheeh International), `en.asad` (Muhammad Asad), `ur.jalandhry` (Fateh Muhammad
  Jalandhry)

Urdu is shown in Noto Nastaliq Urdu. Noto Naskh Arabic is also bundled for translations.

### 4.4 Tafseer

Source: `https://api.qurancdn.com/api/qdc/tafsirs/{id}/by_ayah/{surah}:{ayah}`

| Id | Book | Author | Language |
|---|---|---|---|
| 160 | Tafsir Ibn Kathir (default for Urdu) | Hafiz Ibn Kathir | Urdu |
| 159 | Bayan ul Quran | Dr. Israr Ahmad | Urdu |
| 818 | Tazkir ul Quran | Maulana Wahiduddin Khan | Urdu |
| 157 | Fi Zilal al-Quran | Sayyid Qutb | Urdu |
| 169 | Ibn Kathir, Abridged (default for English and other languages) | Hafiz Ibn Kathir | English |
| 168 | Ma'arif al-Qur'an | Mufti Muhammad Shafi | English |
| 817 | Tazkirul Quran | Maulana Wahiduddin Khan | English |
| 16 | Tafsir al-Muyassar (default for Arabic) | King Fahd Complex | Arabic |
| 91 | Tafsir al-Sa'di | Abdur-Rahman al-Sa'di | Arabic |

### 4.5 Reciter profiles

Source: `https://api.quranhub.com/v1/edition/format/audio` (QuranHub, by Misraj AI). The app reads the Arabic name,
country, short English biography and photo. The biographies are not copied here because QuranHub's data terms are
not stated.

| # | Reciter | QuranHub id | Photo |
|---|---|---|---|
| 1 | Mishary Alafasy | `ar.alafasy.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/alafasy.jpeg) |
| 2 | Maher Al-Muaiqly | `ar.mahermuaiqly.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/maher-al-muaiqly.jpeg) |
| 3 | Abdur-Rahman As-Sudais | `ar.abdurrahmaansudais.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdurrahmaan-as-sudais.jpeg) |
| 4 | Saud Ash-Shuraym | `ar.saoodshuraym.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/saood-bin-ibraaheem-ash-shuraym.jpeg) |
| 5 | Yasser Al-Dosari | `ar.yasseraldossari.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/yasser-al-dosari.jpeg) |
| 6 | Muhammad Al-Luhaidan | `ar.muhammadalluhaidan.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/muhammad-al-luhaidan.jpeg) |
| 7 | Nasser Al-Qatami | `ar.nasseralqatami.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/nasser-al-qatami.jpeg) |
| 8 | Islam Sobhi | — | none, shows initials |
| 9 | Saad Al-Ghamdi | `ar.ghamdi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/saad-al-gamidi.jpeg) |
| 10 | Khalid Al-Jaleel | `ar.khalidaljalil.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/khalid-al-jalil.jpeg) |
| 11 | Idrees Abkar | — | none, shows initials |
| 12 | Fares Abbad | `ar.faresabbad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/fares-abbad.jpeg) |
| 13 | Mansour Al-Salimi | `ar.mansouralsalmi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mansour-al-salmi.jpeg) |
| 14 | Wadee Al-Yamani | `ar.wadeealyamani.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/wadee-al-yamani.jpeg) |
| 15 | Ahmed Al-Nufais | `ar.ahmadalnufais.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/ahmad-alnufais.jpeg) |
| 16 | Bader Al-Turki | `ar.badralturki.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/badr-al-turki.jpeg) |
| 17 | Abdullah Al-Juhany | `ar.abdullahawadaljuhani.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdullah-awad-al-juhany.jpeg) |
| 18 | Bandar Baleela | `ar.bandarbaleela.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/bandar-baleela.jpeg) |
| 19 | Salah Bukhatir | `ar.salahbukhatir.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/salah-bukhatir.jpeg) |
| 20 | Ali Jaber | `ar.alijaber.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/ali-jaber.jpeg) |
| 21 | Raad Al-Kurdi | — | none, shows initials |
| 22 | Muhammad Al-Mohaisany | — | none, shows initials |
| 23 | Yasser Al-Qurashi | `ar.yasseralqurashi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/yasser-al-qurashi.jpeg) |
| 24 | Abdul Basit | `ar.abdulbasitmurattal.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdul-basit-abdul-samad.jpeg) |
| 25 | Abdul Basit (Mujawwad) | `ar.abdulsamad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdul-basit-abdul-samad.jpeg) |
| 26 | Mahmoud Al-Husary | `ar.husary.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mahmoud-khalil-al-husary.jpeg) |
| 27 | Al-Husary (Teaching) | `ar.husary.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mahmoud-khalil-al-husary.jpeg) |
| 28 | Siddiq Al-Minshawi | `ar.minshawi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/muhammad-siddiq-al-minshawi.jpeg) |
| 29 | Abu Bakr Ash-Shaatree | `ar.shaatree.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abu-bakr-ash-shaatree.jpeg) |
| 30 | Hani Ar-Rifai | `ar.hanirifai.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/hani-rifai.jpeg) |
| 31 | Khalifa Al-Tunaiji | `ar.khalifaaltunaiji.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/khalifa-al-tunaiji.jpeg) |
| 32 | Al-Husary (Mujawwad) | `ar.husarymujawwad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mahmoud-khalil-al-husary.jpeg) |
| 33 | Al-Minshawi (Mujawwad) | `ar.minshawimujawwad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/muhammad-siddiq-al-minshawi.jpeg) |
| 34 | Ahmed Al-Ajamy | `ar.ahmedajamy.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/ahmed-ibn-ali-al-ajamy.jpeg) |
| 35 | Ali Al-Hudhaify | `ar.hudhaify.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/hudhaify.jpeg) |
| 36 | Muhammad Ayyoub | `ar.muhammadayyoub.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/muhammad-ayyoub.jpeg) |
| 37 | Muhammad Jibreel | `ar.muhammadjibreel.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/muhammad-jibreel.jpeg) |
| 38 | Abdullah Basfar | `ar.abdullahbasfar.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdullah-basfar.jpeg) |
| 39 | Ibrahim Al-Akhdar | `ar.ibrahimakhdar.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/ibrahim-akhdar.jpeg) |
| 40 | Ayman Suwaid (Teaching) | `ar.aymanswoaid.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/ayman-sowaid.jpeg) |
| 41 | Abdulrahman Al-Ossi | `ar.abdulrahmanaloosi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdulrahman-aloosi.jpeg) |
| 42 | Salah Al-Budair | `ar.salahalbudair.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/salah-al-budair.jpeg) |
| 43 | Abdulmohsen Al-Qasim | `ar.abdulmohsenalqasim.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdulmohsen-al-qasim.jpeg) |
| 44 | Hatem Farid Al-Waer | `ar.hatemfarid.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/hatem-farid.jpeg) |
| 45 | Mustafa Ismail (Mujawwad) | `ar.mustafaismailmujawwad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mustafa-ismail.jpeg) |
| 46 | Mahmoud Ali Al-Banna (Mujawwad) | `ar.mahmoudalialbannamujawwad.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mahmoud-ali-al-banna.jpeg) |
| 47 | Muhammad Al-Tablawi | `ar.mohamedtablawi.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/mohamed-tablawi.jpeg) |
| 48 | Abdullah Khayyat | `ar.abdullahkhayat.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdullah-khayat.jpeg) |
| 49 | Sahl Yassin | `ar.sahlyasin.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/sahl-yasin.jpeg) |
| 50 | Nabil Ar-Rifai | `ar.nabilarrifai.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/nabil-ar-rifai.jpeg) |
| 51 | Abdulwadud Haneef | `ar.abdulwadoodhaneef.hafs` | [link](https://quranhub.b-cdn.net/quran/images/reciters/abdul-wadood-haneef.jpeg) |

### 4.6 Offline copies

Text, translations, timings and profiles are cached on the phone. They stay usable for at least 30 days and
refresh on Wi-Fi once they are more than 3 days old.

## 5. Source summary

| Source | Used for |
|---|---|
| [Quran.com / Quran Foundation](https://quran.foundation) | Arabic text, 12 reciters' word timings, tafseer, Hafs and IndoPak fonts |
| [QuranicAudio](https://quranicaudio.com) | Audio files for those 12 reciters, and Idrees Abkar's surahs 63 and 65 |
| [mp3quran.net](https://mp3quran.net) | Audio for 30 reciters, ayah timings for 22; also audio and timings for 13 surahs of 5 Quran.com reciters (2.6); the Bengali voice and the Hausa recording (`api.mp3quran.net/v4/spoken-translations`) |
| [AlQuran Cloud](https://alquran.cloud) (Islamic Network) | Ayah files for 9 reciters, ayah-file fallback for others, translation voices, translations, surah list |
| [its3li/quran-word-timings](https://github.com/its3li/quran-word-timings) | Word timings for Muhammad Al-Luhaidan |
| [baklarrrr/quran-timings](https://github.com/baklarrrr/quran-timings) | Word timings for Maher Al-Muaiqly, Nasser Al-Qatami and Islam Sobhi |
| [QuranHub](https://qurani.ai) (Misraj AI) | Reciter photos, countries and biographies |
| [King Fahd Complex](https://qurancomplex.gov.sa) | Origin of the Madani Hafs text and font |

## 6. Licences and terms

| Source | Terms | Status |
|---|---|---|
| Quran Foundation | Developer Terms: credit required; offline copies only through Content Sync, refreshed every 7 days | **Open.** The app caches the public API for 30 days (`TODO.md`, item 1) |
| QuranHub | Code is non-commercial; terms for the data and photos are not stated | **Open.** Needs written permission (item 3) |
| baklarrrr/quran-timings | No licence file | **Open.** Ask the author (item 4) |
| its3li/quran-word-timings | CC0 1.0, public domain | Clear |
| AlQuran Cloud | Free to use, credit expected | Credited in About |
| mp3quran.net | Public API, free with credit | Credited in About |
| QuranicAudio | Credit the reciters and the site | Credited in About |
| Amiri Quran, Scheherazade New, Noto fonts | SIL Open Font License | Clear |

The recitations belong to their reciters and publishers. The terms of the four audio and text services come from
the earlier research in `datasets.md` and `quran-foundation-api.md`; they were not read again for this file.

## 7. Found while checking

1. **The four reciters in 2.4 now have ayah timings on mp3quran.net.** Surahs 1, 2, 36, 67 and 114 returned every
   ayah for all four, on the same audio folder the app plays. Adding the ids as `read:` in `catalog.dart` should
   give them ayah sync. Listen to a few surahs first: accuracy was not checked.
2. **Nasser Al-Qatami:** the app reports no recording for 8 surahs (2, 11, 51, 54, 85, 99, 102, 107), but the audio
   is on mp3quran.net. Only the word timings are missing.
3. **Islam Sobhi:** the same is true for surahs 3, 4, 49, 54 and 79. Surahs 37, 39, 40, 45 and 65 really are missing,
   and mp3quran.net redirects those links to Al-Minshawi, so do not play them under Islam Sobhi's name.

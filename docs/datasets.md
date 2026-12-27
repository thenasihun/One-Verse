# Datasets: what the app uses, and what was checked for moods and topics

For each source: what it contains, how it was made or listed, its licence or terms, and what it is (or could
be) used for in One Verse. Checked on 2026-11-13. Counts come from the sources' own pages or live calls.

---

## 1. In use in the app today

| # | Source | What the app takes from it | How the data was made | Licence or terms | Open issue |
|---|---|---|---|---|---|
| 1 | **Quran.com / Quran Foundation** public API (`api.quran.com/api/v4`, `api.qurancdn.com/api/qdc`) | Word-by-word Quran text in five scripts (QPC Hafs, IndoPak, Uthmani, Tajweed, Imlaei), word timings (QDC) for the Quran.com reciters, full-surah audio links, and 9 tafseer books | The text goes back to the King Fahd Complex and Tanzil, prepared and checked by Quran.com. For the word timestamps, QUL's credits name Collin Fair for the original data. The tafseers are published works, digitised. | Quran Foundation Developer Terms: offline copies only through Content Sync, refreshed every 7 days; credit "Quran data provided by Quran Foundation" | TODO 1 and 2 |
| 2 | **AlQuran Cloud** (`api.alquran.cloud`, `cdn.islamic.network`) | 100+ translations in 40+ languages, ayah-by-ayah recitations, and translation audio (Urdu, English, French, Russian, Persian, Chinese, Uzbek, Turkish) | A free API by Islamic Network that credits Tanzil for many of its translations. The ayah audio is one file per ayah, as on EveryAyah (not checked in detail). | Free to use; credit expected | None known |
| 3 | **mp3quran.net** (`mp3quran.net/api/v3`) | Full-surah audio for 26 reciters, and ayah timestamps (`ayat_timing`) for 22 of them | The mp3quran team publishes the recordings. The timings are ayah start and end times that they marked for each recording. | Public API, free use with credit | 4 reciters have no timings (TODO 34) |
| 4 | **QuranHub** (Misraj AI) | Reciter photos, countries and short biographies | Collected by Misraj AI | Code: non-commercial licence; data and photo terms are not stated | TODO 3 |
| 5 | **QuranicAudio** (`download.quranicaudio.com`) | Full-surah audio files behind Quran.com recitations | A collection of famous recitations | Credit the reciters and the site | None known |
| 6 | **its3li/quran-word-timings** (GitHub) | Word timings for Muhammad Al-Luhaidan | A community project; the method is in its README (not verified here) | See its repository | Check the licence along with TODO 4 |
| 7 | **baklarrrr/quran-timings** (GitHub) | Word timings for Maher Al-Muaiqly, Nasser Al-Qatami and Islam Sobhi | A community project. Some ayahs are left untimed (`leftOut`) and stay unlit. | **No licence file** | TODO 4 |

---

## 2. Checked for the mood and topic feature

### 2.1 QUL: Quranic Universal Library (Tarteel), `qul.tarteel.ai`, the best candidate

QUL is a library of downloadable Quran datasets (SQLite, JSON, CSV) for packaging inside your own app; there is
no API. QUL says most of its resources were "created or curated by the community, not Tarteel". Contributors it
names include Tanzil, Quran.com, the King Fahd Complex, QuranWBW.com, Dr. Kais Dukes (Quran morphology) and
Greentech Apps Foundation. It warns that the data "may contain errors". A download needs a free QUL login. Each
resource has its own Licence tab, which loads only in a browser, so read it before shipping that resource
(TODO 6).

| QUL resource | Size | How it was made or listed | Use in One Verse |
|---|---|---|---|
| **Ayah Topics** (resource 45) | 3,158 topics | Three kinds. **Ontology topics** come from the Quranic Arabic Corpus ontology (300 concepts, 350 relations), built on traditional analysis, the hadith and the tafseer of Ibn Kathir. **Thematic topics** come from the index of *The Clear Quran* translation (Dr. Mustafa Khattab), in three themes: Doctrine, Stories and The Unseen. **General topics** are a broader list. | **Topics** for mood and topic browsing (TODO 19) |
| Topic sizes checked | — | Paradise 154 ayahs · Grave 12 · Day of Resurrection 50, Resurrection 130, Last Day 26 · Mountains 50 · Travel 29, Traveller 14 · Death 115 · Patience 87, patience in adversity 49 · Mercy 32 · Fear 90 · Hope 7 · Rain 44 · Sea and Night: several sub-topics · Anxiety 1 · Grief 1 · Gratitude and Sorrow: none | Good for places and themes; too thin for **moods** |
| **Ayah theme** (resource 62) | 1,049 themes, English | A short summary of what each passage is about, with the ayah range it covers | Passage headings in the reader (TODO 27) |
| **Similar ayahs** (resource 74) | 4,001 ayahs | Computed by word overlap: "matches 4 words with 50% coverage, similarity score 80" | "Similar ayahs" in the tafseer sheet (TODO 29) |
| **Mutashabihat ul Quran** (resource 73) | 5,278 phrases | Repeated phrases, with every ayah each appears in | Memorise mode (TODO 28) |
| **Surah information** | 9 languages, including Urdu | Descriptions of each surah: revelation, core themes, key topics | Surah introduction (TODO 26) |
| **Word-by-word translations** | 22 | From QuranWBW.com and others | Tap a word for its meaning (TODO 20) |
| **Segmented audio** | 131 recitations | Audio with ayah and word timestamps | Timings for more reciters (TODO 34) |
| Tafsirs | 115 (35 short, 80 detailed) | Published tafseers, with ayah grouping | More tafseer books |

### 2.2 Other sources checked

| Source | What it is | How it was made | Licence | Verdict |
|---|---|---|---|---|
| **Quranic Arabic Corpus ontology** (`corpus.quran.com`, Dr. Kais Dukes, University of Leeds) | 300 concepts such as Paradise and Hell, with the ayahs for each | Hand-built from hadith and the tafseer of Ibn Kathir, plus named-entity tagging | GNU GPL and the corpus terms of use (2010 announcement; check the current terms) | Already inside QUL's ontology topics; take it from QUL |
| **AlfaazPlus/QuranAppTopicsCMS** (GitHub) | SQLite: about 2.5k topics, 3.5k titles, 1.7k relations, 31k topic-to-ayah links | The source is not stated; it has ontology and thematic flags like QUL's | The app using it (QuranApp) is GPL-3.0; the database licence is not stated | Looks close to QUL topics; prefer QUL, the documented source |
| **talhamahamud/Quran-Index** (GitHub) | Verses "structured by topics and surah" | Not documented | None shown | Not usable without documentation |
| **ymorsi7/QuranicSentiment** (GitHub) | All 6,236 ayahs in 6 emotions: joyful, peaceful, angry, fearful, remorseful, reflective | Emotion-word dictionaries with VADER and TextBlob, which are automatic sentiment tools made for English social media; no scholarly review mentioned | MIT | **Not recommended**: automatic labels are not right for the Quran |
| **ELQV: Emotionally-Labeled Quran Verses** ([GitHub](https://github.com/Arwaalmrzoqi/ELQV); Almarzoqi and Alsuhaibani, *Journal of King Saud University CIS* 37, 2025) | 2,100 ayahs (2,087 different ones) in 4 emotions: fear 675, joy 589, anger 495, sadness 341. `ELQVv2.csv` adds 7 English translations | Ayahs chosen with the *Encyclopedia of Thematic Interpretation of Quranic Studies*; labelled by 24 specialists with PhDs in Islamic law or Arabic linguistics; 4 ayahs have conflicting labels | CC0 1.0 | The best scholarly dataset, but a label is the emotion **in** the ayah, not what to read when you feel it (44:22, a prophet's complaint about his people, is "sadness"; 55:13 is "anger"). Use as a pool, not as the list |
| **Kaggle: Quranic Thematic & Emotional Annotation Dataset** (Ghulam Muhammad Nabeel, January 2026) | All 6,236 ayahs with Arabic, Urdu and English, plus tags, a category, an emotion and a context. Emotions include Fear, Awe, Hope, Determination, Anger at Injustice, Gratitude, Sadness, Comfort, Repentance, Patience, Love of Allah, Joy, Humility, Compassion, Brotherhood (15 with 15+ ayahs, 7 rarer) | Not stated (probably model-made). One paper under review uses it (AbdZam/quranic-emotion-classification-audit) | MIT | Useful candidates for feelings that have no agreed ayahs yet (Comfort, Hope, Repentance, Patience). The download needs a Kaggle login |
| **Feelings lists in open-source apps**: Fathir2001/verses (12 feelings), Anikhe00/sakinah (13), muwattah/emotions (10), SalahSync PR 11 (8), and Tarteel's blog [Verses of Quran for when…](https://tarteel.ai/blog/verses-of-quran-for-when/) | Hand-picked "when you feel X, read this" ayahs, the same task as ours | Editorial; Sakinah cross-checks its text against the King Fahd Complex text | None of the four app repositories has a licence | Do not copy their text; use only which ayah goes with which feeling, to see where lists agree (table below) |
| **Tanzil** (`tanzil.net`) | Quran text and many translations | Audited text | Tanzil terms (verbatim text, credit) | Text only, no topics |

---

## 3. Recommendation for the mood and topic feature

1. **Topics** (Jannah, the grave, Qiyamah, travel, night, mountains, rain, the sea, death, patience, mercy):
   take QUL Ayah Topics. It is documented and scholarly, built on Ibn Kathir and *The Clear Quran*.
   - Show 5–10 ayahs a topic, with a "show all" option.
2. **Moods** (sad, anxious, lonely, grateful, angry, hopeless, happy):
   - Updated 27 December: no dataset answers "what to read when you feel X" by scholars, but three sources help
     (ELQV, the Kaggle set and the app lists in 2.2). Where 2 or more independent lists agree:

     | Feeling | Ayahs (number of lists that agree) |
     |---|---|
     | Sad | 94:5–8 (5), 3:139 (3), 12:86–87 (2) |
     | Anxious | 65:2–3 (4), 13:28 (4), 9:51 (3) |
     | Guilty | 39:53 (5), 4:110 (2) |
     | Grateful | 14:7 (5), 55:13 (2), 2:152 (2) |
     | Angry | 3:134 (4), 41:34 (2) |
     | Lonely | 50:16 (4), 2:186 (2) |
     | Hopeless | 12:86–87 (4), 39:53 (2) |
     | Overwhelmed | 2:286 (3), 94:5–8 (3) |
     | Afraid | 3:173 (2), 20:46 (2) |
     | Happy | 93:11 (2), 55:13 (2) |
     | Peaceful | 13:28 (2) |
     | Lazy in worship | 94:5–8 (2) |

     Lists counted: the four apps, Tarteel's blog and our own list below. 18 of the 30 feelings have at least one
     ayah from a list; the other 12 (such as grieving, wronged, worried about money) need candidates from the
     Kaggle labels and QUL topics.
   - Our first hand-made list, for example:
     - sad: 94:5–6, 2:286, 9:40, 12:86, 3:139
     - anxious: 13:28, 65:3, 2:152
     - hopeless: 39:53, 12:87
     - grateful: 14:7, 55:13
   - Have a scholar check the list before release.
   - Keep it in the app as a small JSON file with the source of each choice.
   - The full list of feelings, as Farhan asked on 27 December ("all the feelings from every list"), 30 in 5 groups:
     - Heavy heart: sad, grieving, heartbroken, lonely, hopeless, feeling low, hurt by words, wronged, exhausted
     - Worried: anxious, afraid, overwhelmed, facing hardship, worried about money, nervous, confused
     - Anger: angry, jealous, impatient
     - Faith and regret: guilty, want to repent, weak in faith, doubtful, far from Allah, lazy in worship
     - Light heart: grateful, happy, peaceful, hopeful, reflective
   - Where the names come from:
     - this file and TODO 19;
     - the six emotions of QuranicSentiment (joyful, peaceful, angry, fearful, remorseful, reflective);
     - Tarteel's blog [Verses of Quran for when…](https://tarteel.ai/blog/verses-of-quran-for-when/), which gives:
       troubled 94:5, saddened by what someone said 10:65, iman going up and down 22:5, anxious 65:3, regret 39:53;
     - the Wamdah app (anxious, grieving, worried about provision);
     - articles on emotions in the Quran (fear, grief, shame, impatience 70:20).
   - Only the names are settled. The ayahs for each feeling are still to be chosen and checked by a scholar.
   - **Moments** (the second tab), as Farhan asked on 27 December ("every moment in the QUL set"), 21 in 4 groups:
     - Nature: on a mountain, by the sea, in the desert, in the rain, thunder and lightning, watching the clouds,
       under the stars, seeing the moon, sunrise or sunset, looking at the horizon
     - Times: at dawn, at night, on Friday, in Ramadan, on Laylat al-Qadr
     - Journeys and places: travelling, at Hajj, at Umrah, in Makkah, in Madinah
     - Life: after a loss
   - Where they come from: QUL's ontology topics, which are the Quranic Arabic Corpus concepts (public at
     `corpus.quran.com/concept.jsp`: location > mountain, desert, horizon, city; weather phenomena > cloud, lightning,
     rain, thunder; astronomical body > moon, star, sun; event > dawn, Friday, Hajj, Umrah, Ramadan, Night of Decree),
     and the QUL topics checked on 13 November (Travel 29, Rain 44, Mountains 50, Death 115; Sea and Night).
   - QUL's site no longer lists its topics publicly; the full file (`topics.db.zip`, 145 KB, 3,158 topics) needs a
     free QUL login. With it, check each moment's ayahs and add any moments still missing.
3. Before shipping, check each QUL resource's licence tab (TODO 6) and credit QUL and its contributors in the
   About screen.

What is needed from you: download the Ayah Topics SQLite from QUL (free login) and add it to the repository, or
say whether the topic list may be taken from the public topic pages instead.

Sources: [QUL resources](https://qul.tarteel.ai/resources) ·
[QUL Ayah Topics](https://qul.tarteel.ai/resources/ayah-topics/45) · [QUL credits](https://qul.tarteel.ai/credits) ·
[Quranic Arabic Corpus](https://corpus.quran.com/concept.jsp?id=hell) ·
[QuranAppTopicsCMS](https://github.com/AlfaazPlus/QuranAppTopicsCMS) ·
[Quran-Index](https://github.com/talhamahamud/Quran-Index) ·
[QuranicSentiment](https://github.com/ymorsi7/QuranicSentiment) ·
[Kaggle dataset](https://www.kaggle.com/datasets/nabeelqureshitiii/quranic-thematic-and-emotional-annotation-dataset)

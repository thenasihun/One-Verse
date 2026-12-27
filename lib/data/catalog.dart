import 'models.dart';

// Some Quran.com full-surah files were changed after their timings were
// measured, so the recitation drifts away from the ayah on screen (Sudais 3:144
// played another ayah). Those surahs play the same reciter's mp3quran.net
// recording with the timings measured on it. All 1,368 files were compared with
// their timings on 2026-12-24; see docs/reciters-and-sources.md, section 2.6.
//
// For 8 of them QUL (Tarteel's Quranic Universal Library) has word timings made
// for Quran.com's file as it is now, kept on our data site (tool/qul/): they are
// `hosted:`, and play that file word by word. With QUL's timings 98–100% of the
// ayah ends fall in a pause of the recording, with Quran.com's 40–86% (checked
// on 2026-12-27 in 20 ms loudness frames; a pause is 120 ms or longer under
// the 15th percentile + 3 dB). The replacement plays when our site cannot be
// reached and the timings are not on the phone yet. The admin panel can choose
// another recording for any of these surahs (board/catalog, CatalogChoices).
const _sudaisMp3 = TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdulrahman-sudais/r1/', read: 54);
const _shaatreeMp3 = TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abubakr-shatri/r1/', read: 4);
const _rifaiMp3 = TimingSource.mp3quran('https://cdn.mp3quran.net/audio/hani-rifai/r1/', read: 89);
const _tunaijiMp3 = TimingSource.mp3quran('https://cdn.mp3quran.net/audio/khalifa-tunaiji/r1/', read: 24);
const _dosariMp3 = TimingSource.mp3quran('https://cdn.mp3quran.net/audio/yasser-dosari/r1/', read: 92);

/// mp3quran.net's copies of Abkar's surahs 63 and 65 have passages in another
/// reciter's voice (63:8, 63:9, and parts of 65:2 and 65:6). QuranicAudio has
/// the same recitations all by Abkar; the ayah times were measured on its files.
const _abkar63 = TimingSource.measured(
  'https://download.quranicaudio.com/quran/idrees_abkar/063.mp3',
  startMs: 3767,
  ends: [27377, 46738, 59179, 97421, 116542, 137704, 164870, 194100, 225700, 261122, 288200],
);
const _abkar65 = TimingSource.measured(
  'https://download.quranicaudio.com/quran/idrees_abkar/065.mp3',
  startMs: 3940,
  ends: [62672, 103710, 126790, 168160, 192387, 250560, 289223, 315142, 323861, 345380, 417017, 458300],
);

/// QuranicAudio's "Sudais and Shuraym [Urdu Translation]": each passage is
/// recited in Arabic and then read in Urdu. It has no ayah timings. These are
/// the 95 surahs on the server; 2–9, 11, 12, 18, 25, 27, 29, 33, 36, 39, 41 and
/// 51 are missing (checked on 2026-12-25).
const _sudaisShuraimUrdu = <int>{
  1, 10, 13, 14, 15, 16, 17, 19, 20, 21, 22, 23, 24, 26, 28, 30, 31, 32, 34, 35, 37, 38, 40, 42,
  43, 44, 45, 46, 47, 48, 49, 50, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67,
  68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91,
  92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114,
};

/// Ayah-by-ayah audio that alquran.cloud does not have, by the
/// [Reciter.ayahEdition] that plays it: the address of each ayah's file, with
/// `{s}` for the surah and `{a}` for the ayah, each three digits. Both are
/// mp3quran.net spoken translations (api.mp3quran.net/v4/spoken-translations,
/// free, no key); every ayah of all 114 surahs was checked on 2026-12-25.
const ayahFilePatterns = <String, String>{
  // The meaning in Bengali alone, 128 kbps.
  'bn.mp3quran': 'https://cdn.mp3quran.net/translation/bn/{s}/{s}-{a}.mp3',
  // Each ayah recited in Arabic and then read in Hausa, 192 kbps.
  'ha.mp3quran': 'https://cdn.mp3quran.net/translation/ha/{s}{a}.mp3',
};

/// Ayahs in each surah (6,236, as in assets/data/surahs.json), so the files of
/// [ayahFilePatterns] are known before the surah list is loaded.
const ayahCounts = <int>[
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
  112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
  54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
  14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
  29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
  11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
];

/// Surahs of the Bengali voice: the server lacks 37:126 and 43:51, so those
/// two surahs are left out rather than stopping midway (checked 2026-12-25).
const _bengaliVoice = <int>{
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30,
  31, 32, 33, 34, 35, 36, 38, 39, 40, 41, 42, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60,
  61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88,
  89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114,
};

/// Reciters shown in the app. Reciters with a [TimingSource] play a full-surah
/// file (with word or ayah timings); the rest play ayah files (alquran.cloud's,
/// or those in [ayahFilePatterns]).
const reciters = <Reciter>[
  Reciter(id: 'ar.alafasy', name: 'Mishary Alafasy', initials: 'MA', ayahEdition: 'ar.alafasy', timing: TimingSource.qdc(7), quranHubId: 'ar.alafasy.hafs'),
  Reciter(id: 'ar.mahermuaiqly', name: 'Maher Al-Muaiqly', initials: 'MM', ayahEdition: 'ar.mahermuaiqly', timing: TimingSource.github('maher-muaiqly'), quranHubId: 'ar.mahermuaiqly.hafs'),
  Reciter(id: 'ar.abdurrahmaansudais', name: 'Abdur-Rahman As-Sudais', initials: 'AS', ayahEdition: 'ar.abdurrahmaansudais', timing: TimingSource.qdc(3), quranHubId: 'ar.abdurrahmaansudais.hafs', replaced: {3: _sudaisMp3, 4: _sudaisMp3, 5: _sudaisMp3, 28: _sudaisMp3, 29: _sudaisMp3}, hosted: {3, 5, 28}),
  Reciter(id: 'ar.saoodshuraym', name: 'Saud Ash-Shuraym', initials: 'SS', ayahEdition: 'ar.saoodshuraym', timing: TimingSource.qdc(10), quranHubId: 'ar.saoodshuraym.hafs'),
  Reciter(id: 'ov.yasserdossari', name: 'Yasser Al-Dosari', initials: 'YD', timing: TimingSource.qdc(97), quranHubId: 'ar.yasseraldossari.hafs', replaced: {50: _dosariMp3, 92: _dosariMp3}),
  Reciter(id: 'ov.luhaidan', name: 'Muhammad Al-Luhaidan', initials: 'ML', timing: TimingSource.github('luhaidan'), quranHubId: 'ar.muhammadalluhaidan.hafs'),
  Reciter(id: 'ov.qatami', name: 'Nasser Al-Qatami', initials: 'NQ', timing: TimingSource.github('nasser-qatami'), quranHubId: 'ar.nasseralqatami.hafs'),
  Reciter(id: 'ov.islamsobhi', name: 'Islam Sobhi', initials: 'IS', timing: TimingSource.github('islam-sobhi')),
  // Full surahs from mp3quran.net, with ayah timings where published.
  Reciter(id: 'ov.saadghamdi', name: 'Saad Al-Ghamdi', initials: 'SG', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/saad-ghamdi/r1/', read: 30), quranHubId: 'ar.ghamdi.hafs'),
  Reciter(id: 'ov.khalidjaleel', name: 'Khalid Al-Jaleel', initials: 'KJ', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/khalid-jalil/r1/', read: 20), quranHubId: 'ar.khalidaljalil.hafs'),
  Reciter(id: 'ov.idreesabkar', name: 'Idrees Abkar', initials: 'IA', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/idrees-abkar/r1/', read: 12), replaced: {63: _abkar63, 65: _abkar65}),
  Reciter(id: 'ov.faresabbad', name: 'Fares Abbad', initials: 'FA', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/fares-abbad/r1/', read: 81), quranHubId: 'ar.faresabbad.hafs'),
  Reciter(id: 'ov.mansoursalimi', name: 'Mansour Al-Salimi', initials: 'MS', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/mansour-salimi/r1/', read: 245), quranHubId: 'ar.mansouralsalmi.hafs'),
  Reciter(id: 'ov.wadeeyamani', name: 'Wadee Al-Yamani', initials: 'WY', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/wadee-yamani/r1/', read: 219), quranHubId: 'ar.wadeealyamani.hafs'),
  Reciter(id: 'ov.ahmadnufais', name: 'Ahmed Al-Nufais', initials: 'AN', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/ahmad-nufais/r1/', read: 259), quranHubId: 'ar.ahmadalnufais.hafs'),
  Reciter(id: 'ov.badrturki', name: 'Bader Al-Turki', initials: 'BT', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/badr-turki/r1/'), quranHubId: 'ar.badralturki.hafs'),
  Reciter(id: 'ov.juhany', name: 'Abdullah Al-Juhany', initials: 'AJ', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdullah-juhani/r1/', read: 62), quranHubId: 'ar.abdullahawadaljuhani.hafs'),
  Reciter(id: 'ov.bandarbaleela', name: 'Bandar Baleela', initials: 'BB', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/bandar-baleela/r1/', read: 217), quranHubId: 'ar.bandarbaleela.hafs'),
  Reciter(id: 'ov.bukhatir', name: 'Salah Bukhatir', initials: 'SB', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/salah-bukhatir/r1/', read: 46), quranHubId: 'ar.salahbukhatir.hafs'),
  Reciter(id: 'ov.alijaber', name: 'Ali Jaber', initials: 'AJ', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/ali-jaber/r1/', read: 76), quranHubId: 'ar.alijaber.hafs'),
  Reciter(id: 'ov.raadkurdi', name: 'Raad Al-Kurdi', initials: 'RK', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/raad-kurdi/r1/', read: 221)),
  Reciter(id: 'ov.muhaisany', name: 'Muhammad Al-Mohaisany', initials: 'MM', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/muhammad-muhaisni/r1/')),
  Reciter(id: 'ov.yasserqurashi', name: 'Yasser Al-Qurashi', initials: 'YQ', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/yasser-qurashi/r1/'), quranHubId: 'ar.yasseralqurashi.hafs'),
  Reciter(id: 'ar.abdulbasitmurattal', name: 'Abdul Basit', initials: 'AB', ayahEdition: 'ar.abdulbasitmurattal', timing: TimingSource.qdc(2), quranHubId: 'ar.abdulbasitmurattal.hafs', replaced: {2: TimingSource.ayahFiles()}, hosted: {2}),
  Reciter(id: 'ar.abdulsamad', name: 'Abdul Basit', initials: 'AD', style: 'Mujawwad', ayahEdition: 'ar.abdulsamad', timing: TimingSource.qdc(1), quranHubId: 'ar.abdulsamad.hafs'),
  Reciter(
    id: 'ov.sudaisshuraimurdu',
    name: 'Sudais & Shuraim',
    initials: 'SS',
    style: 'With Urdu',
    timing: TimingSource.mp3quran('https://download.quranicaudio.com/quran/sudais_and_shuraim_with_urdu/'),
    voices: ['ar.abdurrahmaansudais', 'ar.saoodshuraym'],
    alsoReads: 'Urdu',
    surahs: _sudaisShuraimUrdu,
  ),
  // mp3quran.net's Hausa translation of the meanings: one file per ayah, the
  // Arabic and then the Hausa. The source does not name the reciter.
  Reciter(id: 'ov.hausa', name: 'Hausa Translation', initials: 'HA', style: 'With Hausa', ayahEdition: 'ha.mp3quran', alsoReads: 'Hausa'),
  Reciter(id: 'ar.husary', name: 'Mahmoud Al-Husary', initials: 'MH', ayahEdition: 'ar.husary', timing: TimingSource.qdc(6), quranHubId: 'ar.husary.hafs'),
  Reciter(id: 'ov.husarymuallim', name: 'Al-Husary', initials: 'HT', style: 'Teaching', timing: TimingSource.qdc(12), quranHubId: 'ar.husary.hafs'),
  Reciter(id: 'ar.minshawi', name: 'Siddiq Al-Minshawi', initials: 'SM', ayahEdition: 'ar.minshawi', timing: TimingSource.qdc(9), quranHubId: 'ar.minshawi.hafs'),
  Reciter(id: 'ar.shaatree', name: 'Abu Bakr Ash-Shaatree', initials: 'BS', ayahEdition: 'ar.shaatree', timing: TimingSource.qdc(4), quranHubId: 'ar.shaatree.hafs', replaced: {10: _shaatreeMp3, 17: _shaatreeMp3, 59: _shaatreeMp3}, hosted: {10, 17, 59}),
  Reciter(id: 'ar.hanirifai', name: 'Hani Ar-Rifai', initials: 'HR', ayahEdition: 'ar.hanirifai', timing: TimingSource.qdc(5), quranHubId: 'ar.hanirifai.hafs', replaced: {16: _rifaiMp3}),
  Reciter(id: 'ov.tunaiji', name: 'Khalifa Al-Tunaiji', initials: 'KT', timing: TimingSource.qdc(161), quranHubId: 'ar.khalifaaltunaiji.hafs', replaced: {10: _tunaijiMp3, 72: _tunaijiMp3}, hosted: {72}),
  Reciter(id: 'ar.husarymujawwad', name: 'Al-Husary', initials: 'HM', style: 'Mujawwad', ayahEdition: 'ar.husarymujawwad', quranHubId: 'ar.husarymujawwad.hafs'),
  Reciter(id: 'ar.minshawimujawwad', name: 'Al-Minshawi', initials: 'MJ', style: 'Mujawwad', ayahEdition: 'ar.minshawimujawwad', quranHubId: 'ar.minshawimujawwad.hafs'),
  Reciter(id: 'ar.ahmedajamy', name: 'Ahmed Al-Ajamy', initials: 'AA', ayahEdition: 'ar.ahmedajamy', quranHubId: 'ar.ahmedajamy.hafs'),
  Reciter(id: 'ar.hudhaify', name: 'Ali Al-Hudhaify', initials: 'AH', ayahEdition: 'ar.hudhaify', quranHubId: 'ar.hudhaify.hafs'),
  Reciter(id: 'ar.muhammadayyoub', name: 'Muhammad Ayyoub', initials: 'MY', ayahEdition: 'ar.muhammadayyoub', quranHubId: 'ar.muhammadayyoub.hafs'),
  Reciter(id: 'ar.muhammadjibreel', name: 'Muhammad Jibreel', initials: 'JB', ayahEdition: 'ar.muhammadjibreel', quranHubId: 'ar.muhammadjibreel.hafs'),
  Reciter(id: 'ar.abdullahbasfar', name: 'Abdullah Basfar', initials: 'BF', ayahEdition: 'ar.abdullahbasfar', quranHubId: 'ar.abdullahbasfar.hafs'),
  Reciter(id: 'ar.ibrahimakhbar', name: 'Ibrahim Al-Akhdar', initials: 'IA', ayahEdition: 'ar.ibrahimakhbar', quranHubId: 'ar.ibrahimakhdar.hafs'),
  Reciter(id: 'ar.aymanswoaid', name: 'Ayman Suwaid', initials: 'SW', style: 'Teaching', ayahEdition: 'ar.aymanswoaid', quranHubId: 'ar.aymanswoaid.hafs'),
  Reciter(id: 'ov.ossi', name: 'Abdulrahman Al-Ossi', initials: 'AO', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdulrahman-oosi/r1/', read: 225), quranHubId: 'ar.abdulrahmanaloosi.hafs'),
  Reciter(id: 'ov.budair', name: 'Salah Al-Budair', initials: 'SB', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/salah-budair/r1/', read: 43), quranHubId: 'ar.salahalbudair.hafs'),
  Reciter(id: 'ov.qasim', name: 'Abdulmohsen Al-Qasim', initials: 'AQ', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdulmohsen-qasim/r1/', read: 67), quranHubId: 'ar.abdulmohsenalqasim.hafs'),
  Reciter(id: 'ov.hatemfarid', name: 'Hatem Farid Al-Waer', initials: 'HF', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/hatem-waer/r1/'), quranHubId: 'ar.hatemfarid.hafs'),
  Reciter(id: 'ov.mustafaismail', name: 'Mustafa Ismail', initials: 'MI', style: 'Mujawwad', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/mustafa-ismail/r2/', read: 288), quranHubId: 'ar.mustafaismailmujawwad.hafs'),
  Reciter(id: 'ov.banna', name: 'Mahmoud Ali Al-Banna', initials: 'MB', style: 'Mujawwad', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/mahmoud-banna/r2/', read: 122), quranHubId: 'ar.mahmoudalialbannamujawwad.hafs'),
  Reciter(id: 'ov.tablawi', name: 'Muhammad Al-Tablawi', initials: 'MT', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/muhammad-tablawi/r1/', read: 106), quranHubId: 'ar.mohamedtablawi.hafs'),
  Reciter(id: 'ov.khayyat', name: 'Abdullah Khayyat', initials: 'AK', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdullah-khayyat/r1/', read: 61), quranHubId: 'ar.abdullahkhayat.hafs'),
  Reciter(id: 'ov.sahlyassin', name: 'Sahl Yassin', initials: 'SY', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/sahl-yassin/r1/', read: 32), quranHubId: 'ar.sahlyasin.hafs'),
  Reciter(id: 'ov.nabilrifai', name: 'Nabil Ar-Rifai', initials: 'NR', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/nabil-rifai/r1/', read: 87), quranHubId: 'ar.nabilarrifai.hafs'),
  Reciter(id: 'ov.haneef', name: 'Abdulwadud Haneef', initials: 'AH', timing: TimingSource.mp3quran('https://cdn.mp3quran.net/audio/abdulwadood-haneef/r1/', read: 71), quranHubId: 'ar.abdulwadoodhaneef.hafs'),
];

/// Translation voices, ayah by ayah (alquran.cloud, or [ayahFilePatterns]).
const translationVoices = <Reciter>[
  Reciter(id: 'en.walk', name: 'Ibrahim Walk', initials: 'EN', style: 'Translation', ayahEdition: 'en.walk', language: 'English · Saheeh Intl.', textEdition: 'en.sahih'),
  Reciter(id: 'ur.khan', name: 'Shamshad Ali Khan', initials: 'UR', style: 'Translation', ayahEdition: 'ur.khan', language: 'Urdu', textEdition: 'ur.jalandhry'),
  Reciter(id: 'fr.leclerc', name: 'Youssouf Leclerc', initials: 'FR', style: 'Translation', ayahEdition: 'fr.leclerc', language: 'French', textEdition: 'fr.hamidullah'),
  Reciter(id: 'ru.kuliev-audio', name: 'Elmir Kuliev', initials: 'RU', style: 'Translation', ayahEdition: 'ru.kuliev-audio', language: 'Russian', textEdition: 'ru.kuliev'),
  Reciter(id: 'fa.hedayatfarfooladvand', name: 'Fooladvand', initials: 'FA', style: 'Translation', ayahEdition: 'fa.hedayatfarfooladvand', language: 'Persian', textEdition: 'fa.fooladvand'),
  Reciter(id: 'zh.chinese', name: 'Chinese', initials: 'ZH', style: 'Translation', ayahEdition: 'zh.chinese', language: 'Chinese', textEdition: 'zh.jian'),
  Reciter(id: 'uz.sodik-audio', name: 'Muhammad Sodik', initials: 'UZ', style: 'Translation', ayahEdition: 'uz.sodik-audio', language: 'Uzbek', textEdition: 'uz.sodik'),
  Reciter(id: 'tr.vakfi-audio', name: 'Diyanet Vakfı', initials: 'TR', style: 'Translation', ayahEdition: 'tr.vakfi-audio', language: 'Turkish', textEdition: 'tr.vakfi'),
  // mp3quran.net; the source does not name the speaker.
  Reciter(id: 'bn.mp3quran', name: 'Bengali', initials: 'BN', style: 'Translation', ayahEdition: 'bn.mp3quran', language: 'Bengali', textEdition: 'bn.bengali', surahs: _bengaliVoice),
];

/// Language code of a translation id such as `ur.jalandhry`.
String languageOf(String translationId) => translationId.split('.').first;

/// The translation voice that reads [translationId] word for word, if any.
/// A voice the admin panel hid is not offered.
Reciter? exactVoiceFor(String translationId) {
  for (final v in translationVoices) {
    if (v.textEdition == translationId && !v.hidden) return v;
  }
  return null;
}

/// The voice to hear with [translationId]: the one reading that very
/// translation, else another translation in the same language.
Reciter? voiceFor(String translationId) {
  return exactVoiceFor(translationId) ?? voiceForLanguage(languageOf(translationId));
}

/// A translation voice in language [lang] (`ur`, `en`…), if any.
Reciter? voiceForLanguage(String lang) {
  for (final v in translationVoices) {
    if (languageOf(v.textEdition!) == lang && !v.hidden) return v;
  }
  return null;
}

Reciter reciterById(String? id) =>
    [...reciters, ...translationVoices].firstWhere((r) => r.id == id, orElse: () => reciters.first);

/// Translation chips offered before the user picks others.
const defaultQuickTranslations = ['en.sahih', 'en.asad', 'ur.jalandhry'];

/// Fallback names when the translation list has not been fetched yet.
const knownTranslations = <TranslationEdition>[
  TranslationEdition('en.sahih', 'Saheeh International', 'Saheeh International', 'en'),
  TranslationEdition('en.asad', 'Asad', 'Muhammad Asad', 'en'),
  TranslationEdition('ur.jalandhry', 'جالندہری', 'Fateh Muhammad Jalandhry', 'ur'),
];

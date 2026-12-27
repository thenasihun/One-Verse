// Makes the website with the data we take from QUL (the Quranic Universal Library, qul.tarteel.ai), and the first lists of
// the panel's Mood page. Node 24 or later (node:sqlite).
//
//   mkdir -p build/qul && cp tool/qul/qul.lock build/qul/ && (cd build/qul && npx -y @tarteel-ai/qul install)
//   node tool/qul/site.mjs build/qul
//   npx -y firebase-tools deploy --only hosting --config build/qul-site/firebase.json --project nasihun-one-verse
//
// `qul install` needs a QUL sign-in once on the computer (`npx -y @tarteel-ai/qul auth login`); the files stay out of git.
// What each file is, its licence and who reads it: docs/datasets.md, "QUL data on our website".
// Each deployment is the whole site, so a file left out here is gone for every phone and for the panel.
import {DatabaseSync} from 'node:sqlite';
import {existsSync, mkdirSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';

export const SITE = 'nasihun-one-verse-data';
const folder = process.argv[2];
if (!folder || !existsSync(join(folder, 'qul.lock'))) throw new Error('Give the folder where `qul install` put the files.');
const root = resolve(import.meta.dirname, '../..'), out = join(root, 'build/qul-site');
const here = name => JSON.parse(readFileSync(new URL(name, import.meta.url), 'utf8'));
const lock = JSON.parse(readFileSync(join(folder, 'qul.lock'), 'utf8')).resources;
const fileOf = (slug, name) => {
  if (!lock[slug]) throw new Error(`${slug} is not in qul.lock.`);
  return join(folder, dirname(lock[slug].local_path), name);
};
const read = (slug, name) => JSON.parse(readFileSync(fileOf(slug, name), 'utf8'));
const surahs = JSON.parse(readFileSync(join(root, 'assets/data/surahs.json'), 'utf8'));
const ayahsIn = new Map(surahs.map(s => [s.number, s.numberOfAyahs]));

rmSync(out, {recursive: true, force: true});
const put = (path, data) => {
  mkdirSync(dirname(join(out, path)), {recursive: true});
  writeFileSync(join(out, path), typeof data === 'string' ? data : JSON.stringify(data));
};

// ---- Word timings: Quran.com's shape, which lib/data/repository.dart already reads (parseQdcTiming) ----

const UA = {'User-Agent': 'OneVerse/2.0 (data site)'};
const timings = here('timings.json');
for (const [reciter, {qul, qdc, surahs: which}] of Object.entries(timings.reciters)) {
  const segments = read(qul, 'segments.json'), fixes = timings.fixes[reciter] ?? {};
  for (const n of Object.keys(which).map(Number)) {
    const r = await fetch(`https://api.qurancdn.com/api/qdc/audio/reciters/${qdc}/audio_files?chapter=${n}&segments=true`, {headers: UA});
    if (!r.ok) throw new Error(`Quran.com answered ${r.status} for reciter ${qdc}, surah ${n}.`);
    const audio = (await r.json()).audio_files[0].audio_url;
    const verse_timings = [];
    for (let a = 1; a <= ayahsIn.get(n); a++) {
      const key = `${n}:${a}`, t = segments[key];
      if (!t) throw new Error(`${qul} has no timing for ${key}.`);
      const v = {verse_key: key, timestamp_from: t.timestamp_from, timestamp_to: t.timestamp_to, segments: t.segments};
      const fix = fixes[key];
      if (fix) {
        Object.assign(v, Object.fromEntries(Object.entries(fix).filter(([k]) => k !== 'first_word_from')));
        if (fix.first_word_from) v.segments = [[v.segments[0][0], fix.first_word_from, v.segments[0][2]], ...v.segments.slice(1)];
      }
      verse_timings.push(v);
    }
    // QUL sometimes lets an ayah run into the pause after it, past the start of the next (Shaatree 10:16, 10:26, 17:73,
    // Abdul Basit 2:174). Its words never do: the ayah then ends where the next begins.
    for (let i = 1; i < verse_timings.length; i++) {
      const before = verse_timings[i - 1], v = verse_timings[i];
      if (v.timestamp_from >= before.timestamp_to) continue;
      if (before.segments.at(-1)[2] > v.timestamp_from) throw new Error(`${reciter} ${v.verse_key} starts before the last word of the ayah before it ends.`);
      before.timestamp_to = v.timestamp_from;
    }
    put(`timings/${reciter}/${n}.json`, {audio_url: audio, verse_timings, source: `QUL ${qul}`});
  }
}

// ---- QUL datasets, smaller than they come and in one shape: ayahs as "2:255" ----

const db = new DatabaseSync(fileOf('topics', 'topics.db'), {readOnly: true});
const list = s => (s ?? '').split(',').map(x => x.trim()).filter(Boolean);
const topics = db.prepare('SELECT topic_id, name, arabic_name, parent_id, thematic_parent_id, ontology_parent_id, ayahs, related_topics FROM topics').all()
  .map(t => ({id: t.topic_id, name: t.name.replace(/\s+/g, ' ').trim(), ar: t.arabic_name ?? '', parent: t.thematic_parent_id ?? t.ontology_parent_id ?? t.parent_id ?? 0,
    ayahs: list(t.ayahs), related: list(t.related_topics).map(Number).filter(Boolean)}));
db.close();
put('qul/topics.json', topics);

const similar = read('similar-ayah', 'matching-ayah.json');
put('qul/similar-ayah.json', Object.fromEntries(Object.entries(similar).map(([k, v]) => [k, v.map(m => [m.matched_ayah_key, m.score, m.coverage])])));

put('qul/mutashabihat.json', {phrases: read('mutashabihat-ul-quran', 'phrases.json'), ayahs: read('mutashabihat-ul-quran', 'phrase_verses.json')});

const meta = {};
for (const part of ['ruku', 'juz', 'hizb', 'manzil', 'sajda', 'rub']) meta[part] = read(part, `quran-metadata-${part}.json`);
put('qul/metadata.json', meta);

// Urdu word by word, one file a surah: {"1": ["…", "…"], …}, the words of each ayah in order.
const wbw = read('urdu-wbw-translation', 'urud-wbw.json'), bySurah = new Map();
for (const [key, word] of Object.entries(wbw)) {
  const [s, a, w] = key.split(':').map(Number);
  const ayahs = bySurah.get(s) ?? bySurah.set(s, {}).get(s);
  (ayahs[a] ??= [])[w - 1] = word;
}
for (const [s, ayahs] of bySurah) put(`qul/wbw-ur/${s}.json`, ayahs);

// ---- The Mood page's first lists, in the shape of board/mood (admin/public/pages/mood.js) ----

function passage([ref, from]) {
  const [s, range] = ref.split(':'), [a, b = a] = range.split('-').map(Number);
  if (!(a >= 1 && b >= a && b <= ayahsIn.get(Number(s)))) throw new Error(`mood-start.json: ${ref} is not in the Quran.`);
  return {s: Number(s), a, b, ok: false, note: '', from};
}
const start = here('mood-start.json'), mood = {};
for (const kind of ['feelings', 'moments']) {
  const groups = start[kind].map((g, i) => ({id: `g${i + 1}`, en: g.group, ur: g.ur}));
  const items = start[kind].flatMap((g, i) => g.items.map(it => ({
    id: it.id, group: `g${i + 1}`, en: it.en, ur: it.ur, on: true,
    ...kind === 'feelings' ? {home: it.home ?? 0} : {topics: it.topics ?? []},
    passages: it.passages.map(passage),
  })));
  mood[kind] = {groups, items};
}
put('mood/start.json', mood);

// ---- What we must say where the data is used ----

const credits = [
  {what: 'Ayah topics, similar ayahs, mutashabihat, ruku, juz, hizb, manzil, sajda and rub', by: 'Quranic Universal Library (QUL), Tarteel', licence: 'CC BY 4.0', url: 'https://qul.tarteel.ai/resources/ayah-topics/topics'},
  {what: 'Urdu word by word', by: 'Tarteel, Inc. and QUL contributors', licence: 'QUL Licence: free while reading the Quran stays free, never sold on its own', url: 'https://qul.tarteel.ai/resources/translation/urdu-wbw-translation'},
  {what: `Word timings for ${Object.entries(timings.reciters).map(([r, v]) => `${r} (${Object.keys(v.surahs).join(', ')})`).join('; ')}`, by: 'QUL, Tarteel', licence: 'Copyright, personal use: permission asked by the owner of One Verse', url: 'https://qul.tarteel.ai/resources/recitation/saud-al-shuraim'},
];
put('credits.json', credits);
put('qul.lock', readFileSync(join(folder, 'qul.lock'), 'utf8'));
put('index.html', `<!doctype html><meta charset="utf-8"><meta name="robots" content="noindex"><title>One Verse data</title>
<h1>One Verse data</h1><p>Files the One Verse app and its admin page read. From the Quranic Universal Library unless said otherwise.</p>
<ul>${credits.map(c => `<li>${c.what}: ${c.by}, ${c.licence}. <a href="${c.url}">Source</a></li>`).join('')}</ul>`);

put('firebase.json', JSON.stringify({
  hosting: {
    site: SITE, public: '.', ignore: ['firebase.json', '**/.*'],
    headers: [
      {source: '**', headers: [{key: 'Access-Control-Allow-Origin', value: '*'}, {key: 'X-Content-Type-Options', value: 'nosniff'}, {key: 'X-Robots-Tag', value: 'noindex'}]},
      // A fix here reaches phones within the hour.
      {source: '**/*.json', headers: [{key: 'Cache-Control', value: 'public, max-age=3600'}]},
    ],
  },
}, null, 2));

const count = (k) => mood[k].items.reduce((n, it) => n + it.passages.length, 0);
console.log(`build/qul-site: timings for ${Object.values(timings.reciters).reduce((n, r) => n + Object.keys(r.surahs).length, 0)} surahs, ${topics.length} topics, ` +
  `${bySurah.size} surahs of Urdu word by word, ${mood.feelings.items.length} feelings (${count('feelings')} passages), ${mood.moments.items.length} moments (${count('moments')} passages).`);

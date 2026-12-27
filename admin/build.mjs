// Makes admin/public/gen/: what the page takes from the app's own files. Runs by itself before each deploy (firebase.json).
import {copyFileSync, mkdirSync, readFileSync, rmSync, writeFileSync} from 'node:fs';

const root = new URL('../', import.meta.url), gen = new URL('admin/public/gen/', root);
rmSync(gen, {recursive: true, force: true});
mkdirSync(gen, {recursive: true});

// The Firebase version is in two places: common.js loads it, and index.html has it fetched early.
const page = f => readFileSync(new URL(`admin/public/${f}`, root), 'utf8'), sdk = page('common.js').match(/https:[^']+firebase-/)[0];
if (['app', 'auth', 'firestore-lite'].some(f => !page('index.html').includes(`"${sdk}${f}.js"`))) throw new Error('common.js and index.html have different Firebase versions.');

// A browser loads a font when a text needs it, so the large Urdu ones cost nothing until Urdu is opened.
const FONTS = ['Figtree-500', 'Figtree-600', 'Figtree-700', 'BricolageGrotesque-700', 'ReemKufi-700', 'NotoNastaliqUrdu-Regular', 'NotoNastaliqUrdu-Bold', 'AmiriQuran-Regular'];
for (const f of FONTS) copyFileSync(new URL(`assets/fonts/${f}.ttf`, root), new URL(`${f}.ttf`, gen));

// The app's icon: assets/images/logo.png is the same picture and five times as heavy.
copyFileSync(new URL('android/app/src/main/res/mipmap-xxxhdpi/launcher_icon.png', root), new URL('logo.png', gen));

// [number, English name, Arabic name without "surah", ayahs]
const surahs = JSON.parse(readFileSync(new URL('assets/data/surahs.json', root), 'utf8'));
writeFileSync(new URL('surahs.json', gen), JSON.stringify(surahs.map(s => [s.number, s.englishName, s.name.replace(/^سُورَةُ\s+/, ''), s.numberOfAyahs])));

// Home's own suggestions, the file the app has: pages/home.js shows them and starts from them.
copyFileSync(new URL('assets/data/home.json', root), new URL('home.json', gen));

// The names behind the ids in the statistics: {reciters: {id: name}, translations: {id: name}}.
const catalog = readFileSync(new URL('lib/data/catalog.dart', root), 'utf8'), reciters = {}, translations = {};
for (const [, fields] of catalog.matchAll(/^ {2}Reciter\(([\s\S]*?)\),$/gm)) {
  const get = k => fields.match(new RegExp(`\\b${k}: '([^']*)'`))?.[1], about = get('language') ?? get('style');
  reciters[get('id')] = get('name') + (about && about !== get('name') ? ` (${about})` : '');
}
for (const [, id, , name] of catalog.matchAll(/^ {2}TranslationEdition\('([^']*)', '([^']*)', '([^']*)'/gm)) translations[id] = name;
if (Object.keys(reciters).length < 50 || !translations['en.sahih'] || 'undefined' in reciters) throw new Error('catalog.dart is written differently now: change this part of build.mjs.');
writeFileSync(new URL('names.json', gen), JSON.stringify({reciters, translations}));

// For the page Reciters, translations and tafseer, as gen/catalog.json:
// - reciters: as the app lists them, with the recordings each surah can play: [{id, name, normal, replaced: {surah: kind},
//   hosted: [surah]}], where a kind is TimingSource's constructor (qdc, github, mp3quran, measured, ayahFiles) and '' is ayah
//   files only. The share of ayah ends in a pause, for the surahs our data site has, is in timings.json.
// - voices: the translation voices, [{id, name, language, reads}], `reads` being the translation it reads.
// - ours: the translations the app offers first and falls back to (defaultQuickTranslations, knownTranslations).
// - tafsir: the books of lib/data/tafsir.dart, [{id, name, author, language, first}], `first` when it opens first for its language.
const list = catalog.slice(catalog.indexOf('const reciters = <Reciter>['), catalog.indexOf('const translationVoices'));
const named = Object.fromEntries([...catalog.matchAll(/^const (_\w+) = TimingSource\.(\w+)\(/gm)].map(([, name, kind]) => [name, kind]));
const kind = s => s.match(/^TimingSource\.(\w+)/)?.[1] ?? named[s];
const field = (fields, k) => fields.match(new RegExp(`\\b${k}: '([^']*)'`))?.[1];
const recitations = [...list.matchAll(/^ {2}Reciter\(([\s\S]*?)\),$/gm)].map(([, fields]) => {
  const get = k => field(fields, k), about = get('language') ?? get('style');
  const replaced = Object.fromEntries([...(fields.match(/\breplaced: \{([^}]*)\}/)?.[1] ?? '').matchAll(/(\d+): ([\w.]+)/g)].map(([, n, s]) => [n, kind(s)]));
  const hosted = (fields.match(/\bhosted: \{([\d, ]*)\}/)?.[1] ?? '').split(',').filter(n => n.trim()).map(Number);
  return {id: get('id'), name: get('name') + (about && about !== get('name') ? ` (${about})` : ''), normal: kind(fields.match(/\btiming: ([\w.]+)/)?.[1] ?? '') ?? '', replaced, hosted};
});
const voiceList = catalog.slice(catalog.indexOf('const translationVoices'), catalog.indexOf('String languageOf('));
const voices = [...voiceList.matchAll(/^ {2}Reciter\((.*)\),$/gm)].map(([, f]) => ({id: field(f, 'id'), name: field(f, 'name'), language: field(f, 'language'), reads: field(f, 'textEdition')}));
const ours = [...new Set([...(catalog.match(/const defaultQuickTranslations = \[([^\]]*)\]/)?.[1] ?? '').matchAll(/'([^']+)'/g), ...catalog.matchAll(/^ {2}TranslationEdition\('([^']*)'/gm)].map(m => m[1]))];
const books = readFileSync(new URL('lib/data/tafsir.dart', root), 'utf8');
// The book that opens first for a language is its first in the list (defaultTafsirFor); other languages open English.
const tafsir = [...books.matchAll(/^ {2}TafsirBook\((\d+), (['"])(.*?)\2, (['"])(.*?)\4, '(\w+)'(?:, '[^']*')?\),$/gm)]
  .map(([, id, , name, , author, language]) => ({id: Number(id), name, author, language}))
  .map((b, i, all) => ({...b, first: all.findIndex(o => o.language === b.language) === i}));
if (!/firstWhere\(\(b\) => b\.language == want\)/.test(books)) tafsir.length = 0; // defaultTafsirFor picks another way now
if (recitations.length < 50 || !recitations.some(r => r.hosted.length) || recitations.some(r => !r.id || Object.values(r.replaced).some(k => !k) || r.hosted.some(n => !(n in r.replaced)))
  || voices.length < 5 || voices.some(v => !v.id || !v.reads) || !ours.includes('en.sahih') || tafsir.length < 5 || tafsir.filter(b => b.first).length !== 3) {
  throw new Error('The reciters, voices or tafseer books are written differently now: change this part of build.mjs.');
}
writeFileSync(new URL('catalog.json', gen), JSON.stringify({reciters: recitations, voices, ours, tafsir}));
copyFileSync(new URL('tool/qul/timings.json', root), new URL('timings.json', gen));

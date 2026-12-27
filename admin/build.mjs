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

// The names behind the ids in the statistics: {reciters: {id: name}, translations: {id: name}}.
const catalog = readFileSync(new URL('lib/data/catalog.dart', root), 'utf8'), reciters = {}, translations = {};
for (const [, fields] of catalog.matchAll(/^ {2}Reciter\(([\s\S]*?)\),$/gm)) {
  const get = k => fields.match(new RegExp(`\\b${k}: '([^']*)'`))?.[1], about = get('language') ?? get('style');
  reciters[get('id')] = get('name') + (about && about !== get('name') ? ` (${about})` : '');
}
for (const [, id, , name] of catalog.matchAll(/^ {2}TranslationEdition\('([^']*)', '([^']*)', '([^']*)'/gm)) translations[id] = name;
if (Object.keys(reciters).length < 50 || !translations['en.sahih'] || 'undefined' in reciters) throw new Error('catalog.dart is written differently now: change this part of build.mjs.');
writeFileSync(new URL('names.json', gen), JSON.stringify({reciters, translations}));

// For the Audio page: the reciters as the app lists them, and the recordings each surah can play. [{id, name, normal,
// replaced: {surah: kind}, hosted: [surah]}], where a kind is TimingSource's constructor (qdc, github, mp3quran, measured,
// ayahFiles) and '' is ayah files only. The share of ayah ends in a pause, for the surahs our data site has: timings.json.
const list = catalog.slice(catalog.indexOf('const reciters = <Reciter>['), catalog.indexOf('const translationVoices'));
const named = Object.fromEntries([...catalog.matchAll(/^const (_\w+) = TimingSource\.(\w+)\(/gm)].map(([, name, kind]) => [name, kind]));
const kind = s => s.match(/^TimingSource\.(\w+)/)?.[1] ?? named[s];
const audio = [...list.matchAll(/^ {2}Reciter\(([\s\S]*?)\),$/gm)].map(([, fields]) => {
  const get = k => fields.match(new RegExp(`\\b${k}: '([^']*)'`))?.[1], about = get('language') ?? get('style');
  const replaced = Object.fromEntries([...(fields.match(/\breplaced: \{([^}]*)\}/)?.[1] ?? '').matchAll(/(\d+): ([\w.]+)/g)].map(([, n, s]) => [n, kind(s)]));
  const hosted = (fields.match(/\bhosted: \{([\d, ]*)\}/)?.[1] ?? '').split(',').filter(n => n.trim()).map(Number);
  return {id: get('id'), name: get('name') + (about && about !== get('name') ? ` (${about})` : ''), normal: kind(fields.match(/\btiming: ([\w.]+)/)?.[1] ?? '') ?? '', replaced, hosted};
});
if (audio.length < 50 || !audio.some(r => r.hosted.length) || audio.some(r => !r.id || Object.values(r.replaced).some(k => !k) || r.hosted.some(n => !(n in r.replaced)))) {
  throw new Error('The reciters in catalog.dart are written differently now: change this part of build.mjs.');
}
writeFileSync(new URL('audio.json', gen), JSON.stringify(audio));
copyFileSync(new URL('tool/qul/timings.json', root), new URL('timings.json', gen));

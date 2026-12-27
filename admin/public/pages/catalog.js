// What the app offers of its catalog: the reciters, translation voices, text translations and tafseer books it shows, and
// which recording plays a reciter's surah where there is more than one. One document, board/catalog, as {hiddenReciters,
// hiddenVoices, hiddenTranslations, hiddenTafsir, recordings: [{reciter, surah, use}]}, which lib/data/catalog_choices.dart
// reads. `use` is 'quran.com' (the reciter's own source), 'qul' (Quran.com's file with QUL's timings, from our data site) or
// 'replacement' (the other recording in catalog.dart); what is not in it plays as catalog.dart has it. firestore.rules sees
// only the lists, so what is in them is checked here, and again by the app. The reciters, voices and books come from the
// app's files and the share of ayah ends in a pause from tool/qul/timings.json, by way of build.mjs; the translations from
// alquran.cloud, as the app gets them.

import {$, $$, CHANGED, fire, is, readLive, run, say, setState, stamp, text} from '../common.js';

const EDITIONS = 'https://api.alquran.cloud/v1/edition?format=text&type=translation'; // as lib/data/repository.dart asks
const ID = /^[a-z0-9._-]{1,64}$/; // what the app takes as an id
const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;

export const html = `<div class="ph"><div><h1 tabindex="-1">Reciters, translations and tafseer</h1><p id="ca-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="ca-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="ca-body" hidden>
<div class="seg" id="ca-tabs" role="group" aria-label="Part of the catalog"><button type="button" data-tab="reciters">Reciters</button><button type="button" data-tab="translations">Translations</button><button type="button" data-tab="tafsir">Tafseer</button></div>
<div id="ca-tools"><div class="f"><input type="search" id="ca-find" autocomplete="off" placeholder="Search"></div><div class="f" id="ca-lang-box"><select id="ca-lang" aria-label="Language"></select></div></div>
<div id="ca-chips" role="group" aria-label="Which to show"></div>
<div id="ca-off" hidden><p><b>The list of translations did not load from alquran.cloud.</b><span>Only the hidden ones are shown, so they can be shown again.</span></p><button type="button" class="btn line sm" id="ca-again">Try again</button></div>
<div id="ca-list"></div><p id="ca-live" role="status"></p>
<p class="hint">${icon('info', 's18')}<span id="ca-hint"></span></p></div>`;

// The catalog: reciters in the app's order, translation voices, the translations the app falls back to, tafseer books, the
// checks of our data site's timings, and alquran.cloud's translations (null when they did not load).
let reciters = [], voices = [], ours = [], books = [], checks = {}, editions = null;
// {hidden: {reciters, voices, translations, tafsir}: Sets, uses: Map of "id surah" → use}, as in the database and here
let saved = null, now = null, ready = false;
let tab = 'reciters'; // and in each tab, the chip chosen and what is searched for; the language of the translations
const chip = {reciters: 'all', translations: 'all', tafsir: 'all'}, find = {reciters: '', translations: '', tafsir: ''};
let lang = '';

const catalog = () => fire.fs.doc(fire.db, 'board', 'catalog');
const KINDS = ['reciters', 'voices', 'translations', 'tafsir'];
const reciterOf = id => reciters.find(r => r.id === id);
const key = (id, n) => `${id} ${n}`;
const surahName = n => fire.surahs[n - 1]?.[1] ?? `Surah ${n}`;
const choices = r => Object.keys(r.replaced).map(Number);
const copy = s => ({hidden: Object.fromEntries(KINDS.map(k => [k, new Set(s.hidden[k])])), uses: new Map(s.uses)});
const plural = (n, one, many = one + 's') => `${n} ${n === 1 ? one : many}`;
const names = new Intl.DisplayNames(['en'], {type: 'language'});
const langName = code => { try { return names.of(code) ?? code } catch { return code } };
const languageOf = id => id.split('.')[0];
const edition = id => editions?.find(e => e.id === id);
const editionName = id => edition(id)?.english || id;
const has = (q, ...words) => !q || words.join(' ').toLowerCase().includes(q.trim().toLowerCase());

// ---- What a surah can play ----

// As catalog.dart has it (Reciter.builtIn).
const builtIn = (r, n) => r.hosted.includes(n) ? 'qul' : n in r.replaced ? 'replacement' : 'quran.com';

// What it can play besides that. QUL's timings only where our data site has the file.
const offers = (r, n) => !r || !(n in r.replaced) ? [] : [
  r.normal === 'qdc' && checks[r.id]?.surahs?.[n] ? 'qul' : '',
  r.normal ? 'quran.com' : '',
  'replacement',
].filter(u => u && u !== builtIn(r, n));

const SOURCE = {
  qdc: 'Quran.com, with its own timings · word sync',
  mp3quran: 'mp3quran.net · ayah sync',
  measured: 'QuranicAudio, with our timings · ayah sync',
  ayahFiles: 'Ayah by ayah · ayah sync',
};
const label = (r, n, use) => use === 'qul' ? 'Quran.com, with QUL’s timings · word sync' : SOURCE[use === 'replacement' ? r.replaced[n] : r.normal] ?? 'As the app has it';

// How well each fits: the share of ayah ends that fall in a pause of the recording.
function fit(r, n) {
  const [qul, qdc] = checks[r.id]?.surahs?.[n] ?? [];
  const pc = x => `${Math.round(x * 1000) / 10}%`;
  if (qul !== undefined) return `Ayah ends in a pause: ${pc(qul)} with QUL’s timings, ${pc(qdc)} with Quran.com’s`;
  return r.normal === 'qdc' ? 'Quran.com’s timings do not fit its file, and QUL has none that do' : '';
}

// ---- The database ----

// Only what this page can show: an unknown reciter, voice or book, or a recording a surah cannot play, is left out, as the
// app leaves it out. Translations come from alquran.cloud, so any id is kept. All of a kind hidden is none, as in the app.
function fromStore(d) {
  const ids = (v, ok, all) => {
    const s = new Set(Array.isArray(v) ? v.filter(ok) : []);
    return all && s.size >= all ? new Set() : s;
  };
  const hidden = {
    reciters: ids(d?.hiddenReciters, id => !!reciterOf(id), reciters.length),
    voices: ids(d?.hiddenVoices, id => voices.some(v => v.id === id), voices.length),
    translations: ids(d?.hiddenTranslations, id => typeof id === 'string' && ID.test(id)),
    tafsir: ids(d?.hiddenTafsir, n => books.some(b => b.id === n), books.length),
  };
  const uses = new Map();
  for (const c of Array.isArray(d?.recordings) ? d.recordings : []) {
    const r = reciterOf(c?.reciter), k = key(c?.reciter, c?.surah);
    if (r && Number.isInteger(c.surah) && offers(r, c.surah).includes(c.use) && !uses.has(k)) uses.set(k, c.use);
  }
  return {hidden, uses};
}

// In the order of the app, so the same choices are always the same document.
const toStore = s => ({
  hiddenReciters: reciters.filter(r => s.hidden.reciters.has(r.id)).map(r => r.id),
  hiddenVoices: voices.filter(v => s.hidden.voices.has(v.id)).map(v => v.id),
  hiddenTranslations: [...s.hidden.translations].sort(),
  hiddenTafsir: books.filter(b => s.hidden.tafsir.has(b.id)).map(b => b.id),
  recordings: reciters.flatMap(r => choices(r).filter(n => s.uses.has(key(r.id, n))).map(n => ({reciter: r.id, surah: n, use: s.uses.get(key(r.id, n))}))),
});

const changed = () => ready && text(toStore(now)) !== text(toStore(saved));

// alquran.cloud's translations. Without them the page still works, only without hiding one more.
const loadEditions = () => fetch(EDITIONS).then(r => r.ok ? r.json() : Promise.reject(new Error(`${r.status}`)))
  .then(d => d.data.filter(e => ID.test(e.identifier)).map(e => ({id: e.identifier, name: e.name ?? e.identifier, english: e.englishName || e.identifier, language: e.language || languageOf(e.identifier)})))
  .catch(e => (console.warn('alquran.cloud:', e.message), null));

async function load() {
  if (!reciters.length) {
    const [c, t] = await Promise.all([fetch('/gen/catalog.json').then(r => r.json()), fetch('/gen/timings.json').then(r => r.json())]);
    ({reciters, voices, ours, tafsir: books} = c);
    checks = t.reciters;
  }
  const [d, list] = await Promise.all([fire.fs.getDoc(catalog()), editions ?? loadEditions()]);
  editions = list;
  saved = fromStore(d.data());
  now = copy(saved);
  ready = true;
}

function publish() {
  if (is.busy) return;
  if (!changed()) return say('Nothing has changed.');
  const next = toStore(now), before = toStore(saved), {fs, db} = fire;
  run('Publishing…', 'Published. Phones take it the next time the app looks for news, as it does for the notice board.', async () => {
    // Only if it is still what this page loaded: two windows never overwrite each other unseen. Its stamp in board/live tells
    // the app to read it again.
    await fs.runTransaction(db, async t => {
      const there = (await t.get(catalog())).data(), live = await readLive(t);
      if (text(toStore(fromStore(there))) !== text(before)) throw CHANGED;
      t.set(catalog(), next);
      stamp(t, live, 'catalog');
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    saved = copy(now);
    draw();
  });
}

// ---- The lists ----

let n = 0; // for the ids that tie a switch to its name

// One row with its Shown switch. `about`: text, or nodes.
function item(kind, id, title, ...about) {
  const li = document.createElement('li'), off = now.hidden[kind].has(id), i = n++;
  li.dataset.kind = kind;
  li.dataset.id = id;
  li.className = 'ca-r' + (off ? ' off' : '');
  li.innerHTML = `<div class="ca-h"><div><b id="ca-n${i}"></b><small></small></div><button type="button" class="sw" role="switch" data-do="shown" aria-labelledby="ca-n${i}"><i></i></button></div>`;
  li.querySelector('b').textContent = title;
  li.querySelector('small').append(...[off && 'Not offered in the app', ...about].filter(Boolean).flatMap((a, j) => j ? [' · ', a] : [a]));
  const sw = li.querySelector('.sw');
  sw.setAttribute('aria-checked', !off);
  sw.ariaLabel = `Show ${title} in the app`;
  return li;
}

function reciter(r) {
  const surahs = choices(r), mine = surahs.filter(n => now.uses.has(key(r.id, n))).length;
  const li = item('reciters', r.id, r.name, surahs.length && `${plural(surahs.length, 'surah')} with another recording${mine ? `, ${mine} chosen here` : ''}`);
  if (!surahs.length) return li;
  const box = document.createElement('div');
  box.className = 'ca-s';
  for (const n of surahs) {
    const use = now.uses.get(key(r.id, n)) ?? 'default', row = document.createElement('div');
    row.className = 'ca-row' + (use === 'default' ? '' : ' picked');
    row.innerHTML = '<div><b></b><span></span><small></small></div><div class="f"><select></select></div>';
    const [name, plays, about] = row.firstChild.children;
    name.textContent = `${n} · ${surahName(n)}`;
    plays.textContent = `Built in: ${label(r, n, builtIn(r, n))}`;
    about.textContent = fit(r, n);
    about.hidden = !about.textContent;
    const select = row.querySelector('select');
    select.ariaLabel = `Recording of ${surahName(n)}, ${r.name}`;
    select.dataset.surah = n;
    select.append(...[['default', 'As built in'], ...offers(r, n).map(u => [u, label(r, n, u)])].map(([value, text]) => Object.assign(document.createElement('option'), {value, text})));
    select.value = use;
    box.append(row);
  }
  li.append(box);
  return li;
}

// A heading and its list; nothing when the list is empty. Without a level, the list only.
function part(title, items, level = 'h2') {
  if (!items.length) return [];
  const ol = document.createElement('ol');
  ol.ariaLabel = title;
  ol.append(...items);
  return level ? [Object.assign(document.createElement(level), {textContent: title}), ol] : [ol];
}

// The native name of a translation, written in its own direction.
const native = e => Object.assign(document.createElement('span'), {textContent: e.name, dir: 'auto', lang: e.language});

const VIEWS = {
  reciters: {
    chips: {all: 'All', more: 'With another recording', hidden: 'Hidden'},
    rows: c => reciters.filter(r => (c === 'all' || (c === 'more' ? choices(r).length : now.hidden.reciters.has(r.id))) && has(find.reciters, r.name, r.id)),
    draw: list => part('Reciters', list.map(reciter), ''),
    none: 'No reciter matches.',
    hint: () => `A hidden reciter is not offered anywhere in the app. Someone who chose one hears ${reciters.find(r => !now.hidden.reciters.has(r.id)).name} instead, and is told so once. `
      + 'A recording chosen here plays the next time the surah is opened; a copy saved of another one is dropped and can be saved again. '
      + 'When our data site cannot be reached, QUL’s timings give way to the recording built in before them. What is saved of a hidden reciter stays in Library, to be removed.',
  },
  translations: {
    chips: {all: 'All', hidden: 'Hidden'},
    // The voices and the translations of the language chosen, then those of the chip, then those searched for.
    rows: c => {
      const off = k => id => c === 'all' || now.hidden[k].has(id), q = find.translations;
      const vs = voices.filter(v => (!lang || languageOf(v.reads) === lang) && off('voices')(v.id) && has(q, v.name, v.language, v.id, editionName(v.reads)));
      const known = (editions ?? []).filter(e => (!lang || e.language === lang) && off('translations')(e.id) && has(q, e.name, e.english, e.id, langName(e.language)));
      // Hidden, but not in alquran.cloud's list (or it did not load): still here, to be shown again, and hidden again
      // until it is published.
      const gone = [...new Set([...saved.hidden.translations, ...now.hidden.translations])]
        .filter(id => !edition(id) && off('translations')(id) && (!lang || languageOf(id) === lang) && has(q, id, langName(languageOf(id))));
      return [...vs.map(v => ['voice', v]), ...known.map(e => ['text', e]), ...gone.map(id => ['gone', id])];
    },
    draw: list => {
      const voiceRows = list.filter(([k]) => k === 'voice').map(([, v]) => item('voices', v.id, v.name, v.language, `reads ${editionName(v.reads)}`));
      const text = list.filter(([k]) => k === 'text').map(([, e]) => e), byLang = Map.groupBy(text, e => e.language);
      const langs = [...byLang.keys()].sort((a, b) => langName(a).localeCompare(langName(b)));
      const gone = list.filter(([k]) => k === 'gone').map(([, id]) => item('translations', id, id, editions ? 'not in alquran.cloud’s list now' : ''));
      return [
        ...part('Translation audio', voiceRows),
        ...(text.length ? [Object.assign(document.createElement('h2'), {textContent: 'Translation text'})] : []),
        ...langs.flatMap(l => part(`${langName(l)} · ${byLang.get(l).length}`, byLang.get(l).map(e =>
          item('translations', e.id, e.english, e.name !== e.english && native(e), e.id, ours.includes(e.id) && 'the app’s own')), 'h3')),
        ...part(editions ? 'Hidden, not in the list' : 'Hidden', gone),
      ];
    },
    none: 'No translation matches.',
    hint: () => 'A hidden voice or translation is not offered anywhere in the app. Someone who reads a hidden translation gets the app’s own one '
      + 'in the same language, else Saheeh International, and is told so once; a hidden voice gives way to another one for their translation. '
      + 'The list is alquran.cloud’s, as the app gets it.',
  },
  tafsir: {
    chips: {all: 'All', hidden: 'Hidden'},
    rows: c => books.filter(b => (c === 'all' || now.hidden.tafsir.has(b.id)) && has(find.tafsir, b.name, b.author, langName(b.language))),
    draw: list => [...Map.groupBy(list, b => b.language)].flatMap(([l, some]) => part(`${langName(l)} · ${some.length}`,
      some.map(b => item('tafsir', b.id, b.name, b.author, b.first && `opens first for ${langName(l)} readers`)))),
    none: 'No book matches.',
    hint: () => 'A hidden book is not offered in the app. Someone who reads it gets the one that opens first for their language, '
      + 'else another one shown in that language, else the first one shown, and is told so once.',
  },
};

function summary() {
  const h = now.hidden, picked = now.uses.size;
  const off = [plural(h.reciters.size, 'reciter'), plural(h.voices.size, 'voice'), plural(h.translations.size, 'translation'), plural(h.tafsir.size, 'tafseer book')]
    .filter(s => !s.startsWith('0 '));
  return [off.length && `${off.join(', ')} hidden`, picked && `${plural(picked, 'recording')} chosen`].filter(Boolean).join(' · ');
}

function draw() {
  if (!$('ca-body')) return; // signed out meanwhile
  const view = VIEWS[tab];
  for (const b of $$('#ca-tabs button')) b.ariaPressed = b.dataset.tab === tab;
  $('ca-find').value = find[tab];
  $('ca-find').ariaLabel = {reciters: 'Search reciters', translations: 'Search translations and voices', tafsir: 'Search tafseer books'}[tab];
  $('ca-lang-box').hidden = tab !== 'translations';
  if (tab === 'translations') {
    const count = Map.groupBy([...voices.map(v => languageOf(v.reads)), ...(editions ?? []).map(e => e.language)], l => l);
    const langs = [...count.keys()].sort((a, b) => langName(a).localeCompare(langName(b)));
    if (!langs.includes(lang)) lang = '';
    $('ca-lang').replaceChildren(...[['', `All languages · ${langs.length}`], ...langs.map(l => [l, `${langName(l)} · ${count.get(l).length}`])]
      .map(([value, text]) => Object.assign(document.createElement('option'), {value, text})));
    $('ca-lang').value = lang;
  }
  $('ca-off').hidden = tab !== 'translations' || !!editions;
  $('ca-chips').replaceChildren(...Object.entries(view.chips).map(([c, name]) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.dataset.chip = c;
    b.ariaPressed = c === chip[tab];
    b.append(name, Object.assign(document.createElement('span'), {textContent: view.rows(c).length}));
    return b;
  }));
  n = 0;
  const rows = view.rows(chip[tab]);
  $('ca-list').replaceChildren(...view.draw(rows));
  if (!rows.length) $('ca-list').append(Object.assign(document.createElement('p'), {className: 'ca-none', textContent: chip[tab] === 'hidden' && !find[tab] ? 'Nothing is hidden.' : view.none}));
  $('ca-hint').textContent = view.hint();
  const about = summary();
  setState('ca-state', ...changed() ? ['wait', about || 'As built', 'Changed here, not published yet'] : about ? ['ok', about, 'In the app'] : ['', 'Nothing hidden', 'As built in the app']);
}

// What was said is about the list before.
function edited(tell) {
  if (!is.busy && $$('#catalog [data-reload]')[0].hidden) say();
  draw();
  $('ca-live').textContent = tell;
}

// One of each kind stays, so that the app always has something to offer.
const LAST = {reciters: 'One reciter at least stays in the app.', voices: 'One translation voice at least stays in the app.',
  translations: 'One translation at least stays in the app.', tafsir: 'One tafseer book at least stays in the app.'};
const all = kind => ({reciters, voices, tafsir: books})[kind].length;
// Without alquran.cloud's list only what was hidden is here, so hiding it again leaves the app as it was.
const shownLeft = kind => kind !== 'translations' ? all(kind) - now.hidden[kind].size
  : editions ? editions.filter(e => !now.hidden.translations.has(e.id)).length : Infinity;

function flip(li) {
  const kind = li.dataset.kind, id = kind === 'tafsir' ? Number(li.dataset.id) : li.dataset.id, hide = !now.hidden[kind].has(id);
  if (hide && shownLeft(kind) <= 1) return say(LAST[kind], 'bad');
  hide ? now.hidden[kind].add(id) : now.hidden[kind].delete(id);
  const name = li.querySelector('b').textContent;
  edited(`${name} is ${hide ? 'hidden' : 'shown'}. Nothing is public until you publish.`);
  $('ca-list').querySelector(`[data-kind=${kind}][data-id="${li.dataset.id}"] .sw`)?.focus();
}

// ---- What app.js calls ----

export const unsaved = () => changed();

export function start() {
  saved = now = null;
  ready = false;
  tab = 'reciters';
  lang = '';
  Object.assign(chip, {reciters: 'all', translations: 'all', tafsir: 'all'});
  Object.assign(find, {reciters: '', translations: '', tafsir: ''});
  $('ca-publish').onclick = publish;
  $('ca-tabs').onclick = e => {
    const b = e.target.closest('button');
    if (!b || b.dataset.tab === tab) return;
    tab = b.dataset.tab;
    draw();
  };
  $('ca-find').oninput = e => (find[tab] = e.target.value, draw());
  $('ca-lang').onchange = e => (lang = e.target.value, draw());
  $('ca-chips').onclick = e => {
    const b = e.target.closest('button');
    if (!b) return;
    chip[tab] = b.dataset.chip;
    draw();
    $('ca-chips').querySelector('[aria-pressed=true]').focus();
  };
  $('ca-again').onclick = () => run('Loading the translations…', '', async () => {
    editions = await loadEditions();
    if (!editions) throw Object.assign(new Error('no list'), {code: 'unavailable'});
  }).then(draw);
  $('ca-list').onclick = e => {
    const b = e.target.closest('[data-do=shown]');
    if (b && !is.busy) flip(b.closest('li'));
  };
  $('ca-list').onchange = e => {
    const s = e.target.closest('select');
    if (!s) return;
    const r = reciterOf(s.closest('li').dataset.id), n = Number(s.dataset.surah);
    if (is.busy) return s.value = now.uses.get(key(r.id, n)) ?? 'default';
    s.value === 'default' ? now.uses.delete(key(r.id, n)) : now.uses.set(key(r.id, n), s.value);
    edited(`${surahName(n)}, ${r.name}: ${s.value === 'default' ? 'as built in' : label(r, n, s.value)}.`);
    $('ca-list').querySelector(`[data-id="${r.id}"] select[data-surah="${n}"]`)?.focus();
  };
}

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('ca-body') || $('catalog').hidden || !again && changed()) return;
  if (!await run('Loading…', '', load, {retry: true}) || !$('ca-body')) return;
  $('ca-body').hidden = $('ca-publish').hidden = false;
  draw();
}

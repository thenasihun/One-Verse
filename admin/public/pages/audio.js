// Which reciters the app offers, and which recording plays a reciter's surah where there is more than one. One document,
// board/audio, as {hidden: [id], recordings: [{reciter, surah, use}]}, which lib/data/audio_choices.dart reads. `use` is
// 'quran.com' (the reciter's own source), 'qul' (Quran.com's file with QUL's timings, from our data site) or 'replacement'
// (the other recording in catalog.dart); what is not in it plays as catalog.dart has it. firestore.rules sees only two lists,
// so what is in them is checked here, and again by the app. The reciters come from catalog.dart and the share of ayah ends
// in a pause from tool/qul/timings.json, both by way of build.mjs.

import {$, $$, CHANGED, fire, is, run, say, setState, text} from '../common.js';

const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;

export const html = `<div class="ph"><div><h1 tabindex="-1">Audio</h1><p id="au-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="au-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="au-body" hidden>
<div id="au-chips" role="group" aria-label="Which reciters to show"></div>
<ol id="au-list"></ol><p id="au-live" role="status"></p>
<p class="hint">${icon('info', 's18')}<span id="au-hint"></span></p></div>`;

let list = [], checks = {}; // the reciters, in the app's order, and the checks of our data site's timings
let saved = null, now = null, ready = false; // {hidden: Set of ids, uses: Map of "id surah" → use}, as in the database and here
let shown = 'all'; // the chip that is chosen

const audio = () => fire.fs.doc(fire.db, 'board', 'audio');
const byId = id => list.find(r => r.id === id);
const key = (id, n) => `${id} ${n}`;
const surahName = n => fire.surahs[n - 1]?.[1] ?? `Surah ${n}`;
const choices = r => Object.keys(r.replaced).map(Number);
const copy = s => ({hidden: new Set(s.hidden), uses: new Map(s.uses)});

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

// Only what this page can show: an unknown reciter, or a recording a surah cannot play, is left out, as the app leaves it out.
function fromStore(d) {
  const hidden = new Set((Array.isArray(d?.hidden) ? d.hidden : []).filter(id => typeof id === 'string' && byId(id)));
  const uses = new Map();
  for (const c of Array.isArray(d?.recordings) ? d.recordings : []) {
    const r = byId(c?.reciter), k = key(c?.reciter, c?.surah);
    if (r && Number.isInteger(c.surah) && offers(r, c.surah).includes(c.use) && !uses.has(k)) uses.set(k, c.use);
  }
  if (hidden.size >= list.length) hidden.clear(); // so does the app
  return {hidden, uses};
}

// In the order of the app, so the same choices are always the same document.
const toStore = s => ({
  hidden: list.filter(r => s.hidden.has(r.id)).map(r => r.id),
  recordings: list.flatMap(r => choices(r).filter(n => s.uses.has(key(r.id, n))).map(n => ({reciter: r.id, surah: n, use: s.uses.get(key(r.id, n))}))),
});

const changed = () => ready && text(toStore(now)) !== text(toStore(saved));

async function load() {
  if (!list.length) {
    [list, checks] = await Promise.all([fetch('/gen/audio.json').then(r => r.json()), fetch('/gen/timings.json').then(r => r.json()).then(t => t.reciters)]);
  }
  saved = fromStore((await fire.fs.getDoc(audio())).data());
  now = copy(saved);
  ready = true;
}

function publish() {
  if (is.busy) return;
  if (!changed()) return say('Nothing has changed.');
  const next = toStore(now), before = toStore(saved), {fs, db} = fire;
  run('Publishing…', 'Published. Phones take it the next time the app looks for news, as it does for the notice board.', async () => {
    // Only if it is still what this page loaded: two windows never overwrite each other unseen.
    await fs.runTransaction(db, async t => {
      if (text(toStore(fromStore((await t.get(audio())).data()))) !== text(before)) throw CHANGED;
      t.set(audio(), next);
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    saved = copy(now);
    draw();
  });
}

// ---- The list ----

const CHIPS = {all: 'All', more: 'With another recording', hidden: 'Hidden'};
const inChip = (chip, r) => chip === 'all' || (chip === 'more' ? choices(r).length > 0 : now.hidden.has(r.id));

function reciter(r, i) {
  const li = document.createElement('li'), off = now.hidden.has(r.id), surahs = choices(r);
  li.dataset.id = r.id;
  li.className = 'au-r' + (off ? ' off' : '');
  li.innerHTML = `<div class="au-h"><div><b id="au-n${i}"></b><small></small></div><button type="button" class="sw" role="switch" data-do="shown" aria-labelledby="au-n${i}"><i></i></button></div>`;
  li.querySelector('b').textContent = r.name;
  const mine = surahs.filter(n => now.uses.has(key(r.id, n))).length;
  li.querySelector('small').textContent = [off && 'Not offered in the app',
    surahs.length && `${surahs.length === 1 ? '1 surah' : `${surahs.length} surahs`} with another recording${mine ? `, ${mine} chosen here` : ''}`].filter(Boolean).join(' · ');
  const sw = li.querySelector('.sw');
  sw.setAttribute('aria-checked', !off);
  sw.ariaLabel = `Show ${r.name} in the app`;
  if (!surahs.length) return li;
  const box = document.createElement('div');
  box.className = 'au-s';
  for (const n of surahs) {
    const use = now.uses.get(key(r.id, n)) ?? 'default', row = document.createElement('div');
    row.className = 'au-row' + (use === 'default' ? '' : ' picked');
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

function draw() {
  if (!$('au-body')) return; // signed out meanwhile
  const off = now.hidden.size, picked = now.uses.size;
  $('au-chips').replaceChildren(...Object.entries(CHIPS).map(([chip, name]) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.dataset.chip = chip;
    b.ariaPressed = chip === shown;
    b.append(name, Object.assign(document.createElement('span'), {textContent: list.filter(r => inChip(chip, r)).length}));
    return b;
  }));
  const some = list.map(reciter).filter((li, i) => inChip(shown, list[i]));
  $('au-list').replaceChildren(...some);
  if (!some.length) $('au-list').append(Object.assign(document.createElement('li'), {className: 'au-none', textContent: 'No reciter is hidden.'}));
  const stand = list.find(r => !now.hidden.has(r.id));
  $('au-hint').textContent = `A hidden reciter is not offered anywhere in the app. Someone who chose one hears ${stand.name} instead, and is told so once. `
    + 'A recording chosen here plays the next time the surah is opened; a copy saved of another one is dropped and can be saved again. '
    + 'When our data site cannot be reached, QUL’s timings give way to the recording built in before them.';
  const count = `${list.length - off} of ${list.length} shown` + (picked ? `, ${picked === 1 ? '1 recording' : `${picked} recordings`} chosen` : '');
  setState('au-state', ...changed() ? ['wait', count, 'Changed here, not published yet'] : [off || picked ? 'ok' : '', count, off || picked ? 'In the app' : 'As built in the app']);
}

// What was said is about the list before.
function edited(tell) {
  if (!is.busy && $$('#audio [data-reload]')[0].hidden) say();
  draw();
  $('au-live').textContent = tell;
}

// ---- What app.js calls ----

export const unsaved = () => changed();

export function start() {
  saved = now = null;
  ready = false;
  shown = 'all';
  $('au-publish').onclick = publish;
  $('au-chips').onclick = e => {
    const b = e.target.closest('button');
    if (!b) return;
    shown = b.dataset.chip;
    draw();
    $('au-chips').querySelector('[aria-pressed=true]').focus();
  };
  $('au-list').onclick = e => {
    const b = e.target.closest('[data-do=shown]');
    if (!b || is.busy) return;
    const r = byId(b.closest('li').dataset.id), hide = !now.hidden.has(r.id);
    if (hide && now.hidden.size >= list.length - 1) return say('One reciter at least stays in the app.', 'bad');
    hide ? now.hidden.add(r.id) : now.hidden.delete(r.id);
    edited(`${r.name} is ${hide ? 'hidden' : 'shown'}. Nothing is public until you publish.`);
    $('au-list').querySelector(`[data-id="${r.id}"] .sw`)?.focus();
  };
  $('au-list').onchange = e => {
    const s = e.target.closest('select');
    if (!s) return;
    const r = byId(s.closest('li').dataset.id), n = Number(s.dataset.surah);
    if (is.busy) return s.value = now.uses.get(key(r.id, n)) ?? 'default';
    s.value === 'default' ? now.uses.delete(key(r.id, n)) : now.uses.set(key(r.id, n), s.value);
    edited(`${surahName(n)}, ${r.name}: ${s.value === 'default' ? 'as built in' : label(r, n, s.value)}.`);
    $('au-list').querySelector(`[data-id="${r.id}"] select[data-surah="${n}"]`)?.focus();
  };
}

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('au-body') || $('audio').hidden || !again && changed()) return;
  if (!await run('Loading…', '', load, {retry: true}) || !$('au-body')) return;
  $('au-body').hidden = $('au-publish').hidden = false;
  draw();
}

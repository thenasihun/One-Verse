// The Mood lists: feelings and moments, each in groups, each with the Quran passages the app shows one at a time. All of it is
// one public document, board/mood, as {feelings: {groups, items}, moments: {groups, items}}, which the app's Mood screen is to
// read (it is not built yet):
//   group    {id, en, ur}
//   item     {id, group, en, ur, on, passages, and home (feelings: its place among the Home chips, 0 for none) or topics
//            (moments: the QUL topics its suggestions come from)}
//   passage  {s, a, b, ok, note, from}: surah s, ayahs a to b, whether it was checked, a note, and where it came from
// firestore.rules sees only its shape, so each item is checked here before it is written. The first lists and QUL's topics
// come from our data website (tool/qul/site.mjs), the text of the passages from alquran.cloud.

import {$, $$, CHANGED, ask, fire, is, run, say, setState, text, tidy} from '../common.js';
import {draggable} from './mood-drag.js';

const DATA = 'https://nasihun-one-verse-data.web.app/', TEXT = 'https://api.alquran.cloud/v1/surah/';
const EDITIONS = ['quran-uthmani', 'ur.jalandhry', 'en.sahih'];
const KINDS = ['feelings', 'moments'], ONE = {feelings: 'feeling', moments: 'moment'}, NAME = {feelings: 'Feelings', moments: 'Moments'};
// `bytes`: well under the 1 MiB a document may have.
const MOST = {groups: 20, items: 100, passages: 40, home: 6, topics: 20, note: 200, from: 100, bytes: 500e3};

const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
const GRIP = `<span class="mo-grip" data-grip aria-hidden="true">${icon('grip', 's18')}</span>`;

// Material Icons, by Google (Apache 2.0)
export const html = `<svg hidden><symbol id="i-grip" viewBox="0 0 24 24"><path d="M11 18c0 1.1-.9 2-2 2s-2-.9-2-2 .9-2 2-2 2 .9 2 2zm-2-8c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm0-6c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm6 4c1.1 0 2-.9 2-2s-.9-2-2-2-2 .9-2 2 .9 2 2 2zm0 2c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm0 6c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2z"/></symbol></svg>
<div class="ph"><div><h1 tabindex="-1">Mood</h1><p id="mo-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="mo-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="mo-start" hidden>${icon('mood')}<b>Nothing here yet</b><p>The app’s Mood screen will take its feelings and moments from here, each with its passages. The suggested lists are a beginning: none of their passages is checked yet. Nothing is public until you publish.</p><button type="button" class="btn gold2 sm" id="mo-begin">Start from the suggested lists</button></div>
<div id="mo-body" hidden>
<p class="hint">${icon('info', 's18')}<span>Everything here becomes public when it is published, the notes too: the app reads it without a sign-in. The app’s Mood screen is not out yet, so nobody sees it for now.</span></p>
<div class="mo-bar"><div class="seg" id="mo-tabs" role="group" aria-label="Which list"><button type="button" data-kind="feelings">Feelings<span></span></button><button type="button" data-kind="moments">Moments<span></span></button></div><p id="mo-sum"></p></div>
<p id="mo-home"></p>
<div id="mo-groups" data-zone="group" data-axis="y"></div>
<button type="button" class="btn line sm" id="mo-add-group">${icon('add', 's18')}Add a group</button>
<p class="mo-live" id="mo-live" role="status"></p></div>

<dialog id="mo-box" aria-labelledby="mo-title">
<div class="mo-top"><div><small id="mo-where"></small><h2 id="mo-title" tabindex="-1"></h2></div><button type="button" class="btn line sm" id="mo-close">Close</button></div>
<div class="mo-cols">
<div class="mo-left" data-drop="passage">
<div class="told"><p class="say" role="status"></p></div>
<div class="g2"><div><label class="f">English name<span class="cnt" id="mo-c-en"></span><input id="mo-en" maxlength="40" autocomplete="off" aria-describedby="mo-e-en"></label><p class="err" id="mo-e-en"></p></div>
<div><label class="f">Urdu name<span class="cnt" id="mo-c-ur"></span><input id="mo-ur" class="ur-in" lang="ur" dir="rtl" maxlength="40" autocomplete="off" aria-describedby="mo-e-ur"></label><p class="err" id="mo-e-ur"></p></div></div>
<div class="mo-row"><label class="f">Group<select id="mo-group"></select></label><label class="f" id="mo-home-f">Home chip<select id="mo-homes" aria-describedby="mo-home-full"></select></label>
<div class="mo-flip"><b id="mo-on-l">Shown in the app</b><button type="button" class="sw" role="switch" id="mo-on" aria-labelledby="mo-on-l"><i></i></button></div></div>
<p class="hint" id="mo-home-full" hidden>${icon('info', 's18')}<span>Home shows 6 at most. Take one off Home first.</span></p>
<div class="mo-acts"><span id="mo-move"><button type="button" class="btn line sm" data-step="first">First</button><button type="button" class="btn line sm" data-step="-1">Earlier</button><button type="button" class="btn line sm" data-step="1">Later</button></span><button type="button" class="btn line sm" id="mo-remove">${icon('bin', 's18')}Remove</button></div>
<h3 class="mo-h">Passages <small id="mo-count"></small></h3>
<p class="hint">${icon('info', 's18')}<span>The app shows them one at a time, in this order. Drag them, or use the arrows.</span></p>
<ol id="mo-passages" data-zone="passage" data-axis="y" aria-label="Passages, in the order of the app"></ol>
<p id="mo-empty">No passage yet. Add one from the right: by its reference, or from a topic.</p>
</div>
<div class="mo-right">
<h3 class="mo-h">Add passages</h3>
<form id="mo-ref-form" novalidate autocomplete="off"><label class="f">By reference<input id="mo-ref" placeholder="94:5-8 or 2:255" aria-describedby="mo-e-ref"></label><button type="submit" class="btn line sm">Add</button><p class="err" id="mo-e-ref"></p></form>
<section id="mo-own"><h4>From its topics</h4><ul class="mo-chips" id="mo-topics" aria-label="QUL topics of this moment"></ul><div id="mo-own-list"></div></section>
<section><label class="f">Search QUL’s topics<input id="mo-find" type="search" placeholder="patience, rain, mercy…" autocomplete="off"></label><div id="mo-found"></div></section>
<p class="hint">${icon('info', 's18')}<span>Drag one into the passages, or press Add. Neighbouring ayahs can be joined into one passage.</span></p>
</div></div>
<p class="mo-live" id="mo-box-live" role="status"></p>
</dialog>

<dialog id="mo-new" aria-labelledby="mo-new-title"><form id="mo-new-form" novalidate autocomplete="off"><h2 id="mo-new-title"></h2><p id="mo-new-text"></p>
<div><label class="f">English name<span class="cnt" id="mo-c-new-en"></span><input id="mo-new-en" maxlength="40" aria-describedby="mo-e-new-en"></label><p class="err" id="mo-e-new-en"></p></div>
<div><label class="f">Urdu name<span class="cnt" id="mo-c-new-ur"></span><input id="mo-new-ur" class="ur-in" lang="ur" dir="rtl" maxlength="40" aria-describedby="mo-e-new-ur"></label><p class="err" id="mo-e-new-ur"></p></div>
<div class="acts"><button type="button" class="btn line" id="mo-new-cancel">Cancel</button><button type="submit" class="btn gold2" id="mo-new-ok">Add</button></div></form></dialog>`;

let saved = null, board = null, ready = false; // as in the database (null: not there yet), and as on the page
let kind = 'feelings', now = null, adding = null; // the list that is shown, the item in the box, and where a new one goes
let joined = new Set(); // neighbouring ayahs shown as one suggestion, as "2:153-157"
const opened = new WeakSet(); // passages shown whole

const mood = () => fire.fs.doc(fire.db, 'board', 'mood');
const list = () => board[kind];
const byId = id => list().items.find(i => i.id === id);
const groupOf = it => list().groups.find(g => g.id === it.group);
const changed = () => ready && text(board) !== text(saved);
const sura = s => fire.surahs[s - 1]; // [number, name, Arabic name, ayahs]
const ref = p => `${sura(p.s)?.[1] ?? 'Surah'} ${p.s}:${p.a}${p.b > p.a ? '–' + p.b : ''}`;
const same = (p, q) => p.s === q.s && p.a === q.a && p.b === q.b;
const several = (n, one) => `${n} ${one}${n === 1 ? '' : 's'}`;
const checked = (ps, what = '') => `${ps.filter(p => p.ok).length} of ${ps.length}${what} checked`;
const whole = (n, low, high) => Number.isInteger(n) && n >= low && n <= high;
const css = s => CSS.escape(s);

// ---- The database ----

// The same shape whatever was stored, so that two versions can be compared as text.
const toGroup = g => ({id: g?.id ?? '', en: g?.en ?? '', ur: g?.ur ?? ''});
const toPassage = p => ({s: p?.s, a: p?.a, b: p?.b, ok: p?.ok === true, note: p?.note ?? '', from: p?.from ?? ''});
const toItem = k => it => ({id: it?.id ?? '', group: it?.group ?? '', en: it?.en ?? '', ur: it?.ur ?? '', on: it?.on !== false,
  ...k === 'feelings' ? {home: it?.home ?? 0} : {topics: [...it?.topics ?? []]}, passages: (it?.passages ?? []).map(toPassage)});
const toList = (k, l) => ({groups: (l?.groups ?? []).map(toGroup), items: (l?.items ?? []).map(toItem(k))});
const fromStore = d => d ? Object.fromEntries(KINDS.map(k => [k, toList(k, d[k])])) : null;

async function load() {
  saved = fromStore((await fire.fs.getDoc(mood())).data());
  board = structuredClone(saved);
  ready = true;
}

const ID = /^[a-z0-9-]{1,40}$/;
const named = x => typeof x.en === 'string' && typeof x.ur === 'string' && !!x.en.trim() && !!x.ur.trim() && x.en.length <= 40 && x.ur.length <= 40;

// What is wrong, in words, or '' when all of it can be written. The rules cannot look inside the lists, and the app trusts them.
function wrong(m) {
  for (const k of KINDS) {
    const {groups, items} = m[k], K = NAME[k], gids = new Set(), ids = new Set();
    if (groups.length > MOST.groups) return `${K} has ${groups.length} groups. ${MOST.groups} is the most.`;
    if (items.length > MOST.items) return `${K} has ${items.length}. ${MOST.items} is the most.`;
    for (const g of groups) {
      if (!ID.test(g.id) || gids.has(g.id)) return `${K}: the group “${g.en}” has a wrong id, ${g.id}.`;
      gids.add(g.id);
      if (!named(g)) return `${K}: the group “${g.en || g.ur}” needs a name in English and in Urdu, up to 40 letters each.`;
    }
    for (const it of items) {
      const who = `“${it.en || it.id}” in ${K}`;
      if (!ID.test(it.id) || ids.has(it.id)) return `${who} has a wrong id, ${it.id}.`;
      ids.add(it.id);
      if (!named(it)) return `${who} needs a name in English and in Urdu, up to 40 letters each.`;
      if (!gids.has(it.group)) return `${who} is in no group.`;
      if (k === 'feelings' && !whole(it.home, 0, MOST.home)) return `${who} has a wrong Home chip, ${it.home}.`;
      if (k === 'moments' && !(it.topics.length <= MOST.topics && it.topics.every(t => whole(t, 1, 1e6)))) return `${who} has wrong topics.`;
      if (it.passages.length > MOST.passages) return `${who} has ${it.passages.length} passages. ${MOST.passages} is the most.`;
      for (const [i, p] of it.passages.entries()) {
        const ayahs = whole(p.s, 1, 114) && sura(p.s)[3];
        if (!(ayahs && whole(p.a, 1, ayahs) && whole(p.b, p.a, ayahs))) return `${who}: passage ${i + 1}, ${p.s}:${p.a}-${p.b}, is not in the Quran.`;
        if (typeof p.note !== 'string' || p.note.length > MOST.note) return `${who}: the note on ${ref(p)} is longer than ${MOST.note} letters.`;
        if (typeof p.from !== 'string' || p.from.length > MOST.from) return `${who}: where ${ref(p)} came from is too long.`;
      }
    }
    if (k === 'feelings') {
      const homes = items.map(i => i.home).filter(Boolean).sort((a, b) => a - b);
      if (homes.some((h, i) => h !== i + 1)) return `The Home chips are numbered ${homes.join(', ')}. Number them 1 to ${homes.length}, without gaps.`;
    }
  }
  const bytes = new Blob([JSON.stringify(m)]).size;
  return bytes > MOST.bytes ? `It is ${Math.round(bytes / 1e3)} KB, and ${MOST.bytes / 1e3} KB is the most. Make notes shorter, or remove passages.` : '';
}

function publish() {
  if (is.busy || !ready) return;
  if (!changed()) return say('Nothing has changed.');
  const next = structuredClone(board), bad = wrong(next);
  if (bad) return say(`Not published yet. ${bad}`, 'bad');
  run('Publishing…', 'Published. The app’s Mood screen is not out yet, so nobody sees it there for now.', async () => {
    const {fs, db} = fire;
    // Only if the lists are still what this page loaded: two windows never overwrite each other unseen.
    await fs.runTransaction(db, async t => {
      if (text(fromStore((await t.get(mood())).data())) !== text(saved)) throw CHANGED;
      t.set(mood(), next);
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    saved = next;
    draw();
  });
}

// The suggested lists, as tool/qul/site.mjs made them. They are only on this page until they are published.
function begin() {
  run('Getting the suggested lists…', '', async () => {
    const r = await fetch(DATA + 'mood/start.json').catch(() => null);
    if (!r?.ok) throw Object.assign(new Error('no lists'), {code: 'unavailable'});
    board = fromStore(await r.json());
    for (const k of KINDS) together(board[k]);
    kind = 'feelings';
    draw();
  }).then(ok => {
    if (!ok) return;
    const n = KINDS.map(k => board[k].items.length), ps = KINDS.flatMap(k => board[k].items.flatMap(i => i.passages)).length;
    say(`Here are ${n[0]} feelings and ${n[1]} moments, with ${ps} passages. Look through them, then press “Publish changes”.`, 'good');
    $('mo-tabs').querySelector('[aria-pressed=true]').focus();
  });
}

// ---- The lists ----

// The items of a group stand together, in the order of the groups: that is how the app shows them. One without a group
// stays at the end, so that checking it says so.
function together(l = list()) {
  const there = new Set(l.groups.map(g => g.id));
  l.items = [...l.groups.flatMap(g => l.items.filter(i => i.group === g.id)), ...l.items.filter(i => !there.has(i.group))];
}

function draw() {
  if (!$('mo-body')) return; // signed out meanwhile
  $('mo-start').hidden = !ready || !!board;
  $('mo-body').hidden = !board;
  $('mo-publish').hidden = !ready;
  drawState();
  if (!board) return;
  for (const b of $('mo-tabs').children) {
    b.ariaPressed = b.dataset.kind === kind;
    b.lastChild.textContent = board[b.dataset.kind].items.length;
  }
  const {groups, items} = list(), homes = kind === 'feelings' ? items.filter(i => i.home).sort((a, b) => a.home - b.home) : [];
  $('mo-sum').textContent = `${several(items.length, ONE[kind])} in ${several(groups.length, 'group')} · ${checked(items.flatMap(i => i.passages), ' passages')}`;
  $('mo-home').hidden = !homes.length;
  $('mo-home').textContent = `On Home, in this order: ${homes.map(i => i.en).join(', ')}`;
  $('mo-groups').replaceChildren(...groups.map((g, at) => section(g, at, groups.length)));
  $('mo-add-group').hidden = groups.length >= MOST.groups;
}

function drawState() {
  if (!board) return setState('mo-state', '', 'Not started', 'Nothing is published yet');
  const all = KINDS.flatMap(k => board[k].items.flatMap(i => i.passages)), done = checked(all, ' passages');
  setState('mo-state', ...changed() ? ['wait', 'Unpublished changes', `Changed here, not published yet · ${done}`] : ['ok', 'Published', done]);
}

const SECTION = `<div class="mo-gh" data-grip>${GRIP}<input data-name="en" maxlength="40" autocomplete="off"><input data-name="ur" class="mo-ur" lang="ur" dir="rtl" maxlength="40" autocomplete="off"><small></small>
<button type="button" data-do="up">${icon('up', 's22')}</button><button type="button" data-do="down">${icon('down', 's22')}</button><button type="button" data-do="drop-group">${icon('bin', 's18')}</button></div><ol data-zone="item" data-axis="x"></ol>`;

function section(g, at, n) {
  const box = document.createElement('section'), mine = list().items.filter(i => i.group === g.id), part = what => box.querySelector(`[data-do=${what}]`);
  Object.assign(box.dataset, {drag: 'group', drop: 'item', id: g.id});
  box.innerHTML = SECTION;
  const [en, ur] = box.querySelectorAll('input');
  en.value = en.defaultValue = g.en;
  ur.value = ur.defaultValue = g.ur;
  en.ariaLabel = `English name of the group ${g.en}`;
  ur.ariaLabel = `Urdu name of the group ${g.en}`;
  box.querySelector('small').textContent = `${mine.length} · ${checked(mine.flatMap(i => i.passages))}`;
  part('up').ariaLabel = `Move ${g.en} up`;
  part('down').ariaLabel = `Move ${g.en} down`;
  part('up').disabled = at === 0;
  part('down').disabled = at === n - 1;
  part('drop-group').ariaLabel = `Remove the group ${g.en}`;
  part('drop-group').hidden = mine.length > 0; // only an empty one
  const ol = box.querySelector('ol');
  ol.ariaLabel = `${g.en}, in the order of the app`;
  ol.append(...mine.map(card), adder(g));
  return box;
}

const CARD = `<button type="button" class="mo-open" data-do="open" data-grip><b></b><span class="mo-ur" lang="ur" dir="rtl"></span><span class="mo-meta"><span class="mo-done"><i></i></span><small></small></span></button>
${GRIP}<button type="button" class="sw" role="switch" data-do="on"><i></i></button>`;

function card(it) {
  const li = document.createElement('li'), ps = it.passages, ok = ps.filter(p => p.ok).length;
  li.className = 'mo-card' + (it.on ? '' : ' off');
  Object.assign(li.dataset, {drag: 'item', id: it.id});
  li.innerHTML = CARD;
  li.querySelector('b').textContent = it.en;
  li.querySelector('.mo-ur').textContent = it.ur;
  li.querySelector('small').textContent = ps.length ? `${ok} of ${ps.length} checked` : 'No passage yet';
  li.querySelector('.mo-done i').style.width = ps.length ? `${ok / ps.length * 100}%` : '0';
  if (it.home) li.querySelector('.mo-meta').append(Object.assign(document.createElement('span'), {className: 'pill wait', textContent: `Home ${it.home}`}));
  const on = li.querySelector('[data-do=on]');
  on.ariaChecked = it.on;
  on.ariaLabel = `Show ${it.en} in the app`;
  return li;
}

function adder(g) {
  const li = document.createElement('li'), b = document.createElement('button');
  li.className = 'mo-add';
  b.type = 'button';
  b.dataset.do = 'add-item';
  b.innerHTML = icon('add', 's18');
  b.append(`Add a ${ONE[kind]}`);
  b.ariaLabel = `Add a ${ONE[kind]} to ${g.en}`;
  li.append(b);
  return li;
}

// What was said is about the lists before.
function edited(tell = '') {
  if (!is.busy && $$('#mood [data-reload]')[0].hidden) say();
  draw();
  if ($('mo-box').open) drawBox();
  live(tell);
}

const live = t => $($('mo-box').open ? 'mo-box-live' : 'mo-live').textContent = t;
const focus = s => $('mo-groups').querySelector(s)?.focus();

function moveGroup(id, to) {
  const gs = list().groups, at = gs.findIndex(g => g.id === id), [g] = gs.splice(at, 1);
  to = Math.max(0, Math.min(to, gs.length));
  gs.splice(to, 0, g);
  together();
  edited(`${g.en} is now group ${to + 1} of ${gs.length}.`);
}

function moveItem(it, group, at) {
  const items = list().items;
  items.splice(items.indexOf(it), 1);
  it.group = group;
  const mine = items.filter(i => i.group === group), next = mine[at];
  items.splice(next ? items.indexOf(next) : mine.length ? items.indexOf(mine.at(-1)) + 1 : items.length, 0, it);
  together();
  const now = list().items.filter(i => i.group === group);
  edited(`${it.en} is now number ${now.indexOf(it) + 1} of ${now.length} in ${groupOf(it).en}.`);
}

function renameGroup(field) {
  const g = list().groups.find(x => x.id === field.closest('section').dataset.id), name = tidy(field.value);
  if (!name || name === g[field.dataset.name]) return field.value = field.defaultValue; // a group always has its names
  g[field.dataset.name] = name;
  edited(`The group is now called ${name}.`);
}

function dropGroup(id) {
  const gs = list().groups, at = gs.findIndex(g => g.id === id), [g] = gs.splice(at, 1);
  edited(`The group ${g.en} is removed.`);
  $('mo-groups').children[Math.min(at, gs.length - 1)]?.querySelector('input').focus() ?? $('mo-add-group').focus();
}

// When something is let go: where it lands, counted without itself.
function dropped(el, zone, at) {
  if (is.busy) return;
  const what = el.dataset.drag;
  if (what === 'group') moveGroup(el.dataset.id, at), focus(`section[data-id="${css(el.dataset.id)}"] input`);
  if (what === 'item') {
    const it = byId(el.dataset.id);
    moveItem(it, zone.closest('section').dataset.id, at);
    focus(`li[data-id="${css(it.id)}"] [data-do=open]`);
  }
  if (what === 'passage') 'at' in el.dataset ? movePassage(Number(el.dataset.at), at) : addSuggestion(el, at);
}

// ---- A new group, or a new feeling or moment ----

function newOne(group) {
  adding = {group};
  const g = group && list().groups.find(x => x.id === group);
  $('mo-new-title').textContent = g ? `Add a ${ONE[kind]} to ${g.en}` : `Add a group to ${NAME[kind]}`;
  $('mo-new-text').textContent = g ? 'It starts without passages: add them in the box that opens next.' : 'It starts empty, at the end. Drag cards into it.';
  $('mo-new-ok').textContent = 'Add';
  for (const w of ['en', 'ur']) $('mo-new-' + w).value = '', newMark(w, '');
  countNew();
  $('mo-new').showModal();
  $('mo-new-en').focus();
}

const newMark = (w, mistake) => {
  $('mo-e-new-' + w).textContent = mistake;
  $('mo-new-' + w).classList.toggle('bad', !!mistake);
  $('mo-new-' + w).setAttribute('aria-invalid', !!mistake);
};
const countNew = () => { for (const w of ['en', 'ur']) $('mo-c-new-' + w).textContent = `${$('mo-new-' + w).value.length} / 40` };

// A readable id from the English name, which stays when the name changes: the app may remember it.
function newId(en) {
  const all = new Set(KINDS.flatMap(k => board[k].items.map(i => i.id)));
  const base = en.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 34).replace(/-$/, '') || ONE[kind];
  let id = base;
  for (let n = 2; all.has(id); n++) id = `${base}-${n}`;
  return id;
}

function addNew() {
  const en = tidy($('mo-new-en').value), ur = tidy($('mo-new-ur').value), {group} = adding, l = list();
  const twin = (group ? l.items : l.groups).find(x => x.en.toLowerCase() === en.toLowerCase());
  newMark('en', !en ? 'Write the English name.' : twin ? `There is a “${twin.en}” already.` : '');
  newMark('ur', ur ? '' : 'Write the Urdu name.');
  if (!en || twin || !ur) return $(!en || twin ? 'mo-new-en' : 'mo-new-ur').focus();
  $('mo-new').close();
  if (!group) {
    const n = Math.max(0, ...l.groups.map(g => Number(g.id.match(/^g(\d+)$/)?.[1] ?? 0))) + 1;
    l.groups.push({id: `g${n}`, en, ur});
    edited(`The group ${en} is added at the end.`);
    return focus(`section[data-id="g${n}"] input`);
  }
  const it = {id: newId(en), group, en, ur, on: true, ...kind === 'feelings' ? {home: 0} : {topics: []}, passages: []};
  l.items.push(it);
  together();
  edited();
  openBox(it);
}

// ---- The text of the passages, from alquran.cloud: one surah at a time, kept while the page is open ----

const texts = new Map(), coming = new Map(); // surah → {ar, ur, en} or {failed}; surah → its request
let running = 0;
const waiting = [];
const next = () => {
  while (running < 3 && waiting.length) running++, waiting.shift()().finally(() => (running--, next()));
};

function getText(s) {
  if (!coming.has(s)) coming.set(s, new Promise((done, fail) => {
    waiting.push(async () => {
      const r = await fetch(`${TEXT}${s}/editions/${EDITIONS.join(',')}`).catch(() => null), d = r?.ok ? await r.json().catch(() => null) : null;
      const by = Object.fromEntries((Array.isArray(d?.data) ? d.data : []).map(e => [e?.edition?.identifier, e?.ayahs?.map?.(a => a?.text)]));
      if (!EDITIONS.every(e => by[e]?.length === sura(s)[3] && by[e].every(t => typeof t === 'string'))) {
        texts.set(s, {failed: true});
        coming.delete(s);
        return fail(new Error('no text'));
      }
      // alquran.cloud puts the bismillah in front of the first ayah. It is part of it only in Al-Fatiha.
      if (s !== 1) by['quran-uthmani'][0] = by['quran-uthmani'][0].replace(/^\uFEFF?بِسْمِ\s+\S+\s+\S+\s+\S+\s+/, '');
      texts.set(s, {ar: by['quran-uthmani'], ur: by['ur.jalandhry'], en: by['en.sahih']});
      done();
    });
    next();
  }));
  return coming.get(s);
}

const digits = n => String(n).replace(/\d/g, d => '٠١٢٣٤٥٦٧٨٩'[d]);

// Long passages show their first two ayahs, and "Show all".
function drawText(li, p) {
  const box = li.querySelector('.mo-text'), [ar, ur, en, more] = box.children, t = texts.get(p.s), n = p.b - p.a + 1, all = n <= 3 || opened.has(p);
  // Only from a document written somewhere else: the page never makes one.
  if (!(whole(p.s, 1, 114) && whole(p.a, 1, p.b) && p.b <= sura(p.s)[3])) {
    ar.textContent = ur.textContent = '';
    en.textContent = 'These ayahs are not in the Quran. Change them, or remove the passage.';
    return more.hidden = true;
  }
  box.classList.toggle('waiting', !t?.ar);
  if (!t?.ar) {
    ar.textContent = ur.textContent = '';
    en.textContent = t?.failed ? 'The text could not be loaded. Check the internet.' : 'Loading the text…';
    more.hidden = !t?.failed;
    more.textContent = 'Try again';
    more.dataset.do = 'again';
    if (!t) getText(p.s).catch(() => {}).then(() => li.isConnected && drawText(li, p));
    return;
  }
  const ayahs = Array.from({length: all ? n : 2}, (_, i) => p.a + i);
  ar.textContent = ayahs.map(a => `${t.ar[a - 1]} \u06DD${digits(a)}`).join(' ');
  ur.textContent = ayahs.map(a => `(${a}) ${t.ur[a - 1]}`).join(' ');
  en.textContent = ayahs.map(a => `(${a}) ${t.en[a - 1]}`).join(' ');
  more.hidden = n <= 3;
  more.textContent = all ? 'Show less' : `Show all ${n} ayahs`;
  more.dataset.do = 'all';
  more.ariaExpanded = all;
}

// ---- QUL's topics, from our data website ----

let topics = null, gettingTopics = null; // id → {id, name, ar, ayahs: [[s, a]]}

function getTopics() {
  return gettingTopics ??= fetch(DATA + 'qul/topics.json').then(r => r.ok ? r.json() : Promise.reject()).then(all => {
    topics = new Map(all.map(t => [t.id, {...t, ayahs: unique(t.ayahs)}]));
  }).catch(() => {
    gettingTopics = null;
    throw Object.assign(new Error('no topics'), {code: 'unavailable'});
  });
}

// "2:255" → [2, 255], once each, and only what is in the Quran.
function unique(keys) {
  const seen = new Set();
  return keys.map(k => k.split(':').map(Number)).filter(([s, a]) => whole(s, 1, 114) && whole(a, 1, sura(s)[3]) && !seen.has(`${s}:${a}`) && seen.add(`${s}:${a}`));
}

// The ayahs of [ts] as single suggestions, by surah and in order. Neighbouring ones can be joined into one.
function suggestions(ts) {
  const from = new Map(); // "s:a" → the first topic that has it
  for (const t of ts) for (const [s, a] of t.ayahs) if (!from.has(`${s}:${a}`)) from.set(`${s}:${a}`, t.id);
  const by = new Map(), box = document.createElement('div');
  for (const [k, id] of from) {
    const [s, a] = k.split(':').map(Number);
    if (!by.has(s)) by.set(s, []);
    by.get(s).push({a, id});
  }
  for (const s of [...by.keys()].sort((x, y) => x - y)) {
    const ayahs = by.get(s).sort((x, y) => x.a - y.a), part = document.createElement('div'), ol = document.createElement('ol');
    part.className = 'mo-sura';
    part.innerHTML = '<h5><span></span><span class="mo-arname" lang="ar" dir="rtl"></span></h5>';
    part.querySelector('span').textContent = `${s}. ${sura(s)[1]}`;
    part.querySelector('.mo-arname').textContent = sura(s)[2];
    for (let i = 0; i < ayahs.length;) {
      let j = i;
      while (j + 1 < ayahs.length && ayahs[j + 1].a === ayahs[j].a + 1) j++;
      const a = ayahs[i].a, b = ayahs[j].a, key = `${s}:${a}-${b}`, these = ayahs.slice(i, j + 1);
      if (j > i) ol.append(joiner(key, joined.has(key), `${s}:${a}–${b}`));
      if (j > i && joined.has(key)) ol.append(row({s, a, b, from: `QUL topic ${ayahs[i].id}`}));
      else ol.append(...these.map(x => row({s, a: x.a, b: x.a, from: `QUL topic ${x.id}`})));
      i = j + 1;
    }
    part.append(ol);
    box.append(part);
  }
  return box;
}

function joiner(key, isJoined, what) {
  const li = document.createElement('li'), b = document.createElement('button');
  li.className = 'mo-join';
  b.type = 'button';
  b.className = 'lnk';
  Object.assign(b.dataset, {do: isJoined ? 'split' : 'join', key});
  b.textContent = isJoined ? `Split ${what} into single ayahs` : `Join ${what} into one passage`;
  li.append(b);
  return li;
}

const ROW = `${GRIP}<div class="mo-st"><b></b><p class="mo-ar" lang="ar" dir="rtl"></p><p class="mo-en"></p></div><span class="mo-in">${icon('check', 's18')}In the list</span><button type="button" class="btn line sm" data-do="add">Add</button>`;

function row(p) {
  const li = document.createElement('li');
  li.className = 'mo-sug';
  Object.assign(li.dataset, {drag: 'passage', grip: '', s: p.s, a: p.a, b: p.b, from: p.from});
  li.innerHTML = ROW;
  li.querySelector('b').textContent = ref(p);
  li.querySelector('[data-do=add]').ariaLabel = `Add ${ref(p)}`;
  seen.observe(li);
  return li;
}

const asPassage = li => ({s: Number(li.dataset.s), a: Number(li.dataset.a), b: Number(li.dataset.b), from: li.dataset.from});

// The text of a suggestion comes when it is scrolled to.
const seen = new IntersectionObserver(all => {
  for (const e of all) if (e.isIntersecting) seen.unobserve(e.target), suggestionText(e.target);
}, {rootMargin: '300px'});

function suggestionText(li) {
  const p = asPassage(li), t = texts.get(p.s), [ar, en] = li.querySelectorAll('p');
  if (!t?.ar) {
    en.textContent = t?.failed ? 'The text could not be loaded.' : 'Loading the text…';
    if (!t) getText(p.s).catch(() => {}).then(() => li.isConnected && suggestionText(li));
    return;
  }
  ar.textContent = t.ar.slice(p.a - 1, p.b).join(' ');
  en.textContent = t.en.slice(p.a - 1, p.b).join(' ');
}

// Those already in the item cannot be added again.
function markSuggestions() {
  for (const li of $('mo-box').querySelectorAll('.mo-sug')) {
    const p = asPassage(li), inside = now.passages.some(q => q.s === p.s && q.a <= p.a && q.b >= p.b);
    li.classList.toggle('in', inside);
    inside ? li.removeAttribute('data-drag') : li.dataset.drag = 'passage';
    li.querySelector('[data-do=add]').disabled = inside;
  }
}

// ---- The box: one feeling or moment ----

function openBox(it) {
  now = it;
  joined = new Set();
  $('mo-en').value = it.en;
  $('mo-ur').value = it.ur;
  for (const w of ['en', 'ur']) boxMark(w, '');
  $('mo-ref').value = '';
  $('mo-find').value = '';
  $('mo-found').replaceChildren();
  mark('mo-ref', 'mo-e-ref', '');
  $('mo-box-live').textContent = '';
  drawBox();
  $('mo-box').showModal();
  for (const c of $$('#mo-box .mo-left, #mo-box .mo-right, #mo-box .mo-cols')) c.scrollTop = 0;
  $('mo-title').focus();
}

function drawBox() {
  const it = now, mine = list().items.filter(i => i.group === it.group), at = mine.indexOf(it);
  $('mo-where').textContent = `${NAME[kind]} · ${groupOf(it)?.en ?? 'No group'}, number ${at + 1} of ${mine.length}`;
  $('mo-title').textContent = it.en;
  countBox();
  $('mo-group').replaceChildren(...list().groups.map(g => new Option(g.en, g.id)));
  $('mo-group').value = it.group;
  $('mo-home-f').hidden = kind !== 'feelings';
  if (kind === 'feelings') drawHomes();
  else $('mo-home-full').hidden = true;
  $('mo-on').ariaChecked = it.on;
  for (const b of $('mo-move').children) b.disabled = b.dataset.step === '1' ? at >= mine.length - 1 : at <= 0;
  drawPassages();
  drawOwn();
}

// Home has its chips numbered 1 to n, without gaps: choosing a place moves the others along.
function drawHomes() {
  const others = list().items.filter(i => i.home && i !== now).sort((a, b) => a.home - b.home), room = Math.min(MOST.home, others.length + 1);
  const choices = [new Option('Not on Home', 0)];
  if (now.home || others.length < MOST.home) for (let n = 1; n <= room; n++) {
    const there = others[n - 1];
    choices.push(new Option(n === now.home ? `${n}` : there ? `${n}, before ${there.en}` : `${n}, the last`, n));
  }
  $('mo-homes').replaceChildren(...choices);
  $('mo-homes').value = now.home;
  $('mo-home-full').hidden = !!now.home || others.length < MOST.home;
}

function setHome(it, n) {
  const order = list().items.filter(i => i.home && i !== it).sort((a, b) => a.home - b.home);
  if (n) order.splice(n - 1, 0, it);
  it.home = 0;
  order.forEach((i, at) => i.home = at + 1);
}

const countBox = () => { for (const w of ['en', 'ur']) $('mo-c-' + w).textContent = `${$('mo-' + w).value.length} / 40` };
const boxMark = (w, mistake) => mark('mo-' + w, 'mo-e-' + w, mistake);
function mark(field, error, mistake) {
  $(error).textContent = mistake;
  $(field).classList.toggle('bad', !!mistake);
  $(field).setAttribute('aria-invalid', !!mistake);
}

function setName(w) {
  const value = tidy($('mo-' + w).value);
  boxMark(w, value ? '' : w === 'en' ? 'Write the English name.' : 'Write the Urdu name.');
  if (!value || now[w] === value) return;
  now[w] = value;
  edited();
}

function step(how) {
  const mine = list().items.filter(i => i.group === now.group), at = mine.indexOf(now);
  moveItem(now, now.group, how === 'first' ? 0 : at + Number(how));
  // At an end its button is off: the cursor goes to the one that is not.
  const [, earlier, later] = $('mo-move').children, pressed = [...$('mo-move').children].find(x => x.dataset.step === how);
  (pressed.disabled ? how === '1' ? earlier : later : pressed).focus();
}

async function removeItem() {
  const it = now, n = it.passages.length;
  if (!await ask(`Remove ${it.en}?`, `And ${n === 1 ? 'its passage' : `its ${n} passages`}. Nothing changes for anyone until you publish, and until then “Load the latest” brings it back.`, 'Remove')) return;
  if (it.home) setHome(it, 0);
  list().items.splice(list().items.indexOf(it), 1);
  now = null;
  $('mo-box').close();
  edited(`${it.en} is removed.`);
  focus(`section[data-id="${css(it.group)}"] [data-do=add-item]`);
}

const PASSAGE = `<div class="mo-ph" data-grip>${GRIP}<div class="mo-ref"><b></b><small></small></div>
<label class="mo-ok"><span>Checked</span><button type="button" class="sw" role="switch" data-do="ok"><i></i></button></label>
<span class="mo-tools"><button type="button" data-do="up">${icon('up', 's22')}</button><button type="button" data-do="down">${icon('down', 's22')}</button><button type="button" data-do="range">Change</button><button type="button" data-do="remove">${icon('bin', 's18')}</button></span></div>
<form class="mo-range" hidden novalidate autocomplete="off"><label class="f">The passage<input maxlength="12"></label><button type="submit" class="btn gold2 sm">Save</button><button type="button" class="btn line sm" data-do="keep">Cancel</button><p class="err"></p></form>
<div class="mo-text"><p class="mo-ar" lang="ar" dir="rtl"></p><p class="mo-ur" lang="ur" dir="rtl"></p><p class="mo-en" lang="en"></p><button type="button" class="lnk" data-do="all" hidden></button></div>
<label class="f mo-note">Note, public too<span class="cnt"></span><textarea rows="1" maxlength="200"></textarea></label>`;

function fromText(f) {
  const topic = f.match(/^QUL topic (\d+)$/)?.[1];
  if (topic) return `From the QUL topic ${topics?.get(Number(topic))?.name ?? topic}`;
  return {pick: 'Picked by hand', 'pick, in the QUL topic': 'Picked by hand, and in its QUL topic', added: 'Added here'}[f] ?? (f.startsWith('lists: ') ? `In the lists of ${f.slice(7)}` : f);
}

function passage(p, i) {
  const li = document.createElement('li'), r = ref(p), part = what => li.querySelector(`[data-do=${what}]`);
  li.className = 'mo-p' + (p.ok ? ' ok' : '');
  Object.assign(li.dataset, {drag: 'passage', at: i});
  li.innerHTML = PASSAGE;
  li.querySelector('.mo-ref b').textContent = r;
  li.querySelector('.mo-ref small').textContent = fromText(p.from);
  part('ok').ariaChecked = p.ok;
  part('ok').ariaLabel = `Checked: ${r}`;
  part('up').ariaLabel = `Move ${r} up`;
  part('down').ariaLabel = `Move ${r} down`;
  part('up').disabled = i === 0;
  part('down').disabled = i === now.passages.length - 1;
  part('range').ariaLabel = `Change the ayahs of ${r}`;
  part('remove').ariaLabel = `Remove ${r}`;
  li.querySelector('.mo-range .err').id = `mo-e-range-${i}`;
  li.querySelector('.mo-range input').setAttribute('aria-describedby', `mo-e-range-${i}`);
  const note = li.querySelector('textarea');
  note.value = p.note;
  note.ariaLabel = `Note on ${r}, public too`;
  li.querySelector('.mo-note .cnt').textContent = `${p.note.length} / ${MOST.note}`;
  drawText(li, p);
  return li;
}

function drawPassages() {
  const ps = now.passages;
  $('mo-count').textContent = ps.length ? checked(ps) : '';
  $('mo-empty').hidden = ps.length > 0;
  $('mo-passages').replaceChildren(...ps.map(passage));
  markSuggestions();
}

const boxFocus = s => $('mo-box').querySelector(s)?.focus();
const at = i => `#mo-passages > li[data-at="${i}"]`;

function changedPassages(tell) {
  if (!is.busy && $$('#mood [data-reload]')[0].hidden) say();
  drawPassages();
  drawState();
  live(tell);
}

function addPassage(p, to = now.passages.length) {
  if (now.passages.length >= MOST.passages) return `${MOST.passages} passages is the most for one ${ONE[kind]}. Remove one first.`;
  if (now.passages.some(q => same(q, p))) return `${ref(p)} is in the list already.`;
  now.passages.splice(to, 0, {s: p.s, a: p.a, b: p.b, ok: false, note: '', from: p.from});
  changedPassages(`${ref(p)} is added as passage ${to + 1} of ${now.passages.length}.`);
  return '';
}

function addSuggestion(li, to) {
  const bad = addPassage(asPassage(li), to);
  if (bad) return say(bad, 'bad');
  boxFocus(`${at(to)} [data-do=ok]`);
}

function movePassage(from, to) {
  const [p] = now.passages.splice(from, 1);
  now.passages.splice(to, 0, p);
  changedPassages(`${ref(p)} is now passage ${to + 1} of ${now.passages.length}.`);
}

// "94:5-8", "94:5–8" or "2:255"
function parse(typed) {
  const m = tidy(typed).replace(/[–—]/g, '-').match(/^(\d{1,3})\s*:\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?$/);
  if (!m) return {wrong: 'Write it as surah:ayah, like 2:255, or with the last ayah, like 94:5-8.'};
  const s = Number(m[1]), a = Number(m[2]), b = m[3] ? Number(m[3]) : a;
  if (!whole(s, 1, 114)) return {wrong: 'There are 114 surahs.'};
  if (a < 1 || b > sura(s)[3] || a > sura(s)[3]) return {wrong: `${sura(s)[1]} has ayahs 1 to ${sura(s)[3]}.`};
  if (b < a) return {wrong: `The last ayah comes after the first, like ${s}:${b}-${a}.`};
  return {s, a, b};
}

function addByRef() {
  const p = parse($('mo-ref').value), bad = p.wrong ?? addPassage({...p, from: 'added'});
  mark('mo-ref', 'mo-e-ref', bad);
  if (!bad) $('mo-ref').value = '';
  $('mo-ref').focus();
}

function passageClick(e) {
  const b = e.target.closest('[data-do]');
  if (!b || is.busy) return;
  const li = b.closest('li'), i = Number(li.dataset.at), p = now.passages[i], r = ref(p), what = b.dataset.do;
  if (what === 'ok') {
    p.ok = !p.ok;
    changedPassages(p.ok ? `${r} is checked.` : `${r} is not checked any more.`);
    boxFocus(`${at(i)} [data-do=ok]`);
  }
  if (what === 'up' || what === 'down') {
    const to = i + (what === 'up' ? -1 : 1);
    movePassage(i, to);
    const there = $('mo-box').querySelector(`${at(to)} [data-do=${what}]`);
    (there?.disabled ? $('mo-box').querySelector(`${at(to)} [data-do=${what === 'up' ? 'down' : 'up'}]`) : there)?.focus();
  }
  if (what === 'remove') {
    now.passages.splice(i, 1);
    changedPassages(`${r} is removed.`);
    boxFocus(now.passages.length ? `${at(Math.min(i, now.passages.length - 1))} [data-do=remove]` : '#mo-ref');
  }
  if (what === 'range') {
    const form = li.querySelector('.mo-range');
    form.hidden = false;
    form.querySelector('input').value = `${p.s}:${p.a}${p.b > p.a ? '-' + p.b : ''}`;
    form.querySelector('input').focus();
  }
  if (what === 'keep') li.querySelector('.mo-range').hidden = true, li.querySelector('[data-do=range]').focus();
  if (what === 'all') opened.has(p) ? opened.delete(p) : opened.add(p), drawText(li, p);
  if (what === 'again') texts.delete(p.s), drawText(li, p);
}

// Other ayahs are another passage: it is not checked any more.
function setRange(form) {
  const li = form.closest('li'), i = Number(li.dataset.at), p = now.passages[i], q = parse(form.querySelector('input').value);
  const bad = q.wrong ?? (now.passages.some((x, j) => j !== i && same(x, q)) ? `${ref(q)} is in the list already.` : '');
  form.querySelector('.err').textContent = bad;
  form.querySelector('input').setAttribute('aria-invalid', !!bad);
  if (bad) return form.querySelector('input').focus();
  if (same(p, q)) return form.hidden = true, li.querySelector('[data-do=range]').focus();
  const was = p.ok;
  Object.assign(p, {s: q.s, a: q.a, b: q.b, ok: false});
  changedPassages(`It is ${ref(p)} now${was ? ', and not checked any more' : ''}.`);
  boxFocus(`${at(i)} [data-do=range]`);
}

// ---- The box: suggestions ----

function drawOwn() {
  const own = kind === 'moments';
  $('mo-own').hidden = !own;
  if (!own) return;
  $('mo-topics').replaceChildren(...now.topics.map(id => {
    const li = document.createElement('li'), b = document.createElement('button'), t = topics?.get(id), name = t?.name ?? `Topic ${id}`;
    li.append(Object.assign(document.createElement('span'), {textContent: t ? `${name} · ${t.ayahs.length}` : name}), b);
    b.type = 'button';
    b.dataset.do = 'untopic';
    b.dataset.id = id;
    b.innerHTML = icon('close', 's16');
    b.ariaLabel = `Stop suggesting from the topic ${name}`;
    return li;
  }));
  if (!topics) return wait($('mo-own-list'), drawOwn);
  // Drawn again only when there is something else to show: a long list loses its place and its text.
  const ts = now.topics.map(id => topics.get(id)).filter(Boolean), shows = text([now.id, now.topics, [...joined]]);
  if ($('mo-own-list').dataset.shows === shows) return markSuggestions();
  $('mo-own-list').dataset.shows = shows;
  $('mo-own-list').replaceChildren(ts.length ? suggestions(ts) : Object.assign(document.createElement('p'), {className: 'mo-none', textContent: 'No topic yet. Search for one below, then press “Suggest from it”.'}));
  markSuggestions();
}

// While the topics come, and if they do not.
function wait(box, then) {
  delete box.dataset.shows;
  box.replaceChildren(Object.assign(document.createElement('p'), {className: 'mo-none', textContent: 'Loading QUL’s topics…'}));
  getTopics().then(() => now && then(), () => {
    if (!now) return;
    const p = Object.assign(document.createElement('p'), {className: 'mo-none', textContent: 'QUL’s topics could not be loaded. Check the internet. '}), b = document.createElement('button');
    b.type = 'button';
    b.className = 'lnk';
    b.textContent = 'Try again';
    b.onclick = () => wait(box, then);
    p.append(b);
    box.replaceChildren(p);
  });
}

function find() {
  const q = tidy($('mo-find').value).toLowerCase(), box = $('mo-found');
  if (q.length < 2) return box.replaceChildren();
  if (!topics) return wait(box, find);
  const word = new RegExp(`\\b${q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`);
  const score = t => {
    const n = t.name.toLowerCase();
    return n === q ? 0 : n.startsWith(q) ? 1 : word.test(n) ? 2 : n.includes(q) ? 3 : 9;
  };
  const hits = [...topics.values()].filter(t => t.ayahs.length && score(t) < 9).sort((x, y) => score(x) - score(y) || y.ayahs.length - x.ayahs.length);
  const more = Object.assign(document.createElement('p'), {className: 'mo-none'});
  more.textContent = !hits.length ? 'No topic has this in its name. QUL’s topics are in English: try another word.' : hits.length > 12 ? `${hits.length} topics, the 12 largest first. Write more of the name to find others.` : several(hits.length, 'topic');
  box.replaceChildren(more, ...hits.slice(0, 12).map(found));
}

function found(t) {
  const d = document.createElement('details');
  d.className = 'mo-topic';
  d.dataset.topic = t.id;
  d.innerHTML = '<summary><b></b><span class="mo-arname" lang="ar" dir="rtl"></span><small></small></summary><div class="mo-tbar"><button type="button" class="btn line sm" data-do="use">Suggest from it</button></div><div class="mo-tlist"></div>';
  d.querySelector('b').textContent = t.name;
  d.querySelector('.mo-arname').textContent = t.ar;
  d.querySelector('small').textContent = several(t.ayahs.length, 'ayah');
  d.querySelector('.mo-tbar').hidden = kind !== 'moments' || now.topics.includes(t.id) || now.topics.length >= MOST.topics;
  d.querySelector('[data-do=use]').ariaLabel = `Suggest from the topic ${t.name} for ${now.en}`;
  d.ontoggle = () => {
    if (!d.open || d.querySelector('.mo-sura')) return;
    d.querySelector('.mo-tlist').append(suggestions([t]));
    markSuggestions();
  };
  return d;
}

function suggestionClick(e) {
  const b = e.target.closest('[data-do]');
  if (!b || is.busy || !b.closest('.mo-right')) return;
  const what = b.dataset.do;
  if (what === 'add') {
    const li = b.closest('li'), bad = addPassage(asPassage(li));
    if (bad) return say(bad, 'bad');
    // The cursor stays in the suggestions, on the next one that can be added.
    const rest = [...$('mo-box').querySelectorAll('.mo-right .mo-sug:not(.in) [data-do=add]')];
    return (rest.find(x => li.compareDocumentPosition(x) & Node.DOCUMENT_POSITION_FOLLOWING) ?? rest.at(-1) ?? $('mo-ref')).focus();
  }
  if (what === 'join' || what === 'split') {
    const {key} = b.dataset, part = b.closest('.mo-topic') ?? $('mo-own-list');
    what === 'join' ? joined.add(key) : joined.delete(key);
    redrawSuggestions(part);
    live(what === 'join' ? `${key} is one suggestion now.` : `${key} is single ayahs again.`);
    return part.querySelector(`[data-key="${css(key)}"]`)?.focus();
  }
  if (what === 'use') {
    const t = topics.get(Number(b.closest('.mo-topic').dataset.topic));
    now.topics.push(t.id);
    b.closest('.mo-tbar').hidden = true;
    drawOwn();
    drawState();
    live(`${now.en} is suggested ayahs from ${t.name} now.`);
    return $('mo-find').focus();
  }
  if (what === 'untopic') {
    const id = Number(b.dataset.id), name = topics?.get(id)?.name ?? `Topic ${id}`;
    now.topics.splice(now.topics.indexOf(id), 1);
    drawOwn();
    drawState();
    find();
    live(`No more suggestions from ${name}.`);
    return ($('mo-topics').querySelector('button') ?? $('mo-find')).focus();
  }
}

function redrawSuggestions(part) {
  if (part === $('mo-own-list')) return drawOwn();
  const t = topics.get(Number(part.dataset.topic)), box = part.querySelector('.mo-tlist');
  box.replaceChildren(suggestions([t]));
  markSuggestions();
}

// ---- What app.js calls ----

export const unsaved = () => changed();

export function start() {
  saved = board = null;
  ready = false;
  kind = 'feelings';
  now = null;
  $('mo-publish').onclick = publish;
  $('mo-begin').onclick = begin;
  $('mo-tabs').onclick = e => {
    const b = e.target.closest('button');
    if (!b || b.dataset.kind === kind) return;
    kind = b.dataset.kind;
    draw();
    $('mo-live').textContent = '';
  };
  $('mo-add-group').onclick = () => is.busy || newOne('');
  $('mo-groups').onclick = e => {
    const b = e.target.closest('[data-do]'), what = b?.dataset.do;
    if (!b || is.busy) return;
    const g = b.closest('section').dataset.id, to = list().groups.findIndex(x => x.id === g) + (what === 'up' ? -1 : 1);
    if (what === 'up' || what === 'down') {
      moveGroup(g, to);
      const there = w => $('mo-groups').querySelector(`section[data-id="${css(g)}"] [data-do=${w}]`), mine = there(what);
      return (mine.disabled ? there(what === 'up' ? 'down' : 'up') : mine).focus();
    }
    if (what === 'drop-group') return dropGroup(g);
    if (what === 'add-item') return newOne(g);
    const it = byId(b.closest('li').dataset.id);
    if (what === 'open') openBox(it);
    if (what === 'on') it.on = !it.on, edited(it.on ? `${it.en} is shown.` : `${it.en} is off.`), focus(`li[data-id="${css(it.id)}"] [data-do=on]`);
  };
  $('mo-groups').onchange = e => e.target.dataset.name && renameGroup(e.target);
  // With braces: a handler that returns false stops the key.
  $('mo-groups').onkeydown = e => { if (e.key === 'Enter' && e.target.matches('input')) e.target.blur() };
  draggable($('mo-body'), dropped, () => is.busy);
  draggable($('mo-box'), dropped, () => is.busy);

  $('mo-close').onclick = () => $('mo-box').close();
  $('mo-box').onclose = () => {
    if (!now || $('mo-box').open) return;
    const it = now;
    now = null;
    draw();
    focus(`li[data-id="${css(it.id)}"] [data-do=open]`);
  };
  for (const w of ['en', 'ur']) {
    $('mo-' + w).oninput = () => (countBox(), boxMark(w, ''));
    $('mo-' + w).onchange = () => setName(w);
  }
  $('mo-group').onchange = () => moveItem(now, $('mo-group').value, Infinity);
  $('mo-homes').onchange = () => {
    setHome(now, Number($('mo-homes').value));
    edited(now.home ? `${now.en} is chip ${now.home} on Home.` : `${now.en} is not on Home.`);
    $('mo-homes').focus();
  };
  $('mo-on').onclick = () => (now.on = !now.on, edited(now.on ? `${now.en} is shown.` : `${now.en} is off.`));
  $('mo-move').onclick = e => e.target.dataset.step && step(e.target.dataset.step);
  $('mo-remove').onclick = removeItem;
  $('mo-passages').onclick = passageClick;
  $('mo-passages').onsubmit = e => (e.preventDefault(), setRange(e.target));
  $('mo-passages').oninput = e => {
    if (!e.target.matches('textarea')) return e.target.closest('.mo-range') && (e.target.closest('.mo-range').querySelector('.err').textContent = '');
    now.passages[Number(e.target.closest('li').dataset.at)].note = e.target.value;
    e.target.closest('label').querySelector('.cnt').textContent = `${e.target.value.length} / ${MOST.note}`;
    drawState();
  };
  $('mo-passages').onchange = e => {
    if (!e.target.matches('textarea')) return;
    const p = now.passages[Number(e.target.closest('li').dataset.at)];
    e.target.value = p.note = e.target.value.trim();
    drawState();
  };
  $('mo-ref-form').onsubmit = e => (e.preventDefault(), addByRef());
  $('mo-ref').oninput = () => mark('mo-ref', 'mo-e-ref', '');
  let typing;
  $('mo-find').oninput = () => (clearTimeout(typing), typing = setTimeout(find, 150));
  $('mo-box').querySelector('.mo-right').onclick = suggestionClick;

  $('mo-new-form').onsubmit = e => (e.preventDefault(), addNew());
  $('mo-new-cancel').onclick = () => $('mo-new').close();
  $('mo-new-form').oninput = e => (countNew(), newMark(e.target.id.slice(7), ''));
}

// The way back closes them too, or the page behind could not be used.
addEventListener('popstate', () => {
  $('mo-new')?.close();
  $('mo-box')?.close();
});

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('mo-body') || $('mood').hidden || !again && changed()) return;
  $('mo-box').close();
  if (!await run('Loading…', '', load, {retry: true}) || !$('mo-body')) return;
  draw();
}

// The videos people can put behind an ayah. All of them are in one document, board/videos, as {items: [{id, name, url, seconds,
// bytes, on, picture, group, loops, fit}]}, which lib/data/backgrounds.dart reads. `picture` is a document in pictures/, so the
// list stays small and a phone gets each picture once. firestore.rules sees only that it is a list of at most 100, so what is
// in it is checked here. The files are somewhere else: the page keeps their links.

import {$, $$, CHANGED, fire, is, link, run, say, setState, size, text, tidy} from '../common.js';
import {AGAIN, BYTES, SECONDS, letGo, long, look, mistakes, player, study, until} from './videos-file.js';
import {SIZES} from './videos-fit.js';

const MOST = 100, HOST = 'https://nasihun-one-verse-videos.web.app/'; // our own files, made by tool/videos/site.mjs
const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
const seg = (id, label, ...choices) => `<div class="vi-seg" role="group" aria-labelledby="${id}-l"><span id="${id}-l">${label}</span><div class="seg" id="${id}">${choices.map(c => `<button type="button" data-is="${c.toLowerCase()}">${c}</button>`).join('')}</div></div>`;
const flip = (id, label, about) => `<div class="vi-flip"><div><b id="${id}-l">${label}</b><small>${about}</small></div><button type="button" class="sw" role="switch" id="${id}" aria-labelledby="${id}-l"><i></i></button></div>`;

export const html = `<div class="ph"><div><h1 tabindex="-1">Video backgrounds</h1><p id="vi-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn line" id="vi-new" hidden>${icon('add', 's18')}Add a video</button><button type="button" class="btn gold2" id="vi-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="vi-body" hidden>
<div id="vi-ready" hidden>${icon('videos')}<p><b></b><span></span></p><button type="button" class="btn gold2 sm"></button></div>
<div id="vi-chips" role="group" aria-label="Which videos to show"></div>
<div id="vi-list"></div><p id="vi-live" role="status"></p>
<div id="vi-none">${icon('videos')}<b>No video yet</b><p>The app shows only its colours behind an ayah, as today. Add videos here, then press “Publish changes”.</p></div>
<p class="hint" id="vi-hint">${icon('info', 's18')}<span>The app shows the groups and the videos in this order. A video that is off, or removed, goes from the app the next time someone opens the share screen. Its file stays where it is.</span></p></div>
<dialog id="vi-box" aria-labelledby="vi-title"><form id="vi-form" novalidate autocomplete="off">
<div class="vi-side"><div class="seg" id="vi-size" role="group" aria-label="Size of the card">${Object.keys(SIZES).map(s => `<button type="button" data-is="${s}">${s[0].toUpperCase() + s.slice(1)}</button>`).join('')}</div>
<div id="vi-stage"><div id="vi-card"><img id="vi-back" alt="" hidden><video id="vi-video" loop muted playsinline hidden></video>
<div class="vc" aria-hidden="true"><div class="vc-head"><span class="ar" lang="ar">الرعد</span><small>Ar-Ra’d · 13:28</small></div><div class="vc-mid"><div class="vc-text"><p class="ar" lang="ar" dir="rtl">ٱلَّذِينَ ءَامَنُوا۟ وَتَطْمَئِنُّ قُلُوبُهُم بِذِكْرِ ٱللَّهِ ۗ أَلَا بِذِكْرِ ٱللَّهِ تَطْمَئِنُّ ٱلْقُلُوبُ</p><i></i><p>Those who have believed and whose hearts are assured by the remembrance of Allah. Unquestionably, by the remembrance of Allah hearts are assured.</p></div></div>
<div class="vc-foot"><span>Recited by Mishary Alafasy<small>Translation: Saheeh International</small></span><b>One Verse</b></div></div></div></div>
<button type="button" class="btn line sm" id="vi-play">Play the video</button><p class="err" id="vi-e-play" role="alert"></p></div>
<div class="vi-main"><h2 id="vi-title" tabindex="-1"></h2><p id="vi-about"></p>
<div id="vi-file-part"><p class="hint">${icon('info', 's18')}<span>Nature and buildings only, no people. Only videos we have the right to use.</span></p>
<div><div class="f" role="group" aria-labelledby="vi-l-file"><span id="vi-l-file">File on this computer</span><div class="up"><div><b id="vi-file-name"></b><small id="vi-file-note" role="status"></small></div><button type="button" class="btn line sm" id="vi-choose"></button><input type="file" id="vi-file" accept="video/mp4,.mp4" hidden></div></div>
<p id="vi-good" hidden>${icon('check', 's18')}<span>H.264, upright, not too long, not too large</span></p><ul class="err" id="vi-wrong" role="alert"></ul></div>
<div><label class="f">Link to the file<input id="vi-url" type="url" inputmode="url" maxlength="500" placeholder="https://" aria-describedby="vi-e-url vi-linked"></label><p class="err" id="vi-e-url"></p><p id="vi-linked" role="status"></p></div>
<details id="vi-how"><summary>How to get the link</summary><p>Our own videos need none: put the file with the others and have it put online (docs/admin-panel.md, “Add a video background”). It is then offered on this page by itself. Any other address works too, if it opens the file and not a page around it. YouTube and Google Drive only give a page.</p></details></div>
<div class="g2"><div><label class="f">Name<span class="cnt" id="vi-count"></span><input id="vi-name" maxlength="40" aria-describedby="vi-e-name"></label><p class="err" id="vi-e-name"></p></div>
<div><label class="f">Group<input id="vi-group" maxlength="20" list="vi-groups" aria-describedby="vi-e-group"></label><datalist id="vi-groups"></datalist><p class="err" id="vi-e-group"></p></div></div>
${flip('vi-on', 'Shown in the app', 'Off: it stays here, but nobody sees it.')}
${flip('vi-loops', 'Repeats by itself', 'Its end runs into its beginning. If not, the app lets the two melt together.')}
<fieldset id="vi-fit"><legend>Text on it, <span id="vi-of"></span></legend><p id="vi-nofit">Not measured for this video. The app puts white text in the middle and darkens the whole video.</p><button type="button" class="btn line sm" id="vi-set">Set it by hand</button>
<div id="vi-knobs">${seg('vi-place', 'Place', 'Top', 'Middle', 'Bottom')}${seg('vi-ink', 'Text', 'Light', 'Dark')}
<label class="vi-seg"><span>Veil <output id="vi-much"></output></span><input type="range" id="vi-shade" min="0" max="90" step="2"></label>
${seg('vi-head', 'Surah’s name', 'Light', 'Dark')}${seg('vi-foot', 'Credits', 'Light', 'Dark')}</div>
<p class="hint">This is what “Auto” means in the app. People can still choose another place or colour.</p></fieldset>
<div class="vi-acts"><button type="button" class="btn line sm" id="vi-remove">${icon('bin', 's18')}Remove</button><span id="vi-move"><button type="button" class="btn line sm" data-step="first">First</button><button type="button" class="btn line sm" data-step="-1">Earlier</button><button type="button" class="btn line sm" data-step="1">Later</button></span>
<button type="button" class="btn line sm" id="vi-close">Close</button><button type="submit" class="btn gold2 sm" id="vi-done"></button></div></div></form></dialog>`;

let saved = [], items = [], ready = false; // as in the database, and as on the page, where a removed one is still there as `gone`
let shown = '', stock = []; // the group that is chosen ('' is all), and our own files, whether they are on the list or not
let now = null, adding = false, card = 'story'; // the video in the box, whether it is a new one, and the size of the card
let pick = null; // the chosen file of a new one: {name, note, url, seconds, bytes, width, height, wrong}
let seen = {url: '', state: ''}; // what came of the last link: 'same', 'other: …' or 'unknown'
const pictures = new Map(); // id → {type, data}, as they come

const doc = (...path) => fire.fs.doc(fire.db, ...path), videos = () => doc('board', 'videos');
const FIELDS = ['id', 'name', 'url', 'seconds', 'bytes', 'on', 'picture', 'group', 'loops', 'fit'];
const plain = v => Object.fromEntries(FIELDS.filter(f => v[f] !== undefined).map(f => [f, v[f]]));
const left = () => items.filter(v => !v.gone);
const changed = () => ready && text(left().map(plain)) !== text(saved);
const groups = () => [...new Set(items.map(v => v.group))];
const source = p => `data:${p.type};base64,${p.data}`;
const several = n => n === 1 ? '1 video' : `${n} videos`;

// ---- The database ----

const fromStore = d => (d?.items ?? []).map(plain);

async function load() {
  saved = fromStore((await fire.fs.getDoc(videos())).data());
  items = saved.map(v => structuredClone(v));
  together();
  ready = true;
}

// Our own files. Without an answer the page works as before, only without its offer.
async function loadStock() {
  stock = await fetch(HOST + 'list.json').then(r => r.ok ? r.json() : []).catch(() => []);
  if ($('vi-body')) draw();
}

// The pictures of the list, a few at a time; each is put where it belongs when it is here.
async function loadPictures() {
  const want = items.filter(v => v.picture && !pictures.has(v.picture)), next = async () => {
    for (let v; v = want.shift();) {
      const id = v.picture, d = await fire.fs.getDoc(doc('pictures', id)).then(d => d.data()).catch(() => null);
      if (!d) continue;
      pictures.set(id, {type: d.type, data: d.data.toBase64()});
      for (const i of $$(`#vi-list img[data-picture="${id}"]`)) i.src = source(pictures.get(id));
      if (now?.picture === id) drawCard();
    }
  };
  await Promise.all(Array.from({length: 6}, next));
}

const whole = (n, most) => Number.isInteger(n) && n >= 1 && n <= most, ink = v => v === 'light' || v === 'dark';
const isFit = f => Object.keys(SIZES).every(s => f[s] && ['top', 'middle', 'bottom'].includes(f[s].place) && ink(f[s].ink) && ink(f[s].head) && ink(f[s].foot) && f[s].shade >= 0 && f[s].shade <= 1);
const isRight = v => /^[\w-]{1,64}$/.test(v.id) && typeof v.name === 'string' && !!v.name.trim() && v.name.length <= 40 && !!link(v.url)
  && whole(v.seconds, SECONDS) && whole(v.bytes, BYTES) && typeof v.on === 'boolean' && /^[\w-]{1,64}$/.test(v.picture)
  && typeof v.group === 'string' && !!v.group.trim() && v.group.length <= 20 && typeof v.loops === 'boolean' && (v.fit === undefined || isFit(v.fit));

function publish() {
  if (is.busy) return;
  if (!changed()) return say('Nothing has changed.');
  const next = left().map(plain), odd = next.find(v => !isRight(v)), {fs, db} = fire;
  if (odd) return say(`“${odd.name}” is not complete. Remove it, then add it again.`, 'bad');
  run('Publishing…', next.some(v => v.on) ? 'Published. People see it the next time they open the share screen.' : 'Published. No video is on, so the app shows only its colours.', async () => {
    // The pictures first, a few at a time: until the list names them nobody looks for them. One that is there stays.
    const had = saved.map(v => v.picture), sent = next.map(v => v.picture).filter(p => !had.includes(p));
    for (let i = 0; i < sent.length; i += 5) {
      if (sent.length > 5) say(`Publishing… picture ${i + 1} of ${sent.length}`);
      await fs.runTransaction(db, async t => {
        const some = sent.slice(i, i + 5), there = await Promise.all(some.map(p => t.get(doc('pictures', p))));
        some.forEach((p, n) => {
          if (!there[n].exists()) t.set(doc('pictures', p), {type: pictures.get(p).type, data: fs.Bytes.fromBase64String(pictures.get(p).data)});
        });
      });
    }
    // Only if the list is still what this page loaded: two windows never overwrite each other unseen.
    await fs.runTransaction(db, async t => {
      if (text(fromStore((await t.get(videos())).data())) !== text(saved)) throw CHANGED;
      t.set(videos(), {items: next});
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    // Nobody needs these any more. If it fails, only a little room is lost.
    const uses = next.map(v => v.picture);
    await Promise.all(had.filter(p => p && !uses.includes(p)).map(p => fs.deleteDoc(doc('pictures', p)).catch(() => {})));
    saved = structuredClone(next);
    items = left();
    draw();
  });
}

// ---- The list ----

// The videos of a group stand together, in the order the groups first appear: that is how the app shows them.
function together() {
  for (const v of items) v.group = v.group || 'More';
  items = groups().flatMap(g => items.filter(v => v.group === g));
}

const TILE = `<button type="button" class="vi-tile" data-do="open"><img alt="" decoding="async"><b></b></button><button type="button" class="sw" role="switch" data-do="on"><i></i></button>`;
const GONE = `<p><b></b> is removed</p><button type="button" class="btn line sm" data-do="undo">Undo</button>`;

function tile(v) {
  const li = document.createElement('li'), part = what => li.querySelector(`[data-do=${what}]`);
  li.dataset.id = v.id;
  li.className = v.gone ? 'gone' : v.on ? '' : 'off';
  li.innerHTML = v.gone ? GONE : TILE;
  li.querySelector('b').textContent = v.name;
  if (v.gone) return part('undo').ariaLabel = `Undo: put ${v.name} back`, li;
  const img = li.querySelector('img'), p = pictures.get(v.picture);
  img.dataset.picture = v.picture;
  if (p) img.src = source(p);
  part('open').ariaLabel = `Change ${v.name}`;
  part('on').setAttribute('aria-checked', v.on);
  part('on').ariaLabel = `Show ${v.name} in the app`;
  return li;
}

function draw() {
  if (!$('vi-body')) return; // signed out meanwhile
  const there = left(), on = there.filter(v => v.on).length, names = groups();
  if (!names.includes(shown)) shown = '';
  $('vi-chips').hidden = names.length < 2;
  $('vi-chips').replaceChildren(...['', ...names].map(g => {
    const b = document.createElement('button');
    b.type = 'button';
    b.dataset.group = g;
    b.ariaPressed = g === shown;
    b.append(g || 'All', Object.assign(document.createElement('span'), {textContent: there.filter(v => !g || v.group === g).length}));
    return b;
  }));
  $('vi-list').replaceChildren(...names.filter(g => !shown || g === shown).map(g => {
    const box = document.createElement('section'), at = names.indexOf(g), mine = items.filter(v => v.group === g), some = mine.filter(v => !v.gone);
    box.dataset.group = g;
    box.innerHTML = `<div class="vi-gh"><input maxlength="20" autocomplete="off"><small></small><button type="button" data-do="up">${icon('up', 's22')}</button><button type="button" data-do="down">${icon('down', 's22')}</button></div><ol></ol>`;
    const [name, , up, down] = box.firstChild.children;
    name.value = name.defaultValue = g;
    name.size = Math.max(5, g.length);
    name.ariaLabel = `Name of the group ${g}`;
    box.querySelector('small').textContent = `${some.filter(v => v.on).length} of ${some.length} on`;
    up.ariaLabel = `Move ${g} up`;
    down.ariaLabel = `Move ${g} down`;
    up.disabled = at === 0;
    down.disabled = at === names.length - 1;
    box.lastChild.ariaLabel = `${g}, in the order of the app`;
    box.lastChild.append(...mine.map(tile));
    return box;
  }));
  $('vi-none').hidden = items.length > 0;
  $('vi-hint').hidden = !items.length;
  const count = `${on} of ${there.length} on`;
  setState('vi-state', ...changed() ? ['wait', there.length ? count : 'No video', 'Changed here, not published yet']
    : there.length ? [on ? 'ok' : '', count, 'In the app: Share, Video, Background'] : ['', 'No video yet', 'In the app: Share, Video, Background']);
  drawStock();
  loadPictures();
}

// What was said is about the list before.
function edited(tell = '') {
  if (!is.busy && $$('#videos [data-reload]')[0].hidden) say();
  draw();
  $('vi-live').textContent = tell;
}

const focus = s => $('vi-list').querySelector(s)?.focus();

function moveGroup(g, step) {
  const names = groups(), at = names.indexOf(g);
  names.splice(at, 1);
  names.splice(at + step, 0, g);
  items = names.flatMap(n => items.filter(v => v.group === n));
  edited(`${g} is now group ${at + step + 1} of ${names.length}.`);
  const box = $$('#vi-list section').find(s => s.dataset.group === g), [up, down] = box.querySelectorAll('.vi-gh button');
  (step < 0 && !up.disabled || down.disabled ? up : down).focus();
}

function renameGroup(field) {
  const old = field.defaultValue, name = tidy(field.value);
  if (!name || name === old) return field.value = old;
  for (const v of items) if (v.group === old) v.group = name;
  if (shown === old) shown = name;
  together();
  edited(`The group ${old} is now ${name}.`);
}

function remove(v, gone) {
  if (!gone && left().length >= MOST) return say(`The list is full: ${MOST} is the most. Remove another one first.`, 'bad');
  v.gone = gone;
  edited(gone ? `${v.name} is removed. Nothing is public until you publish.` : `${v.name} is back.`);
  focus(`[data-id="${v.id}"] [data-do=${gone ? 'undo' : 'open'}]`);
}

// ---- Our own files ----

// Offered: those that are not on the list, and those whose file is another one now or whose text was measured again (`before`:
// what was measured earlier). A text that was set by hand here stays.
const fresh = () => stock.filter(s => !items.some(v => v.id === s.id));
const newer = () => stock.filter(s => items.some(v => v.id === s.id && !v.gone && (v.url !== s.url || text(v.fit) !== text(s.fit) && !!s.before?.some(f => text(f) === text(v.fit)))));

function drawStock() {
  const f = fresh(), n = newer(), room = Math.max(0, MOST - left().length), box = $('vi-ready');
  box.hidden = !ready || !(f.length && room) && !n.length;
  if (box.hidden) return;
  const add = Math.min(f.length, room);
  box.querySelector('b').textContent = [f.length && `${several(add)} from our hosting ${add === 1 ? 'is' : 'are'} not on the list`, n.length && `${several(n.length)} ${n.length === 1 ? 'has' : 'have'} a newer version`].filter(Boolean).join(', ');
  box.querySelector('span').textContent = 'With name, group and the place for the text. You can change all of it before you publish.';
  box.querySelector('button').textContent = !f.length ? 'Take the newer' : add > 1 ? `Add all ${add}` : 'Add it';
}

function takeStock() {
  const add = fresh().slice(0, Math.max(0, MOST - left().length)), swap = newer(), all = [...add, ...swap];
  return run('Getting the small pictures…', `${[add.length && `${several(add.length)} added`, swap.length && `${several(swap.length)} brought up to date`].filter(Boolean).join(', ')}. Look through ${all.length === 1 ? 'it' : 'them'}, then press “Publish changes”.`, async () => {
    const want = all.map(v => v.picture).filter(p => !pictures.has(p));
    await Promise.all(Array.from({length: 6}, async () => {
      for (let id; id = want.shift();) {
        const r = await fetch(`${HOST}${id}.jpg`).catch(() => null);
        if (!r?.ok) throw Object.assign(new Error('no picture'), {code: 'unavailable'});
        pictures.set(id, {type: 'image/jpeg', data: base64(await r.arrayBuffer())});
      }
    }));
    items.push(...add.map(v => plain({...structuredClone(v), on: true})));
    // The name, the group and whether it is on stay as they were chosen here.
    for (const s of swap) Object.assign(items.find(v => v.id === s.id), plain({...structuredClone(s), name: undefined, group: undefined}));
    together();
    draw();
  });
}
const base64 = buffer => {
  let s = '';
  for (const b of new Uint8Array(buffer)) s += String.fromCharCode(b);
  return btoa(s);
};

// ---- The box: one video ----

const byId = id => items.find(v => v.id === id);
const plays = () => !$('vi-video').hidden;

function openBox(v) {
  adding = !v;
  now = v ?? {id: crypto.randomUUID(), name: '', url: '', seconds: 0, bytes: 0, on: true, picture: '', group: shown, loops: false};
  $('vi-title').textContent = v ? 'Change this video' : 'Add a video';
  $('vi-done').textContent = v ? 'Done' : 'Add to the list';
  $('vi-close').hidden = !!v;
  $('vi-file-part').hidden = !!v;
  $('vi-remove').hidden = $('vi-move').hidden = !v;
  $('vi-groups').replaceChildren(...groups().map(g => new Option(g)));
  $('vi-name').value = now.name;
  $('vi-group').value = now.group;
  $('vi-url').value = '';
  $('vi-how').open = false;
  for (const f of ['name', 'group', 'url']) mark(f, '');
  dropPick();
  seen = {url: '', state: ''};
  stop();
  drawPick();
  drawLink();
  count();
  drawBox();
  $('vi-box').showModal();
  drawCard(); // now that it has a size
  $('vi-form').scrollTop = 0;
  $(v ? 'vi-title' : 'vi-choose').focus({preventScroll: true}); // not the name: a phone would open its keyboard
}

function closed() {
  if ($('vi-box').open) return draw(); // another one was opened at once
  const v = now;
  stop();
  dropPick();
  now = null;
  if (adding) return $(items.includes(v) ? 'vi-publish' : 'vi-new').focus();
  draw();
  focus(`[data-id="${v?.id}"] [data-do=${v?.gone ? 'undo' : 'open'}]`);
}

const press = (id, value) => $(id).querySelectorAll('button').forEach(b => b.ariaPressed = b.dataset.is === value);

function drawBox() {
  const v = now, f = v.fit?.[card], mine = left().filter(x => x.group === v.group), at = mine.indexOf(v);
  $('vi-about').textContent = v.seconds ? `${long(v.seconds)} · ${size(v.bytes)}${adding ? '' : ` · number ${at + 1} of ${mine.length} in ${v.group}`}` : '';
  $('vi-about').hidden = adding;
  $('vi-on').ariaChecked = v.on;
  $('vi-loops').ariaChecked = v.loops;
  press('vi-size', card);
  $('vi-of').textContent = `for ${card[0].toUpperCase() + card.slice(1)}`;
  $('vi-nofit').hidden = $('vi-set').hidden = !!f;
  $('vi-knobs').hidden = !f;
  if (f) {
    press('vi-place', f.place);
    press('vi-ink', f.ink);
    press('vi-head', f.head);
    press('vi-foot', f.foot);
    $('vi-shade').value = Math.round(f.shade * 100);
    $('vi-much').textContent = f.shade ? `${Math.round(f.shade * 100)}%` : 'none';
  }
  for (const b of $('vi-move').children) b.disabled = b.dataset.step === '1' ? at >= mine.length - 1 : at <= 0;
  drawCard();
}

// The app's card (ShareCard in lib/ui/share_studio.dart) over the video, near enough to judge the text.
function drawCard() {
  const f = now.fit?.[card] ?? {place: 'middle', ink: 'light', shade: 0, head: 'light', foot: 'light'}, c = $('vi-card'), p = pictures.get(now.picture);
  c.style.setProperty('--tall', SIZES[card]);
  c.style.setProperty('--veil', f.shade);
  c.className = `${card} ${f.place} ink-${f.ink} head-${f.head} foot-${f.foot}${now.fit ? '' : ' plain'}`;
  $('vi-back').hidden = !p;
  if (p) $('vi-back').src = source(p);
  else $('vi-back').removeAttribute('src');
  // The passage shrinks as a whole when the card has no room for it, as in the app.
  const words = c.querySelector('.vc-text');
  c.style.setProperty('--fit', Math.min(1, words.parentNode.clientHeight / words.offsetHeight || 1));
  $('vi-play').disabled = !(now.url || pick?.url);
  $('vi-play').textContent = plays() ? 'Stop' : 'Play the video';
}

function play() {
  if (plays()) return stop(), drawCard();
  const v = $('vi-video');
  $('vi-e-play').textContent = '';
  v.hidden = false;
  v.src = pick?.url || now.url;
  v.play().catch(() => {}); // what went wrong comes as an event
  drawCard();
}

function stop() {
  const v = $('vi-video');
  $('vi-e-play').textContent = '';
  if (v.getAttribute('src')) letGo(v);
  v.hidden = true;
}

// Sets one thing of the text, for the card that is shown.
function setFit(what, value) {
  now.fit[card][what] = value;
  drawBox();
}

function move(step) {
  const mine = left().filter(v => v.group === now.group), at = mine.indexOf(now), to = mine[step === 'first' ? 0 : at + Number(step)];
  items.splice(items.indexOf(now), 1);
  items.splice(items.indexOf(to) + (step === '1' ? 1 : 0), 0, now);
  drawBox();
  $('vi-live').textContent = `${now.name} is now number ${mine.indexOf(to) + 1} of ${mine.length}.`;
}

// Name and group, for a video on the list: at once, as long as something is there.
function setWord(what) {
  const value = tidy($('vi-' + what).value);
  mark(what, value ? '' : what === 'name' ? 'Write a name.' : 'Write a group, for example Sky.');
  if (!value || adding || now[what] === value) return;
  now[what] = value;
  if (what === 'group') {
    items.push(...items.splice(items.indexOf(now), 1)); // the last of its new group
    together();
  }
  drawBox();
}

// The way back closes it too, or the page behind it could not be used.
addEventListener('popstate', () => $('vi-box')?.close());

// ---- The chosen file ----

function dropPick() {
  if (pick?.url) URL.revokeObjectURL(pick.url);
  pick = null;
}

async function choose(file) {
  dropPick();
  stop();
  const mine = pick = {name: file.name, note: 'Checking…', wrong: [], url: URL.createObjectURL(file)}, v = now;
  delete v.fit;
  Object.assign(v, {picture: '', loops: false, seconds: 0});
  drawPick();
  drawBox();
  const about = await look(file).catch(() => null), wrong = mistakes(file, about), note = (about ? `${long(about.seconds)} · ${about.width} × ${about.height} · ` : '') + size(file.size);
  let found = null;
  if (!wrong.length) {
    mine.note = `${note} · finding the best place for the text…`;
    if (pick === mine) drawPick();
    found = await study(mine.url, about.seconds).catch(() => (wrong.push(`This browser cannot show it. ${AGAIN}`), null));
  }
  if (pick !== mine) return; // another file was chosen meanwhile, or the box was closed
  Object.assign(mine, {wrong, note, ...about, bytes: file.size, good: !!found});
  if (found) {
    v.picture = crypto.randomUUID();
    pictures.set(v.picture, found.picture);
    Object.assign(v, {loops: found.loops, fit: found.fit, seconds: Math.min(SECONDS, Math.round(about.seconds)), bytes: file.size});
  }
  drawPick();
  drawBox();
  checkLink();
}

function drawPick() {
  const p = pick;
  $('vi-file-name').textContent = p?.name ?? 'No file yet';
  $('vi-file-note').textContent = (p?.note ?? 'MP4, upright, up to 30 seconds and 8 MB').replace(/ (?=[×\dKM])/g, '\u00a0').replace(/·\u00a0/g, '· '); // no break before a unit
  $('vi-choose').textContent = p ? 'Change' : 'Choose';
  $('vi-choose').ariaLabel = p ? 'Change the video' : 'Choose a video';
  $('vi-good').hidden = !p?.good;
  $('vi-wrong').replaceChildren(...(p?.wrong ?? []).map(t => Object.assign(document.createElement('li'), {textContent: t})));
}

// ---- The link ----

function linkMistake() {
  const typed = $('vi-url').value.trim(), u = link(typed);
  if (!u) return 'Write the whole link, starting with https://';
  if (u.hostname === 'github.com') {
    if (/\/(blob|tree|releases\/(tag|new|edit))(\/|$)|\/releases\/?$/.test(u.pathname)) return 'This is a page on GitHub, not the file. On that page, right-click the name of the file and copy its link.';
    if (/\/releases\/download\/untagged-/.test(u.pathname)) return 'This release is still a draft, so nobody else can open it. Publish it on GitHub, then copy the link again.';
  }
  if (/(^|\.)(youtube\.com|youtube-nocookie\.com|youtu\.be)$/.test(u.hostname)) return 'YouTube has no link to the file itself, only to a page that plays it, so the app cannot use it. See “How to get the link”.';
  if (/^(drive|photos)\.google\.com$|^photos\.app\.goo\.gl$/.test(u.hostname)) return 'This opens a page of Google, not the file, so the app cannot use it. See “How to get the link”.';
  return left().some(v => v.url === u.href) ? 'This video is on the list already.' : '';
}

// Opens the link as the app will, and compares. The browser can see how long and how large the picture is, but not the bytes.
async function checkLink() {
  const url = $('vi-url').value.trim() && !linkMistake() ? link($('vi-url').value.trim()).href : '';
  if (!url || !pick?.good) return drawLink(seen = {url: '', state: ''});
  if (seen.url === url && seen.file === pick) return seen.done;
  const mine = seen = {url, file: pick, state: 'checking'}, v = player('');
  mine.done = (async () => {
    v.preload = 'metadata';
    v.src = url;
    try {
      await until(v, 'loadedmetadata');
      const same = v.videoWidth === mine.file.width && v.videoHeight === mine.file.height && Math.abs(v.duration - mine.file.seconds) < 0.6;
      mine.state = same ? 'same' : `This link opens another video: ${long(v.duration)}, ${v.videoWidth} × ${v.videoHeight}. Yours is ${long(mine.file.seconds)}, ${mine.file.width} × ${mine.file.height}.`;
    } catch {
      mine.state = 'unknown';
    }
    letGo(v);
    if (seen === mine) drawLink();
  })();
  drawLink();
  return mine.done;
}

const other = () => ['', 'checking', 'same', 'unknown'].includes(seen.state) ? '' : seen.state;

function drawLink() {
  if (!$('vi-form')) return;
  mark('url', other());
  $('vi-linked').className = seen.state === 'same' ? 'ok' : '';
  $('vi-linked').textContent = {checking: 'Checking the link…', same: 'The link works, and it is the same video.', unknown: 'Could not be checked. Open the link in a new tab: the video should play or download. If it does, go on.'}[seen.state] ?? '';
}

function mark(field, mistake) {
  $('vi-e-' + field).textContent = mistake;
  $('vi-' + field).classList.toggle('bad', !!mistake);
  $('vi-' + field).setAttribute('aria-invalid', !!mistake);
}

// ---- Adding it ----

async function add() {
  if (is.busy) return;
  const name = tidy($('vi-name').value), group = tidy($('vi-group').value), bad = linkMistake();
  if (!pick) $('vi-wrong').replaceChildren(Object.assign(document.createElement('li'), {textContent: 'Choose the file.'}));
  mark('name', name ? '' : 'Write a name.');
  mark('group', group ? '' : 'Write a group, for example Sky.');
  if (bad) mark('url', bad);
  const first = !pick?.good ? 'vi-choose' : bad ? 'vi-url' : !name ? 'vi-name' : !group ? 'vi-group' : '';
  if (first) return $(first).focus();
  const file = pick, v = now;
  if (!await run('Checking the link…', '', checkLink)) return;
  if (other()) return $('vi-url').focus();
  if (pick !== file || !seen.url) return; // changed while it was looked at
  items.push(Object.assign(v, {name, group, url: seen.url}));
  together();
  $('vi-box').close();
  draw();
  say(`Added at the end of ${group}. Press “Publish changes” to show it in the app.`, 'good');
}

const count = () => $('vi-count').textContent = `${$('vi-name').value.length} / 40`;

// ---- What app.js calls ----

export const unsaved = () => changed() || !!(ready && adding && $('vi-box')?.open && (pick || $('vi-name').value || $('vi-url').value));

export function start() {
  saved = [];
  items = [];
  stock = [];
  shown = '';
  ready = false;
  $('vi-publish').onclick = publish;
  $('vi-new').onclick = () => is.busy ? undefined : left().length >= MOST ? say(`The list is full: ${MOST} is the most. Remove one first.`, 'bad') : openBox();
  $('vi-ready').querySelector('button').onclick = takeStock;
  $('vi-chips').onclick = e => {
    const b = e.target.closest('button');
    if (!b) return;
    shown = b.dataset.group;
    draw();
    $('vi-chips').querySelector('[aria-pressed=true]').focus();
  };
  $('vi-list').onclick = e => {
    const b = e.target.closest('[data-do]'), what = b?.dataset.do;
    if (!b || is.busy) return;
    if (what === 'up' || what === 'down') return moveGroup(b.closest('section').dataset.group, what === 'up' ? -1 : 1);
    const v = byId(b.closest('li').dataset.id);
    if (what === 'open') openBox(v);
    if (what === 'undo') remove(v, false);
    if (what === 'on') v.on = !v.on, edited(), focus(`[data-id="${v.id}"] [data-do=on]`);
  };
  $('vi-list').onchange = e => renameGroup(e.target);
  // With braces: a handler that returns false stops the key or the click.
  $('vi-list').onkeydown = e => { if (e.key === 'Enter' && e.target.matches('input')) e.target.blur() };

  $('vi-form').onsubmit = e => (e.preventDefault(), adding ? add() : $('vi-box').close());
  $('vi-close').onclick = () => $('vi-box').close();
  $('vi-box').onclose = closed;
  $('vi-box').onclick = e => { if (e.target === $('vi-box') && !adding) $('vi-box').close() }; // beside it
  $('vi-size').onclick = e => e.target.dataset.is && (card = e.target.dataset.is, drawBox());
  for (const what of ['place', 'ink', 'head', 'foot']) $('vi-' + what).onclick = e => e.target.dataset.is && setFit(what, e.target.dataset.is);
  $('vi-shade').oninput = e => setFit('shade', Number(e.target.value) / 100);
  $('vi-set').onclick = () => {
    now.fit = Object.fromEntries(Object.keys(SIZES).map(s => [s, {place: 'middle', ink: 'light', shade: .5, head: 'light', foot: 'light'}]));
    drawBox();
    $('vi-place').querySelector('[aria-pressed=true]').focus();
  };
  for (const what of ['on', 'loops']) $('vi-' + what).onclick = () => (now[what] = !now[what], drawBox());
  $('vi-move').onclick = e => e.target.dataset.step && move(e.target.dataset.step);
  $('vi-remove').onclick = () => {
    const v = now;
    $('vi-box').close();
    remove(v, true);
  };
  $('vi-play').onclick = play;
  $('vi-video').onerror = () => {
    if (!$('vi-video').getAttribute('src')) return; // stopped
    stop();
    drawCard();
    $('vi-e-play').textContent = 'It does not play from its link. Check the internet, and whether the file is still there. If it is gone, remove the video from the list.';
  };
  $('vi-choose').onclick = () => $('vi-file').click();
  $('vi-file').onchange = e => {
    const file = e.target.files[0];
    e.target.value = '';
    if (file) choose(file);
  };
  $('vi-name').oninput = () => (count(), mark('name', ''));
  $('vi-name').onchange = () => setWord('name');
  $('vi-group').onchange = () => setWord('group');
  $('vi-url').oninput = () => (seen = {url: '', state: ''}, drawLink());
  $('vi-url').onchange = () => $('vi-url').value.trim() && linkMistake() ? mark('url', linkMistake()) : checkLink();
}

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('vi-body') || $('videos').hidden || !again && changed()) return;
  if (!await run('Loading…', '', load, {retry: true}) || !$('vi-body')) return;
  $('vi-body').hidden = $('vi-publish').hidden = $('vi-new').hidden = false;
  draw();
  loadStock();
}

// The videos people can put behind an ayah. All of them are in one document, board/videos, as {items: [{id, name, url, seconds,
// bytes, on, thumb}]}, which lib/data/backgrounds.dart reads. firestore.rules sees only that it is a list of at most 60, so what
// is in it is checked here. The files are somewhere else: the page keeps their links.

import {$, $$, CHANGED, fire, is, link, run, say, setState, size, text, tidy} from '../common.js';

// 60 with the largest small picture (15 KB) stay under the 1 MiB a document can have. The app reads pictures up to 20 KB.
const MOST = 60, SECONDS = 30, BYTES = 8e6, THUMB = 15 * 1024, WIDE = 720, HIGH = 1280;
const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;

export const html = `<div class="ph"><div><h1 tabindex="-1">Video backgrounds</h1><p id="vi-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="vi-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div class="two" id="vi-body" hidden>
<div><ol id="vi-list" aria-label="Videos, in the order of the app"></ol><p id="vi-live" role="status"></p>
<div id="vi-none">${icon('videos')}<b>No video yet</b><p>The app shows only its colours behind an ayah, as today. Add the first video here, then press “Publish changes”.</p></div>
<p class="hint" id="vi-hint">${icon('info', 's18')}<span>The app shows them in this order. A video that is off, or removed, goes from the app the next time someone opens the share screen. Its file stays where it is.</span></p></div>
<form id="vi-form" novalidate autocomplete="off"><h2>Add a video</h2>
<p class="hint">${icon('info', 's18')}<span>Nature and buildings only, no people. Only videos we have the right to use.</span></p>
<div><div class="f" role="group" aria-labelledby="vi-l-file"><span id="vi-l-file">File on this computer</span><div class="up"><div class="vi-th">${icon('videos')}<img id="vi-thumb" alt="" hidden></div><div><b id="vi-file-name"></b><small id="vi-file-note" role="status"></small></div><button type="button" class="btn line sm" id="vi-choose"></button><input type="file" id="vi-file" accept="video/mp4,.mp4" hidden></div></div>
<p id="vi-good" hidden>${icon('check', 's18')}<span>H.264, upright, not too long, not too large</span></p><ul class="err" id="vi-wrong" role="alert"></ul></div>
<div><label class="f">Name<span class="cnt" id="vi-count"></span><input id="vi-name" maxlength="40" aria-describedby="vi-e-name"></label><p class="err" id="vi-e-name"></p></div>
<div><label class="f">Link to the file<input id="vi-url" type="url" inputmode="url" maxlength="500" placeholder="https://" aria-describedby="vi-e-url vi-linked"></label><p class="err" id="vi-e-url"></p><p id="vi-linked" role="status"></p></div>
<details id="vi-how"><summary>How to get the link</summary><ol><li>Open <a href="https://github.com/thenasihun/One-Verse/releases/new" target="_blank" rel="noopener">a new release on GitHub</a>.</li><li>Write a tag, for example videos-1. Drop the file in the box for files and wait until it is there.</li><li>Press “Publish release”. A draft does not work.</li><li>On the page that opens, right-click the name of the file, copy its link, and put it here.</li></ol></details>
<button type="submit" class="btn gold2 wide" id="vi-add">Add to the list</button></form>
</div>
<dialog id="vi-play" aria-labelledby="vi-play-name"><h2 id="vi-play-name"></h2><video id="vi-video" controls loop muted playsinline></video><p class="err" id="vi-e-play" role="alert"></p><div class="acts"><button type="button" class="btn line" id="vi-close">Close</button></div></dialog>`;

let saved = [], items = [], ready = false; // as in the database, and as on the page, where a removed one is still there as `gone`
let pick = null; // the chosen file: {name, note, thumb, seconds, bytes, width, height, wrong}
let seen = {url: '', state: ''}; // what came of the last link: 'same', 'other: …' or 'unknown'

const videos = () => fire.fs.doc(fire.db, 'board', 'videos');
const long = s => `${Math.floor(s / 60)}:${String(Math.round(s) % 60).padStart(2, '0')}`;
const plain = v => ({id: v.id, name: v.name, url: v.url, seconds: v.seconds, bytes: v.bytes, on: v.on, thumb: v.thumb});
const left = () => items.filter(v => !v.gone);
const changed = () => ready && text(left().map(plain)) !== text(saved);
const picture = data => `data:image/${data.startsWith('/9j/') ? 'jpeg' : 'webp'};base64,${data}`;

// ---- The database ----

// The small pictures as text, so that two lists can be compared.
const fromStore = d => (d?.items ?? []).map(v => ({...plain(v), thumb: v.thumb?.toBase64?.() ?? ''}));

async function load() {
  saved = fromStore((await fire.fs.getDoc(videos())).data());
  items = saved.map(plain);
  ready = true;
}

const whole = (n, most) => Number.isInteger(n) && n >= 1 && n <= most;
const isRight = v => /^[\w-]{1,64}$/.test(v.id) && typeof v.name === 'string' && !!v.name.trim() && v.name.length <= 40 && !!link(v.url)
  && whole(v.seconds, SECONDS) && whole(v.bytes, BYTES) && typeof v.on === 'boolean' && v.thumb !== '' && atob(v.thumb).length <= THUMB;

function publish() {
  if (is.busy) return;
  if (!changed()) return say('Nothing has changed.');
  const next = left().map(plain), odd = next.find(v => !isRight(v)), {fs, db} = fire;
  if (odd) return say(`“${odd.name}” is not complete. Remove it, then add it again.`, 'bad');
  run('Publishing…', next.some(v => v.on) ? 'Published. People see it the next time they open the share screen.' : 'Published. No video is on, so the app shows only its colours.', async () => {
    // Only if the list is still what this page loaded: two windows never overwrite each other unseen.
    await fs.runTransaction(db, async t => {
      if (text(fromStore((await t.get(videos())).data())) !== text(saved)) throw CHANGED;
      t.set(videos(), {items: next.map(v => ({...v, thumb: fs.Bytes.fromBase64String(v.thumb)}))});
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    saved = next;
    items = left();
    draw();
  });
}

// ---- The list ----

const GONE = `<span><b></b> is removed</span><button type="button" class="btn line sm" data-do="undo">Undo</button>`;
const ROW = `<span class="vi-ord"><button type="button" data-do="up">${icon('up', 's22')}</button><button type="button" data-do="down">${icon('down', 's22')}</button></span>
<button type="button" class="vi-th" data-do="play"><img alt=""></button><div><b></b><small></small></div>
<button type="button" class="sw" role="switch" data-do="on"><i></i></button><button type="button" class="vi-bin" data-do="remove">${icon('bin')}</button>`;

function draw() {
  if (!$('vi-body')) return; // signed out meanwhile
  const there = left(), on = there.filter(v => v.on).length;
  $('vi-list').replaceChildren(...items.map(v => {
    const li = document.createElement('li'), part = what => li.querySelector(`[data-do=${what}]`), name = (what, label) => part(what).ariaLabel = label;
    li.dataset.id = v.id;
    li.innerHTML = v.gone ? GONE : ROW;
    li.querySelector('b').textContent = v.name;
    li.className = v.gone ? 'gone' : v.on ? '' : 'off';
    if (v.gone) return name('undo', `Undo: put ${v.name} back`), li;
    li.querySelector('small').textContent = `${long(v.seconds)} · ${size(v.bytes)}`;
    li.querySelector('img').src = picture(v.thumb);
    part('up').disabled = v === there[0];
    part('down').disabled = v === there.at(-1);
    part('on').setAttribute('aria-checked', v.on);
    name('up', `Move ${v.name} up`);
    name('down', `Move ${v.name} down`);
    name('play', `Play ${v.name}`);
    name('on', `Show ${v.name} in the app`);
    name('remove', `Remove ${v.name}`);
    return li;
  }));
  $('vi-list').hidden = !items.length;
  $('vi-none').hidden = items.length > 0;
  $('vi-hint').hidden = !items.length;
  const count = `${on} of ${there.length} on`;
  setState('vi-state', ...changed() ? ['wait', there.length ? count : 'No video', 'Changed here, not published yet']
    : there.length ? [on ? 'ok' : '', count, 'In the app: Share, Video, Background'] : ['', 'No video yet', 'In the app: Share, Video, Background']);
}

function act(id, what) {
  const at = items.findIndex(v => v.id === id), v = items[at], step = what === 'up' ? -1 : 1;
  let next = what, tell = '';
  if (what === 'play') return play(v);
  if (what === 'on') v.on = !v.on;
  if (what === 'remove') v.gone = true, next = 'undo', tell = `${v.name} is removed. Nothing is public until you publish.`;
  if (what === 'undo') {
    if (left().length >= MOST) return say(`The list is full: ${MOST} is the most. Remove another one first.`, 'bad');
    v.gone = false;
    next = 'remove';
    tell = `${v.name} is back.`;
  }
  if (what === 'up' || what === 'down') {
    let to = at + step;
    while (items[to].gone) to += step;
    items.splice(at, 1);
    items.splice(to, 0, v);
    const place = left().indexOf(v) + 1, count = left().length;
    if (place === 1) next = 'down';
    if (place === count) next = 'up';
    tell = `${v.name} is now number ${place} of ${count}.`;
  }
  edited();
  $('vi-live').textContent = tell;
  $('vi-list').querySelector(`[data-id="${id}"] [data-do=${next}]`).focus();
}

// What was said is about the list before.
function edited() {
  if (!is.busy && $$('#videos [data-reload]')[0].hidden) say();
  draw();
}

// ---- Playing one ----

function play(v) {
  $('vi-play-name').textContent = v.name;
  $('vi-e-play').textContent = '';
  $('vi-video').hidden = false;
  $('vi-video').src = v.url;
  $('vi-play').showModal();
  if (!matchMedia('(prefers-reduced-motion: reduce)').matches) $('vi-video').play().catch(() => {}); // what went wrong comes as an event
}

// The way back closes it too, or the page behind it could not be used.
addEventListener('popstate', () => $('vi-play')?.close());

// ---- The chosen file ----

// An MP4 is boxes in boxes, each with its length and four letters. Only the one called moov is needed, not the video itself.
function boxes(view, from = 0, to = view.byteLength) {
  const found = [];
  while (from + 8 <= to) {
    let length = view.getUint32(from), head = 8;
    if (length === 1 && from + 16 <= to) length = Number(view.getBigUint64(from + 8)), head = 16;
    if (length === 0) length = to - from;
    if (length < head || from + length > to) break;
    found.push({type: letters(view, from + 4), at: from + head, end: from + length});
    from += length;
  }
  return found;
}
const letters = (view, at) => String.fromCharCode(...[0, 1, 2, 3].map(i => view.getUint8(at + i)));

async function moov(file) {
  for (let from = 0; from + 8 <= file.size;) {
    const v = new DataView(await file.slice(from, from + 16).arrayBuffer()), type = letters(v, 4);
    const length = v.getUint32(0) === 1 && v.byteLength === 16 ? Number(v.getBigUint64(8)) : v.getUint32(0) || file.size - from;
    // "qt  " is a MOV file.
    if (from === 0 && (type !== 'ftyp' || letters(v, 8) === 'qt  ') || length < 8) return null;
    if (type === 'moov') return new DataView(await file.slice(from, from + length).arrayBuffer());
    from += length;
  }
  return null;
}

// What kind of video is in the file. Null when it is no MP4.
async function look(file) {
  const v = await moov(file);
  if (!v) return null;
  const inside = (box, ...path) => path.reduce((b, type) => b && boxes(v, b.at, b.end).find(x => x.type === type), box);
  const top = inside({at: 0, end: v.byteLength}, 'moov'), head = inside(top, 'mvhd');
  const track = top && boxes(v, top.at, top.end).find(b => b.type === 'trak' && letters(v, inside(b, 'mdia', 'hdlr').at + 8) === 'vide');
  if (!head || !track) return null;
  const list = inside(track, 'mdia', 'minf', 'stbl', 'stsd'), [kind] = boxes(v, list.at + 8, list.end), size = inside(track, 'tkhd');
  const wide = v.getUint8(head.at) === 1; // the times take 8 bytes instead of 4
  const seconds = (wide ? Number(v.getBigUint64(head.at + 24)) : v.getUint32(head.at + 16)) / v.getUint32(head.at + (wide ? 20 : 12));
  const turn = size.at + (v.getUint8(size.at) === 1 ? 52 : 40); // how a phone says that it was held upright
  const [a, b] = [36, 40].map(i => v.getUint32(turn + i) / 65536), lies = v.getInt32(turn) === 0 && v.getInt32(turn + 16) === 0;
  const setup = kind.type === 'avc1' && boxes(v, kind.at + 78, kind.end).find(x => x.type === 'avcC');
  return {codec: kind.type, profile: setup ? v.getUint8(setup.at + 1) : 0, seconds, width: Math.round(lies ? b : a), height: Math.round(lies ? a : b)};
}

const CODECS = {hvc1: 'HEVC (H.265)', hev1: 'HEVC (H.265)', dvh1: 'HEVC (H.265)', dvhe: 'HEVC (H.265)', av01: 'AV1', vp09: 'VP9', mp4v: 'an old kind of MPEG-4'};
const AGAIN = 'Save it again as MP4 with H.264, for example with HandBrake, which is free.';

// What is wrong with it, and what to do.
function mistakes(file, v) {
  const wrong = [];
  if (!v) wrong.push(`This is not an MP4 video. ${AGAIN}`);
  else {
    if (v.codec !== 'avc1') wrong.push(`The video in it is ${CODECS[v.codec] ?? 'not H.264'}, and old phones cannot play that. ${AGAIN}`);
    // Baseline, Main, Extended and High. What comes after is for studios.
    else if (![66, 77, 88, 100].includes(v.profile)) wrong.push('It is a kind of H.264 that phones cannot play. Save it again with 8 bit and 4:2:0, the usual setting.');
    if (v.width >= v.height) wrong.push(`It is not upright: ${v.width} × ${v.height}. Choose an upright one, or cut it to 1080 × 1920.`);
    if (Math.min(v.width, v.height) < WIDE || Math.max(v.width, v.height) < HIGH) wrong.push(`It is too small: ${v.width} × ${v.height}. It needs ${WIDE} × ${HIGH} or more.`);
    if (!(v.seconds > 0)) wrong.push('Its length cannot be read. Save it again as a normal MP4.');
    else if (v.seconds < 1) wrong.push('It is shorter than one second. Choose a longer one.');
    else if (v.seconds > SECONDS + 0.1) wrong.push(`It is ${long(Math.ceil(v.seconds))} long. Cut it to ${SECONDS} seconds or less.`);
  }
  if (file.size > BYTES) wrong.push(`It is ${size(file.size)}. The most is 8 MB: save it again with a lower quality, or as ${WIDE} × ${HIGH}.`);
  return wrong;
}

// Resolves when the browser has got as far as `event`; fails when it cannot, or after a while.
const until = (v, event, ms = 15e3) => new Promise((done, fail) => {
  const end = f => () => { clearTimeout(timer); v.onerror = v['on' + event] = null; f() }, timer = setTimeout(end(fail), ms);
  v['on' + event] = end(done);
  v.onerror = end(fail);
});
const player = src => Object.assign(document.createElement('video'), {muted: true, playsInline: true, preload: 'auto', src});
const letGo = v => (v.removeAttribute('src'), v.load());

// A picture from a little after the start, where many videos are still black. Smaller and with less quality until it is about 10 KB.
async function still(url, seconds) {
  const v = player(url), canvas = document.createElement('canvas'), c = canvas.getContext('2d');
  try {
    await until(v, 'loadeddata');
    v.currentTime = Math.min(1, seconds / 3);
    await until(v, 'seeked');
    const w = Math.min(v.videoWidth, v.videoHeight * 9 / 16), h = w * 16 / 9;
    const save = (type, q) => new Promise(done => canvas.toBlob(done, type, q));
    c.imageSmoothingQuality = 'high';
    for (const [width, height] of [[180, 320], [135, 240], [90, 160]]) {
      canvas.width = width;
      canvas.height = height;
      c.drawImage(v, (v.videoWidth - w) / 2, (v.videoHeight - h) / 2, w, h, 0, 0, width, height);
      for (let q = 0.8; q > 0.35; q -= 0.1) {
        let blob = await save('image/webp', q);
        if (blob?.type !== 'image/webp') blob = await save('image/jpeg', q); // Safari
        if (blob.size <= (width === 90 ? THUMB : 10e3)) return btoa(String.fromCharCode(...new Uint8Array(await blob.arrayBuffer())));
      }
    }
    throw new Error('too detailed');
  } finally {
    letGo(v);
  }
}

async function choose(file) {
  const mine = pick = {name: file.name, note: 'Checking…', wrong: []}, url = URL.createObjectURL(file);
  drawPick();
  const v = await look(file).catch(() => null), wrong = mistakes(file, v);
  let thumb = '';
  if (!wrong.length) thumb = await still(url, v.seconds).catch(() => (wrong.push(`This browser cannot show it. ${AGAIN}`), ''));
  URL.revokeObjectURL(url);
  if (pick !== mine) return; // another file was chosen meanwhile
  pick = {name: file.name, wrong, thumb, ...v, bytes: file.size, note: (v ? `${long(v.seconds)} · ${v.width} × ${v.height} · ` : '') + size(file.size)};
  drawPick();
  checkLink();
}

function drawPick() {
  if (!$('vi-form')) return;
  const p = pick;
  $('vi-thumb').hidden = !p?.thumb;
  p?.thumb ? $('vi-thumb').src = picture(p.thumb) : $('vi-thumb').removeAttribute('src');
  $('vi-file-name').textContent = p?.name ?? 'No file yet';
  $('vi-file-note').textContent = (p?.note ?? 'MP4, upright, up to 30 seconds and 8 MB').replace(/ (?=[×\dKM])/g, '\u00a0').replace(/·\u00a0/g, '· '); // no break before a unit
  $('vi-choose').textContent = p ? 'Change' : 'Choose';
  $('vi-choose').ariaLabel = p ? 'Change the video' : 'Choose a video';
  $('vi-good').hidden = !p?.thumb;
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
  return items.some(v => !v.gone && v.url === u.href) ? 'This video is on the list already.' : '';
}

// Opens the link as the app will, and compares. The browser can see how long and how large the picture is, but not the bytes.
async function checkLink() {
  const url = $('vi-url').value.trim() && !linkMistake() ? link($('vi-url').value.trim()).href : '';
  if (!url || !pick?.thumb) return drawLink(seen = {url: '', state: ''});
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
  if (left().length >= MOST) return say(`The list is full: ${MOST} is the most. Remove one first.`, 'bad');
  const name = tidy($('vi-name').value), bad = linkMistake();
  if (!pick) $('vi-wrong').replaceChildren(Object.assign(document.createElement('li'), {textContent: 'Choose the file.'}));
  mark('name', name ? '' : 'Write a name.');
  if (bad) mark('url', bad);
  const first = !pick?.thumb ? 'vi-choose' : !name ? 'vi-name' : bad ? 'vi-url' : '';
  if (first) return $(first).focus();
  const file = pick;
  if (!await run('Checking the link…', '', checkLink)) return;
  if (other()) return $('vi-url').focus();
  if (pick !== file || !seen.url) return; // changed while it was looked at
  items.push({id: crypto.randomUUID(), name, url: seen.url, seconds: Math.min(SECONDS, Math.round(file.seconds)), bytes: file.bytes, on: true, thumb: file.thumb});
  empty();
  draw();
  say('Added at the end of the list. Press “Publish changes” to show it in the app.', 'good');
  $('vi-publish').focus();
}

function empty() {
  pick = null;
  seen = {url: '', state: ''};
  $('vi-name').value = $('vi-url').value = '';
  mark('name', '');
  drawPick();
  drawLink();
  count();
}

const count = () => $('vi-count').textContent = `${$('vi-name').value.length} / 40`;

// ---- What app.js calls ----

export const unsaved = () => changed() || !!(ready && $('vi-form') && (pick || $('vi-name').value || $('vi-url').value));

export function start() {
  saved = [];
  items = [];
  ready = false;
  empty();
  $('vi-publish').onclick = publish;
  $('vi-list').onclick = e => {
    const b = e.target.closest('[data-do]');
    if (b && !is.busy) act(b.closest('li').dataset.id, b.dataset.do);
  };
  $('vi-choose').onclick = () => $('vi-file').click();
  $('vi-file').onchange = e => {
    const file = e.target.files[0];
    e.target.value = '';
    if (file) choose(file);
  };
  $('vi-name').oninput = () => (count(), mark('name', ''));
  $('vi-url').oninput = () => (seen = {url: '', state: ''}, drawLink());
  $('vi-url').onchange = () => $('vi-url').value.trim() && linkMistake() ? mark('url', linkMistake()) : checkLink();
  $('vi-form').onsubmit = e => (e.preventDefault(), add());
  $('vi-close').onclick = () => $('vi-play').close();
  $('vi-play').onclose = () => letGo($('vi-video'));
  $('vi-video').onerror = () => {
    if (!$('vi-video').getAttribute('src')) return; // closed
    $('vi-video').hidden = true;
    $('vi-e-play').textContent = 'It does not play from its link. Check the internet, and whether the file is still there. If it is gone, remove the video from the list.';
  };
}

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('vi-body') || $('videos').hidden || !again && changed()) return;
  if (!await run('Loading…', '', load, {retry: true}) || !$('vi-body')) return;
  $('vi-body').hidden = $('vi-publish').hidden = false;
  draw();
}

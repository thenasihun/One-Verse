// The private admin page: the notice on Home and the important update. It writes one document, board/live, which
// lib/data/board.dart reads and firestore.rules checks: change the three together.

const SDK = 'https://www.gstatic.com/firebasejs/13.5.1/firebase-';
const $ = id => document.getElementById(id), $$ = s => [...document.querySelectorAll(s)], F = id => $('f-' + id), val = id => F(id).value;

let auth, db, live, fs, au; // Firebase: the sign-in, the database, board/live, and the two libraries
let surahs = []; // [number, English name, Arabic name, ayahs]
let board = null; // board/live as it was loaded or last written; null when it does not exist
let ready = false, busy = false;

// ---- What an action says ----

const CHANGED = new Error('changed');
const WHY = {
  'permission-denied': 'Not allowed: the database refused it. Is this account still on the list?',
  'resource-exhausted': 'The free daily limit is used up. It starts again at midnight in California.',
  unauthenticated: 'Your sign-in has run out. Sign out, then sign in again.',
  'auth/popup-closed-by-user': 'The sign-in window was closed. Try again.',
  'auth/popup-blocked': 'The browser blocked the sign-in window. Allow pop-ups for this page, then try again.',
  'auth/unauthorized-domain': 'Sign-in is not allowed from this address yet. Add it in Firebase: Authentication, Settings, Authorized domains.',
  'auth/operation-not-allowed': 'Google sign-in is not switched on in Firebase yet.',
  'auth/configuration-not-found': 'Google sign-in is not switched on in Firebase yet.',
  'auth/user-disabled': 'This account is switched off in Firebase.',
  'auth/invalid-api-key': 'Firebase has no web app for this page yet. See docs/admin-panel.md.',
};
// "unknown" is what the database's library makes of a request that got no answer.
const NO_ANSWER = ['unknown', 'unavailable', 'deadline-exceeded', 'auth/network-request-failed'];

function why(e) {
  if (e === CHANGED) return 'This was changed somewhere else since you opened the page, so nothing was saved. Load the latest first. What you typed here goes away.';
  if (!navigator.onLine) return 'No internet. Try again when you are online.';
  if (NO_ANSWER.includes(e.code)) return 'No answer. Check the internet, then try again.';
  return WHY[e.code] ?? `It did not work (${e.code ?? e.message}). Try again.`;
}

function say(text = '', kind = '', reload = '') {
  for (const e of $$('.say')) e.textContent = text, e.className = 'say ' + kind;
  for (const b of $$('[data-reload]')) b.textContent = reload, b.hidden = !reload;
}

// One action at a time: says that it is running, then that it worked or why it did not.
async function run(doing, done, work) {
  if (busy) return false;
  busy = true;
  $('app').classList.add('busy');
  say(doing);
  let error;
  try {
    await work();
  } catch (e) {
    error = e;
  }
  busy = false;
  $('app').classList.remove('busy');
  if (error) say(why(error), 'bad', error === CHANGED ? 'Load the latest' : ready ? '' : 'Try again');
  else say(done, 'good');
  return !error;
}

// Asks before something that cannot be taken back.
function ask(title, text, yes) {
  $('ask-title').textContent = title;
  $('ask-text').textContent = text;
  $('ask-yes').textContent = yes;
  $('ask').returnValue = '';
  $('ask').showModal();
  return new Promise(done => $('ask').addEventListener('close', () => done($('ask').returnValue === 'yes'), {once: true}));
}

// ---- The database ----

const text = v => JSON.stringify(v, (_, x) => x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x);

// Writes only if [part] of the board is still what this page loaded: two windows never overwrite each other unseen.
const change = (part, write) => fs.runTransaction(db, async t => {
  const now = (await t.get(live)).data() ?? null;
  if (text(part(now)) !== text(part(board))) throw CHANGED;
  write(t, now);
}, {maxAttempts: 1}).catch(e => {
  throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
});
const noticePart = b => [b?.notice, b?.every], importantPart = b => b?.importantBelow ?? '';

async function load() {
  const ok = await run('Loading…', '', async () => {
    board = (await fs.getDoc(live)).data() ?? null;
    ready = true;
  });
  if (ok) fill();
  $('n-body').hidden = $('u-form').hidden = $('publish').hidden = !ready;
}

// ---- Notice board: the form ----

const words = {en: {}, ur: {}}; // `button` is '' while it is the page's own suggestion
let lang = 'en', clean = '', picture = null; // {id, name, note, url, type, data, isNew}
const touched = new Set(); // fields that may show their mistake

const VERSION = /^\d{1,4}\.\d{1,4}\.\d{1,4}$/;
const ASK_VERSION = 'Write the version as three numbers, like 2.4.0.';
const EVERY = {15: 'Every 15 minutes at most', 60: 'Every hour at most', 360: 'Every 6 hours at most', 1440: 'Once a day at most'};
const FIELDS = ['kind', 'surah', 'ayah', 'screen', 'url', 'from', 'until', 'who', 'below', 'every', 'closable', 'again'];

const tidy = s => (s ?? '').replace(/\s+/g, ' ').trim();
const toField = ms => new Date(ms - new Date(ms).getTimezoneOffset() * 60e3).toISOString().slice(0, 16);
const when = ms => {
  const d = new Date(ms), year = d.getFullYear() === new Date().getFullYear() ? {} : {year: 'numeric'};
  return d.toLocaleDateString('en-GB', {day: 'numeric', month: 'long', ...year}) + ', ' + d.toLocaleTimeString('en-GB', {hour: 'numeric', minute: '2-digit', hourCycle: 'h12'});
};
const link = s => {
  try {
    const u = new URL(s);
    return /^https:\/\//i.test(s) && /[^.]\.[^.]/.test(u.hostname) && u.href.length <= 500 ? u : null;
  } catch {
    return null;
  }
};

// The text on the button that fits what it opens, until somebody types their own.
function fitting(l) {
  const kind = val('kind'), screen = val('screen');
  if (kind === 'none') return '';
  if (l === 'en') return {surah: 'Open the surah', web: 'Read more'}[kind] ?? 'Open ' + F('screen').selectedOptions[0].text;
  return {surah: 'سورت کھولیں', web: 'مزید پڑھیں'}[kind] ?? (screen === 'library' ? 'لائبریری کھولیں' : 'ایپ میں کھولیں');
}

// The form as board/live holds it, and `wrong`: for each field with a mistake, what to do.
function read() {
  const wrong = {}, kind = val('kind'), opens = {kind}, below = val('who') === 'older' ? val('below').trim() : '';
  const inLang = l => ({title: tidy(words[l].title), subtitle: tidy(words[l].subtitle), button: kind === 'none' ? '' : tidy(words[l].button) || fitting(l)});
  const en = inLang('en'), ur = inLang('ur');
  if (!en.title) wrong['en.title'] = 'Write a title.';
  if (!ur.title && (ur.subtitle || ur.button !== fitting('ur'))) wrong['ur.title'] = 'Write the Urdu title too, or empty the other Urdu fields.';

  if (kind === 'screen') opens.screen = val('screen');
  if (kind === 'surah') {
    const [number, name, , ayahs] = surahs[F('surah').selectedIndex], ayah = Number(val('ayah'));
    Object.assign(opens, {surah: number, ayah});
    if (!Number.isInteger(ayah) || ayah < 1 || ayah > ayahs) wrong.ayah = `${name} has ayahs 1 to ${ayahs}.`;
  }
  if (kind === 'web') {
    opens.url = link(val('url').trim())?.href ?? '';
    if (!opens.url) wrong.url = 'Write the whole link, starting with https://';
  }

  const from = new Date(val('from')).getTime(), until = new Date(val('until')).getTime(), last = Date.UTC(2099, 11, 31);
  if (!(from > 0 && from < last)) wrong.from = 'Choose the day and time it starts.';
  if (!(until > 0 && until < last)) wrong.until = 'Choose the day and time it goes away.';
  else if (until <= Date.now()) wrong.until = 'This is in the past. Choose a later time.';
  else if (until <= from) wrong.until = 'Choose a time after “From”.';
  if (val('who') === 'older' && !VERSION.test(below)) wrong.below = ASK_VERSION;

  const notice = {on: true, en, ur: ur.title ? ur : {}, picture: picture?.id ?? '', opens, from, until, below, closable: F('closable').checked};
  return {notice, every: Number(val('every')), wrong, said: {en, ur}};
}

const typed = () => text([words, picture?.id, FIELDS.map(k => F(k).type === 'checkbox' ? F(k).checked : val(k))]);
const importantTyped = () => isOn() !== !!importantPart(board) || (isOn() && val('important').trim() !== importantPart(board));
const unsaved = () => ready && (typed() !== clean || importantTyped());

// Puts what was loaded in both forms.
function fill() {
  const n = board?.notice, now = Date.now(), every = board?.every ?? 15, to = n?.opens ?? {}, set = (k, v) => F(k).value = v;
  set('kind', to.kind ?? 'screen');
  set('screen', to.screen ?? 'surahs');
  set('surah', to.surah ?? 1);
  set('ayah', to.ayah ?? 1);
  set('url', to.url ?? '');
  set('from', toField(n?.from ?? now));
  set('until', toField(n?.until ?? new Date(now + 7 * 864e5).setHours(23, 59, 0, 0)));
  set('who', n?.below ? 'older' : 'all');
  set('below', n?.below ?? '');
  F('closable').checked = n?.closable ?? true;
  F('again').checked = false;
  F('every').replaceChildren(...Object.entries({[every]: `Every ${every} minutes at most`, ...EVERY}).map(([k, v]) => new Option(v, k)));
  set('every', every);
  for (const l of ['en', 'ur']) {
    const w = n?.[l] ?? {};
    words[l] = {title: w.title ?? '', subtitle: w.subtitle ?? '', button: w.button === fitting(l) ? '' : w.button ?? ''};
  }
  setPicture(n?.picture ? {id: n.picture, name: 'The picture of this notice', note: 'Loading…'} : null);
  if (picture) showPicture(picture);
  touched.clear();
  clean = typed();
  set('important', importantPart(board));
  setImportantSwitch(!!importantPart(board));
  setLang('en');
}

function setLang(l) {
  lang = l;
  const ur = l === 'ur';
  for (const b of $$('[data-lang]')) b.setAttribute('aria-pressed', b.dataset.lang === l);
  for (const k of ['title', 'subtitle', 'button']) {
    const f = F(k);
    f.value = words[l][k];
    f.dir = ur ? 'rtl' : 'ltr';
    f.lang = l;
    f.classList.toggle('ur-in', ur);
  }
  draw();
}

// Everything that follows from the fields: which of them are there, their mistakes, the counters and the preview.
function draw() {
  if (!ready) return;
  const kind = val('kind'), {notice: n, wrong, said} = read(), [number, name, arabic, ayahs] = surahs[F('surah').selectedIndex];
  for (const e of $$('[data-for]')) e.hidden = !e.dataset.for.split(' ').includes(kind);
  $$('[data-who]')[0].hidden = val('who') !== 'older';
  // Not while somebody is typing in it: an emptied field would fill itself.
  if (document.activeElement !== F('button')) F('button').value = words[lang].button || fitting(lang);
  $('no-urdu').hidden = lang !== 'ur' || !!n.ur.title;
  $('c-title').textContent = `${val('title').length} / 40`;
  $('c-subtitle').textContent = `${val('subtitle').length} / 120`;
  $('c-ayah').textContent = `1 to ${ayahs}`;
  F('ayah').max = ayahs;
  for (const k of ['title', 'ayah', 'url', 'from', 'until', 'below']) {
    const mistake = touched.has(k) && wrong[k === 'title' ? `${lang}.title` : k] || '';
    $('e-' + k).textContent = mistake;
    F(k).classList.toggle('bad', !!mistake);
    F(k).setAttribute('aria-invalid', !!mistake);
  }

  // The card: without Urdu everyone gets the English.
  const l = lang === 'ur' && (said.ur.title || said.ur.subtitle) ? 'ur' : 'en', t = said[l];
  $('card').className = `notice ${l}${picture ? '' : ' nopic'}${n.closable ? ' can-close' : ''}`;
  $('card').lang = l;
  $('card').dir = l === 'ur' ? 'rtl' : 'ltr';
  $('v-pic').hidden = !picture;
  $('v-x').hidden = !n.closable;
  $('v-title').textContent = t.title || (l === 'ur' ? 'عنوان' : 'Title');
  $('v-title').classList.toggle('empty', !t.title);
  $('v-subtitle').textContent = t.subtitle;
  $('v-subtitle').hidden = !t.subtitle;
  $('v-button').textContent = t.button;
  $('v-button').hidden = $('dest').hidden = kind === 'none';

  const url = link(val('url').trim()), screen = F('screen').selectedOptions[0];
  const [icon, title, about] = {
    surah: ['', name, wrong.ayah ? 'Choose the ayah' : `Ayah ${n.opens.ayah} of ${ayahs}`],
    screen: [screen.value, screen.text, 'In the app'],
    web: ['web', url?.hostname ?? 'A web page', url ? 'In the browser' : 'Write the link'],
    none: ['', '', ''],
  }[kind];
  $('d-svg').toggleAttribute('hidden', !icon);
  $('d-icon').setAttribute('href', '#i-' + icon);
  $('d-number').textContent = icon ? '' : number;
  $('d-title').textContent = title;
  $('d-text').textContent = about;
  $('d-arabic').textContent = kind === 'surah' ? arabic : '';
  drawState();
}

const stateNow = () => {
  const n = board?.notice, now = Date.now();
  return !n ? 'none' : !n.on ? 'off' : n.until <= now ? 'over' : n.from > now ? 'soon' : 'on';
};

const setState = (id, color, pill, about) => {
  const p = $(id), [a, b] = p.children;
  p.hidden = false;
  a.className = 'pill ' + color;
  a.textContent = pill;
  b.textContent = about;
};

// Also runs with the clock: a notice starts and ends while the page is open.
function drawState() {
  const n = board?.notice, s = stateNow(), shown = s === 'on' || s === 'soon', older = n?.below ? `, for versions older than ${n.below}` : '';
  setState('n-state', ...{
    none: ['', 'Nothing yet', 'Write the first notice, then press Publish'],
    off: ['', 'Off', 'Nobody sees it. The text is kept here'],
    over: ['', 'Over', `It went away by itself on ${when(n?.until)}`],
    soon: ['wait', `Starts on ${when(n?.from)}`, `Goes away by itself on ${when(n?.until)}${older}`],
    on: ['ok', 'On now', `Goes away by itself on ${when(n?.until)}${older}`],
  }[s]);
  $('take-down').hidden = !shown;
  $('publish').textContent = shown ? 'Publish changes' : 'Publish';
  $('again').hidden = s !== 'on';
  const important = importantPart(board);
  setState('u-state', ...important
    ? ['wait', 'Important update on', `Versions older than ${important} see Google Play's full screen`]
    : ['ok', 'Reminder on', 'Google Play tells the app when a new version is out. Nothing to enter here']);
}

// ---- Notice board: the picture ----

function setPicture(p) {
  if (picture?.url) URL.revokeObjectURL(picture.url);
  picture = p;
  drawPicture();
}

function drawPicture() {
  const p = picture;
  for (const id of ['p-thumb', 'v-img']) {
    $(id).hidden = !p?.url;
    p?.url ? $(id).src = p.url : $(id).removeAttribute('src');
  }
  $('p-name').textContent = p?.name ?? 'No picture';
  $('p-note').textContent = p?.note ?? 'The page cuts it to a wide strip and makes it small';
  $('p-button').textContent = p ? 'Remove' : 'Choose a picture';
}

// The picture that is already in the database.
async function showPicture(p) {
  let d;
  try {
    d = (await fs.getDoc(fs.doc(db, 'pictures', p.id))).data();
  } catch {
    p.note = 'It could not be shown here. It stays on the notice';
  }
  if (picture !== p) return; // removed or replaced meanwhile
  if (d) {
    const data = d.data.toUint8Array();
    p.url = URL.createObjectURL(new Blob([data], {type: d.type}));
    p.note = size(data.length);
  } else if (p.note === 'Loading…') {
    p.note = 'It is no longer there. Remove it, or choose another';
  }
  drawPicture();
}

const size = n => n < 1e6 ? `${Math.max(1, Math.round(n / 1e3))} KB` : `${(n / 1e6).toFixed(1)} MB`;

// Cut to 10:3 in the middle, then saved with less and less quality until it is small enough for one document.
async function shrink(file) {
  const img = await createImageBitmap(file), canvas = document.createElement('canvas'), c = canvas.getContext('2d');
  const w = Math.min(img.width, img.height * 10 / 3), h = w * 0.3;
  canvas.width = 960;
  canvas.height = 288;
  c.fillStyle = '#0D1915'; // the app's card, behind a see-through picture
  c.fillRect(0, 0, 960, 288);
  c.imageSmoothingQuality = 'high';
  c.drawImage(img, (img.width - w) / 2, (img.height - h) / 2, w, h, 0, 0, 960, 288);
  const save = (type, q) => new Promise(done => canvas.toBlob(done, type, q));
  for (let q = 0.86; q > 0; q -= 0.08) {
    let blob = await save('image/webp', q);
    if (blob?.type !== 'image/webp') blob = await save('image/jpeg', q); // Safari
    if (blob.size <= 95e3) return blob;
  }
  throw new Error('too detailed');
}

$('p-button').onclick = () => {
  $('e-picture').textContent = '';
  if (!picture) return $('p-file').click();
  setPicture(null);
  draw();
};

$('p-file').onchange = async e => {
  const file = e.target.files[0];
  e.target.value = '';
  if (!file) return;
  $('e-picture').textContent = '';
  $('p-note').textContent = 'Making it smaller…';
  try {
    const blob = await shrink(file), data = new Uint8Array(await blob.arrayBuffer());
    const note = `Made ${blob.size < file.size ? 'smaller' : 'ready'} by the page: ${size(file.size)} to ${size(blob.size)}`;
    setPicture({id: crypto.randomUUID(), name: file.name, note, url: URL.createObjectURL(blob), type: blob.type, data, isNew: true});
  } catch {
    drawPicture();
    $('e-picture').textContent = 'This file cannot be used. Choose another picture, as JPG, PNG or WebP.';
  }
  draw();
};

// ---- Notice board: publish and take down ----

function publish() {
  if (busy) return;
  const {notice, every, wrong} = read(), first = Object.keys(wrong)[0], state = stateNow(), shown = state === 'on' || state === 'soon';
  if (first) {
    for (const k of ['title', 'ayah', 'url', 'from', 'until', 'below']) touched.add(k);
    if (first.endsWith('.title')) setLang(first.slice(0, 2));
    else draw();
    F(first.split('.').pop()).focus();
    return say(`Not published yet. ${wrong[first]}`, 'bad');
  }
  if (shown && typed() === clean) return say('Nothing has changed.');

  // A phone remembers the id of a notice that was closed there: the same id stays closed.
  notice.id = shown && !(state === 'on' && F('again').checked) ? board.notice.id : crypto.randomUUID();
  const sent = picture, done = notice.from > Date.now() ? `Published. It starts by itself on ${when(notice.from)}.` : 'Published. People see it the next time they open the app.';
  let next, before;
  run('Publishing…', done, async () => {
    before = typed();
    // The picture, the notice and the end of the old picture are one step: all of it happens, or nothing.
    await change(noticePart, (t, now) => {
      next = {every, importantBelow: importantPart(now), notice};
      if (sent?.isNew) t.set(fs.doc(db, 'pictures', sent.id), {type: sent.type, data: fs.Bytes.fromUint8Array(sent.data)});
      t.set(live, next);
      const old = now?.notice?.picture;
      if (old && old !== notice.picture) t.delete(fs.doc(db, 'pictures', old));
    });
    // The other page compares with its own part, so what it loaded stays.
    board = {...next, importantBelow: importantPart(board)};
    if (sent) sent.isNew = false;
    if (typed() === before) {
      F('again').checked = false;
      touched.clear();
      clean = typed();
    }
    draw();
  });
}

async function takeDown() {
  const ok = await run('Taking it down…', 'Taken down. It goes from each phone the next time the app is opened. The text is kept here.', async () => {
    await change(noticePart, t => t.update(live, {'notice.on': false}));
    board.notice.on = false;
    draw();
  });
  if (ok) $('publish').focus(); // its own button is gone
}

$('n-form').onsubmit = e => (e.preventDefault(), publish());
$('take-down').onclick = takeDown;
$('n-form').oninput = e => {
  const k = e.target.id.slice(2);
  if (e.target === $('p-file')) return;
  if (k === 'title' || k === 'subtitle') words[lang][k] = e.target.value;
  if (k === 'button') words[lang].button = e.target.value === fitting(lang) ? '' : e.target.value;
  if (k === 'surah') F('ayah').value = 1;
  if (!busy && $$('[data-reload]')[0].hidden) say(); // what was said is about the text before
  draw();
};
$('n-form').addEventListener('change', e => {
  if (e.target === $('p-file')) return;
  touched.add(e.target.id.slice(2));
  if (e.target === F('from')) touched.add('until');
  draw();
});
$('n-form').addEventListener('focusout', () => setTimeout(draw));
for (const b of $$('[data-lang]')) b.onclick = () => setLang(b.dataset.lang);

// ---- App update ----

const isOn = () => $('u-switch').getAttribute('aria-checked') === 'true';

function setImportantSwitch(on) {
  $('u-switch').setAttribute('aria-checked', on);
  $('u-row').classList.toggle('dim', !on);
  F('important').disabled = !on;
  importantMistake('');
  drawSave();
}

function importantMistake(mistake) {
  $('e-important').textContent = mistake;
  F('important').classList.toggle('bad', !!mistake);
  F('important').setAttribute('aria-invalid', !!mistake);
}

function drawSave() {
  $('u-save').hidden = !isOn() || !importantTyped();
  $('u-save').textContent = importantPart(board) ? 'Save' : 'Turn on';
}

const setImportant = (below, doing, done) => run(doing, done, async () => {
  await change(importantPart, (t, now) => now ? t.update(live, {importantBelow: below}) : t.set(live, {every: 15, importantBelow: below}));
  board = {every: 15, ...board, importantBelow: below};
  drawState();
});

$('u-switch').onclick = async () => {
  if (busy) return;
  setImportantSwitch(!isOn());
  if (isOn()) {
    F('important').focus();
    if (!importantPart(board)) say('Not on yet. Write the version, then press Turn on.');
  } else if (importantPart(board)) {
    const ok = await setImportant('', 'Turning it off…', 'Turned off. Everyone gets the card again.');
    if (!ok) setImportantSwitch(true);
  } else {
    say();
  }
};
F('important').oninput = () => (importantMistake(''), drawSave());
$('u-form').onsubmit = async e => {
  e.preventDefault();
  if (busy || !isOn() || !importantTyped()) return;
  const below = val('important').trim();
  if (!VERSION.test(below)) return importantMistake(ASK_VERSION), F('important').focus();
  const sure = await ask('Show the full-screen update?', `Everyone with a version older than ${below} gets Google Play's full screen the next time they open the app. Only for a serious bug.`, 'Turn on');
  if (sure && await setImportant(below, 'Turning it on…', `Turned on for versions older than ${below}.`)) {
    drawSave();
    $('u-switch').focus();
  }
};

// ---- Pages, and who is signed in ----

function show(focus) {
  const page = location.pathname === '/update' ? 'update' : 'notice';
  for (const id of ['notice', 'update']) $(id).hidden = id !== page;
  for (const a of $$('nav a')) a.pathname === '/' + page ? a.setAttribute('aria-current', 'page') : a.removeAttribute('aria-current');
  const title = $(page).querySelector('h1');
  document.title = `${title.textContent} · One Verse admin`;
  if (focus) title.focus();
}
for (const a of $$('nav a')) a.onclick = e => {
  if (e.metaKey || e.ctrlKey || e.shiftKey) return;
  e.preventDefault();
  history.pushState(null, '', a.href);
  if (ready && !busy) say();
  show(true);
};
addEventListener('popstate', () => show(true));
addEventListener('beforeunload', e => unsaved() && e.preventDefault());
for (const b of $$('[data-reload]')) b.onclick = load;
setInterval(() => ready && drawState(), 20e3);

// The list is checked here so the page can say it; what counts is the same check in firestore.rules.
async function enter(user) {
  ready = false;
  $('app').hidden = true;
  $('login').hidden = false;
  let listed = false;
  $('not-listed').hidden = true;
  $('sign-in').hidden = false;
  $('sign-in').querySelector('button').hidden = !!user;
  document.title = 'One Verse admin';
  say(user ? 'Checking the list…' : '');
  if (!user) return;
  try {
    listed = (await fs.getDoc(fs.doc(db, 'admins', user.email.toLowerCase()))).exists();
  } catch (e) {
    if (e.code !== 'permission-denied') {
      $('sign-in').querySelector('button').hidden = false;
      return say(why(e), 'bad');
    }
  }
  if (auth.currentUser !== user) return;
  say();
  if (!listed) {
    $('not-listed-email').textContent = user.email;
    $('sign-in').hidden = true;
    $('not-listed').hidden = false;
    return $('not-listed').querySelector('h1').focus();
  }
  $('email').textContent = user.email;
  $('login').hidden = true;
  $('app').hidden = false;
  show(true);
  load();
}

for (const b of $$('[data-sign-in]')) b.onclick = async () => {
  const google = new au.GoogleAuthProvider(), before = auth.currentUser?.uid;
  google.setCustomParameters({prompt: 'select_account'});
  say('Waiting for Google…');
  try {
    const {user} = await au.signInWithPopup(auth, google);
    if (user.uid === before) enter(user); // the same account again: Firebase does not tell that
  } catch (e) {
    if (e.code !== 'auth/cancelled-popup-request') say(why(e), 'bad');
  }
};
$('sign-out').onclick = async () => {
  if (busy || unsaved() && !await ask('Sign out?', 'What you changed is not published and goes away.', 'Sign out')) return;
  ready = false;
  au.signOut(auth);
};

try {
  // On this computer everything is the emulators' (firebase.json); a "demo-" project cannot reach a real one.
  const local = ['localhost', '127.0.0.1'].includes(location.hostname);
  const [app, a, f, config, list] = await Promise.all([import(SDK + 'app.js'), import(SDK + 'auth.js'), import(SDK + 'firestore-lite.js'),
    local ? {projectId: 'demo-oneverse', apiKey: 'demo', authDomain: '127.0.0.1'} : fetch('/__/firebase/init.json').then(r => r.json()),
    fetch('/gen/surahs.json').then(r => r.json())]);
  au = a;
  fs = f;
  surahs = list;
  F('surah').replaceChildren(...surahs.map(([n, name]) => new Option(`${n}. ${name}`, n)));
  $('zone').textContent = ` (${Intl.DateTimeFormat().resolvedOptions().timeZone})`;
  const one = app.initializeApp(config);
  auth = au.getAuth(one);
  db = fs.getFirestore(one);
  live = fs.doc(db, 'board', 'live');
  if (local) {
    au.connectAuthEmulator(auth, 'http://127.0.0.1:9199', {disableWarnings: true});
    fs.connectFirestoreEmulator(db, '127.0.0.1', 8185);
  }
  au.onAuthStateChanged(auth, enter);
} catch (e) {
  say(WHY[e.code] ?? 'The page could not load. Check the internet, then reload it.', 'bad');
}

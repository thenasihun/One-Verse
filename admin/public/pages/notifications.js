// Notifications to people's phones, sent by Google (Firebase Cloud Messaging). lib/state/news.dart receives them: the
// topics, the channel and the fields of `data` have to be the same there.

import {$, WHY, ask, connectGoogle, connected, fire, google, is, link, run, say, setState, text, tidy, when, why} from '../common.js';

const SCOPE = 'firebase.messaging', WEEK = 7 * 864e5;
// Every phone follows `all` and the one of its language: Google knows no "everyone but".
const TOPIC = {all: 'news', en: 'news_en', ur: 'news_ur'}, NAME = {en: 'English', ur: 'Urdu'};
const CODE = /^[\w:-]{100,400}$/;

Object.assign(WHY, {
  'pu/old-code': 'This phone’s code is out of date. Copy it again on the phone, then add the phone again under the same name.',
  'pu/wrong-code': 'Google does not know this phone’s code. Copy it again on the phone, then add the phone again under the same name.',
  'pu/denied': 'Google does not let this account send. It needs the role Firebase Cloud Messaging API Admin in the Google Cloud console.',
  'pu/unsure': 'No answer from Google, so it may or may not have gone out. You can send it again: a phone that has it already shows it only once.',
});

export const html = `<div class="ph"><div><h1 tabindex="-1">Send a notification</h1><p id="pu-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="pu-connect" hidden>Connect</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div class="two" id="pu-body" hidden>
<div class="pu-col">
<form id="pu-form" novalidate autocomplete="off">
<div class="seg" role="group" aria-label="Language of the text"><button type="button" data-pu-lang="en" aria-pressed="true">English</button><button type="button" data-pu-lang="ur" aria-pressed="false" aria-label="Urdu"></button></div>
<p class="hint" id="pu-no-urdu" hidden><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span>No Urdu yet, so everyone gets the English. Write a title here to send Urdu to people who read an Urdu translation.</span></p>
<div><label class="f">Title<span class="cnt" id="pu-c-title"></span><input id="pu-title" maxlength="50" aria-describedby="pu-e-title"></label><p class="err" id="pu-e-title"></p></div>
<label class="f">Text<span class="cnt" id="pu-c-text"></span><textarea id="pu-text" maxlength="150" rows="3"></textarea></label>
<div class="link">
<label class="f half">A tap opens<select id="pu-kind"><option value="screen">A screen of the app</option><option value="surah">A surah and ayah</option><option value="web">A web link</option><option value="none">Just the app</option></select></label>
<div class="g3" data-pu-for="surah"><label class="f">Surah<select id="pu-surah"></select></label><label class="f">Ayah<span class="cnt" id="pu-c-ayah"></span><input id="pu-ayah" type="number" inputmode="numeric" min="1" aria-describedby="pu-e-ayah"></label></div>
<p class="err" id="pu-e-ayah"></p>
<label class="f" data-pu-for="screen">Screen<select id="pu-screen"><option value="surahs">Surahs</option><option value="progress">Progress</option><option value="library">Library</option><option value="playlists">Playlists</option><option value="bookmarks">Bookmarks</option></select></label>
<label class="f" data-pu-for="web">Link<input id="pu-url" type="url" inputmode="url" maxlength="500" placeholder="https://" aria-describedby="pu-e-url"></label>
<p class="err" id="pu-e-url"></p>
</div>
<div><label class="f">Link to a picture, optional<input id="pu-image" type="url" inputmode="url" maxlength="500" placeholder="https://" aria-describedby="pu-e-image pu-n-image"></label><p class="err" id="pu-e-image"></p><p class="pu-note" id="pu-n-image"></p></div>
<ol class="steps">
<li id="pu-one"><span class="no" aria-hidden="true">1</span><div><b></b><small></small><select id="pu-phone" aria-label="Which phone"></select></div><button type="button" class="btn line sm" id="pu-try"></button></li>
<li id="pu-two"><span class="no" aria-hidden="true">2</span><div><b>Send to everyone</b><small></small></div><button type="button" class="btn gold2 sm" id="pu-send"><svg class="i s18" aria-hidden="true"><use href="#i-send"/></svg><span></span></button></li>
</ol>
<p class="hint"><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span id="pu-week"></span></p>
<p class="hint"><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span>No version of the app in Google Play receives notifications yet. Until there is one, only your own test phones get them.</span></p>
</form>
<div class="pu-part"><h2>My phones</h2><ul id="pu-phones"></ul>
<button type="button" class="btn line sm" id="pu-add"><svg class="i s18" aria-hidden="true"><use href="#i-add"/></svg>Add a phone</button>
<form id="pu-new" novalidate autocomplete="off" hidden>
<p class="hint"><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span>On the phone, open One Verse, then Settings, then About and credits. Press and hold the version until a window opens, then press Copy.</span></p>
<div><label class="f">Name<input id="pu-name" maxlength="40" aria-describedby="pu-e-name"></label><p class="err" id="pu-e-name"></p></div>
<div><label class="f">Code<textarea id="pu-code" rows="3" maxlength="500" spellcheck="false" aria-describedby="pu-e-code"></textarea></label><p class="err" id="pu-e-code"></p></div>
<div class="pu-acts"><button type="submit" class="btn gold2 sm">Add</button><button type="button" class="btn line sm" id="pu-cancel">Cancel</button></div>
</form></div>
<div class="pu-part"><h2>Sent to everyone</h2><ul id="pu-past"></ul></div>
</div>
<div class="pv"><small>Preview on the phone</small><div class="tile shade">
<div class="ntf"><div class="nh"><img class="logo" src="/gen/logo.png" alt=""><span>One Verse</span><span>· now</span><svg class="i s18" aria-hidden="true"><use href="#i-up"/></svg></div>
<div id="pu-card"><b id="pu-v-title"></b><p id="pu-v-text"></p></div><img id="pu-v-img" alt="" hidden></div>
<div class="dest"><small>A tap opens</small><div class="drow"><span class="dn"><svg class="i s22" aria-hidden="true" id="pu-d-svg"><use id="pu-d-icon"/></svg><span id="pu-d-number"></span></span><div><b id="pu-d-title"></b><span id="pu-d-text"></span></div><span class="kufi" lang="ar" dir="rtl" id="pu-d-arabic"></span></div></div>
</div></div>
</div>`;

const P = id => $('pu-' + id), val = id => P(id).value, all = s => [...$('notifications').querySelectorAll(s)];

let words, lang, touched;
let shot; // the picture: {url, state: '', 'wait', 'ok' or 'bad', width, height, done}
let phones, past; // null until they are loaded; `past`: what went to everyone, the newest first
let tried; // the last one sent to a phone: {what, at, name}
let draft; // what goes to everyone: {key, id, out: the languages that went out, at, noted}
let clock;

export function start() {
  phones = past = null;
  P('surah').replaceChildren(...fire.surahs.map(([n, name]) => new Option(`${n}. ${name}`, n)));
  all('[data-pu-lang=ur]')[0].append(document.querySelector('#n-form [data-lang=ur] svg').cloneNode(true));
  empty();

  P('form').onsubmit = e => e.preventDefault(); // Enter sends nothing
  P('form').oninput = e => {
    const k = e.target.id.slice(3);
    if (k === 'phone') return;
    if (k === 'title' || k === 'text') words[lang][k] = e.target.value;
    if (k === 'surah') P('ayah').value = 1;
    if (!is.busy && all('[data-reload]')[0].hidden) say(); // what was said is about the text before
    draw();
  };
  P('form').addEventListener('change', e => {
    touched.add(e.target.id.slice(3));
    if (e.target === P('image')) look();
    draw();
  });
  for (const b of all('[data-pu-lang]')) b.onclick = () => setLang(b.dataset.puLang);
  P('connect').onclick = async () => {
    if (await run('Waiting for Google…', 'Connected. You can send now.', () => connectGoogle(SCOPE))) $('notifications').querySelector('h1').focus();
    drawState();
  };
  P('try').onclick = () => phones.length ? toPhone() : openNew(true);
  P('send').onclick = toEveryone;
  P('add').onclick = () => openNew(true);
  P('cancel').onclick = () => openNew(false);
  P('new').onsubmit = e => (e.preventDefault(), addPhone());
  P('new').oninput = e => mistake(e.target.id.slice(3), '');
  clearInterval(clock);
  clock = setInterval(() => P('state') && drawState(), 20e3); // Google's permission runs out while the page is open
}

export async function open() {
  if (is.busy) return void setTimeout(() => $('notifications').hidden || open(), 300); // something of the page before
  await run('Loading…', '', () => Promise.all([loadPhones(), loadPast()]), {retry: true});
  if (!P('body')) return; // signed out meanwhile
  P('body').hidden = !phones || !past;
  drawState();
  if (phones && past) draw();
}

export const unsaved = () => !!words && ['en', 'ur'].some(l => tidy(words[l].title + words[l].text));

// ---- The database ----

const docs = async q => (await fire.fs.getDocs(q)).docs.map(d => ({...d.data(), id: d.id}));

async function loadPhones() {
  phones = (await docs(fire.fs.collection(fire.db, 'phones'))).sort((a, b) => a.name.localeCompare(b.name));
}

// Two a week at most, so all of them are few. Asking for them in order would need an index.
async function loadPast() {
  const {query, collection, where} = fire.fs;
  past = (await docs(query(collection(fire.db, 'sent'), where('to', '==', 'all')))).map(d => ({...d, at: d.at.toMillis()})).sort((a, b) => b.at - a.at);
}

const note = (id, to, {en}) => fire.fs.setDoc(fire.fs.doc(fire.db, 'sent', id),
  {at: fire.fs.serverTimestamp(), title: en.title, text: en.text, to, by: fire.auth.currentUser.email.toLowerCase()});

// ---- The form ----

function empty() {
  words = {en: {title: '', text: ''}, ur: {title: '', text: ''}};
  touched = new Set();
  draft = {key: '', id: '', out: []};
  tried = null;
  P('kind').value = 'screen';
  P('screen').value = 'surahs';
  P('surah').value = P('ayah').value = 1;
  P('url').value = P('image').value = '';
  shot = {url: '', state: ''};
  setLang('en');
}

function setLang(l) {
  lang = l;
  for (const b of all('[data-pu-lang]')) b.setAttribute('aria-pressed', b.dataset.puLang === l);
  for (const k of ['title', 'text']) {
    const f = P(k);
    f.value = words[l][k];
    f.dir = l === 'ur' ? 'rtl' : 'ltr';
    f.lang = l;
    f.classList.toggle('ur-in', l === 'ur');
  }
  draw();
}

// The notification as it is sent, and `wrong`: for each field with a mistake, what to do. The same checks as the notice's.
function read() {
  const wrong = {}, kind = val('kind'), opens = {kind}, words1 = l => ({title: tidy(words[l].title), text: tidy(words[l].text)});
  const en = words1('en'), ur = words1('ur');
  if (!en.title) wrong['en.title'] = 'Write a title.';
  if (!ur.title && ur.text) wrong['ur.title'] = 'Write the Urdu title too, or empty the Urdu text.';
  // Google carries only text, so numbers go as text.
  if (kind === 'screen') opens.screen = val('screen');
  if (kind === 'surah') {
    const [number, name, , ayahs] = fire.surahs[P('surah').selectedIndex], ayah = Number(val('ayah'));
    Object.assign(opens, {surah: String(number), ayah: String(ayah)});
    if (!Number.isInteger(ayah) || ayah < 1 || ayah > ayahs) wrong.ayah = `${name} has ayahs 1 to ${ayahs}.`;
  }
  if (kind === 'web') {
    opens.url = link(val('url').trim())?.href ?? '';
    if (!opens.url) wrong.url = 'Write the whole link, starting with https://';
  }
  const image = link(val('image').trim());
  if (val('image').trim() && !image) wrong.image = 'Write the whole link, starting with https://';
  else if (/\.(webp|gif|svg|avif|heic)$/i.test(image?.pathname)) wrong.image = 'Use a JPG or a PNG. Not every phone shows other kinds.';
  else if (image && shot.state === 'bad') wrong.image = 'This picture does not load. The link has to lead to the picture itself, and to be open to everyone.';
  return {en, ur: ur.title ? ur : null, said: {en, ur}, opens, image: image?.href ?? '', wrong};
}

const langsOf = n => n.ur ? ['en', 'ur'] : ['en'];
const contentOf = ({en, ur, opens, image}) => text([en, ur, opens, image]);

// Loads the picture as a phone does, without saying where it is asked from.
function look() {
  const url = link(val('image').trim())?.href ?? '';
  if (url === shot.url && shot.state !== 'bad') return;
  const mine = shot = {url, state: url && 'wait'}, img = new Image();
  if (!url) return;
  mine.done = new Promise(done => {
    img.onload = () => done(Object.assign(mine, {state: 'ok', width: img.naturalWidth, height: img.naturalHeight}));
    img.onerror = () => done(mine.state = 'bad');
    setTimeout(() => mine.state === 'wait' && img.onerror(), 20e3);
  }).then(() => mine === shot && P('body') && draw());
  img.referrerPolicy = 'no-referrer';
  img.src = url;
}

function mistake(k, what) {
  P('e-' + k).textContent = what;
  P(k).classList.toggle('bad', !!what);
  P(k).setAttribute('aria-invalid', !!what);
}

// Everything that follows from the fields: which of them are there, their mistakes, the counters, the preview and the steps.
function draw() {
  const n = read(), kind = val('kind'), [number, name, arabic, ayahs] = fire.surahs[P('surah').selectedIndex];
  for (const e of all('[data-pu-for]')) e.hidden = e.dataset.puFor !== kind;
  P('no-urdu').hidden = lang !== 'ur' || !!n.ur;
  P('c-title').textContent = `${val('title').length} / 50`;
  P('c-text').textContent = `${val('text').length} / 150`;
  P('c-ayah').textContent = `1 to ${ayahs}`;
  P('ayah').max = ayahs;
  for (const k of ['title', 'ayah', 'url', 'image']) mistake(k, touched.has(k) && n.wrong[k === 'title' ? `${lang}.title` : k] || '');
  const wide = shot.width / shot.height;
  P('n-image').textContent = shot.state === 'wait' ? 'Looking at the picture…'
    : shot.state === 'ok' && (wide < 1.7 || wide > 2.3) ? `It is ${shot.width} by ${shot.height}. The phone cuts it to a wide strip, so twice as wide as high is best.`
    : 'JPG or PNG, twice as wide as high, under 1 MB. The page cannot see how large the file is: a larger one is left out.';

  // Without Urdu everyone gets the English.
  const l = lang === 'ur' && (n.said.ur.title || n.said.ur.text) ? 'ur' : 'en', t = n.said[l];
  P('card').lang = l;
  P('card').dir = l === 'ur' ? 'rtl' : 'ltr';
  P('v-title').textContent = t.title || (l === 'ur' ? 'عنوان' : 'Title');
  P('v-title').classList.toggle('empty', !t.title);
  P('v-text').textContent = t.text;
  P('v-text').hidden = !t.text;
  const picture = shot.state === 'ok' && !n.wrong.image;
  P('v-img').hidden = !picture;
  if (picture && P('v-img').src !== shot.url) P('v-img').referrerPolicy = 'no-referrer', P('v-img').src = shot.url;

  const url = link(val('url').trim()), screen = P('screen').selectedOptions[0];
  const [icon, title, about] = {
    surah: ['', name, n.wrong.ayah ? 'Choose the ayah' : `Ayah ${n.opens.ayah} of ${ayahs}`],
    screen: [screen.value, screen.text, 'In the app'],
    web: ['web', url?.hostname ?? 'A web page', url ? 'In the browser' : 'Write the link'],
    none: ['out', 'One Verse', 'As it was left'],
  }[kind];
  P('d-svg').toggleAttribute('hidden', !icon);
  P('d-icon').setAttribute('href', '#i-' + icon);
  P('d-number').textContent = icon ? '' : number;
  P('d-title').textContent = title;
  P('d-text').textContent = about;
  P('d-arabic').textContent = kind === 'surah' ? arabic : '';
  if (phones && past) drawSteps(n), drawPhones(), drawPast();
}

function drawState() {
  const yes = !!connected(SCOPE);
  P('connect').hidden = yes;
  setState('pu-state', ...yes ? ['ok', 'Connected', 'Google lets you send from here. It asks again after an hour']
    : ['wait', 'Not connected', 'Press Connect and allow it, so Google lets you send from here']);
}

const day = ms => new Date(ms).toDateString() === new Date().toDateString() ? when(ms).replace(/^[^,]*/, 'Today') : when(ms);
const thisWeek = () => past.filter(p => p.at > Date.now() - WEEK);

function drawSteps(n) {
  const same = tried?.what === contentOf(n), missing = draft.out.length && draft.key === text(n.en) ? langsOf(n).filter(l => !draft.out.includes(l)) : [];
  const set = (id, about, title) => {
    P(id).querySelector('small').textContent = about;
    if (title) P(id).querySelector('b').textContent = title;
  };
  P('one').classList.toggle('done', same);
  P('one').querySelector('.no').innerHTML = same ? '<svg class="i s18"><use href="#i-check"/></svg>' : '1';
  if (!phones.length) set('one', 'Add your phone first', 'Send to my phone');
  else if (same) set('one', `${day(tried.at)}, ${tried.name}`, 'Sent to my phone');
  else set('one', tried ? 'You changed it since the last try' : n.ur ? 'English and Urdu, as two notifications' : 'To see it before everyone does', 'Send to my phone');
  P('try').textContent = !phones.length ? 'Add a phone' : same ? 'Send again' : 'Send';
  set('two', missing.length ? `The ${NAME[draft.out[0]]} went out. The ${NAME[missing[0]]} is missing` : 'People who allow news from One Verse');
  P('send').lastElementChild.textContent = missing.length ? `Send the ${NAME[missing[0]]}` : 'Send';
  const count = thisWeek().length;
  P('week').textContent = count < 2 ? `This is the ${count ? 'second' : 'first'} of two for this week. A third asks you to confirm, because too many make people uninstall.`
    : `${count === 2 ? 'Two' : count} went out in the last 7 days. Another one asks you to confirm twice, because too many make people uninstall.`;
}

// ---- Sending ----

const coded = code => Object.assign(new Error(code), {code});

// What Google gets. Android shows it by itself, with the icon and colour the app has set.
const send = (words, {opens, image}, to, tag, label) => google(SCOPE, `https://fcm.googleapis.com/v1/projects/${fire.project}/messages:send`, {message: {
  ...to,
  notification: {title: words.title, ...words.text && {body: words.text}, ...image && {image}},
  data: opens,
  // A day later it is no news. The tag: the same notification again takes the place of the first.
  android: {priority: 'NORMAL', ttl: '86400s', notification: {channel_id: 'ov_news', tag}},
  fcm_options: {analytics_label: label},
}}).catch(e => {
  if (to.token && e.code === 'google/NOT_FOUND') throw coded('pu/old-code');
  if (to.token && /registration token|sender/i.test(e.message)) throw coded('pu/wrong-code');
  if (e.code === 'google/denied') throw coded('pu/denied');
  if (e.code === 'google/INVALID_ARGUMENT') throw new Error(e.message); // Google says there what it does not like
  if (to.topic && e.code === 'unavailable' && navigator.onLine) throw coded('pu/unsure');
  throw e;
});

// The notification, once there is nothing left to correct; else null.
async function ready() {
  if (is.busy) return null;
  look();
  if (shot.state === 'wait') say('Looking at the picture…'), await shot.done, say();
  const n = read(), first = Object.keys(n.wrong)[0];
  if (first) {
    for (const k of ['title', 'ayah', 'url', 'image']) touched.add(k);
    if (first.endsWith('.title')) setLang(first.slice(0, 2));
    else draw();
    P(first.split('.').pop()).focus();
    say(`Not sent. ${n.wrong[first]}`, 'bad');
    return null;
  }
  if (connected(SCOPE)) return n;
  drawState();
  P('connect').focus();
  say('Not sent. Press Connect first, so Google knows that it is you.', 'bad');
  return null;
}

async function toPhone() {
  const n = await ready(), phone = phones.find(p => p.id === val('phone')) ?? phones[0];
  if (!n) return;
  const id = crypto.randomUUID(), two = n.ur ? ', in English and in Urdu' : '';
  let unnoted;
  const ok = await run(`Sending to ${phone.name}…`, `Sent to ${phone.name}${two}. Look at the phone.`, async () => {
    for (const l of langsOf(n)) await send(n[l], n, {token: phone.token}, `${id}-${l}`, 'test');
    tried = {what: contentOf(n), at: Date.now(), name: phone.name};
    await note(id, 'phone', n).catch(e => unnoted = e);
  });
  if (ok && unnoted) say(`Sent to ${phone.name}, but the database did not write it down. ${why(unnoted)}`, 'bad');
  drawState();
  draw();
}

async function toEveryone() {
  const n = await ready();
  // Somebody else may have sent one meanwhile.
  if (!n || !await run('One moment…', '', loadPast)) return;
  draw();
  const key = text(n.en);
  if (draft.key !== key) draft = {key, id: crypto.randomUUID(), out: []};
  const d = draft, missing = langsOf(n).filter(l => !d.out.includes(l)), week = thisWeek();
  if (!missing.length) return say('The English went out already. Write the Urdu to send that too.');
  if (d.out.length) {
    if (!await ask('Send the Urdu too?', `The English went out on ${when(d.at)}. This sends only the Urdu, to people who read an Urdu translation.`, 'Send the Urdu')) return;
  } else {
    if (week.length > 1 && !await ask(week.length === 2 ? 'A third one this week?' : 'One more this week?',
      `In the last 7 days people already got ${week.map(p => `“${p.title}”`).join(' and ')}. Too many notifications make people uninstall the app. After ${when(week[1].at + WEEK)} it would be the second again.`, 'Send it anyway')) return;
    const before = week.find(p => p.title === n.en.title);
    const about = [`“${n.en.title}” goes to everyone who allows news from One Verse${n.ur ? ', in English and in Urdu' : ''}. It cannot be taken back.`,
      before && `The same title went out on ${when(before.at)}.`,
      tried?.what !== contentOf(n) && (tried ? 'You changed it after you tried it on a phone.' : 'You have not tried it on a phone.')];
    if (!await ask('Send to everyone?', about.filter(Boolean).join(' '), 'Send')) return;
  }

  let failed, unnoted;
  const date = new Date().toLocaleDateString('en-CA'); // 2026-12-25
  const ok = await run('Sending to everyone…', d.out.length ? 'The Urdu went out too. Now everyone has it.' : 'Sent to everyone. Phones that are off get it when they are on again, within a day.', async () => {
    for (const l of missing) {
      try {
        await send(n[l], n, {topic: n.ur ? TOPIC[l] : TOPIC.all}, d.id, `news_${date}_${l}`);
      } catch (e) {
        if (!d.out.length) throw e;
        failed = e;
        break;
      }
      d.out.push(l);
      d.at ??= Date.now();
      // From the first one on it counts: people have it.
      if (!d.noted) await note(d.id, 'all', n).then(() => {
        d.noted = true;
        unnoted = null;
        past.unshift({id: d.id, at: Date.now(), title: n.en.title, text: n.en.text, by: fire.auth.currentUser.email.toLowerCase()});
      }, e => unnoted = e);
    }
  });
  if (failed) say(failed.code === 'pu/unsure' ? 'The English went out. For the Urdu there was no answer from Google, so it may or may not have gone out. “Send the Urdu” sends only that one, and a phone that has it already shows it only once.'
    : `The English went out. The Urdu did not: ${why(failed)} “Send the Urdu” sends only that one.`, 'bad');
  else if (ok) {
    if (unnoted) say(`Sent to everyone, but it is not in the list below and does not count for this week. ${why(unnoted)}`, 'bad');
    empty(); // so it does not go out twice
  }
  drawState();
  draw();
}

// ---- My phones, and what was sent ----

const row = (title, about, ...more) => {
  const li = document.createElement('li'), div = document.createElement('div'), b = document.createElement('b'), small = document.createElement('small');
  b.textContent = title;
  small.textContent = about;
  div.append(b, ...about ? [small] : []);
  li.append(div, ...more);
  return li;
};

function drawPhones() {
  P('phones').replaceChildren(...phones.map(p => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn line sm';
    b.textContent = 'Remove';
    b.setAttribute('aria-label', `Remove ${p.name}`);
    b.onclick = () => removePhone(p);
    return row(p.name, '', b);
  }));
  P('phones').hidden = !phones.length;
  const chosen = val('phone');
  P('phone').replaceChildren(...phones.map(p => new Option(p.name, p.id)));
  if (phones.some(p => p.id === chosen)) P('phone').value = chosen;
  P('phone').hidden = phones.length < 2;
}

function drawPast() {
  P('past').replaceChildren(...past.length ? past.slice(0, 6).map(p => row(p.title, `${day(p.at)}, by ${p.by}`)) : [row('Nothing yet', '')]);
}

function openNew(yes) {
  P('new').hidden = !yes;
  P('add').hidden = yes;
  P('name').value = P('code').value = '';
  mistake('name', ''), mistake('code', '');
  P(yes ? 'name' : 'add').focus();
}

async function addPhone() {
  if (is.busy) return;
  const name = tidy(val('name')), token = val('code').replace(/\s/g, ''), twin = phones.find(p => p.token === token && p.name.toLowerCase() !== name.toLowerCase());
  mistake('name', name ? '' : 'Write a name, for example My Samsung.');
  mistake('code', !CODE.test(token) ? 'This is not the whole code. Copy it again on the phone.' : twin ? `This phone is there already, as ${twin.name}.` : '');
  const bad = ['name', 'code'].find(k => P('e-' + k).textContent);
  if (bad) return P(bad).focus();
  // The same name again: the phone has a new code.
  const old = phones.find(p => p.name.toLowerCase() === name.toLowerCase());
  const ok = await run('Adding it…', old ? `${name} has its new code.` : `Added ${name}.`, async () => {
    await fire.fs.setDoc(fire.fs.doc(fire.db, 'phones', old?.id ?? crypto.randomUUID()), {name, token});
    await loadPhones();
  });
  if (!ok) return;
  P('phone').value = '';
  draw();
  P('phone').value = phones.find(p => p.token === token)?.id;
  openNew(false);
}

async function removePhone(p) {
  if (is.busy || !await ask(`Remove ${p.name}?`, 'To add it again you need the code from the phone.', 'Remove')) return;
  if (!await run('Removing it…', `Removed ${p.name}.`, () => fire.fs.deleteDoc(fire.fs.doc(fire.db, 'phones', p.id)))) return;
  phones = phones.filter(x => x.id !== p.id);
  draw();
  P('add').focus(); // its own button is gone
}

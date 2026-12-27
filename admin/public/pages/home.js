// Home's suggestions: the cards under "For this moment" and the verse of the day. The app's own lists are assets/data/home.json,
// here /gen/home.json (build.mjs copies it). board/home holds the lists of our own, one field for each, named as in home.json:
// {morning: [{surah, kicker, title, why, from, to}], …, verses: [{surah, ayah}]}, with `from` and `to` only for a passage. A list
// that is not there is the app's own. lib/data/recommend.dart reads it; firestore.rules sees only how long each list is, so
// each pick is checked here, as the app checks it again.

import {$, $$, CHANGED, fire, is, readLive, run, say, setState, stamp, text, tidy} from '../common.js';

const icon = (name, s = '') => `<svg class="i ${s}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
// Material Icons, by Google (Apache 2.0): the icons of Home's cards, by kind, as _MomentCard in home_screen.dart has them.
const KIND = {
  special: 'M19.45 8.02 20.25 6.23 21.98 5.44C22.41 5.3 22.41 4.73 21.98 4.55L20.25 3.75L19.45 2.02C19.27 1.59 18.75 1.59 18.56 2.02L17.77 3.75L15.98 4.55C15.61 4.73 15.61 5.25 15.98 5.44L17.77 6.23L18.56 8.02C18.7 8.39 19.27 8.39 19.45 8.02ZM11.48 9.52 9.89 6C9.56 5.2 8.44 5.2 8.11 6L6.52 9.52L3 11.11C2.2 11.44 2.2 12.56 3 12.89L6.52 14.48L8.11 18C8.44 18.8 9.56 18.8 9.89 18L11.48 14.48L15 12.89C15.8 12.56 15.8 11.44 15 11.11L11.48 9.52ZM18.56 15.98 17.77 17.77 15.98 18.56C15.61 18.7 15.61 19.27 15.98 19.45L17.77 20.25L18.56 21.98C18.7 22.41 19.27 22.41 19.45 21.98L20.25 20.25L21.98 19.45C22.41 19.27 22.41 18.75 21.98 18.56L20.25 17.77L19.45 15.98C19.27 15.61 18.7 15.61 18.56 15.98Z',
  month: 'M17.02 2.02C16.45 2.02 15.98 2.44 15.98 3V3.98H8.02V3C8.02 2.44 7.55 2.02 6.98 2.02C6.47 2.02 6 2.44 6 3V3.98H5.02C3.89 3.98 3 4.92 3 6V20.02C3 21.09 3.89 21.98 5.02 21.98H18.98C20.11 21.98 21 21.09 21 20.02V6C21 4.92 20.11 3.98 18.98 3.98H18V3C18 2.44 17.53 2.02 17.02 2.02ZM18.98 20.02H5.02V9.98H18.98V20.02ZM11.02 12.98C11.02 12.47 11.44 12 12 12C12.56 12 12.98 12.47 12.98 12.98C12.98 13.55 12.56 14.02 12 14.02C11.44 14.02 11.02 13.55 11.02 12.98ZM6.98 12.98C6.98 12.47 7.45 12 8.02 12C8.53 12 9 12.47 9 12.98C9 13.55 8.53 14.02 8.02 14.02C7.45 14.02 6.98 13.55 6.98 12.98ZM15 12.98C15 12.47 15.47 12 15.98 12C16.55 12 17.02 12.47 17.02 12.98C17.02 13.55 16.55 14.02 15.98 14.02C15.47 14.02 15 13.55 15 12.98ZM11.02 17.02C11.02 16.45 11.44 15.98 12 15.98C12.56 15.98 12.98 16.45 12.98 17.02C12.98 17.53 12.56 18 12 18C11.44 18 11.02 17.53 11.02 17.02ZM6.98 17.02C6.98 16.45 7.45 15.98 8.02 15.98C8.53 15.98 9 16.45 9 17.02C9 17.53 8.53 18 8.02 18C7.45 18 6.98 17.53 6.98 17.02ZM15 17.02C15 16.45 15.47 15.98 15.98 15.98C16.55 15.98 17.02 16.45 17.02 17.02C17.02 17.53 16.55 18 15.98 18C15.47 18 15 17.53 15 17.02Z',
  friday: 'M12 17.25 16.17 19.78C16.92 20.25 17.86 19.55 17.62 18.7L16.55 13.97L20.2 10.78C20.86 10.22 20.53 9.14 19.64 9.05L14.81 8.62L12.94 4.17C12.56 3.38 11.44 3.38 11.06 4.17L9.19 8.62L4.36 9.05C3.47 9.09 3.14 10.22 3.8 10.78L7.45 13.97L6.38 18.7C6.14 19.55 7.08 20.25 7.83 19.78L12 17.25Z',
  morning: 'M6.05 4.12 5.67 3.75C5.25 3.38 4.64 3.38 4.27 3.75C3.84 4.17 3.84 4.78 4.27 5.16L4.64 5.53C5.02 5.95 5.67 5.95 6.05 5.53C6.42 5.16 6.42 4.5 6.05 4.12ZM3 10.5H1.97C1.45 10.5 0.98 10.92 0.98 11.48C0.98 12.05 1.45 12.47 1.97 12.47H3C3.56 12.52 3.98 12.05 3.98 11.53V11.48C3.98 10.92 3.56 10.5 3 10.5ZM12 0.56C11.44 0.56 11.02 0.98 11.02 1.55V2.48C11.02 3.05 11.44 3.47 12 3.47C12.56 3.52 12.98 3.05 12.98 2.53V1.55C12.98 0.98 12.56 0.56 12 0.56ZM19.73 3.75C19.36 3.38 18.75 3.38 18.33 3.75L17.95 4.12C17.58 4.55 17.58 5.16 17.95 5.53C18.33 5.95 18.98 5.95 19.36 5.53L19.73 5.16C20.16 4.78 20.16 4.17 19.73 3.75ZM17.95 18.84 18.33 19.27C18.7 19.64 19.36 19.64 19.73 19.27C20.11 18.84 20.11 18.23 19.73 17.86L19.36 17.44C18.94 17.06 18.33 17.06 17.95 17.44C17.53 17.86 17.53 18.47 17.95 18.84ZM20.02 11.48C20.02 12.05 20.44 12.47 21 12.47H21.98C22.55 12.47 22.97 12.05 22.97 11.48C22.97 10.92 22.55 10.5 21.98 10.5H21C20.44 10.5 20.02 10.92 20.02 11.48ZM12 5.48C8.67 5.48 6 8.2 6 11.48C6 14.81 8.67 17.48 12 17.48C15.33 17.48 18 14.81 18 11.48C18 8.2 15.33 5.48 12 5.48ZM12 22.45C12.56 22.45 12.98 22.03 12.98 21.47V20.48C12.98 19.97 12.56 19.5 12 19.5C11.44 19.5 11.02 19.97 11.02 20.48V21.47C11.02 22.03 11.44 22.45 12 22.45ZM4.27 19.22C4.64 19.64 5.25 19.64 5.67 19.22L6.05 18.84C6.42 18.47 6.42 17.81 6.05 17.44C5.67 17.06 5.02 17.06 4.64 17.44L4.22 17.81C3.84 18.23 3.84 18.84 4.27 19.22Z',
  day: 'M12 6.98C9.23 6.98 6.98 9.23 6.98 12C6.98 14.77 9.23 17.02 12 17.02C14.77 17.02 17.02 14.77 17.02 12C17.02 9.23 14.77 6.98 12 6.98ZM2.02 12.98H3.98C4.55 12.98 5.02 12.56 5.02 12C5.02 11.44 4.55 11.02 3.98 11.02H2.02C1.45 11.02 0.98 11.44 0.98 12C0.98 12.56 1.45 12.98 2.02 12.98ZM20.02 12.98H21.98C22.55 12.98 23.02 12.56 23.02 12C23.02 11.44 22.55 11.02 21.98 11.02H20.02C19.45 11.02 18.98 11.44 18.98 12C18.98 12.56 19.45 12.98 20.02 12.98ZM11.02 2.02V3.98C11.02 4.55 11.44 5.02 12 5.02C12.56 5.02 12.98 4.55 12.98 3.98V2.02C12.98 1.45 12.56 0.98 12 0.98C11.44 0.98 11.02 1.45 11.02 2.02ZM11.02 20.02V21.98C11.02 22.55 11.44 23.02 12 23.02C12.56 23.02 12.98 22.55 12.98 21.98V20.02C12.98 19.45 12.56 18.98 12 18.98C11.44 18.98 11.02 19.45 11.02 20.02ZM6 4.59C5.58 4.17 4.97 4.17 4.59 4.59C4.17 4.97 4.17 5.62 4.59 6L5.62 7.03C6.05 7.45 6.66 7.45 7.03 7.03C7.45 6.66 7.45 6 7.03 5.62L6 4.59ZM18.38 16.97C17.95 16.55 17.34 16.55 16.97 16.97C16.55 17.34 16.55 18 16.97 18.38L18 19.41C18.42 19.83 19.03 19.83 19.41 19.41C19.83 19.03 19.83 18.38 19.41 18L18.38 16.97ZM19.41 6C19.83 5.58 19.83 4.97 19.41 4.59C19.03 4.17 18.38 4.17 18 4.59L16.97 5.62C16.55 6.05 16.55 6.66 16.97 7.03C17.34 7.45 18 7.45 18.38 7.03L19.41 6ZM7.03 18.38C7.45 17.95 7.45 17.34 7.03 16.97C6.66 16.55 6 16.55 5.62 16.97L4.59 18C4.17 18.42 4.17 19.03 4.59 19.41C4.97 19.78 5.62 19.83 6 19.41L7.03 18.38Z',
  evening: 'M19.08 9.38 19.78 8.67C20.16 8.25 20.16 7.64 19.78 7.27C19.41 6.84 18.75 6.84 18.38 7.27L17.67 7.97C17.25 8.34 17.25 9 17.67 9.38C18.05 9.75 18.7 9.75 19.08 9.38ZM21 18H3C2.44 18 2.02 18.47 2.02 18.98C2.02 19.55 2.44 20.02 3 20.02H21C21.56 20.02 21.98 19.55 21.98 18.98C21.98 18.47 21.56 18 21 18ZM12 6.98C12.56 6.98 12.98 6.56 12.98 6V5.02C12.98 4.45 12.56 3.98 12 3.98C11.44 3.98 11.02 4.45 11.02 5.02V6C11.02 6.56 11.44 6.98 12 6.98ZM4.97 9.33C5.34 9.75 6 9.75 6.38 9.33C6.75 8.95 6.75 8.3 6.38 7.92L5.67 7.22C5.25 6.84 4.64 6.84 4.27 7.22C3.84 7.59 3.84 8.25 4.27 8.62L4.97 9.33ZM18.98 15.98C18.98 12.14 15.89 9 12 9C8.11 9 5.02 12.14 5.02 15.98H18.98Z',
  night: 'M12 12C12 8.44 14.2 5.39 17.3 4.12C18.19 3.75 18.05 2.44 17.11 2.25C16.03 1.97 14.86 1.92 13.64 2.11C9.14 2.67 5.53 6.42 5.06 10.92C4.45 16.92 9.14 21.98 15 21.98C15.75 21.98 16.45 21.94 17.11 21.75C18.09 21.56 18.23 20.25 17.34 19.88C14.11 18.56 12 15.47 12 12Z',
  discover: 'M12 10.92C11.39 10.92 10.92 11.39 10.92 12C10.92 12.61 11.39 13.08 12 13.08C12.61 13.08 13.08 12.61 13.08 12C13.08 11.39 12.61 10.92 12 10.92ZM12 2.02C6.47 2.02 2.02 6.47 2.02 12C2.02 17.53 6.47 21.98 12 21.98C17.53 21.98 21.98 17.53 21.98 12C21.98 6.47 17.53 2.02 12 2.02ZM14.2 14.2 6 18 9.8 9.8 18 6 14.2 14.2Z',
};
const GRIP = 'M11.02 18C11.02 19.08 10.08 20.02 9 20.02C7.92 20.02 6.98 19.08 6.98 18C6.98 16.92 7.92 15.98 9 15.98C10.08 15.98 11.02 16.92 11.02 18ZM9 9.98C7.92 9.98 6.98 10.92 6.98 12C6.98 13.08 7.92 14.02 9 14.02C10.08 14.02 11.02 13.08 11.02 12C11.02 10.92 10.08 9.98 9 9.98ZM9 3.98C7.92 3.98 6.98 4.92 6.98 6C6.98 7.08 7.92 8.02 9 8.02C10.08 8.02 11.02 7.08 11.02 6C11.02 4.92 10.08 3.98 9 3.98ZM15 8.02C16.08 8.02 17.02 7.08 17.02 6C17.02 4.92 16.08 3.98 15 3.98C13.92 3.98 12.98 4.92 12.98 6C12.98 7.08 13.92 8.02 15 8.02ZM15 9.98C13.92 9.98 12.98 10.92 12.98 12C12.98 13.08 13.92 14.02 15 14.02C16.08 14.02 17.02 13.08 17.02 12C17.02 10.92 16.08 9.98 15 9.98ZM15 15.98C13.92 15.98 12.98 16.92 12.98 18C12.98 19.08 13.92 20.02 15 20.02C16.08 20.02 17.02 19.08 17.02 18C17.02 16.92 16.08 15.98 15 15.98Z';

// A card's colours come from its surah: artPalettes in lib/core/theme.dart.
const ART = [['#0E6B4F', '#04261C'], ['#8A6A16', '#2A1E05'], ['#1F5A6B', '#081F26'], ['#6B2E43', '#230E17'], ['#3C5A22', '#111B08'], ['#433C78', '#15122C'], ['#7A3F1C', '#24110A'], ['#245C52', '#0A211D']];
const LONGEST = {kicker: 30, title: 40, why: 70}; // Pick.longest in lib/data/recommend.dart
const TEXTS = [['kicker', 'Small line on top', 'This morning', 'Write the small line on top, for example This morning.'], ['title', 'Title', 'Ya-Sin', 'Write a title.'], ['why', 'Why', 'Begin the day with the heart of the Quran', 'Write in a few words why it fits.']];
const MONTHS = ['Muharram', 'Safar', 'Rabi’ al-Awwal', 'Rabi’ al-Thani', 'Jumada al-Ula', 'Jumada al-Akhirah', 'Rajab', 'Sha’ban', 'Ramadan', 'Shawwal', 'Dhul Qa’dah', 'Dhul Hijjah'];

// The sections of the page, by the kind of their lists.
const GROUPS = [
  ['parts', 'Parts of the day', 'Home shows four cards: today’s special day and Friday first, then two for this part of the day, then one to discover. Within a part of the day they stay the same.', ['morning', 'day', 'evening', 'night']],
  ['friday', 'Friday', 'Before the cards of the part of the day.', ['friday']],
  ['days', 'Hijri months and special days', 'All of today’s come first, in this order. With none, the day has no card of its own. The days themselves cannot be changed here.', ['special', 'month']],
  ['discover', 'Discover', '', ['discover']],
  ['verses', 'Verse of the day', 'The card at the top of Home.', ['verse']],
];
// When a list is used: lib/data/recommend.dart, Recommender.picksFor.
const WHEN = {
  morning: 'From 4 to 11 in the morning. Usually two of them, others each day.',
  afternoon: 'From 11 in the morning to 4 in the afternoon. Usually two of them, others each day.',
  evening: 'From 4 to 8 in the evening. Usually two of them, others each day.',
  night: 'From 8 in the evening to 4 at night. Usually two of them, others each day.',
  fridayMorning: 'On Fridays until 11. The first always, and one of the others, another each Friday.',
  friday: 'On Fridays from 11. The first always, and one of the others, another each Friday.',
  thursdayEvening: 'On Thursdays from 5 in the evening. The first always, and one of the others.',
  discover: 'One a day, another each day. Surahs heard in the last seven days are passed over.',
};

export const html = `<svg hidden>${Object.entries(KIND).map(([k, d]) => `<symbol id="i-k-${k}" viewBox="0 0 24 24"><path d="${d}"/></symbol>`).join('')}<symbol id="i-grip" viewBox="0 0 24 24"><path d="${GRIP}"/></symbol></svg>
<div class="ph"><div><h1 tabindex="-1">Home suggestions</h1><p id="ho-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn gold2" id="ho-publish" hidden>Publish changes</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="ho-body" hidden>
<p class="hint" id="ho-hint">${icon('info', 's18')}<span>The cards under “For this moment” on Home, and the verse of the day. Each list is the app’s own until you choose “Our list”. People see a change the next time they open the app, without an update.</span></p>
<div id="ho-chips" role="group" aria-label="Which lists to show"></div>
<div id="ho-lists"></div><p id="ho-live" role="status"></p></div>
<dialog id="ho-box" aria-labelledby="ho-head"><form id="ho-form" novalidate autocomplete="off">
<div class="ho-side"><small>On Home</small><div id="ho-card" aria-hidden="true"><div class="ho-ck"><svg class="i"><use id="ho-c-icon"/></svg><span id="ho-c-kicker"></span></div><div><b id="ho-c-title"></b><small id="ho-c-ref"></small><span id="ho-c-why"></span></div></div>
<div id="ho-verse" aria-hidden="true"><div><b>VERSE OF THE DAY</b><span id="ho-v-ref"></span></div><p class="kufi" lang="ar" dir="rtl" id="ho-v-ar"></p></div></div>
<div class="ho-main"><h2 id="ho-head" tabindex="-1"></h2><p id="ho-about"></p>
<label class="f">Surah<select id="ho-surah"></select></label>
<div class="seg" id="ho-span" role="group" aria-label="Whole surah or a passage" data-for="pick"><button type="button" data-is="whole">Whole surah</button><button type="button" data-is="passage">A passage</button></div>
<div class="g2" data-for="passage"><div><label class="f">From ayah<span class="cnt" id="ho-c-from"></span><input id="ho-from" type="number" inputmode="numeric" min="1" aria-describedby="ho-e-from"></label><p class="err" id="ho-e-from"></p></div>
<div><label class="f">To ayah<input id="ho-to" type="number" inputmode="numeric" min="1" aria-describedby="ho-e-to"></label><p class="err" id="ho-e-to"></p></div></div>
<div data-for="verse"><label class="f">Ayah<span class="cnt" id="ho-c-ayah"></span><input id="ho-ayah" type="number" inputmode="numeric" min="1" aria-describedby="ho-e-ayah"></label><p class="err" id="ho-e-ayah"></p></div>
${TEXTS.map(([k, label, example]) => `<div data-for="pick"><label class="f">${label}<span class="cnt" id="ho-n-${k}"></span><input id="ho-${k}" maxlength="${LONGEST[k]}" placeholder="${example}" aria-describedby="ho-e-${k}"></label><p class="err" id="ho-e-${k}"></p></div>`).join('')}
<div class="ho-acts"><button type="button" class="btn line sm" id="ho-remove">${icon('bin', 's18')}Remove</button><span id="ho-move"><button type="button" class="btn line sm" data-step="first">First</button><button type="button" class="btn line sm" data-step="-1">Earlier</button><button type="button" class="btn line sm" data-step="1">Later</button></span>
<button type="button" class="btn line sm" id="ho-cancel">Cancel</button><button type="submit" class="btn gold2 sm" id="ho-done"></button></div></div></form></dialog>`;

let lists = [], saved = {}, ready = false; // home.json's lists, each with `ours` and `items`; board/home as loaded or written
let own = null, shown = '', uid = 0; // home.json; the group that is chosen ('' is all); the last id given to an item on the page
let now = null; // the box: {l, item, draft, start}, `item` null for a new one

const doc = () => fire.fs.doc(fire.db, 'board', 'home');
const isVerse = l => l.kind === 'verse';
const left = l => l.items.filter(i => !i.gone);
const byId = id => lists.find(l => l.id === id);
const surah = n => fire.surahs[n - 1]; // [number, English name, Arabic name, ayahs]
const whole = (n, most) => Number.isInteger(n) && n >= 1 && n <= most;
const several = (l, n) => isVerse(l) ? (n === 1 ? '1 verse' : `${n} verses`) : n === 1 ? '1 pick' : `${n} picks`;
const ref = p => p.to ? `${p.surah}:${p.from}${p.to > p.from ? `–${p.to}` : ''}` : '';

// As board/home holds it: a whole surah without `from` and `to`.
const out = (l, p) => isVerse(l) ? {surah: p.surah, ayah: p.ayah} : {surah: p.surah, kicker: p.kicker, title: p.title, why: p.why, ...p.to ? {from: p.from, to: p.to} : {}};
const norm = d => Object.fromEntries(lists.filter(l => Array.isArray(d?.[l.id])).map(l => [l.id, d[l.id].map(p => out(l, p ?? {}))]));
const next = () => Object.fromEntries(lists.filter(l => l.ours).map(l => [l.id, left(l).map(p => out(l, p))]));
const changed = () => ready && text(next()) !== text(saved);
const item = v => ({...v && typeof v === 'object' ? structuredClone(v) : {}, uid: ++uid});

// What is not right in a pick or a verse, by field. The same checks as Pick.read in lib/data/recommend.dart.
function wrong(l, p) {
  const w = {}, s = surah(p.surah);
  if (!Number.isInteger(p.surah) || !s) return {surah: 'Choose a surah.'};
  const [, name, , ayahs] = s, inside = `${name} has ayahs 1 to ${ayahs}.`;
  if (isVerse(l)) return whole(p.ayah, ayahs) ? {} : {ayah: inside};
  if (p.to !== undefined && p.to !== 0) {
    if (!whole(p.from, ayahs)) w.from = inside;
    if (!whole(p.to, ayahs)) w.to = inside;
    else if (whole(p.from, ayahs) && p.to < p.from) w.to = 'Choose an ayah from “From ayah” on.';
  } else if (p.from !== undefined && p.from !== 1) w.from = 'A whole surah starts at ayah 1.';
  for (const [k, , , ask] of TEXTS) {
    const t = typeof p[k] === 'string' ? tidy(p[k]) : '';
    if (!t) w[k] = ask;
    else if (t.length > LONGEST[k]) w[k] = `At most ${LONGEST[k]} letters.`;
  }
  return w;
}
const odd = (l, p) => Object.keys(wrong(l, p)).length > 0;

// ---- The database ----

async function load() {
  own ??= await fetch('/gen/home.json').then(r => r.ok ? r.json() : Promise.reject(Object.assign(new Error('no home.json'), {code: 'unavailable'})));
  const d = (await fire.fs.getDoc(doc())).data() ?? null;
  lists = own.lists.map(l => {
    const mine = Array.isArray(d?.[l.id]);
    return {...l, own: l.picks ?? l.verses, ours: mine, items: (mine ? d[l.id] : l.picks ?? l.verses).map(item)};
  });
  saved = norm(d);
  ready = true;
}

function publish() {
  if (is.busy) return;
  if (!changed()) return say('Nothing has changed.');
  for (const l of lists.filter(l => l.ours)) {
    const there = left(l), bad = there.find(p => odd(l, p));
    const mistake = bad ? `${isVerse(l) ? `${bad.surah}:${bad.ayah}` : `“${tidy(String(bad.title ?? '')) || 'A pick'}”`} in ${l.name} is not complete. Change it or remove it.`
      : there.length < l.least ? `${l.name} needs at least ${several(l, l.least)}. Add more, or choose “App’s own”.`
      : there.length > l.most ? `${l.name} can have ${several(l, l.most)} at most. Remove some first.` : '';
    if (!mistake) continue;
    if (shown && shown !== groupOf(l)[0]) shown = '';
    draw();
    say(`Not published yet. ${mistake}`, 'bad');
    return (bad ? row(l, bad, 'edit') : $(`ho-l-${l.id}`).querySelector('[data-do=add]') ?? $(`ho-l-${l.id}`).querySelector('h3'))?.focus();
  }
  const write = next();
  run('Publishing…', 'Published. People see it the next time they open the app.', async () => {
    // Only if board/home is still what this page loaded: two windows never overwrite each other unseen. Its stamp in board/live
    // tells the app to read it again.
    await fire.fs.runTransaction(fire.db, async t => {
      const there = (await t.get(doc())).data(), live = await readLive(t);
      if (text(norm(there)) !== text(saved)) throw CHANGED;
      t.set(doc(), write);
      stamp(t, live, 'home');
    }, {maxAttempts: 1}).catch(e => {
      throw ['aborted', 'failed-precondition', 'already-exists', 'not-found'].includes(e.code) ? CHANGED : e;
    });
    saved = structuredClone(write);
    // A list that is the app's own starts from the app's own again, if it is chosen once more.
    for (const l of lists) l.items = l.ours ? left(l) : l.own.map(item);
    draw();
  });
}

// ---- The lists ----

const groupOf = l => GROUPS.find(g => g[3].includes(l.kind));

function when(l) {
  if (WHEN[l.id]) return WHEN[l.id];
  if (isVerse(l)) {
    const days = lists.filter(d => d.verse).map(d => `${d.name} ${d.verse.surah}:${d.verse.ayah}`);
    return `One each day, in this order, then from the start again. The app’s own on its days: ${days.join(', ')}, and on Fridays with an even date ${l.fridays.surah}:${l.fridays.ayah}.`;
  }
  const m = MONTHS[l.month - 1], [a, b] = l.days ?? [1, 30], odds = [];
  for (let d = a; d <= b; d++) if (d % 2) odds.push(d);
  const days = l.odd ? `On ${odds.slice(0, -1).join(', ')} and ${odds.at(-1)} ${m}` : a === 1 && b === 30 ? `All of ${m}` : a === b ? `On ${a} ${m}` : `${a} to ${b} ${m}`;
  return days + (l.verse ? `. The verse of the day is ${l.verse.surah}:${l.verse.ayah}.` : '.');
}

// The turn of a verse: the app takes the one at the number of days since 1 January 2024, in the phone's own time.
const today = () => {
  const d = new Date();
  return Math.floor((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(2024, 0, 1)) / 864e5);
};
function turn(at, count) {
  const wait = ((at - today()) % count + count) % count, d = new Date();
  d.setDate(d.getDate() + wait);
  return wait === 0 ? 'Today' : wait === 1 ? 'Tomorrow' : `Next on ${d.toLocaleDateString('en-GB', {day: 'numeric', month: 'long'})}`;
}

const ROW = `<span class="ho-art"></span><span class="ho-txt"><small><svg class="i" aria-hidden="true"><use/></svg><span></span></small><b><span></span><i></i></b><span></span></span>`;

// One pick or verse as Home shows it: the colours of its surah, the small line, the title, the passage and why.
function line(l, p, at, count) {
  const e = document.createElement('span'), s = surah(p.surah), [a, b] = ART[(p.surah >>> 0) % 8] ?? ART[0];
  e.className = 'ho-line';
  e.innerHTML = ROW;
  const [art, txt] = e.children, [top, title, why] = txt.children;
  art.style.setProperty('--a', isVerse(l) ? '#1E5444' : a);
  art.style.setProperty('--b', isVerse(l) ? '#0B1F19' : b);
  art.textContent = s ? p.surah : '?';
  if (isVerse(l)) {
    top.querySelector('svg').remove();
    top.lastChild.textContent = turn(at, count);
    title.firstChild.textContent = s ? `${s[1]} · ${p.surah}:${p.ayah}` : 'Not complete';
    why.remove();
  } else {
    top.querySelector('use').setAttribute('href', `#i-k-${l.kind}`);
    top.lastChild.textContent = String(p.kicker ?? '');
    title.firstChild.textContent = String(p.title ?? '');
    title.lastChild.textContent = ref(p);
    why.textContent = String(p.why ?? '');
  }
  if (odd(l, p)) txt.append(Object.assign(document.createElement('em'), {textContent: 'Not complete: change it or remove it'}));
  return e;
}

const name = (l, p) => isVerse(l) ? `${surah(p.surah)?.[1] ?? 'Verse'} ${p.surah}:${p.ayah}` : tidy(String(p.title ?? '')) || 'this pick';

function rows(l) {
  const ol = document.createElement('ol'), there = left(l), mine = l.ours ? l.items : l.own.map(item);
  ol.className = l.ours ? 'ours' : 'own';
  ol.ariaLabel = `${l.name}, in the order of the app`;
  ol.append(...mine.map((p, i) => {
    const li = document.createElement('li');
    li.dataset.uid = p.uid;
    if (!l.ours) return li.append(line(l, p, i, mine.length)), li;
    if (p.gone) {
      li.className = 'gone';
      li.innerHTML = `<p><b></b> is removed</p><button type="button" class="btn line sm" data-do="undo">Undo</button>`;
      li.querySelector('b').textContent = name(l, p);
      li.querySelector('button').ariaLabel = `Undo: put ${name(l, p)} back`;
      return li;
    }
    const at = there.indexOf(p);
    li.innerHTML = `<button type="button" class="ho-grip" data-do="grip">${icon('grip')}</button><button type="button" class="ho-row" data-do="edit"></button>`;
    li.querySelector('.ho-grip').ariaLabel = `Move ${name(l, p)}, number ${at + 1} of ${there.length}: arrow keys, or drag`;
    li.querySelector('.ho-row').ariaLabel = `Change ${name(l, p)}`;
    li.querySelector('.ho-row').append(line(l, p, at, there.length));
    if (odd(l, p)) li.className = 'odd';
    return li;
  }));
  return ol;
}

function section(l) {
  const box = document.createElement('section'), there = left(l), n = there.length;
  box.className = 'ho-list' + (l.ours ? ' ours' : '');
  box.id = `ho-l-${l.id}`;
  box.innerHTML = `<div class="ho-lh"><div><h3 tabindex="-1"></h3><small></small></div><div class="seg" role="group"><button type="button" data-use="own">App’s own</button><button type="button" data-use="ours">Our list</button></div></div>
<div class="ho-foot"><button type="button" class="btn line sm" data-do="add">${icon('add', 's18')}<span></span></button><small></small></div>`;
  const [head, foot] = box.children, [h, about] = head.firstChild.children;
  h.textContent = l.name;
  h.id = `ho-h-${l.id}`;
  about.textContent = when(l);
  head.lastChild.setAttribute('aria-label', `Which list for ${l.name}`);
  for (const b of head.lastChild.children) b.ariaPressed = (b.dataset.use === 'ours') === l.ours;
  box.setAttribute('aria-labelledby', h.id);
  box.insertBefore(rows(l), foot);
  foot.hidden = !l.ours;
  foot.querySelector('span').textContent = isVerse(l) ? 'Add a verse' : 'Add a pick';
  foot.querySelector('button').ariaLabel = `${isVerse(l) ? 'Add a verse' : 'Add a pick'} to ${l.name}`;
  foot.querySelector('small').textContent = `${several(l, n)}. ${l.least ? `At least ${l.least}, ` : 'None is fine, '}at most ${l.most}.`;
  foot.querySelector('small').className = n < l.least || n > l.most ? 'bad' : '';
  if (!l.ours && !l.own.length) box.insertBefore(Object.assign(document.createElement('p'), {className: 'ho-empty', textContent: 'The app has no card of its own on these days.'}), foot);
  return box;
}

function draw() {
  if (!$('ho-body')) return; // signed out meanwhile
  $('ho-chips').replaceChildren(...[['', 'All', '', []], ...GROUPS].map(([g, label, , kinds]) => {
    const b = document.createElement('button'), mine = lists.filter(l => !g || kinds.includes(l.kind));
    b.type = 'button';
    b.dataset.group = g;
    b.ariaPressed = g === shown;
    b.append(label, Object.assign(document.createElement('span'), {textContent: mine.filter(l => l.ours).length ? `${mine.filter(l => l.ours).length} of ${mine.length} ours` : mine.length}));
    return b;
  }));
  $('ho-lists').replaceChildren(...GROUPS.filter(([g]) => !shown || g === shown).map(([g, title, about, kinds]) => {
    const box = document.createElement('section');
    box.className = 'ho-group';
    box.dataset.group = g;
    box.innerHTML = '<h2></h2><p></p>';
    box.firstChild.textContent = title;
    box.lastChild.textContent = about;
    box.lastChild.hidden = !about;
    box.append(...lists.filter(l => kinds.includes(l.kind)).map(section));
    return box;
  }));
  const mine = lists.filter(l => l.ours).length, count = `${mine} of ${lists.length} lists ours`;
  setState('ho-state', ...changed() ? ['wait', mine ? count : 'All the app’s own', 'Changed here, not published yet']
    : mine ? ['ok', count, 'The others are the app’s own'] : ['', 'All the app’s own', 'Choose “Our list” to change one']);
}

// What was said is about the lists before.
function edited(tell = '') {
  if (!is.busy && $$('#home [data-reload]')[0].hidden) say();
  draw();
  $('ho-live').textContent = tell;
}

const row = (l, p, what) => $(`ho-l-${l.id}`)?.querySelector(`[data-uid="${p.uid}"] [data-do=${what}]`);

function use(l, ours) {
  if (l.ours === ours) return;
  l.ours = ours;
  edited(ours ? `${l.name} is our list now, starting from the app’s own. Nothing is public until you publish.` : `${l.name} is the app’s own again.`);
  $(`ho-l-${l.id}`).querySelector(`[data-use=${ours ? 'ours' : 'own'}]`).focus();
}

// Moves [p] to [to], a place among all items of the list, removed ones too.
function move(l, p, to) {
  const from = l.items.indexOf(p);
  to = Math.max(0, Math.min(l.items.length - 1, to));
  if (from === to) return;
  l.items.splice(from, 1);
  l.items.splice(to, 0, p);
  const there = left(l);
  edited(`${name(l, p)} is now number ${there.indexOf(p) + 1} of ${there.length}.`);
}

function remove(l, p, gone) {
  if (!gone && left(l).length >= l.most) return say(`${l.name} is full: ${l.most} is the most. Remove another one first.`, 'bad');
  p.gone = gone;
  edited(gone ? `${name(l, p)} is removed. Nothing is public until you publish.` : `${name(l, p)} is back.`);
  row(l, p, gone ? 'undo' : 'edit')?.focus();
}

// Dragged by its handle. The other rows are moved around it, so the dragged one stays in the page and keeps the pointer.
function drag(e, grip) {
  if (is.busy || e.button) return;
  e.preventDefault();
  const li = grip.closest('li'), ol = li.parentNode, l = byId(li.closest('.ho-list').id.slice(5)), p = l.items.find(i => i.uid === Number(li.dataset.uid));
  const mid = x => { const r = x.getBoundingClientRect(); return r.top + r.height / 2 };
  grip.setPointerCapture(e.pointerId);
  li.classList.add('lift');
  grip.onpointermove = m => {
    for (let x = li.previousElementSibling; x && m.clientY < mid(x); x = li.previousElementSibling) ol.insertBefore(x, li.nextElementSibling);
    for (let x = li.nextElementSibling; x && m.clientY > mid(x); x = li.nextElementSibling) ol.insertBefore(x, li);
  };
  grip.onpointerup = grip.onpointercancel = () => {
    grip.onpointermove = grip.onpointerup = grip.onpointercancel = null;
    li.classList.remove('lift');
    const order = [...ol.children].map(x => l.items.find(i => i.uid === Number(x.dataset.uid)));
    if (order.some((x, i) => x !== l.items[i])) {
      move(l, p, order.indexOf(p));
      row(l, p, 'grip')?.focus();
    }
  };
}

// Up and down one, or to the first or the last.
function key(e, grip) {
  if (!['ArrowUp', 'ArrowDown', 'Home', 'End'].includes(e.key) || is.busy) return;
  e.preventDefault();
  const li = grip.closest('li'), l = byId(li.closest('.ho-list').id.slice(5)), p = l.items.find(i => i.uid === Number(li.dataset.uid));
  const there = left(l), at = there.indexOf(p), to = {ArrowUp: at - 1, ArrowDown: at + 1, Home: 0, End: there.length - 1}[e.key];
  if (to < 0 || to >= there.length || to === at) return;
  move(l, p, l.items.indexOf(there[to]));
  row(l, p, 'grip')?.focus();
}

// ---- The box: one pick or verse ----

const F = id => $('ho-' + id);
const fresh = l => {
  if (isVerse(l)) return {surah: 1, ayah: 1};
  const first = left(l)[0] ?? l.own[0];
  return {surah: 1, kicker: first?.kicker ?? l.name, title: surah(1)[1], why: ''};
};

function openBox(l, p) {
  if (!p && left(l).length >= l.most) return say(`${l.name} is full: ${l.most} is the most. Remove one first.`, 'bad');
  const draft = structuredClone(p ? out(l, p) : fresh(l));
  now = {l, item: p, draft, start: text(draft), passage: !!draft.to, touched: new Set(p ? ['surah', 'from', 'to', 'ayah', 'kicker', 'title', 'why'] : [])};
  F('head').textContent = p ? (isVerse(l) ? 'Change this verse' : 'Change this pick') : isVerse(l) ? 'Add a verse' : 'Add a pick';
  F('done').textContent = p ? 'Done' : 'Add to the list';
  F('remove').hidden = F('move').hidden = !p;
  F('surah').value = whole(draft.surah, 114) ? draft.surah : 1;
  if (isVerse(l)) F('ayah').value = draft.ayah ?? '';
  F('from').value = draft.to ? draft.from : '';
  F('to').value = draft.to ? draft.to : '';
  for (const [k] of TEXTS) F(k).value = isVerse(l) ? '' : String(draft[k] ?? '');
  for (const e of $$('#ho-form [data-for]')) e.hidden = e.dataset.for === 'pick' ? isVerse(l) : e.dataset.for === 'verse' ? !isVerse(l) : false;
  F('card').hidden = isVerse(l);
  F('verse').hidden = !isVerse(l);
  drawBox();
  F('box').showModal();
  F('form').scrollTop = 0;
  F('head').focus();
}

// The fields, as a pick or a verse. Numbers that are not whole stay as typed, so they are said to be wrong.
function readBox() {
  const {l, draft} = now, n = id => F(id).value.trim() === '' ? NaN : Number(F(id).value);
  draft.surah = Number(F('surah').value);
  if (isVerse(l)) return draft.ayah = n('ayah'), draft;
  if (now.passage) Object.assign(draft, {from: n('from'), to: n('to')});
  else delete draft.from, delete draft.to;
  for (const [k] of TEXTS) draft[k] = F(k).value;
  return draft;
}

function drawBox() {
  const {l, item: p, draft, touched} = now, s = surah(whole(draft.surah, 114) ? draft.surah : 1), w = wrong(l, draft), there = left(l), at = there.indexOf(p);
  F('about').textContent = `${l.name}${p ? ` · number ${at + 1} of ${there.length}` : ` · it goes at the end, number ${there.length + 1} of ${there.length + 1}`}`;
  for (const b of F('span').children) b.ariaPressed = (b.dataset.is === 'passage') === now.passage;
  $$('#ho-form [data-for=passage]')[0].hidden = isVerse(l) || !now.passage;
  F('c-from').textContent = F('c-ayah').textContent = `1 to ${s[3]}`;
  F('from').max = F('to').max = F('ayah').max = s[3];
  for (const [k] of TEXTS) F('n-' + k).textContent = `${F(k).value.length} / ${LONGEST[k]}`;
  for (const k of ['from', 'to', 'ayah', ...TEXTS.map(t => t[0])]) {
    const mistake = touched.has(k) && w[k] || '';
    F('e-' + k).textContent = mistake;
    F(k).classList.toggle('bad', !!mistake);
    F(k).setAttribute('aria-invalid', !!mistake);
  }
  for (const b of F('move').children) b.disabled = b.dataset.step === '1' ? at >= there.length - 1 : at <= 0;

  // The card, as _MomentCard in home_screen.dart draws it.
  const [a, b] = ART[s[0] % 8], card = F('card');
  card.style.setProperty('--a', a);
  card.style.setProperty('--b', b);
  F('c-icon').setAttribute('href', `#i-k-${l.kind}`);
  F('c-kicker').textContent = tidy(draft.kicker);
  F('c-title').textContent = tidy(draft.title) || 'Title';
  F('c-title').classList.toggle('empty', !tidy(draft.title));
  F('c-ref').textContent = !w.from && !w.to ? ref(draft) : '';
  F('c-why').textContent = tidy(draft.why);
  F('v-ref').textContent = `${s[1]} · ${s[0]}:${whole(draft.ayah, s[3]) ? draft.ayah : '…'}`;
  F('v-ar').textContent = s[2];
}

// What was typed goes in the list, if it is right.
function done() {
  const {l, item: p} = now, draft = readBox(), w = wrong(l, draft);
  for (const k of Object.keys(w)) now.touched.add(k);
  drawBox();
  const first = Object.keys(w)[0];
  if (first) return F(first).focus();
  const clean = out(l, isVerse(l) ? draft : {...draft, ...Object.fromEntries(TEXTS.map(([k]) => [k, tidy(draft[k])]))});
  if (p) {
    for (const k of ['from', 'to']) delete p[k];
    Object.assign(p, clean);
  } else {
    l.items.push(item(clean));
  }
  const added = !p, mine = added ? l.items.at(-1) : p;
  now = null;
  F('box').close();
  edited(added ? `${name(l, mine)} is added at the end of ${l.name}.` : '');
  if (added) say(`Added at the end of ${l.name}. Press “Publish changes” to show it in the app.`, 'good');
  row(l, mine, 'edit')?.focus();
}

function closed() {
  if (!now) return;
  const {l, item: p} = now;
  now = null;
  draw();
  (p ? row(l, p, p.gone ? 'undo' : 'edit') : $(`ho-l-${l.id}`)?.querySelector('[data-do=add]'))?.focus();
}

// The way back closes it too, or the page behind it could not be used.
addEventListener('popstate', () => $('ho-box')?.close());

// ---- What app.js calls ----

export const unsaved = () => changed() || !!(ready && now && $('ho-box')?.open && text(readBox()) !== now.start);

export function start() {
  lists = [];
  saved = {};
  shown = '';
  ready = false;
  now = null;
  $('ho-publish').onclick = publish;
  F('surah').replaceChildren(...fire.surahs.map(([n, name]) => new Option(`${n}. ${name}`, n)));
  $('ho-chips').onclick = e => {
    const b = e.target.closest('button');
    if (!b) return;
    shown = b.dataset.group;
    draw();
    $('ho-chips').querySelector('[aria-pressed=true]').focus();
  };
  $('ho-lists').onclick = e => {
    const b = e.target.closest('[data-do], [data-use]');
    if (!b || is.busy) return;
    const l = byId(b.closest('.ho-list').id.slice(5)), p = l.items.find(i => i.uid === Number(b.closest('li')?.dataset.uid));
    if (b.dataset.use) return use(l, b.dataset.use === 'ours');
    if (b.dataset.do === 'add') openBox(l, null);
    if (b.dataset.do === 'edit') openBox(l, p);
    if (b.dataset.do === 'undo') remove(l, p, false);
  };
  $('ho-lists').onpointerdown = e => { const g = e.target.closest('[data-do=grip]'); if (g) drag(e, g) };
  $('ho-lists').onkeydown = e => { const g = e.target.closest('[data-do=grip]'); if (g) key(e, g) };

  F('form').onsubmit = e => (e.preventDefault(), done());
  F('form').oninput = e => {
    const k = e.target.id.slice(3), before = now.draft.surah;
    readBox();
    // A title that was the surah's name follows the surah.
    if (k === 'surah' && F('title').value === surah(before)?.[1]) F('title').value = now.draft.title = surah(now.draft.surah)[1];
    drawBox();
  };
  F('form').addEventListener('change', e => (now.touched.add(e.target.id.slice(3)), drawBox()));
  F('span').onclick = e => {
    const b = e.target.closest('[data-is]');
    if (!b || (b.dataset.is === 'passage') === now.passage) return;
    now.passage = !now.passage;
    if (now.passage && !F('from').value) F('from').value = F('to').value = 1;
    readBox();
    drawBox();
  };
  F('move').onclick = e => {
    const step = e.target.closest('[data-step]')?.dataset.step, {l, item: p} = now ?? {};
    if (!step || !p) return;
    const there = left(l), to = step === 'first' ? there[0] : there[there.indexOf(p) + Number(step)];
    move(l, p, l.items.indexOf(to));
    drawBox();
  };
  F('remove').onclick = () => {
    const {l, item: p} = now;
    now = null;
    F('box').close();
    remove(l, p, true);
  };
  F('cancel').onclick = () => F('box').close();
  F('box').onclose = closed;
  F('box').onclick = e => { if (e.target === F('box') && now?.item && text(readBox()) === now.start) F('box').close() }; // beside it
}

// `again` is there for "Load the latest": then what was changed here goes. Else it stays while other pages are looked at.
export async function open(again) {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('ho-body') || $('home').hidden || !again && changed()) return;
  if (!await run('Loading…', '', load, {retry: true}) || !$('ho-body')) return;
  $('ho-body').hidden = $('ho-publish').hidden = false;
  draw();
}

// The Analytics page: everything the app measures, for people who are not analysts. What is asked of Google is in
// analytics-google.js, the drawing in analytics-charts.js, and the made-up numbers in analytics-example.js.

import {$, WHY, ask, connectGoogle, connected, fire, run, say, setState, why} from '../common.js';
import {WEEKS, ago, create, load as loadFrom, missing, open as openProperty, todayIn} from './analytics-google.js';
import {bars, between, count, crashFree, dayName, h, hourSpan, icon, lines, share, table, time, wait, week} from './analytics-charts.js';
import {example, names as exampleTitles} from './analytics-example.js';

export const html = `<div class="ph"><div><h1 tabindex="-1">Analytics</h1><p id="an-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa" id="an-controls" hidden><div class="seg" role="group" aria-label="Period"><button type="button" data-days="7">7 days</button><button type="button" data-days="28">28 days</button><button type="button" data-days="90">90 days</button></div>
<button type="button" class="btn line" id="an-refresh"><svg class="i s18" aria-hidden="true"><use href="#i-refresh"/></svg><span>Refresh</span></button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<div id="an-example" hidden><b>Example numbers, not real</b><button type="button" class="btn line sm" id="an-close">Close example</button></div>
<div id="an-note" role="status"></div>
<div id="an-body"></div>`;

WHY['analytics/editor'] = 'This account may look at Google Analytics but not change it. It needs the role Editor there, or let the main account press this button.';

let range, measure, at, got, weeks, shown, isExample, names, titles, turn;
// at: our property. got: what was loaded, by range. weeks: who came back, the same for every range. shown: what is on the
// page. turn: goes up with each load, so an answer that comes too late is left alone.

export function start() {
  Object.assign(made, {ids: new Set()});
  [range, measure, at, got, weeks, shown, isExample, names, titles] = [28, 'people', null, new Map(), null, null, false, null, {}];
  turn = (turn ?? 0) + 1;
  for (const b of document.querySelectorAll('#an-controls [data-days]')) b.onclick = () => {
    if (range === +b.dataset.days) return;
    range = +b.dataset.days;
    isExample ? showExample() : load();
  };
  $('an-refresh').onclick = () => load(true);
  $('an-close').onclick = () => { isExample = false; $('an-example').hidden = true; shown = null; open(); $('analytics').querySelector('h1').focus() };
  press();
}

export function open() {
  if (isExample) return;
  if (shown) return Date.now() - shown.at > 30 * 60e3 && connected('analytics.readonly') ? load(true) : undefined;
  connected('analytics.readonly') ? load() : notConnected();
}

function press() {
  for (const b of document.querySelectorAll('#an-controls [data-days]')) b.setAttribute('aria-pressed', +b.dataset.days === range);
}

// ---- Loading ----

const made = {ids: null}; // fields switched on here that Google's list does not have yet
const clock = ms => new Date(ms).toLocaleTimeString('en-GB', {hour: 'numeric', minute: '2-digit', hourCycle: 'h12'});
const hasNumbers = parts => parts.totals.error || parts.totals.rows.some(r => r.activeUsers);

function busy(on) {
  $('analytics').setAttribute('aria-busy', on);
  $('an-refresh').disabled = on;
  $('an-refresh').lastElementChild.textContent = on ? 'Loading…' : 'Refresh';
}

async function load(fresh) {
  const me = ++turn, late = () => me !== turn || !$('an-body'); // no page any more: signed out meanwhile
  press();
  $('an-note').replaceChildren();
  $('an-controls').hidden = $('an-refresh').hidden = false;
  busy(true);
  if (!shown) skeleton();
  try {
    if (fresh || !at) {
      names ??= await fetch('/gen/names.json').then(r => r.json()).catch(() => ({}));
      const [found, live] = await Promise.all([openProperty(), fire.fs.getDoc(fire.fs.doc(fire.db, 'board', 'live')).catch(() => null)]);
      if (late()) return;
      if (!found) return noAccess();
      at = found;
      const notice = live?.data()?.notice;
      if (notice) titles = {[notice.id]: notice.en.title};
      got.clear();
      weeks = null;
    }
    let one = got.get(range);
    if (!one) {
      one = {range, at: Date.now(), today: todayIn(at.zone), zone: at.zone, parts: {...weeks}, lack: missing(at.fields).filter(d => !made.ids.has(d.id)), titles, names};
      got.set(range, one);
      one.done = loadFrom(at, range, {weeks: !weeks, goOn: hasNumbers, tell(answers) {
        Object.assign(one.parts, answers);
        // The first time, each section comes as soon as it is there. After that the old numbers stay until all are.
        if (!shown && got.get(range) === one && !late() && hasNumbers(one.parts)) draw(one);
      }});
    }
    await one.done;
    if (late()) return;
    const back = WEEKS.map((w, i) => ['week' + i, one.parts['week' + i]]);
    if (back.every(([, a]) => a?.rows)) weeks = Object.fromEntries(back);
    shown = one;
    $('an-note').replaceChildren();
    hasNumbers(one.parts) ? draw(one) : noNumbers(one);
    state(one);
  } catch (e) {
    got.delete(range);
    if (!late()) failed(e);
  } finally {
    if (!late()) busy(false);
  }
}

function state({parts, at: loaded}) {
  const n = parts.now.rows?.[0]?.activeUsers ?? 0;
  setState('an-state', n ? 'ok' : '', parts.now.error ? 'Loaded' : `Right now: ${count(n)} ${n === 1 ? 'person' : 'people'}`, parts.now.error ? `At ${clock(loaded)}` : `In the last 30 minutes. Loaded at ${clock(loaded)}`);
}

// ---- When there are no numbers to show ----

const p = (...text) => h('p', {}, ...text);
const button = (text, onclick, kind = 'line') => h('button', {type: 'button', class: 'btn ' + kind, onclick}, text);
const away = (text, href) => h('a', {class: 'btn line', href, target: '_blank', rel: 'noopener'}, icon('out', 's18'), text);
const seeExample = () => button('See example numbers', () => { showExample(); $('analytics').querySelector('h1').focus() });

function plain(title, text, buttons, {controls = false} = {}) {
  $('an-controls').hidden = !controls;
  if (!controls) $('an-state').hidden = true;
  $('an-body').replaceChildren(h('div', {class: 'an-card an-plain'}, h('h2', {}, title), text, h('div', {class: 'an-buttons'}, buttons)));
}

function notConnected() {
  shown = null;
  plain('Connect Google Analytics', [
    p('The numbers are in Google Analytics. Connect, and this page can read them for an hour. It cannot change anything there.'),
    p('Google may show “Google hasn’t verified this app”. That is normal: this page is private and only for us. Press Advanced, then “Go to …”, and leave the box ticked.'),
  ], [button('Connect Google Analytics', connect, 'gold2'), seeExample()]);
}

function noAccess() {
  shown = null;
  plain('This account cannot see the statistics', [
    p('You are signed in as ', h('b', {}, fire.auth.currentUser.email), '. Google Analytics shows this account no property with the One Verse app in it.'),
    h('ol', {}, ['Someone who can see it opens Google Analytics and presses Admin.', 'There: Property access management, the plus sign, Add users.', 'They write your email address, choose the role Viewer and press Add.'].map(t => h('li', {}, t))),
  ], [button('Try again', () => load(true), 'gold2'), away('Open Google Analytics', 'https://analytics.google.com/analytics/web/'), seeExample()]);
}

function twoFit(names) {
  shown = null;
  plain('The app is in more than one place', [
    p('Google Analytics has the One Verse app in more than one property: ', h('b', {}, names.join(', ')), '. Only one of them gets the app’s numbers now, so this page shows none rather than the wrong ones.'),
    h('ol', {}, ['Firebase says which one is right: Project settings, Integrations, Google Analytics.', 'In Google Analytics, open the other one, not the one Firebase names. Press Admin, then Data streams, and delete the One Verse app there.', 'Come back and press Try again.'].map(t => h('li', {}, t))),
  ], [button('Try again', () => load(true), 'gold2'), away('Open Firebase', `https://console.firebase.google.com/project/${encodeURIComponent(fire.project)}/settings/integrations`), away('Open Google Analytics', 'https://analytics.google.com/analytics/web/'), seeExample()]);
}

function servicesOff() {
  shown = null;
  const service = (text, id) => away(text, `https://console.cloud.google.com/apis/library/${id}.googleapis.com?project=${encodeURIComponent(fire.project)}`);
  plain('Two free Google services must be switched on once', [
    p('This page asks Google for the numbers through them. Open each one, press Enable, wait a minute, then press Try again.'),
    h('div', {class: 'an-buttons'}, service('Google Analytics Data API', 'analyticsdata'), service('Google Analytics Admin API', 'analyticsadmin')),
  ], [button('Try again', () => load(true), 'gold2'), seeExample()]);
}

function noNumbers(one) {
  const n = one.parts.now.rows?.[0]?.activeUsers ?? 0, other = [...got.values()].some(o => o !== one && o.parts.totals && hasNumbers(o.parts));
  plain(other ? `No numbers in these ${one.range} days` : 'No numbers yet', other ? p('Choose a longer period at the top of the page.') : [
    p('The connection works. There is nothing to show because the app in Google Play does not send statistics yet.'),
    p(n ? 'Someone is using a version that does, so the first numbers should be here in a day or two.' : 'The first numbers come after the next release, a day or two after people get it.'),
  ], [seeExample()], {controls: true});
  $('an-body').prepend(...switchOnBox(one));
}

function failed(e) {
  if (e.code === 'google/off') return servicesOff();
  if (e.code === 'google/denied') return noAccess();
  if (e.code === 'analytics/two') return twoFit(e.names);
  const again = ['google/sign-in', 'google/scope'].includes(e.code);
  if (shown) {
    range = shown.range;
    press();
    // What is on the page stays.
    return $('an-note').replaceChildren(h('div', {class: 'an-alert'}, p(again ? 'The connection to Google has run out. It lasts an hour. ' : why(e) + ' ', `These are the numbers from ${clock(shown.at)}.`),
      again ? button('Connect again', connect, 'line sm') : button('Try again', () => load(true), 'line sm')));
  }
  if (again) {
    notConnected();
    if (e.code === 'google/scope') $('an-body').firstChild.children[0].after(h('p', {class: 'err'}, why(e)));
    return;
  }
  plain('The numbers could not load', p(why(e)), [button('Try again', () => load(true), 'gold2'), seeExample()]);
}

async function connect() {
  if (!await run('Waiting for Google…', '', () => connectGoogle('analytics.readonly'))) return;
  $('analytics').querySelector('h1').focus();
  load(true);
}

function showExample() {
  isExample = true;
  turn++;
  busy(false);
  press();
  say();
  $('an-note').replaceChildren();
  $('an-example').hidden = false;
  $('an-controls').hidden = false;
  $('an-refresh').hidden = true;
  const today = todayIn('Asia/Karachi');
  shown = null;
  const one = {range, at: Date.now(), today, zone: 'Asia/Karachi', parts: example(range, today), lack: [], titles: exampleTitles, names: names ?? {}};
  draw(one);
  setState('an-state', 'wait', 'Example', 'Right now: 37 people in the last 30 minutes');
  names ?? fetch('/gen/names.json').then(r => r.json()).then(n => { names = n; if (isExample) showExample() }, () => { names = {} });
}

// ---- Fields that are not switched on in Google Analytics ----

function switchOnBox({lack}) {
  return !lack.length ? [] : [h('div', {class: 'an-card an-switch'}, h('div', {}, h('h2', {}, 'Some reports are not switched on yet'),
    p('Google keeps details, such as which surah or which reciter, only after each one is switched on. This is done once and changes nothing in the app. Google fills them from that day on, not for earlier days.')),
  button('Switch them on', switchOn, 'gold2'))];
}

async function switchOn() {
  const {lack} = shown;
  if (!await ask('Switch on these reports?', `This adds ${lack.length} fields to One Verse in Google Analytics. Google may ask you for one more permission, to change settings there.`, 'Switch on')) return;
  let done = 0;
  const ok = await run('Waiting for Google…', 'Switched on. The first numbers are here in a day or two.', async () => {
    if (!connected('analytics.edit')) await connectGoogle('analytics.edit');
    await create(at.property, lack, n => { done = n; say(`Switched on ${n} of ${lack.length}…`) })
      .catch(e => { throw e.code === 'google/denied' ? Object.assign(e, {code: 'analytics/editor'}) : e });
  });
  for (const d of lack.slice(0, done)) made.ids.add(d.id);
  if (ok) $('analytics').querySelector('h1').focus();
  if (done) load(true);
}

// ---- The sections ----

const OTHER = {'(not set)': 'Not known', '(other)': 'All others', '': 'Not known'};
const words = id => { const t = id.replace(/_/g, ' ').replace(/([a-z])([A-Z])/g, (_, a, b) => `${a} ${b.toLowerCase()}`).trim(); return t && t[0].toUpperCase() + t.slice(1) };
const LANGUAGE = new Intl.DisplayNames('en', {type: 'language', fallback: 'none'});
const languageOf = id => { try { return LANGUAGE.of(id.split('.')[0]) } catch { return '' } };
const NAMES = {
  reciter: (id, one) => one.names.reciters?.[id] ?? words(id.replace(/^\w+\./, '')),
  translation(id, one) {
    const name = one.names.translations?.[id] ?? words(id.replace(/^\w+\./, '')), language = languageOf(id);
    return language && language !== name ? `${name} (${language})` : name;
  },
  surah: id => { const s = fire.surahs[id - 1]; return s ? `${s[0]}. ${s[1]}` : id },
  notice: (id, one) => one.titles[id] ?? `Notice ${id}`,
  operatingSystemVersion: id => `Android ${id}`,
  background: {colour: 'Plain colour', video: 'Moving video'},
  listen_mode: {arabic: 'Arabic', arabicTranslation: 'Arabic + translation', translation: 'Translation only'},
  play_source: {saved: 'Saved on the phone', online: 'Online'},
  script: {hafs: 'Madani', indopak: 'IndoPak', tajweed: 'Tajweed colours', uthmani: 'Uthmani', simple: 'Simple'},
  theme: {system: 'Same as the phone', light: 'Light', dark: 'Dark'},
  format: {image: 'Picture', video: 'Video', audio: 'Audio', text: 'Text'},
  to: {status: 'WhatsApp Status', share: 'Another app', save: 'Saved on the phone'},
  unifiedScreenName: {listen_player: 'Player', listen_list: 'Player, ayah list', listen_focus: 'Player, one ayah', share_studio: 'Share', playlist_edit: 'Edit a playlist'},
  setting: {},
  state: {running: 'Started or went on', waitingForNetwork: 'Waited for Wi-Fi', paused: 'Paused', done: 'Finished'},
};
NAMES.screen = NAMES.unifiedScreenName;
const nameOf = (field, id, one) => OTHER[id] ?? (typeof NAMES[field] === 'function' ? NAMES[field](id, one) : NAMES[field] ? NAMES[field][id] ?? words(id) : id);

const total = (rows, key) => rows.reduce((t, r) => t + r[key], 0);
// Adds up `rows` by `field`: [{id, name, …the sums}], the largest `value` first and what has no name last.
function sums(rows, field, value, one, naming = (r => nameOf(field, r[field], one))) {
  const by = new Map();
  for (const r of rows) {
    const name = naming(r), s = by.get(name) ?? {id: r[field], name};
    for (const [k, v] of Object.entries(r)) if (typeof v === 'number') s[k] = (s[k] ?? 0) + v;
    by.set(name, s);
  }
  return [...by.values()].filter(s => s[value]).sort((a, b) => (a.id in OTHER) - (b.id in OTHER) || b[value] - a[value]);
}

const EMPTY = 'No numbers in this period.';
// One card. `keys`: the reports it needs; draw(...rows of each) gives what goes in it, or nothing when there is nothing.
function card(one, title, about, keys, draw, kind = '') {
  const parts = [keys].flat().map(k => one.parts[k]), bad = parts.find(a => a.error)?.error;
  let inside = parts.some(a => a.missing) ? p(one.lack.length ? 'Not switched on yet. The button is at the top of this page.' : 'Switched on. The first numbers are here in a day or two.')
    : bad ? p(bad.code === 'google/INVALID_ARGUMENT' ? `Google did not accept this question: ${bad.message}` : `This part could not load. ${why(bad)}`) : draw(...parts.map(a => a.rows));
  if (!inside || Array.isArray(inside) && !inside.some(Boolean)) inside = p(EMPTY);
  return h('div', {class: `an-card ${kind}`}, h('h3', {}, title), about && h('p', {class: 'an-about'}, about), h('div', {class: inside.tagName === 'P' ? 'an-none' : null}, inside));
}
// The usual card: names with bars. `whole`: also writes how much of it each one is.
const list = (one, title, about, key, field, value, format, {whole, kind, naming, pick = r => r, more} = {}) => card(one, title, about, key, rows => {
  const all = sums(pick(rows), field, value, one, naming), of = whole === true ? total(all, value) : whole;
  return all.length && bars(all.map(r => ({name: r.name, value: r[value], more: more ? more(r) : of && share(r[value], of)})), format);
}, kind);
const times = (n, one, many = one + 's') => `${count(n)} ${Math.round(n) === 1 ? one : many}`;

const everyone = one => one.parts.totals.rows?.find(r => r.dateRange === 'now')?.activeUsers ?? 0;

// Every day of the period, also those Google has no row for. `back`: of the period before.
const daysOf = (one, back) => Array.from({length: one.range}, (_, i) => ago(one.today, one.range - i + (back ? one.range : 0)));
function perDay(one, key, value, back, pick = () => true) {
  const by = new Map();
  for (const r of one.parts[key].rows ?? []) if (r.dateRange === (back ? 'before' : 'now') && pick(r)) by.set(r.date, r[value]);
  return daysOf(one, back).map(d => by.get(d.replaceAll('-', '')) ?? null);
}
const whole = list => list.reduce((a, b) => a + (b ?? 0), 0);
const MEASURES = {
  people: ['People', 'People who used the app each day', (one, back) => perDay(one, 'days', 'activeUsers', back), count],
  fresh: ['New people', 'People who opened the app for the first time', (one, back) => perDay(one, 'days', 'newUsers', back), count],
  hours: ['Hours', 'Hours listened each day', (one, back) => perDay(one, 'heard', 'eventValue', back, r => r.eventName === 'listened').map(v => v && v / 3600), v => time(v * 3600)],
  plays: ['Recitations', 'Recitations started each day', (one, back) => perDay(one, 'heard', 'eventCount', back, r => r.eventName === 'recitation_start'), count],
};

// How `now` compares. `base`: how many people or things the older number is made of; under 20 a percentage says nothing.
function change(now, before, format, base = before) {
  if (!base) return h('small', {}, 'Nothing before to compare with');
  const by = now / before - 1, up = by > 0;
  if (format(now) === format(before)) return h('small', {}, 'The same as before');
  const from = base < 20 || format === crashFree || Math.abs(by) < .005 ? `from ${format(before)}` : by >= 2 ? `${(by + 1).toFixed(1)} times, from ${format(before)}` : `${Math.max(1, Math.round(100 * Math.abs(by)))}%, from ${format(before)}`;
  return h('small', {class: up ? 'an-more' : 'an-less'}, icon(up ? 'up' : 'down'), h('span', {}, `${up ? 'Up' : 'Down'} ${from}`));
}

function keyNumbers(one) {
  const {totals, days, heard} = one.parts, [now = {}, before = {}] = ['now', 'before'].map(k => totals.rows?.find(r => r.dateRange === k)), sum = (m, back) => whole(MEASURES[m][2](one, back));
  const each = back => { const n = whole(perDay(one, 'days', 'activeUsers', back)); return n ? whole(perDay(one, 'days', 'userEngagementDuration', back)) / n : 0 };
  const tile = (part, name, about, value, older, format, base) => h('div', {}, h('dt', {}, name), h('dd', {}, h('b', {}, part.error ? '–' : format(value)), part.error ? h('small', {}, why(part.error)) : change(value, older, format, base), about && h('small', {class: 'an-what'}, about)));
  const used = now.activeUsers ?? 0, was = before.activeUsers ?? 0;
  return [h('dl', {class: 'an-keys'},
    tile(totals, 'People who used the app', '', used, was, count),
    tile(totals, 'New people', 'Opened it for the first time', now.newUsers ?? 0, before.newUsers ?? 0, count),
    tile(heard, 'Hours listened', '', sum('hours') * 3600, sum('hours', true) * 3600, time, was),
    tile(heard, 'Recitations started', '', sum('plays'), sum('plays', true), count),
    tile(days, 'Time in the app', 'Per person, on a day they use it. Listening with the screen off is not in it', each(), each(true), time, was),
    tile(totals, 'People without a crash', 'The app never stopped by itself for them', now.crashFreeUsersRate ?? 1, before.crashFreeUsersRate ?? 1, crashFree, was))];
}

function overTime(one) {
  const chart = h('div'), pick = h('div', {class: 'seg', role: 'group', 'aria-label': 'What the chart shows'}, Object.entries(MEASURES).map(([k, [name]]) => h('button', {type: 'button', onclick() { measure = k; put() }}, name)));
  const about = h('p', {class: 'an-about'});
  const put = () => {
    const [, title, get, format] = MEASURES[measure], now = get(one), before = get(one, true), older = before.some(Boolean);
    for (const [i, k] of Object.keys(MEASURES).entries()) pick.children[i].setAttribute('aria-pressed', k === measure);
    about.textContent = title;
    chart.replaceChildren(one.parts[measure === 'hours' || measure === 'plays' ? 'heard' : 'days'].error ? h('p', {class: 'an-none'}, 'This part could not load. Press Refresh.') : dayLines(one, title, now, format,
      older && {label: `The ${one.range} days before`, values: before.map(v => v ?? 0), faint: true, after: ' in the period before'}));
  };
  put();
  return [h('div', {class: 'an-card'}, h('div', {class: 'an-head'}, about, pick), chart)];
}
const dayLines = (one, title, now, format, before, more) => lines(title, {
  names: daysOf(one).map(d => dayName(d, {weekday: 'short', day: 'numeric', month: 'short'})), ticks: daysOf(one).map(d => dayName(d)),
  lines: [{label: `These ${one.range} days`, values: more ? now : now.map(v => v ?? 0)}, before].filter(Boolean), format, ...more,
});

function listening(one) {
  const heard = (title, key, field) => card(one, title, 'By hours listened', key, rows => {
    const n = r => r.eventName === 'recitation_start' ? r.eventCount : 0;
    const all = sums(rows.map(r => ({[field]: r[field], seconds: r.eventValue, starts: n(r)})), field, 'seconds', one);
    return all.length && bars(all.map(r => ({name: r.name, value: r.seconds, more: times(r.starts, 'recitation')})), time);
  });
  return [
    heard('Reciters', 'reciters', 'reciter'),
    heard('Surahs', 'surahs', 'surah'),
    list(one, 'What they listen to', 'By hours listened', 'modes', 'listen_mode', 'eventValue', time, {whole: true}),
    list(one, 'Saved or online', 'Recitations played from the phone, or over the internet', 'sources', 'play_source', 'eventCount', count, {whole: true}),
    card(one, 'When they listen', `Hours listened in these ${one.range} days, by day and hour`, 'hours', rows => {
      const values = Array(168).fill(0);
      for (const r of rows) values[(+r.dayOfWeek + 6) % 7 * 24 + +r.hour] += r.eventValue;
      const most = Math.max(...values);
      return most && [h('p', {class: 'an-say'}, 'Busiest: ', h('b', {}, hourSpan(values.indexOf(most)))), week('Hours listened by day and hour', values, time),
        h('p', {class: 'an-foot'}, `The times are in the time zone of the Google Analytics property, ${one.zone.replaceAll('_', ' ')}, not in each person’s own.`)];
    }, 'an-wide'),
  ];
}

function comeBack(one) {
  return card(one, 'How many come back', 'Of 100 people who open the app for the first time, how many use it again on a later day', WEEKS.map((w, i) => 'week' + i), (...all) => {
    const groups = WEEKS.map((w, i) => {
      const size = new Map(all[i].map(r => [r.cohort, r.cohortTotalUsers])), back = Array(29).fill(0);
      for (const r of all[i]) back[+r.cohortNthDay] += r.cohortActiveUsers;
      return {...w, size: [...size.values()].reduce((a, b) => a + b, 0), back};
    });
    const rate = n => { const g = groups.filter(g => g.last >= n), size = total(g, 'size'); return size ? g.reduce((t, g) => t + g.back[n], 0) / size : null };
    const curve = Array.from({length: 28}, (_, i) => rate(i + 1)), percent = v => share(v, 1);
    if (!groups.some(g => g.size)) return null;
    const cell = (g, n) => g.last < n ? 'Not yet' : g.size < 20 ? 'Too few' : percent(g.back[n] / g.size);
    return [h('dl', {class: 'an-three'}, [[1, 'The next day'], [7, 'After 7 days'], [28, 'After 28 days']].map(([n, t]) => h('div', {}, h('dt', {}, t), h('dd', {}, h('b', {}, curve[n - 1] == null ? 'Not yet' : percent(curve[n - 1])))))),
      curve.some(v => v != null) && lines('How many come back, by day', {names: curve.map((_, i) => `Day ${i + 1}`), ticks: curve.map((_, i) => `Day ${i + 1}`), marks: [0, 6, 13, 20, 27],
        lines: [{label: 'Came back', values: curve.map(v => v == null ? null : 100 * v), after: ' came back'}], format: v => percent(v / 100), axis: v => `${v}%`, whole: true}),
      h('h4', {}, 'By the week they first opened it'),
      table('How many come back, by the week they first opened the app', ['First opened', 'New people', 'Day 1', 'Day 7', 'Day 14', 'Day 28'],
        [...groups].reverse().map(g => [`${dayName(ago(one.today, g.oldest))} to ${dayName(ago(one.today, g.newest))}`, count(g.size), ...[1, 7, 14, 28].map(n => cell(g, n))]))];
  }, 'an-wide');
}

function whoTheyAre(one) {
  const all = everyone(one), of = {whole: all};
  return [
    list(one, 'Countries', 'By internet address. In Europe and the UK only people who said yes to statistics are counted', 'countries', 'country', 'activeUsers', count, of),
    list(one, 'Phone language', '', 'languages', 'language', 'activeUsers', count, of),
    comeBack(one),
    list(one, 'Phones', '', 'phones', 'mobileDeviceMarketingName', 'activeUsers', count, {...of, naming: r => r.mobileDeviceMarketingName in OTHER ? OTHER[r.mobileDeviceMarketingName]
      : r.mobileDeviceBranding in OTHER || r.mobileDeviceMarketingName.startsWith(r.mobileDeviceBranding) ? r.mobileDeviceMarketingName : `${r.mobileDeviceBranding} ${r.mobileDeviceMarketingName}`}),
    h('div', {class: 'an-stack'}, list(one, 'App version', '', 'versions', 'appVersion', 'activeUsers', count, of), list(one, 'Android version', '', 'systems', 'operatingSystemVersion', 'activeUsers', count, of)),
  ];
}

function whatTheyUse(one) {
  const all = everyone(one), of = {whole: all}, made = r => r.eventName === 'share_made', got = r => r.eventName === 'download_done', happened = name => one.parts.events.rows?.find(r => r.eventName === name)?.eventCount ?? 0;
  const surahs = (title, about, pick) => list(one, title, about, 'kept', 'surah', 'eventCount', count, {pick: rows => rows.filter(pick)});
  return [
    list(one, 'Screens', 'How often each was opened, and by how many people', 'screens', 'unifiedScreenName', 'screenPageViews', count, {more: r => times(r.activeUsers, 'person', 'people')}),
    card(one, 'Buttons', 'How often each was tapped, and where it is', 'buttons', rows => {
      const where = new Map();
      for (const r of [...rows].sort((a, b) => b.eventCount - a.eventCount)) if (!(r.screen in OTHER)) where.set(r.button, [...where.get(r.button) ?? [], nameOf('screen', r.screen, one)]);
      const all = sums(rows, 'button', 'eventCount', one);
      return all.length && bars(all.map(r => { const w = where.get(r.id) ?? []; return {name: r.name, value: r.eventCount, more: w.length > 2 ? `${w[0]} and ${w.length - 1} more` : w.join(' and ')} }), count);
    }),
    list(one, 'Translation', 'The one people have chosen', 'translations', 'translation', 'activeUsers', count, of),
    h('div', {class: 'an-stack'}, list(one, 'Arabic script', '', 'scripts', 'script', 'activeUsers', count, of), list(one, 'Theme', '', 'themes', 'theme', 'activeUsers', count, of)),
    list(one, 'What people change', 'How often a setting was changed to this', 'changes', 'setting', 'eventCount', count, {naming: r => OTHER[r.setting] ?? `${r.setting === 'listen_mode' ? 'Listening' : words(r.setting)}${r.choice in OTHER ? '' : ': ' + nameOf(r.setting, r.choice, one)}`}),
    card(one, 'Sharing', '', 'shares', rows => {
      const good = rows.filter(made), n = total(good, 'eventCount'), bad = total(rows.filter(r => !made(r)), 'eventCount'), ayahs = total(good, 'ayahs') / n;
      const part = (title, field) => [h('h4', {}, title), bars(sums(good, field, 'eventCount', one).map(r => ({name: r.name, value: r.eventCount, more: share(r.eventCount, n)})), count)];
      return n + bad && [h('p', {class: 'an-say'}, h('b', {}, `${count(n)} shared`), `, ${bad ? count(bad) : 'none'} failed${ayahs ? `. ${ayahs.toFixed(1)} ayahs each time` : ''}`), ...n ? [...part('What', 'format'), ...part('Where to', 'to')] : []];
    }),
    surahs('Surahs shared most', 'Times shared', made),
    surahs('Surahs saved most', 'Times saved for listening offline', got),
    card(one, 'Saved by reciter', 'Surahs saved for listening offline', 'saves', rows => {
      const all = sums(rows, 'reciter', 'eventCount', one), mb = total(rows, 'megabytes');
      return all.length && [h('p', {class: 'an-say'}, h('b', {}, times(happened('download_done') || total(all, 'eventCount'), 'surah')), mb ? `, ${mb < 1000 ? `${count(mb)} MB` : `${(mb / 1024).toFixed(1)} GB`}` : ''), bars(all.map(r => ({name: r.name, value: r.eventCount})), count)];
    }),
    h('div', {class: 'an-stack'}, card(one, 'Complete Quran', 'All 114 surahs saved in one go', 'quran', rows => {
      const all = sums(rows, 'state', 'eventCount', one), order = ['running', 'waitingForNetwork', 'paused', 'done'];
      return all.length && bars(order.map(id => all.find(r => r.id === id) ?? {name: NAMES.state[id], eventCount: 0}).map(r => ({name: r.name, value: r.eventCount})), count);
    }), list(one, 'Behind shared videos', '', 'behind', 'background', 'eventCount', count, {whole: true, pick: rows => rows.filter(r => !(r.background in OTHER))})), // the other formats have none
  ];
}

function notices(one) {
  const step = (rows, id) => rows.filter(r => r.step === id).reduce((t, r) => t + r.eventCount, 0);
  return [
    card(one, 'Notices on Home', 'Each phone counts as shown once', 'notices', rows => {
      const ids = [...new Set(rows.map(r => r.notice))].filter(id => !(id in OTHER)).map(id => rows.filter(r => r.notice === id)).sort((a, b) => step(b, 'shown') - step(a, 'shown'));
      const part = (rows, id) => { const n = step(rows, id), of = step(rows, 'shown'); return of ? `${count(n)} (${share(n, of)})` : count(n) };
      return ids.length && table('Notices on Home', ['Notice', 'Shown', 'Tapped', 'Closed'], ids.map(rows => [nameOf('notice', rows[0].notice, one), count(step(rows, 'shown')), part(rows, 'tap'), part(rows, 'closed')]));
    }, 'an-wide'),
    // Firebase counts these by itself: _receive with the app closed, _foreground with it open.
    card(one, 'Notifications', 'What came of those sent from this panel, on phones that send statistics', 'events', rows => {
      const n = (...names) => total(rows.filter(r => names.includes(r.eventName)), 'eventCount'), came = n('notification_receive', 'notification_foreground'), opened = n('notification_open'), closed = n('notification_dismiss');
      return came + opened + closed && bars([['Arrived', came], ['Opened', opened], ['Swiped away', closed]].map(([name, value], i) => ({name, value, more: i && came ? share(value, came) : ''})), count);
    }),
    card(one, 'Update reminder on Home', 'From seeing it to having the new version', 'updates', rows => {
      const seen = step(rows, 'shown');
      return total(rows, 'eventCount') && bars([['shown', 'Shown'], ['update', 'Tapped Update'], ['downloaded', 'New version downloaded'], ['restart', 'Restarted with it'], ['later', 'Tapped Later'], ['store', 'Went to Google Play'], ['failed', 'Failed']]
        .map(([id, name]) => ({name, value: step(rows, id), more: id !== 'shown' && seen ? share(step(rows, id), seen) : ''})), count);
    }),
  ];
}

function health(one) {
  const free = perDay(one, 'days', 'crashFreeUsersRate').map(v => v == null ? null : 100 * v), site = `https://console.firebase.google.com/project/${encodeURIComponent(fire.project)}/`;
  const title = 'People without a crash, each day', average = rows => { const n = total(rows, 'load_ms_count'); return n ? total(rows, 'load_ms') / n : 0 };
  return [
    card(one, title, 'The line should stay close to 100%', 'days', () => free.some(v => v != null) && dayLines(one, title, free, v => crashFree(v / 100), null,
      {low: Math.floor(Math.min(99, ...free.filter(v => v != null))), high: 100, axis: v => `${+v.toFixed(1)}%`, whole: false}), 'an-wide'),
    list(one, 'Recitation errors', 'What the player said, and how often', 'errors', 'message', 'eventCount', count),
    list(one, 'Recitation errors by reciter', '', 'errors', 'reciter', 'eventCount', count),
    card(one, 'How long a recitation takes to start', 'From the tap to the first sound, on average', 'starts', rows => {
      const of = source => average(rows.filter(r => r.play_source === source)), online = rows.filter(r => r.play_source === 'online' && !(r.reciter in OTHER));
      // With a few starts only, one bad connection makes the average.
      const slow = sums(online, 'reciter', 'load_ms_count', one).filter(r => r.load_ms_count >= 20).map(r => ({name: r.name, value: r.load_ms / r.load_ms_count})).sort((a, b) => b.value - a.value);
      return total(rows, 'load_ms_count') && [h('dl', {class: 'an-three'}, [['online', 'Online'], ['saved', 'Saved on the phone']].map(([id, t]) => h('div', {}, h('dt', {}, t), h('dd', {}, h('b', {}, of(id) ? wait(of(id)) : '–'))))),
        slow.length && [h('h4', {}, 'Online, the slowest first'), bars(slow, wait, {first: 5})]].flat();
    }),
    card(one, 'Versions and crashes', 'People who had no crash, by app version', 'versions', rows => {
      const all = sums(rows, 'appVersion', 'activeUsers', one);
      return all.length && table('People without a crash, by app version', ['App version', 'People', 'No crash'], all.slice(0, 8).map(r => [r.name, count(r.activeUsers), crashFree(r.crashFreeUsersRate)]));
    }),
    card(one, 'Services the app asks', 'Servers it loads text and lists from. Recitations are not in it', 'apis', rows => {
      const all = sums(rows, 'api', 'calls', one);
      return all.length && table('Services the app asks', ['Service', 'Calls', 'Failed', 'Average time'], all.map(r => [r.name, count(r.calls), r.failed ? `${count(r.failed)} (${share(r.failed, r.calls)})` : '0', wait(r.average_ms_average)]));
    }, 'an-wide'),
    h('div', {class: 'an-card an-wide an-switch'}, h('div', {}, h('h3', {}, 'More about crashes and speed'), h('p', {class: 'an-about'}, 'Firebase has each crash with its cause, and how fast each request is.')),
      h('div', {class: 'an-buttons'}, away('Crashes', site + 'crashlytics'), away('Speed', site + 'performance'))),
  ];
}

const SECTIONS = [
  ['Key numbers', one => `${between(ago(one.today, one.range), ago(one.today, 1))}, compared with the ${one.range} days before`, ['totals', 'days', 'heard'], keyNumbers],
  ['Over time', '', ['days', 'heard'], overTime],
  ['Listening', '', ['reciters', 'surahs', 'modes', 'sources', 'hours'], listening],
  ['People', '', ['countries', 'languages', 'phones', 'versions', 'systems', ...WEEKS.map((w, i) => 'week' + i)], whoTheyAre],
  ['What they use', '', ['screens', 'buttons', 'translations', 'scripts', 'themes', 'changes', 'shares', 'kept', 'saves', 'quran', 'behind', 'events'], whatTheyUse],
  ['Notices and updates', '', ['notices', 'updates', 'events'], notices],
  ['Health', 'Does the app work well', ['days', 'versions', 'errors', 'starts', 'apis'], health],
];

// ---- The whole page ----

const blocks = (n, kind = '') => Array.from({length: n}, () => h('div', {class: 'an-wait ' + kind, 'aria-hidden': 'true'}));

// Draws each section whose numbers are there and whose sections above are drawn, so nothing moves while it is being read.
function draw(one) {
  if (one.box?.parentNode !== $('an-body')) {
    one.drawn = 0;
    one.box = h('div', {class: 'an-page'}, SECTIONS.map(([title, about], i) => h('section', {'aria-labelledby': 'an-h' + i}, h('h2', {id: 'an-h' + i}, title),
      about && h('p', {class: 'an-line-2'}, typeof about === 'string' ? about : one.today ? about(one) : '\u00a0'), h('div', {class: 'an-grid'}, blocks(i < 2 ? 1 : 2, ['an-wait-keys', 'an-wait-line'][i])))));
    $('an-body').replaceChildren(...switchOnBox(one), one.box);
  }
  for (; one.drawn < SECTIONS.length; one.drawn++) {
    const [, , needs, make] = SECTIONS[one.drawn], room = one.box.children[one.drawn].lastElementChild;
    if (!needs.every(k => k in one.parts)) return;
    try {
      room.replaceChildren(...make(one));
    } catch (e) {
      console.error(e);
      room.replaceChildren(h('p', {class: 'an-none'}, 'This part could not be shown.'));
    }
  }
  if (one.drawn++ > SECTIONS.length) return;
  const partly = Object.values(one.parts).some(a => a.partly);
  one.box.append(h('div', {class: 'an-end'}, h('p', {}, 'A person here is one phone with the app on it. Phones where the statistics are off are not counted. The numbers of the last day or two can still grow a little.', partly && ' Google worked out some of these numbers from a part of the data.')));
}

function skeleton() {
  draw({range, parts: {}, lack: []});
  setState('an-state', '', 'Loading', 'Asking Google for the numbers');
  $('an-note').replaceChildren(h('p', {class: 'an-hide'}, 'Loading the numbers…'));
}

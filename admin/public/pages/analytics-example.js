// Made-up numbers for "See example numbers", in the shape Google's answers have here (analytics-google.js). The same each
// time, and nothing is asked of anybody: a young app with a few thousand people, most of them in Pakistan.

import {WEEKS, ago} from './analytics-google.js';

// A fixed series of numbers between 0 and 1 for each seed.
const dice = seed => () => {
  seed = seed + 0x6D2B79F5 | 0;
  let t = Math.imul(seed ^ seed >>> 15, 1 | seed);
  t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
  return ((t ^ t >>> 14) >>> 0) / 2 ** 32;
};
const sum = list => list.reduce((a, b) => a + b, 0);
const parts = (total, weights) => { const all = sum(weights); return weights.map(w => Math.round(total * w / all)) };

// The day `n` days ago. Fridays are the busiest, and the app grows.
function day(today, n) {
  const date = ago(today, n), roll = dice(n * 7919), week = [1.02, .95, .93, .97, 1.05, 1.32, 1.08][new Date(date).getUTCDay()], grown = Math.exp(-n / 210);
  const people = Math.round(1010 * grown * week * (.95 + roll() * .1)), fresh = Math.round(people * (.082 + roll() * .03));
  const plays = Math.round(people * (2.7 + roll() * .4)), seconds = Math.round(people * (1500 + roll() * 260));
  return {date, people, fresh, plays, seconds, open: Math.round(people * (640 + roll() * 90)), crashed: roll() < .55 ? Math.round(roll() * 3 * people / 1000) + (n === 11 ? 14 : 0) : 0};
}

const RECITERS = {'ar.alafasy': 24, 'ar.abdurrahmaansudais': 17, 'ov.yasserdossari': 11, 'ar.mahermuaiqly': 9, 'ar.abdulbasitmurattal': 8, 'ov.sudaisshuraimurdu': 7, 'ov.islamsobhi': 5, 'ar.saoodshuraym': 4,
  'ov.saadghamdi': 3.4, 'ar.minshawi': 2.6, 'ar.husary': 2.2, 'ov.raadkurdi': 1.9, 'ov.bandarbaleela': 1.4, 'ar.abdulsamad': 1.2, 'ov.luhaidan': .9, 'ar.hudhaify': .6};
const SURAHS = {18: 14, 36: 13, 67: 11, 55: 10, 2: 9, 56: 7, 1: 4, 73: 3.2, 12: 3, 19: 2.8, 3: 2.2, 20: 1.9, 24: 1.6, 112: 1.5, 87: 1.3, 71: 1.1, 32: 1, 44: .9, 78: .8, 59: .7};
const BUTTONS = [['Play', 'home', 21], ['Next ayah', 'listen_player', 13], ['Play from this ayah', 'listen_list', 11], ['Reciter', 'listen_player', 9], ['Back', 'listen_player', 8], ['Download', 'surahs', 6], ['Settings', 'home', 5],
  ['Previous ayah', 'listen_player', 5], ['Download', 'listen_player', 4], ['Script and reading', 'listen_list', 4], ['Share', 'listen_player', 4], ['Close', 'home', 3], ['Up next', 'listen_player', 2], ['Find a surah', 'surahs', 2], ['Add note', 'listen_list', 1]];
const HOURS = [6, 4, 3, 5, 14, 26, 24, 17, 12, 10, 9, 10, 13, 14, 12, 12, 14, 18, 25, 31, 36, 38, 27, 13];

export const names = {'example-friday': 'Friday: Surah Al-Kahf', 'example-ramadan': 'Ramadan starts tomorrow', 'example-reciter': 'New: Sudais & Shuraim with Urdu'};

export function example(range, today) {
  const now = [], before = [], rows = {};
  for (let n = range; n > 0; n--) now.push(day(today, n)), before.push(day(today, n + range));
  const total = (list, k) => sum(list.map(d => d[k])), plays = total(now, 'plays'), seconds = total(now, 'seconds');
  const reach = {7: 2.6, 28: 5, 90: 9.4}[range], people = Math.round(total(now, 'people') / range * reach);
  const crash = list => sum(list.map(d => d.crashed)), both = [['now', now], ['before', before]];
  // One row for each name, `total` divided by the weights.
  const list = (key, field, value, total, weights) => { const n = parts(total, Object.values(weights)); rows[key] = Object.keys(weights).map((k, i) => ({[field]: k, [value]: n[i]})) };

  rows.totals = both.map(([dateRange, l]) => { const activeUsers = Math.round(total(l, 'people') / range * reach); return {dateRange, activeUsers, newUsers: total(l, 'fresh'), crashFreeUsersRate: 1 - crash(l) / activeUsers} });
  rows.days = both.flatMap(([dateRange, l]) => l.map(d => ({dateRange, date: d.date.replaceAll('-', ''), activeUsers: d.people, newUsers: d.fresh, userEngagementDuration: d.open, crashFreeUsersRate: 1 - d.crashed / d.people})));
  rows.heard = both.flatMap(([dateRange, l]) => l.flatMap(d => [{dateRange, date: d.date.replaceAll('-', ''), eventName: 'recitation_start', eventCount: d.plays, eventValue: 0},
    {dateRange, date: d.date.replaceAll('-', ''), eventName: 'listened', eventCount: d.plays * 2, eventValue: d.seconds}]));
  const events = {share_made: .021, share_failed: .0004, download_done: .046, recitation_error: .0062, quran_download: .003, notification_receive: .071, notification_foreground: .004, notification_open: .012, notification_dismiss: .031}, n = k => Math.round(plays * events[k]);
  rows.events = Object.keys(events).map(eventName => ({eventName, eventCount: n(eventName), activeUsers: Math.round(n(eventName) * .6)}));
  const slot = dice(5), slots = Array.from({length: 168}, (_, i) => HOURS[i % 24] * (Math.floor(i / 24) === 5 ? 1.35 : 1) * (.85 + slot() * .3));
  rows.hours = parts(seconds, slots).map((eventValue, i) => ({dayOfWeek: String(Math.floor(i / 24)), hour: String(i % 24).padStart(2, '0'), eventValue}));

  const heard = (key, field, weights, long) => {
    const time = parts(seconds, Object.values(weights)), starts = parts(plays, Object.keys(weights).map((k, i) => Object.values(weights)[i] / (long(k, i))));
    rows[key] = Object.keys(weights).flatMap((k, i) => [{[field]: k, eventName: 'listened', eventCount: 0, eventValue: time[i]}, {[field]: k, eventName: 'recitation_start', eventCount: starts[i], eventValue: 0}]);
  };
  heard('reciters', 'reciter', RECITERS, (k, i) => 1 + i % 4 * .2);
  heard('surahs', 'surah', SURAHS, k => ({2: 9, 3: 6, 18: 3, 112: .2, 1: .2}[k] ?? 1.4));
  list('modes', 'listen_mode', 'eventValue', seconds, {arabic: 63, arabicTranslation: 29, translation: 8});
  list('sources', 'play_source', 'eventCount', plays, {online: 71, saved: 29});
  list('countries', 'country', 'activeUsers', people, {Pakistan: 52, India: 14, 'Saudi Arabia': 9, 'United Arab Emirates': 6, 'United Kingdom': 5, Bangladesh: 3, 'United States': 3, Malaysia: 2, Canada: 1.4, Indonesia: 1.2, Türkiye: 1, Oman: .9, Qatar: .8, Germany: .7});
  list('versions', 'appVersion', 'activeUsers', people, {'2.5.0': 68, '2.4.0': 24, '2.3.1': 8});
  for (const [i, r] of rows.versions.entries()) r.crashFreeUsersRate = [.9981, .9942, .9905][i];
  list('systems', 'operatingSystemVersion', 'activeUsers', people, {14: 29, 15: 24, 13: 19, 12: 10, 11: 8, 10: 5, 16: 4, 9: 1});
  list('phones', 'mobileDeviceMarketingName', 'activeUsers', people * .62, {'Galaxy A15': 9, 'Redmi 13C': 8, 'Hot 40i': 7, 'Spark 20': 6.5, 'Galaxy A05s': 6, Y17s: 5.5, A18: 5, 'Redmi Note 13': 4.6, 'Galaxy A34 5G': 3.8, 'C67': 3, 'Galaxy S23': 2.4});
  for (const [i, r] of rows.phones.entries()) r.mobileDeviceBranding = ['Samsung', 'Xiaomi', 'Infinix', 'Tecno', 'Samsung', 'Vivo', 'OPPO', 'Xiaomi', 'Samsung', 'Realme', 'Samsung'][i];
  list('languages', 'language', 'activeUsers', people, {English: 71, Urdu: 14, Arabic: 7, Hindi: 3, Bengali: 2.4, Malay: 1, Turkish: .8, French: .5});
  list('screens', 'unifiedScreenName', 'screenPageViews', plays * 4.1, {home: 24, listen_player: 22, listen_list: 17, surahs: 13, progress: 6, library: 5, listen_focus: 4, Reciter: 3.5, Settings: 2, share_studio: 1.6, bookmarks: .9, playlists: .7, about: .2});
  for (const r of rows.screens) r.activeUsers = Math.round(people * r.screenPageViews / (r.screenPageViews + people));
  const taps = parts(plays * 2.2, BUTTONS.map(b => b[2]));
  rows.buttons = BUTTONS.map(([button, screen], i) => ({button, screen, eventCount: taps[i]}));
  list('translations', 'translation', 'activeUsers', people, {'ur.jalandhry': 44, 'en.sahih': 38, 'en.asad': 5, 'ur.junagarhi': 4, 'hi.hindi': 3, 'bn.bengali': 2.6, 'tr.diyanet': 1.2, 'fr.hamidullah': .8, 'id.indonesian': .7});
  list('scripts', 'script', 'activeUsers', people, {indopak: 51, hafs: 33, tajweed: 9, uthmani: 5, simple: 2});
  list('themes', 'theme', 'activeUsers', people, {dark: 58, system: 27, light: 15});
  rows.changes = parts(people * .9, [24, 13, 11, 9, 8, 7, 6, 5, 4]).map((eventCount, i) => ({eventCount, setting: ['reciter', 'listen_mode', 'translation', 'script', 'reciter', 'theme', 'listen_mode', 'translation', 'script'][i],
    choice: ['ov.yasserdossari', 'arabicTranslation', 'ur.jalandhry', 'indopak', 'ar.abdurrahmaansudais', 'dark', 'arabic', 'en.sahih', 'tajweed'][i]}));
  const shared = parts(n('share_made'), [31, 12, 9, 14, 6, 5, 9, 8, 6]);
  rows.shares = shared.map((eventCount, i) => ({eventName: 'share_made', eventCount, ayahs: Math.round(eventCount * (1.3 + i % 3 * .4)), format: ['image', 'image', 'image', 'video', 'video', 'video', 'audio', 'text', 'text'][i], to: ['status', 'share', 'save', 'status', 'share', 'save', 'share', 'share', 'status'][i]}));
  rows.shares.push({eventName: 'share_failed', format: 'video', to: '(not set)', eventCount: n('share_failed') + 2, ayahs: 0});
  list('behind', 'background', 'eventCount', shared[3] + shared[4] + shared[5], {video: 64, colour: 36});
  rows.kept = Object.entries({share_made: {94: 9, 2: 8, 55: 7, 13: 6, 39: 5, 65: 4, 3: 3}, download_done: {18: 12, 36: 11, 67: 10, 55: 8, 2: 7, 56: 6, 1: 4, 73: 2}})
    .flatMap(([eventName, w]) => parts(n(eventName) * .8, Object.values(w)).map((eventCount, i) => ({eventName, surah: Object.keys(w)[i], eventCount})));
  list('saves', 'reciter', 'eventCount', n('download_done'), {'ar.alafasy': 30, 'ov.yasserdossari': 21, 'ar.abdurrahmaansudais': 19, 'ov.sudaisshuraimurdu': 14, 'ar.mahermuaiqly': 9, 'ar.abdulbasitmurattal': 7});
  for (const r of rows.saves) r.megabytes = r.eventCount * 19;
  list('quran', 'state', 'eventCount', n('quran_download'), {running: 48, paused: 14, waitingForNetwork: 12, done: 26});

  rows.notices = ['example-friday', 'example-reciter', 'example-ramadan'].slice(0, range > 7 ? 3 : 1).flatMap((notice, i) => [['shown', .71 - i * .16], ['tap', .17 - i * .03], ['closed', .22 + i * .05]].map(([step, k]) => ({notice, step, eventCount: Math.round(people * k)})));
  rows.updates = Object.entries({shown: .31, update: .14, downloaded: .125, restart: .11, later: .13, store: .006, failed: .004}).map(([step, k]) => ({step, eventCount: Math.round(people * k)}));
  rows.errors = parts(n('recitation_error'), [44, 21, 12, 9, 6]).map((eventCount, i) => ({eventCount, reciter: ['ar.alafasy', 'ov.islamsobhi', 'ar.abdurrahmaansudais', 'ov.saadghamdi', 'ov.islamsobhi'][i],
    message: ['You are offline and this surah is not downloaded yet.', 'The recitation server did not answer. Try again in a moment.', 'You are offline and this surah is not downloaded yet.', 'Could not load this recitation. Try again, or try another reciter.', 'Playback stopped. Check the connection or download this surah.'][i]}));
  rows.starts = Object.keys(RECITERS).flatMap((reciter, i) => [['online', 1650 + i * 5 % 7 * 260, .71], ['saved', 240 + i * 3 % 5 * 30, .29]].map(([play_source, ms, k]) => {
    const load_ms_count = Math.round(plays * RECITERS[reciter] / 100 * k);
    return {play_source, reciter, load_ms: ms * load_ms_count, load_ms_count};
  }));
  rows.apis = [['api.alquran.cloud', 1.6, .008, 410], ['api.quran.com', 1.1, .004, 350], ['api.mp3quran.net', .3, .011, 620], ['cdn.jsdelivr.net', .2, .002, 180]].map(([api, k, bad, ms]) => ({api, calls: Math.round(plays * k), failed: Math.round(plays * k * bad), average_ms_average: ms}));

  // How many of 100 are back after n days, better for the newer groups.
  for (const [i, w] of WEEKS.entries()) {
    rows['week' + i] = Array.from({length: 7}, (_, k) => day(today, w.newest + k)).flatMap(({date, fresh}) => Array.from({length: w.last + 1}, (_, n) => ({
      cohort: 'day ' + date, cohortNthDay: String(n).padStart(4, '0'), cohortTotalUsers: fresh, cohortActiveUsers: n ? Math.round(fresh * (.4 + i * .012) * n ** -.36) : fresh,
    })));
  }
  rows.now = [{activeUsers: 37}];
  return Object.fromEntries(Object.entries(rows).map(([k, v]) => [k, {rows: v}]));
}

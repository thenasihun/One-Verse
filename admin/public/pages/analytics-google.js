// The numbers of the Analytics page, straight from Google Analytics: which property is ours, what is asked, and the answers
// as plain rows. Names and limits: developers.google.com/analytics/devguides/reporting/data/v1/api-schema and .../quotas.

import {fire, google} from '../common.js';

const READ = 'analytics.readonly', EDIT = 'analytics.edit', APP = 'com.nasihun.oneverse';
const KEPT = 'ga property'; // in localStorage, together with the Deletion page: 'properties/123'
const DATA = 'https://analyticsdata.googleapis.com/v1beta/', ADMIN = 'https://analyticsadmin.googleapis.com/v1beta/';

// ---- Which property ----

async function pages(path, list) {
  const found = [];
  let token = '';
  do {
    const a = await google(READ, `${ADMIN}${path}?pageSize=200${token && '&pageToken=' + encodeURIComponent(token)}`);
    found.push(...a[list] ?? []);
    token = a.nextPageToken;
  } while (token);
  return found;
}

// The app's stream in this property, or undefined. The same package can be in somebody's other Firebase project: the app's
// id there starts with another number.
async function streamIn(property) {
  const streams = await pages(property + '/dataStreams', 'dataStreams').catch(e => {
    if (['google/denied', 'google/NOT_FOUND', 'google/INVALID_ARGUMENT'].includes(e.code)) return []; // not ours to see
    throw e;
  });
  const number = fire.auth.app.options.messagingSenderId;
  const ours = streams.find(({androidAppStreamData: a}) => a?.packageName === APP && (!number || a.firebaseAppId?.split(':')[1] === number));
  // With a website in the same property, each report asks for the app alone.
  return ours && {property, only: streams.length > 1 ? ours.name.split('/').pop() : ''};
}

async function find() {
  const kept = localStorage.getItem(KEPT) ?? '', known = /^properties\/\d+$/.test(kept) && await streamIn(kept);
  if (known) return known;
  localStorage.removeItem(KEPT);
  const all = (await pages('accountSummaries', 'accountSummaries')).flatMap(a => a.propertySummaries ?? []), ours = [];
  for (let i = 0; i < all.length; i += 5) ours.push(...(await Promise.all(all.slice(i, i + 5).map(p => streamIn(p.property)))).filter(Boolean));
  // Firebase was linked to another property once: one of them has old numbers, and nothing here says which.
  if (ours.length > 1) throw Object.assign(Error('Two properties'), {code: 'analytics/two', names: ours.map(o => `${all.find(p => p.property === o.property).displayName} (${o.property.split('/')[1]})`)});
  if (ours[0]) localStorage.setItem(KEPT, ours[0].property);
  return ours[0];
}

// {property, only, zone, fields}, or null when this account sees no property with the app in it.
export async function open() {
  const found = await find();
  if (!found) return null;
  const [{timeZone}, fields] = await Promise.all([google(READ, ADMIN + found.property), fieldsOf(found.property)]);
  return {...found, zone: timeZone || 'UTC', fields};
}

// ---- The fields that must be switched on once ----

// The parameters the app sends that Google only reports after they are registered: docs/analytics.md, "Set once".
const EVENT = {surah: 'Surah', reciter: 'Reciter', listen_mode: 'Listening mode', play_source: 'Saved or online', format: 'Shared as', to: 'Shared to', button: 'Button',
  screen: 'Screen of the button', setting: 'Setting', choice: 'Setting changed to', api: 'API', message: 'Recitation error', state: 'Quran download state', step: 'Card step', notice: 'Notice', background: 'Video background'};
const USER = {reciter: 'Chosen reciter', translation: 'Chosen translation', script: 'Chosen script', listen_mode: 'Chosen listening mode', theme: 'Chosen theme'};
const METRIC = {seconds: ['Seconds listened', 'SECONDS'], load_ms: ['Time to start', 'MILLISECONDS'], calls: ['API calls', 'STANDARD'], failed: ['API calls failed', 'STANDARD'],
  average_ms: ['API average time', 'MILLISECONDS'], megabytes: ['Megabytes saved', 'STANDARD'], ayahs: ['Ayahs shared', 'STANDARD']};
const DEFINITIONS = [
  ...Object.entries(EVENT).map(([parameterName, displayName]) => ({id: 'd customEvent:' + parameterName, to: 'customDimensions', body: {parameterName, displayName, scope: 'EVENT'}})),
  ...Object.entries(USER).map(([parameterName, displayName]) => ({id: 'd customUser:' + parameterName, to: 'customDimensions', body: {parameterName, displayName, scope: 'USER'}})),
  ...Object.entries(METRIC).map(([parameterName, [displayName, measurementUnit]]) => ({id: 'm customEvent:' + parameterName, to: 'customMetrics', body: {parameterName, displayName, measurementUnit, scope: 'EVENT'}})),
];

// What this property can report on: "d …" for a dimension, "m …" for a metric.
export async function fieldsOf(property) {
  const {dimensions = [], metrics = []} = await google(READ, `${DATA}${property}/metadata`);
  return new Set([...dimensions.map(d => 'd ' + d.apiName), ...metrics.map(m => 'm ' + m.apiName)]);
}
export const missing = fields => DEFINITIONS.filter(d => !fields.has(d.id));

// `tell(n)`: that many are done.
export async function create(property, definitions, tell) {
  for (const [i, d] of definitions.entries()) {
    tell(i);
    // Already there: Google's list of fields is a little behind.
    await google(EDIT, `${ADMIN}${property}/${d.to}`, d.body).catch(e => { if (e.code !== 'google/ALREADY_EXISTS') throw e });
  }
  tell(definitions.length);
}

// ---- What is asked ----

const event = (...names) => ({filter: {fieldName: 'eventName', inListFilter: {values: names}}});
const HEARD = event('recitation_start', 'listened'); // `listened` carries its seconds as the event's value
const by = (dimension, more) => ({dimensions: [dimension], metrics: ['activeUsers'], ...more});

// `both`: also for the period before. The first group says whether there is anything at all, so it goes ahead alone.
const GROUPS = [{
  totals: {dimensions: [], metrics: ['activeUsers', 'newUsers', 'crashFreeUsersRate'], both: true},
  days: {dimensions: ['date'], metrics: ['activeUsers', 'newUsers', 'userEngagementDuration', 'crashFreeUsersRate'], both: true},
  heard: {dimensions: ['date', 'eventName'], metrics: ['eventCount', 'eventValue'], filter: HEARD, both: true},
  events: {dimensions: ['eventName'], metrics: ['eventCount', 'activeUsers']},
  hours: {dimensions: ['dayOfWeek', 'hour'], metrics: ['eventValue'], filter: event('listened')},
}, {
  reciters: {dimensions: ['customEvent:reciter', 'eventName'], metrics: ['eventCount', 'eventValue'], filter: HEARD},
  surahs: {dimensions: ['customEvent:surah', 'eventName'], metrics: ['eventCount', 'eventValue'], filter: HEARD},
  modes: {dimensions: ['customEvent:listen_mode'], metrics: ['eventValue'], filter: event('listened')},
  sources: {dimensions: ['customEvent:play_source'], metrics: ['eventCount'], filter: event('recitation_start')},
  countries: by('country'),
}, {
  versions: {dimensions: ['appVersion'], metrics: ['activeUsers', 'crashFreeUsersRate']},
  systems: by('operatingSystemVersion'),
  phones: {dimensions: ['mobileDeviceBranding', 'mobileDeviceMarketingName'], metrics: ['activeUsers']},
  languages: by('language'),
  screens: {dimensions: ['unifiedScreenName'], metrics: ['screenPageViews', 'activeUsers']},
}, {
  buttons: {dimensions: ['customEvent:button', 'customEvent:screen'], metrics: ['eventCount'], filter: event('tap')},
  translations: by('customUser:translation'),
  scripts: by('customUser:script'),
  themes: by('customUser:theme'),
  changes: {dimensions: ['customEvent:setting', 'customEvent:choice'], metrics: ['eventCount'], filter: event('setting_change')},
}, {
  shares: {dimensions: ['eventName', 'customEvent:format', 'customEvent:to'], metrics: ['eventCount', 'customEvent:ayahs'], filter: event('share_made', 'share_failed')},
  kept: {dimensions: ['eventName', 'customEvent:surah'], metrics: ['eventCount'], filter: event('share_made', 'download_done')},
  saves: {dimensions: ['customEvent:reciter'], metrics: ['eventCount', 'customEvent:megabytes'], filter: event('download_done')},
  quran: {dimensions: ['customEvent:state'], metrics: ['eventCount'], filter: event('quran_download')},
  behind: {dimensions: ['customEvent:background'], metrics: ['eventCount'], filter: event('share_made')},
}, {
  notices: {dimensions: ['customEvent:notice', 'customEvent:step'], metrics: ['eventCount'], filter: event('notice_card')},
  updates: {dimensions: ['customEvent:step'], metrics: ['eventCount'], filter: event('app_update_card')},
  errors: {dimensions: ['customEvent:message', 'customEvent:reciter'], metrics: ['eventCount'], filter: event('recitation_error')},
  starts: {dimensions: ['customEvent:play_source', 'customEvent:reciter'], metrics: ['customEvent:load_ms', 'countCustomEvent:load_ms'], filter: event('recitation_start')},
  apis: {dimensions: ['customEvent:api'], metrics: ['customEvent:calls', 'customEvent:failed', 'averageCustomEvent:average_ms'], filter: event('api_use')},
}];

// Who came back: five groups of seven days, followed as far as yesterday allows, so 28 days for the first group only. Each
// day is a group of its own for Google, which makes "day 7" exactly seven days after somebody's first.
export const WEEKS = [30, 23, 16, 9, 2].map(newest => ({newest, oldest: newest + 6, last: Math.min(28, newest - 1)}));
const cohort = ({newest, last}, today) => ({
  dimensions: ['cohort', 'cohortNthDay'], metrics: ['cohortActiveUsers', 'cohortTotalUsers'],
  cohortSpec: {
    cohorts: Array.from({length: 7}, (_, i) => ago(today, newest + i)).map(day => ({name: 'day ' + day, dimension: 'firstSessionDate', dateRange: {startDate: day, endDate: day}})),
    cohortsRange: {granularity: 'DAILY', startOffset: 0, endOffset: last},
  },
});

export const ago = (day, n) => new Date(Date.parse(day + 'T00:00Z') - n * 864e5).toISOString().slice(0, 10);
export const todayIn = zone => new Date().toLocaleDateString('sv-SE', {timeZone: zone}); // 2026-12-25

function request({dimensions, metrics, filter, both, cohortSpec}, {range, today, only}) {
  const app = only && {filter: {fieldName: 'streamId', stringFilter: {matchType: 'EXACT', value: only}}}, names = list => list.map(name => ({name}));
  return {
    ...dimensions.length && {dimensions: names(dimensions)}, metrics: names(metrics),
    ...cohortSpec ? {cohortSpec} : {dateRanges: [{name: 'now', startDate: ago(today, range), endDate: ago(today, 1)}, ...both ? [{name: 'before', startDate: ago(today, 2 * range), endDate: ago(today, range + 1)}] : []]},
    ...(filter || app) && {dimensionFilter: filter && app ? {andGroup: {expressions: [filter, app]}} : filter || app},
    // The largest first, so a limit only ever cuts off the smallest.
    ...!both && !cohortSpec && {orderBys: [{metric: {metricName: metrics[0]}, desc: true}]},
    limit: '1000',
  };
}

// customEvent:reciter → reciter, countCustomEvent:load_ms → load_ms_count
const short = name => name.replace(/^custom(Event|User):/, '').replace(/^(count|average)CustomEvent:(.*)$/, '$2_$1');
function rowsOf({dimensionHeaders: d = [], metricHeaders: m = [], rows = []}) {
  return rows.map(r => Object.fromEntries([...d.map((h, i) => [short(h.name), r.dimensionValues[i].value]), ...m.map((h, i) => [short(h.name), Number(r.metricValues[i].value)])]));
}

const LOST = ['google/sign-in', 'google/scope', 'google/off']; // concerns the whole page, not one report

// Asks one group and gives {key: {rows, partly}} or {key: {error}}; {missing} for a report with a field that is not switched on.
async function askGroup(at, group, how) {
  const answers = {}, list = [];
  for (const [key, spec] of Object.entries(group)) {
    const custom = [...spec.dimensions.map(d => 'd ' + d), ...spec.metrics.map(m => 'm ' + m.replace(/^\w+CustomEvent:/, 'customEvent:'))].filter(f => /custom(Event|User):/.test(f));
    if (custom.every(f => at.fields.has(f))) list.push([key, request(spec, {...how, only: at.only})]);
    else answers[key] = {missing: true};
  }
  const batch = some => google(READ, `${DATA}${at.property}:batchRunReports`, {requests: some.map(([, r]) => r)}).then(({reports = []}) => {
    for (const [i, [key]] of some.entries()) answers[key] = {rows: rowsOf(reports[i] ?? {}), partly: !!reports[i]?.metadata?.samplingMetadatas};
  });
  const failed = some => e => {
    if (LOST.includes(e.code)) throw e;
    for (const [key] of some) answers[key] = {error: e};
  };
  if (list.length) await batch(list).catch(async e => {
    // One report Google does not accept takes its whole group down: then each is asked alone.
    if (e.code !== 'google/INVALID_ARGUMENT' || list.length === 1) return failed(list)(e);
    for (const one of list) await batch([one]).catch(failed([one]));
  });
  return answers;
}

// `tell(answers)` after each group. No more than two groups at once: Google answers ten reports at a time for a property.
// `goOn(first)` is false when the first group says that nothing else can be there. `weeks`: also who came back.
export async function load(at, range, {tell, goOn, weeks}) {
  const how = {range, today: todayIn(at.zone)};
  const [first, now] = await Promise.all([askGroup(at, GROUPS[0], how), rightNow(at)]);
  if (Object.values(first).every(a => a.error)) throw first.totals.error;
  tell({...first, now});
  if (!goOn(first)) return;
  const rest = GROUPS.slice(1);
  if (weeks) rest.splice(2, 0, Object.fromEntries(WEEKS.map((w, i) => ['week' + i, cohort(w, how.today)])));
  await Promise.all([0, 1].map(async () => {
    for (let g; (g = rest.shift());) tell(await askGroup(at, g, how));
  }));
}

const rightNow = at => google(READ, `${DATA}${at.property}:runRealtimeReport`, {
  metrics: [{name: 'activeUsers'}], ...at.only && {dimensionFilter: {filter: {fieldName: 'streamId', stringFilter: {matchType: 'EXACT', value: at.only}}}},
}).then(a => ({rows: rowsOf(a)}), e => { if (LOST.includes(e.code)) throw e; return {error: e} });

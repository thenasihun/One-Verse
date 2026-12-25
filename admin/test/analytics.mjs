// The Analytics page in a real Chrome, with a Google Analytics of our own: it counts the events of a small made-up app, and
// refuses whatever Google's documentation does not allow. No request leaves this computer. Run it like panel.mjs (admin/README.md).
import {readFileSync} from 'node:fs';
import {Tab, check, drop, put, sleep, step, test} from './chrome.mjs';

const ME = 'analytics@example.com', OURS = 'properties/300', PACKAGE = 'com.nasihun.oneverse';
const page = readFileSync(new URL('../public/pages/analytics-google.js', import.meta.url), 'utf8');

// ---- What Google allows ----

// From Google's own description of the two APIs, analyticsdata and analyticsadmin.googleapis.com/$discovery/rest?version=v1beta
// (December 2026): the fields of what the page sends. [T] is a list of T, 'int64' a number as text, a Set is one of these.
const TYPES = {
  BatchRunReportsRequest: {requests: ['RunReportRequest']},
  RunReportRequest: {property: 'string', dimensions: ['Dimension'], metrics: ['Metric'], dateRanges: ['DateRange'], dimensionFilter: 'FilterExpression', metricFilter: 'FilterExpression', offset: 'int64', limit: 'int64',
    metricAggregations: ['string'], orderBys: ['OrderBy'], currencyCode: 'string', cohortSpec: 'CohortSpec', keepEmptyRows: 'boolean', returnPropertyQuota: 'boolean'},
  RunRealtimeReportRequest: {dimensions: ['Dimension'], metrics: ['Metric'], dimensionFilter: 'FilterExpression', metricFilter: 'FilterExpression', limit: 'int64', metricAggregations: ['string'], orderBys: ['OrderBy'], returnPropertyQuota: 'boolean', minuteRanges: ['MinuteRange']},
  Dimension: {name: 'string'}, Metric: {name: 'string', expression: 'string', invisible: 'boolean'}, DateRange: {startDate: 'day', endDate: 'day', name: 'string'},
  FilterExpression: {andGroup: 'FilterExpressionList', orGroup: 'FilterExpressionList', notExpression: 'FilterExpression', filter: 'Filter'}, FilterExpressionList: {expressions: ['FilterExpression']},
  Filter: {fieldName: 'string', stringFilter: 'StringFilter', inListFilter: 'InListFilter'}, InListFilter: {values: ['string'], caseSensitive: 'boolean'},
  StringFilter: {matchType: new Set(['EXACT', 'BEGINS_WITH', 'ENDS_WITH', 'CONTAINS', 'FULL_REGEXP', 'PARTIAL_REGEXP']), value: 'string', caseSensitive: 'boolean'},
  OrderBy: {metric: 'MetricOrderBy', dimension: 'DimensionOrderBy', desc: 'boolean'}, MetricOrderBy: {metricName: 'string'}, DimensionOrderBy: {dimensionName: 'string', orderType: 'string'},
  CohortSpec: {cohorts: ['Cohort'], cohortsRange: 'CohortsRange'}, Cohort: {name: 'string', dimension: new Set(['firstSessionDate']), dateRange: 'DateRange'},
  CohortsRange: {granularity: new Set(['DAILY', 'WEEKLY', 'MONTHLY']), startOffset: 'number', endOffset: 'number'},
  CustomDimension: {parameterName: 'parameter', displayName: 'title', description: 'string', scope: new Set(['EVENT', 'USER', 'ITEM']), disallowAdsPersonalization: 'boolean'},
  CustomMetric: {parameterName: 'parameter', displayName: 'title', description: 'string', scope: new Set(['EVENT']), measurementUnit: new Set(['STANDARD', 'CURRENCY', 'FEET', 'METERS', 'KILOMETERS', 'MILES', 'MILLISECONDS', 'SECONDS', 'MINUTES', 'HOURS'])},
};
const PLAIN = {int64: v => typeof v === 'string' && /^[1-9]\d*$/.test(v), day: v => /^\d{4}-\d\d-\d\d$/.test(v), parameter: v => /^[A-Za-z][A-Za-z0-9_]{0,39}$/.test(v), title: v => /^[A-Za-z][A-Za-z0-9 _]{0,81}$/.test(v)};
// The names of developers.google.com/analytics/devguides/reporting/data/v1/api-schema that matter here, and of .../realtime-api-schema.
const DIMENSIONS = ['appVersion', 'cohort', 'cohortNthDay', 'country', 'countryId', 'date', 'dayOfWeek', 'eventName', 'hour', 'language', 'languageCode', 'mobileDeviceBranding', 'mobileDeviceMarketingName', 'mobileDeviceModel', 'operatingSystemVersion', 'streamId', 'unifiedScreenName'];
const METRICS = ['activeUsers', 'averageSessionDuration', 'cohortActiveUsers', 'cohortTotalUsers', 'crashAffectedUsers', 'crashFreeUsersRate', 'eventCount', 'eventValue', 'newUsers', 'screenPageViews', 'sessions', 'totalUsers', 'userEngagementDuration'];
const LIVE = {dimensions: ['appVersion', 'country', 'countryId', 'eventName', 'minutesAgo', 'platform', 'streamId', 'unifiedScreenName'], metrics: ['activeUsers', 'eventCount', 'keyEvents', 'screenPageViews']};

function wrong(type, v, where = type) {
  if (Array.isArray(type)) return Array.isArray(v) && v.length ? v.map((x, i) => wrong(type[0], x, `${where}[${i}]`)).find(Boolean) : `${where} is not a list, or an empty one`;
  if (type instanceof Set) return type.has(v) ? '' : `${where}: ${v}`;
  if (PLAIN[type]) return PLAIN[type](v) ? '' : `${where}: ${v}`;
  if (!TYPES[type]) return typeof v === type ? '' : `${where} is not a ${type}`;
  if (!v || typeof v !== 'object' || Array.isArray(v)) return `${where} is not an object`;
  for (const [k, x] of Object.entries(v)) {
    if (!(k in TYPES[type])) return `Unknown name "${k}" at ${where}`;
    const e = wrong(TYPES[type][k], x, `${where}.${k}`);
    if (e) return e;
  }
  return ['FilterExpression', 'OrderBy'].includes(type) && Object.keys(v).filter(k => k !== 'desc').length !== 1 ? `${where} needs exactly one of its fields` : '';
}

function wrongReport(r, live) {
  const dims = (r.dimensions ?? []).map(d => d.name), mets = (r.metrics ?? []).map(m => m.name), custom = n => /^\w*[cC]ustom(Event|User):/.test(n);
  const knows = (n, list, kind) => custom(n) ? !live && google.fields.has(`${kind} ${n.replace(/^(count|average)CustomEvent:/, 'customEvent:')}`) : list.includes(n);
  const filters = f => !f ? [] : f.filter ? [f.filter] : f.notExpression ? filters(f.notExpression) : (f.andGroup ?? f.orGroup).expressions.flatMap(filters);
  if (!mets.length) return 'A report needs a metric';
  if (dims.length > 9 || mets.length > 10 || new Set(dims).size < dims.length || new Set(mets).size < mets.length) return 'Too many or the same twice';
  for (const d of [...dims, ...filters(r.dimensionFilter).map(f => f.fieldName)]) if (!knows(d, live ? LIVE.dimensions : DIMENSIONS, 'd')) return `Field ${d} is not a valid dimension`;
  for (const m of mets) if (!knows(m, live ? LIVE.metrics : METRICS, 'm')) return `Field ${m} is not a valid metric`;
  for (const f of filters(r.dimensionFilter)) if (!f.stringFilter === !f.inListFilter) return 'A filter needs exactly one kind';
  for (const o of r.orderBys ?? []) if (!mets.includes(o.metric?.metricName) && !dims.includes(o.dimension?.dimensionName)) return 'Ordered by something that is not in the report';
  if (live) return '';
  const together = dims.includes('cohort');
  if (together !== !!r.cohortSpec || dims.includes('cohortNthDay') !== together || mets.some(m => m.startsWith('cohort')) !== together) return 'Cohort fields and cohortSpec belong together';
  if (together) {
    if (r.dateRanges) return 'dateRanges must not be set with a cohortSpec';
    const {cohorts, cohortsRange: c} = r.cohortSpec;
    if (cohorts.some(c => /^(cohort_|RESERVED_)/.test(c.name) || !c.dimension || !c.dateRange) || new Set(cohorts.map(c => c.name)).size < cohorts.length || !c.granularity || !(c.endOffset > 0)) return 'A cohort is not complete';
    return cohorts.some(k => add(k.dateRange.endDate, c.endOffset) > TODAY) ? 'A cohort is followed into the future' : '';
  }
  if (!(r.dateRanges?.length <= 4) || r.dateRanges.some(d => d.startDate > d.endDate || /^(date_range_|RESERVED_)/.test(d.name ?? ''))) return 'Wrong date ranges';
  return '';
}

// ---- A small app and what happened in it ----

const ZONE = 'Asia/Karachi', TODAY = new Date().toLocaleDateString('sv-SE', {timeZone: ZONE});
const add = (day, n) => new Date(Date.parse(day + 'T00:00Z') + n * 864e5).toISOString().slice(0, 10);
const events = [];
const COUNTRY = ['Pakistan', 'Pakistan', 'Pakistan', 'India', 'Saudi Arabia'], VERSION = ['2.5.0', '2.5.0', '2.4.0'];
for (let u = 0; u < 150; u++) {
  const first = 70 - u * 7 % 69, user = {user: 'u' + u, first: add(TODAY, -first), country: COUNTRY[u % 5], appVersion: VERSION[u % 3], operatingSystemVersion: String(12 + u % 4), language: u % 4 ? 'English' : 'Urdu',
    mobileDeviceBranding: u % 2 ? 'Samsung' : 'Infinix', mobileDeviceMarketingName: u % 2 ? 'Galaxy A15' : 'Infinix Hot 40i', props: {translation: u % 3 ? 'ur.jalandhry' : 'en.sahih', script: u % 2 ? 'indopak' : 'hafs', theme: 'dark', reciter: 'ar.alafasy', listen_mode: 'arabic'}};
  for (let n = first; n >= 0; n--) {
    if (n !== first && (u + n) % (2 + u % 5)) continue;
    const date = add(TODAY, -n), log = (eventName, params = {}, more = {}) => events.push({...user, date, hour: String((u * 5 + n) % 24).padStart(2, '0'), eventName, params, screen: '(not set)', ...more});
    if (n === first) log('first_open');
    log('user_engagement', {}, {engaged: 300 + u});
    for (const screen of ['home', 'listen_player']) log('screen_view', {}, {screen});
    const about = {surah: String([18, 36, 67, 2, 55][(u + n) % 5]), reciter: ['ar.alafasy', 'ov.yasserdossari', 'ar.somebodynew'][u % 3], listen_mode: u % 4 ? 'arabic' : 'arabicTranslation'};
    log('recitation_start', {...about, play_source: u % 3 ? 'online' : 'saved', load_ms: u % 3 ? 2000 + u : 300});
    log('listened', {...about, seconds: 600 + 10 * u, value: 600 + 10 * u});
    log('tap', {button: u % 2 ? 'Play' : 'Reciter', screen: u % 2 ? 'home' : 'listen_player'});
    log('api_use', {api: 'api.quran.com', calls: 4, failed: u % 10 ? 0 : 1, average_ms: 400});
    if (u % 6 === 0) log('download_done', {surah: about.surah, reciter: about.reciter, megabytes: 20});
    if (u % 7 === 0) log('share_made', {format: 'image', to: 'status', ayahs: 2, surah: about.surah, reciter: about.reciter});
    if (u % 14 === 1) log('share_made', {format: 'video', to: 'save', ayahs: 2, background: u % 28 === 1 ? 'video' : 'colour', surah: about.surah, reciter: about.reciter});
    if (u === 9) log('share_failed', {format: 'video'}), log('quran_download', {state: 'running', reciter: about.reciter}), log('quran_download', {state: 'done', reciter: about.reciter});
    if (u % 11 === 0) log('recitation_error', {surah: about.surah, reciter: about.reciter, message: 'You are offline and this surah is not downloaded yet.'});
    if (u % 13 === 0) log('setting_change', {setting: 'theme', choice: 'dark'});
    if (n === 3) log('notice_card', {step: 'shown', notice: 'friday-1'}), u % 2 && log('notice_card', {step: 'tap', notice: 'friday-1'}), log('app_update_card', {step: 'shown'}), u % 3 || log('app_update_card', {step: 'update'});
    if (n === 5) log('notice_card', {step: 'shown', notice: 'older-2'});
    if (n === 4) log(u % 5 ? 'notification_receive' : 'notification_foreground'), u % 4 || log('notification_open'), u % 4 === 1 && log('notification_dismiss');
    if (u === 20 && n < 20) log('app_exception');
  }
}

const distinct = list => new Set(list.map(e => e.user)).size, sum = (list, f) => list.reduce((t, e) => t + (f(e) ?? 0), 0);
const dimension = (e, name) => name.startsWith('customEvent:') ? e.params[name.slice(12)] ?? '(not set)' : name.startsWith('customUser:') ? e.props[name.slice(11)] : name === 'unifiedScreenName' ? e.screen
  : name === 'dayOfWeek' ? String(new Date(e.date).getUTCDay()) : name === 'date' ? e.date.replaceAll('-', '') : name === 'streamId' ? '9001' : e[name];
const metric = (list, name) => {
  const [, kind, key] = name.match(/^(custom|count|average)[cC]?u?s?t?o?m?Event:(.*)$/) ?? [];
  if (key) { const all = list.map(e => e.params[key]).filter(v => v != null), n = all.reduce((a, b) => a + b, 0); return kind === 'custom' ? n : kind === 'count' ? all.length : all.length ? n / all.length : 0 }
  return {activeUsers: distinct, newUsers: l => l.filter(e => e.eventName === 'first_open').length, eventCount: l => l.length, eventValue: l => sum(l, e => Number.isFinite(e.params.value) ? e.params.value : 0),
    screenPageViews: l => l.filter(e => e.eventName === 'screen_view').length, userEngagementDuration: l => sum(l, e => e.engaged), crashFreeUsersRate: l => 1 - distinct(l.filter(e => e.eventName === 'app_exception')) / distinct(l)}[name](list);
};
const passes = (e, f) => !f ? true : f.andGroup ? f.andGroup.expressions.every(x => passes(e, x)) : f.filter.inListFilter ? f.filter.inListFilter.values.includes(dimension(e, f.filter.fieldName)) : dimension(e, f.filter.fieldName) === f.filter.stringFilter.value;
const inside = (e, {startDate, endDate}) => e.date >= startDate && e.date <= endDate;

function report(r) {
  const dims = (r.dimensions ?? []).map(d => d.name), mets = r.metrics.map(m => m.name), rows = [], all = google.empty ? [] : events.filter(e => passes(e, r.dimensionFilter));
  const row = (d, m) => rows.push({dimensionValues: d.map(value => ({value})), metricValues: m.map(n => ({value: String(n)}))});
  const headers = extra => ({dimensionHeaders: [...dims, ...extra].map(name => ({name})), metricHeaders: mets.map(name => ({name, type: 'TYPE_INTEGER'}))});
  const about = {metadata: {currencyCode: 'USD', timeZone: ZONE, ...google.sampled && {samplingMetadatas: [{samplesReadCount: '10', samplingSpaceSize: '20'}]}}, kind: 'analyticsData#runReport'};
  if (r.cohortSpec) {
    for (const c of r.cohortSpec.cohorts) {
      const group = all.filter(e => inside({date: e.first}, c.dateRange)), size = distinct(group);
      for (let n = 0; size && n <= r.cohortSpec.cohortsRange.endOffset; n++) { const back = distinct(group.filter(e => e.date === add(e.first, n))); if (back) row([c.name, String(n).padStart(4, '0')], [back, size]) }
    }
    return {...headers([]), rows, rowCount: rows.length, ...about};
  }
  const many = r.dateRanges.length > 1;
  for (const d of r.dateRanges) {
    const groups = new Map();
    for (const e of all.filter(e => inside(e, d))) { const key = JSON.stringify(dims.map(n => dimension(e, n))); groups.set(key, [...groups.get(key) ?? [], e]) }
    for (const [key, list] of groups) { const m = mets.map(n => metric(list, n)); if (m.some(Boolean)) row([...JSON.parse(key), ...many ? [d.name] : []], m) }
  }
  if (r.orderBys?.[0]) { const i = mets.indexOf(r.orderBys[0].metric.metricName); rows.sort((a, b) => b.metricValues[i].value - a.metricValues[i].value) }
  return {...headers(many ? ['dateRange'] : []), ...rows.length && {rows: rows.slice(0, r.limit)}, rowCount: rows.length, ...about};
}

// ---- The two APIs ----

const PREDEFINED = [...DIMENSIONS.map(d => 'd ' + d), ...METRICS.map(m => 'm ' + m)];
const EVENT = ['surah', 'reciter', 'listen_mode', 'play_source', 'format', 'to', 'button', 'screen', 'setting', 'choice', 'api', 'message', 'state', 'step', 'notice', 'background'], USER = ['reciter', 'translation', 'script', 'listen_mode', 'theme'];
const AMOUNTS = {seconds: 'SECONDS', load_ms: 'MILLISECONDS', calls: 'STANDARD', failed: 'STANDARD', average_ms: 'MILLISECONDS', megabytes: 'STANDARD', ayahs: 'STANDARD'};
const CUSTOM = [...EVENT.map(p => 'd customEvent:' + p), ...USER.map(p => 'd customUser:' + p), ...Object.keys(AMOUNTS).map(p => 'm customEvent:' + p)];
const STREAMS = {
  'properties/100': [{name: 'properties/100/dataStreams/1', type: 'WEB_DATA_STREAM', webStreamData: {measurementId: 'G-EXAMPLE'}}],
  'properties/200': [{name: 'properties/200/dataStreams/2', type: 'ANDROID_APP_DATA_STREAM', androidAppStreamData: {packageName: 'com.example.other'}}],
  [OURS]: [{name: OURS + '/dataStreams/9001', type: 'ANDROID_APP_DATA_STREAM', androidAppStreamData: {packageName: PACKAGE, firebaseAppId: '1:555:android:abc'}}],
};
const google = {};
const reset = () => Object.assign(google, {fields: new Set([...PREDEFINED, ...CUSTOM]), streams: structuredClone(STREAMS), empty: false, now: 3, sampled: false, log: [], refused: [], fail: () => null, slow: false});
const ERROR = (code, status, message = status, details = []) => [code, {error: {code, status, message, details}}];
const SIGNED_OUT = ERROR(401, 'UNAUTHENTICATED', 'Request had invalid authentication credentials.'), OFF = ERROR(403, 'PERMISSION_DENIED', 'API has not been used in project', [{'@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason: 'SERVICE_DISABLED'}]), DENIED = ERROR(403, 'PERMISSION_DENIED', 'User does not have sufficient permissions for this property.');

function respond(method, address, body) {
  const url = new URL(address), path = url.pathname.replace('/v1beta/', ''), property = path.match(/^properties\/\d+/)?.[0], data = url.hostname === 'analyticsdata.googleapis.com';
  const refuse = why => { google.refused.push(`${path}: ${why}`); return ERROR(400, 'INVALID_ARGUMENT', why) };
  google.log.push({method, path, query: url.search, body, property});
  const failing = google.fail(path, body, method);
  if (failing) return failing;
  if (property && !google.streams[property]) return DENIED;
  if (!data && method === 'GET') {
    if ([...url.searchParams.keys()].some(k => !['pageSize', 'pageToken'].includes(k)) || Number(url.searchParams.get('pageSize')) > 200) return refuse('Unknown parameter');
    if (path === 'accountSummaries') {
      const list = ids => ids.filter(id => google.streams[id] || id === 'properties/400').map(property => ({property, displayName: property === 'properties/100' ? 'A website' : 'Default', propertyType: 'PROPERTY_TYPE_ORDINARY', parent: 'accounts/1'}));
      return [200, url.searchParams.get('pageToken') ? {accountSummaries: [{name: 'accountSummaries/2', account: 'accounts/2', propertySummaries: list([OURS])}]}
        : {accountSummaries: [{name: 'accountSummaries/1', account: 'accounts/1', propertySummaries: list(['properties/100', 'properties/200', 'properties/400'])}, {name: 'accountSummaries/3', account: 'accounts/3'}], nextPageToken: 'more'}];
    }
    if (path === property + '/dataStreams') return [200, {dataStreams: google.streams[property]}];
    if (path === property) return [200, {name: property, displayName: 'Default', timeZone: ZONE}];
  }
  if (!data && method === 'POST' && /\/custom(Dimensions|Metrics)$/.test(path)) {
    const metrics = path.endsWith('Metrics'), e = wrong(metrics ? 'CustomMetric' : 'CustomDimension', body);
    if (e || !body.parameterName || !body.displayName || !body.scope || metrics && !body.measurementUnit || body.scope === 'USER' && body.parameterName.length > 24) return refuse(e || 'A required field is missing');
    const id = `${metrics ? 'm' : 'd'} ${body.scope === 'USER' ? 'customUser' : 'customEvent'}:${body.parameterName}`;
    if (google.fields.has(id)) return ERROR(409, 'ALREADY_EXISTS');
    google.fields.add(id);
    return [200, {...body, name: `${path}/1`}];
  }
  if (data && method === 'GET' && path === property + '/metadata') {
    const list = kind => [...google.fields].filter(f => f[0] === kind).map(f => ({apiName: f.slice(2), customDefinition: f.includes('custom')}));
    return [200, {name: path, dimensions: list('d'), metrics: list('m')}];
  }
  if (data && method === 'POST' && path === property + ':batchRunReports') {
    const e = wrong('BatchRunReportsRequest', body) || body.requests.length > 5 && 'More than 5 reports' || body.requests.map(r => wrongReport(r)).find(Boolean);
    return e ? refuse(e) : [200, {reports: body.requests.map(report), kind: 'analyticsData#batchRunReports'}];
  }
  if (data && method === 'POST' && path === property + ':runRealtimeReport') {
    const e = wrong('RunRealtimeReportRequest', body) || wrongReport(body, true);
    return e ? refuse(e) : [200, {dimensionHeaders: [], metricHeaders: [{name: 'activeUsers', type: 'TYPE_INTEGER'}], ...google.now && {rows: [{dimensionValues: [], metricValues: [{value: String(google.now)}]}]}, rowCount: google.now ? 1 : 0}];
  }
  return refuse('No such address');
}

async function listen(tab) {
  await tab.send('Fetch.enable', {patterns: [{urlPattern: '*://analytics*.googleapis.com/*'}]});
  const headers = Object.entries({'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization,content-type', 'Access-Control-Allow-Methods': 'GET,POST', 'Content-Type': 'application/json'}).map(([name, value]) => ({name, value}));
  tab.onRequest = async ({requestId, request: r}) => {
    const send = (responseCode, json) => tab.send('Fetch.fulfillRequest', {requestId, responseCode, responseHeaders: headers, body: Buffer.from(JSON.stringify(json)).toString('base64')}).catch(() => {});
    if (r.method === 'OPTIONS') return send(204, '');
    const [code, json] = respond(r.method, r.url, r.postData ? JSON.parse(r.postData) : undefined);
    if (code === 0) return tab.send('Fetch.failRequest', {requestId, errorReason: 'ConnectionReset'});
    if (google.slow) await sleep(google.slow);
    send(code, json);
  };
}

// ---- The test ----

const body = `document.querySelector('#an-body').innerText`, asked = name => google.log.filter(r => r.path.endsWith(name)), reports = () => asked(':batchRunReports').flatMap(r => r.body.requests);
const n = v => Math.round(v).toLocaleString('en-GB');
const wide = tab => tab.run(`return [document.documentElement.scrollWidth <= innerWidth, [...document.querySelectorAll('#analytics *')].filter(e => { const r = e.getBoundingClientRect(); return r.width && r.right > innerWidth + 1 && !e.closest('.an-scroll') && !e.closest('.an-hide') }).slice(0, 5).map(e => e.className.baseVal ?? e.className)]`);

await test(async () => {
  reset();
  await drop('board/live');
  await put('admins/' + ME, {name: 'Test'});
  await put('board/live', {every: 15, importantBelow: '', notice: {id: 'friday-1', on: false, en: {title: 'Friday: Surah Al-Kahf', subtitle: '', button: ''}, ur: {}, picture: '', opens: {kind: 'none'}, from: 1, until: 2, below: '', closable: true}});
  const a = await Tab.open('/analytics');
  await listen(a);
  await a.until(`shown('#sign-in [data-sign-in]')`); // nobody signed in: that forgets Google's permission
  await a.run(`sessionStorage.setItem('google local', 'no')`);
  await a.signIn(ME);

  step('Not connected');
  await a.until(`shown('#analytics .an-plain')`);
  check('says what to do, and what Google may show', await a.run(`return ${body}`), /Connect Google Analytics[\s\S]*hasn’t verified this app[\s\S]*Advanced/);
  check('no period to choose yet', await a.shown('#an-controls'), false);
  check('nothing was asked', google.log.length, 0);
  await a.shot('1440-not-connected');

  step('The example');
  const buttons = t => `[...document.querySelectorAll('#analytics button')].find(b => b.getClientRects().length && b.textContent.startsWith(${JSON.stringify(t)}))`, press = t => a.run(`${buttons(t)}.click()`);
  await press('See example numbers');
  await a.until(`document.querySelectorAll('#an-body .an-page > section').length === 7 && !$('.an-wait')`);
  check('the bar says so', await a.text('#an-example b'), 'Example numbers, not real');
  check('every card has numbers', await a.run(`return document.querySelectorAll('#an-body .an-none').length`), 0);
  await a.run(`scrollTo(0, 3000)`);
  check('the bar stays in sight', await a.run(`const r = $('#an-example').getBoundingClientRect(); return r.top >= 0 && r.bottom < innerHeight`));
  for (const days of [7, 90, 28]) {
    await a.click(`[data-days="${days}"]`);
    check(`${days} days: all sections, none empty`, await a.run(`return [$('[data-days="${days}"]').getAttribute('aria-pressed'), document.querySelectorAll('#an-body .an-page > section').length, document.querySelectorAll('#an-body .an-none, #an-body .an-wait').length]`), ['true', 7, 0]);
    await sleep(150);
    if (days !== 90) await a.shot(`1440-example-${days}`);
  }
  const once = await a.run(`return ${body}`);
  await press('Close example');
  await press('See example numbers');
  await sleep(100);
  check('the same numbers each time', await a.run(`return ${body}`), once);
  for (const width of [360, 390, 768, 1024]) {
    await a.size(width, 844);
    await sleep(250);
    check(`${width} px: nothing sticks out`, await wide(a), [true, []]);
    await a.shot(`${width}-example`);
  }
  await a.size(1440, 900);
  check('the example asked nobody', google.log.length, 0);
  await press('Close example');
  check('back where it was', [await a.shown('#an-example'), await a.shown('#analytics .an-plain'), await a.run(`return document.activeElement.textContent`)], [false, true, 'Analytics']);
  a.quiet('Not connected and example');

  step('Connecting, and finding the property');
  google.slow = 1500;
  await press('Connect Google Analytics');
  await a.until(`$('#an-refresh').disabled && $('.an-wait')`);
  await a.shot('1440-loading');
  google.slow = false;
  await a.until(`!$('.an-wait') && $('#an-state').textContent.includes('Loaded at')`, 'the numbers');
  check('Google accepts every request', google.refused, []);
  check('only our property is asked for numbers', [...new Set(google.log.filter(r => /:|metadata/.test(r.path)).map(r => r.property))], [OURS]);
  check('remembered', await a.run(`return localStorage['ga property']`), OURS);
  check('requests: finding it, then 7 groups and right now', [asked('accountSummaries').length, asked(':batchRunReports').length, asked(':runRealtimeReport').length, asked('/metadata').length], [2, 7, 1, 1]);
  check('no filter by stream when the app is alone', JSON.stringify(reports()).includes('streamId'), false);
  check('right now', await a.text('#an-state .pill'), 'Right now: 3 people');

  step('The numbers');
  const of = days => events.filter(e => inside(e, {startDate: add(TODAY, -days), endDate: add(TODAY, -1)})), was = days => events.filter(e => inside(e, {startDate: add(TODAY, -2 * days), endDate: add(TODAY, -days - 1)}));
  const named = (list, name) => list.filter(e => e.eventName === name), key = i => a.run(`return document.querySelectorAll('.an-keys > div')[${i}].querySelector('b').textContent`);
  const card = title => a.run(`return [...document.querySelectorAll('#an-body .an-card')].find(c => c.querySelector('h3')?.textContent === ${JSON.stringify(title)}).innerText`);
  const barsOf = title => a.run(`return [...[...document.querySelectorAll('#an-body .an-card')].find(c => c.querySelector('h3')?.textContent === ${JSON.stringify(title)}).querySelectorAll('li')].map(l => [l.querySelector('.an-name').textContent, l.querySelector('b').textContent])`);
  const now = of(28), before = was(28), seconds = l => sum(named(l, 'listened'), e => e.params.seconds);
  check('people', await key(0), n(distinct(now)));
  check('new people', await key(1), n(named(now, 'first_open').length));
  check('hours listened', await key(2), `${n(Math.round(seconds(now) / 60) / 60)} h`);
  check('recitations', await key(3), n(named(now, 'recitation_start').length));
  const days = l => sum([...new Set(l.map(e => e.date))], d => distinct(l.filter(e => e.date === d)));
  check('time in the app for each person and day', await key(4), `${Math.round(sum(now, e => e.engaged) / days(now) / 60)} min`);
  check('crash-free people are never rounded up', await key(5), `${(Math.floor(1000 * (1 - 1 / distinct(now))) / 10).toFixed(1)}%`);
  check('a change is said in words', await a.run(`return document.querySelector('.an-keys small').textContent`), new RegExp(`^(Up|Down) \\d+%, from ${distinct(before)}$|^The same`));
  const hours = named(now, 'listened').filter(e => e.params.reciter === 'ar.alafasy');
  check('reciters: name, hours, recitations', await card('Reciters'), new RegExp(`Mishary Alafasy[\\s\\S]*${Math.floor(Math.round(sum(hours, e => e.params.seconds) / 60) / 60)} h[\\s\\S]*${n(hours.length)} recitations`));
  check('an id without a name is made readable', await card('Reciters'), /Somebodynew/);
  check('surahs have their names', await card('Surahs'), /18\. Al-Kahf/);
  const top = named(now, 'listened').reduce((m, e) => { const k = (new Date(e.date).getUTCDay() + 6) % 7 * 24 + +e.hour; m[k] = (m[k] ?? 0) + e.params.seconds; return m }, {}), busiest = +Object.entries(top).sort((x, y) => y[1] - x[1] || x[0] - y[0])[0][0];
  check('the busiest hour, weeks from Monday', await card('When they listen'), new RegExp(`Busiest: ${['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][Math.floor(busiest / 24)]}, ${busiest % 12 || 12} ${busiest % 24 < 12 ? 'am' : 'pm'} to`));
  check('whose time zone', await card('When they listen'), /Asia\/Karachi/);
  check('countries', await card('Countries'), new RegExp(`Pakistan\\s*${distinct(now.filter(e => e.country === 'Pakistan'))}\\s*60%`));
  const cohort = events.filter(e => e.first >= add(TODAY, -36) && e.first <= add(TODAY, -2)), size = distinct(cohort), next = distinct(cohort.filter(e => e.date === add(e.first, 1)));
  check('how many come back the next day', await card('How many come back'), new RegExp(`The next day\\s*${Math.round(100 * next / size)}%`));
  const old = events.filter(e => e.first >= add(TODAY, -36) && e.first <= add(TODAY, -30)), late = distinct(old.filter(e => e.date === add(e.first, 28)));
  check('and after 28 days', await card('How many come back'), new RegExp(`After 28 days\\s*${late ? Math.round(100 * late / distinct(old)) + '%' : '0%'}`));
  check('a brand is not written twice', await card('Phones'), /^Phones\s+(?=[\s\S]*Samsung Galaxy A15)Infinix Hot 40i|^Phones\s+Samsung Galaxy A15[\s\S]*\nInfinix Hot 40i/);
  check('settings by name', [await card('Translation'), await card('Arabic script')].join(), /Fateh Muhammad Jalandhry \(Urdu\)[\s\S]*IndoPak/);
  check('sharing, with what failed', await card('Sharing'), new RegExp(`${n(named(now, 'share_made').length)} shared, ${named(now, 'share_failed').length} failed. 2.0 ayahs`));
  const behind = named(now, 'share_made').map(e => e.params.background).filter(Boolean), on = kind => behind.filter(b => b === kind).length;
  check('what is behind the videos, without the pictures', Object.fromEntries(await barsOf('Behind shared videos')), {'Plain colour': n(on('colour')), 'Moving video': n(on('video'))});
  check('saved surahs in size', await card('Saved by reciter'), new RegExp(`${named(now, 'download_done').length} surahs, `));
  const tapped = named(now, 'notice_card').filter(e => e.params.notice === 'friday-1');
  check('the notice on the board by its title, an older one by its id', await card('Notices on Home'), new RegExp(`(?=[\\s\\S]*Notice older-2)[\\s\\S]*Friday: Surah Al-Kahf\\s*${tapped.filter(e => e.params.step === 'shown').length}\\s*${tapped.filter(e => e.params.step === 'tap').length} \\(\\d+%\\)`));
  const push = name => named(now, 'notification_' + name).length;
  check('notifications, also those that came with the app open', await barsOf('Notifications'), [['Arrived', n(push('receive') + push('foreground'))], ['Opened', n(push('open'))], ['Swiped away', n(push('dismiss'))]]);
  check('how long a start takes', await card('How long a recitation takes to start'), /Online\s*2\.1 s\s*Saved on the phone\s*0\.3 s/);
  check('services', await card('Services the app asks'), new RegExp(`api\\.quran\\.com\\s*${n(4 * named(now, 'api_use').length)}\\s*${named(now, 'api_use').filter(e => e.params.failed).length} \\((under )?\\d+%\\)\\s*0\\.4 s`));
  check('links to Firebase', await a.run(`return [...document.querySelectorAll('#analytics a')].map(x => [x.href, x.target, x.rel])`), [['https://console.firebase.google.com/project/demo-oneverse/crashlytics', '_blank', 'noopener'], ['https://console.firebase.google.com/project/demo-oneverse/performance', '_blank', 'noopener']]);
  await a.shot('1440-numbers');

  step('Reading a chart by keyboard');
  const chart = `$('#analytics [role=slider]')`;
  // A key that writes nothing, which Tab.key does not know.
  const hit = async key => { for (const type of ['rawKeyDown', 'keyUp']) await a.send('Input.dispatchKeyEvent', {type, key, code: key, windowsVirtualKeyCode: {ArrowLeft: 37, Home: 36, Escape: 27}[key]}) };
  const value = () => a.run(`return ${chart}.getAttribute('aria-valuetext')`), last = await value();
  await a.run(`${chart}.focus()`);
  await hit('ArrowLeft');
  check('one day back', await value() !== last);
  check('its text', await value(), /^\w{3},? \d+ \w+, \d+, \d+ in the period before$/);
  check('the read-out is there, also with the keyboard', await a.run(`return !$('.an-tip').hidden && $('.an-tip').textContent.length > 10`));
  await hit('Home');
  check('the first day', await a.run(`return ${chart}.getAttribute('aria-valuenow')`), '0');
  await hit('Escape');
  check('Escape closes it', await a.run(`return $('.an-tip').hidden`));
  const box = await a.run(`const r = ${chart}.getBoundingClientRect(); return [r.left + r.width / 2, r.top + 80]`);
  await a.send('Input.dispatchMouseEvent', {type: 'mouseMoved', x: box[0], y: box[1]});
  check('the mouse shows it too, inside the chart', await a.run(`const t = $('.an-tip'), r = t.getBoundingClientRect(), f = t.parentNode.getBoundingClientRect(); return !t.hidden && r.left >= f.left && r.right <= f.right + 1`));
  await a.send('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 5, y: 5});
  await press('Hours');
  check('another line', await value(), / (h|min|s|h \d+ min), .* in the period before$/);
  await a.run(`[...document.querySelectorAll('.an-table')][0].open = true`);
  check('the table has every day', await a.run(`return document.querySelectorAll('.an-table')[0].querySelectorAll('tbody tr').length`), 28);
  await press('People');

  step('Another period');
  google.log = [];
  google.slow = 150;
  await a.click('[data-days="7"]');
  check('the old numbers stay while it loads', await a.run(`return [document.querySelectorAll('.an-keys b').length, $('#analytics').getAttribute('aria-busy'), document.querySelectorAll('.an-wait').length]`), [6, 'true', 0]);
  await a.until(`$('#analytics').getAttribute('aria-busy') === 'false'`);
  google.slow = false;
  check('people in 7 days', await key(0), n(distinct(of(7))));
  check('the days asked for', reports()[0].dateRanges, [{name: 'now', startDate: add(TODAY, -7), endDate: add(TODAY, -1)}, {name: 'before', startDate: add(TODAY, -14), endDate: add(TODAY, -8)}]);
  check('who came back is not asked again', [asked(':batchRunReports').length, asked('dataStreams').length, reports().some(r => r.cohortSpec)], [6, 0, false]);
  google.log = [];
  await a.click('[data-days="28"]');
  await a.until(`$('.an-keys b').textContent === '${n(distinct(now))}'`);
  check('one that was loaded is kept', google.log.length, 0);
  // Quickly there and back: what is shown fits the period.
  google.slow = 100;
  await a.run(`$('[data-days="90"]').click(); $('[data-days="7"]').click(); $('[data-days="90"]').click()`);
  await a.until(`$('#analytics').getAttribute('aria-busy') === 'false'`);
  google.slow = false;
  check('90 days', [await key(0), asked(':batchRunReports').length], [n(distinct(of(90))), 6]);
  await a.click('[data-days="28"]');
  google.log = [];
  google.now = 1;
  await a.click('#an-refresh');
  await a.until(`$('#an-state .pill').textContent === 'Right now: 1 person'`);
  check('refresh asks again, straight at the property it knows', [asked('accountSummaries').length, asked('dataStreams').length, asked(':batchRunReports').length], [0, 1, 7]);
  check('Google accepts every request', google.refused, []);
  check('the console has only the property that is closed to us', a.noise.splice(0).map(t => /403.*properties\/400/.test(t)), [true]);

  step('When a part fails');
  const noisy = () => a.noise.splice(0); // the browser writes each refused request in the console
  const bad = r => r.dimensions?.some(d => d.name === 'unifiedScreenName');
  google.fail = (path, b) => path.endsWith(':batchRunReports') && b.requests.some(bad) ? ERROR(400, 'INVALID_ARGUMENT', 'Please remove unifiedScreenName') : null;
  google.log = [];
  const refresh = async () => { await a.click('#an-refresh'); await a.until(`$('#analytics').getAttribute('aria-busy') === 'false'`) };
  await refresh();
  check('one report is refused: its card says so', await card('Screens'), /did not accept this question: Please remove unifiedScreenName/);
  check('the five of its group are asked alone', asked(':batchRunReports').length, 7 + 5);
  check('and are there', await card('Phones'), /Samsung/);
  google.fail = (path, b) => path.endsWith(':batchRunReports') && b.requests.some(r => r.cohortSpec || JSON.stringify(r).includes('customEvent:reciter')) ? ERROR(503, 'UNAVAILABLE') : path.endsWith(':runRealtimeReport') ? ERROR(500, 'INTERNAL') : null;
  await refresh();
  check('whole groups fail: the rest of the page stands', [await key(0), (await card('Reciters')).includes('could not load'), (await card('How many come back')).includes('could not load'), (await card('Screens')).includes('Home')], [n(distinct(now)), true, true, true]);
  check('without the people of right now', await a.text('#an-state .pill'), 'Loaded');
  await a.shot('1440-parts-fail');
  google.fail = () => ERROR(429, 'RESOURCE_EXHAUSTED');
  await refresh();
  check('nothing answers: the old numbers stay', await key(0), n(distinct(now)));
  check('the reason', await a.run(`return $('#an-note').innerText`), /limit for now is used up[\s\S]*These are the numbers from[\s\S]*Try again/);

  step('The hour is over');
  google.fail = () => SIGNED_OUT;
  await refresh();
  check('says so, and keeps the numbers', [await a.run(`return $('#an-note').innerText`).then(t => /connection to Google has run out[\s\S]*Connect again/.test(t)), await key(0)], [true, n(distinct(now))]);
  await a.shot('1440-run-out');
  google.fail = () => null;
  await press('Connect again');
  await a.until(`!$('#an-note').innerText && $('#analytics').getAttribute('aria-busy') === 'false'`);
  check('and goes on', (await card('Reciters')).includes('Mishary Alafasy'));
  noisy();

  step('A website in the same property');
  google.streams[OURS].push({name: OURS + '/dataStreams/9002', type: 'WEB_DATA_STREAM', webStreamData: {}});
  google.log = [];
  await refresh();
  const only = JSON.stringify({filter: {fieldName: 'streamId', stringFilter: {matchType: 'EXACT', value: '9001'}}});
  check('every report asks for the app alone', [reports().length, asked(':runRealtimeReport').length, [...reports(), asked(':runRealtimeReport')[0].body].every(r => JSON.stringify(r.dimensionFilter).includes(only))], [35, 1, true]);
  check('Google accepts every request', google.refused, []);
  check('the same numbers', await key(0), n(distinct(now)));

  step('A property that is not ours');
  google.streams[OURS].pop();
  for (const [kept, what] of [['properties/100', 'a website’s'], ['properties/777', 'one that is gone'], ['x', 'nonsense']]) {
    await a.run(`localStorage['ga property'] = '${kept}'`);
    google.log = [];
    await refresh();
    check(`${what}: looked for again`, [[...new Set(google.log.filter(r => /:|metadata/.test(r.path)).map(r => r.property))], await a.run(`return localStorage['ga property']`)], [[OURS], OURS]);
  }
  // The same package in another Firebase project: its number is not ours.
  const number = v => a.run(`(await import('/common.js')).fire.auth.app.options.messagingSenderId = ${v}`);
  await number(`'777'`);
  await refresh();
  check('another project with the same package is not ours', await a.run(`return ${body}`), /cannot see the statistics/);
  await number(`'555'`);
  await press('Try again');
  await a.until(`$('.an-keys b') && $('#analytics').getAttribute('aria-busy') === 'false'`);
  check('the right number is', await key(0), n(distinct(now)));
  const real = google.streams[OURS][0].androidAppStreamData.firebaseAppId;
  delete google.streams[OURS][0].androidAppStreamData.firebaseAppId;
  await refresh();
  check('nor one that does not say its project', await a.run(`return ${body}`), /cannot see the statistics/);
  google.streams[OURS][0].androidAppStreamData.firebaseAppId = real;
  await number('undefined');
  // Two that could both be ours: no numbers, and the Deletion page must not find one of them kept.
  google.streams['properties/200'][0].androidAppStreamData.packageName = PACKAGE;
  google.log = [];
  await press('Try again');
  await a.until(`${body}.includes('more than one place')`);
  check('two that fit: both are named', await a.run(`return ${body}`), new RegExp(`Default \\(200\\), Default \\(${OURS.split('/')[1]}\\)`));
  check('neither is asked for numbers', google.log.filter(r => /:|metadata/.test(r.path)), []);
  check('none is remembered', await a.run(`return localStorage['ga property'] ?? null`), null);
  await a.shot('1440-two');
  await a.size(360, 740);
  check('360 px: nothing sticks out', await wide(a), [true, []]);
  await a.shot('360-two');
  await a.size(1440, 900);
  google.streams['properties/200'][0].androidAppStreamData.packageName = 'com.example.other';
  await press('Try again');
  await a.until(`$('.an-keys b') && $('#analytics').getAttribute('aria-busy') === 'false'`);
  check('one again: remembered, with its numbers', [await a.run(`return localStorage['ga property']`), await key(0)], [OURS, n(distinct(now))]);

  step('No access');
  delete google.streams[OURS];
  await refresh();
  check('how to get it, for whom', await a.run(`return ${body}`), new RegExp(`${ME}[\\s\\S]*Property access management[\\s\\S]*Viewer`));
  check('no other property was asked for numbers', google.log.filter(r => /:|metadata/.test(r.path) && r.property !== OURS), []);
  await a.shot('1440-no-access');
  await a.size(360, 740);
  check('360 px: nothing sticks out', await wide(a), [true, []]);
  await a.shot('360-no-access');
  await a.size(1440, 900);

  step('The two services are off');
  google.fail = () => OFF;
  await press('Try again');
  await a.until(`${body}.includes('Two free Google services must be switched on once')`);
  check('links that open beside the page', await a.run(`return [...document.querySelectorAll('#analytics a')].map(x => [x.textContent, x.href, x.target, x.rel])`),
    ['data', 'admin'].map(k => [`Google Analytics ${k === 'data' ? 'Data' : 'Admin'} API`, `https://console.cloud.google.com/apis/library/analytics${k}.googleapis.com?project=demo-oneverse`, '_blank', 'noopener']));
  check('what to press', await a.run(`return ${body}`), /press Enable, wait a minute, then press Try again/);
  await a.shot('1440-services-off');
  await press('Try again');
  await a.until(`$('#analytics').getAttribute('aria-busy') === 'false'`);
  check('still off: still says so', await a.run(`return ${body}`), /Two free Google services/);
  // The one is on already, the other not yet.
  reset();
  google.fail = path => /metadata|:/.test(path) ? OFF : null;
  await press('Try again');
  await a.until(`$('#analytics').getAttribute('aria-busy') === 'false'`);
  check('only one of them is on: the same', await a.run(`return ${body}`), /Two free Google services/);
  reset();
  await press('Try again');
  await a.until(`$('.an-keys b') && $('#analytics').getAttribute('aria-busy') === 'false'`);
  check('on: the numbers', await key(0), n(distinct(now)));

  step('No internet');
  google.fail = () => [0];
  await a.go('/analytics');
  await a.until(`${body}.includes('could not load')`);
  check('says so, with a way on', await a.run(`return ${body}`), /No answer\. Check the internet[\s\S]*Try again[\s\S]*See example numbers/);
  google.fail = () => null;
  noisy();

  step('Nothing yet: no released version sends statistics');
  google.empty = true;
  google.now = 0;
  google.fields = new Set(PREDEFINED);
  google.log = [];
  await press('Try again');
  await a.until(`${body}.includes('No numbers yet')`);
  check('says why, and when', await a.run(`return ${body}`), /The connection works[\s\S]*does not send statistics yet[\s\S]*next release[\s\S]*a day or two/);
  check('no more is asked than that takes', [asked(':batchRunReports').length, asked(':runRealtimeReport').length], [1, 1]);
  check('the fields can be switched on before the release', await a.run(`return $('.an-switch').innerText`), /not switched on yet[\s\S]*from that day on/);
  await a.shot('1440-nothing-yet');
  await a.size(390, 844);
  check('390 px: nothing sticks out', await wide(a), [true, []]);
  await a.shot('390-nothing-yet');
  await a.size(1440, 900);
  a.quiet('Nothing yet');

  step('Fields that are not switched on');
  google.empty = false;
  google.log = [];
  await refresh();
  check('reports with such a field are not asked for', [google.refused, /custom(Event|User)/.test(JSON.stringify(reports()))], [[], false]);
  check('their cards say it', await card('Reciters'), /Not switched on yet/);
  check('the others are there', await card('Countries'), /Pakistan/);
  await a.shot('1440-not-switched-on');
  google.fail = (path, b, method) => method === 'POST' && /custom/.test(path) ? DENIED : null;
  const yes = async () => { await press('Switch them on'); await a.until(`$('#ask').open`); check('asks first', await a.text('#ask-text'), /^This adds \d+ fields to One Verse in Google Analytics/); await a.click('#ask-yes') };
  await yes();
  await a.says(/needs the role Editor/);
  noisy();
  google.fail = () => null;
  google.fields.add('d customEvent:surah'); // made by hand meanwhile
  google.log = [];
  await yes();
  await a.says(/^Switched on\. The first numbers/);
  await a.until(`!$('#an-body > .an-switch') && $('#analytics').getAttribute('aria-busy') === 'false'`);
  noisy();
  const created = google.log.filter(r => r.method === 'POST' && /custom/.test(r.path)), names = r => [r.path.split('/').pop(), r.body.scope, r.body.parameterName, r.body.measurementUnit ?? ''].join(' ');
  check('exactly the ones the app sends', created.map(names), [...EVENT.map(p => `customDimensions EVENT ${p} `), ...USER.map(p => `customDimensions USER ${p} `), ...Object.entries(AMOUNTS).map(([p, u]) => `customMetrics EVENT ${p} ${u}`)]);
  check('one of them, word for word', created.find(r => r.body.parameterName === 'load_ms').body, {parameterName: 'load_ms', displayName: 'Time to start', measurementUnit: 'MILLISECONDS', scope: 'EVENT'});
  check('every name in Google’s list only once', new Set(created.map(r => r.body.displayName)).size, created.length);
  check('only in our property', [...new Set(created.map(r => r.property))], [OURS]);
  check('Google accepts every request', google.refused, []);
  check('then the reports are there', await card('Reciters'), /Mishary Alafasy/);

  step('What was switched on fills later');
  google.fields = new Set(PREDEFINED); // Google's list is behind
  await refresh();
  check('no second box, and the cards say when', [await a.shown('#an-body > .an-switch'), await card('Reciters')].join(), /^false,[\s\S]*Switched on\. The first numbers are here in a day or two/);

  step('Numbers from a part of the data');
  reset();
  google.sampled = true;
  await refresh();
  check('says so', await a.text('.an-end'), /from a part of the data/);

  step('Another page and back, and signing out');
  google.log = [];
  await a.click('nav a[href="/notice"]');
  await a.click('nav a[href="/analytics"]');
  check('nothing is asked again', [google.log.length, await key(0)], [0, n(distinct(now))]);
  for (const width of [360, 390, 768, 1440]) {
    await a.size(width, 844);
    await sleep(200);
    check(`${width} px: nothing sticks out`, await wide(a), [true, []]);
  }
  await a.click('#sign-out');
  await a.until(`shown('#login')`);
  check('the numbers are gone from the page', await a.run(`return $('#analytics').childElementCount`), 0);
  await a.signIn(ME);
  await a.until(`$('.an-keys b') && $('#analytics').getAttribute('aria-busy') === 'false'`);
  check('and are loaded anew', asked(':batchRunReports').length, 7);
  google.slow = 600;
  await a.click('#an-refresh');
  await sleep(300);
  await a.click('#sign-out');
  await a.until(`shown('#login')`);
  await sleep(1500);
  google.slow = false;
  check('signed out while it loads: nothing comes back', await a.run(`return $('#analytics').childElementCount`), 0);
  a.quiet('To the end');
  check('Google accepted every request', google.refused, []);
  check('names in the page’s own list are the app’s', EVENT.every(p => page.includes(p)));
});

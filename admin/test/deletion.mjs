// Deletion requests. Google Analytics is played by this file. How to run it: admin/README.md.
import {randomBytes} from 'node:crypto';
import {STORE, DOCS, Tab, check, drop, put, raw, sleep, step, stored, test} from './chrome.mjs';

const ME = 'deletion@example.com', DAY = 864e5, GOOGLE = 'https://analyticsadmin.googleapis.com/';
const code = () => randomBytes(16).toString('hex'), ago = days => new Date(Date.now() - days * DAY);
const day = ms => new Date(ms).toLocaleDateString('en-GB', {day: 'numeric', month: 'short', year: 'numeric'});
const codes = async () => ((await raw('deletions?pageSize=300')).documents ?? []).map(d => d.name.split('/').pop());
const clear = async () => { for (const c of await codes()) await drop('deletions/' + c) };
const isDone = async c => !!(await stored('deletions/' + c))?.done;

test(async () => {
  await clear();
  await put('admins/' + ME, {name: 'Test'});

  // Google Analytics: which property has which app, what it was asked, and what it says to a code.
  const asked = [], deleted = [];
  let apps = {1: 'com.nasihun.oneverse.test', 2: 'com.example.other', 3: 'com.nasihun.oneverse'}, says = () => [200, {deletionRequestTime: new Date().toISOString()}], summaries = null;
  const error = (http, status, message, reason) => [http, {error: {code: http, status, message, details: reason && [{'@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason}]}}];
  const google = ({url, method, postData}) => {
    asked.push(`${method} ${url.slice(GOOGLE.length)}`);
    const [, property, streams] = url.match(/(properties\/\d+)(\/dataStreams)?/) ?? [];
    if (url.endsWith(':submitUserDeletion')) {
      const body = JSON.parse(postData), answer = says(body.appInstanceId);
      if (answer[0] === 200) deleted.push([property, body]);
      return answer;
    }
    if (summaries) return summaries;
    if (streams) return [200, {dataStreams: [{name: property + '/dataStreams/9', type: 'ANDROID_APP_DATA_STREAM', androidAppStreamData: {packageName: apps[property.slice(11)], firebaseAppId: `1:${property.slice(11)}00:android:abc`}}]}];
    // In two pages, the way Google cuts a long list.
    const all = Object.keys(apps).map(n => ({property: 'properties/' + n, displayName: 'Property ' + n}));
    return [200, url.includes('pageToken') ? {accountSummaries: [{account: 'accounts/2', propertySummaries: all.slice(2)}, {account: 'accounts/3'}]}
      : {accountSummaries: [{account: 'accounts/1', propertySummaries: all.slice(0, 2)}], nextPageToken: 'more'}];
  };
  const play = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: GOOGLE + '*'}]});
    t.onRequest = ({requestId, request}) => {
      const allow = [{name: 'Access-Control-Allow-Origin', value: '*'}, {name: 'Access-Control-Allow-Headers', value: '*'}];
      if (request.method === 'OPTIONS') return t.send('Fetch.fulfillRequest', {requestId, responseCode: 204, responseHeaders: allow});
      check('with the permission of who is signed in', request.headers.Authorization, 'Bearer local');
      const [responseCode, body] = google(request);
      t.send('Fetch.fulfillRequest', {requestId, responseCode, responseHeaders: allow, body: Buffer.from(JSON.stringify(body)).toString('base64')});
    };
  };

  const a = await Tab.open('/deletion');
  await play(a);
  await a.until(`shown('[data-sign-in]')`);
  await a.signIn(ME);
  const ready = `shown('#de-body') && !$('#app').classList.contains('busy')`;
  await a.until(ready);
  const rows = id => a.run(`return [...document.querySelectorAll('#${id} tbody')].map(b => [...b.querySelectorAll('td')].map(c => c.textContent.trim()).join('|'))`);
  const press = (c, label) => a.run(`[...[...document.querySelectorAll('#de-waiting tbody')].find(b => b.textContent.includes('${c}')).querySelectorAll('button')].find(b => (b.ariaLabel ?? b.textContent) === '${label}').click()`);
  const reload = async () => { await a.go('/deletion'); await a.until(ready) };

  step('Nobody is waiting');
  check('state', await a.text('#de-state'), /^Nothing waitingThe app promises that we ask Google within 7 days$/);
  check('it says how requests come', await a.shown('#de-nothing'));
  check('no lists, no buttons for them', [await a.shown('#de-waiting'), await a.shown('#de-past'), await a.shown('#de-all')], [false, false, false]);
  await a.shot('1440-deletion-empty');

  step('The app asks');
  const first = code(), name = `${DOCS}/deletions/${first}`;
  const r = await fetch(`${STORE}/v1/${DOCS}:commit`, {method: 'POST', body: JSON.stringify({writes: [{update: {name, fields: {}}, currentDocument: {exists: false}, updateTransforms: [{fieldPath: 'at', setToServerValue: 'REQUEST_TIME'}]}]})});
  check('the request of the app is taken', r.status, 200);
  await reload();
  check('it is on the page', await rows('de-waiting'), [`${first}|${day(Date.now())}|${day(Date.now() + 7 * DAY)}|Mark as doneDelete at Google`]);
  check('one waiting: no "Delete all"', [await a.text('#de-state .pill'), await a.shown('#de-all')], ['1 waiting', false]);
  a.quiet('Up to here');

  step('Delete at Google, in one click');
  await a.click('#de-waiting .gold2');
  await a.says(/^Google was asked\. It finishes by \d+ \w+ \d{4}\.$/);
  check('to the property that has the app, and with nothing but the code', deleted, [['properties/3', {appInstanceId: first}]]);
  check('what was asked', asked, ['GET v1beta/accountSummaries?pageSize=200', 'GET v1beta/accountSummaries?pageSize=200&pageToken=more',
    ...[1, 2, 3].map(n => `GET v1beta/properties/${n}/dataStreams?pageSize=200`), 'POST v1alpha/properties/3:submitUserDeletion']);
  check('the property is remembered', await a.run(`return localStorage.getItem('ga property')`), 'properties/3');
  check('marked as done', await isDone(first));
  check('and moved to Done', [await rows('de-waiting'), await rows('de-done')], [[], [`${first}|${day(Date.now())}|${day(Date.now() + 63 * DAY)}|Google told ${day(Date.now())}`]]);
  check('the cursor is not lost', await a.run('return document.activeElement.id'), 'de-w');

  step('Several, one of them overdue, some done long ago');
  const [late, mid, fresh, old, older] = [code(), code(), code(), code(), code()];
  await put('deletions/' + fresh, {at: ago(1)});
  await put('deletions/' + late, {at: ago(9)});
  await put('deletions/' + mid, {at: ago(3)});
  await put('deletions/' + old, {at: ago(70), done: ago(64)});
  await put('deletions/' + older, {at: ago(90), done: ago(88)});
  asked.length = deleted.length = 0;
  await reload();
  check('the most urgent first', (await rows('de-waiting')).map(s => s.slice(0, 32)), [late, mid, fresh]);
  check('the last one that was done first', (await rows('de-done')).map(s => s.slice(0, 32)), [first, old, older]);
  check('overdue is marked', (await rows('de-waiting')).map(s => s.includes('Overdue')), [true, false, false]);
  check('state', await a.text('#de-state'), /^3 waitingOne is overdue\. The app promises/);
  check('finished ones say so', (await rows('de-done')).map(s => s.split('|').pop()), [`Google told ${day(Date.now())}`, 'Finished', 'Finished']);
  for (const width of [1440, 1150, 1024, 390, 360]) {
    await a.size(width, 900);
    check(`fits in ${width} px`, await a.run(`return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll('main *')].every(e => !e.getClientRects().length || e.getBoundingClientRect().right <= ${width})`));
    await a.shot(`${width}-deletion`);
  }
  await a.size(1440, 900);

  step('A code Google does not know');
  says = c => c === mid ? error(404, 'NOT_FOUND', 'Requested entity was not found.') : [200, {deletionRequestTime: '2026-12-25T00:00:00Z'}];
  await a.click('#de-all');
  check('it asks first', await a.text('#ask-title'), 'Delete all 3 at Google?');
  await a.click('#ask button[value=""]');
  await sleep(300);
  check('Cancel: nothing is asked', asked, []);
  await a.click('#de-all');
  await a.click('#ask-yes');
  await a.says(/^Google was asked for 2\. It finishes by .* 1 not known to Google: see the list\.$/);
  check('the others are deleted', deleted.map(([p, b]) => p + ' ' + b.appInstanceId), ['properties/3 ' + late, 'properties/3 ' + fresh]);
  check('after a new visit it looks again whether the property is the right one', asked[0], 'GET v1beta/properties/3/dataStreams?pageSize=200');
  check('and does not search for it again', asked.length, 4);
  check('its line says what that means', (await rows('de-waiting')).join(), /does not know this code \(it says: Requested entity was not found\).*press “Mark as done”/);
  check('it is still waiting', [await isDone(late), await isDone(mid), await isDone(fresh)], [true, false, true]);
  a.noise = a.noise.filter(n => !/404/.test(n)); // Chrome's own line about the answer
  for (const width of [1440, 390]) await a.size(width, 900), await a.shot(`${width}-deletion-unknown`);
  await a.size(1440, 900);

  step('By hand');
  await a.send('Browser.grantPermissions', {origin: 'http://127.0.0.1:5055', permissions: ['clipboardReadWrite', 'clipboardSanitizedWrite']}).catch(() => {});
  await press(mid, 'Copy code');
  await a.says(/code is (copied|selected)/);
  check('the code is copied', await a.run('return navigator.clipboard.readText()').catch(() => a.run('return getSelection().toString()')), mid);
  await a.click('#de-hand summary');
  check('how to do it, and where', [await a.text('#de-hand'), await a.run(`return $('#de-hand a').href + $('#de-hand a').target`)].join(), /User explorer.*analytics\.google\.com\/analytics\/web\/_blank/s);
  await a.shot('1440-deletion-by-hand');
  await press(mid, 'Mark as done');
  check('it asks first', await a.text('#ask-text'), /cannot go back to waiting/);
  await a.click('#ask-yes');
  await a.says(/^Marked as done/);
  check('done, and Google was not asked again', [await isDone(mid), deleted.length], [true, 2]);

  step('Remove the finished ones');
  await a.click('#de-clear');
  check('it asks first', await a.text('#ask-text'), /^2 requests that Google has finished/);
  await a.click('#ask-yes');
  await a.says(/^Removed/);
  check('only those older than 63 days are gone', (await codes()).sort(), [first, late, mid, fresh].sort());
  check('the button too', await a.shown('#de-clear'), false);
  a.quiet('All of this');

  step('When it does not work');
  const bad = code();
  await put('deletions/' + bad, {at: ago(2)});
  const fails = async (what, answer, words) => {
    says = () => answer;
    await a.click('#de-waiting .gold2');
    await a.says(words);
    check(`${what}: still waiting`, [await isDone(bad), (await rows('de-waiting')).length], [false, 1]);
  };
  deleted.length = 0;
  await reload();
  await fails('the API is off', error(403, 'PERMISSION_DENIED', 'Google Analytics Admin API has not been used in project 1 before or it is disabled.', 'SERVICE_DISABLED'), /not switched on yet\. What to do is below/);
  check('where to switch it on', await a.run(`return [shown('#de-off'), $('#de-enable').href, $('#de-enable').target, $('#de-hand').open]`),
    [true, 'https://console.cloud.google.com/apis/library/analyticsadmin.googleapis.com?project=demo-oneverse', '_blank', true]);
  for (const width of [1440, 390]) await a.size(width, 900), await a.shot(`${width}-deletion-api-off`);
  await a.size(1440, 900);
  await fails('no right to', error(403, 'PERMISSION_DENIED', 'User does not have sufficient permissions for this property.'), /needs the Editor role/);
  check('the line about the API is gone', await a.shown('#de-off'), false);
  await fails('the permission lacks the scope', error(403, 'PERMISSION_DENIED', 'Request had insufficient authentication scopes.', 'ACCESS_TOKEN_SCOPE_INSUFFICIENT'), /leave its box ticked/);
  await fails('the permission ran out', error(401, 'UNAUTHENTICATED', 'Request had invalid authentication credentials.'), /Press the button again/);
  await fails('too often', error(429, 'RESOURCE_EXHAUSTED', 'Quota exceeded.'), /limit for now/);
  await fails('Google is down', error(503, 'UNAVAILABLE', 'The service is currently unavailable.'), /^No answer/);
  check('nothing was deleted by all this', deleted, []);
  // Google was asked, but the database does not answer: the next try only marks it.
  says = () => [200, {}];
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#de-waiting .gold2');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await a.click('#de-waiting .gold2');
  await a.says(/^Google was asked/);
  check('asked once, marked in the end', [deleted.length, await isDone(bad)], [1, true]);

  step('The right property, and no other');
  const last = code();
  await put('deletions/' + last, {at: ago(1)});
  deleted.length = 0;
  const other = async (kept, words) => {
    await a.run(`localStorage.setItem('ga property', '${kept}')`);
    await reload();
    asked.length = 0;
    await a.click('#de-waiting .gold2');
    await a.says(words);
  };
  apps = {1: 'com.nasihun.oneverse.test', 2: 'com.example.other'};
  await other('properties/2', /no Google Analytics property with the app One Verse/);
  check('one without the app is not used, also when it was remembered', deleted, []);
  await a.shot('1440-deletion-no-property');
  apps = {4: 'com.nasihun.oneverse', 5: 'com.nasihun.oneverse'};
  await other('', /more than one Google Analytics property/);
  check('two that have it: it does not guess', deleted, []);
  // The real project has a number, and each app's id starts with it.
  await a.run(`localStorage.removeItem('ga property')`);
  await reload();
  await a.run(`(await import('/common.js')).fire.auth.app.options.messagingSenderId = '600'`);
  await a.click('#de-waiting .gold2');
  await a.says(/no Google Analytics property with the app One Verse/);
  check('the same app in another Firebase project is not ours', deleted, []);
  summaries = error(403, 'PERMISSION_DENIED', 'x', 'SERVICE_DISABLED');
  await other('properties/5', /not switched on yet/);
  check('the API is off: said here as well', await a.shown('#de-off'));
  summaries = null;
  await a.run(`localStorage.removeItem('ga property')`);
  await reload();
  await a.run(`(await import('/common.js')).fire.auth.app.options.messagingSenderId = '500'`);
  await a.click('#de-waiting .gold2');
  await a.says(/^Google was asked/);
  check('the one of our Firebase project, and it is remembered', [deleted, await a.run(`return localStorage.getItem('ga property')`)], [[['properties/5', {appInstanceId: last}]], 'properties/5']);

  step('Not connected, and two windows');
  const [x, y] = [code(), code()];
  await put('deletions/' + x, {at: ago(2)});
  await put('deletions/' + y, {at: ago(1)});
  await reload();
  await a.run(`sessionStorage.setItem('google local', 'no')`);
  await a.click('#de-waiting .gold2');
  await a.says(/^Google was asked/);
  check('the same click asks for the permission', await isDone(x));
  const before = (await stored('deletions/' + x)).done;
  check('the next one has the cursor', await a.run(`return document.activeElement.closest('tbody').textContent.includes('${y}')`));
  await drop('deletions/' + y);
  await a.click('#de-waiting .gold2');
  await a.says(/^Google was asked/);
  check('removed in another window: it does not come back', [await stored('deletions/' + y), await rows('de-waiting')], [null, []]);
  const z = code();
  await put('deletions/' + z, {at: ago(2)});
  await reload();
  await put('deletions/' + z, {at: ago(2), done: ago(1)});
  await press(z, 'Mark as done');
  await a.click('#ask-yes');
  await a.says(/^Marked as done/);
  check('done in another window: the first time stays', Date.now() - new Date((await stored('deletions/' + z)).done) > 0.9 * DAY);
  check('and others keep theirs', (await stored('deletions/' + x)).done, before);

  step('The keyboard, names, and a page from before');
  await put('deletions/' + code(), {at: ago(2)});
  await reload();
  await a.run(`$('#deletion h1').focus()`);
  const order = [];
  for (let i = 0; i < 4; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.textContent) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order, ['Copy code', 'Mark as done', 'Delete at Google', 'Delete by hand in Google Analytics instead']);
  check('each button says for which code', await a.run(`return [...document.querySelectorAll('#de-waiting button')].every(b => $('#' + b.getAttribute('aria-describedby'))?.tagName === 'CODE')`));
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/deletion"]');
  await a.says(/^No answer/);
  check('it can be tried again', await a.shown('#deletion [data-reload]'));
  await a.send('Network.setBlockedURLs', {urls: []});
  await a.click('#deletion [data-reload]');
  await a.until(`${ready} && !$('#deletion .say').textContent`);
  check('and is there', (await rows('de-waiting')).length, 1);
  await clear();
  await drop('admins/' + ME);
});

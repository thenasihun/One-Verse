// Send a notification. Google's messaging is played by this file, so nothing goes to a phone. How to run it: admin/README.md.
import {Tab, check, drop, put, raw, sleep, step, stored, test} from './chrome.mjs';

const ME = 'notifications@example.com', DAY = 864e5, FCM = 'https://fcm.googleapis.com/', SEND = 'POST v1/projects/demo-oneverse/messages:send';
const PICTURES = 'https://pictures.example.com/', CODE = 'cJ4_x-7:APA91b' + 'Q7'.repeat(64), CODE2 = CODE.replace('cJ4', 'dK5');
const ids = async c => ((await raw(c + '?pageSize=300')).documents ?? []).map(d => d.name.split('/').pop());
const clear = async () => { for (const c of ['sent', 'phones']) for (const id of await ids(c)) await drop(`${c}/${id}`) };
const sent = async () => Promise.all((await ids('sent')).map(id => stored('sent/' + id)));
const today = new Date().toLocaleDateString('en-CA');

// The fields of a message, from firebase.google.com/docs/reference/fcm/rest/v1/projects.messages (December 2026).
const TEXT = 'string', MAP = {any: TEXT};
const MESSAGE = {
  token: TEXT, topic: TEXT, condition: TEXT, data: MAP, notification: {title: TEXT, body: TEXT, image: TEXT}, fcm_options: {analytics_label: TEXT},
  android: {collapse_key: TEXT, priority: ['NORMAL', 'HIGH'], ttl: /^\d+s$/, restricted_package_name: TEXT, data: MAP, notification: {title: TEXT, body: TEXT, icon: TEXT, color: /^#[0-9a-f]{6}$/i, sound: TEXT, tag: TEXT, click_action: TEXT, channel_id: TEXT, image: TEXT}},
};
function wrong(v, type, at = 'message') {
  if (type === TEXT || type instanceof RegExp || Array.isArray(type)) return typeof v !== 'string' || !v || type instanceof RegExp && !type.test(v) || Array.isArray(type) && !type.includes(v) ? [`${at}: ${v}`] : [];
  return Object.entries(v).flatMap(([k, x]) => type.any ? wrong(x, type.any, `${at}.${k}`) : type[k] ? wrong(x, type[k], `${at}.${k}`) : [`${at} has no ${k}`]);
}

test(async () => {
  await clear();
  await put('admins/' + ME, {name: 'Test'});

  // Google: what it got, and what it says to a message.
  const got = [];
  const error = (http, status, message, code) => [http, {error: {code: http, status, message, details: code ? [{'@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: code}] : []}}];
  const fine = () => [200, {name: 'projects/demo-oneverse/messages/1'}];
  let says = fine;
  const play = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: FCM + '*'}, {urlPattern: PICTURES + '*'}]});
    t.onRequest = async ({requestId, request: {url, method, headers, postData}}) => {
      const fill = (responseCode, body = '', more = []) => t.send('Fetch.fulfillRequest', {requestId, responseCode, body: Buffer.from(body).toString('base64'),
        responseHeaders: [{name: 'Access-Control-Allow-Origin', value: '*'}, {name: 'Access-Control-Allow-Headers', value: '*'}, ...more]});
      if (url.startsWith(PICTURES)) {
        const [, w, h] = url.match(/(\d+)x(\d+)/) ?? [];
        if (headers.Referer) check('the picture is not told where it is asked from', headers.Referer, undefined);
        return w ? fill(200, `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="100%" height="100%" fill="#1d6b52"/><circle cx="50%" cy="50%" r="${h / 4}" fill="#e2be4f"/></svg>`, [{name: 'Content-Type', value: 'image/svg+xml'}]) : fill(404);
      }
      if (method === 'OPTIONS') return fill(204);
      const {message, ...more} = JSON.parse(postData);
      got.push({to: `${method} ${url.slice(FCM.length)}`, key: headers.Authorization, more, message});
      const answer = await says(message);
      answer ? fill(answer[0], JSON.stringify(answer[1])) : t.send('Fetch.failRequest', {requestId, errorReason: 'ConnectionReset'});
    };
  };
  const taken = () => got.splice(0).map(g => {
    check('to Google, with the permission of who is signed in', [g.to, g.key, g.more], [SEND, 'Bearer local', {}]);
    check('only fields Google knows, and one goal', [wrong(g.message, MESSAGE), ['token', 'topic', 'condition'].filter(k => k in g.message).length], [[], 1]);
    check('nothing in data that Google keeps for itself', Object.keys(g.message.data).filter(k => /^(from|message_type|google\.|gcm\.)/.test(k)), []);
    return g.message;
  });

  const a = await Tab.open('/notifications');
  await play(a);
  await a.until(`shown('[data-sign-in]')`);
  await a.signIn(ME);
  const ready = `shown('#pu-body') && !$('#app').classList.contains('busy')`;
  await a.until(ready);
  const set = (id, v, t = a) => t.run(`const e = $('#pu-${id}'); if (!shown('#pu-${id}')) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(v)};
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur()`);
  const list = id => a.run(`return [...document.querySelectorAll('#pu-${id} li')].map(l => [...l.querySelectorAll('b, small')].map(e => e.textContent).join('|'))`);
  const steps = () => a.run(`return [...document.querySelectorAll('#notifications .steps li')].map(l => [...l.querySelectorAll('b, small, .btn')].map(e => e.textContent.trim()).join('|'))`);
  const question = async () => { await a.until(`$('#ask').open`); return a.run(`return ['title', 'text', 'yes'].map(k => $('#ask-' + k).textContent)`) };
  const reload = async (t = a) => { await t.go('/notifications'); await t.until(ready) };
  const lang = l => a.click(`[data-pu-lang=${l}]`);
  const sizes = async (name, widths = [1440, 390, 360]) => { for (const w of widths) await a.size(w, 900), await a.shot(`${w}-notifications-${name}`); await a.size(1440, 900) };

  step('Nothing yet');
  check('the heading and the tab', [await a.text('#notifications h1'), await a.run('return document.title')], ['Send a notification', 'Send a notification · One Verse admin']);
  check('connected', await a.text('#pu-state'), /^ConnectedGoogle lets you send from here/);
  check('the two steps', await steps(), ['Send to my phone|Add your phone first|Add a phone', 'Send to everyone|People who allow news from One Verse|Send']);
  check('the week', await a.text('#pu-week'), 'This is the first of two for this week. A third asks you to confirm, because too many make people uninstall.');
  check('it says that no released app receives them', await a.text('#pu-form'), /No version of the app in Google Play receives notifications yet/);
  check('nothing sent, no phones', [await list('past'), await list('phones')], [['Nothing yet'], []]);
  check('no word about the card plan', await a.run(`return /plan|card|billing/i.test($('#notifications').textContent)`), false);
  await sizes('empty');

  step('Mistakes');
  await a.click('#pu-send');
  await a.says(/^Not sent\. Write a title\.$/);
  check('the field is marked and has the focus', await a.run(`return [$('#pu-e-title').textContent, $('#pu-title').ariaInvalid, document.activeElement.id]`), ['Write a title.', 'true', 'pu-title']);
  await set('title', 'Surah Al-Kahf on Friday');
  check('gone once it is written', [await a.text('#pu-e-title'), await a.text('#notifications .say')], ['', '']);
  await set('kind', 'surah');
  await set('surah', '18');
  await set('ayah', '111');
  check('an ayah that is not there', await a.text('#pu-e-ayah'), 'Al-Kahf has ayahs 1 to 110.');
  await a.click('#pu-send');
  await a.says(/^Not sent\. Al-Kahf has ayahs/);
  await set('ayah', '10');
  await set('kind', 'web');
  await a.click('#pu-send');
  await a.says(/^Not sent\. Write the whole link, starting with https/);
  await set('url', 'javascript:alert(1)');
  check('only https', await a.text('#pu-e-url'), /starting with https/);
  await set('url', 'https://nasihun.com/one-verse');
  await lang('ur');
  await set('text', 'جمعہ کا دن');
  await lang('en');
  await a.click('#pu-send');
  await a.says(/^Not sent\. Write the Urdu title too/);
  check('it goes to the Urdu', await a.run(`return [$('[data-pu-lang=ur]').ariaPressed, document.activeElement.id, $('#pu-title').dir, $('#pu-title').lang]`), ['true', 'pu-title', 'rtl', 'ur']);
  await set('text', '');
  await lang('en');
  await set('image', PICTURES + 'gone.jpg');
  await a.until(`/does not load/.test($('#pu-e-image').textContent)`);
  await a.click('#pu-send');
  await a.says(/^Not sent\. This picture does not load/);
  await set('image', 'https://example.com/a.webp');
  check('a kind not every phone shows', await a.text('#pu-e-image'), /JPG or a PNG/);
  await set('image', PICTURES + '500x500.png');
  await a.until(`/It is 500 by 500/.test($('#pu-n-image').textContent)`);
  await set('image', PICTURES + '1200x600.png');
  await a.until(`shown('#pu-v-img')`);
  check('a wide picture is fine', await a.text('#pu-n-image'), /^JPG or PNG, twice as wide as high, under 1 MB/);
  check('Google got nothing so far', got, []);
  await a.noise.splice(0); // the picture that was not there

  step('The preview');
  const preview = () => a.run(`return [$('#pu-v-title').textContent, $('#pu-v-text').textContent, $('#pu-card').lang, $('#pu-card').dir, $('#pu-d-number').textContent, $('#pu-d-title').textContent, $('#pu-d-text').textContent, $('#pu-d-arabic').textContent]`);
  await set('text', 'Read it today, <b>or</b> listen.');
  check('a web page', await preview(), ['Surah Al-Kahf on Friday', 'Read it today, <b>or</b> listen.', 'en', 'ltr', '', 'nasihun.com', 'In the browser', '']);
  await set('text', 'Read it today, or listen on the way.');
  await set('kind', 'screen');
  await set('screen', 'playlists');
  check('a screen', (await preview()).slice(5, 7), ['Playlists', 'In the app']);
  await set('kind', 'none');
  check('just the app', (await preview()).slice(5, 7), ['One Verse', 'As it was left']);
  await set('kind', 'surah');
  await set('surah', '18');
  await set('ayah', '10');
  check('a surah', (await preview()).slice(4, 7), ['18', 'Al-Kahf', 'Ayah 10 of 110']);
  await lang('ur');
  check('no Urdu: everyone gets the English', [await a.shown('#pu-no-urdu'), (await preview())[0]], [true, 'Surah Al-Kahf on Friday']);
  await set('title', 'جمعہ کو سورۃ الکہف');
  await set('text', 'آج پڑھیں، یا راستے میں سنیں۔');
  check('the Urdu', (await preview()).slice(0, 4), ['جمعہ کو سورۃ الکہف', 'آج پڑھیں، یا راستے میں سنیں۔', 'ur', 'rtl']);
  await sizes('urdu');
  await lang('en');

  step('My phones');
  await a.click('#pu-try');
  check('without a phone it leads to adding one', await a.run(`return document.activeElement.id`), 'pu-name');
  await a.click('#pu-new [type=submit]');
  check('both are asked for', [await a.text('#pu-e-name'), await a.text('#pu-e-code')], ['Write a name, for example My Samsung.', 'This is not the whole code. Copy it again on the phone.']);
  await sizes('add-phone');
  await set('name', 'My Samsung');
  await set('code', ` ${CODE.slice(0, 60)}\n${CODE.slice(60)} `);
  await a.click('#pu-new [type=submit]');
  await a.says(/^Added My Samsung\.$/);
  const [phone] = await ids('phones');
  check('in the database, without the line break', await stored('phones/' + phone), {name: 'My Samsung', token: CODE});
  check('on the page, the form is closed, the focus is on "Add a phone"', [await list('phones'), await a.shown('#pu-new'), await a.run('return document.activeElement.id')], [['My Samsung'], false, 'pu-add']);
  check('one phone: nothing to choose', await a.shown('#pu-phone'), false);
  await a.click('#pu-add');
  await set('name', 'Another');
  await set('code', CODE);
  await a.click('#pu-new [type=submit]');
  check('the same phone twice', await a.text('#pu-e-code'), 'This phone is there already, as My Samsung.');
  await set('name', 'my samsung');
  await set('code', CODE2);
  await a.click('#pu-new [type=submit]');
  await a.says(/^my samsung has its new code\.$/);
  check('the same name: its new code, no second phone', [await ids('phones'), (await stored('phones/' + phone)).token], [[phone], CODE2]);

  step('Send to my phone');
  check('step 1 knows it is in two languages', (await steps())[0], 'Send to my phone|English and Urdu, as two notifications|Send');
  await a.click('#pu-try');
  await a.says(/^Sent to my samsung, in English and in Urdu\. Look at the phone\.$/);
  const tries = taken(), tags = tries.map(m => m.android?.notification.tag);
  const to = (goal, title, body, tag, label) => ({...goal, notification: {title, body, image: PICTURES + '1200x600.png'}, data: {kind: 'surah', surah: '18', ayah: '10'},
    android: {priority: 'NORMAL', ttl: '86400s', notification: {channel_id: 'ov_news', tag}}, fcm_options: {analytics_label: label}});
  const EN = ['Surah Al-Kahf on Friday', 'Read it today, or listen on the way.'], UR = ['جمعہ کو سورۃ الکہف', 'آج پڑھیں، یا راستے میں سنیں۔'];
  check('exactly this went to Google', tries, [to({token: CODE2}, ...EN, tags[0], 'test'), to({token: CODE2}, ...UR, tags[1], 'test')]);
  check('two tags, or the second would replace the first', tags[0] !== tags[1] && tags.every(t => /^[\w-]{8,64}$/.test(t)));
  let [log] = await sent();
  check('written down', {...log, at: 0}, {at: 0, title: EN[0], text: EN[1], to: 'phone', by: ME});
  check('with the time of the server', Math.abs(Date.parse(log.at) - Date.now()) < 60e3);
  check('step 1 is done', (await steps())[0], /^Sent to my phone\|Today, .+, my samsung\|Send again$/);
  check('a try does not count for the week', [(await a.text('#pu-week')).slice(0, 17), await list('past')], ['This is the first', ['Nothing yet']]);
  await sizes('tried');
  await set('text', 'Read it today, or listen on the way home.');
  check('changed since: step 1 is open again', (await steps())[0], 'Send to my phone|You changed it since the last try|Send');

  says = () => error(404, 'NOT_FOUND', 'Requested entity was not found.', 'UNREGISTERED');
  await a.click('#pu-try');
  await a.says(/^This phone’s code is out of date\. Copy it again on the phone/);
  says = () => error(400, 'INVALID_ARGUMENT', 'The registration token is not a valid FCM registration token', 'INVALID_ARGUMENT');
  await a.click('#pu-try');
  await a.says(/^Google does not know this phone’s code/);
  says = () => error(403, 'PERMISSION_DENIED', 'SenderId mismatch', 'SENDER_ID_MISMATCH');
  await a.click('#pu-try');
  await a.says(/^Google does not know this phone’s code/);
  says = () => error(403, 'PERMISSION_DENIED', "Permission 'cloudmessaging.messages.create' denied on resource");
  await a.click('#pu-try');
  await a.says(/^Google does not let this account send\. It needs the role/);
  says = () => error(429, 'RESOURCE_EXHAUSTED', 'Quota exceeded', 'QUOTA_EXCEEDED');
  await a.click('#pu-try');
  await a.says(/^Google’s limit for now is used up/);
  says = () => null;
  await a.click('#pu-try');
  await a.says(/^No answer\. Check the internet/);
  check('a try that did not work is not written down', (await sent()).length, 1);
  says = fine;
  taken(), a.noise.splice(0);

  step('Send to everyone, in two languages, and the second fails');
  await a.click('#pu-send');
  check('the question', await question(), ['Send to everyone?', '“Surah Al-Kahf on Friday” goes to everyone who allows news from One Verse, in English and in Urdu. It cannot be taken back. You changed it after you tried it on a phone.', 'Send']);
  await a.shot('1440-notifications-ask');
  await a.click('#ask button:not(#ask-yes)');
  await a.until(`!$('#ask').open`);
  await sleep(200);
  check('no: nothing went out', got, []);
  says = m => m.topic === 'news_ur' ? error(503, 'UNAVAILABLE', 'The service is currently unavailable.', 'UNAVAILABLE') : fine();
  await a.click('#pu-send');
  await question();
  await a.click('#ask-yes');
  await a.says(/^The English went out\. For the Urdu there was no answer from Google.*“Send the Urdu” sends only that one, and a phone/);
  const half = taken(), tag = half[0].android.notification.tag;
  EN[1] = 'Read it today, or listen on the way home.';
  check('exactly this went to Google', half, [to({topic: 'news_en'}, ...EN, tag, `news_${today}_en`), to({topic: 'news_ur'}, ...UR, tag, `news_${today}_ur`)]);
  check('step 2 says what is missing', (await steps())[1], 'Send to everyone|The English went out. The Urdu is missing|Send the Urdu');
  check('it counts from the first one on', [(await a.text('#pu-week')).slice(0, 18), (await sent()).filter(s => s.to === 'all').length], ['This is the second', 1]);
  await sizes('half');
  says = () => error(429, 'RESOURCE_EXHAUSTED', 'Quota exceeded', 'QUOTA_EXCEEDED');
  await a.click('#pu-send');
  await question();
  await a.click('#ask-yes');
  await a.says(/^The English went out\. The Urdu did not: Google’s limit for now is used up\. Try again later\. “Send the Urdu” sends only that one\.$/);
  taken();
  says = fine;
  await a.click('#pu-send');
  check('the question is about the Urdu only', (await question())[0], 'Send the Urdu too?');
  await a.click('#ask-yes');
  await a.says(/^The Urdu went out too\. Now everyone has it\.$/);
  check('only the Urdu, with the same tag', taken(), [to({topic: 'news_ur'}, ...UR, tag, `news_${today}_ur`)]);
  log = (await sent()).filter(s => s.to === 'all');
  check('one line in the database for both', log.map(s => ({...s, at: 0})), [{at: 0, title: EN[0], text: EN[1], to: 'all', by: ME}]);
  check('the form is empty, so it does not go out twice', await a.run(`return ['title', 'text', 'image'].map(k => $('#pu-' + k).value)`), ['', '', '']);
  check('in the list', (await list('past'))[0], /^Surah Al-Kahf on Friday\|Today, .+, by notifications@example\.com$/);
  a.noise.splice(0);

  step('The second this week, in English only');
  await set('title', 'A new reciter');
  await a.click('#pu-send');
  check('not tried on a phone', (await question())[1], '“A new reciter” goes to everyone who allows news from One Verse. It cannot be taken back. You have not tried it on a phone.');
  says = () => null;
  await a.click('#ask-yes');
  await a.says(/^No answer from Google, so it may or may not have gone out\. You can send it again/);
  check('not written down', (await sent()).filter(s => s.to === 'all').length, 1);
  says = fine;
  await a.click('#pu-send');
  await question();
  await a.click('#ask-yes');
  await a.says(/^Sent to everyone\./);
  const [first, again] = taken();
  check('the same again, tag and all: a phone shows it once', first, again);
  check('to the topic every phone follows, with no empty fields', {...again, android: 0}, {topic: 'news', notification: {title: 'A new reciter'}, data: {kind: 'screen', screen: 'surahs'}, android: 0, fcm_options: {analytics_label: `news_${today}_en`}});
  a.noise.splice(0);

  step('A third within 7 days');
  check('the week', await a.text('#pu-week'), 'Two went out in the last 7 days. Another one asks you to confirm twice, because too many make people uninstall.');
  await set('title', 'A new reciter');
  await set('kind', 'web');
  await set('url', 'https://nasihun.com/one-verse?a=1&b=2');
  await a.click('#pu-send');
  const third = await question();
  check('the stronger question', [third[0], third[2]], ['A third one this week?', 'Send it anyway']);
  check('says what people already got', third[1], /^In the last 7 days people already got “A new reciter” and “Surah Al-Kahf on Friday”\. Too many notifications make people uninstall/);
  await a.shot('1440-notifications-third');
  await a.click('#ask-yes');
  await a.until(`$('#ask').open && $('#ask-title').textContent === 'Send to everyone?'`);
  check('then the usual one, and it knows the title', (await question())[1], /The same title went out on /);
  await a.click('#ask-yes');
  await a.says(/^Sent to everyone\./);
  check('a web link', taken().map(m => m.data), [{kind: 'web', url: 'https://nasihun.com/one-verse?a=1&b=2'}]);
  check('three', (await sent()).filter(s => s.to === 'all').length, 3);

  step('A second window, and older ones');
  await clear();
  await reload();
  const b = await Tab.open('/notifications');
  await b.until(`shown('#pu-body') || shown('[data-sign-in]')`);
  if (await b.shown('[data-sign-in]')) await b.signIn(ME);
  await b.until(ready);
  for (const [id, days] of [['old', 8], ['n1', 3], ['n2', 1]]) await put('sent/' + id, {at: new Date(Date.now() - days * DAY), title: id, text: '', to: 'all', by: 'second@example.com'});
  await set('title', 'Hello');
  check('this window does not know yet', await a.text('#pu-week'), /^This is the first of two/);
  await a.click('#pu-send');
  check('it looks again before it sends; the one of 8 days ago does not count', (await question())[1], /already got “n2” and “n1”\./);
  await a.click('#ask button:not(#ask-yes)');
  await a.until(`!$('#ask').open`);
  await sleep(200);
  check('nothing went out', got, []);
  check('the list, the newest first', (await list('past')).map(l => l.split('|')[0]), ['n2', 'n1', 'old']);
  b.quiet('The second window');

  step('Two phones');
  await put('phones/p1', {name: 'Alpha', token: CODE});
  await put('phones/p2', {name: '<i>Beta</i>', token: CODE2});
  await a.run(`$('#pu-title').value = ''; $('#pu-title').dispatchEvent(new Event('input', {bubbles: true}))`);
  await reload();
  check('names are text, never HTML', await list('phones'), ['<i>Beta</i>', 'Alpha']);
  check('there is a choice', await a.run(`return [shown('#pu-phone'), [...$('#pu-phone').options].map(o => o.text)]`), [true, ['<i>Beta</i>', 'Alpha']]);
  await set('phone', 'p1');
  await set('title', 'Hello');
  await a.click('#pu-try');
  await a.says(/^Sent to Alpha\. Look at the phone\.$/);
  check('to the chosen one', taken().map(m => m.token), [CODE]);
  await sizes('two-phones');
  await a.click('[aria-label="Remove Alpha"]');
  check('it asks', (await question())[0], 'Remove Alpha?');
  await a.click('#ask-yes');
  await a.says(/^Removed Alpha\.$/);
  check('gone', [await ids('phones'), await list('phones'), await a.run('return document.activeElement.id')], [['p2'], ['<i>Beta</i>'], 'pu-add']);

  step('Not connected');
  await a.run(`sessionStorage['google local'] = 'no'; $('#pu-title').value = ''; $('#pu-title').dispatchEvent(new Event('input', {bubbles: true}))`);
  await reload();
  check('it says so', await a.text('#pu-state'), /^Not connectedPress Connect and allow it/);
  await sizes('not-connected', [1440, 390]);
  await set('title', 'Hello');
  await a.click('#pu-try');
  await a.says(/^Not sent\. Press Connect first/);
  check('the focus is on Connect', await a.run('return document.activeElement.id'), 'pu-connect');
  await a.click('#pu-connect');
  await a.says(/^Connected\. You can send now\.$/);
  check('the button is gone, what was typed is not', [await a.shown('#pu-connect'), await a.run(`return $('#pu-title').value`)], [false, 'Hello']);
  says = () => error(401, 'UNAUTHENTICATED', 'Request had invalid authentication credentials.');
  await a.click('#pu-try');
  await a.says(/^Google wants to know again that it is you\. Press Connect\.$/);
  says = () => [403, {error: {code: 403, status: 'PERMISSION_DENIED', message: 'Firebase Cloud Messaging API has not been used in project', details: [{'@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason: 'SERVICE_DISABLED'}]}}];
  await a.click('#pu-try');
  await a.says(/^This Google service is not switched on/);
  says = fine;
  taken(), a.noise.splice(0);

  step('Longest texts, every width');
  await put('phones/p2', {name: 'W'.repeat(40), token: CODE2});
  await put('sent/n3', {at: new Date(), title: 'W'.repeat(50), text: '', to: 'all', by: `${'long.'.repeat(12)}address@example.com`});
  await a.run(`$('#pu-title').value = ''; $('#pu-title').dispatchEvent(new Event('input', {bubbles: true}))`);
  await reload();
  await set('title', 'W'.repeat(50));
  await set('text', 'W'.repeat(150));
  await set('kind', 'web');
  await set('url', `https://${'long-name.'.repeat(6)}example.com/`);
  for (const w of [1440, 1050, 1024, 768, 700, 390, 360]) {
    await a.size(w, 900);
    check(`${w}: nothing is wider than the page`, await a.run(`return document.documentElement.scrollWidth - document.documentElement.clientWidth`), 0);
    check(`${w}: nothing sticks out`, await a.run(`return [...$('#notifications').querySelectorAll('*')].filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.right > innerWidth + 1 || r.left < -1) }).map(e => e.id || e.className)`), []);
  }
  await sizes('longest');

  step('For a keyboard and a screen reader');
  await a.click('#pu-add');
  check('every field and button has a name', await a.run(`return [...$('#notifications').querySelectorAll('input, select, textarea, button')].filter(e => !(e.ariaLabel || e.closest('label') || e.textContent.trim() || e.hidden)).map(e => e.id || e.outerHTML)`), []);
  check('ids are of this page only, and none is there twice', await a.run(`return [...$('#notifications').querySelectorAll('[id]')].map(e => e.id).filter((x, i, all) => !x.startsWith('pu-') || all.indexOf(x) !== i || document.querySelectorAll('#' + x).length > 1)`), []);
  check('every icon is there', await a.run(`return [...$('#notifications').querySelectorAll('use')].map(u => u.getAttribute('href')).filter(h => h !== '#i-' && !document.querySelector(h))`), []);
  check('no style in the HTML', await a.run(`return $('#notifications').querySelectorAll('[style]').length`), 0);
  await a.run(`$('#pu-title').focus()`);
  await a.key('Enter');
  await sleep(200);
  check('Enter in a field sends nothing', [got.length, await a.run(`return $('#ask').open`)], [0, false]);
  const order = [];
  for (let i = 0; i < 9; i++) await a.key('Tab'), order.push(await a.run(`return document.activeElement.id || document.activeElement.textContent.trim()`));
  check('Tab goes down the form', order, ['pu-text', 'pu-kind', 'pu-url', 'pu-image', 'pu-try', 'pu-send', `Remove`, 'pu-name', 'pu-code']);
  check('leaving with something typed asks', await a.run(`const e = new Event('beforeunload', {cancelable: true}); dispatchEvent(e); return e.defaultPrevented`), true);

  step('The database refuses');
  await a.run(`$('#pu-title').value = ''; $('#pu-title').dispatchEvent(new Event('input', {bubbles: true}))`);
  await drop('admins/' + ME);
  await set('name', 'New');
  await set('code', CODE);
  await a.click('#pu-new [type=submit]');
  await a.says(/^Not allowed: the database refused it/);
  await put('admins/' + ME, {name: 'Test'});
  a.noise.splice(0);
  await reload();
  a.quiet('A fresh start');

  await clear();
  await drop('admins/' + ME);
});

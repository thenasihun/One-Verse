// Uses the admin page in a real Chrome as a person does, against the emulators, and looks in the database after each step.
// How to run it: admin/README.md. OUT=<folder> keeps the screenshots, CHROME=<path> is another browser.
import {spawn} from 'node:child_process';
import {randomBytes} from 'node:crypto';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

const root = new URL('../../', import.meta.url), {emulators} = JSON.parse(readFileSync(new URL('firebase.json', root), 'utf8'));
const SITE = `http://127.0.0.1:${emulators.hosting.port}`, STORE = `http://127.0.0.1:${emulators.firestore.port}`, ACCOUNTS = `http://127.0.0.1:${emulators.auth.port}`;
const DOCS = 'projects/demo-oneverse/databases/(default)/documents', PORT = 9351;
const OUT = process.env.OUT ?? mkdtempSync(join(tmpdir(), 'oneverse-admin-'));
mkdirSync(OUT, {recursive: true});
const sleep = ms => new Promise(r => setTimeout(r, ms));

let failed = 0, passed = 0;
const text = v => JSON.stringify(v, (_, x) => x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x);
function check(what, got, want = true) {
  const ok = want instanceof RegExp ? want.test(got) : text(got) === text(want);
  ok ? passed++ : failed++;
  console.log(`${ok ? '  ok' : 'FAIL'}  ${what}${ok ? '' : `\n      got  ${text(got)}\n      want ${want instanceof RegExp ? want : text(want)}`}`);
}

// ---- The database, past its rules ----

const owner = {Authorization: 'Bearer owner'};
const plain = v => v === undefined ? undefined : 'mapValue' in v ? fields(v.mapValue) : 'integerValue' in v ? Number(v.integerValue) : Object.values(v)[0];
const fields = d => Object.fromEntries(Object.entries(d.fields ?? {}).map(([k, v]) => [k, plain(v)]));
const value = v => typeof v === 'string' ? {stringValue: v} : typeof v === 'boolean' ? {booleanValue: v} : typeof v === 'number' ? {integerValue: String(v)} : {mapValue: {fields: encode(v)}};
const encode = m => Object.fromEntries(Object.entries(m).map(([k, v]) => [k, value(v)]));
const raw = async path => (await fetch(`${STORE}/v1/${DOCS}/${path}`, {headers: owner})).json();
const stored = async path => { const d = await raw(path); return d.error ? null : fields(d) };
const put = (path, data) => fetch(`${STORE}/v1/${DOCS}/${path}`, {method: 'PATCH', headers: owner, body: JSON.stringify({fields: encode(data)})}).then(r => { if (!r.ok) throw new Error(`${path}: ${r.status}`) });
const drop = path => fetch(`${STORE}/v1/${DOCS}/${path}`, {method: 'DELETE', headers: owner});
const pictures = async () => ((await raw('pictures')).documents ?? []).map(d => d.name.split('/').pop());
const live = () => stored('board/live');

// ---- Chrome, over its debugging port ----

const chrome = spawn(process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  ['--headless=new', `--remote-debugging-port=${PORT}`, `--user-data-dir=${mkdtempSync(join(OUT, 'chrome-'))}`, '--no-first-run', '--disable-gpu', '--disable-background-timer-throttling', '--lang=en-GB', 'about:blank'], {stdio: 'ignore'});
process.on('exit', () => chrome.kill());
setTimeout(() => { console.log('FAIL  took too long'); process.exit(1) }, 15 * 60e3).unref();
let version;
for (let i = 0; i < 240 && !version; i++) version = await fetch(`http://127.0.0.1:${PORT}/json/version`).then(r => r.json()).catch(() => sleep(250));
const ws = new WebSocket(version.webSocketDebuggerUrl);
await new Promise(r => ws.onopen = r);
const waiting = {}, listeners = {};
let lastId = 0;
ws.onmessage = m => {
  const d = JSON.parse(m.data);
  if (d.id) d.error ? waiting[d.id][1](new Error(d.error.message)) : waiting[d.id][0](d.result);
  else listeners[d.sessionId]?.(d.method, d.params);
};
const send = (method, params = {}, sessionId) => new Promise((...done) => {
  waiting[++lastId] = done;
  ws.send(JSON.stringify({id: lastId, method, params, sessionId}));
});

class Tab {
  noise = []; // whatever the console says: a blocked file, a script error, a warning
  dialogs = [];
  onRequest = null;

  static async open(path = '/', targetId) {
    const t = new Tab();
    // A window of its own: Chrome lets a tab behind another one wait for up to a minute.
    t.target = targetId ?? (await send('Target.createTarget', {url: 'about:blank', newWindow: true})).targetId;
    t.session = (await send('Target.attachToTarget', {targetId: t.target, flatten: true})).sessionId;
    listeners[t.session] = (method, p) => {
      if (method === 'Runtime.exceptionThrown') t.noise.push(p.exceptionDetails.exception?.description ?? p.exceptionDetails.text);
      if (method === 'Runtime.consoleAPICalled') t.noise.push(p.args.map(a => a.value ?? a.description).join(' ').slice(0, 300));
      if (method === 'Log.entryAdded') t.noise.push(`${p.entry.text} ${p.entry.url ?? ''}`.slice(0, 300));
      if (method === 'Page.javascriptDialogOpening') t.dialogs.push(p.type), t.send('Page.handleJavaScriptDialog', {accept: false});
      if (method === 'Fetch.requestPaused') t.onRequest(p);
    };
    for (const d of ['Runtime', 'Log', 'Page', 'Network']) await t.send(d + '.enable');
    if (!targetId) await t.size(1440, 900), await t.go(path);
    return t;
  }
  send(method, params) { return send(method, params, this.session) }
  async run(js, extra = {}) {
    const r = await this.send('Runtime.evaluate', {expression: `(async () => { const $ = s => document.querySelector(s), shown = s => !!$(s)?.getClientRects().length; ${js} })()`, awaitPromise: true, returnByValue: true, userGesture: true, ...extra});
    if (r.exceptionDetails) throw new Error(`${js}\n${r.exceptionDetails.exception?.description}`);
    return r.result.value;
  }
  async until(js, what = js) {
    for (let i = 0; i < 300; i++) {
      if (await this.run(`return !!(${js})`).catch(() => false)) return;
      await sleep(100);
    }
    await this.shot('stuck');
    throw new Error(`Waited in vain for: ${what}\nThe page says: ${await this.run('return document.body.innerText').catch(() => '?')}\nConsole: ${this.noise.join('\n')}`);
  }
  async go(path) { await this.send('Page.navigate', {url: SITE + path}); await this.until('document.readyState === "complete"') }
  size(width, height) {
    this.now = [width, height];
    return this.send('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor: 1, mobile: width < 700});
  }
  // The whole page, in a window as tall as it is.
  async shot(name) {
    const [width, height] = this.now, {cssContentSize: s} = await this.send('Page.getLayoutMetrics');
    await this.size(width, Math.max(height, s.height));
    await this.run('scrollTo(0, 0)');
    writeFileSync(join(OUT, name + '.png'), Buffer.from((await this.send('Page.captureScreenshot')).data, 'base64'));
    await this.size(width, height);
  }
  // As a person: only what is on the screen can be clicked or filled.
  click(s) { return this.run(`if (!shown(${JSON.stringify(s)})) throw new Error('not on the screen'); $(${JSON.stringify(s)}).click()`) }
  set(id, v) {
    return this.run(`const e = $('#f-${id}'); if (!shown('#f-${id}')) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(v)};
      e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur()`);
  }
  text(s) { return this.run(`return $(${JSON.stringify(s)}).textContent`) }
  shown(s) { return this.run(`return shown(${JSON.stringify(s)})`) }
  says(re) { return this.until(`[...document.querySelectorAll('.say')].some(e => e.getClientRects().length && ${re}.test(e.textContent))`, `the message ${re}`) }
  async file(path) {
    await this.run(`$('#p-note').textContent = $('#e-picture').textContent = ''`);
    const {root} = await this.send('DOM.getDocument'), {nodeId} = await this.send('DOM.querySelector', {nodeId: root.nodeId, selector: '#p-file'});
    await this.send('DOM.setFileInputFiles', {nodeId, files: [path]});
    await this.until(`/ to |cannot/.test($('#p-note').textContent + $('#e-picture').textContent)`, 'the picture');
  }
  async key(key, code = key, modifiers = 0) {
    for (const type of ['keyDown', 'keyUp']) await this.send('Input.dispatchKeyEvent', {type, key, code, modifiers, windowsVirtualKeyCode: {Tab: 9, Enter: 13, ' ': 32}[key] ?? 0, text: type === 'keyDown' && key !== 'Tab' ? {Enter: '\r'}[key] ?? key : undefined});
  }
  signIn(email) {
    return this.run(`const src = await fetch('/app.js').then(r => r.text()), a = await import(src.match(/https:[^']+firebase-/)[0] + 'auth.js');
      await a.signInWithCredential(a.getAuth(), a.GoogleAuthProvider.credential(${JSON.stringify(JSON.stringify({sub: email, email, email_verified: true}))}))`);
  }
  quiet(what) { check(`${what}: the console is empty`, this.noise.splice(0), []) }
}

const at = (days, h, m) => { const d = new Date(); d.setDate(d.getDate() + days); d.setHours(h, m, 0, 0); return d.getTime() };
const field = ms => new Date(ms - new Date(ms).getTimezoneOffset() * 60e3).toISOString().slice(0, 16);
const step = s => console.log('\n' + s);

try {
  await fetch(`${STORE}/emulator/v1/${DOCS}`, {method: 'DELETE'});
  await fetch(`${ACCOUNTS}/emulator/v1/projects/demo-oneverse/accounts`, {method: 'DELETE', headers: owner});
  await put('admins/admin@example.com', {name: 'Test'});

  step('Sign-in');
  const a = await Tab.open('/');
  await a.until(`shown('[data-sign-in]')`);
  await a.shot('1440-sign-in');
  await a.size(390, 844);
  await a.shot('390-sign-in');
  await a.size(1440, 900);
  a.quiet('Sign-in page');
  // Google's own window, played by the emulator: the button, the pop-up and the way back are the real ones.
  const popUp = async () => {
    const pages = async () => (await send('Target.getTargets')).targetInfos.filter(t => t.type === 'page'), before = (await pages()).map(t => t.targetId);
    await a.click('#sign-in [data-sign-in]');
    for (let i = 0; i < 200; i++) {
      const pop = (await pages()).find(t => !before.includes(t.targetId));
      if (pop) return pop;
      await sleep(100);
    }
  };
  let pop = await popUp();
  check('the button opens the sign-in window', !!pop);
  await send('Target.closeTarget', {targetId: pop.targetId});
  await a.says(/sign-in window was closed/);
  pop = await popUp();
  const w = await Tab.open('', pop.targetId);
  await w.until(`document.readyState === 'complete' && $('.js-new-account')`);
  await w.run(`$('.js-new-account').click(); $('#email-input').value = 'Stranger@example.com'; $('#main-form').requestSubmit()`);
  await a.until(`shown('#not-listed')`);
  check('an account that is not on the list is told so', await a.text('#not-listed p'), /signed in as stranger@example\.com\. Ask/i);
  check('and sees no page', await a.shown('#app'), false);
  await a.shot('1440-not-on-the-list');
  a.quiet('The sign-in window');

  await a.signIn('Admin@Example.com');
  await a.until(`shown('#n-form')`);

  step('Nothing yet');
  check('state', await a.text('#n-state'), /^Nothing yet/);
  check('no Take down', await a.shown('#take-down'), false);
  check('no "show it again"', await a.shown('#again'), false);
  await a.shot('1440-nothing-yet');
  await a.click('#publish');
  check('no title: the mistake is next to its field', await a.text('#e-title'), 'Write a title.');
  check('and the cursor is there', await a.run('return document.activeElement.id'), 'f-title');
  check('and nothing was written', await live(), null);

  step('Mistakes');
  await a.set('kind', 'surah');
  await a.set('surah', '18');
  for (const v of ['111', '0', '', '2.5']) await a.set('ayah', v), check(`ayah "${v}"`, await a.text('#e-ayah'), 'Al-Kahf has ayahs 1 to 110.');
  await a.set('ayah', '110');
  check('ayah 110', await a.text('#e-ayah'), '');
  await a.set('surah', '108');
  check('another surah starts at ayah 1', await a.run(`return $('#f-ayah').value + ' ' + $('#c-ayah').textContent + ' ' + $('#d-text').textContent`), '1 1 to 3 Ayah 1 of 3');
  await a.set('kind', 'web');
  for (const v of ['nasihun.com', 'http://nasihun.com', 'https://nasihun', 'javascript:alert(1)', '']) await a.set('url', v), check(`link "${v}"`, await a.text('#e-url'), 'Write the whole link, starting with https://');
  await a.set('url', 'https://nasihun.com/x');
  check('a whole link', await a.run(`return $('#e-url').textContent + $('#d-title').textContent`), 'nasihun.com');
  await a.set('until', field(at(-1, 9, 0)));
  check('until in the past', await a.text('#e-until'), /in the past/);
  await a.set('from', field(at(5, 9, 0)));
  await a.set('until', field(at(4, 9, 0)));
  check('until before from', await a.text('#e-until'), /after “From”/);
  await a.set('until', '');
  check('no until', await a.text('#e-until'), /Choose the day/);
  await a.set('who', 'older');
  for (const v of ['2.4', 'two', '']) await a.set('below', v), check(`version "${v}"`, await a.text('#e-below'), /three numbers/);
  await a.set('title', 'x');
  await a.click('#publish');
  check('nothing was written', await live(), null);

  step('The text on the button');
  await a.set('kind', 'screen');
  await a.set('screen', 'library');
  check('fits what it opens', await a.run(`return $('#f-button').value`), 'Open Library');
  await a.set('kind', 'none');
  check('no button, no field for it', [await a.shown('#f-button'), await a.shown('#v-button'), await a.shown('#dest')], [false, false, false]);
  await a.set('kind', 'web');
  check('follows the choice', await a.run(`return $('#f-button').value`), 'Read more');
  await a.set('button', 'My words');
  await a.set('kind', 'surah');
  check('until somebody types their own', await a.run(`return $('#f-button').value`), 'My words');
  await a.set('button', '');
  check('emptied: the suggestion comes back', await a.run(`return $('#f-button').value`), 'Open the surah');

  step('Publish, with a picture, a surah and Urdu');
  const EN = {title: 'Friday: Surah Al-Kahf', subtitle: 'Listen today, or read along ayah by ayah.', button: 'Open the surah'}, UR = {title: 'جمعہ: سورۃ الکہف', subtitle: 'آج سنیں، یا آیت بہ آیت ساتھ پڑھیں۔', button: 'سورت کھولیں'};
  await a.set('title', '  ' + EN.title);
  await a.set('subtitle', EN.subtitle.replace(', ', ',\n'));
  await a.click('[data-lang=ur]');
  check('without Urdu it says that everyone sees the English', [await a.text('#no-urdu'), await a.text('#v-title')].join(), /everyone sees the English.*Al-Kahf/s);
  await a.set('subtitle', UR.subtitle);
  await a.click('[data-lang=en]');
  await a.set('surah', '18');
  await a.set('ayah', '10');
  await a.set('from', field(at(0, 0, 0)));
  await a.set('until', field(at(6, 23, 59)));
  await a.set('who', 'all');
  await a.click('#publish');
  check('Urdu without a title: it goes to the Urdu', await a.run(`return $('#e-title').textContent + document.activeElement.id + document.activeElement.lang`), /Write the Urdu title.*f-titleur/);
  await a.set('title', UR.title);
  check('once it is there, the message is gone', await a.text('#notice .say'), '');
  await a.until(`document.fonts.check('16px Nastaliq', 'جمعہ')`);
  await a.file(new URL('assets/images/banner-image.png', root).pathname);
  check('the picture is made smaller', await a.text('#p-note'), /^Made smaller by the page: 2\.5 MB to \d\d KB$/);
  await a.shot('1440-urdu');
  await a.size(390, 844);
  await a.shot('390-urdu');
  await a.size(1440, 900);
  await a.click('[data-lang=en]');
  await a.click('#publish');
  await a.says(/^Published/);
  const one = await live(), id1 = one.notice.id, pic1 = one.notice.picture;
  check('the document is exactly the shape of the brief', one, {every: 15, importantBelow: '', notice: {id: id1, on: true, en: EN, ur: UR, picture: pic1,
    opens: {kind: 'surah', surah: 18, ayah: 10}, from: at(0, 0, 0), until: at(6, 23, 59), below: '', closable: true}});
  writeFileSync(join(OUT, 'board-live.json'), JSON.stringify(await raw('board/live')));
  const types = (await raw('board/live')).fields.notice.mapValue.fields;
  check('whole numbers are whole numbers', [types.from, types.until, types.opens.mapValue.fields.ayah].map(v => Object.keys(v)[0]), ['integerValue', 'integerValue', 'integerValue']);
  const p = await raw('pictures/' + pic1), bytes = Buffer.from(p.fields.data.bytesValue, 'base64');
  check('the picture is a small webp', [p.fields.type.stringValue, Object.keys(p.fields).sort().join(), bytes.length <= 95e3, bytes.toString('latin1', 8, 12)], ['image/webp', 'data,type', true, 'WEBP']);
  check('state', await a.text('#n-state'), /^On nowGoes away by itself on \d+ \w+(, | \d{4}, )11:59 pm$/);
  check('the button now says', await a.text('#publish'), 'Publish changes');
  check('Take down is there', await a.shown('#take-down'));
  await a.shot('1440-on-now');
  await a.size(390, 844);
  await a.shot('390-on-now');
  await a.size(1440, 900);
  await a.click('#publish');
  await a.says(/^Nothing has changed/);

  step('After a reload');
  await a.go('/notice');
  await a.until(`shown('#v-img') && $('#v-img').naturalWidth`);
  check('the picture is 960 x 288', await a.run(`return $('#v-img').naturalWidth + 'x' + $('#v-img').naturalHeight`), '960x288');
  check('everything is there again', await a.run(`return ['title', 'subtitle', 'kind', 'surah', 'ayah', 'button', 'from', 'until', 'who', 'every'].map(k => $('#f-' + k).value)`),
    [EN.title, EN.subtitle, 'surah', '18', '10', EN.button, field(at(0, 0, 0)), field(at(6, 23, 59)), 'all', '15']);
  await a.click('[data-lang=ur]');
  check('the Urdu too', await a.run(`return ['title', 'subtitle', 'button'].map(k => $('#f-' + k).value)`), Object.values(UR));
  check('nothing unsaved: it lets go', (await a.send('Page.reload'), await sleep(500), a.dialogs), []);
  await a.until(`shown('#n-form')`);

  step('An edit keeps the id');
  await a.set('title', 'Al-Kahf <img src=x onerror=alert(1)>');
  check('text is text, never HTML', await a.run(`return $('#v-title').children.length`), 0);
  await a.set('every', '60');
  await a.run(`$('#f-closable').click()`);
  check('no cross on the preview', await a.shown('#v-x'), false);
  await a.set('who', 'older');
  await a.set('below', '2.4.0');
  await a.click('#publish');
  await a.says(/^Published/);
  let now = await live();
  check('the same id and picture', [now.notice.id, now.notice.picture, now.every, now.notice.below, now.notice.closable], [id1, pic1, 60, '2.4.0', false]);
  check('state', await a.text('#n-state'), /for versions older than 2\.4\.0$/);

  step('Another picture: the old one goes');
  writeFileSync(join(OUT, 'notes.txt'), 'no picture');
  await a.click('#p-button');
  check('removed', [await a.shown('#v-img'), await a.text('#p-button')], [false, 'Choose a picture']);
  await a.file(join(OUT, 'notes.txt'));
  check('a file that is no picture', await a.text('#e-picture'), /cannot be used/);
  // A picture of pure noise is the hardest there is to make small. BMP, because that is only a header and the dots.
  const bmp = Buffer.alloc(54 + 2000 * 600 * 3);
  bmp.write('BM'), bmp.writeUInt32LE(bmp.length, 2), bmp.writeUInt32LE(54, 10), bmp.writeUInt32LE(40, 14), bmp.writeInt32LE(2000, 18), bmp.writeInt32LE(600, 22), bmp.writeUInt16LE(1, 26), bmp.writeUInt16LE(24, 28);
  randomBytes(bmp.length - 54).copy(bmp, 54);
  writeFileSync(join(OUT, 'noise.bmp'), bmp);
  await a.run(`const real = HTMLCanvasElement.prototype.toBlob; HTMLCanvasElement.prototype.toBlob = function (done, type, q) { real.call(this, done, type === 'image/webp' ? 'image/png' : type, q) }`); // Safari cannot write webp
  await a.file(join(OUT, 'noise.bmp'));
  await a.click('#publish');
  await a.says(/^Published/);
  now = await live();
  const jpg = await raw('pictures/' + now.notice.picture), size = Buffer.from(jpg.fields.data.bytesValue, 'base64').length;
  check(`a jpeg where webp is not possible, ${size} bytes`, [jpg.fields.type.stringValue, size <= 95e3, now.notice.id], ['image/jpeg', true, id1]);
  check('only the new picture is left', await pictures(), [now.notice.picture]);

  step('Show it again');
  await a.run(`$('#f-again').click()`);
  await a.click('#publish');
  await a.says(/^Published/);
  const id2 = (await live()).notice.id;
  check('a new id', id2 !== id1);
  check('the tick is gone', await a.run(`return $('#f-again').checked`), false);

  step('Two windows');
  const b = await Tab.open('/notice');
  await b.until(`shown('#n-form')`);
  await b.set('title', 'From the second window');
  await b.click('#publish');
  await b.says(/^Published/);
  await a.set('title', 'From the first window');
  await a.click('#publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', (await live()).notice.en.title, 'From the second window');
  await a.shot('1440-changed-elsewhere');
  await a.click('#take-down');
  await a.says(/changed somewhere else/);
  check('not taken down either', (await live()).notice.on, true);
  await a.click('#notice [data-reload]');
  await a.until(`$('#f-title').value === 'From the second window'`);
  // The narrowest gap: the other window writes after this one has looked.
  a.quiet('Up to here');
  await a.set('title', 'In the gap');
  await a.send('Fetch.enable', {patterns: [{urlPattern: '*documents:commit*'}]});
  a.onRequest = async p => { a.onRequest = q => a.send('Fetch.continueRequest', {requestId: q.requestId}); await put('board/live', {...await live(), every: 360}); a.send('Fetch.continueRequest', {requestId: p.requestId}) };
  await a.click('#publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', [(await live()).notice.en.title, (await live()).every], ['From the second window', 360]);
  a.noise = []; // Firebase's library writes a refused request in the console
  await a.send('Fetch.disable');
  await a.click('#notice [data-reload]');
  await a.until(`$('#f-title').value === 'From the second window'`);
  b.quiet('The second window');

  step('App update');
  await a.click('nav a[href="/update"]');
  check('page', await a.run(`return location.pathname + document.title + shown('#notice') + document.activeElement.textContent`), '/updateApp update · One Verse adminfalseApp update');
  await a.shot('1440-app-update');
  const notice = (await live()).notice;
  await a.click('#u-switch');
  check('the field is ready', await a.run('return document.activeElement.id'), 'f-important');
  await a.click('#u-save');
  check('no version', await a.text('#e-important'), /three numbers/);
  await a.set('important', '2.4.1');
  await a.click('#u-save');
  check('it asks first', await a.text('#ask-text'), /older than 2\.4\.1 gets Google Play's full screen/);
  await a.shot('1440-app-update-ask');
  await a.click('#ask button[value=""]');
  await sleep(300);
  check('Cancel: nothing is written', (await live()).importantBelow, '');
  await a.click('#u-save');
  await a.click('#ask-yes');
  await a.says(/^Turned on/);
  now = await live();
  check('only that field changed', [now.importantBelow, now.notice, now.every], ['2.4.1', notice, 360]);
  check('state', await a.text('#u-state'), /^Important update onVersions older than 2\.4\.1/);
  await a.shot('1440-app-update-on');
  await a.size(390, 844);
  await a.shot('390-app-update-on');
  await a.size(1440, 900);
  // The second window still has the notice as it is, so its notice can be published and keeps the update.
  await b.click('#notice .btn.gold2');
  await b.says(/^Nothing has changed/);
  await b.click('nav a[href="/update"]');
  await b.click('#u-switch');
  await b.set('important', '9.9.9');
  await b.click('#u-save');
  await b.click('#ask-yes');
  await b.says(/changed somewhere else/);
  check('the second window does not overwrite it', (await live()).importantBelow, '2.4.1');
  await b.click('#update [data-reload]');
  await b.until(`$('#f-important').value === '2.4.1'`);
  await b.click('nav a[href="/notice"]');
  await b.set('title', 'With the update on');
  await a.click('#u-switch');
  await a.says(/^Turned off/);
  check('off', (await live()).importantBelow, '');
  await b.click('#publish');
  await b.says(/^Published/);
  now = await live();
  check('a notice from a window that has the old update setting leaves the new one alone', [now.importantBelow, now.notice.en.title], ['', 'With the update on']);
  await send('Target.closeTarget', {targetId: b.target});
  await a.go('/notice');
  await a.until(`shown('#n-form')`);

  step('Take down, and publish again');
  const id3 = (await live()).notice.id;
  await a.click('#take-down');
  await a.says(/^Taken down/);
  now = await live();
  check('off, with its text', [now.notice.on, now.notice.id, now.notice.en.title], [false, id3, 'With the update on']);
  check('the text is still in the form', await a.run(`return $('#f-title').value`), 'With the update on');
  check('state', await a.text('#n-state'), /^Off/);
  check('no Take down, the cursor is on Publish', [await a.shown('#take-down'), await a.run('return document.activeElement.id')], [false, 'publish']);
  await a.shot('1440-off');
  await a.click('#publish');
  await a.says(/^Published/);
  now = await live();
  check('on again, as a new notice', [now.notice.on, now.notice.id !== id3], [true, true]);

  step('Over, and later');
  await put('board/live', {...now, notice: {...now.notice, from: at(-9, 9, 0), until: at(-2, 23, 59)}});
  await a.go('/notice');
  await a.until(`shown('#n-form')`);
  check('state', await a.text('#n-state'), /^OverIt went away by itself on \d+ \w+/);
  await a.click('#publish');
  check('it needs a new end', await a.text('#e-until'), /in the past/);
  await a.set('from', field(at(2, 9, 0)));
  await a.set('until', field(at(3, 9, 0)));
  await a.set('kind', 'none');
  await a.click('[data-lang=ur]');
  await a.set('title', '');
  await a.set('subtitle', '');
  await a.click('#publish');
  await a.says(/^Published\. It starts by itself on/);
  const later = await live();
  check('a new notice, without a button and without Urdu', [later.notice.id !== now.notice.id, later.notice.opens, later.notice.en.button, later.notice.ur], [true, {kind: 'none'}, '', {}]);
  check('state', await a.text('#n-state'), /^Starts on \d+ \w+(, | \d{4}, )9:00 amGoes away by itself on/);
  a.quiet('All of this');

  step('When it does not work');
  const same = async what => check(`${what}: nothing was written`, await live(), later);
  await a.click('[data-lang=en]');
  await a.set('title', 'Not written');
  await a.send('Network.emulateNetworkConditions', {offline: true, latency: 0, downloadThroughput: -1, uploadThroughput: -1});
  await a.click('#publish');
  await a.says(/^No internet/);
  await a.send('Network.emulateNetworkConditions', {offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1});
  await same('offline');
  const answer = async (respond, says, what) => {
    await a.send('Fetch.enable', {patterns: [{urlPattern: '*documents:*'}]});
    // OPTIONS is the browser asking whether it may ask.
    a.onRequest = p => p.request.method === 'OPTIONS' ? a.send('Fetch.continueRequest', {requestId: p.requestId}) : respond(p);
    await a.click('#publish');
    await a.says(says);
    await a.send('Fetch.disable');
    await same(what);
  };
  await answer(p => a.send('Fetch.failRequest', {requestId: p.requestId, errorReason: 'ConnectionReset'}), /^No answer/, 'no answer');
  await answer(p => a.send('Fetch.fulfillRequest', {requestId: p.requestId, responseCode: 429, responseHeaders: [{name: 'Access-Control-Allow-Origin', value: '*'}],
    body: Buffer.from('{"error":{"code":429,"message":"Quota exceeded.","status":"RESOURCE_EXHAUSTED"}}').toString('base64')}), /free daily limit is used up/, 'limit');
  await a.file(new URL('assets/images/logo.png', root).pathname);
  const had = await pictures();
  await drop('admins/admin@example.com');
  await a.click('#publish');
  await a.says(/^Not allowed/);
  await a.shot('1440-not-allowed');
  await same('no longer on the list');
  check('and no picture was left behind', await pictures(), had);
  await put('admins/admin@example.com', {name: 'Test'});
  await a.click('#publish');
  await a.says(/^Published/);
  check('back on the list: it works, with the picture', (await pictures()), [(await live()).notice.picture]);

  step('Leaving, the keyboard, and signing out');
  a.noise = [];
  await a.click('#f-title');
  await a.run(`$('#f-title').focus(); $('#f-title').select()`);
  for (const k of 'Typed') await a.key(k);
  check('typed with the keys', await a.run(`return $('#v-title').textContent + $('#c-title').textContent`), 'Typed5 / 40');
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('a reload with unsaved changes asks first', a.dialogs, ['beforeunload']);
  await a.click('#sign-out');
  check('so does Sign out', await a.text('#ask-title'), 'Sign out?');
  await a.click('#ask button[value=""]');
  await a.run(`$('#f-title').focus()`);
  await a.key('Enter');
  await a.says(/^Published/);
  check('Enter in a field publishes', (await live()).notice.en.title, 'Typed');
  await a.run(`$('main h1').focus()`);
  const order = [];
  for (let i = 0; i < 20; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.id || e.dataset.lang || e.tagName) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order.slice(0, 12), ['take-down', 'publish', 'en', 'ur', 'f-title', 'f-subtitle', 'p-button', 'f-kind', 'f-from', 'f-from', 'f-from', 'f-from']);
  for (const [name, path] of [['notice', '/notice'], ['update', '/update']]) for (const width of [360, 390, 768, 1024, 1440]) {
    await a.size(width, 800);
    if (width === 360) await a.go(path), await a.until(`shown('#${name} form')`);
    check(`${name} fits in ${width} px`, await a.run(`return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll('main *')].every(e => !e.getClientRects().length || e.getBoundingClientRect().right <= ${width})`));
    if (width === 360 || width === 768) await a.shot(`${width}-${name}`);
  }
  await a.size(1440, 900);
  const nameless = () => a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`);
  check('everything that can be used has a name', await nameless(), []);
  await a.click('nav a[href="/notice"]');
  check('on both pages', await nameless(), []);
  await drop('board/live');
  await a.go('/update');
  await a.until(`shown('#u-form')`);
  await a.click('#u-switch');
  await a.set('important', '2.4.1');
  await a.click('#u-save');
  await a.click('#ask-yes');
  await a.says(/^Turned on/);
  check('an important update before there is any notice', await live(), {every: 15, importantBelow: '2.4.1'});
  await a.click('nav a[href="/notice"]');
  check('state', await a.text('#n-state'), /^Nothing yet/);
  await a.click('#sign-out');
  await a.until(`shown('#sign-in [data-sign-in]')`);
  check('signed out: no page', await a.shown('#app'), false);
  a.quiet('The end');
} catch (e) {
  failed++;
  console.log('FAIL ', e.message);
}
console.log(`\n${passed} ok, ${failed} failed. Screenshots: ${OUT}`);
process.exit(failed ? 1 : 0);

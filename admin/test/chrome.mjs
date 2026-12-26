// A real Chrome for the tests of the admin page, used as a person does, against the emulators, and a look in the database
// past its rules. How to run a test: admin/README.md. OUT=<folder> keeps the screenshots, CHROME=<path> is another browser.
import {spawn} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

export const root = new URL('../../', import.meta.url), {emulators} = JSON.parse(readFileSync(new URL('firebase.json', root), 'utf8'));
export const SITE = `http://127.0.0.1:${emulators.hosting.port}`, STORE = `http://127.0.0.1:${emulators.firestore.port}`, ACCOUNTS = `http://127.0.0.1:${emulators.auth.port}`;
export const DOCS = 'projects/demo-oneverse/databases/(default)/documents', PORT = 9300 + process.pid % 600;
export const OUT = process.env.OUT ?? mkdtempSync(join(tmpdir(), 'oneverse-admin-'));
mkdirSync(OUT, {recursive: true});
export const sleep = ms => new Promise(r => setTimeout(r, ms));

let failed = 0, passed = 0;
export const text = v => JSON.stringify(v, (_, x) => x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x);
export function check(what, got, want = true) {
  const ok = want instanceof RegExp ? want.test(got) : text(got) === text(want);
  ok ? passed++ : failed++;
  console.log(`${ok ? '  ok' : 'FAIL'}  ${what}${ok ? '' : `\n      got  ${text(got)}\n      want ${want instanceof RegExp ? want : text(want)}`}`);
}

// ---- The database, past its rules ----

export const owner = {Authorization: 'Bearer owner'};
const plain = v => v === undefined ? undefined : 'mapValue' in v ? fields(v.mapValue) : 'arrayValue' in v ? (v.arrayValue.values ?? []).map(plain) : 'integerValue' in v ? Number(v.integerValue) : Object.values(v)[0];
const fields = d => Object.fromEntries(Object.entries(d.fields ?? {}).map(([k, v]) => [k, plain(v)]));
// A Date is a time, a Buffer is bytes.
const value = v => typeof v === 'string' ? {stringValue: v} : typeof v === 'boolean' ? {booleanValue: v} : typeof v === 'number' ? Number.isInteger(v) ? {integerValue: String(v)} : {doubleValue: v}
  : v instanceof Date ? {timestampValue: v.toISOString()} : Buffer.isBuffer(v) ? {bytesValue: v.toString('base64')}
  : Array.isArray(v) ? {arrayValue: {values: v.map(value)}} : {mapValue: {fields: encode(v)}};
const encode = m => Object.fromEntries(Object.entries(m).map(([k, v]) => [k, value(v)]));
export const raw = async path => (await fetch(`${STORE}/v1/${DOCS}/${path}`, {headers: owner})).json();
export const stored = async path => { const d = await raw(path); return d.error ? null : fields(d) };
export const put = (path, data) => fetch(`${STORE}/v1/${DOCS}/${path}`, {method: 'PATCH', headers: owner, body: JSON.stringify({fields: encode(data)})}).then(r => { if (!r.ok) throw new Error(`${path}: ${r.status}`) });
export const drop = path => fetch(`${STORE}/v1/${DOCS}/${path}`, {method: 'DELETE', headers: owner});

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
export const send = (method, params = {}, sessionId) => new Promise((...done) => {
  waiting[++lastId] = done;
  ws.send(JSON.stringify({id: lastId, method, params, sessionId}));
});

export class Tab {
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
    return this.run(`const src = await fetch('/common.js').then(r => r.text()), a = await import(src.match(/https:[^']+firebase-/)[0] + 'auth.js');
      await a.signInWithCredential(a.getAuth(), a.GoogleAuthProvider.credential(${JSON.stringify(JSON.stringify({sub: email, email, email_verified: true}))}))`);
  }
  quiet(what) { check(`${what}: the console is empty`, this.noise.splice(0), []) }
}

export const at = (days, h, m) => { const d = new Date(); d.setDate(d.getDate() + days); d.setHours(h, m, 0, 0); return d.getTime() };
export const field = ms => new Date(ms - new Date(ms).getTimezoneOffset() * 60e3).toISOString().slice(0, 16);
export const step = s => console.log('\n' + s);

// The end of a test: `work` is all of it.
export async function test(work) {
  try {
    await work();
  } catch (e) {
    failed++;
    console.log('FAIL ', e.stack ?? e.message);
  }
  console.log(`\n${passed} ok, ${failed} failed. Screenshots: ${OUT}`);
  process.exit(failed ? 1 : 0);
}

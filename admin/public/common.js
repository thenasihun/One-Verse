// What every page of the admin panel uses: the messages, the question before something final, Firebase, and Google's APIs
// with the signed-in person's own permission. There is no server: each call goes from this browser straight to Google.

const SDK = 'https://www.gstatic.com/firebasejs/13.5.1/firebase-';
export const $ = id => document.getElementById(id), $$ = s => [...document.querySelectorAll(s)];

// The sign-in (auth), the database (db), their two libraries (au, fs), the Firebase project, and the surahs as
// [number, English name, Arabic name, ayahs]. `local`: everything is the emulators' (firebase.json).
export const fire = {auth: null, db: null, au: null, fs: null, project: '', surahs: [], local: ['localhost', '127.0.0.1'].includes(location.hostname)};
export const is = {busy: false};

export async function connect() {
  // A "demo-" project cannot reach a real one.
  const [app, au, fs, config, surahs] = await Promise.all([import(SDK + 'app.js'), import(SDK + 'auth.js'), import(SDK + 'firestore-lite.js'),
    fire.local ? {projectId: 'demo-oneverse', apiKey: 'demo', authDomain: '127.0.0.1'} : fetch('/__/firebase/init.json').then(r => r.json()),
    fetch('/gen/surahs.json').then(r => r.json())]);
  const one = app.initializeApp(config), auth = au.getAuth(one), db = fs.getFirestore(one);
  if (fire.local) {
    au.connectAuthEmulator(auth, 'http://127.0.0.1:9199', {disableWarnings: true});
    fs.connectFirestoreEmulator(db, '127.0.0.1', 8185);
  }
  Object.assign(fire, {auth, db, au, fs, surahs, project: config.projectId});
}

// ---- What an action says ----

// Thrown when somebody else changed the same thing meanwhile.
export const CHANGED = new Error('changed');
export const WHY = {
  'permission-denied': 'Not allowed: the database refused it. Is this account still on the list?',
  'resource-exhausted': 'The free daily limit is used up. It starts again at midnight in California.',
  unauthenticated: 'Your sign-in has run out. Sign out, then sign in again.',
  'auth/popup-closed-by-user': 'The sign-in window was closed. Try again.',
  'auth/popup-blocked': 'The browser blocked the sign-in window. Allow pop-ups for this page, then try again.',
  'auth/unauthorized-domain': 'Sign-in is not allowed from this address yet. Add it in Firebase: Authentication, Settings, Authorized domains.',
  'auth/operation-not-allowed': 'Google sign-in is not switched on in Firebase yet.',
  'auth/configuration-not-found': 'Google sign-in is not switched on in Firebase yet.',
  'auth/user-mismatch': 'That was another Google account. Choose the one you signed in with.',
  'auth/user-disabled': 'This account is switched off in Firebase.',
  'auth/invalid-api-key': 'Firebase has no web app for this page yet. See docs/admin-panel.md.',
  'google/sign-in': 'Google wants to know again that it is you. Press Connect.',
  'google/scope': 'The permission was not given. Press Connect again and leave its box ticked.',
  'google/denied': 'Google refused it. This account may not have access there.',
  'google/off': 'This Google service is not switched on for the project yet. See docs/admin-panel.md.',
  'google/limit': 'Google’s limit for now is used up. Try again later.',
};
// "unknown" is what the database's library makes of a request that got no answer.
const NO_ANSWER = ['unknown', 'unavailable', 'deadline-exceeded', 'auth/network-request-failed'];

export function why(e) {
  if (e === CHANGED) return 'This was changed somewhere else since you opened the page, so nothing was saved. Load the latest first. What you typed here goes away.';
  if (!navigator.onLine) return 'No internet. Try again when you are online.';
  if (NO_ANSWER.includes(e.code)) return 'No answer. Check the internet, then try again.';
  return WHY[e.code] ?? `It did not work (${e.code ?? e.message}). Try again.`;
}

export function say(text = '', kind = '', reload = '') {
  for (const e of $$('.say')) e.textContent = text, e.className = 'say ' + kind;
  for (const b of $$('[data-reload]')) b.textContent = reload, b.hidden = !reload;
}

// One action at a time: says that it is running, then that it worked or why it did not. `retry`: what it needs to be done
// again is not on the page, so a button to load it is.
export async function run(doing, done, work, {retry = false} = {}) {
  if (is.busy) return false;
  is.busy = true;
  $('app').classList.add('busy');
  say(doing);
  let error;
  try {
    await work();
  } catch (e) {
    error = e;
  }
  is.busy = false;
  $('app').classList.remove('busy');
  if (error) say(why(error), 'bad', error === CHANGED ? 'Load the latest' : retry ? 'Try again' : '');
  else say(done, 'good');
  return !error;
}

// Asks before something that cannot be taken back.
export function ask(title, text, yes) {
  $('ask-title').textContent = title;
  $('ask-text').textContent = text;
  $('ask-yes').textContent = yes;
  $('ask').returnValue = '';
  $('ask').showModal();
  return new Promise(done => $('ask').addEventListener('close', () => done($('ask').returnValue === 'yes'), {once: true}));
}

// ---- Google's APIs, as the person who is signed in ----

// Each needs a permission the person gives in Google's window. The window only opens from a click, so a page has a
// Connect button for it. The key Google returns lasts an hour and is kept in this tab only.
const keyOf = scope => `google ${fire.auth.currentUser.uid} ${scope}`;
const SCOPE = 'https://www.googleapis.com/auth/';

// `scope` without the part all of them share, for example 'analytics.readonly'.
export function connected(scope) {
  if (fire.local) return sessionStorage.getItem('google local') !== 'no';
  const [until, token] = (sessionStorage.getItem(keyOf(scope)) ?? '').split(' ');
  return until > Date.now() ? token : '';
}

// Only from a click. Resolves when the permission is there.
export async function connectGoogle(...scopes) {
  if (fire.local) return sessionStorage.removeItem('google local');
  const {auth, au} = fire, google = new au.GoogleAuthProvider();
  for (const s of scopes) google.addScope(SCOPE + s);
  google.setCustomParameters({login_hint: auth.currentUser.email});
  const token = au.GoogleAuthProvider.credentialFromResult(await au.reauthenticateWithPopup(auth.currentUser, google))?.accessToken;
  if (!token) throw Object.assign(new Error('no token'), {code: 'google/scope'});
  for (const s of scopes) sessionStorage.setItem(keyOf(s), `${Date.now() + 55 * 60e3} ${token}`);
}

export function forgetGoogle() {
  for (const k of Object.keys(sessionStorage)) if (k.startsWith('google ')) sessionStorage.removeItem(k);
}

// One call. The answer is Google's JSON; an error has a code that WHY explains, and Google's own words in `message`.
export async function google(scope, url, body, method = body ? 'POST' : 'GET') {
  const token = fire.local ? 'local' : connected(scope), fail = (code, message = code) => { throw Object.assign(new Error(message), {code}) };
  if (!connected(scope)) fail('google/sign-in');
  let r;
  try {
    r = await fetch(url, {method, headers: {Authorization: `Bearer ${token}`, ...body && {'Content-Type': 'application/json'}}, body: body && JSON.stringify(body)});
  } catch {
    fail('unavailable');
  }
  const answer = await r.json().catch(() => ({}));
  if (r.ok) return answer;
  const {message, status, details = []} = answer.error ?? {}, reason = details.map(d => d.reason).find(Boolean);
  if (r.status === 401 || reason === 'ACCESS_TOKEN_SCOPE_INSUFFICIENT') sessionStorage.removeItem(keyOf(scope));
  fail(r.status === 401 ? 'google/sign-in' : reason === 'ACCESS_TOKEN_SCOPE_INSUFFICIENT' ? 'google/scope' : reason === 'SERVICE_DISABLED' ? 'google/off'
    : r.status === 403 ? 'google/denied' : r.status === 429 ? 'google/limit' : r.status >= 500 ? 'unavailable' : `google/${status ?? r.status}`, message);
}

// ---- The stamps in board/live ----

// When board/home or board/catalog is published, its stamp in board/live is set in the same transaction: the app reads either
// of them only when its stamp is not the one it last read it with, so a look of the app is one read. firestore.rules checks
// them (isStamps), lib/state/stamped_document.dart reads them. The notice page keeps them as they are.
const STAMPS = ['home', 'catalog'], LAST = 4102444800000;
const live = () => fire.fs.doc(fire.db, 'board', 'live');

// board/live as it is, or null. Among the transaction's reads, which come before its writes.
export const readLive = async t => (await t.get(live())).data() ?? null;

// Sets the stamp of `name` ('home' or 'catalog'), later than the one before even when this computer's clock is behind, and
// nothing else. A stamp the rules would refuse is left out. Without a board/live it is written as the update page writes it.
export function stamp(t, now, name) {
  const was = now?.stamps ?? {}, stamps = Object.fromEntries(STAMPS.filter(k => Number.isInteger(was[k]) && was[k] >= 0 && was[k] <= LAST).map(k => [k, was[k]]));
  stamps[name] = Math.max(Date.now(), (stamps[name] ?? -1) + 1);
  now ? t.update(live(), {stamps}) : t.set(live(), {every: 15, importantBelow: '', stamps});
}

// ---- Small things ----

// The same text for the same content, whatever the order of its fields.
export const text = v => JSON.stringify(v, (_, x) => x && typeof x === 'object' && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x);
export const tidy = s => (s ?? '').replace(/\s+/g, ' ').trim();
export const when = ms => {
  const d = new Date(ms), year = d.getFullYear() === new Date().getFullYear() ? {} : {year: 'numeric'};
  return d.toLocaleDateString('en-GB', {day: 'numeric', month: 'long', ...year}) + ', ' + d.toLocaleTimeString('en-GB', {hour: 'numeric', minute: '2-digit', hourCycle: 'h12'});
};
export const link = s => {
  try {
    const u = new URL(s);
    return /^https:\/\//i.test(s) && /[^.]\.[^.]/.test(u.hostname) && u.href.length <= 500 ? u : null;
  } catch {
    return null;
  }
};
export const size = n => n < 1e6 ? `${Math.max(1, Math.round(n / 1e3))} KB` : `${(n / 1e6).toFixed(1)} MB`;

export function setState(id, color, pill, about) {
  const p = $(id), [a, b] = p.children;
  p.hidden = false;
  a.className = 'pill ' + color;
  a.textContent = pill;
  b.textContent = about;
}

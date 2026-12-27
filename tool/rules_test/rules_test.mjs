// Tests firestore.rules in Google's emulator, without any package. From the root of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/rules_test.mjs"
//
// A "demo-" project never reaches the real one. Needs Java 21 or later.

import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const host = process.env.FIRESTORE_EMULATOR_HOST, project = process.env.GCLOUD_PROJECT;
if (!host || !project?.startsWith('demo-')) throw new Error('Run it with the command at the top of this file.');
const root = `projects/${project}/databases/(default)/documents`;
const api = `http://${host}/v1/${root}`;
const file = (name) => fileURLToPath(new URL(name, import.meta.url));

// ---- Firestore's REST API ----

const value = (v) =>
  v === null ? { nullValue: null }
  : Buffer.isBuffer(v) ? { bytesValue: v.toString('base64') }
  : typeof v === 'boolean' ? { booleanValue: v }
  : typeof v === 'number' ? (Number.isInteger(v) ? { integerValue: `${v}` } : { doubleValue: v })
  : typeof v === 'string' ? { stringValue: v }
  : Array.isArray(v) ? { arrayValue: { values: v.map(value) } }
  : { mapValue: { fields: fields(v) } };
const fields = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, value(v)]));

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');

/** The emulator takes tokens without a signature. */
const signIn = (email, { verified = true, provider = 'google.com' } = {}) =>
  `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${project}`, aud: project, sub: 'u1', user_id: 'u1',
    iat: 1, exp: 9999999999, email, email_verified: verified,
    firebase: { sign_in_provider: provider, identities: { email: [email] } },
  })}.`;

async function call(method, url, who, body) {
  const r = await fetch(url, {
    method,
    headers: who ? { Authorization: `Bearer ${who}` } : {},
    body: body && JSON.stringify(body),
  });
  return { status: r.status, body: await r.text() };
}

const get = (path, who) => call('GET', `${api}/${path}`, who);
const create = (path, data, who) => call('PATCH', `${api}/${path}?currentDocument.exists=false`, who, { fields: fields(data) });
const update = (path, data, who) => call('PATCH', `${api}/${path}?currentDocument.exists=true`, who, { fields: fields(data) });
/** Only the fields named in [mask], as Firebase's library writes an update. */
const updateOnly = (path, mask, data, who) =>
  call('PATCH', `${api}/${path}?currentDocument.exists=true&updateMask.fieldPaths=${mask}`, who, { fields: fields(data) });
const remove = (path, who) => call('DELETE', `${api}/${path}?currentDocument.exists=true`, who);
const query = (collection, who) => call('POST', `${api}:runQuery`, who, { structuredQuery: { from: [{ collectionId: collection }] } });

/** A list of the one document that may be read by itself. */
const queryOne = (path, who) => call('POST', `${api}:runQuery`, who, { structuredQuery: {
  from: [{ collectionId: path.split('/')[0] }],
  where: { fieldFilter: { field: { fieldPath: '__name__' }, op: 'EQUAL', value: { referenceValue: `${root}/${path}` } } },
} });

/** Past the rules, to prepare a test. */
const owner = 'owner';
async function put(path, data) {
  const r = await call('PATCH', `${api}/${path}`, owner, { fields: fields(data) });
  if (r.status !== 200) throw new Error(`Cannot prepare ${path}: ${r.body}`);
}
const clear = () => call('DELETE', `http://${host}/emulator/v1/${root}`, owner);

// ---- Counting ----

let passed = 0;
const failures = [];
const check = (name, ok, note = '') => (ok ? passed++ : failures.push(`${name} ${note}`.trim()));

/** [allowed] is the status wanted when it is not simply 200. A refusal is always 403, never another error. */
async function allows(name, answer, allowed = 200) {
  const r = await answer;
  check(`allowed: ${name}`, r.status === allowed, `(got ${r.status} ${r.body.slice(0, 200)})`);
  return r;
}
async function refuses(name, answer) {
  const r = await answer;
  check(`refused: ${name}`, r.status === 403, `(got ${r.status} ${r.body.slice(0, 200)})`);
}

// ---- The data ----

const from = Date.UTC(2026, 11, 25), until = from + 7 * 24 * 3600 * 1000;
const notice = {
  id: 'n1', on: true,
  en: { title: 'Read Al-Kahf today', subtitle: 'It is Friday', button: 'Open' },
  ur: { title: 'آج سورۃ الکہف پڑھیں', subtitle: '', button: 'کھولیں' },
  picture: 'p1', opens: { kind: 'surah', surah: 18, ayah: 1 }, from, until, below: '2.4.0', closable: true,
};
const board = { every: 15, importantBelow: '2.3.0', notice };
const stamps = { home: 1766620800000, catalog: 1766707200000 };
const withNotice = (changes) => ({ ...board, notice: { ...notice, ...changes } });
const without = (o, key) => Object.fromEntries(Object.entries(o).filter(([k]) => k !== key));
const picture = (bytes = 100 * 1024, type = 'image/jpeg') => ({ type, data: Buffer.alloc(bytes, 7) });

const admin = signIn('Admin.One@Example.com'); // in admins as admin.one@example.com
const second = signIn('second@example.com');
const notAdmins = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('reader@example.com'),
  'an admin email that is not verified': signIn('admin.one@example.com', { verified: false }),
  'an admin email with a password': signIn('admin.one@example.com', { provider: 'password' }),
  'an anonymous sign-in': signIn(undefined, { provider: 'anonymous' }),
  'a letter that only looks like an English one (Kelvin sign)': signIn('\u212Aing@example.com'), // king@ is an admin
  'an email with other than plain letters, even if it is in admins': signIn('süd@example.com'),
  'an email with a path in it': signIn('x/admins/admin.one@example.com'),
};

async function prepare() {
  await clear();
  for (const email of ['admin.one', 'second', 'king', 'süd']) await put(`admins/${email}@example.com`, { name: 'x' });
}

// ---- The tests ----

const loaded = await call('PUT', `http://${host}/emulator/v1/projects/${project}:securityRules`, undefined, {
  rules: { files: [{ name: 'firestore.rules', content: readFileSync(file('../../firestore.rules'), 'utf8') }] },
});
if (loaded.status !== 200) throw new Error(`The rules do not load: ${loaded.body}`);

// Reading, as the app does: a plain GET with nothing in it.
await prepare();
await allows('the app looks before there is any board', get('board/live'), 404);
await put('board/live', board);
const unstamped = await allows('the app reads a board without stamps', get('board/live'));
await put('board/live', { ...board, stamps });
await put('board/draft', board);
await put('pictures/p1', picture());
const live = await allows('the app reads the board', get('board/live'));
const pic = await allows('the app reads a picture', get('pictures/p1'));

function inTheApp(json, ...args) {
  const r = spawnSync('dart', [file('read_board.dart'), ...args], { input: json, encoding: 'utf8' });
  if (r.status !== 0) return `dart: ${r.error ?? r.stderr}`;
  return r.stdout.trim();
}
const same = (name, got, want) => check(name, got === JSON.stringify(want), `\n  got  ${got}\n  want ${JSON.stringify(want)}`);
same('the app understands the board', inTheApp(live.body), {
  every: 15, importantBelow: '2.3.0', id: 'n1', title: notice.en.title, button: 'Open', urdu: notice.ur.title,
  picture: 'p1', surah: 18, ayah: 1, from, until, below: '2.4.0', closable: true, stamps,
});
same('the app reads no stamps as none', JSON.stringify(JSON.parse(inTheApp(unstamped.body)).stamps), {});
same('the app understands the picture', inTheApp(pic.body, 'picture'), { type: 'image/jpeg', bytes: 100 * 1024 });

for (const [name, who] of Object.entries({ 'nobody signed in': undefined, 'an admin': admin })) {
  for (const c of ['board', 'pictures', 'admins']) {
    await refuses(`${name} lists ${c}`, get(c, who));
    await refuses(`${name} queries ${c}`, query(c, who));
  }
  for (const path of ['board/live', 'pictures/p1', 'admins/admin.one@example.com']) {
    await refuses(`${name} queries for ${path}`, queryOne(path, who));
  }
  await refuses(`${name} reads another board`, get('board/draft', who));
  await refuses(`${name} reads another collection`, get('other/x', who));
}

// Who is an admin.
for (const [name, who] of Object.entries(notAdmins)) {
  await prepare();
  await refuses(`${name} creates the board`, create('board/live', board, who));
  await refuses(`${name} creates a picture`, create('pictures/p1', picture(), who));
  await put('board/live', board);
  await put('pictures/p1', picture());
  await refuses(`${name} updates the board`, update('board/live', board, who));
  await refuses(`${name} sets a stamp alone`, updateOnly('board/live', 'stamps', { stamps }, who));
  await refuses(`${name} deletes a picture`, remove('pictures/p1', who));
}
for (const [name, who] of Object.entries({ 'an admin (capitals in the email)': admin, 'a second admin': second })) {
  await prepare();
  await allows(`${name} creates the board`, create('board/live', board, who));
  await allows(`${name} updates the board`, update('board/live', withNotice({ on: false }), who));
  await allows(`${name} creates a picture`, create('pictures/p2', picture(), who));
  await allows(`${name} deletes a picture`, remove('pictures/p2', who));
}
await prepare();
await remove('admins/second@example.com', owner);
await refuses('someone taken out of admins, still signed in', create('board/live', board, second));

// admins: only one's own, and never written.
await prepare();
await allows('an admin reads their own entry', get('admins/admin.one@example.com', admin));
await allows('someone who is not an admin learns that', get('admins/reader@example.com', signIn('reader@example.com')), 404);
await refuses('an admin reads the entry of another', get('admins/second@example.com', admin));
await refuses('nobody signed in reads an entry', get('admins/second@example.com'));
for (const name of ['an admin email that is not verified', 'an admin email with a password']) {
  await refuses(`${name} reads the entry`, get('admins/admin.one@example.com', notAdmins[name]));
}
await refuses('an admin adds another', create('admins/new@example.com', { name: 'x' }, admin));
await refuses('someone adds themselves', create('admins/reader@example.com', { name: 'x' }, signIn('reader@example.com')));
await refuses('an admin changes their entry', update('admins/admin.one@example.com', { name: 'y' }, admin));
await refuses('an admin deletes an entry', remove('admins/second@example.com', admin));

// Writes that no admin may do.
await put('board/live', board);
await put('pictures/p1', picture());
await refuses('an admin deletes the board', remove('board/live', admin));
await refuses('an admin writes another board', create('board/draft', board, admin));
await refuses('an admin writes another collection', create('other/x', { a: 1 }, admin));
await refuses('an admin changes a picture', update('pictures/p1', picture(10), admin));

// Pictures.
await allows('a WebP picture', create('pictures/a1', picture(80 * 1024, 'image/webp'), admin));
for (const [name, data] of Object.entries({
  'a picture of 101 KB': picture(101 * 1024),
  'a picture one byte too large': picture(100 * 1024 + 1),
  'a picture without bytes': picture(0),
  'a picture of another type': picture(10, 'image/svg+xml'),
  'a picture with another key': { ...picture(10), by: 'me' },
  'a picture without its type': without(picture(10), 'type'),
  'a picture without its data': without(picture(10), 'data'),
  'a picture as text': { type: 'image/jpeg', data: 'AAAA' },
})) await refuses(name, create('pictures/a2', data, admin));
await refuses('a picture with an odd name', create('pictures/a b', picture(10), admin));

// The shape of the board, each as a create and as an update.
const x = (n) => 'x'.repeat(n);
const words = (changes) => ({ ...notice.en, ...changes });
const good = {
  'the longest texts': withNotice({ en: { title: x(40), subtitle: x(120), button: x(24) }, ur: { title: x(40), subtitle: x(120), button: x(24) } }),
  '40 Urdu letters': withNotice({ ur: { title: 'ک'.repeat(40), subtitle: 'ک'.repeat(120), button: 'ک'.repeat(24) } }),
  'no Urdu, no picture, for everyone': withNotice({ ur: {}, picture: '', below: '' }),
  'no subtitle and no button': withNotice({ en: { title: 'A', subtitle: '', button: '' }, opens: { kind: 'none' } }),
  'taken down, cannot be closed': withNotice({ on: false, closable: false }),
  'no notice yet': without(board, 'notice'),
  'no important update': { ...board, importantBelow: '' },
  'every 1440': { ...board, every: 1440 },
  'both stamps': { ...board, stamps },
  'the stamp of Home alone, 0': { ...board, stamps: { home: 0 } },
  'the stamp of the catalog alone, at the start of 2100': { ...board, stamps: { catalog: 4102444800000 } },
  'stamps, and no notice yet': { ...without(board, 'notice'), stamps },
  'an empty map of stamps': { ...board, stamps: {} },
  'the last ayah of the longest surah': withNotice({ opens: { kind: 'surah', surah: 2, ayah: 286 } }),
  'surah 114': withNotice({ opens: { kind: 'surah', surah: 114, ayah: 6 } }),
  'a link': withNotice({ opens: { kind: 'web', url: 'https://nasihun.com/one-verse?a=1#b' } }),
  ...Object.fromEntries(['surahs', 'progress', 'library', 'playlists', 'bookmarks']
    .map((screen) => [`screen ${screen}`, withNotice({ opens: { kind: 'screen', screen } })])),
};
const bad = {
  'another key in the board': { ...board, by: 'admin.one@example.com' },
  'another key in the notice': withNotice({ by: 'admin.one@example.com' }),
  'another key in the words': withNotice({ en: words({ note: 'x' }) }),
  'another key in the Urdu words': withNotice({ ur: words({ note: 'x' }) }),
  'no every': without(board, 'every'),
  'every 14': { ...board, every: 14 },
  'every 1441': { ...board, every: 1441 },
  'every 15.5': { ...board, every: 15.5 },
  'every as text': { ...board, every: '15' },
  'no importantBelow': without(board, 'importantBelow'),
  ...Object.fromEntries([5, 'home', null, true, [1], [stamps]].map((v) => [`stamps ${JSON.stringify(v)}`, { ...board, stamps: v }])),
  'the stamp of another document': { ...board, stamps: { ...stamps, mood: 1 } },
  ...Object.fromEntries([['as text', '1766620800000'], ['below 0', -1], ['after 2100', 4102444800001], ['with a fraction', 1.5],
    ['that is null', null], ['that is a map', { at: 1 }], ['that is true', true]]
    .flatMap(([name, v]) => [[`a stamp of Home ${name}`, { ...board, stamps: { home: v } }], [`a stamp of the catalog ${name}`, { ...board, stamps: { ...stamps, catalog: v } }]])),
  ...Object.fromEntries(['2.4', '2.4.0.1', 'v2.4.0', '2.4.0+12', '2.4.x', ' 2.4.0', 'all', 240, null]
    .flatMap((v) => [[`importantBelow ${v}`, { ...board, importantBelow: v }], [`below ${v}`, withNotice({ below: v })]])),
  'a notice that is not a map': { ...board, notice: 'x' },
  'a notice that is null': { ...board, notice: null },
  ...Object.fromEntries(Object.keys(notice).map((k) => [`a notice without ${k}`, { ...board, notice: without(notice, k) }])),
  'an empty id': withNotice({ id: '' }),
  'an id with a slash': withNotice({ id: 'a/b' }),
  'an id of 65': withNotice({ id: x(65) }),
  'on as text': withNotice({ on: 'true' }),
  'closable as a number': withNotice({ closable: 1 }),
  'words as text': withNotice({ en: 'x' }),
  'no English': withNotice({ en: {} }),
  'an empty title': withNotice({ en: words({ title: '' }) }),
  'a title of spaces': withNotice({ en: words({ title: '   ' }) }),
  'a title of 41': withNotice({ en: words({ title: x(41) }) }),
  'a subtitle of 121': withNotice({ en: words({ subtitle: x(121) }) }),
  'a button of 25': withNotice({ en: words({ button: x(25) }) }),
  'a subtitle that is a number': withNotice({ en: words({ subtitle: 5 }) }),
  'words without a button': withNotice({ en: without(notice.en, 'button') }),
  'an Urdu title of 41': withNotice({ ur: words({ title: x(41) }) }),
  'an Urdu subtitle of 121': withNotice({ ur: words({ subtitle: x(121) }) }),
  'an Urdu button of 25': withNotice({ ur: words({ button: x(25) }) }),
  'Urdu without a title': withNotice({ ur: words({ title: '' }) }),
  'Urdu as null': withNotice({ ur: null }),
  'a picture with a path': withNotice({ picture: '../board/live' }),
  'a picture that is a number': withNotice({ picture: 1 }),
  'from as text': withNotice({ from: '2026-12-25' }),
  'from 0': withNotice({ from: 0 }),
  'until as part of a number': withNotice({ until: until + 0.5 }),
  'until the same as from': withNotice({ until: from }),
  'until before from': withNotice({ until: from - 1 }),
  'until after every date there is': withNotice({ until: 9e15 }),
  'opens nothing it knows': withNotice({ opens: { kind: 'app' } }),
  'opens without a kind': withNotice({ opens: {} }),
  'opens as text': withNotice({ opens: 'none' }),
  'none with a link': withNotice({ opens: { kind: 'none', url: 'https://nasihun.com' } }),
  'a screen it does not know': withNotice({ opens: { kind: 'screen', screen: 'settings' } }),
  'a screen without its name': withNotice({ opens: { kind: 'screen' } }),
  'a screen with a surah': withNotice({ opens: { kind: 'screen', screen: 'library', surah: 1 } }),
  'surah 0': withNotice({ opens: { kind: 'surah', surah: 0, ayah: 1 } }),
  'surah 115': withNotice({ opens: { kind: 'surah', surah: 115, ayah: 1 } }),
  'ayah 0': withNotice({ opens: { kind: 'surah', surah: 1, ayah: 0 } }),
  'ayah 287': withNotice({ opens: { kind: 'surah', surah: 2, ayah: 287 } }),
  'a surah without its ayah': withNotice({ opens: { kind: 'surah', surah: 1 } }),
  'a surah as text': withNotice({ opens: { kind: 'surah', surah: '1', ayah: 1 } }),
  'a surah with a link': withNotice({ opens: { kind: 'surah', surah: 1, ayah: 1, url: 'https://nasihun.com' } }),
  ...Object.fromEntries(['http://nasihun.com', 'javascript:alert(1)', 'nasihun.com', 'https://', 'https://x', 'https://nasihun.com/a b',
    ' https://nasihun.com', 'x\nhttps://nasihun.com', `https://nasihun.com/${x(500)}`, 5]
    .map((url) => [`the link ${JSON.stringify(url).slice(0, 40)}`, withNotice({ opens: { kind: 'web', url } })])),
  'web without a link': withNotice({ opens: { kind: 'web' } }),
  'web with a screen': withNotice({ opens: { kind: 'web', url: 'https://nasihun.com', screen: 'library' } }),
};
for (const [name, data] of Object.entries(good)) {
  await prepare();
  await allows(`create, ${name}`, create('board/live', data, admin));
  await allows(`update, ${name}`, update('board/live', data, admin));
}
await prepare();
for (const [name, data] of Object.entries(bad)) await refuses(`create, ${name}`, create('board/live', data, admin));
await put('board/live', board);
for (const [name, data] of Object.entries(bad)) await refuses(`update, ${name}`, update('board/live', data, admin));
check('after all refusals the board is as it was', (await get('board/live')).body.includes(notice.en.title));

// The stamps alone: the pages of Home suggestions and the catalog publish even when the rest of the board is something isBoard
// refuses, such as a board changed by hand in the console, and they cannot change that rest.
const odd = { ...board, every: 5, by: 'the console' };
const stored = async () => JSON.parse((await get('board/live')).body).fields;
const sorted = (o) => Object.fromEntries(Object.entries(o).sort(([a], [b]) => (a < b ? -1 : 1)));
const stampsOf = (f) => JSON.stringify(sorted(Object.fromEntries(Object.entries(f.stamps?.mapValue.fields ?? {}).map(([k, v]) => [k, Number(v.integerValue)]))));
await prepare();
await put('board/live', odd);
await allows('an admin sets the stamps alone, as the page does', updateOnly('board/live', 'stamps', { stamps: { home: 1 } }, admin));
await allows('an admin sets one stamp by its path', updateOnly('board/live', 'stamps.catalog', { stamps: { catalog: 2 } }, admin));
let now = await stored();
check('the stamps are there, and the rest as it was', now.every.integerValue === '5' && now.by.stringValue === 'the console'
  && now.notice.mapValue.fields.id.stringValue === 'n1' && stampsOf(now) === JSON.stringify({ catalog: 2, home: 1 }),
  JSON.stringify(now).slice(0, 300));
await allows('an admin writes the whole board with only the stamps changed', update('board/live', { ...odd, stamps: { home: 3, catalog: 2 } }, admin));
await refuses('an admin changes a stamp and something else', update('board/live', { ...odd, every: 6, stamps: { home: 4, catalog: 2 } }, admin));
await refuses('an admin changes a stamp and something else, by their paths',
  updateOnly('board/live', 'stamps&updateMask.fieldPaths=by', { stamps: { home: 4 }, by: 'me' }, admin));
for (const [name, v] of Object.entries({ 'odd stamps alone': { home: 'x' }, 'the stamp of another document alone': { mood: 1 }, 'stamps that are not a map alone': 7 })) {
  await refuses(`an admin sets ${name}`, updateOnly('board/live', 'stamps', { stamps: v }, admin));
}
await refuses('an admin takes the stamps away from a board isBoard refuses', updateOnly('board/live', 'stamps', {}, admin));
now = await stored();
same('after these refusals the board and its stamps are as they were', JSON.stringify([now.every, now.by, stampsOf(now)]),
  [{ integerValue: '5' }, { stringValue: 'the console' }, JSON.stringify({ catalog: 2, home: 3 })]);
await prepare();
await refuses('an admin creates a board of stamps alone', create('board/live', { stamps }, admin));
await put('board/live', { ...board, stamps });
await allows('the notice page takes a notice down and keeps them', updateOnly('board/live', 'notice.on', { notice: { on: false } }, admin));
await allows('the update page changes the update and keeps them', updateOnly('board/live', 'importantBelow', { importantBelow: '' }, admin));
await allows('the notice page writes the whole board with them', update('board/live', { ...withNotice({ id: 'n2' }), stamps }, admin));
same('they are kept', stampsOf(await stored()), sorted(stamps));
await allows('the notice page of an older panel leaves them out', update('board/live', board, admin));
same('then there are none', stampsOf(await stored()), {});

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

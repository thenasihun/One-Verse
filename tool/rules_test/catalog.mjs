// Tests firestore.rules for board/catalog, what the app offers of its catalog, in Google's emulator. From the root of the
// repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/catalog.mjs"
//
// It clears only what it writes, so it also runs next to other tests. It puts board/catalog back as it was.

import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const host = process.env.FIRESTORE_EMULATOR_HOST, project = process.env.GCLOUD_PROJECT;
if (!host || !project?.startsWith('demo-')) throw new Error('Run it with the command at the top of this file.');
const root = `projects/${project}/databases/(default)/documents`, api = `http://${host}/v1/${root}`;
const file = (name) => fileURLToPath(new URL(name, import.meta.url));

const value = (v) =>
  v === null ? { nullValue: null }
  : typeof v === 'boolean' ? { booleanValue: v }
  : typeof v === 'number' ? (Number.isInteger(v) ? { integerValue: `${v}` } : { doubleValue: v })
  : typeof v === 'string' ? { stringValue: v }
  : Array.isArray(v) ? { arrayValue: { values: v.map(value) } }
  : { mapValue: { fields: fields(v) } };
const fields = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, value(v)]));

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
/** The emulator takes tokens without a signature. */
const signIn = (email, provider = 'google.com', verified = true) =>
  `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${project}`, aud: project, sub: 'u1', user_id: 'u1', iat: 1, exp: 9999999999,
    email, email_verified: verified, firebase: { sign_in_provider: provider, identities: { email: [email] } },
  })}.`;

async function call(method, url, who, body) {
  const r = await fetch(url, { method, headers: who ? { Authorization: `Bearer ${who}` } : {}, body: body && JSON.stringify(body) });
  return { status: r.status, body: await r.text() };
}
const get = (path, who) => call('GET', `${api}/${path}`, who);
const create = (path, data, who) => call('PATCH', `${api}/${path}?currentDocument.exists=false`, who, { fields: fields(data) });
const update = (path, data, who) => call('PATCH', `${api}/${path}?currentDocument.exists=true`, who, { fields: fields(data) });
const remove = (path, who) => call('DELETE', `${api}/${path}`, who);
const put = async (path, data) => {
  const r = await call('PATCH', `${api}/${path}`, 'owner', { fields: fields(data) });
  if (r.status !== 200) throw new Error(`Cannot prepare ${path}: ${r.body}`);
};

let passed = 0;
const failures = [];
const check = (name, ok, note = '') => (ok ? passed++ : failures.push(`${name} ${note}`.trim()));
const allows = async (name, answer) => { const r = await answer; check(`allowed: ${name}`, r.status === 200, `(got ${r.status} ${r.body.slice(0, 300)})`); return r };
const refuses = async (name, answer) => { const r = await answer; check(`refused: ${name}`, r.status === 403 && !/limit|maximum/i.test(r.body), `(got ${r.status} ${r.body.slice(0, 300)})`) };

const loaded = await call('PUT', `http://${host}/emulator/v1/projects/${project}:securityRules`, undefined, {
  rules: { files: [{ name: 'firestore.rules', content: readFileSync(file('../../firestore.rules'), 'utf8') }] },
});
if (loaded.status !== 200) throw new Error(`The rules do not load: ${loaded.body}`);

const me = 'catalog-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('catalog-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
await put(`admins/${me}`, { name: 'x' });

const path = 'board/catalog', before = await get(path, 'owner');

// The page checks each entry and the app checks it again; the rules look at the lists, so here they are as long as the
// page lets them be.
const MOST = { hiddenReciters: 100, hiddenVoices: 50, hiddenTranslations: 300, hiddenTafsir: 50, recordings: 500 };
const x = (n) => 'x'.repeat(n);
const entry = {
  hiddenReciters: (i) => `${x(61)}${100 + i}`,
  hiddenVoices: (i) => `${x(61)}${100 + i}`,
  hiddenTranslations: (i) => `${x(61)}${100 + i}`,
  hiddenTafsir: (i) => 1000 + i,
  recordings: (i) => ({ reciter: `${x(61)}${100 + (i % 100)}`, surah: 1 + (i % 114), use: 'replacement' }),
};
/** Every list, each with `n[field]` entries, else none. */
const catalog = (n = {}) => Object.fromEntries(Object.keys(MOST).map((f) => [f, Array.from({ length: n[f] ?? 0 }, (_, i) => entry[f](i))]));
const full = catalog(MOST);

await remove(path, 'owner');
const none = await get(path);
check('the app looks before the panel wrote it: not there, not refused', none.status === 404, `(got ${none.status})`);
for (const [name, who] of Object.entries(strangers)) await refuses(`${name} writes it first`, create(path, catalog({ hiddenReciters: 1 }), who));
await allows('an admin writes it first, with full lists', create(path, full, admin));
await allows('the app reads it, without a sign-in', get(path));
await allows('all lists empty', update(path, catalog(), admin));
for (const [f, most] of Object.entries(MOST)) {
  await allows(`${most} in ${f}`, update(path, catalog({ [f]: most }), admin));
  await refuses(`${most + 1} in ${f}`, update(path, catalog({ [f]: most + 1 }), admin));
  const { [f]: _, ...without } = catalog();
  await refuses(`no ${f}`, update(path, without, admin));
  await refuses(`${f} as a map`, update(path, { ...catalog(), [f]: { 0: entry[f](0) } }, admin));
  await refuses(`${f} as text`, update(path, { ...catalog(), [f]: 'x' }, admin));
}
await refuses('another field next to them', update(path, { ...catalog(), by: me }, admin));
await refuses('the old name of the reciters', update(path, { ...catalog(), hidden: [] }, admin));
await refuses('an admin deletes it', remove(path, admin));
await refuses('an admin writes another board', create('board/catalogs', catalog(), admin));
await refuses('an admin writes the old board', create('board/audio', { hidden: [], recordings: [] }, admin));
for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} changes it`, update(path, catalog(), who));
  await refuses(`${name} deletes it`, remove(path, who));
}
await update(path, full, admin);
check('after all refusals it is the full lists', JSON.parse((await get(path)).body).fields.hiddenTranslations.arrayValue.values.length === 300);

// What the page writes is what the app reads, odd entries left out.
await allows('an admin writes what the page writes', update(path, {
  hiddenReciters: ['ov.tunaiji', 'Not An Id'],
  hiddenVoices: ['ur.khan'],
  hiddenTranslations: ['en.asad', 'ur.maududi', 'en asad'],
  hiddenTafsir: [160, 'x'],
  recordings: [
    { reciter: 'ar.abdurrahmaansudais', surah: 3, use: 'replacement' },
    { reciter: 'ar.shaatree', surah: 10, use: 'quran.com' },
    { reciter: 'ar.shaatree', surah: 115, use: 'qul' },
    { reciter: 'ar.alafasy', surah: 1, use: 'loud' },
  ],
}, admin));
const read = spawnSync('dart', [file('read_catalog.dart')], { input: (await get(path)).body, encoding: 'utf8' });
const got = read.status === 0 ? read.stdout.trim() : `dart: ${read.error ?? read.stderr}`;
const want = JSON.stringify({
  hiddenReciters: ['ov.tunaiji'], hiddenVoices: ['ur.khan'], hiddenTranslations: ['en.asad', 'ur.maududi'], hiddenTafsir: [160],
  recordings: { 'ar.abdurrahmaansudais': { 3: 'replacement' }, 'ar.shaatree': { 10: 'quran.com' } },
});
check('the app understands it', got === want, `\n  got  ${got}\n  want ${want}`);

// ---- Leaving it as it was ----

if (before.status === 200) await call('PATCH', `${api}/${path}`, 'owner', { fields: JSON.parse(before.body).fields });
else await remove(path, 'owner');
for (const p of ['board/catalogs', 'board/audio', `admins/${me}`]) await remove(p, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

// Tests firestore.rules for the Mood lists, board/mood, in Google's emulator. From the root of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/mood.mjs"
//
// It clears only what it writes, so it also runs next to other tests. It puts board/mood back as it was.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const host = process.env.FIRESTORE_EMULATOR_HOST, project = process.env.GCLOUD_PROJECT;
if (!host || !project?.startsWith('demo-')) throw new Error('Run it with the command at the top of this file.');
const root = `projects/${project}/databases/(default)/documents`, api = `http://${host}/v1/${root}`;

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
/** A refusal is always 403, and never because of a limit of the emulator. */
const refuses = async (name, answer) => { const r = await answer; check(`refused: ${name}`, r.status === 403 && !/limit|maximum/i.test(r.body), `(got ${r.status} ${r.body.slice(0, 300)})`) };

const loaded = await call('PUT', `http://${host}/emulator/v1/projects/${project}:securityRules`, undefined, {
  rules: { files: [{ name: 'firestore.rules', content: readFileSync(fileURLToPath(new URL('../../firestore.rules', import.meta.url)), 'utf8') }] },
});
if (loaded.status !== 200) throw new Error(`The rules do not load: ${loaded.body}`);

const me = 'mood-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('mood-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
await put(`admins/${me}`, { name: 'x' });

// Each item is checked by the page before it writes and by the app after it reads; the rules look at the shape only, because
// one request may take 1000 steps there. So here the lists are as long as the page lets them be, and about as large: the page
// writes at most 500 KB.
const x = (n) => 'x'.repeat(n), ur = (n) => 'ک'.repeat(n);
const groups = (n) => Array.from({ length: n }, (_, i) => ({ id: `${x(38)}${10 + i}`, en: x(40), ur: ur(40) }));
const items = (n, feelings, passages = 2) => Array.from({ length: n }, (_, i) => ({
  id: `${x(37)}${100 + i}`, group: `${x(38)}10`, en: x(40), ur: ur(40), on: true, ...(feelings ? { home: i < 6 ? i + 1 : 0 } : { topics: [976, 1145, 11] }),
  passages: Array.from({ length: passages }, (_, j) => ({ s: 2, a: 1 + j, b: 3 + j, ok: j % 2 === 0, note: ur(40), from: 'lists: Fathir, Muwattah, OneVerse, Sakinah, SalahSync' })),
}));
const mood = (f = {}, m = {}) => ({
  feelings: { groups: groups(f.groups ?? 5), items: items(f.items ?? 30, true, f.passages) },
  moments: { groups: groups(m.groups ?? 4), items: items(m.items ?? 21, false, m.passages) },
});
const largest = mood({ groups: 20, items: 100, passages: 9 }, { groups: 20, items: 100, passages: 9 });
const kb = Math.round(JSON.stringify(largest).length / 1e3);

const before = await get('board/mood', 'owner');
await remove('board/mood', 'owner');
for (const [name, who] of Object.entries(strangers)) await refuses(`${name} starts the lists`, create('board/mood', mood(), who));
await allows('an admin starts them', create('board/mood', mood(), admin));
await allows('the app reads them, without a sign-in', get('board/mood'));
await allows(`the longest lists, ${kb} KB`, update('board/mood', largest, admin));
await allows('empty lists', update('board/mood', mood({ groups: 0, items: 0 }, { groups: 0, items: 0 }), admin));
await refuses('21 groups of feelings', update('board/mood', mood({ groups: 21 }), admin));
await refuses('21 groups of moments', update('board/mood', mood({}, { groups: 21 }), admin));
await refuses('101 feelings', update('board/mood', mood({ items: 101 }), admin));
await refuses('101 moments', update('board/mood', mood({}, { items: 101 }), admin));
const { feelings, moments } = mood();
await refuses('without the moments', update('board/mood', { feelings }, admin));
await refuses('without the feelings', update('board/mood', { moments }, admin));
await refuses('another field', update('board/mood', { feelings, moments, by: me }, admin));
await refuses('feelings as a list', update('board/mood', { feelings: [feelings], moments }, admin));
await refuses('feelings as text', update('board/mood', { feelings: 'x', moments }, admin));
await refuses('another field next to the groups', update('board/mood', { feelings: { ...feelings, home: [] }, moments }, admin));
await refuses('no groups', update('board/mood', { feelings: { items: feelings.items }, moments }, admin));
await refuses('no items', update('board/mood', { feelings, moments: { groups: moments.groups } }, admin));
await refuses('groups as a map', update('board/mood', { feelings: { ...feelings, groups: { g1: feelings.groups[0] } }, moments }, admin));
await refuses('items as text', update('board/mood', { feelings, moments: { ...moments, items: 'x' } }, admin));
await refuses('an admin deletes them', remove('board/mood', admin));
for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} changes them`, update('board/mood', mood(), who));
  await refuses(`${name} deletes them`, remove('board/mood', who));
}
const now = JSON.parse((await get('board/mood')).body).fields;
check('after all refusals they are the empty lists', now.feelings.mapValue.fields.items.arrayValue.values === undefined && now.moments.mapValue.fields.groups.arrayValue.values === undefined);

// ---- Leaving it as it was ----

if (before.status === 200) await call('PATCH', `${api}/board/mood`, 'owner', { fields: JSON.parse(before.body).fields });
else await remove('board/mood', 'owner');
await remove(`admins/${me}`, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

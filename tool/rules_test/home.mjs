// Tests firestore.rules for Home's suggestions, board/home, in Google's emulator. From the root of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/home.mjs"
//
// The names of the lists and how many each may have come from assets/data/home.json, so this also says when the rules and
// that file no longer agree. It puts board/home back as it was.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const host = process.env.FIRESTORE_EMULATOR_HOST, project = process.env.GCLOUD_PROJECT;
if (!host || !project?.startsWith('demo-')) throw new Error('Run it with the command at the top of this file.');
const root = `projects/${project}/databases/(default)/documents`, api = `http://${host}/v1/${root}`;
const file = (name) => readFileSync(fileURLToPath(new URL(name, import.meta.url)), 'utf8');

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

let passed = 0;
const failures = [];
const check = (name, ok, note = '') => (ok ? passed++ : failures.push(`${name} ${note}`.trim()));
const allows = async (name, answer) => { const r = await answer; check(`allowed: ${name}`, r.status === 200, `(got ${r.status} ${r.body.slice(0, 300)})`); return r };
/** A refusal is always 403, and not one for a limit of the emulator. */
const refuses = async (name, answer) => { const r = await answer; check(`refused: ${name}`, r.status === 403 && !/limit|maximum/i.test(r.body), `(got ${r.status} ${r.body.slice(0, 300)})`) };

const loaded = await call('PUT', `http://${host}/emulator/v1/projects/${project}:securityRules`, undefined, {
  rules: { files: [{ name: 'firestore.rules', content: file('../../firestore.rules') }] },
});
if (loaded.status !== 200) throw new Error(`The rules do not load: ${loaded.body}`);

const me = 'home-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('home-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
const put = async (path, data) => {
  const r = await call('PATCH', `${api}/${path}`, 'owner', { fields: fields(data) });
  if (r.status !== 200) throw new Error(`Cannot prepare ${path}: ${r.body}`);
};
await put(`admins/${me}`, { name: 'x' });

// Each pick as large as the page lets it be: the rules count them only.
const { lists } = JSON.parse(file('../../assets/data/home.json'));
const x = (n) => 'ک'.repeat(n);
const pick = { surah: 2, from: 1, to: 286, kicker: x(30), title: x(40), why: x(70) };
const items = (l, n) => Array.from({ length: n }, (_, i) => (l.kind === 'verse' ? { surah: 2, ayah: 1 + i % 286 } : { ...pick, surah: 1 + i % 114 }));
const most = Object.fromEntries(lists.map((l) => [l.id, items(l, l.most)]));

const before = await get('board/home', 'owner');
await remove('board/home', 'owner');

for (const [name, who] of Object.entries(strangers)) await refuses(`${name} starts the lists`, create('board/home', {}, who));
await allows('an admin starts with nothing: every list is the app\'s own', create('board/home', {}, admin));
await allows('the app reads it, without a sign-in', get('board/home'));
await allows('every list at its most, all at once', update('board/home', most, admin));
check('which is not too large for one document', JSON.stringify(fields(most)).length < 1_000_000);
for (const l of lists) {
  // Without a mask the whole document is written: this one list, the others the app's own.
  const each = (n) => update('board/home', { [l.id]: items(l, n) }, admin);
  await allows(`${l.id} with ${l.least}`, each(l.least));
  await allows(`${l.id} with ${l.most}`, each(l.most));
  await refuses(`${l.id} with ${l.most + 1}`, each(l.most + 1));
  if (l.least > 0) await refuses(`${l.id} with ${l.least - 1}`, each(l.least - 1));
  await refuses(`${l.id} as a map`, update('board/home', { [l.id]: { 0: items(l, 1)[0] } }, admin));
  await refuses(`${l.id} as text`, update('board/home', { [l.id]: 'x' }, admin));
}
await allows('all at their most again', update('board/home', most, admin));
await refuses('a list the rules do not know', update('board/home', { mood: items(lists[0], 4) }, admin));
await refuses('another field next to the lists', update('board/home', { ...most, by: me }, admin));
for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} changes the lists`, update('board/home', { morning: items(lists[0], 4) }, who));
  await refuses(`${name} deletes them`, remove('board/home', who));
}
await refuses('an admin deletes them: the page writes an empty document instead', remove('board/home', admin));
const kept = JSON.parse((await get('board/home')).body).fields;
check('after all refusals every list is still at its most', lists.every((l) => kept[l.id]?.arrayValue.values.length === l.most));

// ---- Leaving it as it was ----

if (before.status === 200) await call('PATCH', `${api}/board/home`, 'owner', { fields: JSON.parse(before.body).fields ?? {} });
else await remove('board/home', 'owner');
await remove(`admins/${me}`, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

// Tests firestore.rules for the sent notifications and our own phones, in Google's emulator. From the root of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/sent.mjs"
//
// It clears only what it writes, so it also runs next to other tests.

import { randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const host = process.env.FIRESTORE_EMULATOR_HOST, project = process.env.GCLOUD_PROJECT;
if (!host || !project?.startsWith('demo-')) throw new Error('Run it with the command at the top of this file.');
const root = `projects/${project}/databases/(default)/documents`, api = `http://${host}/v1/${root}`;

const value = (v) =>
  v === null ? { nullValue: null }
  : Buffer.isBuffer(v) ? { bytesValue: v.toString('base64') }
  : v instanceof Date ? { timestampValue: v.toISOString() }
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
const query = (collection, who) => call('POST', `${api}:runQuery`, who, { structuredQuery: { from: [{ collectionId: collection }] } });
const put = async (path, data) => {
  const r = await call('PATCH', `${api}/${path}`, 'owner', { fields: fields(data) });
  if (r.status !== 200) throw new Error(`Cannot prepare ${path}: ${r.body}`);
};

/** A write with the server's time in the field [stamp], the way the app and the page do it. */
const stamped = (path, stamp, who, { data = {}, exists, mask } = {}) => call('POST', `${api}:commit`, who, { writes: [{
  update: { name: `${root}/${path}`, fields: fields(data) },
  ...(mask && { updateMask: { fieldPaths: mask } }),
  ...(exists !== undefined && { currentDocument: { exists } }),
  ...(stamp && { updateTransforms: [{ fieldPath: stamp, setToServerValue: 'REQUEST_TIME' }] }),
}] });

let passed = 0;
const failures = [];
const check = (name, ok, note = '') => (ok ? passed++ : failures.push(`${name} ${note}`.trim()));
const allows = async (name, answer) => { const r = await answer; check(`allowed: ${name}`, r.status === 200, `(got ${r.status} ${r.body.slice(0, 300)})`); return r };
/** A refusal is always 403. [note]: words the refusal must not have, to tell a rule from a limit. */
const refuses = async (name, answer) => { const r = await answer; check(`refused: ${name}`, r.status === 403 && !/limit|maximum/i.test(r.body), `(got ${r.status} ${r.body.slice(0, 300)})`) };

const loaded = await call('PUT', `http://${host}/emulator/v1/projects/${project}:securityRules`, undefined, {
  rules: { files: [{ name: 'firestore.rules', content: readFileSync(fileURLToPath(new URL('../../firestore.rules', import.meta.url)), 'utf8') }] },
});
if (loaded.status !== 200) throw new Error(`The rules do not load: ${loaded.body}`);

const me = 'sent-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('sent-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
await put(`admins/${me}`, { name: 'x' });

const used = [];
const fresh = (collection) => (used.push(`${collection}/${randomBytes(16).toString('hex')}`), used.at(-1));

// ---- What was sent ----

const good = { title: 'A new reciter', text: 'Listen today.', to: 'all', by: me };
const send = (data, who) => stamped(fresh('sent'), 'at', who, { data, exists: false });

const one = fresh('sent');
await allows('an admin writes down what went to everyone', stamped(one, 'at', admin, { data: good, exists: false }));
await allows('what went to a phone', send({ ...good, to: 'phone' }, admin));
await allows('the longest title and text, in Urdu', send({ ...good, title: '\u06A9'.repeat(50), text: '\u06A9'.repeat(150) }, admin));
await allows('no text', send({ ...good, text: '' }, admin));
await allows('an admin whose email has capitals signs with small letters', send(good, signIn('Sent-Rules@Example.com')));
for (const [name, data] of Object.entries({
  'a title of 51': { ...good, title: 'x'.repeat(51) },
  'a text of 151': { ...good, text: 'x'.repeat(151) },
  'a title that is a number': { ...good, title: 1 },
  'to somebody else': { ...good, to: 'europe' },
  'in the name of another admin': { ...good, by: 'second@example.com' },
  'the email in capitals': { ...good, by: 'Sent-Rules@Example.com' },
  'another field': { ...good, token: 'x' },
  'no title': { text: '', to: 'all', by: me },
  'no text': { title: 'x', to: 'all', by: me },
  'no goal': { title: 'x', text: '', by: me },
  'no sender': { title: 'x', text: '', to: 'all' },
})) await refuses(name, send(data, admin));
await refuses('the time of the computer', create(fresh('sent'), { ...good, at: new Date() }));
await refuses('no time', create(fresh('sent'), good));
await refuses('an admin changes one', update(one, { ...good, title: 'Another' }, admin));
await refuses('an admin gives one a new time', stamped(one, 'at', admin, { data: good, exists: true }));
await refuses('a document below one', stamped(`${one}/more/x`, 'at', admin, { data: good, exists: false }));
await allows('an admin reads one', get(one, admin));
await allows('an admin queries them', query('sent', admin));

for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} writes one`, send(good, who));
  await refuses(`${name} reads one`, get(one, who));
  await refuses(`${name} lists them`, get('sent', who));
  await refuses(`${name} queries them`, query('sent', who));
  await refuses(`${name} deletes one`, remove(one, who));
}
await allows('an admin deletes one', remove(one, admin));

// ---- Our own phones ----

const token = (n) => 'x'.repeat(n), phone = { name: 'My Samsung', token: token(142) };
const mine = fresh('phones');
await allows('an admin adds a phone', create(mine, phone, admin));
await allows('it gets a new code', update(mine, { ...phone, token: token(163) }, admin));
await allows('the longest name', update(mine, { ...phone, name: '\u06A9'.repeat(40) }, admin));
for (const n of [100, 400]) await allows(`a code of ${n}`, update(mine, { ...phone, token: token(n) }, admin));
for (const [name, data] of Object.entries({
  'a code of 99': { ...phone, token: token(99) },
  'a code of 401': { ...phone, token: token(401) },
  'a code that is a list': { ...phone, token: [token(142)] },
  'a name of 41': { ...phone, name: 'x'.repeat(41) },
  'an empty name': { ...phone, name: '' },
  'a name of spaces': { ...phone, name: '   ' },
  'no name': { token: token(142) },
  'no code': { name: 'x' },
  'another field': { ...phone, by: me },
})) {
  await refuses(`a phone with ${name}`, create(fresh('phones'), data, admin));
  await refuses(`a change to ${name}`, update(mine, data, admin));
}
await refuses('an id with a dot', create('phones/a.b', phone, admin));
await refuses('an id of 65', create(`phones/${'a'.repeat(65)}`, phone, admin));
await refuses('a document below a phone', create(`${mine}/more/x`, phone, admin));
await allows('an admin reads one', get(mine, admin));
await allows('an admin queries them', query('phones', admin));

for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} adds a phone`, create(fresh('phones'), phone, who));
  await refuses(`${name} changes one`, update(mine, phone, who));
  await refuses(`${name} reads one`, get(mine, who));
  await refuses(`${name} lists them`, get('phones', who));
  await refuses(`${name} queries them`, query('phones', who));
  await refuses(`${name} deletes one`, remove(mine, who));
}
await allows('an admin removes a phone', remove(mine, admin));

// ---- Leaving it as it was ----

for (const path of [...used, `admins/${me}`]) await remove(path, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

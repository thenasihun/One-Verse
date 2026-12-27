// Tests firestore.rules for the deletion requests and the list of videos, in Google's emulator. From the root of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/lists.mjs"
//
// It clears only what it writes, so it also runs next to other tests. It puts board/videos back as it was.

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

const me = 'lists-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('lists-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
await put(`admins/${me}`, { name: 'x' });

// ---- Deletion requests ----

const code = () => randomBytes(16).toString('hex'), used = [];
const fresh = () => (used.push(`deletions/${code()}`), used.at(-1));
const now = new Date();

const one = fresh();
await allows('the app asks for a deletion, without a sign-in', stamped(one, 'at', undefined, { exists: false }));
const again = await stamped(one, 'at', undefined, { exists: false });
check('asked again: it says that it is there already, or refuses', [403, 409].includes(again.status), `(got ${again.status})`);
await refuses('asked again, over the old one', stamped(one, 'at', undefined));
for (const [name, path] of Object.entries({
  'a code of 31': `deletions/${code().slice(1)}`,
  'a code of 33': `deletions/${code()}a`,
  'a code in capitals': `deletions/${'AB'.repeat(16)}`,
  'a code with other letters': `deletions/${'g'.repeat(32)}`,
  'a code with a line break': `deletions/${code()}%0A`,
})) await refuses(name, stamped(decodeURIComponent(path), 'at', undefined, { exists: false }));
await refuses('a time from the phone', create(fresh(), { at: now }));
await refuses('a time as a number', create(fresh(), { at: Date.now() }));
await refuses('no time', create(fresh(), {}));
await refuses('another field', stamped(fresh(), 'at', undefined, { data: { note: 'x' }, exists: false }));
await refuses('a new one that is done already', stamped(fresh(), 'at', undefined, { data: { done: now }, exists: false }));
await refuses('a document below a request', stamped(`${one}/more/x`, 'at', undefined, { exists: false }));

for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} reads a request`, get(one, who));
  await refuses(`${name} lists the requests`, get('deletions', who));
  await refuses(`${name} queries the requests`, query('deletions', who));
  await refuses(`${name} marks one as done`, stamped(one, 'done', who, { exists: true, mask: [] }));
  await refuses(`${name} deletes one`, remove(one, who));
}
await allows('an admin reads one', get(one, admin));
await allows('an admin lists them', query('deletions', admin));
await refuses('an admin marks it with the time of the computer', call('PATCH', `${api}/${one}?updateMask.fieldPaths=done`, admin, { fields: fields({ done: now }) }));
await refuses('an admin changes when it was asked', stamped(one, 'at', admin, { exists: true, mask: [] }));
await refuses('an admin adds a field', stamped(one, 'done', admin, { data: { note: 'x' }, mask: ['note'] }));
await refuses('an admin marks one that is not there', stamped(fresh(), 'done', admin, { mask: [] }));
await allows('an admin marks it as done', stamped(one, 'done', admin, { exists: true, mask: [] }));
check('it still says when it was asked', /"at"/.test((await get(one, 'owner')).body));
await allows('an admin deletes it', remove(one, admin));

// ---- The list of videos ----

const before = await get('board/videos', 'owner');
const x = (n) => 'x'.repeat(n);
// Each video is checked by the page before it writes and by the app after it reads; the rules look at the list only, because
// one request may take 1000 steps there. So here each field is as large as the page lets it be.
const list = (n) => ({ items: Array.from({ length: n }, (_, i) => ({
  id: `${x(62)}${10 + i}`, name: 'ک'.repeat(40), url: `https://nasihun.com/${x(480)}`, seconds: 30, bytes: 8_000_000, on: true,
  picture: x(64), group: 'ک'.repeat(20), loops: true, fit: Object.fromEntries(['story', 'post', 'square', 'wide'].map((s) => [s, { place: 'middle', ink: 'light', shade: 0.46, head: 'light', foot: 'light' }])),
})) });

await remove('board/videos', 'owner');
for (const [name, who] of Object.entries(strangers)) await refuses(`${name} starts the list`, create('board/videos', list(1), who));
await allows('an admin starts it, with a full list', create('board/videos', list(100), admin));
await allows('the app reads it, without a sign-in', get('board/videos'));
await refuses('a list of 101', update('board/videos', list(101), admin));
for (const n of [0, 1, 99, 100]) await allows(`a list of ${n}`, update('board/videos', list(n), admin));
await refuses('no list', update('board/videos', {}, admin));
await refuses('a list that is a map', update('board/videos', { items: { 0: list(1).items[0] } }, admin));
await refuses('a list that is text', update('board/videos', { items: 'x' }, admin));
await refuses('another field next to the list', update('board/videos', { ...list(1), by: 'me' }, admin));
await refuses('an admin deletes the list', remove('board/videos', admin));
for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} changes the list`, update('board/videos', list(2), who));
  await refuses(`${name} deletes the list`, remove('board/videos', who));
}
check('after all refusals it is the full list', JSON.parse((await get('board/videos')).body).fields.items.arrayValue.values.length === 100);

// ---- Leaving it as it was ----

if (before.status === 200) await call('PATCH', `${api}/board/videos`, 'owner', { fields: JSON.parse(before.body).fields });
else await remove('board/videos', 'owner');
for (const path of [...used, `admins/${me}`]) await remove(path, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

// Tests firestore.rules for board/audio, the reciters hidden and the recordings chosen, in Google's emulator. From the root
// of the repository:
//
//   npx -y firebase-tools emulators:exec --project demo-oneverse --only firestore \
//     --config tool/rules_test/firebase.json "node tool/rules_test/audio.mjs"
//
// It clears only what it writes, so it also runs next to other tests. It puts board/audio back as it was.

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

const me = 'audio-rules@example.com', admin = signIn(me);
const strangers = {
  'nobody signed in': undefined,
  'someone who is not in admins': signIn('audio-reader@example.com'),
  'an admin email with a password': signIn(me, 'password'),
  'an admin email that is not verified': signIn(me, 'google.com', false),
};
await put(`admins/${me}`, { name: 'x' });

const before = await get('board/audio', 'owner');

// The page checks each entry and the app checks it again; the rules look at the lists, so here they are as long as the
// page lets them be.
const x = (n) => 'x'.repeat(n);
const audio = (hidden, recordings) => ({
  hidden: Array.from({ length: hidden }, (_, i) => `${x(61)}${100 + i}`),
  recordings: Array.from({ length: recordings }, (_, i) => ({ reciter: `${x(61)}${100 + (i % 100)}`, surah: 1 + (i % 114), use: 'replacement' })),
});

await remove('board/audio', 'owner');
const none = await get('board/audio');
check('the app looks before the panel wrote it: not there, not refused', none.status === 404, `(got ${none.status})`);
for (const [name, who] of Object.entries(strangers)) await refuses(`${name} writes it first`, create('board/audio', audio(1, 1), who));
await allows('an admin writes it first, with full lists', create('board/audio', audio(100, 500), admin));
await allows('the app reads it, without a sign-in', get('board/audio'));
for (const [h, r] of [[0, 0], [1, 0], [0, 1], [100, 500]]) await allows(`${h} hidden and ${r} recordings`, update('board/audio', audio(h, r), admin));
await refuses('101 hidden', update('board/audio', audio(101, 0), admin));
await refuses('501 recordings', update('board/audio', audio(0, 501), admin));
await refuses('no hidden', update('board/audio', { recordings: [] }, admin));
await refuses('no recordings', update('board/audio', { hidden: [] }, admin));
await refuses('hidden as a map', update('board/audio', { hidden: { 0: 'ov.tunaiji' }, recordings: [] }, admin));
await refuses('recordings as text', update('board/audio', { hidden: [], recordings: 'x' }, admin));
await refuses('another field next to them', update('board/audio', { hidden: [], recordings: [], by: me }, admin));
await refuses('an admin deletes it', remove('board/audio', admin));
await refuses('an admin writes another board', create('board/audios', audio(0, 0), admin));
for (const [name, who] of Object.entries(strangers)) {
  await refuses(`${name} changes it`, update('board/audio', audio(0, 0), who));
  await refuses(`${name} deletes it`, remove('board/audio', who));
}
check('after all refusals it is the full lists', JSON.parse((await get('board/audio')).body).fields.hidden.arrayValue.values.length === 100);

// What the page writes is what the app reads, odd entries left out.
await allows('an admin writes what the page writes', update('board/audio', {
  hidden: ['ov.tunaiji', 'Not An Id'],
  recordings: [
    { reciter: 'ar.abdurrahmaansudais', surah: 3, use: 'replacement' },
    { reciter: 'ar.shaatree', surah: 10, use: 'quran.com' },
    { reciter: 'ar.shaatree', surah: 115, use: 'qul' },
    { reciter: 'ar.alafasy', surah: 1, use: 'loud' },
  ],
}, admin));
const read = spawnSync('dart', [file('read_audio.dart')], { input: (await get('board/audio')).body, encoding: 'utf8' });
const got = read.status === 0 ? read.stdout.trim() : `dart: ${read.error ?? read.stderr}`;
const want = JSON.stringify({ hidden: ['ov.tunaiji'], recordings: { 'ar.abdurrahmaansudais': { 3: 'replacement' }, 'ar.shaatree': { 10: 'quran.com' } } });
check('the app understands it', got === want, `\n  got  ${got}\n  want ${want}`);

// ---- Leaving it as it was ----

if (before.status === 200) await call('PATCH', `${api}/board/audio`, 'owner', { fields: JSON.parse(before.body).fields });
else await remove('board/audio', 'owner');
await remove('board/audios', 'owner');
await remove(`admins/${me}`, 'owner');

console.log(`\n${passed} passed, ${failures.length} failed`);
for (const f of failures) console.log(`FAILED ${f}`);
process.exitCode = failures.length ? 1 : 0;

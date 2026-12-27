// "Delete my data" in the app adds a document here, named after Google's random code for that install (lib/data/deletion.dart).
// This page asks Google to delete what it has under the code, with the signed-in person's own permission, and marks it done.

import {$, WHY, ask, connectGoogle, connected, fire, google, is, run, say} from '../common.js';

const ADMIN = 'https://analyticsadmin.googleapis.com/', EDIT = 'analytics.edit', APP = 'com.nasihun.oneverse';
const PROPERTY = 'ga property'; // in localStorage, together with the Analytics page: 'properties/123'
const DAY = 864e5, WE = 7 * DAY, GOOGLE = 63 * DAY, MOST = 1000;

// The same as WHY has, with the button this page has for it.
Object.assign(WHY, {
  'deletion/sign-in': 'Google wants to know again that it is you. Press the button again.',
  'deletion/scope': 'The permission was not given. Press the button again, and leave its box ticked.',
  'deletion/denied': 'Google refused it. This account needs the Editor role in Google Analytics to delete there.',
  'deletion/off': 'Nothing was deleted: this Google service is not switched on yet. What to do is below.',
  'deletion/none': 'Nothing was deleted: this account sees no Google Analytics property with the app One Verse in it. Is it the right account?',
  'deletion/two': 'Nothing was deleted: more than one Google Analytics property has the app One Verse in it. Delete it by hand, as described at the end of this page.',
});

export const html = `<div class="ph"><div><h1 tabindex="-1">Deletion requests</h1><p id="de-state" hidden><span class="pill"></span><span></span></p></div>
<div class="pa"><button type="button" class="btn line" id="de-all" hidden>Delete all waiting</button></div></div>
<div class="told"><p class="say" role="status"></p><button type="button" class="btn line sm" data-reload hidden></button></div>
<p class="hint" id="de-off" hidden><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span>Open <a id="de-enable" target="_blank" rel="noopener">Google Analytics Admin API</a> in Google Cloud, press Enable, wait a minute, then try again. Or delete it by hand, as described at the end of this page.</span></p>
<div id="de-body" hidden>
<p class="hint" id="de-hint"><svg class="i s18" aria-hidden="true"><use href="#i-info"/></svg><span>“Delete at Google” asks Google to delete all it has under the code, then marks it as done here. The first time, Google asks for your permission.</span></p>
<h2 id="de-w" tabindex="-1">Waiting</h2>
<table id="de-waiting" aria-labelledby="de-w"><thead><tr><th>Code</th><th>Asked</th><th>Tell Google by</th><th><span class="de-sr">What to do</span></th></tr></thead></table>
<p class="de-none" id="de-nothing">Nobody is waiting. When someone taps “Delete my data” in the app, it comes here by itself.</p>
<div id="de-past"><h2 id="de-d" tabindex="-1">Done</h2>
<table id="de-done" aria-labelledby="de-d"><thead><tr><th>Code</th><th>Asked</th><th>Google finishes by</th><th><span class="de-sr">State</span></th></tr></thead></table>
<button type="button" class="lnk" id="de-clear" hidden><svg class="i s16" aria-hidden="true"><use href="#i-bin"/></svg>Remove the finished ones</button></div>
<p class="de-none" id="de-more" hidden>Only the oldest ${MOST.toLocaleString('en')} are shown. The next ones come when finished ones are removed.</p>
<details id="de-hand"><summary>Delete by hand in Google Analytics instead</summary>
<ol><li>Copy the code: the button next to it.</li><li>In Google Analytics open Explore, then User explorer. Choose the code in the list.</li><li>Press the bin at the top right, then Delete.</li><li>Come back here and press “Mark as done”.</li></ol>
<p>Is the code not in the list? In Google Analytics choose Admin, Reporting identity, By device only. Then look again.</p>
<a class="btn line sm" href="https://analytics.google.com/analytics/web/" target="_blank" rel="noopener"><svg class="i s16" aria-hidden="true"><use href="#i-out"/></svg>Open Google Analytics</a></details>
</div>`;

let list = [], property = ''; // [{code, at, done}], and the property that has the app, once it was found
const notes = new Map(), told = new Set(); // what Google said about a code, and the codes it was asked to delete

const day = ms => new Date(ms).toLocaleDateString('en-GB', {day: 'numeric', month: 'short', year: 'numeric'});
const waiting = () => list.filter(r => !r.done);
const finished = () => list.filter(r => r.done && r.done + GOOGLE < Date.now());
const request = code => fire.fs.doc(fire.db, 'deletions', code);

// ---- The list ----

async function load() {
  const {fs, db} = fire;
  const found = await fs.getDocs(fs.query(fs.collection(db, 'deletions'), fs.orderBy('at'), fs.limit(MOST)));
  list = found.docs.map(d => ({code: d.id, at: d.data().at.toMillis(), done: d.data().done?.toMillis() ?? 0}));
}

function button(label, kind, click, code) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = 'btn sm ' + kind;
  b.textContent = label;
  b.onclick = click;
  b.setAttribute('aria-describedby', 'de-' + code);
  return b;
}

function row({code, at, done}) {
  const body = document.createElement('tbody'), tr = body.insertRow(), cell = (label, ...inside) => {
    const td = tr.insertCell();
    td.dataset.l = label;
    td.append(...inside);
    return td;
  };
  const name = document.createElement('code'), copy = button('', 'de-copy', () => copyCode(code), code);
  name.id = 'de-' + code;
  name.textContent = code;
  copy.ariaLabel = copy.title = 'Copy code';
  copy.innerHTML = '<svg class="i s18" aria-hidden="true"><use href="#i-copy"/></svg>';
  cell('Code', name, ...done ? [] : [copy]).className = 'de-code';
  cell('Asked', day(at));
  if (done) {
    cell('Google finishes by', day(done + GOOGLE));
    const ok = document.createElement('span');
    ok.className = 'de-ok';
    ok.innerHTML = '<svg class="i s18" aria-hidden="true"><use href="#i-check"/></svg><span></span>';
    ok.lastChild.textContent = done + GOOGLE < Date.now() ? 'Finished' : 'Google told ' + day(done);
    cell('', ok).className = 'de-do';
    return body;
  }
  const by = cell('Tell Google by', day(at + WE));
  if (at + WE < Date.now()) {
    const late = document.createElement('span');
    late.className = 'pill late';
    late.textContent = 'Overdue';
    by.prepend(late, ' ');
  }
  cell('', button('Mark as done', 'line', () => byHand(code), code), button('Delete at Google', 'gold2', () => atGoogle([code]), code)).className = 'de-do';
  if (notes.has(code)) {
    const note = body.insertRow().insertCell();
    note.colSpan = 4;
    note.className = 'de-note';
    note.textContent = notes.get(code);
  }
  return body;
}

function draw() {
  if (!$('de-body')) return; // signed out meanwhile
  const wait = waiting(), done = list.filter(r => r.done).sort((a, b) => b.done - a.done), late = wait.filter(r => r.at + WE < Date.now()).length;
  for (const [id, rows] of [['de-waiting', wait], ['de-done', done]]) {
    for (const old of [...$(id).tBodies]) old.remove();
    $(id).append(...rows.map(row));
    $(id).hidden = !rows.length;
  }
  $('de-nothing').hidden = wait.length > 0;
  $('de-hint').hidden = !wait.length;
  $('de-past').hidden = !done.length;
  $('de-all').hidden = wait.length < 2;
  $('de-clear').hidden = !finished().length;
  $('de-more').hidden = list.length < MOST;
  const [pill, about] = $('de-state').children;
  $('de-state').hidden = false;
  pill.className = 'pill ' + (wait.length ? 'wait' : 'ok');
  pill.textContent = wait.length ? `${wait.length} waiting` : 'Nothing waiting';
  about.textContent = (late ? `${late === 1 ? 'One is' : late + ' are'} overdue. ` : '') + 'The app promises that we ask Google within 7 days';
}

// The button that was pressed is gone with its line: on to the next one.
const goOn = () => ($('de-waiting').querySelector('.gold2') ?? $('de-w')).focus();

// ---- Google Analytics ----

const own = e => e.code?.startsWith('google/') && WHY['deletion/' + e.code.slice(7)] ? Object.assign(new Error(e.message), {code: 'deletion/' + e.code.slice(7)}) : e;
const stop = code => { throw Object.assign(new Error(code), {code}) };

async function every(path, name) {
  const all = [];
  for (let next = ''; next !== undefined;) {
    const page = await google(EDIT, `${ADMIN}v1beta/${path}?pageSize=200${next && '&pageToken=' + encodeURIComponent(next)}`);
    all.push(...page[name] ?? []);
    next = page.nextPageToken || undefined;
  }
  return all;
}

// Whether our app sends to this property. The same package can be in another Firebase project: the number of ours is in the
// app's id there, as in 1:<number>:android:….
const hasApp = async name => {
  const number = fire.auth.app.options.messagingSenderId;
  try {
    return (await every(name + '/dataStreams', 'dataStreams')).some(({androidAppStreamData: a}) => a?.packageName === APP && (!number || a.firebaseAppId?.split(':')[1] === number));
  } catch (e) {
    if (['google/denied', 'google/NOT_FOUND', 'google/INVALID_ARGUMENT'].includes(e.code)) return false; // not ours to see
    throw e;
  }
};

// Looked at once more in each visit, whoever wrote it down: a deletion must never go to another property.
async function findProperty() {
  const kept = localStorage.getItem(PROPERTY) ?? '';
  if (/^properties\/\d+$/.test(kept) && await hasApp(kept)) return kept;
  const names = (await every('accountSummaries', 'accountSummaries')).flatMap(a => a.propertySummaries ?? []).map(p => p.property);
  const has = await Promise.all(names.map(hasApp)), ours = names.filter((_, i) => has[i]);
  if (ours.length !== 1) stop(ours.length ? 'deletion/two' : 'deletion/none');
  localStorage.setItem(PROPERTY, ours[0]);
  return ours[0];
}

// In one step with a look at what is there: another window may have been faster.
async function markDone(code) {
  const {fs, db} = fire;
  const at = await fs.runTransaction(db, async t => {
    const now = (await t.get(request(code))).data();
    if (now && !now.done) t.update(request(code), {done: fs.serverTimestamp()});
    return now && (now.done?.toMillis() ?? Date.now());
  });
  notes.delete(code);
  if (at) list.find(r => r.code === code).done = at;
  else list = list.filter(r => r.code !== code);
}

async function atGoogle(codes) {
  if (is.busy) return;
  let asked = 0, unknown = 0, off = false;
  const ok = await run('Asking Google…', '', async () => {
    try {
      if (!connected(EDIT)) await connectGoogle(EDIT);
      property ||= await findProperty();
      for (const code of codes) {
        // Asked before, but it could not be marked as done.
        if (!told.has(code)) {
          try {
            await google(EDIT, `${ADMIN}v1alpha/${property}:submitUserDeletion`, {appInstanceId: code});
            told.add(code);
          } catch (e) {
            if (!['google/NOT_FOUND', 'google/INVALID_ARGUMENT'].includes(e.code)) throw e;
            notes.set(code, `Google does not know this code (it says: ${e.message.replace(/\.$/, '')}). Most often there is nothing under it, or it is gone already. Look for it by hand. If it is not there either, press “Mark as done”.`);
            unknown++;
            continue;
          }
        }
        await markDone(code);
        asked++;
      }
    } catch (e) {
      off = e.code === 'google/off';
      throw own(e);
    }
  });
  if (!$('de-body')) return;
  $('de-off').hidden = !off;
  if (off) $('de-hand').open = true;
  draw();
  if (ok) say([asked && `Google was asked${codes.length > 1 ? ` for ${asked}` : ''}. It finishes by ${day(Date.now() + GOOGLE)}.`,
    unknown && (codes.length > 1 ? `${unknown} not known to Google: see the list.` : 'Google does not know this code: see its line.')].filter(Boolean).join(' '), unknown ? 'bad' : 'good');
  goOn();
}

// ---- By hand ----

async function byHand(code) {
  if (is.busy || !await ask('Mark it as done?', 'Only after you deleted this code in Google Analytics yourself. It cannot go back to waiting.', 'Mark as done')) return;
  await run('Saving…', 'Marked as done.', () => markDone(code));
  draw();
  goOn();
}

async function copyCode(code) {
  try {
    await navigator.clipboard.writeText(code);
    say('The code is copied.', 'good');
  } catch {
    getSelection().selectAllChildren($('de-' + code));
    say('The browser did not allow it. The code is selected: copy it with the keys.', 'bad');
  }
}

async function clear() {
  const old = finished(), {fs, db} = fire;
  if (is.busy || !await ask('Remove the finished ones?', `${old.length === 1 ? 'One request' : old.length + ' requests'} that Google has finished by now. Their codes are no longer needed, and go away for good.`, 'Remove')) return;
  const ok = await run('Removing…', 'Removed.', async () => {
    for (let i = 0; i < old.length; i += 400) {
      const batch = fs.writeBatch(db), some = old.slice(i, i + 400);
      for (const r of some) batch.delete(request(r.code));
      await batch.commit();
      list = list.filter(r => !some.includes(r));
    }
  });
  draw();
  if (ok) (list.some(r => r.done) ? $('de-d') : $('de-w')).focus();
}

export function start() {
  list = [];
  property = '';
  notes.clear();
  told.clear();
  $('de-enable').href = `https://console.cloud.google.com/apis/library/analyticsadmin.googleapis.com?project=${fire.project}`;
  $('de-clear').onclick = clear;
  $('de-all').onclick = async () => {
    const codes = waiting().map(r => r.code);
    if (!is.busy && await ask(`Delete all ${codes.length} at Google?`, 'Google deletes all it has under these codes. This cannot be taken back.', 'Delete all')) atGoogle(codes);
  };
}

export async function open() {
  while (is.busy) await new Promise(done => setTimeout(done, 100)); // something from the page before
  if (!$('de-body') || $('deletion').hidden) return;
  if (await run('Loading…', '', load, {retry: true}) && $('de-body')) $('de-body').hidden = false, draw();
}

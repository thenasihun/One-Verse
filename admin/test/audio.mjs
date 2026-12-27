// Audio: the reciters the app offers and the recording each surah plays. How to run it: admin/README.md.
import {spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {Tab, check, drop, put, raw, root, send, sleep, step, stored, test} from './chrome.mjs';

const ME = 'audio@example.com', SUDAIS = 'ar.abdurrahmaansudais', SHAATREE = 'ar.shaatree';
const reciters = JSON.parse(readFileSync(new URL('admin/public/gen/audio.json', root), 'utf8'));

// What the app makes of the document, with its own code.
const inTheApp = doc => {
  const r = spawnSync('dart', [fileURLToPath(new URL('tool/rules_test/read_audio.dart', root))], {input: JSON.stringify(doc), encoding: 'utf8'});
  return r.status === 0 ? JSON.parse(r.stdout) : `dart: ${r.error ?? r.stderr}`;
};

test(async () => {
  await drop('board/audio');
  await put('admins/' + ME, {name: 'Test'});
  const ready = `shown('#au-body') && !$('#app').classList.contains('busy')`;
  const enter = async t => { await t.until(`shown('[data-sign-in]')`); await t.signIn(ME); await t.until(ready) };
  const again = async (t = a) => { await t.go('/audio'); await t.until(ready) };
  const a = await Tab.open('/audio');
  await enter(a);

  const row = id => `#au-list [data-id="${id}"]`;
  const names = (t = a) => t.run(`return [...document.querySelectorAll('#au-list .au-r')].map(e => e.querySelector('b').textContent + (e.classList.contains('off') ? ' (hidden)' : ''))`);
  const surahs = id => a.run(`return [...document.querySelectorAll('${row(id)} .au-row')].map(e => [...e.firstChild.children].filter(c => !c.hidden).map(c => c.textContent).join(' | '))`);
  const options = (id, n) => a.run(`return [...document.querySelectorAll('${row(id)} select[data-surah="${n}"] option')].map(o => o.textContent)`);
  const choose = (id, n, use, t = a) => t.run(`const s = $('${row(id)} select[data-surah="${n}"]'); if (!shown('${row(id)} select[data-surah="${n}"]')) throw new Error('not on the screen');
    s.focus(); s.value = '${use}'; if (s.value !== '${use}') throw new Error('not offered'); s.dispatchEvent(new Event('change', {bubbles: true}))`);
  const flip = (id, t = a) => t.run(`const b = $('${row(id)} .sw'); b.focus(); b.click()`);
  const focus = () => a.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.tagName`);
  const chip = c => a.click(`#au-chips [data-chip=${c}]`);
  const state = (t = a) => t.text('#au-state');
  const fits = async what => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await a.size(width, 900);
      check(`${what} fits in ${width} px`, await a.run(`return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll('#audio *, nav *')].every(e => !e.getClientRects().length || e.getBoundingClientRect().right <= ${width} + 0.5)`));
      if (width !== 768) await a.shot(`${width}-audio-${what}`);
    }
    await a.size(1440, 900);
  };

  step('As built');
  check('state', await state(), '53 of 53 shownAs built in the app');
  check('the chips', await a.text('#au-chips'), 'All53With another recording7Hidden0');
  check('all reciters, in the app’s order', (await names()).length, reciters.length);
  await a.click('#au-publish');
  await a.says(/^Nothing has changed/);
  await chip('more');
  check('those with another recording', await names(), ['Abdur-Rahman As-Sudais', 'Yasser Al-Dosari', 'Idrees Abkar', 'Abdul Basit', 'Abu Bakr Ash-Shaatree', 'Hani Ar-Rifai', 'Khalifa Al-Tunaiji']);
  check('each surah: what is built in, and how well it fits', await surahs(SUDAIS), [
    '3 · Aal-i-Imraan | Built in: Quran.com, with QUL’s timings · word sync | Ayah ends in a pause: 98.5% with QUL’s timings, 85.9% with Quran.com’s',
    '4 · An-Nisaa | Built in: mp3quran.net · ayah sync | Quran.com’s timings do not fit its file, and QUL has none that do',
    '5 · Al-Maaida | Built in: Quran.com, with QUL’s timings · word sync | Ayah ends in a pause: 98.3% with QUL’s timings, 71.4% with Quran.com’s',
    '28 · Al-Qasas | Built in: Quran.com, with QUL’s timings · word sync | Ayah ends in a pause: 97.7% with QUL’s timings, 82.8% with Quran.com’s',
    '29 · Al-Ankaboot | Built in: mp3quran.net · ayah sync | Quran.com’s timings do not fit its file, and QUL has none that do',
  ]);
  check('our timings are offered only where our site has them', [await options(SUDAIS, 3), await options(SUDAIS, 4)], [
    ['As built in', 'Quran.com, with its own timings · word sync', 'mp3quran.net · ayah sync'],
    ['As built in', 'Quran.com, with its own timings · word sync'],
  ]);
  check('ayah files, and a reciter who is not on Quran.com', [await options('ar.abdulbasitmurattal', 2), await surahs('ov.idreesabkar'), await options('ov.idreesabkar', 63)], [
    ['As built in', 'Quran.com, with its own timings · word sync', 'Ayah by ayah · ayah sync'],
    ['63 · Al-Munaafiqoon | Built in: QuranicAudio, with our timings · ayah sync', '65 · At-Talaaq | Built in: QuranicAudio, with our timings · ayah sync'],
    ['As built in', 'mp3quran.net · ayah sync'],
  ]);
  await fits('as-built');
  a.quiet('Up to here');

  step('Choices');
  await choose(SUDAIS, 3, 'replacement');
  check('the cursor stays, and it is said', [await focus(), await a.text('#au-live')], ['Recording of Aal-i-Imraan, Abdur-Rahman As-Sudais', 'Aal-i-Imraan, Abdur-Rahman As-Sudais: mp3quran.net · ayah sync.']);
  await choose(SUDAIS, 4, 'quran.com');
  await choose(SHAATREE, 10, 'quran.com');
  await choose(SHAATREE, 17, 'replacement');
  await choose(SHAATREE, 17, 'default');
  check('a choice stands out; one set back does not', await a.run(`return [...document.querySelectorAll('.au-row.picked select')].map(s => s.closest('li').dataset.id + ' ' + s.dataset.surah)`), [`${SUDAIS} 3`, `${SUDAIS} 4`, `${SHAATREE} 10`]);
  check('how many under the name', await a.text(`${row(SUDAIS)} small`), '5 surahs with another recording, 2 chosen here');
  await chip('all');
  await flip('ar.alafasy');
  check('the switch keeps the cursor', [await focus(), await a.text('#au-live')], ['Show Mishary Alafasy in the app', 'Mishary Alafasy is hidden. Nothing is public until you publish.']);
  await flip('ov.islamsobhi');
  check('hidden ones', [await a.text(`${row('ar.alafasy')} small`), await a.run(`return $('${row('ar.alafasy')} .sw').getAttribute('aria-checked')`)], ['Not offered in the app', 'false']);
  check('the hint names who recites instead', await a.text('#au-hint'), /^A hidden reciter is not offered anywhere in the app\. Someone who chose one hears Maher Al-Muaiqly instead/);
  check('nothing is public yet', [await state(), await stored('board/audio')], ['51 of 53 shown, 3 recordings chosenChanged here, not published yet', null]);
  await chip('hidden');
  check('the hidden ones', [await names(), await a.text('#au-chips')], [['Mishary Alafasy (hidden)', 'Islam Sobhi (hidden)'], 'All53With another recording7Hidden2']);
  await fits('hidden');
  await chip('all');
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/audio"]');
  check('looking at another page keeps it', await state(), /Changed here/);
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving now asks first', a.dialogs.splice(0), ['beforeunload']);
  await a.click('#au-publish');
  await a.says(/^Published\. Phones take it the next time the app looks for news/);
  const want = {hidden: ['ar.alafasy', 'ov.islamsobhi'], recordings: [
    {reciter: SUDAIS, surah: 3, use: 'replacement'}, {reciter: SUDAIS, surah: 4, use: 'quran.com'}, {reciter: SHAATREE, surah: 10, use: 'quran.com'}]};
  check('written in the app’s order', await stored('board/audio'), want);
  const doc = await raw('board/audio');
  check('the app reads it as meant', inTheApp(doc), {hidden: ['ar.alafasy', 'ov.islamsobhi'], recordings: {[SUDAIS]: {3: 'replacement', 4: 'quran.com'}, [SHAATREE]: {10: 'quran.com'}}});
  check('state', await state(), '51 of 53 shown, 3 recordings chosenIn the app');
  await again();
  check('opened again: all there', [await state(), await a.run(`return $('${row(SUDAIS)} select[data-surah="3"]').value`)], ['51 of 53 shown, 3 recordings chosenIn the app', 'replacement']);
  a.quiet('All of this');

  step('Never all of them, and odd data');
  await put('board/audio', {hidden: reciters.slice(1).map(r => r.id), recordings: []});
  await again();
  check('one is left', await state(), '1 of 53 shownIn the app');
  await flip(reciters[0].id);
  await a.says(/^One reciter at least stays in the app/);
  check('it stays on', await a.run(`return $('${row(reciters[0].id)} .sw').getAttribute('aria-checked')`), 'true');
  await put('board/audio', {hidden: reciters.map(r => r.id), recordings: []});
  await again();
  check('all of them hidden is none hidden, as in the app', await state(), '53 of 53 shownAs built in the app');
  await put('board/audio', {hidden: ['ar.nobody', 'ov.tunaiji', 'ov.tunaiji'], recordings: [
    {reciter: SUDAIS, surah: 4, use: 'qul'}, // our site has no such file
    {reciter: SUDAIS, surah: 3, use: 'qul'}, // as built in
    {reciter: 'ar.alafasy', surah: 1, use: 'replacement'}, // nothing replaces it
    {reciter: SHAATREE, surah: 17, use: 'replacement'},
    {reciter: SHAATREE, surah: 17, use: 'quran.com'}, // the first one counts
    {reciter: SHAATREE, surah: 18, use: 'quran.com'},
    {reciter: SHAATREE, use: 'quran.com'},
  ]});
  await again();
  check('only what can be is shown', [await state(), await a.run(`return [...document.querySelectorAll('.au-row.picked select')].map(s => s.closest('li').dataset.id + ' ' + s.dataset.surah + ' ' + s.value)`)],
    ['52 of 53 shown, 1 recording chosenIn the app', [`${SHAATREE} 17 replacement`]]);
  await a.click('#au-publish');
  await a.says(/^Nothing has changed/);
  await flip('ov.tunaiji');
  await a.click('#au-publish');
  await a.says(/^Published/);
  check('and that is what is written', await stored('board/audio'), {hidden: [], recordings: [{reciter: SHAATREE, surah: 17, use: 'replacement'}]});
  a.quiet('All of this');

  step('Two windows');
  const b = await Tab.open('/audio');
  await b.until(ready);
  await choose(SHAATREE, 59, 'replacement', b);
  await b.click('#au-publish');
  await b.says(/^Published/);
  await choose(SUDAIS, 5, 'quran.com');
  await a.click('#au-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', (await stored('board/audio')).recordings.map(r => r.surah), [17, 59]);
  await a.click('#audio [data-reload]');
  await a.until(`${ready} && $('#au-state').textContent.startsWith('53 of 53 shown, 2 recordings')`, 'the latest is here');
  await send('Target.closeTarget', {targetId: b.target});

  step('When it does not work, and the keyboard');
  await choose(SUDAIS, 5, 'quran.com');
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#au-publish');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await drop('admins/' + ME);
  await a.click('#au-publish');
  await a.says(/^Not allowed/);
  await put('admins/' + ME, {name: 'Test'});
  check('what was changed is still here, nothing was written', [await state(), (await stored('board/audio')).recordings.length], ['53 of 53 shown, 3 recordings chosenChanged here, not published yet', 2]);
  await a.click('#au-publish');
  await a.says(/^Published/);
  a.noise = a.noise.filter(n => !/ERR_BLOCKED_BY_CLIENT|8185|RPC_ERROR/.test(n)); // Chrome's and Firestore's own lines about the blocked requests
  await chip('more');
  await a.run(`$('#audio h1').focus()`);
  const order = [];
  for (let i = 0; i < 8; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.id || e.tagName) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order, ['au-publish', 'BUTTON', 'BUTTON', 'BUTTON', 'Show Abdur-Rahman As-Sudais in the app',
    'Recording of Aal-i-Imraan, Abdur-Rahman As-Sudais', 'Recording of An-Nisaa, Abdur-Rahman As-Sudais', 'Recording of Al-Maaida, Abdur-Rahman As-Sudais']);
  check('everything that can be used has a name', await a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  a.quiet('All of this');
  await drop('board/audio');
  await drop('admins/' + ME);
});

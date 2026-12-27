// Reciters, translations and tafseer: what the app offers, and the recording each surah plays. How to run it: admin/README.md.
import {spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {Tab, check, drop, put, raw, root, send, sleep, step, stored, test} from './chrome.mjs';

const ME = 'catalog@example.com', SUDAIS = 'ar.abdurrahmaansudais', SHAATREE = 'ar.shaatree';
const {reciters, voices, tafsir: books} = JSON.parse(readFileSync(new URL('admin/public/gen/catalog.json', root), 'utf8'));

// Some of alquran.cloud's translations, as it lists them, and one id the app would not take.
const EDITIONS = [
  ['en.sahih', 'en', 'Saheeh International', 'Saheeh International'], ['en.asad', 'en', 'Asad', 'Muhammad Asad'],
  ['en.pickthall', 'en', 'Pickthall', 'Mohammed Marmaduke William Pickthall'], ['en.maududi', 'en', 'Maududi', 'Abul Ala Maududi'],
  ['ur.jalandhry', 'ur', 'جالندہری', 'Fateh Muhammad Jalandhry', 'rtl'], ['ur.maududi', 'ur', 'ابوالاعلی مودودی', 'Abul A\'ala Maududi', 'rtl'],
  ['ur.junagarhi', 'ur', 'محمد جوناگڑھی', 'Muhammad Junagarhi', 'rtl'], ['fr.hamidullah', 'fr', 'Hamidullah', 'Muhammad Hamidullah'],
  ['ru.kuliev', 'ru', 'Кулиев', 'Elmir Kuliev'], ['fa.fooladvand', 'fa', 'فولادوند', 'Mohammad Mahdi Fooladvand', 'rtl'],
  ['zh.jian', 'zh', '马坚', 'Ma Jian'], ['uz.sodik', 'uz', 'Мухаммад Содик', 'Muhammad Sodik Muhammad Yusuf'],
  ['tr.vakfi', 'tr', 'Diyanet Vakfı', 'Diyanet Vakfi'], ['bn.bengali', 'bn', 'মুহিউদ্দীন খান', 'Muhiuddin Khan'],
  ['de.bubenheim', 'de', 'Bubenheim & Elyas', 'A. S. F. Bubenheim and N. Elyas'], ['Not An Id', 'en', 'Odd', 'Odd'],
].map(([identifier, language, name, englishName, direction = 'ltr']) => ({identifier, language, name, englishName, format: 'text', type: 'translation', direction}));
const TEXTS = EDITIONS.length - 1;

// What the app makes of the document, with its own code.
const inTheApp = doc => {
  const r = spawnSync('dart', [fileURLToPath(new URL('tool/rules_test/read_catalog.dart', root))], {input: JSON.stringify(doc), encoding: 'utf8'});
  return r.status === 0 ? JSON.parse(r.stdout) : `dart: ${r.error ?? r.stderr}`;
};

// board/live's stamp of board/catalog: the app reads board/catalog again only when it changed.
const stampNow = async () => (await stored('board/live'))?.stamps?.catalog;
// board/live with a notice, the update on and the stamp of Home suggestions, which publishing here leaves as they are.
const LIVE = {every: 60, importantBelow: '2.4.0', notice: {id: 'n1', on: true, en: {title: 'Eid', subtitle: '', button: ''}, ur: {}, picture: '', opens: {kind: 'none'},
  from: Date.UTC(2026, 11, 25), until: Date.UTC(2026, 11, 31), below: '', closable: true}, stamps: {home: 5}};

test(async () => {
  await drop('board/catalog');
  await put('board/live', LIVE);
  await put('admins/' + ME, {name: 'Test'});
  // alquran.cloud's list, played by the test. `down`: it does not answer.
  let down = false;
  const cloud = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: 'https://api.alquran.cloud/*'}]});
    t.onRequest = ({requestId, request}) => t.send('Fetch.fulfillRequest', {requestId, responseCode: down ? 503 : request.url.includes('type=translation') ? 200 : 404,
      responseHeaders: [{name: 'Access-Control-Allow-Origin', value: '*'}, {name: 'Content-Type', value: 'application/json'}],
      body: Buffer.from(JSON.stringify(down ? {code: 503} : {code: 200, status: 'OK', data: EDITIONS})).toString('base64')});
  };
  const ready = `shown('#ca-body') && !$('#app').classList.contains('busy')`;
  const enter = async t => { await cloud(t); await t.until(`shown('[data-sign-in]')`); await t.signIn(ME); await t.until(ready) };
  const again = async (t = a) => { await t.go('/catalog'); await t.until(ready) };
  const a = await Tab.open('/catalog');
  await enter(a);

  const row = (id, kind = 'reciters') => `#ca-list [data-kind=${kind}][data-id="${id}"]`;
  const names = (t = a) => t.run(`return [...document.querySelectorAll('#ca-list .ca-r')].map(e => e.querySelector('b').textContent + (e.classList.contains('off') ? ' (hidden)' : ''))`);
  const heads = () => a.run(`return [...document.querySelectorAll('#ca-list h2, #ca-list h3')].map(e => e.tagName + ' ' + e.textContent)`);
  const about = (id, kind) => a.text(`${row(id, kind)} small`);
  const surahs = id => a.run(`return [...document.querySelectorAll('${row(id)} .ca-row')].map(e => [...e.firstChild.children].filter(c => !c.hidden).map(c => c.textContent).join(' | '))`);
  const options = (id, n) => a.run(`return [...document.querySelectorAll('${row(id)} select[data-surah="${n}"] option')].map(o => o.textContent)`);
  const choose = (id, n, use, t = a) => t.run(`const s = $('${row(id)} select[data-surah="${n}"]'); if (!shown('${row(id)} select[data-surah="${n}"]')) throw new Error('not on the screen');
    s.focus(); s.value = '${use}'; if (s.value !== '${use}') throw new Error('not offered'); s.dispatchEvent(new Event('change', {bubbles: true}))`);
  const flip = (id, kind = 'reciters', t = a) => t.run(`const b = $('${row(id, kind)} .sw'); if (!shown('${row(id, kind)} .sw')) throw new Error('not on the screen'); b.focus(); b.click()`);
  const on = (id, kind) => a.run(`return $('${row(id, kind)} .sw').getAttribute('aria-checked')`);
  const focus = () => a.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.tagName`);
  const chip = c => a.click(`#ca-chips [data-chip=${c}]`);
  const tab = (name, t = a) => t.click(`#ca-tabs [data-tab=${name}]`);
  const search = q => a.run(`const e = $('#ca-find'); e.focus(); e.value = ${JSON.stringify(q)}; e.dispatchEvent(new Event('input', {bubbles: true}))`);
  const language = l => a.run(`const e = $('#ca-lang'); if (!shown('#ca-lang')) throw new Error('not on the screen'); e.value = '${l}'; if (e.value !== '${l}') throw new Error('no such language'); e.dispatchEvent(new Event('change', {bubbles: true}))`);
  const state = (t = a) => t.text('#ca-state');
  const fits = async what => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await a.size(width, 900);
      check(`${what} fits in ${width} px`, await a.run(`return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll('#catalog *')].every(e => !e.getClientRects().length || e.getBoundingClientRect().right <= ${width} + 0.5)`));
      if (width !== 768) await a.shot(`${width}-catalog-${what}`);
    }
    await a.size(1440, 900);
  };

  step('Reciters, as built');
  check('state', await state(), 'Nothing hiddenAs built in the app');
  check('the tabs, reciters first', await a.run(`return [...document.querySelectorAll('#ca-tabs button')].map(b => b.textContent + ' ' + b.ariaPressed)`), ['Reciters true', 'Translations false', 'Tafseer false']);
  check('no language here', await a.shown('#ca-lang'), false);
  check('the chips', await a.text('#ca-chips'), 'All53With another recording7Hidden0');
  check('all reciters, in the app’s order', (await names()).length, reciters.length);
  await a.click('#ca-publish');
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
  await chip('all');
  await search('basit');
  check('search', [await names(), await a.text('#ca-chips')], [['Abdul Basit', 'Abdul Basit (Mujawwad)'], 'All2With another recording1Hidden0']);
  await search('nobody');
  check('nothing found', await a.text('#ca-list'), 'No reciter matches.');
  await search('');
  await fits('reciters');
  a.quiet('Up to here');

  step('Reciters: choices');
  await chip('more');
  await choose(SUDAIS, 3, 'replacement');
  check('the cursor stays, and it is said', [await focus(), await a.text('#ca-live')], ['Recording of Aal-i-Imraan, Abdur-Rahman As-Sudais', 'Aal-i-Imraan, Abdur-Rahman As-Sudais: mp3quran.net · ayah sync.']);
  await choose(SUDAIS, 4, 'quran.com');
  await choose(SHAATREE, 10, 'quran.com');
  await choose(SHAATREE, 17, 'replacement');
  await choose(SHAATREE, 17, 'default');
  check('a choice stands out; one set back does not', await a.run(`return [...document.querySelectorAll('.ca-row.picked select')].map(s => s.closest('li').dataset.id + ' ' + s.dataset.surah)`), [`${SUDAIS} 3`, `${SUDAIS} 4`, `${SHAATREE} 10`]);
  check('how many under the name', await about(SUDAIS), '5 surahs with another recording, 2 chosen here');
  await chip('all');
  await flip('ar.alafasy');
  check('the switch keeps the cursor', [await focus(), await a.text('#ca-live')], ['Show Mishary Alafasy in the app', 'Mishary Alafasy is hidden. Nothing is public until you publish.']);
  await flip('ov.islamsobhi');
  check('hidden ones', [await about('ar.alafasy'), await on('ar.alafasy')], ['Not offered in the app', 'false']);
  check('the hint names who recites instead', await a.text('#ca-hint'), /^A hidden reciter is not offered anywhere in the app\. Someone who chose one hears Maher Al-Muaiqly instead/);
  check('nothing is public yet', [await state(), await stored('board/catalog')], ['2 reciters hidden · 3 recordings chosenChanged here, not published yet', null]);
  await chip('hidden');
  check('the hidden ones', [await names(), await a.text('#ca-chips')], [['Mishary Alafasy (hidden)', 'Islam Sobhi (hidden)'], 'All53With another recording7Hidden2']);
  await chip('all');
  a.quiet('All of this');

  step('Translations');
  await tab('translations');
  check('the chips, and no search from the reciters', [await a.text('#ca-chips'), await a.run(`return $('#ca-find').value + '|' + $('#ca-find').ariaLabel`)], [`All${voices.length + TEXTS}Hidden0`, '|Search translations and voices']);
  check('voices first, then the text by language', await heads(), ['H2 Translation audio', 'H2 Translation text', 'H3 Bangla · 1', 'H3 Chinese · 1', 'H3 English · 4', 'H3 French · 1',
    'H3 German · 1', 'H3 Persian · 1', 'H3 Russian · 1', 'H3 Turkish · 1', 'H3 Urdu · 3', 'H3 Uzbek · 1']);
  check('what a voice reads', await about('ur.khan', 'voices'), 'Urdu · reads Fateh Muhammad Jalandhry');
  check('a translation, its own name, and the app’s own ones', [await about('ur.jalandhry', 'translations'), await about('ur.maududi', 'translations'), await about('en.sahih', 'translations')],
    ['جالندہری · ur.jalandhry · the app’s own', 'ابوالاعلی مودودی · ur.maududi', 'en.sahih · the app’s own']);
  check('an id the app would not take is not offered', await a.run(`return !!$('[data-id="Not An Id"]')`), false);
  check('the languages', await a.run(`return [...$('#ca-lang').options].map(o => o.textContent).slice(0, 4)`), ['All languages · 10', 'Bangla · 2', 'Chinese · 2', 'English · 5']);
  await language('ur');
  check('one language: its voice and its translations', await names(), ['Shamshad Ali Khan', 'Fateh Muhammad Jalandhry', 'Abul A\'ala Maududi', 'Muhammad Junagarhi']);
  await flip('ur.khan', 'voices');
  check('a voice hidden', [await focus(), await a.text('#ca-live'), await about('ur.khan', 'voices')],
    ['Show Shamshad Ali Khan in the app', 'Shamshad Ali Khan is hidden. Nothing is public until you publish.', 'Not offered in the app · Urdu · reads Fateh Muhammad Jalandhry']);
  await flip('ur.jalandhry', 'translations');
  await language('');
  await search('maududi');
  check('search goes by any name or id', await names(), ['Abul Ala Maududi', 'Abul A\'ala Maududi']);
  await search('asad');
  await flip('en.asad', 'translations');
  await search('');
  await chip('hidden');
  check('the hidden ones', [await names(), await a.text('#ca-chips')], [['Shamshad Ali Khan (hidden)', 'Muhammad Asad (hidden)', 'Fateh Muhammad Jalandhry (hidden)'], `All${voices.length + TEXTS}Hidden3`]);
  check('the hint', await a.text('#ca-hint'), /^A hidden voice or translation is not offered anywhere in the app\. Someone who reads a hidden translation gets the app’s own one in the same language, else Saheeh International/);
  await chip('all');
  await fits('translations');
  await language('fr');
  a.quiet('All of this');

  step('Tafseer');
  await tab('tafsir');
  check('the books by language', [await heads(), await a.text('#ca-chips')], [['H2 Urdu · 4', 'H2 English · 3', 'H2 Arabic · 2'], `All${books.length}Hidden0`]);
  check('which opens first', [await about(160, 'tafsir'), await about(159, 'tafsir')], ['Hafiz Ibn Kathir · opens first for Urdu readers', 'Dr. Israr Ahmad']);
  await search('kathir');
  check('search', await names(), ['Tafsir Ibn Kathir', 'Ibn Kathir (Abridged)']);
  await search('');
  await flip(159, 'tafsir');
  check('a book hidden', [await a.text('#ca-live'), await on(159, 'tafsir')], ['Bayan ul Quran is hidden. Nothing is public until you publish.', 'false']);
  check('the hint', await a.text('#ca-hint'), /^A hidden book is not offered in the app\. Someone who reads it gets the one that opens first for their language/);
  await fits('tafsir');
  await tab('translations');
  check('each tab keeps its chip and its language', [await a.run(`return $('#ca-chips [aria-pressed=true]').dataset.chip + ' ' + $('#ca-lang').value`), await names()],
    ['all fr', ['Youssouf Leclerc', 'Muhammad Hamidullah']]);
  await language('');
  await tab('reciters');
  check('state', await state(), '2 reciters, 1 voice, 2 translations, 1 tafseer book hidden · 3 recordings chosenChanged here, not published yet');
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/catalog"]');
  check('looking at another page keeps it', await state(), /Changed here/);
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving now asks first', a.dialogs.splice(0), ['beforeunload']);
  a.quiet('All of this');

  step('Publish');
  const before = Date.now();
  await a.click('#ca-publish');
  await a.says(/^Published\. Phones take it the next time the app looks for news/);
  const c1 = await stampNow();
  check('board/live gets the stamp, and the rest stays', await stored('board/live'), {...LIVE, stamps: {home: 5, catalog: c1}});
  check('the stamp is the time of publishing', Number.isInteger(c1) && c1 >= before && c1 <= Date.now());
  const want = {hiddenReciters: ['ar.alafasy', 'ov.islamsobhi'], hiddenVoices: ['ur.khan'], hiddenTranslations: ['en.asad', 'ur.jalandhry'], hiddenTafsir: [159], recordings: [
    {reciter: SUDAIS, surah: 3, use: 'replacement'}, {reciter: SUDAIS, surah: 4, use: 'quran.com'}, {reciter: SHAATREE, surah: 10, use: 'quran.com'}]};
  check('one document, in the app’s order', await stored('board/catalog'), want);
  const doc = await raw('board/catalog');
  check('the app reads it as meant', inTheApp(doc), {...want, recordings: {[SUDAIS]: {3: 'replacement', 4: 'quran.com'}, [SHAATREE]: {10: 'quran.com'}}});
  check('state', await state(), '2 reciters, 1 voice, 2 translations, 1 tafseer book hidden · 3 recordings chosenIn the app');
  await again();
  check('opened again: all there', [await state(), await a.run(`return $('${row(SUDAIS)} select[data-surah="3"]').value`), await on('ar.alafasy')],
    ['2 reciters, 1 voice, 2 translations, 1 tafseer book hidden · 3 recordings chosenIn the app', 'replacement', 'false']);
  a.quiet('All of this');

  step('Never all of a kind, and odd data');
  await put('board/catalog', {hiddenReciters: reciters.slice(1).map(r => r.id), hiddenVoices: voices.slice(1).map(v => v.id),
    hiddenTranslations: EDITIONS.slice(1, TEXTS).map(e => e.identifier), hiddenTafsir: books.slice(1).map(b => b.id), recordings: []});
  await again();
  check('one of each is left', await state(), `${reciters.length - 1} reciters, ${voices.length - 1} voices, ${TEXTS - 1} translations, ${books.length - 1} tafseer books hiddenIn the app`);
  await flip(reciters[0].id);
  await a.says(/^One reciter at least stays in the app/);
  check('it stays on', await on(reciters[0].id), 'true');
  await tab('translations');
  await flip(voices[0].id, 'voices');
  await a.says(/^One translation voice at least stays in the app/);
  await flip('en.sahih', 'translations');
  await a.says(/^One translation at least stays in the app/);
  check('they stay on', [await on(voices[0].id, 'voices'), await on('en.sahih', 'translations')], ['true', 'true']);
  await tab('tafsir');
  await flip(books[0].id, 'tafsir');
  await a.says(/^One tafseer book at least stays in the app/);
  check('it stays on', await on(books[0].id, 'tafsir'), 'true');
  await put('board/catalog', {hiddenReciters: reciters.map(r => r.id), hiddenVoices: voices.map(v => v.id), hiddenTranslations: [], hiddenTafsir: books.map(b => b.id), recordings: []});
  await again();
  check('all of a kind hidden is none hidden, as in the app', await state(), 'Nothing hiddenAs built in the app');
  await put('board/catalog', {hiddenReciters: ['ar.nobody', 'ov.tunaiji', 'ov.tunaiji'], hiddenVoices: ['xx.nobody', 'en.walk'], hiddenTranslations: ['en.asad', 'Not An Id', 'xx.gone', 7],
    hiddenTafsir: [999, 168, '160'], recordings: [
      {reciter: SUDAIS, surah: 4, use: 'qul'}, // our site has no such file
      {reciter: SUDAIS, surah: 3, use: 'qul'}, // as built in
      {reciter: 'ar.alafasy', surah: 1, use: 'replacement'}, // nothing replaces it
      {reciter: SHAATREE, surah: 17, use: 'replacement'},
      {reciter: SHAATREE, surah: 17, use: 'quran.com'}, // the first one counts
      {reciter: SHAATREE, surah: 18, use: 'quran.com'},
      {reciter: SHAATREE, use: 'quran.com'},
    ]});
  await again();
  check('only what can be is shown', [await state(), await a.run(`return [...document.querySelectorAll('.ca-row.picked select')].map(s => s.closest('li').dataset.id + ' ' + s.dataset.surah + ' ' + s.value)`)],
    ['1 reciter, 1 voice, 2 translations, 1 tafseer book hidden · 1 recording chosenIn the app', [`${SHAATREE} 17 replacement`]]);
  await tab('translations');
  await chip('hidden');
  check('a translation alquran.cloud no longer lists can still be shown again', [await names(), await heads(), await about('xx.gone', 'translations')],
    [['Ibrahim Walk (hidden)', 'Muhammad Asad (hidden)', 'xx.gone (hidden)'], ['H2 Translation audio', 'H2 Translation text', 'H3 English · 1', 'H2 Hidden, not in the list'], 'Not offered in the app · not in alquran.cloud’s list now']);
  await a.click('#ca-publish');
  await a.says(/^Nothing has changed/);
  await tab('reciters');
  await flip('ov.tunaiji');
  await a.click('#ca-publish');
  await a.says(/^Published/);
  check('and that is what is written', await stored('board/catalog'),
    {hiddenReciters: [], hiddenVoices: ['en.walk'], hiddenTranslations: ['en.asad', 'xx.gone'], hiddenTafsir: [168], recordings: [{reciter: SHAATREE, surah: 17, use: 'replacement'}]});
  a.quiet('All of this');

  step('alquran.cloud does not answer');
  down = true;
  await again();
  await tab('translations');
  check('the page still opens, and says so', [await a.shown('#ca-off'), await a.text('#ca-off p b')], [true, 'The list of translations did not load from alquran.cloud.']);
  check('only the voices and the hidden ones', [await names(), await heads()], [[...voices.map(v => v.name + (v.id === 'en.walk' ? ' (hidden)' : '')), 'en.asad (hidden)', 'xx.gone (hidden)'], ['H2 Translation audio', 'H2 Hidden']]);
  await flip('xx.gone', 'translations');
  check('one can be shown again', [await on('xx.gone', 'translations'), await state()], ['true', '1 voice, 1 translation, 1 tafseer book hidden · 1 recording chosenChanged here, not published yet']);
  await flip('xx.gone', 'translations');
  check('and hidden again', [await on('xx.gone', 'translations'), await state()], ['false', '1 voice, 2 translations, 1 tafseer book hidden · 1 recording chosenIn the app']);
  await a.click('#ca-again');
  await a.says(/^No answer/);
  down = false;
  await a.click('#ca-again');
  await a.until(`${ready} && !shown('#ca-off')`, 'the list again');
  check('and all of it is here again', [(await names()).length, await a.text('#ca-chips')], [voices.length + TEXTS + 1, `All${voices.length + TEXTS + 1}Hidden3`]);
  // Chrome's line about the failed request, and the page's own
  a.noise = a.noise.filter(n => !/503|alquran\.cloud/.test(n));
  a.quiet('All of this');

  step('Two windows');
  await tab('reciters');
  const b = await Tab.open('/update'); // signed in already: alquran.cloud is asked as soon as the page opens
  await cloud(b);
  await b.go('/catalog');
  await b.until(ready);
  await choose(SHAATREE, 59, 'replacement', b);
  await tab('tafsir', b);
  await flip(817, 'tafsir', b);
  await b.click('#ca-publish');
  await b.says(/^Published/);
  const cb = await stampNow();
  check('the second window’s publish set it too', cb > c1);
  await choose(SUDAIS, 5, 'quran.com');
  await a.click('#ca-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', [(await stored('board/catalog')).recordings.map(r => r.surah), (await stored('board/catalog')).hiddenTafsir, await stampNow()], [[17, 59], [168, 817], cb]);
  await a.click('#catalog [data-reload]');
  await a.until(`${ready} && $('#ca-state').textContent.startsWith('1 voice, 2 translations, 2 tafseer books hidden · 2 recordings')`, 'the latest is here');
  await send('Target.closeTarget', {targetId: b.target});

  step('When it does not work, and the keyboard');
  await choose(SUDAIS, 5, 'quran.com');
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#ca-publish');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await drop('admins/' + ME);
  await a.click('#ca-publish');
  await a.says(/^Not allowed/);
  await put('admins/' + ME, {name: 'Test'});
  check('what was changed is still here, nothing was written', [await state(), (await stored('board/catalog')).recordings.length, await stampNow()],
    ['1 voice, 2 translations, 2 tafseer books hidden · 3 recordings chosenChanged here, not published yet', 2, cb]);
  await a.click('#ca-publish');
  await a.says(/^Published/);
  check('then the stamp changes, and only that', [await stampNow() > cb, (await stored('board/live')).stamps.home, (await stored('board/live')).notice], [true, 5, LIVE.notice]);
  a.noise = a.noise.filter(n => !/ERR_BLOCKED_BY_CLIENT|8185|RPC_ERROR/.test(n)); // Chrome's and Firestore's own lines about the blocked requests
  await chip('more');
  await a.run(`$('#catalog h1').focus()`);
  const order = [];
  for (let i = 0; i < 11; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.id || e.textContent) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order, ['ca-publish', 'Reciters', 'Translations', 'Tafseer', 'Search reciters', 'All53', 'With another recording7', 'Hidden0',
    'Show Abdur-Rahman As-Sudais in the app', 'Recording of Aal-i-Imraan, Abdur-Rahman As-Sudais', 'Recording of An-Nisaa, Abdur-Rahman As-Sudais']);
  for (const t of ['reciters', 'translations', 'tafsir']) {
    await tab(t);
    check(`${t}: everything that can be used has a name`, await a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  }
  a.quiet('All of this');
  await drop('board/catalog');
  await drop('board/live');
  await drop('admins/' + ME);
});

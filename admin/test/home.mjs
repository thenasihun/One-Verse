// Home suggestions. How to run it: admin/README.md.
import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {OUT, Tab, check, drop, put, raw, root, send, sleep, step, stored, test} from './chrome.mjs';

const ME = 'home@example.com', IMG = '<img src=x onerror=alert(1)>';
const HOME = JSON.parse(readFileSync(new URL('assets/data/home.json', root), 'utf8')).lists, S = JSON.parse(readFileSync(new URL('admin/public/gen/surahs.json', root), 'utf8'));
const own = id => HOME.find(l => l.id === id), titles = id => own(id).picks.map(p => p.title);
const moved = (list, from, to) => { const m = [...list], [x] = m.splice(from, 1); m.splice(to, 0, x); return m };
const pick = (surah, title, more = {}) => ({surah, kicker: 'This morning', title, why: 'A reason', ...more});

// board/live's stamp of board/home: the app reads board/home again only when it changed.
const stampNow = async () => (await stored('board/live'))?.stamps?.home;

test(async () => {
  await drop('board/home');
  await drop('board/live');
  await put('admins/' + ME, {name: 'Test'});
  const ready = `shown('#ho-body') && !$('#app').classList.contains('busy')`;
  const again = async (t = a) => { await t.go('/home'); await t.until(ready) };
  const a = await Tab.open('/home');
  await a.until(`shown('[data-sign-in]')`);
  await a.signIn(ME);
  await a.until(ready);

  // The titles of a list as the page shows them, "(gone)" and "(odd)" behind those.
  const list = (id, t = a) => t.run(`return [...document.querySelectorAll('#ho-l-${id} li')].map(li => li.classList.contains('gone') ? li.querySelector('b').textContent + ' (gone)'
    : li.querySelector('.ho-txt b span').textContent + (li.classList.contains('odd') ? ' (odd)' : ''))`);
  const use = (id, which, t = a) => t.click(`#ho-l-${id} [data-use=${which}]`);
  const press = (id, n, what, t = a) => t.run(`const b = document.querySelectorAll('#ho-l-${id} li')[${n}].querySelector('[data-do=${what}]'); b.focus(); b.click()`);
  const add = id => a.run(`const b = $('#ho-l-${id} [data-do=add]'); b.focus(); b.click()`);
  const type = (id, v) => a.run(`const e = $('#ho-${id}'); if (!shown('#ho-${id}')) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(String(v))};
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur()`);
  const focus = () => a.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.textContent.trim() || e.tagName`);
  const closed = async () => { await a.until(`!$('#ho-box').open`); await sleep(50) }; // its event comes a moment later
  const errors = () => a.run(`return Object.fromEntries([...document.querySelectorAll('#ho-form .err')].filter(e => e.textContent).map(e => [e.id.slice(5), e.textContent]))`);
  const card = () => a.run(`return ['kicker', 'title', 'ref', 'why'].map(k => $('#ho-c-' + k).textContent)`);
  const foot = id => a.run(`const s = $('#ho-l-${id} .ho-foot small'); return s.textContent + (s.className ? ' (' + s.className + ')' : '')`);
  const arrow = async key => { for (const type of ['keyDown', 'keyUp']) await a.send('Input.dispatchKeyEvent', {type, key, code: key, windowsVirtualKeyCode: {ArrowUp: 38, ArrowDown: 40, Home: 36, End: 35}[key]}) };
  // With the mouse, by the handle: from one row to the place of another.
  const drag = async (id, from, to) => {
    const [x, y, end] = await a.run(`const li = document.querySelectorAll('#ho-l-${id} li'); li[${from}].scrollIntoView({block: 'center'});
      const g = li[${from}].querySelector('.ho-grip').getBoundingClientRect(), t = li[${to}].getBoundingClientRect(); return [g.x + g.width / 2, g.y + g.height / 2, t.y + t.height * ${to > from ? 0.8 : 0.2}]`);
    await a.send('Input.dispatchMouseEvent', {type: 'mousePressed', x, y, button: 'left', buttons: 1, clickCount: 1});
    for (let i = 1; i <= 8; i++) await a.send('Input.dispatchMouseEvent', {type: 'mouseMoved', x, y: y + (end - y) * i / 8, button: 'left', buttons: 1});
    await a.send('Input.dispatchMouseEvent', {type: 'mouseReleased', x, y: end, button: 'left', buttons: 0, clickCount: 1});
  };
  const fits = async (what, t = a) => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await t.size(width, 900);
      // what sticks out, if anything
      check(`${what} fits in ${width} px`, await t.run(`const box = $('#ho-box').open ? '#ho-box *' : '#home *, nav *', page = document.documentElement.scrollWidth;
        return [...page > ${width} ? ['the page: ' + page] : [], ...[...document.querySelectorAll(box)].filter(e => e.getClientRects().length && !e.closest('#ho-chips') && e.getBoundingClientRect().right > ${width}).map(e => e.outerHTML.slice(0, 120))]`), []);
      if (width !== 768) await t.shot(`${width}-home-${what}`);
    }
    await t.size(1440, 900);
  };

  step('All the app’s own');
  check('state', await a.text('#ho-state'), 'All the app’s ownChoose “Our list” to change one');
  check('the groups can be chosen', await a.text('#ho-chips'), 'All22Parts of the day4Friday3Hijri months and special days13Discover1Verse of the day1');
  check('every list, as the app has it', await a.run(`return [...document.querySelectorAll('.ho-list')].map(s => s.id.slice(5) + ' ' + s.querySelectorAll('li').length)`), HOME.map(l => `${l.id} ${(l.picks ?? l.verses).length}`));
  check('a pick as Home shows it', [...await list('morning')], titles('morning'));
  check('a verse', (await list('verses')).slice(0, 2), [`${S[1][1]} · 2:255`, `${S[1][1]} · 2:286`]);
  check('the app’s own cannot be changed here', await a.run(`return [document.querySelectorAll('#ho-lists ol.own button').length, [...document.querySelectorAll('.ho-foot')].every(f => f.hidden)]`), [0, true]);
  check('when each is used', [await a.text('#ho-l-morning .ho-lh small'), await a.text('#ho-l-ramadanOddNights .ho-lh small'), await a.text('#ho-l-arafah .ho-lh small'), await a.text('#ho-l-ramadan .ho-lh small'), await a.text('#ho-l-newYear .ho-lh small')],
    ['From 4 to 11 in the morning. Usually two of them, others each day.', 'On 21, 23, 25, 27 and 29 Ramadan. The verse of the day is 97:3.', 'On 9 Dhul Hijjah. The verse of the day is 5:3.', 'All of Ramadan.', '1 to 9 Muharram.']);
  check('in the nav, after Video backgrounds', await a.run(`const p = [...document.querySelectorAll('nav a')].map(a => a.pathname), i = p.indexOf('/videos'); return p.slice(i, i + 2).concat(document.title)`), ['/videos', '/home', 'Home suggestions · One Verse admin']);
  await fits('own');
  await a.click('#ho-publish');
  await a.says(/^Nothing has changed/);
  a.quiet('Up to here');

  step('Our list: one pick');
  await use('morning', 'ours');
  check('it starts from the app’s own', [await list('morning'), await focus(), await a.text('#ho-live'), await foot('morning')],
    [titles('morning'), 'Our list', 'Morning is our list now, starting from the app’s own. Nothing is public until you publish.', '9 picks. At least 4, at most 30.']);
  check('nothing is public yet', [await a.text('#ho-state'), await stored('board/home')], ['1 of 22 lists oursChanged here, not published yet', null]);
  await press('morning', 0, 'edit');
  check('its box', [await a.text('#ho-head'), await a.text('#ho-about'), await focus(), await card(), await a.shown('#ho-remove')],
    ['Change this pick', 'Morning · number 1 of 9', 'ho-head', ['This morning', 'Ya-Sin', '', 'Begin the day with the heart of the Quran'], true]);
  await fits('box');
  await type('kicker', '   ');
  check('a small line is needed', await errors(), {kicker: 'Write the small line on top, for example This morning.'});
  await type('kicker', '  After   fajr ');
  await type('title', IMG);
  check('the card follows, text is text', [await card(), await a.run(`return document.querySelectorAll('#home img').length`)], [['After fajr', IMG, '', 'Begin the day with the heart of the Quran'], 0]);
  await a.click('#ho-span [data-is=passage]');
  check('a passage starts at 1:1', [await a.run(`return [$('#ho-from').value, $('#ho-to').value, $('#ho-c-from').textContent]`), (await card())[2]], [['1', '1', '1 to 83'], '36:1']);
  await type('to', 99);
  check('inside the surah', [await errors(), (await card())[2]], [{to: `${S[35][1]} has ayahs 1 to 83.`}, '']);
  await type('from', 12);
  await type('to', 5);
  check('in order', await errors(), {to: 'Choose an ayah from “From ayah” on.'});
  await type('to', 40);
  check('right', [await errors(), (await card())[2]], [{}, '36:12–40']);
  await a.shot('1440-home-passage');
  await type('why', 'x'.repeat(71));
  check('at most 70 letters', [await errors(), await a.text('#ho-n-why')], [{why: 'At most 70 letters.'}, '71 / 70']);
  await a.click('#ho-done');
  check('it cannot be done yet', [await a.run(`return $('#ho-box').open`), await focus()], [true, 'ho-why']);
  await type('why', ' Read   it slowly ');
  await a.click('#ho-done');
  await closed();
  const first = await a.run(`const t = $('#ho-l-morning li .ho-txt'); return [t.querySelector('small span').textContent, t.querySelector('b span').textContent, t.querySelector('b i').textContent, t.lastElementChild.textContent]`);
  check('changed, tidied, and the cursor is where it was', [first, await focus()], [['After fajr', IMG, '36:12–40', 'Read it slowly'], `Change ${IMG}`]);
  check('still nothing is public', await stored('board/home'), null);

  step('The order: keys, mouse and the box');
  let m = [IMG, ...titles('morning').slice(1)];
  await a.run(`document.querySelectorAll('#ho-l-morning li')[2].querySelector('.ho-grip').focus()`);
  await arrow('ArrowUp');
  m = moved(m, 2, 1);
  check('up one', [await list('morning'), await focus(), await a.text('#ho-live')], [m, 'Move Ad-Duha, number 2 of 9: arrow keys, or drag', 'Ad-Duha is now number 2 of 9.']);
  await arrow('Home');
  await arrow('End');
  m = moved(moved(m, 1, 0), 0, 8);
  check('to the first, then the last: the cursor goes along', [await list('morning'), await focus()], [m, 'Move Ad-Duha, number 9 of 9: arrow keys, or drag']);
  await arrow('ArrowDown');
  check('the end goes no further', [await list('morning'), await a.text('#ho-live')], [m, 'Ad-Duha is now number 9 of 9.']);
  await drag('morning', 0, 2);
  m = moved(m, 0, 2);
  check('dragged down', [await list('morning'), await focus(), await a.text('#ho-live')], [m, `Move ${IMG}, number 3 of 9: arrow keys, or drag`, `${IMG} is now number 3 of 9.`]);
  await drag('morning', 5, 1);
  m = moved(m, 5, 1);
  check('and up', await list('morning'), m);
  await drag('morning', 4, 4);
  check('let go where it was: nothing moves', await list('morning'), m);
  await press('morning', 3, 'edit');
  await a.click('#ho-move [data-step="1"]');
  m = moved(m, 3, 4);
  check('later, from the box', [await a.text('#ho-about'), await list('morning')], ['Morning · number 5 of 9', m]);
  await a.click('#ho-move [data-step=first]');
  m = moved(m, 4, 0);
  check('first', [await a.text('#ho-about'), await a.run(`return [...$('#ho-move').children].map(b => b.disabled)`)], ['Morning · number 1 of 9', [true, true, false]]);
  await a.click('#ho-cancel');
  await closed();
  check('the order stays, the cursor is on it', [await list('morning'), await focus()], [m, `Change ${m[0]}`]);

  step('Remove, undo, add');
  const out = m[1];
  await press('morning', 1, 'edit');
  await a.click('#ho-remove');
  await closed();
  check('removed: there is a way back, and it has the cursor', [await list('morning'), await focus(), await foot('morning')], [m.map((t, i) => i === 1 ? t + ' (gone)' : t), `Undo: put ${out} back`, '8 picks. At least 4, at most 30.']);
  await press('morning', 1, 'undo');
  check('back', [await focus(), await foot('morning')], [`Change ${out}`, '9 picks. At least 4, at most 30.']);
  await press('morning', 1, 'edit');
  await a.click('#ho-remove');
  await closed();
  await add('morning');
  check('a new one', [await a.text('#ho-head'), await a.text('#ho-about'), await a.shown('#ho-remove'), await a.shown('#ho-move'), await a.run(`return [$('#ho-surah').value, $('#ho-title').value, $('#ho-kicker').value === $('#ho-l-morning li .ho-txt small span').textContent]`)],
    ['Add a pick', 'Morning · it goes at the end, number 9 of 9', false, false, ['1', S[0][1], true]]);
  await type('surah', 67);
  check('the title follows the surah', await a.run(`return $('#ho-title').value`), S[66][1]);
  await a.click('#ho-done');
  check('a reason is needed', [await errors(), await focus()], [{why: 'Write in a few words why it fits.'}, 'ho-why']);
  await type('why', 'Protection in the grave');
  await a.click('#ho-done');
  await a.says(/^Added at the end of Morning\. Press “Publish changes”/);
  m = [...m.map((t, i) => i === 1 ? t + ' (gone)' : t), S[66][1]];
  check('at the end, with the cursor', [await list('morning'), await focus()], [m, `Change ${S[66][1]}`]);
  await add('morning');
  await type('title', 'Mine');
  await type('surah', 18);
  check('a title of its own stays', await a.run(`return $('#ho-title').value`), 'Mine');
  await a.click('#ho-cancel');
  await closed();
  check('cancelled: nothing added', [await list('morning'), await focus()], [m, 'Add a pick to Morning']);
  for (const width of [1440, 390]) await a.size(width, 900), await a.shot(`${width}-home-removed`);
  await a.size(1440, 900);
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/home"]');
  check('looking at another page keeps it', await list('morning'), m);

  step('Special days and the verse of the day');
  await a.click('#ho-chips [data-group=days]');
  check('one group', [await a.run(`return [...document.querySelectorAll('.ho-group')].map(g => g.dataset.group)`), await focus()], [['days'], 'Hijri months and special days13']);
  await use('ramadanFirst', 'ours');
  await press('ramadanFirst', 0, 'edit');
  await a.click('#ho-remove');
  await closed();
  check('a day can have none', await foot('ramadanFirst'), '0 picks. None is fine, at most 10.');
  await a.click('#ho-chips [data-group=verses]');
  await use('verses', 'ours');
  const d = new Date(), at = Math.floor((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(2024, 0, 1)) / 864e5) % 60;
  const turns = await a.run(`return [...document.querySelectorAll('#ho-l-verses li .ho-txt small span')].map(s => s.textContent)`);
  check('which is today, as the app counts', [turns[at], turns[(at + 1) % 60], turns[(at + 2) % 60].startsWith('Next on ')], ['Today', 'Tomorrow', true]);
  await press('verses', 0, 'edit');
  check('a verse’s box', [await a.text('#ho-head'), await a.text('#ho-v-ref'), await a.text('#ho-v-ar'), ...await Promise.all(['#ho-kicker', '#ho-span', '#ho-card', '#ho-verse', '#ho-ayah'].map(s => a.shown(s)))],
    ['Change this verse', `${S[1][1]} · 2:255`, S[1][2], false, false, false, true, true]);
  await fits('verse');
  await type('ayah', 300);
  await a.click('#ho-done');
  check('inside the surah', [await errors(), await focus(), await a.text('#ho-v-ref')], [{ayah: `${S[1][1]} has ayahs 1 to 286.`}, 'ho-ayah', `${S[1][1]} · 2:…`]);
  await type('surah', 112);
  await type('ayah', 1);
  await a.click('#ho-done');
  await closed();
  check('changed', (await list('verses'))[0], `${S[111][1]} · 112:1`);
  await add('verses');
  check('a new verse', [await a.text('#ho-head'), await a.text('#ho-about')], ['Add a verse', 'Verse of the day · it goes at the end, number 61 of 61']);
  await type('surah', 114);
  await type('ayah', 6);
  await a.click('#ho-done');
  await a.says(/^Added at the end of Verse of the day/);
  check('at the end', (await list('verses')).at(-1), `${S[113][1]} · 114:6`);
  await a.click('#ho-chips [data-group=""]');
  a.quiet('All of this');

  step('Publish');
  const before = Date.now();
  await a.click('#ho-publish');
  await a.says(/^Published\. People see it the next time they open the app/);
  const t1 = await stampNow();
  check('board/live gets the stamp, made as the update page makes it', await stored('board/live'), {every: 15, importantBelow: '', stamps: {home: t1}});
  check('the stamp is the time of publishing', Number.isInteger(t1) && t1 >= before && t1 <= Date.now());
  const doc = await raw('board/home'), home = await stored('board/home');
  check('only our lists are written', Object.keys(doc.fields).sort(), ['morning', 'ramadanFirst', 'verses']);
  check('in the page’s order, without the removed one', home.morning.map(p => p.title), m.filter(t => !t.endsWith(' (gone)')));
  check('a passage, as the app reads it', doc.fields.morning.arrayValue.values.find(v => v.mapValue.fields.title.stringValue === IMG).mapValue.fields,
    {surah: {integerValue: '36'}, kicker: {stringValue: 'After fajr'}, title: {stringValue: IMG}, why: {stringValue: 'Read it slowly'}, from: {integerValue: '12'}, to: {integerValue: '40'}});
  check('a whole surah has no ayahs', home.morning.at(-1), {surah: 67, kicker: home.morning[0].kicker, title: S[66][1], why: 'Protection in the grave'});
  check('an empty day, and the verses', [doc.fields.ramadanFirst, home.verses.length, home.verses[0], home.verses.at(-1)], [{arrayValue: {}}, 61, {surah: 112, ayah: 1}, {surah: 114, ayah: 6}]);
  writeFileSync(join(OUT, 'board-home.json'), JSON.stringify(doc)); // test/support/board_home.json is a copy, for the app's own test
  check('state', await a.text('#ho-state'), '3 of 22 lists oursThe others are the app’s own');
  await a.click('#ho-publish');
  await a.says(/^Nothing has changed/);
  await again(a);
  check('opened again: as published', [await list('morning'), await list('ramadanFirst'), (await list('verses')).length, await a.text('#ho-state')],
    [m.filter(t => !t.endsWith(' (gone)')), [], 61, '3 of 22 lists oursThe others are the app’s own']);
  await fits('ours');

  step('Back to the app’s own');
  await use('ramadanFirst', 'own');
  check('the app’s own again', [await list('ramadanFirst'), await a.text('#ho-state')], [titles('ramadanFirst'), '2 of 22 lists oursChanged here, not published yet']);
  // A board/live the rules would refuse as a whole (every 5, a notice without most of its fields), as the console can leave it.
  const live = {every: 5, importantBelow: '2.4.0', notice: {id: 'n1', on: true}, stamps: {home: t1, catalog: 7}};
  await put('board/live', live);
  await a.click('#ho-publish');
  await a.says(/^Published/);
  const t2 = await stampNow();
  check('only the stamp changes, to a later one', [await stored('board/live'), t2 > t1], [{...live, stamps: {home: t2, catalog: 7}}, true]);
  check('its field is gone', Object.keys(await stored('board/home')).sort(), ['morning', 'verses']);
  await use('ramadanFirst', 'ours');
  check('chosen once more, it starts from the app’s own', await list('ramadanFirst'), titles('ramadanFirst'));
  await use('ramadanFirst', 'own');
  check('and that is no change', await a.text('#ho-state'), '2 of 22 lists oursThe others are the app’s own');

  step('Too few, too many, not complete');
  await put('board/home', {morning: own('morning').picks.slice(0, 4)});
  await again(a);
  await press('morning', 3, 'edit');
  await a.click('#ho-remove');
  await closed();
  check('too few is said', await foot('morning'), '3 picks. At least 4, at most 30. (bad)');
  await a.click('#ho-publish');
  await a.says(/^Not published yet\. Morning needs at least 4 picks\. Add more, or choose “App’s own”\.$/);
  check('the cursor is on Add', await focus(), 'Add a pick to Morning');
  await press('morning', 3, 'undo');
  const ten = Array.from({length: 10}, (_, i) => pick(18 + i, `Pick ${i + 1}`, {kicker: 'Tonight'}));
  await put('board/home', {thursdayEvening: ten});
  await again(a);
  await add('thursdayEvening');
  await a.says(/^Thursday evening is full: 10 is the most\. Remove one first\./);
  check('no box', await a.run(`return $('#ho-box').open`), false);
  await press('thursdayEvening', 9, 'edit');
  await a.click('#ho-remove');
  await closed();
  await add('thursdayEvening');
  await type('why', 'One more');
  await a.click('#ho-done');
  await a.says(/^Added/);
  await press('thursdayEvening', 9, 'undo');
  await a.says(/^Thursday evening is full: 10 is the most\. Remove another one first\./);
  check('so the removed one stays removed', (await list('thursdayEvening')).slice(-2), ['Pick 10 (gone)', S[0][1]]);
  await press('thursdayEvening', 10, 'edit');
  await a.click('#ho-remove');
  await closed();
  await press('thursdayEvening', 9, 'undo');
  check('as it was: nothing to publish', await a.text('#ho-state .pill'), '1 of 22 lists ours');
  // The longest texts and passage, and the most there can be: what the rules allow.
  const long = Array.from({length: 30}, (_, i) => ({surah: 2, kicker: 'ک'.repeat(30), title: 'ک'.repeat(40), why: 'ک'.repeat(70), from: 1 + i, to: 286}));
  await put('board/home', {morning: long, verses: Array.from({length: 400}, (_, i) => ({surah: 2, ayah: 1 + i % 286}))});
  await again(a);
  await a.run(`document.querySelectorAll('#ho-l-morning li')[1].querySelector('.ho-grip').focus()`);
  await arrow('ArrowUp');
  const ahead = Date.now() + 864e5;
  await put('board/live', {every: 15, importantBelow: '', stamps: {home: ahead, catalog: 'odd'}});
  await a.click('#ho-publish');
  await a.says(/^Published/);
  check('a stamp after the one before, also with this computer’s clock behind; an odd one is left out', (await stored('board/live')).stamps, {home: ahead + 1});
  check('the most, at their longest, are written', [(await stored('board/home')).morning.map(p => p.from).slice(0, 3), (await stored('board/home')).verses.length], [[2, 1, 3], 400]);
  await a.click('#ho-chips [data-group=parts]');
  await fits('longest');
  await a.click('#ho-chips [data-group=""]');
  await put('board/home', {morning: [pick(115, 'No such surah'), pick(36, 'No line', {kicker: ''}), pick(36, 'Past the end', {from: 80, to: 90}), ...own('morning').picks.slice(0, 4)]});
  await again(a);
  check('what is not right is shown', [await list('morning'), await a.text('#ho-l-morning li.odd em')],
    [['No such surah (odd)', 'No line (odd)', 'Past the end (odd)', ...titles('morning').slice(0, 4)], 'Not complete: change it or remove it']);
  await a.shot('1440-home-odd');
  await a.run(`document.querySelectorAll('#ho-l-morning li')[5].querySelector('.ho-grip').focus()`);
  await arrow('ArrowDown');
  await a.click('#ho-publish');
  await a.says(/^Not published yet\. “No such surah” in Morning is not complete\. Change it or remove it\./);
  check('the cursor is on it', await focus(), 'Change No such surah');
  await press('morning', 1, 'edit');
  check('each mistake is said', await errors(), {kicker: 'Write the small line on top, for example This morning.'});
  await a.click('#ho-remove');
  await closed();
  await press('morning', 2, 'edit');
  check('the passage too', await errors(), {to: `${S[35][1]} has ayahs 1 to 83.`});
  await a.click('#ho-span [data-is=whole]');
  await a.click('#ho-done');
  await closed();
  await press('morning', 0, 'edit');
  await a.click('#ho-remove');
  await closed();
  await a.click('#ho-publish');
  await a.says(/^Published/);
  check('the rest is fine', (await stored('board/home')).morning.map(p => [p.title, p.from ?? '']), ['Past the end', ...moved(titles('morning').slice(0, 4), 2, 3)].map(t => [t, '']));
  a.quiet('All of this');

  step('Two windows');
  const b = await Tab.open('/home');
  await b.until(ready);
  await use('friday', 'ours', b);
  await b.click('#ho-publish');
  await b.says(/^Published/);
  const tb = await stampNow();
  await use('fridayMorning', 'ours');
  await a.click('#ho-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', [Object.keys(await stored('board/home')).sort(), await stampNow()], [['friday', 'morning'], tb]);
  await a.click('#home [data-reload]');
  await a.until(`${ready} && $('#ho-l-friday ol').className === 'ours'`, 'the latest is here');
  check('what was changed here is gone', await a.run(`return $('#ho-l-fridayMorning ol').className`), 'own');
  await send('Target.closeTarget', {targetId: b.target});

  step('Leaving');
  await use('evening', 'ours');
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving now asks first', a.dialogs.splice(0), ['beforeunload']);
  await use('evening', 'own');
  await press('morning', 0, 'edit');
  await type('why', 'Typed, not done');
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('and with only the box changed', a.dialogs.splice(0), ['beforeunload']);
  await a.click('#ho-cancel');
  await closed();
  await again(a);
  check('without a change it does not ask', a.dialogs, []);

  step('When it does not work, and the keyboard');
  await use('night', 'ours');
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#ho-publish');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await drop('admins/' + ME);
  await a.click('#ho-publish');
  await a.says(/^Not allowed/);
  await put('admins/' + ME, {name: 'Test'});
  check('what was changed is still here, nothing was written', [await a.run(`return $('#ho-l-night ol').className`), Object.keys(await stored('board/home')).sort(), await stampNow()], ['ours', ['friday', 'morning'], tb]);
  await a.click('#ho-publish');
  await a.says(/^Published/);
  check('then the stamp changes', await stampNow() > tb);
  a.noise = a.noise.filter(n => !/RPC_ERROR|RestConnection RPC|403 \(Forbidden\)/.test(n)); // about the blocked answer and the refused write
  await a.click('#ho-chips [data-group=friday]');
  await a.run(`$('#home h1').focus()`);
  const order = [];
  for (let i = 0; i < 23; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e === document.body ? 'BODY' : e.ariaLabel || e.id || e.textContent.trim()) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  const fri = titles('friday');
  check('Tab goes through everything, with a visible ring', order, ['ho-publish', 'All3 of 22 ours', 'Parts of the day2 of 4 ours', 'Friday1 of 3 ours', 'Hijri months and special days13', 'Discover1', 'Verse of the day1',
    'App’s own', 'Our list', 'App’s own', 'Our list', ...fri.flatMap((t, i) => [`Move ${t}, number ${i + 1} of ${fri.length}: arrow keys, or drag`, `Change ${t}`]), 'Add a pick to Friday', 'App’s own', 'Our list', 'BODY without a ring']);
  const named = () => a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`);
  check('everything that can be used has a name', await named(), []);
  await press('friday', 0, 'edit');
  check('in the box too', await named(), []);
  await a.click('#ho-cancel');
  await closed();
  a.quiet('All of this');
  await drop('board/home');
  await drop('board/live');
  await drop('admins/' + ME);
});

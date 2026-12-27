// Mood. Plays our data website from build/qul-site (node tool/qul/site.mjs makes it) and alquran.cloud with a text of its own.
// How to run it: admin/README.md.
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {OUT, Tab, check, drop, put, raw, root, send, sleep, step, stored, test} from './chrome.mjs';

const ME = 'mood@example.com', DATA = 'https://nasihun-one-verse-data.web.app/', TEXT = 'https://api.alquran.cloud/v1/surah/';
const site = new URL('build/qul-site/', root), surahs = JSON.parse(readFileSync(new URL('admin/public/gen/surahs.json', root), 'utf8'));
if (!existsSync(new URL('mood/start.json', site))) throw new Error('build/qul-site is not there: see tool/qul/site.mjs.');
const start = JSON.parse(readFileSync(new URL('mood/start.json', site), 'utf8'));

// alquran.cloud's answer, with a text that says which ayah it is. Like the real one, the first ayah begins with the bismillah.
const BISMILLAH = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ';
const ar = (s, a) => `نَصُّ ٱلْآيَةِ ${s}:${a}`, ur = (s, a) => `آیت ${s}:${a} کا ترجمہ`, en = (s, a) => `The meaning of ${s}:${a}.`;
const quran = s => ({code: 200, status: 'OK', data: [['quran-uthmani', a => (a === 1 && s !== 1 && s !== 9 ? BISMILLAH : '') + ar(s, a)], ['ur.jalandhry', a => ur(s, a)], ['en.sahih', a => en(s, a)]]
  .map(([identifier, words]) => ({number: s, englishName: surahs[s - 1][1], numberOfAyahs: surahs[s - 1][3], edition: {identifier}, ayahs: Array.from({length: surahs[s - 1][3]}, (_, i) => ({numberInSurah: i + 1, text: words(i + 1)}))}))});

test(async () => {
  await drop('board/mood');
  await put('admins/' + ME, {name: 'Test'});
  let down = false;
  const asked = []; // the surahs whose text was asked for
  const play = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: DATA + '*'}, {urlPattern: TEXT + '*'}]});
    t.onRequest = ({requestId, request}) => {
      let body = null;
      if (!down && request.url.startsWith(DATA)) {
        const file = new URL(request.url.slice(DATA.length), site);
        if (existsSync(file)) body = readFileSync(file);
      }
      const s = request.url.match(/surah\/(\d+)\/editions\/quran-uthmani,ur\.jalandhry,en\.sahih$/)?.[1];
      if (!down && s) asked.push(Number(s)), body = JSON.stringify(quran(Number(s)));
      t.send('Fetch.fulfillRequest', {requestId, responseCode: body ? 200 : 404, responseHeaders: [{name: 'Access-Control-Allow-Origin', value: '*'}, {name: 'Content-Type', value: 'application/json'}],
        body: Buffer.from(body || 'Not Found').toString('base64')});
    };
  };
  const ready = `(shown('#mo-body') || shown('#mo-start')) && !$('#app').classList.contains('busy')`;
  const a = await Tab.open('/mood');
  await play(a);
  await a.until(`shown('[data-sign-in]')`);
  await a.signIn(ME);
  await a.until(ready);

  // "Heavy heart: Sad, Grieving (off)" for each group of the list that is shown
  const cards = (t = a) => t.run(`return [...document.querySelectorAll('#mo-groups > section')].map(s => s.querySelector('input').value + ': ' + [...s.querySelectorAll('.mo-card')].map(c => c.querySelector('b').textContent + (c.classList.contains('off') ? ' (off)' : '')).join(', '))`);
  const passages = (t = a) => t.run(`return [...document.querySelectorAll('#mo-passages > li')].map(li => li.querySelector('.mo-ref b').textContent + (li.classList.contains('ok') ? ' ✓' : ''))`);
  const press = (s, t = a) => t.run(`const b = $(${JSON.stringify(s)}); if (!shown(${JSON.stringify(s)})) throw new Error('not on the screen: ${s.replaceAll("'", '')}'); if (b.disabled) throw new Error('disabled'); b.focus(); b.click()`);
  const type = (s, v, t = a) => t.run(`const e = $(${JSON.stringify(s)}); if (!shown(${JSON.stringify(s)})) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(v)};
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true}))`);
  const focus = (t = a) => t.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.textContent.trim().slice(0, 40) || e.tagName`);
  const live = () => a.run(`return $('#mo-box').open ? $('#mo-box-live').textContent : $('#mo-live').textContent`);
  const homes = () => a.run(`return [...document.querySelectorAll('.mo-card')].filter(c => c.querySelector('.pill')).map(c => c.querySelector('.pill').textContent + ' ' + c.querySelector('b').textContent).sort()`);
  const tab = name => press(`#mo-tabs [data-kind=${name}]`);
  const card = id => `li.mo-card[data-id="${id}"]`;
  const openCard = async id => { await press(`${card(id)} .mo-open`); await a.until(`$('#mo-box').open`) };
  const close = async () => { await press('#mo-close'); await a.until(`!$('#mo-box').open`); await sleep(50) };
  const texts = () => a.until(`[...document.querySelectorAll('#mo-passages .mo-text')].every(t => !t.classList.contains('waiting'))`, 'the text of every passage');
  const fits = async (what, t = a) => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await t.size(width, 900);
      check(`${what} fits in ${width} px`, await t.run(`const box = $('#mo-box').open ? '#mo-box *' : '#mood *'; return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll(box)].every(e => !e.getClientRects().length || e.closest('.mo-st') || e.getBoundingClientRect().right <= ${width} + 0.5)`));
      if (width !== 768) await t.shot(`${width}-mood-${what}`);
    }
    await t.size(1440, 900);
  };

  // As a mouse: pressed on [from], moved in steps to a point of [to] (its share of the width and height), let go there.
  const mouse = (type, x, y, buttons, t = a) => t.send('Input.dispatchMouseEvent', {type, x, y, buttons, button: type === 'mouseMoved' && !buttons ? 'none' : 'left', clickCount: type === 'mouseMoved' ? 0 : 1});
  const drag = async (from, to, {x = 0.5, y = 0.5, hold = false, t = a} = {}) => {
    const [x0, y0, x1, y1] = await t.run(`const f = $(${JSON.stringify(from)}), g = $(${JSON.stringify(to)}); if (!f || !g) throw new Error('not there: ${from} or ${to}');
      g.scrollIntoView({block: 'nearest'}); f.scrollIntoView({block: 'nearest'}); const r = f.getBoundingClientRect(), s = g.getBoundingClientRect();
      return [r.x + r.width / 2, r.y + Math.min(r.height / 2, 18), s.x + s.width * ${x}, s.y + s.height * ${y}]`);
    await mouse('mouseMoved', x0, y0, 0, t);
    await mouse('mousePressed', x0, y0, 1, t);
    for (let i = 1; i <= 8; i++) await mouse('mouseMoved', x0 + (x1 - x0) * i / 8, y0 + (y1 - y0) * i / 8, 1, t), await sleep(10);
    if (hold) return [x1, y1];
    await mouse('mouseReleased', x1, y1, 0, t);
    await sleep(60);
  };
  const escape = async () => { for (const type of ['rawKeyDown', 'keyUp']) await a.send('Input.dispatchKeyEvent', {type, key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27}) };

  step('Nothing yet: the suggested lists');
  await a.until(`shown('#mo-start')`);
  check('state', await a.text('#mo-state'), 'Not startedNothing is published yet');
  check('what to do', [await a.shown('#mo-body'), await a.text('#mo-begin')], [false, 'Start from the suggested lists']);
  await a.shot('1440-mood-empty');
  down = true;
  await press('#mo-begin');
  await a.says(/^No answer/);
  check('without our website nothing is there', await a.shown('#mo-body'), false);
  a.noise = a.noise.filter(n => !/404/.test(n));
  down = false;
  await press('#mo-begin');
  await a.says(/^Here are 30 feelings and 21 moments, with 220 passages\. Look through them, then press “Publish changes”\.$/);
  check('the feelings, in their groups', await cards(), start.feelings.groups.map(g => `${g.en}: ${start.feelings.items.filter(i => i.group === g.id).map(i => i.en).join(', ')}`));
  check('the Home chips', [await a.text('#mo-home'), await homes()], ['On Home, in this order: Sad, Anxious, Lonely, Grateful, Angry', ['Home 1 Sad', 'Home 2 Anxious', 'Home 3 Lonely', 'Home 4 Grateful', 'Home 5 Angry']]);
  check('a card says how much is checked', await a.text(`${card('sad')} small`), '0 of 7 checked');
  check('the hint: public, and not in the app yet', await a.text('#mo-body > .hint'), /becomes public when it is published, the notes too.*Mood screen is not out yet/);
  check('nothing is public yet', [await a.text('#mo-state'), await stored('board/mood')], ['Unpublished changesChanged here, not published yet · 0 of 220 passages checked', null]);
  check('the tabs', [await a.text('#mo-tabs'), await a.text('#mo-sum')], ['Feelings30Moments21', '30 feelings in 5 groups · 0 of 133 passages checked']);
  await fits('feelings');
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/mood"]');
  await a.until(ready);
  check('looking at another page keeps it', (await cards()).length, 5);
  a.quiet('Up to here');

  step('Drag and drop on the board');
  await a.size(1440, 2600);
  await drag(`${card('grieving')} .mo-open`, card('sad'), {x: 0.15});
  check('a card goes before another', (await cards())[0], /^Heavy heart: Grieving, Sad, Heartbroken,/);
  check('and it is said', await live(), 'Grieving is now number 1 of 9 in Heavy heart.');
  await drag(`${card('lonely')} .mo-open`, card('afraid'), {x: 0.2});
  check('into another group', (await cards()).slice(0, 2).join(' | '), /^Heavy heart: Grieving, Sad, Heartbroken, Hopeless, .* \| Worried: Anxious, Lonely, Afraid,/);
  await drag(`${card('exhausted')} .mo-open`, 'section[data-id=g3] .mo-add', {x: 0.6});
  check('to the end of a group', (await cards())[2], 'Anger: Angry, Jealous, Impatient, Exhausted');
  await drag(`${card('grateful')} .mo-open`, card('grateful'), {x: 0.9});
  check('back where it was: nothing moves, and nothing opens', [(await cards())[4], await a.run(`return $('#mo-box').open`)], ['Light heart: Grateful, Happy, Peaceful, Hopeful, Reflective', false]);
  await drag('section[data-id=g5] .mo-gh > .mo-grip', 'section[data-id=g1]', {y: 0.1});
  check('a group goes to the top by its handle', (await cards()).map(c => c.split(':')[0]), ['Light heart', 'Heavy heart', 'Worried', 'Anger', 'Faith and regret']);
  const [x, y] = await drag(`${card('happy')} .mo-open`, card('sad'), {x: 0.1, hold: true});
  check('while it is held: a copy follows, a line shows where', await a.run(`return [!!$('.mo-ghost'), shown('.mo-mark'), $('section[data-id=g1] ol').classList.contains('mo-over'), $('${card('happy')}').classList.contains('mo-held')]`), [true, true, true, true]);
  writeFileSync(`${OUT}/1440-mood-dragging.png`, Buffer.from((await a.send('Page.captureScreenshot')).data, 'base64'));
  await escape();
  await mouse('mouseReleased', x, y, 0);
  await sleep(60);
  check('Escape puts it back', [(await cards())[0], await a.run(`return !$('.mo-ghost') && !$('.mo-mark') && !document.documentElement.classList.contains('mo-dragging') && !$('#mo-box').open`)], ['Light heart: Grateful, Happy, Peaceful, Hopeful, Reflective', true]);
  await drag(`${card('happy')} .mo-open`, '#mo-add-group', {x: 0.5});
  check('let go where it cannot go: it stays', (await cards())[0], 'Light heart: Grateful, Happy, Peaceful, Hopeful, Reflective');
  await a.size(1440, 900);
  await press('#mo-add-group');
  check('a click right after a drag is a click', await a.run(`return $('#mo-new').open`), true);
  await press('#mo-new-cancel');

  step('The same with buttons and keys');
  await press('section[data-id=g5] [data-do=down]');
  check('a group moves down; the cursor stays on its button', [(await cards()).map(c => c.split(':')[0])[1], await focus(), await live()], ['Light heart', 'Move Light heart down', 'Light heart is now group 2 of 5.']);
  await press('section[data-id=g5] [data-do=up]');
  check('and up to the top: the cursor goes to the button that is on', [(await cards())[0].split(':')[0], await focus()], ['Light heart', 'Move Light heart down']);
  await type('section[data-id=g1] input[data-name=en]', '  Sad   heart ');
  await type('section[data-id=g1] input[data-name=ur]', 'غمگین دل');
  check('a group is renamed, in both languages', await a.run(`return [...document.querySelectorAll('section[data-id=g1] input')].map(i => i.value)`), ['Sad heart', 'غمگین دل']);
  await type('section[data-id=g1] input[data-name=en]', ' ');
  check('without a name it keeps the old one', await a.run(`return $('section[data-id=g1] input').value`), 'Sad heart');
  await press(`${card('hopeless')} [data-do=on]`);
  check('a card can be off', [(await cards())[1], await focus()], ['Sad heart: Grieving, Sad, Heartbroken, Hopeless (off), Feeling low, Hurt by words, Wronged', 'Show Hopeless in the app']);
  await openCard('sad');
  check('its box', [await a.text('#mo-title'), await a.text('#mo-where'), await focus()], ['Sad', 'Feelings · Sad heart, number 2 of 7', 'mo-title']);
  await type('#mo-group', 'g3');
  check('another group, at its end', [await a.text('#mo-where'), await live()], ['Feelings · Anger, number 5 of 5', 'Sad is now number 5 of 5 in Anger.']);
  await press('#mo-move [data-step=first]');
  check('first', [await a.text('#mo-where'), await focus()], ['Feelings · Anger, number 1 of 5', 'Later']);
  await press('#mo-move [data-step="1"]');
  check('later', await a.text('#mo-where'), 'Feelings · Anger, number 2 of 5');
  await press('#mo-move [data-step="-1"]');
  check('earlier, at the top: the cursor goes to Later', [await a.text('#mo-where'), await focus()], ['Feelings · Anger, number 1 of 5', 'Later']);
  check('Home: its place now, or another one', await a.run(`return [...$('#mo-homes').options].map(o => o.textContent)`), ['Not on Home', '1', '2, before Lonely', '3, before Grateful', '4, before Angry', '5, the last']);
  await close();
  check('the board follows', (await cards())[3], 'Anger: Sad, Angry, Jealous, Impatient, Exhausted');
  check('the cursor is on its card again', await focus(), /^Sad/);
  await openCard('grieving');
  await type('#mo-homes', '2');
  check('a new Home chip moves the others along', await homes(), ['Home 1 Sad', 'Home 2 Grieving', 'Home 3 Anxious', 'Home 4 Lonely', 'Home 5 Grateful', 'Home 6 Angry']);
  await close();
  await openCard('hopeless');
  check('Home is full: only "Not on Home", and why', [await a.run(`return [...$('#mo-homes').options].map(o => o.textContent)`), await a.shown('#mo-home-full')], [['Not on Home'], true]);
  await close();
  await openCard('sad');
  await type('#mo-homes', '0');
  check('one less: numbered 1 to 5 again', await homes(), ['Home 1 Grieving', 'Home 2 Anxious', 'Home 3 Lonely', 'Home 4 Grateful', 'Home 5 Angry']);
  await type('#mo-en', '<img src=x onerror=alert(1)>');
  check('a name is text, never HTML', await a.text('#mo-title'), '<img src=x onerror=alert(1)>');
  await type('#mo-en', '');
  check('an empty name is not taken', [await a.text('#mo-e-en'), await a.text('#mo-title')], ['Write the English name.', '<img src=x onerror=alert(1)>']);
  await type('#mo-en', 'Sad');
  await close();
  a.quiet('All of this');

  step('Add and remove');
  await press('#mo-add-group');
  await a.until(`$('#mo-new').open`);
  await press('#mo-new-ok');
  check('a group needs both names', [await a.text('#mo-e-new-en'), await a.text('#mo-e-new-ur'), await focus()], ['Write the English name.', 'Write the Urdu name.', 'mo-new-en']);
  await type('#mo-new-en', 'Light heart');
  await type('#mo-new-ur', 'نیا');
  await press('#mo-new-ok');
  check('not one that is there', await a.text('#mo-e-new-en'), 'There is a “Light heart” already.');
  await type('#mo-new-en', 'Testing');
  await press('#mo-new-ok');
  await a.until(`!$('#mo-new').open`);
  check('a new group, at the end, empty', [(await cards()).at(-1), await a.shown('section[data-id=g6] [data-do=drop-group]'), await focus()], ['Testing: ', true, 'English name of the group Testing']);
  await press('section[data-id=g6] [data-do=add-item]');
  await a.until(`$('#mo-new').open`);
  check('a feeling for that group', await a.text('#mo-new-title'), 'Add a feeling to Testing');
  await type('#mo-new-en', '  Feeling   blessed');
  await type('#mo-new-ur', 'خوش نصیب');
  await press('#mo-new-ok');
  await a.until(`$('#mo-box').open`);
  check('its box opens, with nothing in it yet', [await a.text('#mo-where'), await a.shown('#mo-empty'), await a.run(`return $('#mo-box').querySelector('.mo-right').contains(document.activeElement) || document.activeElement.id`)], ['Feelings · Testing, number 1 of 1', true, 'mo-title']);
  await close();
  check('its id comes from the name', await a.run(`return $('section[data-id=g6] .mo-card').dataset.id`), 'feeling-blessed');
  check('a group with something in it cannot be removed', await a.shown('section[data-id=g6] [data-do=drop-group]'), false);
  await openCard('feeling-blessed');
  await press('#mo-remove');
  await a.until(`$('#ask').open`);
  check('removing asks first', await a.text('#ask-title'), 'Remove Feeling blessed?');
  await press('#ask-yes');
  await a.until(`!$('#mo-box').open`);
  check('removed; the cursor is on "Add" in its group', [(await cards()).at(-1), await focus()], ['Testing: ', 'Add a feeling to Testing']);
  await press('section[data-id=g6] [data-do=drop-group]');
  check('an empty group is removed', (await cards()).length, 5);

  step('One moment and its passages');
  await tab('moments');
  check('the moments', [await cards(), await a.text('#mo-sum'), await a.shown('#mo-home')], [start.moments.groups.map(g => `${g.en}: ${start.moments.items.filter(i => i.group === g.id).map(i => i.en).join(', ')}`), '21 moments in 4 groups · 0 of 87 passages checked', false]);
  await a.shot('1440-mood-moments');
  await openCard('in-the-rain');
  await texts();
  check('its passages, with the names of the surahs', await passages(), ['Qaaf 50:9–11', 'Ar-Room 30:48–50', "Al-A'raaf 7:57", 'Al-Waaqia 56:68–70', 'Al-Furqaan 25:48–49']);
  check('the text: Arabic, Urdu, English', await a.run(`return [...$('#mo-passages > li').querySelectorAll('.mo-text p')].map(p => p.textContent)`),
    [[9, 10, 11].map(n => `${ar(50, n)} \u06DD${String(n).replace(/\d/g, d => '٠١٢٣٤٥٦٧٨٩'[d])}`).join(' '), [9, 10, 11].map(n => `(${n}) ${ur(50, n)}`).join(' '), [9, 10, 11].map(n => `(${n}) ${en(50, n)}`).join(' ')]);
  check('where each came from', await a.text('#mo-passages > li .mo-ref small'), 'Picked by hand, and in its QUL topic');
  await a.until(`$('#mo-own-list .mo-sura')`);
  check('its topics', await a.run(`return [...document.querySelectorAll('#mo-topics li')].map(l => l.textContent)`), ['Rain · 44', 'rain · 38']);
  const suggested = () => a.run(`return [...document.querySelectorAll('#mo-own-list .mo-sug')].map(l => l.querySelector('b').textContent + (l.classList.contains('in') ? ' (in)' : ''))`);
  const first = await suggested();
  check('its suggestions: single ayahs, by surah, those in the list marked', [first.length, first.slice(0, 5), first.filter(s => s.endsWith('(in)'))],
    [44, ['Al-Baqara 2:22', 'Al-Baqara 2:163', 'Al-Baqara 2:264', 'Al-Baqara 2:265', 'An-Nisaa 4:102'], ["Al-A'raaf 7:57 (in)", 'Al-Furqaan 25:48 (in)', 'Ar-Room 30:48 (in)', 'Qaaf 50:9 (in)', 'Al-Waaqia 56:69 (in)']]);
  await a.until(`[...document.querySelectorAll('#mo-own-list .mo-sug .mo-en')].slice(0, 3).every(p => /^The meaning/.test(p.textContent))`, 'the text of the first suggestions');
  check('a suggestion shows its text', await a.text('#mo-own-list .mo-sug[data-s="2"][data-a="22"] .mo-en'), en(2, 22));
  await press('#mo-own-list [data-key="2:264-265"]');
  check('neighbours joined into one', [(await suggested()).slice(2, 4), await focus()], [['Al-Baqara 2:264–265', 'An-Nisaa 4:102'], 'Split 2:264–265 into single ayahs']);
  await a.size(1440, 1400);
  await drag('#mo-own-list .mo-sug[data-a="264"] .mo-grip', '#mo-passages > li[data-at="1"]', {y: 0.15});
  check('dragged into the passages, as the second', [(await passages()).slice(0, 3), await live()], [['Qaaf 50:9–11', 'Al-Baqara 2:264–265', 'Ar-Room 30:48–50'], 'Al-Baqara 2:264–265 is added as passage 2 of 6.']);
  check('and marked as in the list', (await suggested())[2], 'Al-Baqara 2:264–265 (in)');
  await press('#mo-own-list .mo-sug[data-a="22"] [data-do=add]');
  check('Add puts it at the end; the cursor goes to the next one', [(await passages()).at(-1), await focus()], ['Al-Baqara 2:22', 'Add Al-Baqara 2:163']);
  await a.size(1440, 900);
  await a.run(`$('#mo-box .mo-left').scrollTop = 1e6`);
  await drag('#mo-passages > li[data-at="6"] .mo-grip', '#mo-box .mo-left', {y: 0.02, hold: true});
  await a.until(`$('#mo-box .mo-left').scrollTop === 0`, 'the list scrolls up by itself while it is held near the top');
  const [px, py] = await a.run(`const r = $('#mo-passages > li[data-at="0"]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + 12]`);
  await mouse('mouseMoved', px, py, 1);
  await mouse('mouseReleased', px, py, 0);
  await sleep(60);
  check('a passage is dragged to the top', (await passages())[0], 'Al-Baqara 2:22');
  check('from its topic', await a.text('#mo-passages > li .mo-ref small'), 'From the QUL topic Rain');

  step('Add by reference');
  for (const [typed, says] of [['abc', /^Write it as surah:ayah/], ['115:1', 'There are 114 surahs.'], ['2:300', 'Al-Baqara has ayahs 1 to 286.'], ['94:8-5', 'The last ayah comes after the first, like 94:5-8.'], ['2:22', 'Al-Baqara 2:22 is in the list already.']]) {
    await type('#mo-ref', typed);
    await a.run(`$('#mo-ref-form').requestSubmit()`);
    check(typed, await a.text('#mo-e-ref'), says);
  }
  await type('#mo-ref', ' 94 : 5 – 8 ');
  await a.run(`$('#mo-ref-form').requestSubmit()`);
  await type('#mo-ref', '2:255');
  await a.run(`$('#mo-ref-form').requestSubmit()`);
  check('added at the end; the field is empty again', [(await passages()).slice(-2), await a.text('#mo-e-ref'), await a.run(`return $('#mo-ref').value`)], [['Ash-Sharh 94:5–8', 'Al-Baqara 2:255'], '', '']);
  check('from', await a.text('#mo-passages > li:last-child .mo-ref small'), 'Added here');

  step('From a topic that was searched for');
  await type('#mo-find', 'patience');
  await a.until(`$('#mo-found .mo-topic')`);
  check('topics by name, the closest first', await a.run(`return [...document.querySelectorAll('#mo-found summary b')].map(b => b.textContent)`), ['Patience', 'patience during', 'Patience in difficult times', 'bear what they say in patience', 'ordered to respond to denial with patience']);
  await a.run(`$('#mo-found .mo-topic').open = true`);
  await a.until(`$('#mo-found .mo-topic .mo-sug')`);
  await press('#mo-found .mo-topic .mo-sug[data-s="2"][data-a="153"] [data-do=add]');
  check('one of its ayahs is added', (await passages()).at(-1), 'Al-Baqara 2:153');
  await press('#mo-found .mo-topic [data-do=use]');
  check('its suggestions are used for this moment from now on', [await a.run(`return [...document.querySelectorAll('#mo-topics li span')].map(s => s.textContent)`), await a.shown('#mo-found .mo-topic .mo-tbar')], [['Rain · 44', 'rain · 38', 'Patience · 87'], false]);
  await press('#mo-topics li:nth-child(2) [data-do=untopic]');
  check('and one less', [await a.run(`return [...document.querySelectorAll('#mo-topics li span')].map(s => s.textContent)`), await focus()], [['Rain · 44', 'Patience · 87'], 'Stop suggesting from the topic Rain']);
  await type('#mo-find', 'zzzz');
  await a.until(`/^No topic/.test($('#mo-found').textContent)`);

  step('Checking a passage');
  await press('#mo-passages > li[data-at="1"] [data-do=ok]');
  check('checked: the card says it, and the count', [(await passages())[1], await a.text('#mo-count'), await focus()], ['Qaaf 50:9–11 ✓', '1 of 10 checked', 'Checked: Qaaf 50:9–11']);
  await a.run(`const t = $('#mo-passages > li[data-at="1"] textarea'); t.focus(); t.value = 'Read together with 50:6. <b>not bold</b>'; t.dispatchEvent(new Event('input', {bubbles: true})); t.dispatchEvent(new Event('change', {bubbles: true}))`);
  check('a note', await a.text('#mo-passages > li[data-at="1"] .mo-note .cnt'), '40 / 200');
  await press('#mo-passages > li[data-at="1"] [data-do=down]');
  check('a passage moves down; the cursor goes with it', [(await passages()).slice(1, 3), await focus()], [['Al-Baqara 2:264–265', 'Qaaf 50:9–11 ✓'], 'Move Qaaf 50:9–11 down']);
  await press('#mo-passages > li[data-at="2"] [data-do=up]');
  await press('#mo-passages > li[data-at="8"] [data-do=range]');
  await type('#mo-passages > li[data-at="8"] .mo-range input', '2:153-154');
  await a.run(`$('#mo-passages > li[data-at="8"] .mo-range').requestSubmit()`);
  check('other ayahs', (await passages())[8], 'Al-Baqara 2:153–154');
  await press('#mo-passages > li[data-at="1"] [data-do=range]');
  await type('#mo-passages > li[data-at="1"] .mo-range input', '50:9-12');
  await a.run(`$('#mo-passages > li[data-at="1"] .mo-range').requestSubmit()`);
  check('other ayahs are not checked any more', [(await passages())[1], await live()], ['Qaaf 50:9–12', 'It is Qaaf 50:9–12 now, and not checked any more.']);
  await press('#mo-passages > li[data-at="1"] [data-do=ok]');
  await press('#mo-passages > li[data-at="7"] [data-do=remove]');
  check('a passage is removed', [(await passages()).slice(6), await focus()], [['Al-Furqaan 25:48–49', 'Al-Baqara 2:153–154', 'Al-Baqara 2:153'], 'Remove Al-Baqara 2:153–154']);
  await texts();
  await a.shot('1440-mood-moment');
  await fits('moment');
  check('the text of each surah was asked for once', asked.filter((s, i) => asked.indexOf(s) !== i), []);
  await close();
  check('its card', await a.text(`${card('in-the-rain')} small`), '1 of 9 checked');
  a.quiet('All of this');

  step('Long passages');
  await tab('feelings');
  await openCard('feeling-low');
  await texts();
  const low = '#mo-passages > li[data-at="1"]';
  check('the bismillah is not part of the first ayah', await a.run(`return $('${low} .mo-ar').textContent.startsWith('${ar(93, 1)} ')`), true);
  check('a long passage shows its beginning', [await a.run(`return $('${low} .mo-en').textContent`), await a.text(`${low} [data-do=all]`)], [`(1) ${en(93, 1)} (2) ${en(93, 2)}`, 'Show all 5 ayahs']);
  await press(`${low} [data-do=all]`);
  check('and all of it', [await a.run(`return $('${low} .mo-en').textContent.split('(').length - 1`), await a.text(`${low} [data-do=all]`)], [5, 'Show less']);
  await close();

  step('Publish');
  await a.click('#mo-publish');
  await a.says(/^Published\. The app’s Mood screen is not out yet/);
  const doc = await raw('board/mood'), kept = await stored('board/mood');
  check('the document: two lists, each groups and items', [Object.keys(doc.fields).sort(), Object.keys(doc.fields.feelings.mapValue.fields).sort()], [['feelings', 'moments'], ['groups', 'items']]);
  const rain = kept.moments.items.find(i => i.id === 'in-the-rain'), sad = kept.feelings.items.find(i => i.id === 'sad');
  check('a moment, exactly the shape the app reads', rain, {id: 'in-the-rain', group: 'g1', en: 'In the rain', ur: 'بارش میں', on: true, topics: [11, 1651], passages: [
    {s: 2, a: 22, b: 22, ok: false, note: '', from: 'QUL topic 11'}, {s: 50, a: 9, b: 12, ok: true, note: 'Read together with 50:6. <b>not bold</b>', from: 'pick, in the QUL topic'},
    {s: 2, a: 264, b: 265, ok: false, note: '', from: 'QUL topic 11'}, ...start.moments.items.find(i => i.id === 'in-the-rain').passages.slice(1),
    {s: 2, a: 153, b: 154, ok: false, note: '', from: 'added'}, {s: 2, a: 153, b: 153, ok: false, note: '', from: 'QUL topic 1651'}]});
  const one = doc.fields.feelings.mapValue.fields.items.arrayValue.values[0].mapValue.fields;
  check('numbers are whole numbers', [one.home, one.passages.arrayValue.values[0].mapValue.fields.s], [{integerValue: String(kept.feelings.items[0].home)}, {integerValue: String(kept.feelings.items[0].passages[0].s)}]);
  check('a feeling, with the changes', sad, {id: 'sad', group: 'g3', en: 'Sad', ur: 'اداس', on: true, home: 0, passages: start.feelings.items.find(i => i.id === 'sad').passages});
  check('the groups in their order, and the items with them', [kept.feelings.groups.map(g => g.en), kept.feelings.items.slice(0, 3).map(i => i.id), kept.feelings.groups[1]], [['Light heart', 'Sad heart', 'Worried', 'Anger', 'Faith and regret'], ['grateful', 'happy', 'peaceful'], {id: 'g1', en: 'Sad heart', ur: 'غمگین دل'}]);
  check('Home numbered 1 to 5', kept.feelings.items.filter(i => i.home).map(i => `${i.home} ${i.id}`).sort(), ['1 grieving', '2 anxious', '3 lonely', '4 grateful', '5 angry']);
  check(`well under 1 MiB: ${Math.round(JSON.stringify(kept).length / 1e3)} KB`, JSON.stringify(kept).length < 100e3);
  const all = [...kept.feelings.items, ...kept.moments.items].flatMap(i => i.passages).length;
  check('state', [await a.text('#mo-state'), all], [`Published1 of ${all} passages checked`, 224]);
  await a.click('#mo-publish');
  await a.says(/^Nothing has changed/);
  const board = await cards();
  await a.go('/mood');
  await a.until(ready);
  check('opened again: what was published', [await cards(), await a.text('#mo-state .pill')], [board, 'Published']);
  await tab('moments');
  await openCard('in-the-rain');
  check('with its passages', (await passages()).slice(0, 3), ['Al-Baqara 2:22', 'Qaaf 50:9–12 ✓', 'Al-Baqara 2:264–265']);
  check('and the note', await a.run(`return $('#mo-passages > li[data-at="1"] textarea').value`), 'Read together with 50:6. <b>not bold</b>');
  await close();
  a.quiet('All of this');

  step('Two windows');
  const b = await Tab.open('/mood');
  await play(b);
  await b.until(ready);
  await b.run(`$('#mo-tabs [data-kind=moments]').click()`);
  await press(`${card('at-night')} [data-do=on]`, b);
  await b.click('#mo-publish');
  await b.says(/^Published/);
  await press(`${card('at-dawn')} [data-do=on]`);
  await a.click('#mo-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', (await stored('board/mood')).moments.items.filter(i => !i.on).map(i => i.id), ['at-night']);
  await a.click('#mood [data-reload]');
  await a.until(`${ready} && $('${card('at-night')}').classList.contains('off')`, 'the latest is here');
  check('the latest, without what was changed here', (await cards())[1], /^Times: At dawn, At night \(off\),/);
  await send('Target.closeTarget', {targetId: b.target});

  step('What the page does not publish');
  const bad = structuredClone(kept);
  bad.feelings.items[0].passages[0] = {s: 2, a: 287, b: 287, ok: false, note: '', from: 'added'};
  await put('board/mood', bad);
  await a.go('/mood');
  await a.until(ready);
  await press(`${card('grateful')} [data-do=on]`);
  await a.click('#mo-publish');
  await a.says(/^Not published yet\. “Grateful” in Feelings: passage 1, 2:287-287, is not in the Quran\.$/);
  check('nothing was written', (await stored('board/mood')).feelings.items[0].on, true);
  await openCard('grateful');
  await press('#mo-passages > li[data-at="0"] [data-do=remove]');
  await close();
  await a.click('#mo-publish');
  await a.says(/^Published/);

  step('Leaving, a finger, the keyboard');
  await press(`${card('grateful')} [data-do=on]`);
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving with changes asks first', a.dialogs.splice(0), ['beforeunload']);
  await a.click('#mo-publish');
  await a.says(/^Published/);
  await a.size(390, 844);
  const [fx, fy, tx, ty] = await a.run(`$('${card('happy')}').scrollIntoView({block: 'center'}); const f = $('${card('happy')} .mo-grip').getBoundingClientRect(), t = $('${card('grateful')}').getBoundingClientRect(); return [f.x + f.width / 2, f.y + f.height / 2, t.x + 10, t.y + t.height / 2]`);
  const finger = (type, x, y) => a.send('Input.dispatchTouchEvent', {type, touchPoints: type === 'touchEnd' ? [] : [{x, y}]});
  await finger('touchStart', fx, fy);
  for (let i = 1; i <= 8; i++) await finger('touchMove', fx + (tx - fx) * i / 8, fy + (ty - fy) * i / 8), await sleep(10);
  await finger('touchEnd');
  await sleep(60);
  check('a finger drags by the handle', (await cards())[0], /^Light heart: Happy, Grateful/);
  await a.size(1440, 900);
  await a.run(`$('#mood h1').focus()`);
  const order = [];
  for (let i = 0; i < 9; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.id || e.textContent.trim().slice(0, 12)) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through the page, with a visible ring', order, ['mo-publish', 'Feelings30', 'Moments21', 'English name of the group Light heart', 'Urdu name of the group Light heart', 'Move Light heart down', 'Happyخوش0 of', 'Show Happy in the app', 'Gratefulشکر ']);
  check('everything that can be used has a name', await a.run(`return [...document.querySelectorAll('#mood input, #mood select, #mood textarea, #mood button')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  await openCard('anxious');
  check('in the box too', await a.run(`return [...document.querySelectorAll('#mo-box input, #mo-box select, #mo-box textarea, #mo-box button')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  await close();
  a.quiet('All of this');
  await drop('board/mood');
  await drop('admins/' + ME);
});

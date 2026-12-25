// Video backgrounds. Makes its own small videos with ffmpeg (brew install ffmpeg), and plays GitHub itself. How to run it: admin/README.md.
import {spawnSync} from 'node:child_process';
import {existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {OUT, Tab, check, drop, put, raw, send, sleep, step, stored, test} from './chrome.mjs';

const ME = 'videos@example.com', DIR = join(OUT, 'files'), HOST = 'https://github.com/someone/something/releases/download/videos-1/';
mkdirSync(DIR, {recursive: true});
const file = name => join(DIR, name);
const make = (name, ...args) => {
  if (existsSync(file(name))) return;
  const r = spawnSync('ffmpeg', ['-loglevel', 'error', '-y', ...args, file(name)], {encoding: 'utf8'});
  if (r.error || r.status) throw new Error(`ffmpeg: ${r.error ?? r.stderr}`);
};
const sea = (size, seconds, rate = 5) => ['-f', 'lavfi', '-i', `testsrc2=size=${size}:rate=${rate}:duration=${seconds}`];
const h264 = ['-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '40', '-pix_fmt', 'yuv420p'];

test(async () => {
  make('good.mp4', ...sea('1080x1920', 3), '-f', 'lavfi', '-i', 'sine=duration=3', ...h264, '-c:a', 'aac', '-shortest');
  make('first.mp4', ...sea('720x1280', 20, 2), ...h264, '-movflags', '+faststart');
  make('lying.mp4', ...sea('1280x720', 2), ...h264);
  make('turned.mp4', '-display_rotation', '90', '-i', file('lying.mp4'), '-c', 'copy');
  make('square.mp4', ...sea('1280x1280', 2), ...h264);
  make('small.mp4', ...sea('540x960', 2), ...h264);
  make('long.mp4', ...sea('720x1280', 25, 2), ...h264);
  make('hevc.mp4', ...sea('720x1280', 1), '-c:v', 'libx265', '-preset', 'ultrafast', '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p', '-x265-params', 'log-level=none');
  make('studio.mp4', ...sea('720x1280', 1), '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv444p');
  make('camera.mov', ...sea('720x1280', 1), ...h264);
  make('pieces.mp4', ...sea('720x1280', 2), ...h264, '-movflags', 'frag_keyframe+empty_moov');
  make('web.webm', ...sea('720x1280', 1), '-c:v', 'libvpx-vp9', '-deadline', 'realtime');
  const good = readFileSync(file('good.mp4')), more = Buffer.alloc(8_100_000 - good.length);
  more.writeUInt32BE(more.length), more.write('free', 4);
  writeFileSync(file('large.mp4'), Buffer.concat([good, more]));
  writeFileSync(file('letter.mp4'), 'Dear Sir or Madam');
  writeFileSync(file('nothing.mp4'), '');

  await drop('board/videos');
  await put('admins/' + ME, {name: 'Test'});
  // The files behind the links. `down`: nothing answers.
  let down = false;
  const links = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: 'https://github.com/*'}, {urlPattern: 'https://nasihun.com/*'}]});
    t.onRequest = ({requestId, request}) => {
      const name = request.url.split('/').pop().split('?')[0], there = !down && existsSync(file(name));
      t.send('Fetch.fulfillRequest', {requestId, responseCode: there ? 200 : 404, responseHeaders: [{name: 'Content-Type', value: 'application/octet-stream'}, {name: 'Content-Disposition', value: 'attachment'}],
        body: (there ? readFileSync(file(name)) : Buffer.from('Not Found')).toString('base64')});
    };
  };
  const ready = `shown('#vi-body') && !$('#app').classList.contains('busy')`;
  const enter = async t => { await links(t); await t.until(`shown('[data-sign-in]')`); await t.signIn(ME); await t.until(ready) };
  const a = await Tab.open('/videos');
  await enter(a);
  const type = (id, v, t = a) => t.run(`const e = $('#vi-${id}'); if (!shown('#vi-${id}')) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(v)};
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur()`);
  const pick = async (name, t = a) => {
    const {root} = await t.send('DOM.getDocument'), {nodeId} = await t.send('DOM.querySelector', {nodeId: root.nodeId, selector: '#vi-file'});
    await t.send('DOM.setFileInputFiles', {nodeId, files: [file(name)]});
    await t.until(`$('#vi-file-name').textContent === '${name}' && $('#vi-file-note').textContent !== 'Checking…'`);
  };
  const note = async () => (await a.text('#vi-file-note')).replaceAll('\u00a0', ' ');
  const wrong = () => a.run(`return [...document.querySelectorAll('#vi-wrong li')].map(e => e.textContent)`);
  const list = (t = a) => t.run(`return [...document.querySelectorAll('#vi-list li')].map(e => e.querySelector('b').textContent + (e.className ? ' ' + e.className : ''))`);
  const press = (n, what, t = a) => t.run(`const b = document.querySelectorAll('#vi-list li')[${n}].querySelector('[data-do=${what}]'); if (b.disabled) throw new Error('disabled'); b.focus(); b.click()`);
  const focus = (t = a) => t.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.tagName`);
  const names = async () => (await stored('board/videos')).items.map(v => v.name);
  const fits = async (what, t = a) => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await t.size(width, 900);
      check(`${what} fits in ${width} px`, await t.run(`return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll('main *')].every(e => !e.getClientRects().length || e.getBoundingClientRect().right <= ${width})`));
      if (width !== 768) await t.shot(`${width}-videos-${what}`);
    }
    await t.size(1440, 900);
  };

  step('No video yet');
  check('state', await a.text('#vi-state'), /^No video yetIn the app: Share, Video, Background$/);
  check('it says what to do', [await a.shown('#vi-none'), await a.shown('#vi-list'), await a.shown('#vi-hint')], [true, false, false]);
  await fits('empty');
  await a.click('#vi-publish');
  await a.says(/^Nothing has changed/);
  await a.click('#vi-add');
  check('an empty form: each mistake is said, the first has the cursor', [await wrong(), await a.text('#vi-e-name'), await a.text('#vi-e-url'), await focus()], [['Choose the file.'], 'Write a name.', 'Write the whole link, starting with https://', 'Choose a video']);
  a.quiet('Up to here');

  step('Files that cannot be used');
  for (const [name, ...says] of [
    ['lying.mp4', /^It is not upright: 1280 × 720\. Choose/], ['square.mp4', /not upright: 1280 × 1280/], ['small.mp4', /too small: 540 × 960\. It needs 720 × 1280/],
    ['long.mp4', /^It is 0:25 long\. Cut it to 20 seconds/], ['large.mp4', /^It is 8\.1 MB\. The most is 8 MB/], ['hevc.mp4', /HEVC \(H\.265\), and old phones cannot play that\. .*HandBrake/],
    ['studio.mp4', /kind of H\.264 that phones cannot play/], ['camera.mov', /not an MP4/], ['web.webm', /not an MP4/], ['letter.mp4', /not an MP4/], ['nothing.mp4', /not an MP4/], ['pieces.mp4', /length cannot be read/],
  ]) {
    await pick(name);
    const got = await wrong();
    check(name, [got.length, says.every((re, i) => re.test(got[i])), await a.shown('#vi-good'), await a.shown('#vi-thumb')], [says.length, true, false, false]);
    if (!says.every((re, i) => re.test(got[i]))) console.log(got);
    if (name === 'hevc.mp4') await a.shot('1440-videos-hevc');
  }
  a.quiet('All of these');

  step('A good file');
  await pick('turned.mp4');
  check('a phone held upright saves a lying video with a note to turn it', [(await note()).slice(0, 17), await wrong()], ['0:02 · 720 × 1280', []]);
  await pick('good.mp4');
  check('what it is', [await note(), await a.shown('#vi-good'), await wrong()], [`0:03 · 1080 × 1920 · ${Math.round(good.length / 1e3)} KB`, true, []]);
  await a.until(`$('#vi-thumb').naturalWidth`);
  check('its picture is upright, 9:16', await a.run(`const i = $('#vi-thumb'); return i.naturalWidth / i.naturalHeight`), 9 / 16);

  step('The link');
  for (const [url, says] of [['github.com/x.mp4', /whole link/], ['http://github.com/x.mp4', /whole link/], ['https://github.com/someone/something/releases/tag/videos-1', /a page on GitHub, not the file/],
    ['https://github.com/someone/something/blob/main/x.mp4', /a page on GitHub/], ['https://github.com/someone/something/releases', /a page on GitHub/],
    ['https://github.com/someone/something/releases/download/untagged-1a2b/x.mp4', /still a draft/],
    ['https://youtu.be/abc123', /YouTube has no link to the file/], ['https://www.youtube.com/shorts/abc123', /YouTube has no link to the file/], ['https://drive.google.com/file/d/abc/view', /a page of Google, not the file/]]) await type('url', url), check(url, await a.text('#vi-e-url'), says);
  await type('url', HOST + 'first.mp4');
  await a.until(`$('#vi-e-url').textContent`);
  check('another video', await a.text('#vi-e-url'), 'This link opens another video: 0:20, 720 × 1280. Yours is 0:03, 1080 × 1920.');
  await type('name', 'Calm sea');
  await a.click('#vi-add');
  await sleep(300);
  check('it cannot be added', [await list(), await focus()], [[], 'vi-url']);
  await type('url', HOST + 'gone.mp4');
  await a.until(`$('#vi-linked').textContent.startsWith('Could')`);
  check('a link the browser cannot check is said, but allowed', [await a.text('#vi-linked'), await a.text('#vi-e-url')], ['Could not be checked. Open the link in a new tab: the video should play or download. If it does, go on.', '']);
  a.noise = a.noise.filter(n => !/404/.test(n)); // Chrome's own line about the answer
  await type('url', `  ${HOST}good.mp4 `);
  await a.until(`$('#vi-linked').classList.contains('ok')`);
  check('the right one', await a.text('#vi-linked'), 'The link works, and it is the same video.');
  await a.click('#vi-how summary');
  await fits('form');
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving now asks first', a.dialogs.splice(0), ['beforeunload']);

  step('Add and publish');
  await a.click('#vi-add');
  await a.says(/^Added at the end of the list/);
  check('on the list, the form is empty, the cursor is on Publish', [await list(), await a.run(`return $('#vi-name').value + $('#vi-url').value + $('#vi-file-name').textContent`), await focus()], [['Calm sea'], 'No file yet', 'vi-publish']);
  check('state', await a.text('#vi-state'), '1 of 1 onChanged here, not published yet');
  check('nothing is public yet', await stored('board/videos'), null);
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/videos"]');
  check('looking at another page keeps it', await list(), ['Calm sea']);
  await a.click('#vi-publish');
  await a.says(/^Published\. People see it/);
  const doc = await raw('board/videos'), one = doc.fields.items.arrayValue.values[0].mapValue.fields, thumb = Buffer.from(one.thumb.bytesValue, 'base64');
  check('the document is exactly the shape the app reads', [Object.keys(doc.fields), Object.fromEntries(Object.entries(one).map(([k, v]) => [k, k === 'id' || k === 'thumb' ? Object.keys(v)[0] : v]))],
    [['items'], {id: 'stringValue', name: {stringValue: 'Calm sea'}, url: {stringValue: HOST + 'good.mp4'}, seconds: {integerValue: '3'}, bytes: {integerValue: String(good.length)}, on: {booleanValue: true}, thumb: 'bytesValue'}]);
  check(`a small WebP picture, ${thumb.length} bytes`, [thumb.length <= 10e3, thumb.toString('latin1', 8, 12)], [true, 'WEBP']);
  writeFileSync(join(OUT, 'board-videos.json'), JSON.stringify(doc));
  check('state', await a.text('#vi-state'), '1 of 1 onIn the app: Share, Video, Background');
  await a.run(`const real = HTMLCanvasElement.prototype.toBlob; HTMLCanvasElement.prototype.toBlob = function (done, type, q) { real.call(this, done, type === 'image/webp' ? 'image/png' : type, q) }`); // Safari cannot write webp
  await pick('first.mp4');
  check('20 seconds are allowed', await wrong(), []);
  await type('name', '<img src=x onerror=alert(1)>');
  await type('url', HOST + 'good.mp4');
  check('the same link twice', await a.text('#vi-e-url'), 'This video is on the list already.');
  down = true;
  await type('url', HOST + 'first.mp4');
  await a.click('#vi-add'); // before the check is done
  await a.says(/^Added/);
  down = false;
  check('text is text, never HTML', await list(), ['Calm sea', '<img src=x onerror=alert(1)>']);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  const two = (await raw('board/videos')).fields.items.arrayValue.values[1].mapValue.fields, jpeg = Buffer.from(two.thumb.bytesValue, 'base64');
  check(`a jpeg where webp is not possible, ${jpeg.length} bytes`, [two.seconds.integerValue, jpeg.length <= 20 * 1024, jpeg.toString('hex', 0, 3)], ['20', true, 'ffd8ff']);
  a.noise = a.noise.filter(n => !/404/.test(n));
  a.quiet('All of this');

  step('Order, on and off, remove');
  const six = ['Dunes at dusk', 'Calm sea', 'Night sky', 'Slow clouds', 'Mountains in mist over the wide valley', 'Rain'];
  const items = six.map((name, i) => ({id: 'v' + i, name, url: HOST + (i ? 'good.mp4' : 'first.mp4') + (i > 1 ? '?' + i : ''), seconds: 12 + i, bytes: 4_600_000 + i * 1e5, on: i < 5, thumb}));
  await put('board/videos', {items});
  await a.go('/videos');
  await a.until(ready);
  check('all there', [await list(), await a.text('#vi-state .pill')], [[...six.slice(0, 5), 'Rain off'], '5 of 6 on']);
  await fits('list');
  await press(1, 'up');
  check('moved up, to the top: the cursor goes along', [(await list()).slice(0, 2), await focus()], [['Calm sea', 'Dunes at dusk'], 'Move Calm sea down']);
  check('and it is said', await a.text('#vi-live'), 'Calm sea is now number 1 of 6.');
  for (const at of [0, 1, 2]) await press(at, 'down');
  check('moved down three times', [(await list()).slice(0, 4), await focus()], [['Dunes at dusk', 'Night sky', 'Slow clouds', 'Calm sea'], 'Move Calm sea down']);
  check('the ends go no further', await a.run(`return [...document.querySelectorAll('.vi-ord :disabled')].map(b => b.ariaLabel)`), ['Move Dunes at dusk up', 'Move Rain down']);
  await press(5, 'on');
  await press(0, 'on');
  check('on and off', [await a.text('#vi-state'), await a.run(`return [...document.querySelectorAll('#vi-list .sw')].map(b => b.ariaChecked)`), await focus()], ['5 of 6 onChanged here, not published yet', ['false', 'true', 'true', 'true', 'true', 'true'], 'Show Dunes at dusk in the app']);
  await press(1, 'remove');
  check('removed: there is a way back, and it has the cursor', [await list(), await focus()], [['Dunes at dusk off', 'Night sky gone', 'Slow clouds', 'Calm sea', 'Mountains in mist over the wide valley', 'Rain'], 'Undo: put Night sky back']);
  for (const width of [1440, 390]) await a.size(width, 900), await a.shot(`${width}-videos-removed`);
  await a.size(1440, 900);
  await press(2, 'up');
  check('the next one moves over the place of a removed one', (await list()).slice(0, 3), ['Slow clouds', 'Dunes at dusk off', 'Night sky gone']);
  await press(2, 'undo');
  check('back', [(await list())[2], await focus()], ['Night sky', 'Remove Night sky']);
  await press(2, 'remove');
  check('still nothing is public', await names(), six);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('published, in this order', [(await stored('board/videos')).items.map(v => v.name + (v.on ? '' : ' off')), await list()], [['Slow clouds', 'Dunes at dusk off', 'Calm sea', 'Mountains in mist over the wide valley', 'Rain'], ['Slow clouds', 'Dunes at dusk off', 'Calm sea', 'Mountains in mist over the wide valley', 'Rain']]);
  check('the pictures are as they were', (await raw('board/videos')).fields.items.arrayValue.values.every(v => v.mapValue.fields.thumb.bytesValue === thumb.toString('base64')));
  await press(0, 'down');
  await press(1, 'up');
  await a.click('#vi-publish');
  await a.says(/^Nothing has changed/);

  step('Play one');
  await press(0, 'play');
  await a.until(`$('#vi-video').videoWidth && $('#vi-video').currentTime > 0`);
  check('it plays from its link', await a.run(`return [$('#vi-play').open, $('#vi-play-name').textContent, $('#vi-video').videoWidth]`), [true, 'Slow clouds', 1080]);
  for (const width of [1440, 390]) await a.size(width, 844), await a.shot(`${width}-videos-play`);
  await a.size(1440, 900);
  await a.click('#vi-close');
  await a.until(`!$('#vi-play').open && !$('#vi-video').hasAttribute('src')`, 'closed, and it stops');
  check('the cursor is where it was', await focus(), 'Play Slow clouds');
  down = true;
  await a.run(`$('#vi-list [data-do=play]').click()`);
  await a.until(`$('#vi-e-play').textContent`);
  check('a file that is gone', await a.text('#vi-e-play'), /does not play from its link/);
  await a.run('history.back()');
  await a.until(`!$('#vi-play').open`, 'the way back closes it');
  down = false;
  a.noise = a.noise.filter(n => !/404/.test(n));
  await a.go('/videos');
  await a.until(ready);

  step('Two windows');
  const b = await Tab.open('/videos');
  await b.until(ready);
  await press(0, 'on', b);
  await b.click('#vi-publish');
  await b.says(/^Published/);
  await press(4, 'remove');
  await a.click('#vi-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', (await stored('board/videos')).items.map(v => v.on), [false, false, true, true, true]);
  await a.click('#videos [data-reload]');
  await a.until(`${ready} && document.querySelectorAll('#vi-list li:not(.gone)').length === 5`);
  check('the latest is here', await a.text('#vi-state'), '3 of 5 onIn the app: Share, Video, Background');
  await send('Target.closeTarget', {targetId: b.target});

  step('A full list, and one that is not right');
  const full = Array.from({length: 24}, (_, i) => ({...items[1], id: 'f' + i, name: 'ک'.repeat(40), url: `https://nasihun.com/${'x'.repeat(470)}/${i}`, seconds: 20, bytes: 8e6, thumb: Buffer.concat([thumb, Buffer.alloc(20 * 1024 - thumb.length)])}));
  await put('board/videos', {items: full});
  await a.go('/videos');
  await a.until(ready);
  await press(0, 'down');
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('24 at their largest are written', (await stored('board/videos')).items.map(v => v.id).slice(0, 2), ['f1', 'f0']);
  await a.click('#vi-add');
  await a.says(/^The list is full: 24 is the most/);
  await put('board/videos', {items: [{...items[0], seconds: 21}, items[1]]});
  await a.go('/videos');
  await a.until(ready);
  await press(0, 'down');
  await a.click('#vi-publish');
  await a.says(/^“Dunes at dusk” is not complete/);
  await press(1, 'remove');
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('without it, the rest is fine', await names(), ['Calm sea']);
  await press(0, 'remove');
  await a.click('#vi-publish');
  await a.says(/No video is on, so the app shows only its colours/);
  check('the last one can go too', [await stored('board/videos'), await a.shown('#vi-none')], [{items: []}, true]);
  a.quiet('All of this');

  step('When it does not work, and the keyboard');
  await put('board/videos', {items: items.slice(0, 2)});
  await a.go('/videos');
  await a.until(ready);
  await press(0, 'on');
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#vi-publish');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await drop('admins/' + ME);
  await a.click('#vi-publish');
  await a.says(/^Not allowed/);
  await put('admins/' + ME, {name: 'Test'});
  check('what was changed is still here, nothing was written', [await list(), (await stored('board/videos')).items[0].on], [['Dunes at dusk off', 'Calm sea'], true]);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  await a.run(`$('#videos h1').focus()`);
  const order = [];
  for (let i = 0; i < 14; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.id || e.tagName) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order, ['vi-publish', 'Move Dunes at dusk down', 'Play Dunes at dusk', 'Show Dunes at dusk in the app', 'Remove Dunes at dusk',
    'Move Calm sea up', 'Play Calm sea', 'Show Calm sea in the app', 'Remove Calm sea', 'Choose a video', 'vi-name', 'vi-url', 'SUMMARY', 'vi-add']);
  check('everything that can be used has a name', await a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  await drop('board/videos');
  await drop('admins/' + ME);
});

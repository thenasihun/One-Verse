// Video backgrounds. Makes its own small videos with ffmpeg (brew install ffmpeg), and plays the websites itself. How to run it: admin/README.md.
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
  make('first.mp4', ...sea('720x1280', 30, 2), ...h264, '-movflags', '+faststart');
  make('lying.mp4', ...sea('1280x720', 2), ...h264);
  make('turned.mp4', '-display_rotation', '90', '-i', file('lying.mp4'), '-c', 'copy');
  make('square.mp4', ...sea('1280x1280', 2), ...h264);
  make('small.mp4', ...sea('540x960', 2), ...h264);
  make('long.mp4', ...sea('720x1280', 35, 2), ...h264);
  make('hevc.mp4', ...sea('720x1280', 1), '-c:v', 'libx265', '-preset', 'ultrafast', '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p', '-x265-params', 'log-level=none');
  make('studio.mp4', ...sea('720x1280', 1), '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv444p');
  make('camera.mov', ...sea('720x1280', 1), ...h264);
  make('pieces.mp4', ...sea('720x1280', 2), ...h264, '-movflags', 'frag_keyframe+empty_moov');
  make('web.webm', ...sea('720x1280', 1), '-c:v', 'libvpx-vp9', '-deadline', 'realtime');
  make('dark.mp4', '-f', 'lavfi', '-i', 'color=0x101018:size=720x1280:rate=5:duration=2', '-vf', 'drawbox=0:ih*0.86:iw:ih*0.14:white:fill', ...h264);
  make('small.jpg', ...sea('270x480', 1), '-frames:v', '1');
  const good = readFileSync(file('good.mp4')), more = Buffer.alloc(8_100_000 - good.length);
  more.writeUInt32BE(more.length), more.write('free', 4);
  writeFileSync(file('large.mp4'), Buffer.concat([good, more]));
  writeFileSync(file('letter.mp4'), 'Dear Sir or Madam');
  writeFileSync(file('nothing.mp4'), '');

  await drop('board/videos');
  await put('admins/' + ME, {name: 'Test'});
  // Our own website, as tool/videos/site.mjs makes it, and the files behind other links. `down`: nothing answers.
  const OURS = 'https://nasihun-one-verse-videos.web.app/', jpeg = readFileSync(file('small.jpg'));
  const fit = (place = 'top', ink = 'dark', shade = 0) => Object.fromEntries(['story', 'post', 'square', 'wide'].map(s => [s, {place: ['story', 'post'].includes(s) ? place : 'middle', ink, shade, head: 'light', foot: 'dark'}]));
  const ours = [['mist', 'Mountains in mist', 'Mountains'], ['lake', 'Crystal lake', 'Mountains'], ['clouds', 'Slow clouds', 'Sky'], ['sea', 'Calm sea', 'Water'], ['rain', 'Rain', 'Water']]
    .map(([id, name, group], i) => ({id, name, url: `${OURS}${id}-1.mp4`, seconds: 12 + i, bytes: 4_600_000 + i * 1e5, picture: `${id}-p1`, group, loops: i > 0, fit: fit()}));
  let stock = ours, down = false, noPictures = false;
  const links = async t => {
    await t.send('Fetch.enable', {patterns: [{urlPattern: 'https://github.com/*'}, {urlPattern: 'https://nasihun.com/*'}, {urlPattern: OURS + '*'}]});
    t.onRequest = ({requestId, request}) => {
      const name = request.url.split('/').pop().split('?')[0], mine = request.url.startsWith(OURS);
      const body = down ? null : name === 'list.json' ? stock && JSON.stringify(stock) : name.endsWith('.jpg') ? !noPictures && jpeg : mine ? readFileSync(file('good.mp4')) : existsSync(file(name)) && readFileSync(file(name));
      t.send('Fetch.fulfillRequest', {requestId, responseCode: body ? 200 : 404, responseHeaders: [{name: 'Access-Control-Allow-Origin', value: '*'}, {name: 'Content-Type', value: 'application/octet-stream'}],
        body: Buffer.from(body || 'Not Found').toString('base64')});
    };
  };
  const ready = `shown('#vi-body') && !$('#app').classList.contains('busy')`;
  const enter = async t => { await links(t); await t.until(`shown('[data-sign-in]')`); await t.signIn(ME); await t.until(ready) };
  const again = async t => { await t.go('/videos'); await t.until(ready) };
  const a = await Tab.open('/videos');
  await enter(a);
  const type = (id, v, t = a) => t.run(`const e = $('#vi-${id}'); if (!shown('#vi-${id}')) throw new Error('not on the screen'); e.focus(); e.value = ${JSON.stringify(v)};
    e.dispatchEvent(new Event('input', {bubbles: true})); e.dispatchEvent(new Event('change', {bubbles: true})); e.blur()`);
  const pick = async (name, t = a) => {
    const {root} = await t.send('DOM.getDocument'), {nodeId} = await t.send('DOM.querySelector', {nodeId: root.nodeId, selector: '#vi-file'});
    await t.send('DOM.setFileInputFiles', {nodeId, files: [file(name)]});
    await t.until(`$('#vi-file-name').textContent === '${name}' && !/…$/.test($('#vi-file-note').textContent)`);
  };
  const note = async () => (await a.text('#vi-file-note')).replaceAll('\u00a0', ' ');
  const wrong = () => a.run(`return [...document.querySelectorAll('#vi-wrong li')].map(e => e.textContent)`);
  // "Mountains: Mountains in mist, Crystal lake (off)" for each group
  const list = (t = a) => t.run(`return [...document.querySelectorAll('#vi-list section')].map(s => s.querySelector('input').value + ': ' + [...s.querySelectorAll('li')].map(e => e.querySelector('b').textContent + (e.className ? ' (' + e.className + ')' : '')).join(', '))`);
  const press = (id, what, t = a) => t.run(`const b = $('[data-id="${id}"] [data-do=${what}]'); b.focus(); b.click()`);
  const group = (g, what) => a.run(`const b = $('section[data-group="${g}"] [data-do=${what}]'); if (b.disabled) throw new Error('disabled'); b.focus(); b.click()`);
  const focus = (t = a) => t.run(`const e = document.activeElement; return e.ariaLabel || e.id || e.tagName`);
  const kept = async () => (await stored('board/videos')).items.map(v => v.name + (v.on ? '' : ' off'));
  const knobs = () => a.run(`const is = id => $('#vi-' + id + ' [aria-pressed=true]').dataset.is; return [is('place'), is('ink'), Number($('#vi-shade').value), is('head'), is('foot')]`);
  const closed = async () => { await a.until(`!$('#vi-box').open`); await sleep(50) }; // its event comes a moment later
  const fits = async (what, t = a) => {
    for (const width of [1440, 1024, 768, 390, 360]) {
      await t.size(width, 900);
      check(`${what} fits in ${width} px`, await t.run(`const box = $('#vi-box').open ? '#vi-box *' : '#videos *'; return document.documentElement.scrollWidth <= ${width} && [...document.querySelectorAll(box)].every(e => !e.getClientRects().length || e.closest('.vc, #vi-chips') || e.getBoundingClientRect().right <= ${width})`));
      if (width !== 768) await t.shot(`${width}-videos-${what}`);
    }
    await t.size(1440, 900);
  };

  step('No video yet, our own on offer');
  await a.until(`shown('#vi-ready')`);
  check('state', await a.text('#vi-state'), /^No video yetIn the app: Share, Video, Background$/);
  check('it says what to do', [await a.shown('#vi-none'), await a.shown('#vi-chips'), await a.shown('#vi-hint')], [true, false, false]);
  check('the offer', [await a.text('#vi-ready b'), await a.text('#vi-ready button')], ['5 videos from our hosting are not on the list', 'Add all 5']);
  await fits('empty');
  await a.click('#vi-publish');
  await a.says(/^Nothing has changed/);
  noPictures = true;
  await a.click('#vi-ready button');
  await a.says(/^No answer/);
  check('without the pictures nothing is added', await list(), []);
  noPictures = false;
  await a.click('#vi-ready button');
  await a.says(/^5 videos added\. Look through them/);
  check('all of them, in their groups', await list(), ['Mountains: Mountains in mist, Crystal lake', 'Sky: Slow clouds', 'Water: Calm sea, Rain']);
  check('the offer is gone; the groups can be chosen', [await a.shown('#vi-ready'), await a.text('#vi-chips')], [false, 'All5Mountains2Sky1Water2']);
  check('nothing is public yet', [await a.text('#vi-state'), await stored('board/videos')], ['5 of 5 onChanged here, not published yet', null]);
  await a.click('nav a[href="/update"]');
  await a.click('nav a[href="/videos"]');
  check('looking at another page keeps it', (await list()).length, 3);
  await a.click('#vi-publish');
  await a.says(/^Published\. People see it/);
  const doc = await raw('board/videos'), one = doc.fields.items.arrayValue.values[1].mapValue.fields;
  check('the document is exactly the shape the app reads', [Object.keys(doc.fields), one], [['items'], {id: {stringValue: 'lake'}, name: {stringValue: 'Crystal lake'}, url: {stringValue: OURS + 'lake-1.mp4'}, seconds: {integerValue: '13'}, bytes: {integerValue: '4700000'}, on: {booleanValue: true},
    picture: {stringValue: 'lake-p1'}, group: {stringValue: 'Mountains'}, loops: {booleanValue: true}, fit: one.fit}]);
  check('with the place for the text', (await stored('board/videos')).items[1].fit, fit());
  const kinds = await raw('pictures/lake-p1');
  check('its picture is a document of its own', [kinds.fields.type, kinds.fields.data.bytesValue === jpeg.toString('base64')], [{stringValue: 'image/jpeg'}, true]);
  writeFileSync(join(OUT, 'board-videos.json'), JSON.stringify(doc));
  check('state', await a.text('#vi-state'), '5 of 5 onIn the app: Share, Video, Background');
  noPictures = true; // from now on they come from the database
  a.noise = a.noise.filter(n => !/404/.test(n)); // Chrome's own line about the answer
  await again(a);
  await a.until(`[...document.querySelectorAll('#vi-list img')].every(i => i.naturalWidth)`, 'all pictures');
  check('opened again: all there', await list(), ['Mountains: Mountains in mist, Crystal lake', 'Sky: Slow clouds', 'Water: Calm sea, Rain']);
  await fits('list');
  a.quiet('Up to here');

  step('Groups');
  await a.click('#vi-chips [data-group=Water]');
  check('one group', [await list(), await focus()], [['Water: Calm sea, Rain'], 'BUTTON']);
  await a.click('#vi-chips [data-group=""]');
  await group('Water', 'up');
  check('a group moves up', [(await list()).map(s => s.split(':')[0]), await focus(), await a.text('#vi-live')], [['Mountains', 'Water', 'Sky'], 'Move Water up', 'Water is now group 2 of 3.']);
  await group('Water', 'up');
  check('to the top: the cursor goes along', [(await list())[0], await focus()], ['Water: Calm sea, Rain', 'Move Water down']);
  check('the ends go no further', await a.run(`return [...document.querySelectorAll('.vi-gh :disabled')].map(b => b.ariaLabel)`), ['Move Water up', 'Move Sky down']);
  const rename = (old, name) => a.run(`const e = $('section[data-group="${old}"] input'); e.focus(); e.value = ${JSON.stringify(name)}; e.dispatchEvent(new Event('change', {bubbles: true}))`);
  await a.run(`const e = $('section[data-group=Sky] input'); e.focus(); e.setSelectionRange(3, 3)`);
  for (const type of ['keyDown', 'keyUp']) await a.send('Input.dispatchKeyEvent', {type, key: 's', code: 'KeyS', text: type === 'keyDown' ? 's' : undefined, windowsVirtualKeyCode: 83});
  await a.key('Enter');
  check('typed with real keys, and Enter ends it', [(await list())[2], await a.run(`return document.activeElement.matches('input')`)], ['Skys: Slow clouds', false]);
  await a.run(`const e = $('section[data-group=Skys] input'); e.value = 'Sky'; e.dispatchEvent(new Event('change', {bubbles: true}))`);
  await rename('Water', '  Sea and   rain ');
  check('a new name', (await list())[0], 'Sea and rain: Calm sea, Rain');
  await rename('Sky', '  ');
  check('no name: the old one stays', (await list())[2], 'Sky: Slow clouds');
  await rename('Sky', 'Mountains');
  check('the name of another group: they become one', await list(), ['Sea and rain: Calm sea, Rain', 'Mountains: Mountains in mist, Crystal lake, Slow clouds']);

  step('One video');
  await press('lake', 'open');
  check('its box', [await a.text('#vi-title'), await a.text('#vi-about'), await focus(), await a.shown('#vi-file-part'), await a.shown('#vi-close')], ['Change this video', '0:13 · 4.7 MB · number 2 of 3 in Mountains', 'vi-title', false, false]);
  check('what is measured, for a story', [await knobs(), await a.run(`return $('#vi-card').className`)], [['top', 'dark', 0, 'light', 'dark'], 'story top ink-dark head-light foot-dark']);
  await fits('box');
  await a.click('#vi-size [data-is=wide]');
  check('and for a wide card', [(await knobs())[0], await a.run(`const r = $('#vi-card').getBoundingClientRect(); return Math.round(r.width / r.height * 100)`)], ['middle', 178]);
  check('the passage fits between the name and the credits', await a.run(`const b = s => $(s).getBoundingClientRect(); return b('.vc-text').top >= b('.vc-head').bottom - 1 && b('.vc-text').bottom <= b('.vc-foot').top + 1`));
  await a.click('#vi-size [data-is=story]');
  await a.click('#vi-place [data-is=bottom]');
  await a.click('#vi-ink [data-is=light]');
  await a.click('#vi-foot [data-is=light]');
  await a.run(`const r = $('#vi-shade'); r.value = 46; r.dispatchEvent(new Event('input', {bubbles: true}))`);
  check('changed by hand: the card follows', [await knobs(), await a.run(`return [$('#vi-card').className, $('#vi-card').style.getPropertyValue('--veil')]`), await a.text('#vi-much')], [['bottom', 'light', 46, 'light', 'light'], ['story bottom ink-light head-light foot-light', '0.46'], '46%']);
  await a.shot('1440-videos-by-hand');
  await type('name', '   ');
  check('a name is needed', await a.text('#vi-e-name'), 'Write a name.');
  await type('name', '<img src=x onerror=alert(1)>');
  await a.click('#vi-loops');
  await a.click('#vi-move [data-step=first]');
  check('first of its group', [await a.text('#vi-about'), await a.text('#vi-live')], ['0:13 · 4.7 MB · number 1 of 3 in Mountains', '<img src=x onerror=alert(1)> is now number 1 of 3.']);
  await a.click('#vi-move [data-step="1"]');
  check('one later', await a.text('#vi-about'), /number 2 of 3/);
  await a.click('#vi-play');
  await a.until(`$('#vi-video').videoWidth && $('#vi-video').currentTime > 0`);
  check('it plays from its link', [await a.run(`return $('#vi-video').videoWidth`), await a.text('#vi-play')], [1080, 'Stop']);
  await a.click('#vi-play');
  check('and stops', await a.run(`return [$('#vi-video').hidden, $('#vi-video').hasAttribute('src')]`), [true, false]);
  down = true;
  await a.click('#vi-play');
  await a.until(`$('#vi-e-play').textContent`);
  check('a file that is gone', await a.text('#vi-e-play'), /does not play from its link/);
  down = false;
  await a.click('#vi-done');
  await closed();
  check('text is text, never HTML; the cursor is where it was', [(await list())[1], await focus()], ['Mountains: Mountains in mist, <img src=x onerror=alert(1)>, Slow clouds', 'Change <img src=x onerror=alert(1)>']);
  await press('rain', 'open');
  await type('group', 'Sky');
  check('another group: it is the last there', await a.text('#vi-about'), /number 1 of 1 in Sky$/);
  await a.run('history.back()');
  await closed();
  await a.run('history.forward()');
  await a.until(ready);
  await press('sea', 'on');
  check('off', [await a.text('#vi-state'), await focus()], ['4 of 5 onChanged here, not published yet', 'Show Calm sea in the app']);
  await press('mist', 'open');
  await a.click('#vi-remove');
  await closed();
  check('removed: there is a way back, and it has the cursor', [await list(), await focus()], [['Sea and rain: Calm sea (off)', 'Mountains: Mountains in mist (gone), <img src=x onerror=alert(1)>, Slow clouds', 'Sky: Rain'], 'Undo: put Mountains in mist back']);
  for (const width of [1440, 390]) await a.size(width, 900), await a.shot(`${width}-videos-removed`);
  await a.size(1440, 900);
  await press('mist', 'undo');
  check('back', await focus(), 'Change Mountains in mist');
  await press('mist', 'open');
  await a.click('#vi-remove');
  await closed();
  check('still nothing is public', await kept(), ['Mountains in mist', 'Crystal lake', 'Slow clouds', 'Calm sea', 'Rain']);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  const lake = (await stored('board/videos')).items[1];
  check('published, in this order', await kept(), ['Calm sea off', '<img src=x onerror=alert(1)>', 'Slow clouds', 'Rain']);
  check('with all that was changed, and only that', lake, {...ours[1], name: '<img src=x onerror=alert(1)>', on: true, loops: false, fit: {...fit(), story: {place: 'bottom', ink: 'light', shade: 0.46, head: 'light', foot: 'light'}}});
  check('the picture of the removed one is gone, the others are not', [await stored('pictures/mist-p1'), !!await stored('pictures/lake-p1')], [null, true]);
  await a.click('#vi-publish');
  await a.says(/^Nothing has changed/);

  step('A newer file from our hosting');
  a.noise = a.noise.filter(n => !/404/.test(n));
  stock = ours.map(v => v.id === 'lake' ? {...v, url: OURS + 'lake-2.mp4', bytes: 5e6, picture: 'lake-p2', name: 'Lake', fit: fit('middle', 'light', 0.3)} : v);
  noPictures = false;
  await again(a);
  await a.until(`shown('#vi-ready')`);
  check('one that was removed, and one that is newer', [await a.text('#vi-ready b'), await a.text('#vi-ready button')], ['1 video from our hosting is not on the list, 1 video has a newer version', 'Add it']);
  await a.click('#vi-ready button');
  await a.says(/^1 video added, 1 video brought up to date/);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  const swapped = (await stored('board/videos')).items.find(v => v.id === 'lake');
  check('the new file, with the name and group from here', swapped, {...stock[1], name: '<img src=x onerror=alert(1)>', on: true});
  check('and the old picture is gone', [await stored('pictures/lake-p1'), !!await stored('pictures/lake-p2'), !!await stored('pictures/mist-p1')], [null, true, true]);

  stock = stock.map(v => ({...v, before: [v.fit], fit: fit('bottom', 'light', 0.5)}));
  await press('rain', 'open');
  await a.click('#vi-place [data-is=middle]');
  await a.click('#vi-done');
  await closed();
  await a.click('#vi-publish');
  await a.says(/^Published/);
  await again(a);
  await a.until(`shown('#vi-ready')`);
  check('the text was measured again: all but the one that was set by hand', [await a.text('#vi-ready b'), await a.text('#vi-ready button')], ['4 videos have a newer version', 'Take the newer']);
  await a.click('#vi-ready button');
  await a.says(/^4 videos brought up to date/);
  check('nothing more is offered', await a.shown('#vi-ready'), false);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('the newer text, and what was set by hand', (await stored('board/videos')).items.map(v => [v.id, v.fit.story.place]).sort(), [['clouds', 'bottom'], ['lake', 'bottom'], ['mist', 'bottom'], ['rain', 'middle'], ['sea', 'bottom']]);

  step('Add one: files that cannot be used');
  await a.click('#vi-new');
  check('its box', [await a.text('#vi-title'), await focus(), await a.shown('#vi-remove'), await a.shown('#vi-move')], ['Add a video', 'Choose a video', false, false]);
  await a.click('#vi-done');
  check('an empty form: each mistake is said, the first has the cursor', [await wrong(), await a.text('#vi-e-name'), await a.text('#vi-e-group'), await a.text('#vi-e-url'), await focus()], [['Choose the file.'], 'Write a name.', 'Write a group, for example Sky.', 'Write the whole link, starting with https://', 'Choose a video']);
  await fits('add');
  for (const [name, ...says] of [
    ['lying.mp4', /^It is not upright: 1280 × 720\. Choose/], ['square.mp4', /not upright: 1280 × 1280/], ['small.mp4', /too small: 540 × 960\. It needs 720 × 1280/],
    ['long.mp4', /^It is 0:35 long\. Cut it to 30 seconds/], ['large.mp4', /^It is 8\.1 MB\. The most is 8 MB/], ['hevc.mp4', /HEVC \(H\.265\), and old phones cannot play that\. .*HandBrake/],
    ['studio.mp4', /kind of H\.264 that phones cannot play/], ['camera.mov', /not an MP4/], ['web.webm', /not an MP4/], ['letter.mp4', /not an MP4/], ['nothing.mp4', /not an MP4/], ['pieces.mp4', /length cannot be read/],
  ]) {
    await pick(name);
    const got = await wrong();
    check(name, [got.length, says.every((re, i) => re.test(got[i])), await a.shown('#vi-good'), await a.shown('#vi-back')], [says.length, true, false, false]);
    if (!says.every((re, i) => re.test(got[i]))) console.log(got);
  }
  a.quiet('All of these');

  step('A good file');
  await pick('turned.mp4');
  check('a phone held upright saves a lying video with a note to turn it', [(await note()).slice(0, 17), await wrong()], ['0:02 · 720 × 1280', []]);
  await pick('dark.mp4');
  check('dark, with a bright foot: light text, and only the credits are dark', await knobs(), ['middle', 'light', 0, 'light', 'dark']);
  check('it does not move, so it repeats by itself', await a.run(`return $('#vi-loops').ariaChecked`), 'true');
  await pick('good.mp4');
  check('what it is', [await note(), await a.shown('#vi-good'), await wrong()], [`0:03 · 1080 × 1920 · ${Math.round(good.length / 1e3)} KB`, true, []]);
  await a.until(`$('#vi-back').naturalWidth`);
  check('its picture is upright, 9:16; its end is not its beginning', await a.run(`const i = $('#vi-back'); return [i.naturalWidth / i.naturalHeight, $('#vi-loops').ariaChecked]`), [9 / 16, 'false']);
  await a.click('#vi-play');
  await a.until(`$('#vi-video').currentTime > 0`, 'the file on this computer plays');

  step('The link');
  for (const [url, says] of [['github.com/x.mp4', /whole link/], ['http://github.com/x.mp4', /whole link/], ['https://github.com/someone/something/releases/tag/videos-1', /a page on GitHub, not the file/],
    ['https://github.com/someone/something/blob/main/x.mp4', /a page on GitHub/], ['https://github.com/someone/something/releases', /a page on GitHub/],
    ['https://github.com/someone/something/releases/download/untagged-1a2b/x.mp4', /still a draft/],
    ['https://youtu.be/abc123', /YouTube has no link to the file/], ['https://www.youtube.com/shorts/abc123', /YouTube has no link to the file/], ['https://drive.google.com/file/d/abc/view', /a page of Google, not the file/],
    [OURS + 'sea-1.mp4', /on the list already/]]) await type('url', url), check(url, await a.text('#vi-e-url'), says);
  await type('url', HOST + 'first.mp4');
  await a.until(`$('#vi-e-url').textContent`);
  check('another video', await a.text('#vi-e-url'), 'This link opens another video: 0:30, 720 × 1280. Yours is 0:03, 1080 × 1920.');
  await type('name', 'Test picture');
  await type('group', ' Sky ');
  await a.click('#vi-done');
  await sleep(300);
  check('it cannot be added', [await a.run(`return $('#vi-box').open`), await focus()], [true, 'vi-url']);
  await type('url', HOST + 'gone.mp4');
  await a.until(`$('#vi-linked').textContent.startsWith('Could')`);
  check('a link the browser cannot check is said, but allowed', [await a.text('#vi-linked'), await a.text('#vi-e-url')], ['Could not be checked. Open the link in a new tab: the video should play or download. If it does, go on.', '']);
  a.noise = a.noise.filter(n => !/404/.test(n));
  await type('url', `  ${HOST}good.mp4 `);
  await a.until(`$('#vi-linked').classList.contains('ok')`);
  check('the right one', await a.text('#vi-linked'), 'The link works, and it is the same video.');
  a.send('Page.reload').catch(() => {});
  for (let i = 0; i < 50 && !a.dialogs.length; i++) await sleep(100);
  check('leaving now asks first', a.dialogs.splice(0), ['beforeunload']);
  await a.run(`const real = HTMLCanvasElement.prototype.toBlob; window.safari = HTMLCanvasElement.prototype.toBlob = function (done, type, q) { real.call(this, done, type === 'image/webp' ? 'image/png' : type, q) }`); // Safari cannot write webp
  await a.click('#vi-done');
  await a.says(/^Added at the end of Sky/);
  check('on the list, the cursor is on Publish', [(await list())[2], await focus()], ['Sky: Rain, Test picture', 'vi-publish']);
  await a.click('#vi-new');
  await pick('first.mp4');
  check('30 seconds are allowed; the box is empty again', [await wrong(), await a.run(`return $('#vi-name').value + $('#vi-group').value + $('#vi-url').value`)], [[], '']);
  await type('name', 'Second');
  await type('group', 'Test');
  down = true;
  await type('url', HOST + 'first.mp4');
  await a.click('#vi-done'); // before the check is done
  await a.says(/^Added/);
  down = false;
  await a.click('#vi-publish');
  await a.says(/^Published/);
  const added = (await stored('board/videos')).items.slice(-2), shots = await Promise.all(added.map(v => raw('pictures/' + v.picture))), bytes = shots.map(s => Buffer.from(s.fields.data.bytesValue, 'base64'));
  check('both are complete', added.map(v => [v.name, v.group, v.url, v.seconds, v.on, v.loops, Object.keys(v.fit).length]), [['Test picture', 'Sky', HOST + 'good.mp4', 3, true, false, 4], ['Second', 'Test', HOST + 'first.mp4', 30, true, false, 4]]);
  check(`a small WebP picture, ${bytes[0].length} bytes, and a JPEG where WebP is not possible, ${bytes[1].length}`, [bytes.every(b => b.length <= 60e3), shots.map(s => s.fields.type.stringValue), bytes[0].toString('latin1', 8, 12), bytes[1].toString('hex', 0, 3)], [true, ['image/webp', 'image/jpeg'], 'WEBP', 'ffd8ff']);
  a.noise = a.noise.filter(n => !/404/.test(n));
  await a.click('#vi-new');
  await a.click('#vi-close');
  await closed();
  check('closed without adding', [await focus(), await a.text('#vi-state .pill')], ['vi-new', '6 of 7 on']);
  await press('sea', 'open');
  await a.click('#vi-done');
  await a.click('#vi-new'); // at once
  await sleep(300);
  await pick('good.mp4');
  check('one box right after another', [await a.shown('#vi-good'), await a.text('#vi-title')], [true, 'Add a video']);
  await a.click('#vi-close');
  a.quiet('All of this');

  step('Two windows');
  await again(a);
  const b = await Tab.open('/videos');
  await links(b);
  await b.until(ready);
  await press('sea', 'on', b);
  await b.click('#vi-publish');
  await b.says(/^Published/);
  await press('rain', 'on');
  await a.click('#vi-publish');
  await a.says(/changed somewhere else/);
  check('nothing is overwritten', (await kept()).filter(n => / off$/.test(n)), []);
  await a.click('#videos [data-reload]');
  await a.until(`${ready} && $('#vi-state .pill').textContent === '7 of 7 on'`, 'the latest is here');
  await send('Target.closeTarget', {targetId: b.target});

  step('A full list, one that is not right, and an old one');
  stock = null; // our hosting does not answer
  const full = Array.from({length: 100}, (_, i) => ({...swapped, id: 'f' + i, name: 'ک'.repeat(40), group: i < 50 ? 'ک'.repeat(20) : 'Sky', url: `https://nasihun.com/${'x'.repeat(470)}/${i}`, seconds: 30, bytes: 8e6}));
  await put('board/videos', {items: full});
  await again(a);
  await press('f0', 'on');
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('100 at their largest are written', [(await stored('board/videos')).items.length, await a.shown('#vi-ready')], [100, false]);
  await fits('full');
  await a.click('#vi-new');
  await a.says(/^The list is full: 100 is the most/);
  await put('board/videos', {items: [{...swapped, id: 'odd', name: 'Dunes', seconds: 31}, {...swapped, id: 'bare', name: 'No fit', fit: undefined}].map(v => JSON.parse(JSON.stringify(v)))});
  await again(a);
  await press('odd', 'on');
  await a.click('#vi-publish');
  await a.says(/^“Dunes” is not complete/);
  await press('odd', 'open');
  await a.click('#vi-remove');
  await closed();
  await press('bare', 'open');
  check('without a place for the text', [await a.shown('#vi-nofit'), await a.shown('#vi-knobs'), await a.run(`return $('#vi-card').className`)], [true, false, 'story middle ink-light head-light foot-light plain']);
  await a.shot('1440-videos-nofit');
  await a.click('#vi-set');
  check('it can be set by hand', [await knobs(), await a.shown('#vi-nofit')], [['middle', 'light', 50, 'light', 'light'], false]);
  await a.click('#vi-done');
  await closed();
  await a.click('#vi-publish');
  await a.says(/^Published/);
  check('without the odd one, the rest is fine', await kept(), ['No fit']);
  a.noise = a.noise.filter(n => !/404/.test(n));
  await press('bare', 'open');
  await a.click('#vi-remove');
  await closed();
  await a.click('#vi-publish');
  await a.says(/No video is on, so the app shows only its colours/);
  check('the last one can go too', [await stored('board/videos'), await a.shown('#vi-none')], [{items: []}, true]);
  a.quiet('All of this');

  step('When it does not work, and the keyboard');
  await put('board/videos', {items: [ours[0], ours[3]].map(v => ({...v, on: true}))});
  await a.go('/videos');
  await a.until(ready);
  await press('mist', 'on');
  await a.send('Network.setBlockedURLs', {urls: ['*:8185*']});
  await a.click('#vi-publish');
  await a.says(/^No answer/);
  await a.send('Network.setBlockedURLs', {urls: []});
  await drop('admins/' + ME);
  await a.click('#vi-publish');
  await a.says(/^Not allowed/);
  await put('admins/' + ME, {name: 'Test'});
  check('what was changed is still here, nothing was written', [await list(), (await stored('board/videos')).items[0].on], [['Mountains: Mountains in mist (off)', 'Water: Calm sea'], true]);
  await a.click('#vi-publish');
  await a.says(/^Published/);
  await a.run(`$('#videos h1').focus()`);
  const order = [];
  for (let i = 0; i < 14; i++) await a.key('Tab'), order.push(await a.run(`const e = document.activeElement; return (e.ariaLabel || e.id || e.tagName) + (getComputedStyle(e).outlineStyle === 'none' ? ' without a ring' : '')`));
  check('Tab goes through everything, with a visible ring', order, ['vi-new', 'vi-publish', 'BUTTON', 'BUTTON', 'BUTTON', 'Name of the group Mountains', 'Move Mountains down', 'Change Mountains in mist', 'Show Mountains in mist in the app',
    'Name of the group Water', 'Move Water up', 'Change Calm sea', 'Show Calm sea in the app', 'BODY without a ring']);
  check('everything that can be used has a name', await a.run(`return [...document.querySelectorAll('input, select, textarea, button, a')].filter(e => e.getClientRects().length && !(e.labels?.length || e.textContent.trim() || e.ariaLabel || e.getAttribute('aria-labelledby'))).map(e => e.outerHTML)`), []);
  await drop('board/videos');
  await drop('admins/' + ME);
});

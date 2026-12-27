// What the panel can find out about a video file on this computer: whether phones can play it, a small picture of it, whether
// it repeats by itself. Where a text can be read on it: videos-fit.js.

import {size} from '../common.js';
import {H, SIZES, W, fitOf} from './videos-fit.js';

export const SECONDS = 30, BYTES = 8e6;
const WIDE = 720, HIGH = 1280;
export const long = s => `${Math.floor(s / 60)}:${String(Math.round(s) % 60).padStart(2, '0')}`;

// An MP4 is boxes in boxes, each with its length and four letters. Only the one called moov is needed, not the video itself.
function boxes(view, from = 0, to = view.byteLength) {
  const found = [];
  while (from + 8 <= to) {
    let length = view.getUint32(from), head = 8;
    if (length === 1 && from + 16 <= to) length = Number(view.getBigUint64(from + 8)), head = 16;
    if (length === 0) length = to - from;
    if (length < head || from + length > to) break;
    found.push({type: letters(view, from + 4), at: from + head, end: from + length});
    from += length;
  }
  return found;
}
const letters = (view, at) => String.fromCharCode(...[0, 1, 2, 3].map(i => view.getUint8(at + i)));

async function moov(file) {
  for (let from = 0; from + 8 <= file.size;) {
    const v = new DataView(await file.slice(from, from + 16).arrayBuffer()), type = letters(v, 4);
    const length = v.getUint32(0) === 1 && v.byteLength === 16 ? Number(v.getBigUint64(8)) : v.getUint32(0) || file.size - from;
    // "qt  " is a MOV file.
    if (from === 0 && (type !== 'ftyp' || letters(v, 8) === 'qt  ') || length < 8) return null;
    if (type === 'moov') return new DataView(await file.slice(from, from + length).arrayBuffer());
    from += length;
  }
  return null;
}

// What kind of video is in the file. Null when it is no MP4.
export async function look(file) {
  const v = await moov(file);
  if (!v) return null;
  const inside = (box, ...path) => path.reduce((b, type) => b && boxes(v, b.at, b.end).find(x => x.type === type), box);
  const top = inside({at: 0, end: v.byteLength}, 'moov'), head = inside(top, 'mvhd');
  const track = top && boxes(v, top.at, top.end).find(b => b.type === 'trak' && letters(v, inside(b, 'mdia', 'hdlr').at + 8) === 'vide');
  if (!head || !track) return null;
  const list = inside(track, 'mdia', 'minf', 'stbl', 'stsd'), [kind] = boxes(v, list.at + 8, list.end), size = inside(track, 'tkhd');
  const wide = v.getUint8(head.at) === 1; // the times take 8 bytes instead of 4
  const seconds = (wide ? Number(v.getBigUint64(head.at + 24)) : v.getUint32(head.at + 16)) / v.getUint32(head.at + (wide ? 20 : 12));
  const turn = size.at + (v.getUint8(size.at) === 1 ? 52 : 40); // how a phone says that it was held upright
  const [a, b] = [36, 40].map(i => v.getUint32(turn + i) / 65536), lies = v.getInt32(turn) === 0 && v.getInt32(turn + 16) === 0;
  const setup = kind.type === 'avc1' && boxes(v, kind.at + 78, kind.end).find(x => x.type === 'avcC');
  return {codec: kind.type, profile: setup ? v.getUint8(setup.at + 1) : 0, seconds, width: Math.round(lies ? b : a), height: Math.round(lies ? a : b)};
}

const CODECS = {hvc1: 'HEVC (H.265)', hev1: 'HEVC (H.265)', dvh1: 'HEVC (H.265)', dvhe: 'HEVC (H.265)', av01: 'AV1', vp09: 'VP9', mp4v: 'an old kind of MPEG-4'};
export const AGAIN = 'Save it again as MP4 with H.264, for example with HandBrake, which is free.';

// What is wrong with it, and what to do.
export function mistakes(file, v) {
  const wrong = [];
  if (!v) wrong.push(`This is not an MP4 video. ${AGAIN}`);
  else {
    if (v.codec !== 'avc1') wrong.push(`The video in it is ${CODECS[v.codec] ?? 'not H.264'}, and old phones cannot play that. ${AGAIN}`);
    // Baseline, Main, Extended and High. What comes after is for studios.
    else if (![66, 77, 88, 100].includes(v.profile)) wrong.push('It is a kind of H.264 that phones cannot play. Save it again with 8 bit and 4:2:0, the usual setting.');
    if (v.width >= v.height) wrong.push(`It is not upright: ${v.width} × ${v.height}. Choose an upright one, or cut it to 1080 × 1920.`);
    if (Math.min(v.width, v.height) < WIDE || Math.max(v.width, v.height) < HIGH) wrong.push(`It is too small: ${v.width} × ${v.height}. It needs ${WIDE} × ${HIGH} or more.`);
    if (!(v.seconds > 0)) wrong.push('Its length cannot be read. Save it again as a normal MP4.');
    else if (v.seconds < 1) wrong.push('It is shorter than one second. Choose a longer one.');
    else if (v.seconds > SECONDS + 0.1) wrong.push(`It is ${long(Math.ceil(v.seconds))} long. Cut it to ${SECONDS} seconds or less.`);
  }
  if (file.size > BYTES) wrong.push(`It is ${size(file.size)}. The most is 8 MB: save it again with a lower quality, or as ${WIDE} × ${HIGH}.`);
  return wrong;
}

// Resolves when the browser has got as far as `event`; fails when it cannot, or after a while.
export const until = (v, event, ms = 15e3) => new Promise((done, fail) => {
  const end = f => () => { clearTimeout(timer); v.onerror = v['on' + event] = null; f() }, timer = setTimeout(end(fail), ms);
  v['on' + event] = end(done);
  v.onerror = end(fail);
});
export const player = src => Object.assign(document.createElement('video'), {muted: true, playsInline: true, preload: 'auto', src});
export const letGo = v => (v.removeAttribute('src'), v.load());

const at = async (v, seconds) => {
  v.currentTime = seconds;
  await until(v, 'seeked');
};

// The middle of the picture, 9:16, in a canvas of this size.
function draw(v, canvas, width, height) {
  const c = canvas.getContext('2d', {willReadFrequently: true}), w = Math.min(v.videoWidth, v.videoHeight * 9 / 16), h = w * 16 / 9;
  canvas.width = width;
  canvas.height = height;
  c.imageSmoothingQuality = 'high';
  c.drawImage(v, (v.videoWidth - w) / 2, (v.videoHeight - h) / 2, w, h, 0, 0, width, height);
  return c;
}

// The small picture (from a little after the start, where many videos are still black), then what is measured.
export async function study(url, seconds) {
  const v = player(url), canvas = document.createElement('canvas');
  try {
    await until(v, 'loadeddata');
    await at(v, Math.min(1, seconds / 3));
    draw(v, canvas, 270, 480);
    let blob;
    for (let q = 0.85; q > 0.3 && !(blob?.size <= 24e3); q -= 0.1) blob = await still(canvas, q);
    if (blob.size > 100 * 1024) throw new Error('too detailed'); // the most the database takes
    const bytes = new Uint8Array(await blob.arrayBuffer()), frames = [], end = Math.max(0, seconds - 0.05);
    for (let i = 0; i < 8; i++) {
      await at(v, end * i / 7);
      frames.push(draw(v, canvas, W, H).getImageData(0, 0, W, H).data);
    }
    return {picture: {type: blob.type, data: btoa(String.fromCharCode(...bytes))}, loops: repeats(frames), fit: fitOf(frames)};
  } finally {
    letGo(v);
  }
}

const save = (canvas, type, q) => new Promise(done => canvas.toBlob(done, type, q));
async function still(canvas, q) {
  const blob = await save(canvas, 'image/webp', q);
  return blob?.type === 'image/webp' ? blob : save(canvas, 'image/jpeg', q); // Safari
}

// Whether its end runs into its beginning, so it can start again without a jump: its last picture is much nearer to its first
// than the ones between are. In the 55 videos made for the app, which all do, it is at most 0.45 as far; in one that only
// moves along, the last is the farthest. Less than 1 of 255 cannot be seen.
function repeats([first, ...others]) {
  const far = others.map(o => o.reduce((sum, x, i) => sum + Math.abs(x - first[i]), 0) / (o.length * 3 / 4)); // the alpha is the same in all
  return far.pop() < Math.max(1, Math.max(...far) / 2);
}

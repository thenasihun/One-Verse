// Makes the website the video backgrounds are downloaded from, and the list the admin panel takes them from. Needs ffmpeg.
//
//   node tool/videos/site.mjs <folder with the videos and backgrounds.json>
//   firebase deploy --only hosting --config build/videos-site/firebase.json --project nasihun-one-verse
//
// backgrounds.json is a list of {file, name, seconds, bytes, loops, fit}. groups.json, here, has the groups and their order.
// Each deployment is the whole site: a video that is not in the folder any more is gone, also for phones that have it on
// their list. So take it off the panel's list first.
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, linkSync, mkdirSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';

const SITE = 'nasihun-one-verse-videos', folder = process.argv[2];
if (!folder || !existsSync(join(folder, 'backgrounds.json'))) throw new Error('Give the folder with the videos and backgrounds.json.');
const root = resolve(import.meta.dirname, '../..'), out = join(root, 'build/videos-site'), files = join(out, 'files');
rmSync(out, {recursive: true, force: true});
mkdirSync(files, {recursive: true});

const about = new Map(JSON.parse(readFileSync(join(folder, 'backgrounds.json'), 'utf8')).map(v => [v.file.replace(/^\d+-|\.mp4$/g, ''), v]));
const hash = bytes => createHash('sha256').update(bytes).digest('hex').slice(0, 8);
const ffmpeg = (...args) => {
  const r = spawnSync('ffmpeg', ['-v', 'error', ...args], {maxBuffer: 1 << 24});
  if (r.error || r.status) throw r.error ?? new Error(`${r.stderr}`);
  return r.stdout;
};

const list = [];
let most = 0;
for (const [group, ids] of Object.entries(JSON.parse(readFileSync(new URL('groups.json', import.meta.url), 'utf8')))) for (const id of ids) {
  const v = about.get(id);
  if (!v) throw new Error(`${id} is in groups.json but not in the folder.`);
  about.delete(id);
  const path = resolve(folder, v.file), video = readFileSync(path);
  if (video.length !== v.bytes) throw new Error(`${v.file} is not the file backgrounds.json is about: ${video.length} bytes, not ${v.bytes}.`);
  // The name changes with the content, so a phone or a browser can keep a file for good.
  const file = `${id}-${hash(video)}.mp4`;
  linkSync(path, join(files, file)); // the same file, not a copy
  // The small picture: the same moment and shape as the panel's own (pages/videos.js).
  let picture;
  for (let q = 4; q < 16 && !(picture?.length <= 24e3); q++) picture = ffmpeg('-ss', '1', '-i', path, '-frames:v', '1', '-vf', 'scale=270:480:flags=lanczos', '-q:v', `${q}`, '-f', 'mjpeg', '-');
  const {name, seconds, bytes, loops, fit} = v;
  list.push({id, name, url: `https://${SITE}.web.app/${file}`, seconds, bytes, picture: `${id}-${hash(picture)}`, group, loops, fit});
  writeFileSync(join(files, list.at(-1).picture + '.jpg'), picture);
  most = Math.max(most, picture.length);
}
if (about.size) throw new Error(`Give these a group in groups.json: ${[...about.keys()].join(', ')}`);

writeFileSync(join(files, 'list.json'), JSON.stringify(list));
writeFileSync(join(files, 'index.html'), '<!doctype html><title>One Verse</title><p>The video backgrounds of the One Verse app.');
const header = (source, headers) => ({source, headers: Object.entries(headers).map(([key, value]) => ({key, value}))});
writeFileSync(join(out, 'firebase.json'), JSON.stringify({hosting: {site: SITE, public: 'files', headers: [
  header('**', {'X-Robots-Tag': 'noindex', 'X-Content-Type-Options': 'nosniff', 'Cache-Control': 'no-cache', 'Access-Control-Allow-Origin': '*'}),
  header('**/*.@(mp4|jpg)', {'Cache-Control': 'public, max-age=31536000, immutable'}),
]}}, null, 2));
console.log(`${list.length} videos, ${(list.reduce((n, v) => n + v.bytes, 0) / 1e6).toFixed(0)} MB; pictures up to ${most} bytes`);

// Where a text can be read on a video. For the page, and for tool/videos/site.mjs, which measures our own videos with it.
//
// For each card: the calmest of top, middle and bottom for the ayah; dark ink where the picture is bright enough there by
// itself, else light. Then the least veil (0 to 1, white under dark ink, black under light) that gives 4.5:1 against the hardest
// 4% of the picture, as far as an ayah with its meaning reaches. head and foot: the ink of the surah's name and of the credits.

export const SIZES = {story: 16 / 9, post: 5 / 4, square: 1, wide: 9 / 16}; // the cards, height by width
export const W = 135, H = 240; // the pictures it looks at: of the whole upright video, as [r, g, b, a, …]
const SIDE = 9;
// The ayah itself, and how far down its card the whole passage goes: 13:28 with its English, measured on the app's cards.
const PLACES = {
  story: {top: [.17, .52], middle: [.31, .69], bottom: [.48, .84]}, post: {top: [.20, .56], middle: [.27, .75], bottom: [.44, .82]},
  square: {middle: [.24, .78]}, wide: {middle: [.22, .80]},
};
const REACH = {
  story: {top: [.17, .68], middle: [.28, .80], bottom: [.40, .91]}, post: {top: [.21, .67], middle: [.31, .77], bottom: [.41, .87]},
  square: {middle: [.26, .84]}, wide: {middle: [.27, .82]},
};
const LINEAR = Float64Array.from({length: 1021}, (_, i) => (v => v <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4)(i / 1020));
const lightOf = (r, g, b) => .2126 * LINEAR[Math.round(r * 4)] + .7152 * LINEAR[Math.round(g * 4)] + .0722 * LINEAR[Math.round(b * 4)];
function quantile(sorted, q) {
  const x = (sorted.length - 1) * q, i = Math.floor(x);
  return sorted[i] + (sorted[Math.min(i + 1, sorted.length - 1)] - sorted[i]) * (x - i);
}

export function fitOf(frames) {
  const rough = frames.map(roughOf), fit = {};
  for (const [name, ratio] of Object.entries(SIZES)) {
    const h = Math.min(H, W * ratio), y0 = (H - h) / 2, rows = ([a, b], least = 0) => [Math.floor(y0 + a * h), Math.max(Math.floor(y0 + b * h), Math.floor(y0 + a * h) + least)];
    let best;
    for (const [place, part] of Object.entries(PLACES[name])) {
      const y = rows(part), light = veil(frames, y, false), dark = veil(frames, y, true), ink = dark <= .08 && light > .2 ? 'dark' : 'light', shade = ink === 'dark' ? dark : light;
      const cost = busy(rough, y) + 5 * shade + (place === 'middle' ? 0 : .6); // the middle, unless another place is clearly better
      if (!best || cost < best.cost) best = {cost, place, ink};
    }
    const inkAt = part => (y => veil(frames, y, true) <= .14 && veil(frames, y, false) > .2 ? 'dark' : 'light')(rows(part, 4));
    const all = rows(REACH[name][best.place]), light = veil(frames, all, false), dark = veil(frames, all, true), ink = best.ink === 'dark' && dark <= light ? 'dark' : 'light';
    fit[name] = {place: best.place, ink, shade: ink === 'dark' ? dark : light, head: inkAt([.05, .165]), foot: inkAt([.885, .965])};
  }
  return fit;
}

// How far each dot is from the ones around it: letters are hard to read on what is busy.
function roughOf(frame) {
  const grey = new Float64Array(W * H), R = 5;
  for (let i = 0; i < W * H; i++) grey[i] = (.299 * frame[4 * i] + .587 * frame[4 * i + 1] + .114 * frame[4 * i + 2]) / 255;
  const blur = (from, count, lines, step, next) => {
    const to = new Float64Array(W * H);
    for (let l = 0; l < lines; l++) for (let i = 0; i < count; i++) {
      let sum = 0;
      for (let k = -R; k <= R; k++) sum += from[l * next + Math.min(count - 1, Math.max(0, i + k)) * step];
      to[l * next + i * step] = sum / (2 * R + 1);
    }
    return to;
  };
  const soft = blur(blur(grey, H, W, W, 1), W, H, 1, W);
  return grey.map((g, i) => Math.abs(g - soft[i]));
}

function busy(rough, [from, to]) {
  let sum = 0;
  for (const r of rough) for (let y = from; y < to; y++) for (let x = SIDE; x < W - SIDE; x++) sum += r[y * W + x];
  return sum / (rough.length * (to - from) * (W - 2 * SIDE)) * 100;
}

function veil(frames, [from, to], dark) {
  const dots = [];
  for (const f of frames) for (let y = from; y < to; y += 2) for (let x = SIDE; x < W - SIDE; x += 2) {
    const i = 4 * (y * W + x);
    dots.push([.2126 * f[i] + .7152 * f[i + 1] + .0722 * f[i + 2], f[i], f[i + 1], f[i + 2]]);
  }
  dots.sort((a, b) => a[0] - b[0]);
  const n = Math.ceil(dots.length / 10), hard = dark ? dots.slice(0, n) : dots.slice(-n), color = dark ? [255, 250, 242] : [18, 6, 8];
  const reads = a => {
    const light = quantile(hard.map(([, r, g, b]) => lightOf(r * (1 - a) + color[0] * a, g * (1 - a) + color[1] * a, b * (1 - a) + color[2] * a)).sort((x, y) => x - y), dark ? .4 : .6);
    return dark ? (light + .05) / (.0157 + .05) >= 4.5 : 1.05 / (light + .05) >= 4.5;
  };
  let low = -1, high = 45;
  while (high - low > 1) {
    const middle = (low + high) >> 1;
    reads(middle * .02) ? high = middle : low = middle;
  }
  return Math.round(high * 2) / 100;
}

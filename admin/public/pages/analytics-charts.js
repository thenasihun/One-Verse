// Charts and numbers of the Analytics page. Every chart can be read without a mouse: values stand next to bars, lines and
// the heat map have a table, and the arrow keys walk through them.

export function h(tag, props = {}, ...children) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) if (v != null && v !== false) k.startsWith('on') ? e[k] = v : e.setAttribute(k, v === true ? '' : v);
  e.append(...children.flat().filter(c => c != null && c !== false && c !== ''));
  return e;
}
export function s(tag, props = {}, ...children) {
  const e = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [k, v] of Object.entries(props)) e.setAttribute(k, v);
  e.append(...children);
  return e;
}
export const icon = (name, size = 's16') => s('svg', {class: 'i ' + size, 'aria-hidden': 'true'}, s('use', {href: '#i-' + name}));

// ---- Numbers ----

export const count = n => Math.round(n).toLocaleString('en-GB');
export function time(seconds) {
  const min = Math.round(seconds / 60);
  if (seconds < 60) return `${Math.round(seconds)} s`;
  if (min < 60) return `${min} min`;
  if (min >= 6000) return `${count(min / 60)} h`;
  return `${Math.floor(min / 60)} h${min % 60 ? ` ${min % 60} min` : ''}`;
}
export const wait = ms => ms < 9950 ? `${(ms / 1000).toFixed(1)} s` : `${Math.round(ms / 1000)} s`;
export function share(part, whole) {
  const p = whole ? 100 * part / whole : 0;
  return p > 0 && p < 1 ? 'under 1%' : `${Math.min(100, Math.round(p))}%`;
}
// Never "100%" while somebody had a crash.
export const crashFree = rate => rate >= 1 ? '100%' : `${(Math.floor(rate * 1000) / 10).toFixed(1)}%`;
export const dayName = (day, options = {day: 'numeric', month: 'short'}) => new Date(day + 'T00:00Z').toLocaleDateString('en-GB', {...options, timeZone: 'UTC'});
export const between = (a, b) => `${dayName(a, {day: 'numeric', month: 'long'})} to ${dayName(b, {day: 'numeric', month: 'long'})}`;

// ---- Bars ----

// `rows`: {name, value, more}, in the order to show. `format` writes the value.
export function bars(rows, format, {most = Math.max(...rows.map(r => r.value)), first = 8} = {}) {
  // Square at the start, round at the end.
  const bar = v => s('svg', {class: 'an-bar', 'aria-hidden': 'true'}, s('svg', {width: v ? `${Math.max(1, Math.min(100, 100 * v / most))}%` : 0, height: 8},
    s('rect', {width: '100%', height: 8, rx: 4}), s('rect', {width: '50%', height: 8})));
  const list = h('ol', {class: 'an-bars'}, rows.map((r, i) => h('li', {hidden: i >= first},
    h('span', {class: 'an-name', dir: 'auto'}, r.name), h('span', {class: 'an-value'}, h('b', {}, format(r.value)), r.more && h('small', {}, r.more)), bar(r.value))));
  if (rows.length <= first) return list;
  const button = h('button', {type: 'button', class: 'lnk an-all', 'aria-expanded': 'false', onclick() {
    const all = button.getAttribute('aria-expanded') === 'false';
    button.setAttribute('aria-expanded', all);
    button.textContent = all ? `Show the first ${first}` : `Show all ${rows.length}`;
    for (const [i, li] of [...list.children].entries()) li.hidden = !all && i >= first;
  }}, `Show all ${rows.length}`);
  return h('div', {}, list, button);
}

// ---- Tables ----

// The first column names the row, the others are numbers.
export const table = (label, head, rows) => h('div', {class: 'an-scroll'}, h('table', {}, h('caption', {class: 'an-hide'}, label),
  h('thead', {}, h('tr', {}, head.map(t => h('th', {scope: 'col'}, t)))),
  h('tbody', {}, rows.map(([name, ...cells]) => h('tr', {}, h('th', {scope: 'row', dir: 'auto'}, name), cells.map(c => h('td', {}, c)))))));
const asTable = (...args) => h('details', {class: 'an-table'}, h('summary', {}, 'Show as a table'), table(...args));

// ---- Something to walk through with the mouse, a finger or the arrow keys ----

// `steps`: how far each key goes. `place(i)`: where point i is, and `at(x, y)`: which point is there.
function walk(frame, {label, length, start = length - 1, steps, say, place, at}) {
  const tip = h('div', {class: 'an-tip', 'aria-hidden': 'true', hidden: true});
  let now = start;
  const tell = i => { frame.setAttribute('aria-valuenow', i); frame.setAttribute('aria-valuetext', say(i).flat().join(', ')) };
  const show = i => {
    now = i;
    tell(i);
    const [title, lines] = say(i);
    tip.replaceChildren(h('small', {}, title), ...lines.map((t, k) => h(k ? 'span' : 'b', {}, t)));
    tip.hidden = false;
    const {x, y} = place(i), room = frame.clientWidth - tip.offsetWidth;
    tip.style.left = Math.max(0, Math.min(room, x + 14 + tip.offsetWidth > frame.clientWidth ? x - 14 - tip.offsetWidth : x + 14)) + 'px';
    tip.style.top = Math.max(0, y - tip.offsetHeight - 8) + 'px';
  };
  const hide = () => { tip.hidden = true; place(-1) };
  for (const [k, v] of Object.entries({tabindex: 0, role: 'slider', 'aria-label': label, 'aria-valuemin': 0, 'aria-valuemax': length - 1})) frame.setAttribute(k, v);
  frame.append(tip);
  frame.onpointermove = frame.onpointerdown = e => { const r = frame.getBoundingClientRect(), i = at(e.clientX - r.left, e.clientY - r.top); i < 0 ? hide() : show(i) };
  frame.onpointerleave = () => document.activeElement === frame && frame.matches(':focus-visible') ? show(now) : hide();
  frame.onfocus = () => frame.matches(':focus-visible') && show(now);
  frame.onblur = hide;
  frame.onkeydown = e => {
    if (e.key === 'Escape') return hide();
    const to = e.key === 'Home' ? 0 : e.key === 'End' ? length - 1 : e.key in steps ? now + steps[e.key] : -1;
    if (!(e.key in steps) && !['Home', 'End'].includes(e.key)) return;
    e.preventDefault();
    if (to >= 0 && to < length) show(to);
  };
  tell(now);
}

// Draws again whenever its width changes, so text keeps its size. Nothing is drawn while the page is hidden.
function drawn(kind, draw) {
  const frame = h('div', {class: 'an-chart ' + kind});
  let width = 0;
  new ResizeObserver(() => {
    if (!frame.clientWidth || frame.clientWidth === width) return;
    width = frame.clientWidth;
    frame.querySelector('svg')?.remove();
    frame.prepend(draw(width, frame.clientHeight));
  }).observe(frame);
  return frame;
}

// ---- Lines ----

// Round steps from `low` to at least `high`.
function scale(low, high, whole) {
  const rough = (high - low) / 4 || 1, ten = 10 ** Math.floor(Math.log10(rough));
  const step = Math.max(whole ? 1 : 0, [1, 2, 5, 10].map(k => k * ten).find(k => k >= rough - 1e-9)), ticks = [];
  for (let v = low; v < high + step - 1e-9; v += step) ticks.push(v);
  if (ticks.length < 2) ticks.push(low + step);
  return ticks;
}
const compact = (n, most) => most >= 10000 ? `${+(n / 1000).toFixed(1)}K` : n.toLocaleString('en-GB');

// `names`: one text for each point, `ticks`: a shorter one for the axis. `lines`: [{label, values, faint}], null where there is
// nothing to show; `after` follows its value when it is read out. `axis` writes a value on the axis, `format` everywhere else.
export function lines(label, {names, ticks, lines, format, axis = compact, low = 0, high, whole = true, marks}) {
  const n = names.length, all = lines.flatMap(l => l.values).filter(v => v != null), steps = scale(low, high ?? Math.max(...all, whole ? 4 : 0), whole), top = steps.at(-1);
  const X = {left: 44, right: 14}, Y = {top: 14, bottom: 26};
  let x, y, cross, dots, wide;
  const frame = drawn('an-lines', (width, height) => {
    wide = width - X.left - X.right;
    x = i => X.left + (n > 1 ? i * wide / (n - 1) : wide / 2);
    y = v => Y.top + (height - Y.top - Y.bottom) * (1 - (v - low) / (top - low));
    const svg = s('svg', {width, height, 'aria-hidden': 'true'}), text = (t, at) => s('text', at, t);
    for (const v of steps) svg.append(s('line', {class: 'an-hair', x1: X.left, x2: width - X.right, y1: y(v), y2: y(v)}), text(axis(v, top), {x: X.left - 8, y: y(v) + 4, 'text-anchor': 'end'}));
    // Counted back from the last point, which is the one people look for.
    const every = Math.max(1, Math.ceil(n / Math.max(2, Math.floor(wide / 64))));
    for (let i = n - 1; i >= 0; i--) {
      if (marks ? !marks.includes(i) : (n - 1 - i) % every) continue;
      const side = x(i) > width - 34 ? 'end' : x(i) < X.left + 12 ? 'start' : 'middle';
      svg.append(text(ticks[i], {x: side === 'end' ? width - 2 : x(i), y: height - 6, 'text-anchor': side}));
    }
    for (const l of [...lines].sort((a, b) => !!b.faint - !!a.faint)) {
      let d = '';
      for (const [i, v] of l.values.entries()) if (v != null) d += `${d && l.values[i - 1] != null ? 'L' : 'M'}${x(i).toFixed(1)} ${y(v).toFixed(1)}`;
      svg.append(s('path', {class: l.faint ? 'an-line an-faint' : 'an-line', d}));
      if (l.faint) continue;
      const i = l.values.findLastIndex(v => v != null);
      if (i >= 0) svg.append(s('circle', {class: 'an-dot', cx: x(i), cy: y(l.values[i]), r: 4}));
    }
    cross = s('line', {class: 'an-cross', y1: Y.top, y2: height - Y.bottom, visibility: 'hidden'});
    dots = lines.map(l => s('circle', {class: l.faint ? 'an-dot an-faint' : 'an-dot', r: 5, visibility: 'hidden'}));
    svg.append(cross, ...dots);
    return svg;
  });
  const said = i => lines.map(l => `${l.values[i] == null ? 'Nothing' : format(l.values[i])}${l.after ?? ''}`);
  walk(frame, {
    label, length: n, steps: {ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1, PageDown: -7, PageUp: 7},
    say: i => [names[i], said(i)],
    at: px => Math.max(0, Math.min(n - 1, Math.round((px - X.left) / (wide / (n - 1 || 1))))),
    place(i) {
      const on = i >= 0;
      if (!cross) return {x: 0, y: 0};
      cross.setAttribute('visibility', on ? 'visible' : 'hidden');
      for (const [k, dot] of dots.entries()) {
        const v = on ? lines[k].values[i] : null;
        dot.setAttribute('visibility', v == null ? 'hidden' : 'visible');
        if (v != null) dot.setAttribute('cx', x(i)), dot.setAttribute('cy', y(v));
      }
      if (!on) return;
      cross.setAttribute('x1', x(i));
      cross.setAttribute('x2', x(i));
      return {x: x(i), y: y(Math.max(low, ...lines.map(l => l.values[i] ?? low)))};
    },
  });
  const legend = lines.length > 1 && h('p', {class: 'an-legend'}, lines.map(l => h('span', {class: l.faint ? 'an-faint' : null}, h('i'), l.label)));
  return h('div', {}, legend, frame, asTable(label, ['', ...lines.map(l => l.label)], names.map((name, i) => [name, ...lines.map(l => l.values[i] == null ? '–' : format(l.values[i]))])));
}

// ---- The week by the hour ----

const DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const hour = i => `${i % 12 || 12} ${i % 24 < 12 ? 'am' : 'pm'}`;
export const hourSpan = i => `${DAYS[Math.floor(i / 24)]}, ${hour(i % 24)} to ${hour(i % 24 + 1)}`;

// `values`: 7 × 24, from Monday midnight on.
export function week(label, values, format) {
  const most = Math.max(...values), left = 38, bottom = 24, gap = 2;
  let w = 0, tall = 0, cells = [];
  const frame = drawn('an-week', (width, height) => {
    w = (width - left) / 24;
    tall = (height - bottom) / 7;
    const svg = s('svg', {width, height, 'aria-hidden': 'true'});
    cells = values.map((v, i) => s('rect', {class: 'an-heat' + (v ? Math.max(1, Math.ceil(5 * v / most)) : 0), x: left + i % 24 * w, y: Math.floor(i / 24) * tall, width: w - gap, height: tall - gap, rx: 3}));
    svg.append(...cells, ...DAYS.map((d, i) => s('text', {x: 0, y: i * tall + tall / 2 + 3}, d.slice(0, 3))),
      ...[0, 6, 12, 18].map(i => s('text', {x: left + i * w, y: height - 6}, hour(i))));
    return svg;
  });
  walk(frame, {
    label, length: 168, start: values.indexOf(most), steps: {ArrowLeft: -1, ArrowRight: 1, ArrowUp: -24, ArrowDown: 24},
    say: i => [hourSpan(i), [format(values[i])]],
    at: (px, py) => px < left || py >= 7 * tall ? -1 : Math.min(23, Math.floor((px - left) / w)) + 24 * Math.min(6, Math.floor(py / tall)),
    place(i) {
      for (const [k, c] of cells.entries()) c.classList.toggle('an-on', k === i);
      return {x: left + i % 24 * w + w / 2, y: Math.floor(i / 24) * tall};
    },
  });
  const legend = h('p', {class: 'an-scale', 'aria-hidden': 'true'}, 'None', s('svg', {width: 130, height: 14}, ...[0, 1, 2, 3, 4, 5].map(i => s('rect', {class: 'an-heat' + i, x: i * 22, width: 20, height: 14, rx: 3}))), `${format(most)} in an hour`);
  return h('div', {}, frame, legend, asTable(label, ['Hour', ...DAYS.map(d => d.slice(0, 3))], Array.from({length: 24}, (_, i) => [hour(i), ...DAYS.map((_, d) => values[d * 24 + i] ? format(values[d * 24 + i]) : '–')])));
}

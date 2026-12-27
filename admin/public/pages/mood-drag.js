// Drag and drop for the Mood page, with the pointer: a mouse anywhere on what has [data-grip], a finger or a pen only on the
// small handle (.mo-grip), so the page still scrolls under a finger. A [data-drag=kind] goes into a [data-zone=kind] list, or
// into the list inside a [data-drop~=kind] box. Nothing moves while it is held: a line shows where it would go, and only on
// letting go is the page told, which then draws the result itself. Every move here can also be made with buttons.

const EDGE = 56; // px from the edge of what scrolls, where it scrolls by itself
let held = null, quiet = false;

// The browser makes a click of letting go, in the same moment: after a drag it is not one.
addEventListener('click', e => {
  if (quiet) e.preventDefault(), e.stopPropagation();
}, true);
const hush = () => {
  quiet = true;
  setTimeout(() => quiet = false);
};

// `drop(el, zone, at)`: [el] goes into [zone] at [at], counted without [el] itself.
export function draggable(root, drop, busy) {
  root.addEventListener('pointerdown', e => {
    const grip = e.target.closest?.('[data-grip]'), el = grip?.closest('[data-drag]'), control = e.target.closest?.('input, textarea, select, a, button');
    if (held || busy() || e.button !== 0 || !el?.dataset.drag || !root.contains(el)) return;
    if (e.pointerType !== 'mouse' && !grip.classList.contains('mo-grip')) return;
    if (control && !control.matches('[data-grip]')) return;
    held = {el, kind: el.dataset.drag, x: e.clientX, y: e.clientY, x0: e.clientX, y0: e.clientY, id: e.pointerId, drop, zone: null, at: -1};
    addEventListener('pointermove', move, {passive: false});
    addEventListener('pointerup', up);
    addEventListener('pointercancel', end);
    addEventListener('keydown', key, true);
  });
  // The browser's own dragging of text and pictures would take over.
  root.addEventListener('dragstart', e => {
    if (e.target.closest?.('[data-drag]') && !e.target.matches('input, textarea')) e.preventDefault();
  });
}

function move(e) {
  if (e.pointerId !== held.id) return;
  held.x = e.clientX;
  held.y = e.clientY;
  if (!held.ghost) {
    if (Math.hypot(held.x - held.x0, held.y - held.y0) < 6) return;
    lift();
  }
  e.preventDefault();
  follow();
}

// A copy follows the pointer; the one in the list stays, faded, until it is let go.
function lift() {
  const {el} = held, r = el.getBoundingClientRect(), top = el.closest('dialog[open]') ?? document.body;
  const ghost = held.ghost = el.cloneNode(true);
  for (const x of [ghost, ...ghost.querySelectorAll('[id]')]) x.removeAttribute('id');
  ghost.removeAttribute('data-drag');
  ghost.classList.add('mo-ghost');
  ghost.ariaHidden = 'true';
  ghost.inert = true;
  ghost.style.width = r.width + 'px';
  held.dx = held.x0 - r.left;
  held.dy = Math.min(held.y0 - r.top, 60);
  held.mark = Object.assign(document.createElement('div'), {className: 'mo-mark', hidden: true});
  top.append(ghost, held.mark);
  el.classList.add('mo-held');
  document.documentElement.classList.add('mo-dragging');
  getSelection().removeAllRanges();
  held.timer = setInterval(scroll, 16);
}

// Where it would go now: the list under the pointer, and the place in it.
function follow() {
  const {x, y, ghost, mark, kind} = held, under = document.elementFromPoint(x, y);
  ghost.style.translate = `${x - held.dx}px ${y - held.dy}px`;
  const box = under?.closest(`[data-zone="${kind}"], [data-drop~="${kind}"]`);
  const zone = box && (box.matches(`[data-zone="${kind}"]`) ? box : box.querySelector(`[data-zone="${kind}"]`));
  held.scroller = scroller(under);
  if (held.zone !== zone) held.zone?.classList.remove('mo-over'), zone?.classList.add('mo-over');
  held.zone = zone;
  held.at = -1;
  mark.hidden = !zone;
  if (!zone) return;
  const kids = [...zone.children].filter(c => c.dataset.drag === kind && c !== held.el), across = zone.dataset.axis === 'x';
  let at = kids.findIndex(c => {
    const r = c.getBoundingClientRect();
    return across ? y < r.top || y <= r.bottom && x < r.left + r.width / 2 : y < r.top + r.height / 2;
  });
  if (at < 0) at = kids.length;
  held.at = at;
  // The line: in the gap before the one it goes before, or after the last.
  const gap = parseFloat(getComputedStyle(zone).rowGap) || 10, half = gap / 2 + 1.5, next = kids[at], last = kids.at(-1);
  let r;
  if (next || last) {
    const n = (next ?? last).getBoundingClientRect();
    r = across ? {left: next ? n.left - half : n.right + half - 3, top: n.top, width: 3, height: n.height}
      : {left: n.left, top: next ? n.top - half : n.bottom + half - 3, width: n.width, height: 3};
  } else {
    const z = zone.getBoundingClientRect();
    r = across ? {left: z.left, top: z.top, width: 3, height: Math.max(z.height, 40)} : {left: z.left, top: z.top, width: z.width, height: 3};
  }
  for (const k of ['left', 'top', 'width', 'height']) mark.style[k] = r[k] + 'px';
}

function scroller(el) {
  for (let e = el; e && e !== document.body; e = e.parentElement) {
    const s = getComputedStyle(e).overflowY;
    if ((s === 'auto' || s === 'scroll') && e.scrollHeight > e.clientHeight) return e;
  }
  return document.scrollingElement;
}

// Near the top or the bottom of what scrolls, it scrolls by itself, faster the nearer.
function scroll() {
  const s = held.scroller, r = s === document.scrollingElement ? {top: 0, bottom: innerHeight} : s.getBoundingClientRect();
  const top = Math.max(r.top, 0) + EDGE, bottom = Math.min(r.bottom, innerHeight) - EDGE;
  const step = held.y < top ? -Math.ceil((top - held.y) / 4) : held.y > bottom ? Math.ceil((held.y - bottom) / 4) : 0, before = s.scrollTop;
  if (!step) return;
  s.scrollTop += step;
  if (s.scrollTop !== before) follow();
}

function up(e) {
  if (e.pointerId !== held.id) return;
  const {el, zone, at, ghost, drop} = held;
  end();
  if (!ghost) return; // a click, not a drag
  hush();
  if (zone && at >= 0) drop(el, zone, at);
}

function end() {
  removeEventListener('pointermove', move, {passive: false});
  removeEventListener('pointerup', up);
  removeEventListener('pointercancel', end);
  removeEventListener('keydown', key, true);
  clearInterval(held.timer);
  held.ghost?.remove();
  held.mark?.remove();
  held.zone?.classList.remove('mo-over');
  held.el.classList.remove('mo-held');
  document.documentElement.classList.remove('mo-dragging');
  held = null;
}

// Escape puts it back, and does not close the box it is in. Letting go afterwards is not a click either.
function key(e) {
  if (e.key !== 'Escape') return;
  e.preventDefault();
  e.stopPropagation();
  end();
  addEventListener('pointerup', hush, {once: true});
}

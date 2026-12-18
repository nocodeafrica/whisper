'use strict';
// Recreate the app’s Silk recorder using generated motion. No audio is captured.
const motion = window.matchMedia('(prefers-reduced-motion: reduce)');
const tau = Math.PI * 2;
const { sin, cos, exp, abs, pow, floor, min, max, round } = Math;
function randomSeries(seed) {
  return () => (seed = (Math.imul(1664525, seed) + 1013904223) >>> 0) / 4294967296;
}
const dots = Array.from(
  { length: 70 },
  (() => {
    const r = randomSeries(617);
    return () => [r(), r(), r(), r()];
  })(),
);
function gaussian(x, center, width) {
  return exp(-(((x - center) / width) ** 2));
}

// Cross sections of a twisted ribbon. Different offsets along each edge turn
// narrow crests into fans of lines and create the crossings.
function silk(ctx, w, h, t, live, p) {
  const sections = min(460, max(84, floor(w * 0.66)));
  const layers = 24;
  const drift = 0.009 * sin(t * 0.73),
    swell = sin(0.86 * t);
  const vol = live ? 0.93 + 0.2 * sin(4.3 * t) + 0.08 * sin(11 * t) : 0.93 + 0.045 * swell;
  const field = [];
  for (let i = 0; i <= sections; i++) {
    const x = i / sections;
    const s = sin(x * 3.14159) ** 0.54;
    const off = x + drift + 0.012 * sin(t * 1.4 + 10 * x);
    const energy = live ? 0.17 * sin(t * 5 + 34 * x) * s : 0;
    const a =
      -0.23 * gaussian(off, 0.147, 0.054) +
      0.275 * gaussian(off, 0.265, 0.062) -
      0.87 * gaussian(off, 0.404, 0.058) +
      0.665 * gaussian(off, 0.532, 0.049) -
      0.483 * gaussian(off, 0.666, 0.069) +
      0.25 * gaussian(off, 0.822, 0.065);
    const b =
      0.13 * gaussian(off, 0.2, 0.05) -
      0.41 * gaussian(off, 0.32, 0.058) +
      0.58 * gaussian(off, 0.442, 0.065) -
      0.76 * gaussian(off, 0.57, 0.059) +
      0.33 * gaussian(off, 0.722, 0.058) -
      0.152 * gaussian(off, 0.85, 0.04);
    const c =
      s * (0.22 * sin(x * 24 + t * 0.7) + 0.2 * cos(x * 13 - t * 0.29) + 0.08 * sin(x * 46 + t * 0.74));
    field.push([x * w, a, b, c, energy, s * sin(22 * x - 1.7 * t), s * cos(12 * x + t), s]);
  }
  const line = ctx.createLinearGradient(0, 0, w, 0);
  for (const [x, color] of [
    [0, p[1] + '20'],
    [0.09, p[1]],
    [0.29, p[2]],
    [0.47, p[0]],
    [0.59, p[2]],
    [0.77, p[0]],
    [0.93, p[1]],
    [1, p[1] + '33'],
  ])
    line.addColorStop(x, color);
  ctx.globalCompositeOperation = 'lighter';
  ctx.lineJoin = 'round';
  for (let k = 0; k < layers + 19; k++) {
    const f = k < layers ? k / (layers - 1) : (k - layers) / 18;
    const edge = k === 0 || k === layers - 1;
    const twist = sin(f * Math.PI);
    const ripple = cos(f * tau);
    ctx.beginPath();
    for (let j = 0; j <= sections; j++) {
      const [x, a, b, c, e, u, v, s] = field[j];
      const y =
        k < layers
          ? a * (1 - f) + b * f + twist * (c + 0.23 * v) + 0.04 * ripple * u
          : c * (1 - f) * 0.9 + 0.4 * a * f + 0.16 * twist * u + 0.08 * v;
      ctx.lineTo(x, h * 0.522 * vol * (y + e + 0.028 * s * swell));
    }
    ctx.strokeStyle = edge ? p[2] : line;
    ctx.lineWidth = edge ? 1.2 : w > 330 ? 0.78 : 0.67;
    ctx.globalAlpha = edge ? 0.84 : k >= layers ? 0.165 : 0.264 + 0.255 * pow(abs(f - 0.5) * 2, 4);
    ctx.stroke();
    if (edge || k % 4 === 0) {
      ctx.lineWidth = w > 330 ? 9 : 3;
      ctx.globalAlpha = edge ? 0.06 : 0.023;
      ctx.stroke();
    }
  }
  if (w > 115) {
    for (const [x, y, size, s] of dots) {
      const [, a, b, , e] = field[floor(x * sections)];
      ctx.fillStyle = s > 0.8 ? p[3] : p[0];
      ctx.globalAlpha = (0.1 + 0.54 * size) * (0.65 + 0.35 * cos(t * 1.3 + s * 43)) * sin(x * Math.PI);
      ctx.fillRect(
        w * x,
        h * vol * (0.33 * (a + b) + 0.522 * e + (y - 0.5) * (0.26 + size * 0.6) + 0.047 * sin(t + s * 63)),
        s * 1.6 + 0.3,
        s * 1.5 + 0.3,
      );
    }
  }
}
const $ = (selector) => document.querySelector(selector);
const recorder = $('.recorder'),
  handle = $('#handle'),
  demo = $('.demo');
const wave = $('#wave'),
  ctx = wave.getContext('2d');
const phrase = $('#phrase'),
  play = $('#play'),
  counter = $('.time');
const samples = [
  ['Let’s take the scenic route home.', 'I’d love to catch', 'the sunset over the mountains.'],
  ['Save Friday afternoon for a walk.', 'I’ll bring coffee', 'and the camera.'],
  ['The new trail starts by the lake.', 'Follow the ridge', 'until you reach the lookout.'],
];
let active = !motion.matches,
  visible = false,
  time = 0,
  last = 0,
  frame = 0;
function paint() {
  const current = time % 10500,
    which = floor(time / 10500) % samples.length;
  const lines = current < 2100 ? 1 : current < 4200 ? 2 : 3;
  const words = samples[which].slice(0, lines).join(' ');
  if (phrase.textContent !== words) phrase.textContent = words;
  const stamp = '00:' + String(3 + floor(current / 1000)).padStart(2, '0');
  if (counter.textContent !== stamp) counter.textContent = stamp;
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.clearRect(0, 0, wave.width, wave.height);
  ctx.save();
  ctx.scale(wave.width / 144, wave.height / 62);
  ctx.translate(0, 31);
  silk(ctx, 144, 40, time * 0.00084, true, ['#ff662c', '#ff4715', '#ffa762', '#fff9cf']);
  ctx.restore();
}
function tick(now) {
  if (!active || !visible || document.hidden) return;
  if (now - last > 32) {
    if (last) time += min(now - last, 90);
    last = now;
    paint();
  }
  frame = requestAnimationFrame(tick);
}
function resetClock() {
  cancelAnimationFrame(frame);
  last = 0;
  demo.classList.toggle('paused', !active);
  play.title = active ? 'Pause demo' : 'Play demo';
  play.setAttribute('aria-label', play.title);
  paint();
  if (active && visible && !document.hidden) frame = requestAnimationFrame(tick);
}
function matchPreference() {
  active = !motion.matches;
  time = active ? 2950 : 5050;
  resetClock();
}
matchPreference();
play.addEventListener('click', () => {
  active = !active;
  resetClock();
});
motion.addEventListener('change', matchPreference);
document.addEventListener('visibilitychange', resetClock);
new IntersectionObserver((entries) => {
  visible = entries[0].isIntersecting;
  resetClock();
}).observe($('.hero'));

// Bound the moving recorder to the demo. Keep navigation and download links free.
let pos = { x: 0, y: 0 },
  grab;
function place(x, y) {
  const box = demo.getBoundingClientRect(),
    region = $('.hero').getBoundingClientRect();
  const limit = max(0, (region.width - recorder.offsetWidth) / 2 - 12);
  pos.x = max(-limit, min(limit, x));
  pos.y = max(
    -box.height + recorder.offsetHeight / 2,
    min(y, region.bottom - box.bottom - recorder.offsetHeight / 2 - 12),
  );
  recorder.style.setProperty('--x', pos.x + 'px');
  recorder.style.setProperty('--y', pos.y + 'px');
  recorder.classList.toggle('moved', !!(pos.x || pos.y));
}
handle.addEventListener('pointerdown', (event) => {
  if (event.button || !event.isPrimary) return;
  handle.setPointerCapture(event.pointerId);
  grab = { id: event.pointerId, x: event.clientX, y: event.clientY, from: { ...pos }, moved: false };
});
handle.addEventListener('pointermove', (event) => {
  if (!grab || grab.id !== event.pointerId) return;
  const dx = event.clientX - grab.x,
    dy = event.clientY - grab.y;
  if (!grab.moved && Math.hypot(dx, dy) < 4) return;
  grab.moved = true;
  place(grab.from.x + dx, grab.from.y + dy);
});
handle.addEventListener('pointerup', (event) => {
  if (grab?.id === event.pointerId && !grab.moved) place(0, 0);
  grab = null;
});
handle.addEventListener('lostpointercapture', () => {
  grab = null;
});
handle.addEventListener('click', (event) => {
  if (event.detail === 0) place(0, 0);
});
handle.addEventListener('keydown', (event) => {
  const d = { ArrowRight: [18, 0], ArrowLeft: [-18, 0], ArrowDown: [0, 18], ArrowUp: [0, -18] }[event.key];
  if (!d) return;
  event.preventDefault();
  place(pos.x + d[0], pos.y + d[1]);
});
window.addEventListener('resize', () => place(pos.x, pos.y));

let timer;
$('#copy-note').addEventListener('click', async () => {
  const status = $('#copy-status');
  try {
    await navigator.clipboard.writeText(phrase.textContent);
    status.textContent = 'Copied';
  } catch {
    const range = document.createRange();
    range.selectNodeContents(phrase);
    window.getSelection().removeAllRanges();
    window.getSelection().addRange(range);
    active = false;
    resetClock();
    status.textContent = 'Text selected';
  }
  clearTimeout(timer);
  timer = setTimeout(() => (status.textContent = ''), 1800);
});

const preview = $('#preview'),
  modal = $('dialog');
document.querySelectorAll('.choices details').forEach((item) => {
  item.addEventListener('toggle', () => {
    if (!item.open) return;
    document.querySelectorAll('.choices details').forEach((other) => {
      if (other !== item) other.open = false;
    });
    preview.src = 'assets/' + item.dataset.image + '.png';
    preview.alt = item.dataset.alt;
  });
});
$('.frame').addEventListener('click', () => {
  $('#large').src = preview.src;
  $('#large').alt = preview.alt;
  modal.showModal();
});
modal.addEventListener('click', (e) => {
  if (e.target === modal) modal.close();
});
const menu = $('.menu');
function navigation(open) {
  menu.setAttribute('aria-expanded', String(open));
  $('header').classList.toggle('open', open);
}
menu.addEventListener('click', (event) => {
  const opening = menu.getAttribute('aria-expanded') === 'false';
  navigation(opening);
  if (opening && event.detail === 0) $('#navigation a').focus();
});
document.addEventListener('click', (e) => {
  if (!menu.contains(e.target)) navigation(false);
});
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && menu.getAttribute('aria-expanded') === 'true') {
    navigation(false);
    menu.focus();
  }
});
$('header').addEventListener('focusout', (e) => {
  if (e.relatedTarget && !$('header').contains(e.relatedTarget)) navigation(false);
});

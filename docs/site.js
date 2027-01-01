const $ = (q, el = document) => el.querySelector(q), $$ = (q, el = document) => [...el.querySelectorAll(q)]
const svg = (tag, attrs = {}) => { const e = document.createElementNS('http://www.w3.org/2000/svg', tag); for (const k in attrs) e.setAttribute(k, attrs[k]); return e }
const still = matchMedia('(prefers-reduced-motion: reduce)').matches
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), ease = t => 1 - (1 - t) ** 3, glide = t => t * t * (3 - 2 * t)
document.documentElement.classList.add('js')

// ---- Handwriting ----------------------------------------------------------

const onWhite = { b: '#1b4a9c', k: '#08090b', y: '#a6d6ea', g: '#98a5af', w: '#fff' }
const onBlack = { b: '#6ca9c6', k: '#f6f9fb', y: '#2c6c8c', g: '#5d6b77', w: '#0d1013' }

/// Lays the strokes down, hidden. Highlighter goes into `below` when there is one.
function lay(into, names, colours, below) {
  const strokes = []
  for (const n of names) for (const [c, w, len, d] of typeof NOTES === 'undefined' ? [] : NOTES[n]) {
    const p = svg('path', { d, fill: 'none', stroke: colours[c[0]], 'stroke-width': w, 'stroke-linecap': c[1] ? 'butt' : 'round', 'stroke-linejoin': 'round' })
    if (c[1]) p.style.opacity = .6
    ;(c[1] && below || into).append(p)
    const real = Math.max(1, p.getTotalLength())
    p.style.strokeDasharray = `${real} ${real + 50}`; p.style.strokeDashoffset = real; p.style.visibility = 'hidden'
    strokes.push({ p, len: real })
  }
  return strokes
}
/// Writes them one after the other. `go.stop` ends it early; `done` shows everything at once.
function write(strokes, { speed = 1500, tip, go = {}, done = still, move } = {}) {
  return new Promise(end => {
    let i = 0, at = 0, last = 0, rest = 0
    const show = s => { s.p.style.visibility = ''; s.p.style.strokeDashoffset = 0 }
    if (done || !strokes.length) { strokes.forEach(show); return end() }
    const step = now => {
      if (go.stop) return
      let dt = Math.min(50, now - (last || now)) / 1000; last = now
      if (go.hidden) return requestAnimationFrame(step)
      while (dt > 0 && i < strokes.length) {
        if (rest > 0) { const r = Math.min(rest, dt); rest -= r; dt -= r; continue }
        const s = strokes[i], need = (s.len - at) / speed
        s.p.style.visibility = ''
        if (need <= dt) { show(s); dt -= need; at = 0; i++; rest = .035 } else { at += dt * speed; dt = 0; s.p.style.strokeDashoffset = s.len - at }
      }
      const s = strokes[Math.min(i, strokes.length - 1)], q = s.p.getPointAtLength(i < strokes.length ? at : s.len)
      if (tip) { const m = s.p.parentNode.transform.baseVal.consolidate()?.matrix, x = m ? q.x * m.a + m.e : q.x, y = m ? q.y * m.d + m.f : q.y; tip.setAttribute('cx', x); tip.setAttribute('cy', y); tip.style.opacity = 1; move?.(x, y) }
      if (i < strokes.length) requestAnimationFrame(step); else end()
    }
    requestAnimationFrame(step)
  })
}
const wait = (ms, go) => new Promise(r => setTimeout(r, still ? 0 : ms)).then(() => new Promise(r => { const look = () => go?.stop ? 0 : go?.hidden ? setTimeout(look, 200) : r(); look() }))
/// Calls back when something comes on screen, and again when it leaves.
function seen(el, f, share = .35) { new IntersectionObserver(l => l.forEach(e => f(e.isIntersecting)), { threshold: share }).observe(el) }

for (const s of $$('[data-note]')) {
  const strokes = lay(s, [s.dataset.note], onBlack), once = { }
  seen(s, on => { if (on && !once.did) { once.did = true; setTimeout(() => write(strokes, { speed: s.dataset.note === 'under' ? 1300 : 620 }), s.dataset.note === 'try' ? 1400 : 500) } }, 0)
}

// ---- The first screen: three apps, each with its own notes ----------------

{ // the spreadsheet
  const g = $('.cells'), t = (s, x, y, size, more = {}) => { const e = svg('text', { x, y, 'font-size': size, fill: '#202124', ...more }); e.textContent = s; g.append(e) }
  const xs = [250, 640, 1000, 1260, 1520, 1780, 2040]; let d = ''
  for (const x of [150, ...xs]) d += `M${x} 170V1080`
  for (let i = 0; i < 11; i++) d += `M150 ${232 + i * 82}H1920`
  $('.grid').setAttribute('d', d)
  'ABCDEF'.split('').forEach((c, i) => t(c, (xs[i] + xs[i + 1]) / 2, 212, 29, { fill: '#5f6368', 'text-anchor': 'middle' }))
  for (let i = 0; i < 10; i++) t(i + 1, 200, 283 + i * 82, 29, { fill: '#5f6368', 'text-anchor': 'middle' })
  ;[['Each month', 'Cost'], ['Rent', 620], ['Food', 240], ['Travel', 75], ['Phone', 15], null, ['Spent', 950], ['Left of 1200', 250]].forEach((r, i) => { if (r) { const w = i === 0 || i > 5 ? 700 : 400; t(r[0], 270, 288 + i * 82, 42, { 'font-weight': w }); t(r[1], 978, 288 + i * 82, 42, { 'font-weight': w, 'text-anchor': 'end' }) } })
}
{
  const demo = $('#demo'), pan = $('.pan', demo), ink = $('.ink', demo), tip = $('.tip', demo), all = ['web', 'pdf', 'sheet']
  const notes = { web: ['note-rule', 'note-margin', 'note-sum-1', 'note-sum-2'], pdf: ['note-forces'], sheet: ['note-budget'] }, go = {}, ready = {}
  let now, chosen = false, turn = 0, px = 0, target = 0
  tip.style.opacity = 0
  for (const a of all) { const g = svg('g'); g.style.transition = 'opacity .35s'; ink.append(g); ready[a] = { g, strokes: lay(g, notes[a], onWhite, a === 'web' ? $('.under') : 0) } }
  const look = x => { const w = demo.clientWidth, full = pan.clientWidth; target = -clamp(x / 1920 * full - w * .55, 0, Math.max(0, full - w)) }
  const slide = () => { px += (target - px) * .07; pan.style.setProperty('--pan', px.toFixed(1) + 'px'); if (!go.hidden) requestAnimationFrame(slide) }
  async function show(a) {
    const mine = ++turn; now = a; tip.style.opacity = 0; look(0)
    for (const b of all) { $(`[data-app=${b}]`).classList.toggle('on', a === b); ready[b].g.style.opacity = +(a === b); $(`[data-show=${b}]`).setAttribute('aria-pressed', a === b) }
    const r = ready[a]
    if (!r.done) {
      r.go && (r.go.stop = true); r.go = { get stop() { return turn !== mine }, get hidden() { return go.hidden } }
      for (const s of r.strokes) { s.p.style.strokeDashoffset = s.len; s.p.style.visibility = 'hidden' }
      await wait(700, r.go); await write(r.strokes, { speed: 1900, tip, go: r.go, move: look }); r.done = true
    } else if (pan.clientWidth > demo.clientWidth) { await wait(900, go); if (turn === mine) look(1500) }
    await wait(2600, go)
    if (!chosen && turn === mine && !(a === 'web' && ready.sheet.done)) show(all[(all.indexOf(a) + 1) % 3])
  }
  for (const b of $$('[data-show]')) b.onclick = () => { chosen = true; show(b.dataset.show) }
  go.hidden = true
  seen(demo, on => { const was = go.hidden; go.hidden = !on; if (on && !now) show('web'); if (on && was) slide() }, .15)
}

// ---- What people do instead: struck out as you scroll ---------------------

{
  const box = $('.instead p'), lines = $$('s', box), end = $('b', box)
  for (const [i, s] of lines.entries()) { const v = svg('svg', { viewBox: '0 0 300 40', preserveAspectRatio: 'none' }); s.line = svg('path', { d: ['M2 25C60 17 120 24 180 17S270 20 298 13', 'M3 15C80 22 130 13 190 20S260 15 297 23', 'M2 22C50 14 140 20 200 15S265 23 298 16'][i], fill: 'none', stroke: '#6ca9c6', 'stroke-width': 7, 'vector-effect': 'non-scaling-stroke', 'stroke-linecap': 'round' }); v.append(s.line); s.append(v); s.line = v }
  const run = () => {
    const r = box.getBoundingClientRect(), t = still ? 1 : clamp((innerHeight * .78 - r.top) / (innerHeight * .5))
    lines.forEach((s, i) => { const k = ease(clamp((t - .12 - i * .22) / .2)); s.line.style.clipPath = `inset(-50% ${102 - k * 106}% -50% -4%)`; s.style.setProperty('--d', k) })
    end.style.setProperty('--d', clamp((t - .8) / .2))
  }
  addEventListener('scroll', run, { passive: true }); addEventListener('resize', run); run()
}

// ---- The pen writes, the mouse clicks -------------------------------------

{
  const box = $('#quiz'), ink = $('.ink', box), tip = $('.tip', box), mouse = $('.mouse', box), go = { hidden: true }, strokes = lay(ink, ['note-ladder'], onWhite)
  let begun, from = [1480, 1000]
  const put = (x, y, k = 1) => mouse.setAttribute('transform', `translate(${x} ${y}) scale(${k})`)
  const walk = (x, y, ms) => new Promise(end => { const t0 = performance.now(), [a, b] = from; from = [x, y]; if (still) { put(x, y); return end() }; const f = n => { const t = glide(clamp((n - t0) / ms)); put(a + (x - a) * t, b + (y - b) * t - Math.sin(t * Math.PI) * 24); t < 1 ? requestAnimationFrame(f) : end() }; requestAnimationFrame(f) })
  const click = async (x, y) => { put(x, y, .84); await wait(110); put(x, y) }
  put(...from); tip.style.opacity = 0
  async function run() {
    for (;;) {
      ink.style.opacity = 1; await write(strokes, { speed: 1300, tip, go }); await wait(350, go)
      tip.style.opacity = 0; await walk(1330, 655, 900); await click(1330, 655); box.classList.add('picked')
      await wait(700, go); await walk(1650, 915, 700); await click(1650, 915); if (still) return
      await wait(2600, go); ink.style.opacity = 0; box.classList.remove('picked'); await wait(450, go)
      for (const s of strokes) { s.p.style.strokeDashoffset = s.len; s.p.style.visibility = 'hidden' }
      await walk(1480, 1000, 800); await wait(400, go)
    }
  }
  seen(box, on => { go.hidden = !on; if (on && !begun) { begun = true; run() } })
}

// ---- Shapes ---------------------------------------------------------------

const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
const round = (cx, cy, rx, ry, n = 72) => Array.from({ length: n + 1 }, (_, i) => { const a = -Math.PI / 2 + i / n * 2 * Math.PI; return [cx + Math.cos(a) * rx, cy + Math.sin(a) * ry] })
/// n points, evenly along a line.
function spread(p, n = 120) {
  const at = [0]; for (let i = 1; i < p.length; i++) at.push(at[i - 1] + dist(p[i], p[i - 1]))
  const all = at.at(-1) || 1; let k = 1
  return Array.from({ length: n + 1 }, (_, i) => { const d = i / n * all; while (k < p.length - 1 && at[k] < d) k++; const t = clamp((d - at[k - 1]) / ((at[k] - at[k - 1]) || 1)); return [p[k - 1][0] + (p[k][0] - p[k - 1][0]) * t, p[k - 1][1] + (p[k][1] - p[k - 1][1]) * t] })
}
const line = p => p.length < 2 ? `M${p[0]}l.1 0` : 'M' + p.map(q => q[0].toFixed(1) + ' ' + q[1].toFixed(1)).join('L')
/// A hand's path, without its corners.
const smooth = p => { if (p.length < 3) return line(p); let d = `M${p[0][0].toFixed(1)} ${p[0][1].toFixed(1)}`; for (let i = 1; i < p.length - 1; i++) d += `Q${p[i][0].toFixed(1)} ${p[i][1].toFixed(1)} ${((p[i][0] + p[i + 1][0]) / 2).toFixed(1)} ${((p[i][1] + p[i + 1][1]) / 2).toFixed(1)}`; return d + `L${p.at(-1)[0].toFixed(1)} ${p.at(-1)[1].toFixed(1)}` }
function thin(p, e) { // the corners that matter
  if (p.length < 3) return p
  const [a, b] = [p[0], p.at(-1)], L = dist(a, b); let m = 0, k = 0
  for (let i = 1; i < p.length - 1; i++) { const d = L > 1 ? Math.abs((b[1] - a[1]) * p[i][0] - (b[0] - a[0]) * p[i][1] + b[0] * a[1] - b[1] * a[0]) / L : dist(a, p[i]); if (d > m) [m, k] = [d, i] }
  return m > e ? [...thin(p.slice(0, k + 1), e).slice(0, -1), ...thin(p.slice(k), e)] : [a, b]
}
/// What a rough shape was meant to be, or nothing.
function meant(p) {
  p = spread(p, 120)
  const xs = p.map(q => q[0]), ys = p.map(q => q[1]), x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys), w = x1 - x0, h = y1 - y0, size = Math.hypot(w, h)
  if (size < 24) return
  let len = 0; for (let i = 1; i < p.length; i++) len += dist(p[i], p[i - 1])
  if (dist(p[0], p.at(-1)) > len * .2) return thin(p, size * .09).length === 2 ? [p[0], p.at(-1)] : undefined
  let area = 0; for (let i = 0; i < p.length; i++) { const a = p[i], b = p[(i + 1) % p.length]; area += a[0] * b[1] - b[0] * a[1] }
  const full = Math.abs(area) / 2 / (w * h)
  if (w < 12 || h < 12) return
  if (full > .87) return [[x0, y0], [x1, y0], [x1, y1], [x0, y1], [x0, y0]]
  if (full > .64) { const even = Math.max(w, h) / Math.min(w, h) < 1.25, r = (w + h) / 4; return round((x0 + x1) / 2, (y0 + y1) / 2, even ? r : w / 2, even ? r : h / 2) }
  const far = p.reduce((m, q, i) => dist(q, p[0]) > dist(p[m], p[0]) ? i : m, 0), c = [...thin(p.slice(0, far + 1), size * .1), ...thin(p.slice(far), size * .1).slice(1, -1)]
  const pts = c.filter((q, i) => dist(q, c[(i + 1) % c.length]) > size * .14)
  if (pts.length === 3 || pts.length === 4) return [...pts, pts[0]]
}
/// From one path to another. A closed shape starts where the hand started.
function morph(a, b, ms, draw) {
  a = spread(a); b = spread(b)
  if (dist(b[0], b.at(-1)) < 1) {
    b.pop(); a.length = b.length; let best = [Infinity]
    for (const c of [b, [...b].reverse()]) for (let k = 0; k < c.length; k += 2) { let s = 0; for (let i = 0; i < c.length; i += 8) s += dist(a[i], c[(i + k) % c.length]); if (s < best[0]) best = [s, c, k] }
    b = [...best[1].slice(best[2]), ...best[1].slice(0, best[2])]; a.push(a[0]); b.push(b[0])
  }
  return new Promise(end => { const t0 = performance.now(), f = n => { const t = still ? 1 : ease(clamp((n - t0) / ms)); draw(a.map((q, i) => [q[0] + (b[i][0] - q[0]) * t, q[1] + (b[i][1] - q[1]) * t])); t < 1 ? requestAnimationFrame(f) : end() }; requestAnimationFrame(f) })
}
{
  const box = $('#rough'), g = $('.shapes', box), tip = $('.tip', box), ring = $('.wait', box), go = { hidden: true }
  const shaky = (p, seed, amp = 4.5) => spread(p, 150).map((q, i) => [q[0] + amp * (Math.sin(i * .11 + seed) + .5 * Math.sin(i * .27 + seed * 2)), q[1] + amp * (Math.cos(i * .09 + seed * 3) + .5 * Math.sin(i * .23 + seed))])
  const corners = (x, y, w, h) => [[x, y], [x + w, y], [x + w, y + h], [x, y + h], [x, y]]
  const list = [corners(90, 90, 290, 170), round(720, 176, 112, 112), [[250, 290], [250, 430]], [[395, 505], [585, 505]], [[720, 385], [860, 560], [580, 560], [720, 385]].map(q => [q[0] + 26, q[1]]), corners(110, 440, 260, 110)]
  const order = [0, 2, 5, 3, 4, 1]
  let begun
  tip.style.opacity = ring.style.opacity = 0
  async function run() {
    for (;;) {
      g.replaceChildren(); g.style.opacity = 1
      for (const [n, k] of order.entries()) {
        const clean = list[k], rough = shaky(clean, n * 1.7 + 1), p = svg('path'), q = clean.length < 3 ? rough : [...rough.slice(0, -2), [rough[0][0] + 7, rough[0][1] - 5]]; g.append(p)
        if (!still) {
          const ms = clean.length < 3 ? 420 : 950; let t = 0, last
          await new Promise(end => { const f = now => { if (!go.hidden) t += last ? Math.min(50, now - last) : 0; last = now; const m = Math.max(2, Math.ceil(glide(clamp(t / ms)) * q.length)), a = q[m - 1]; p.setAttribute('d', smooth(q.slice(0, m))); tip.setAttribute('cx', a[0]); tip.setAttribute('cy', a[1]); tip.style.opacity = 1; t < ms ? requestAnimationFrame(f) : end() }; requestAnimationFrame(f) })
          const e = q.at(-1); ring.setAttribute('cx', e[0]); ring.setAttribute('cy', e[1]); ring.style.transition = 'none'; ring.style.strokeDashoffset = 1; ring.style.opacity = 1; ring.getBoundingClientRect(); ring.style.transition = 'stroke-dashoffset .42s linear'; ring.style.strokeDashoffset = 0
          await wait(440, go); ring.style.opacity = tip.style.opacity = 0
        }
        await morph(q, clean, 260, a => p.setAttribute('d', line(a))); await wait(260, go)
      }
      if (still) return
      await wait(2400, go); g.style.transition = 'opacity .5s'; g.style.opacity = 0; await wait(700, go)
    }
  }
  seen(box, on => { go.hidden = !on; if (on && !begun) { begun = true; run() } })
}

// ---- The notebook ---------------------------------------------------------

{
  const book = $('.book'), page = $('svg', book), leaves = $('.leaves'), names = ['page-maths', 'page-physics', 'flow', 'page-plan'], said = ['Maths', 'Physics', 'A flow chart', "A week's plan"]
  let now = 0, turn = 0, begun, night = false
  const paint = () => { leaves.replaceChildren(...names.map((n, i) => { const b = document.createElement('button'), s = svg('svg', { viewBox: '0 0 1120 700' }); b.ariaLabel = said[i]; b.setAttribute('aria-pressed', i === now); s.classList.toggle('night', night); b.append(s); write(lay(s, [n], night ? onBlack : onWhite), { done: true }); b.onclick = () => open(i); return b })) }
  function open(i, quick) { now = (i + 4) % 4; const mine = ++turn; page.replaceChildren(); $$('button', leaves).forEach((b, k) => b.setAttribute('aria-pressed', k === now)); $('.foot span').textContent = `${now + 1} / 4`; write(lay(page, [names[now]], night ? onBlack : onWhite), { speed: 5200, done: quick || still, go: { get stop() { return turn !== mine } } }) }
  for (const b of $$('[data-turn]')) b.onclick = () => open(now + +b.dataset.turn)
  $('.black').onclick = e => { night = !night; book.classList.toggle('night', night); e.target.textContent = night ? 'White page' : 'Black page'; e.target.setAttribute('aria-pressed', night); paint(); open(now, true) }
  seen(book, on => { if (on && !begun) { begun = true; paint(); open(0) } }, .2)
}

// ---- Looks, the circle menu, the keys -------------------------------------

{
  const pics = $$('[data-look]'), see = n => { pics.forEach(p => p.classList.toggle('on', p.dataset.look === n || n === 'thick')); $$('[data-see]').forEach(b => b.setAttribute('aria-pressed', b.dataset.see === n)) }
  for (const b of $$('[data-see]')) b.onclick = () => see(b.dataset.see)
  let did; seen($('.pics'), on => { if (on && !did) { did = true; setTimeout(() => see('clear'), still ? 0 : 700) } })
}
{
  const s = $('.circle svg'), tools = [['pen', 'Pen'], ['high', 'Highlighter'], ['arrow', 'Arrow'], ['rect', 'Rectangle'], ['lasso', 'Lasso'], ['rub', 'Eraser'], ['undo', 'Undo'], ['brush', 'Brush']], at = (r, a) => [r * Math.sin(a), -r * Math.cos(a)].map(v => v.toFixed(1)).join(' ')
  const name = svg('text', { y: 6 }); let held
  const on = i => { $$('.slice', s).forEach((g, k) => g.classList.toggle('on', k === i)); name.textContent = tools[i][1] }
  tools.forEach(([icon], i) => {
    const a = i * Math.PI / 4, h = Math.PI / 8 - .012, g = svg('g', { class: 'slice' }), c = [132 * Math.sin(a), -132 * Math.cos(a)], r = Math.PI / 8
    g.append(svg('path', { d: `M${at(165, a - h)}A165 165 0 0 1 ${at(165, a + h)}L${at(98, a + r - .018)}A98 98 0 0 0 ${at(98, a - r + .018)}z` }), svg('g', { transform: `translate(${c})` }))
    g.lastChild.append(svg('use', { href: '#i-' + icon, x: -15, y: -15, width: 30, height: 30 }))
    g.onpointerenter = g.onclick = () => { held = true; on(i) }; s.append(g)
  })
  s.append(name); on(0); let i = 0
  seen(s, v => { clearInterval(s.tick); if (v && !still) s.tick = setInterval(() => { if (!held) on(i = (i + 1) % 8) }, 1100) })
  s.onpointerleave = () => held = false
}
const keys = Object.fromEntries($$('.keys li').map(l => [$('kbd', l).textContent.toLowerCase(), l]))

// ---- Film, steps, downloads -----------------------------------------------

{ const v = $('.reel video'), b = $('.reel button'); b.onclick = () => { b.remove(); v.controls = true; v.play() } }
const system = os => { $$('[data-os]').forEach(b => b.setAttribute('aria-pressed', b.dataset.os === os)); $$('[data-steps]').forEach(d => d.hidden = d.dataset.steps !== os) }
for (const b of $$('[data-os]')) b.onclick = () => system(b.dataset.os)
if (/Windows/.test(navigator.userAgent)) { system('win'); for (const g of $$('.get')) { const w = $('[data-win]', g), m = $('[data-mac]', g); if (w && m) { g.prepend(w); w.classList.remove('line'); m.classList.add('line'); w.textContent = 'Download the Windows beta' } } }

if (!still) for (const e of $$('.pair > *, .paper .top, .wrap > .book, .cards > *, .yours h2, .film > *, .open li, .safe > *, .ask > *, .last > *')) { e.classList.add('rise'); new IntersectionObserver((l, o) => { if (l.some(x => x.isIntersecting)) { e.classList.add('in'); o.disconnect() } }, { rootMargin: '0px 0px -8% 0px' }).observe(e) }

// ---- Mashi on this page ---------------------------------------------------

{
  const root = document.documentElement, ink = $('#ink'), strip = $('.strip'), say = $('output', strip), colours = ['#6ca9c6', '#f6f9fb', '#1b4a9c', '#a6d6ea'], past = []
  let tool = 'point', colour = 0, now, hush, told = {}
  const tell = (t, ms = 3800) => { say.textContent = t; say.classList.add('on'); clearTimeout(hush); hush = setTimeout(() => say.classList.remove('on'), ms) }
  function take(t) {
    tool = t; root.classList.toggle('drawing', t !== 'point'); $$('[data-tool]').forEach(b => b.setAttribute('aria-pressed', b.dataset.tool === t))
    if (t === 'point') { if (past.length) tell('Your drawing stays. The page works again.') } else if (!told[t]) { told[t] = 1; tell({ pen: 'Draw anywhere. Hold still at the end to tidy a shape.', high: 'Drag over something to mark it.', rub: 'Rub over a line to remove it.' }[t]) } else say.classList.remove('on')
  }
  const undo = () => { const u = past.pop(); u?.() }, clear = () => { const all = [...ink.children]; if (all.length) { ink.replaceChildren(); past.push(() => ink.append(...all)) } }
  for (const b of $$('[data-tool]')) b.onclick = () => take(b.dataset.tool)
  $('[data-tool-pick]').onclick = () => take('pen')
  $('[data-do=undo]').onclick = undo; $('[data-do=clear]').onclick = clear
  $('[data-do=colour]').onclick = () => { colour = (colour + 1) % colours.length; strip.style.setProperty('--c', colours[colour]); if (tool === 'point' || tool === 'rub') take('pen') }

  const spot = e => { const r = ink.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top] }
  const rub = q => { for (const p of [...ink.children]) if (p.pts.some((a, i) => { const b = p.pts[i + 1] || a, L = dist(a, b), t = L ? clamp(((q[0] - a[0]) * (b[0] - a[0]) + (q[1] - a[1]) * (b[1] - a[1])) / L / L) : 0; return dist(q, [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]) < 11 })) { const next = p.nextSibling; p.remove(); past.push(() => ink.insertBefore(p, next?.parentNode === ink ? next : null)) } }
  ink.onpointerdown = e => {
    if (e.button || now) return
    ink.setPointerCapture(e.pointerId); const q = spot(e)
    if (tool === 'rub') { now = { id: e.pointerId, rub: true }; return rub(q) }
    const high = tool === 'high', p = svg('path', { fill: 'none', stroke: high ? '#a6d6ea' : colours[colour], 'stroke-width': high ? 26 : e.pointerType === 'pen' ? 3 + 5 * e.pressure : 5, 'stroke-linecap': high ? 'butt' : 'round', 'stroke-linejoin': 'round', opacity: high ? .38 : 1, d: line([q]) })
    p.pts = [q]; ink.append(p); now = { id: e.pointerId, p, rest: q }; past.push(() => p.remove()); arm(now)
  }
  function arm(n) { clearTimeout(n.timer); n.timer = setTimeout(() => { if (now !== n || n.fixed || n.p.pts.length < 6) return; const m = meant(n.p.pts); if (!m) return; n.fixed = true; const from = n.p.pts; n.p.pts = spread(m); morph(from, m, 200, a => n.p.setAttribute('d', line(a))).then(() => n.p.setAttribute('d', line(m))) }, 480) }
  ink.onpointermove = e => {
    if (!now || e.pointerId !== now.id) return
    for (const v of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
      const q = spot(v)
      if (now.rub) { rub(q); continue }
      if (now.fixed) return
      if (dist(q, now.p.pts.at(-1)) > 2) now.p.pts.push(q)
      if (dist(q, now.rest) > 4) { now.rest = q; arm(now) }
    }
    if (now.p) now.p.setAttribute('d', smooth(now.p.pts))
  }
  ink.onpointerup = ink.onpointercancel = e => { if (now && e.pointerId === now.id) { clearTimeout(now.timer); now = null } }
  addEventListener('keydown', e => {
    if (e.metaKey || e.ctrlKey || e.altKey || /INPUT|TEXTAREA|VIDEO/.test(e.target.tagName)) return
    const k = e.key.toLowerCase(), l = keys[k]
    if (l && !e.repeat) { l.classList.add('hit-key'); setTimeout(() => l.classList.remove('hit-key'), 220) }
    if (tool === 'point') return
    const f = { p: () => take('pen'), h: () => take('high'), e: () => take('rub'), z: undo, c: clear, escape: () => take('point') }[k]
    if (f) { f(); e.preventDefault() }
  })
}

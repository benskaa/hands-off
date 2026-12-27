// Scroll position in, film time out. Every section of the page is one act of the film.
import { clamp, prog, lerp, INKS, PAPERS } from './kit.js'
import { stage } from './stage.js'
import { scenes, world, noteTex, FONTS } from './scenes.js'

const $ = s => document.querySelector(s), root = document.documentElement
const calm = matchMedia('(prefers-reduced-motion: reduce)'), small = matchMedia('(max-width: 820px)'), touch = matchMedia('(pointer: coarse)')
const smooth = k => k * k * (3 - 2 * k), over = (p, a, b, i = .12, o = .12) => smooth(Math.min(prog(p, a, a + i), 1 - prog(p, b - o, b)))

// scene and film seconds for each act; still = the moment shown when the visitor wants less motion.
// from/to: how the picture meets the act before and after it. shift: room for the text, as [x, y] shares of the screen.
const ACTS = {
  hero: { scene: 'open', t: () => Math.min(clock * .95, 5.05), still: 4.9, shift: m => [0, m ? .17 : .16] },
  agents: { scene: 'open', t: [5.1, 15.1], still: 12.6, shift: (m, p) => [0, .16 * (1 - prog(p, 0, .3))], to: 'dip', text: [.56, .93] },
  time: { scene: 'city', t: [15.2, 21.6], still: 17.6, from: 'dip', text: [.12, .56] },
  power: { scene: 'city', t: [21.6, 22.8], still: 22.8, shift: (m, p) => [0, .1 * smooth(prog(p, 0, .3))], to: 'dip', text: [.16, .97] },
  reach: { scene: 'reach', t: [26, 31.35], still: 30.6, shift: (m) => [0, m ? .12 : .04], from: 'dip', text: [.14, 1.2] },
  slam: { scene: 'slam', t: [0, 0], still: 0, to: 'dip' },
  card: { text: [.1, .9] },
  words: { scene: 'slam', t: [0, 0], still: 0, shift: m => m ? [0, .24] : [-.19, 0], from: 'dip', to: 'dip' },
  nights: { scene: 'awake', t: [38.05, 40.95], still: 38.5, shift: m => m ? [0, .16] : [.1, 0], from: 'dip', to: 'dip' },
  screens: { scene: 'row', t: [41, 43.95], still: 43.9, shift: m => [0, m ? .12 : .05], from: 'dip', to: 'dip' },
  locked: { scene: 'locked', t: [44, 46.9], still: 45.4, shift: m => m ? [0, .2] : [.11, 0], from: 'dip', to: 'dip' },
  morning: { scene: 'morning', t: [47, 54.35], still: 50, from: 'dip', text: [.2, .6] },
  logo: { scene: 'logo', t: [54.4, 57], still: 57, shift: m => [0, m ? .02 : -.01] },
}
let clock = 0

// ---------- things to touch ----------
const note = { text: $('#text').value, paper: 'Yellow', ink: 'Black', style: 'Bold' }
const paint = () => { noteTex.redraw(note.text, note.paper, note.ink, note.style); world.edit = 0 }
function choices(id, names, look, key) {
  $(id).append(...names.map(n => { const l = document.createElement('label'), i = Object.assign(document.createElement('input'), { type: 'radio', name: key, value: n, checked: note[key] === n }); i.setAttribute('aria-label', n); look(l, n); l.prepend(i); i.addEventListener('change', () => { note[key] = n; paint() }); return l }))
}
choices('#style', Object.keys(FONTS), (l, n) => { l.append(n); l.style.fontFamily = FONTS[n] }, 'style')
choices('#ink', Object.keys(INKS), (l, n) => { l.title = n; l.style.setProperty('--c', INKS[n]) }, 'ink')
choices('#paper', Object.keys(PAPERS), (l, n) => { l.title = n; l.style.setProperty('--c', PAPERS[n][1]) }, 'paper')
$('#text').addEventListener('input', e => { note.text = e.target.value; paint() })
$('#editor').addEventListener('submit', e => e.preventDefault())

let awake = true
$('#awake').addEventListener('click', () => { awake = !awake; $('#awake').setAttribute('aria-checked', awake); $('#awake-says').textContent = awake ? 'Awake again. The work goes on.' : 'Asleep. So is all the work.' })

let tries = 0
const NO = ['Wrong password.', 'Also wrong.', 'Still wrong. They all are.', 'You are very determined.']
$('#guess').addEventListener('input', e => { world.typed = e.target.value.length })
$('#login').addEventListener('submit', e => { e.preventDefault(); if (!$('#guess').value) return; $('#guess').value = ''; world.typed = 0; world.wrong = 0; $('#login-says').textContent = NO[Math.min(tries++, NO.length - 1)]; const f = $('#login'); f.classList.remove('no'); void f.offsetWidth; f.classList.add('no') })

const film = $('#film'), video = film.querySelector('video')
document.querySelectorAll('[data-film]').forEach(b => b.addEventListener('click', () => { film.showModal(); video.play().catch(() => {}) }))
film.addEventListener('close', () => video.pause())
if (location.hash === '#film') film.showModal() // a link straight to the video; it waits for the play button

// ---------- letters come out of the dark ----------
const letters = new Map()
function split(h) {
  const text = h.textContent, all = []; h.setAttribute('aria-label', text); h.textContent = ''
  text.split(' ').forEach((w, i) => { if (i) h.append(' '); const word = document.createElement('span'); word.ariaHidden = 'true'; for (const c of w) { const s = document.createElement('span'); s.textContent = c; s.style.display = 'inline-block'; word.append(s); all.push(s) } h.append(word) })
  letters.set(h, all)
}

// ---------- the page as a film strip ----------
const strip = [...document.querySelectorAll('[data-act]')].map(el => ({ el, name: el.dataset.act, act: ACTS[el.dataset.act], h2: el.querySelector('[data-letters]'), extra: el.querySelector('.extra'), title: el.querySelector('.title') }))
let vh = 1, end = 1, S, Q, y = 0, last = 0, before = null, key = ''
function measure() {
  vh = innerHeight; for (const a of strip) { const r = a.el.getBoundingClientRect(); a.top = r.top + scrollY; a.h = r.height } end = $('#install').getBoundingClientRect().top + scrollY
  const c = $('#stage'), w = c.clientWidth, h = c.clientHeight; if (S && (S.w !== w || Math.abs(S.h - h) > 1)) { S.w = w; S.h = h; S.resize(w, h); world.side = clamp((S.aspect - .9) / 1.3); key = '' }
}
/** The act under the middle of the screen, and how far through it we are, 0 to 1. */
function where(y) { const m = y + vh / 2; let a = strip[0]; for (const s of strip) if (s.top <= m) a = s; return [a, clamp((m - a.top) / a.h)] }

function words(a, p) {
  const { act, h2, extra, title } = a, [t0, t1] = act.text || [0, 1]
  if (h2) { const L = letters.get(h2), n = L.length, k = prog(p, t0, t0 + .16), o = act.text[1] > 1 ? 1 : 1 - smooth(prog(p, t1 - .1, t1)); L.forEach((s, i) => { const q = 1 - Math.pow(1 - clamp(k * 1.6 - i / n * .6), 3); s.style.opacity = (q * o).toFixed(3); s.style.transform = q < 1 ? `translateY(${((1 - q) * .16).toFixed(3)}em)` : '' }) }
  if (extra) { const e = smooth(prog(p, t0 + .2, t0 + .32)) * (t1 > 1 ? 1 : 1 - smooth(prog(p, t1 - .1, t1))); extra.style.opacity = e.toFixed(3); extra.style.visibility = e < .02 ? 'hidden' : '' }
  if (title && a.name === 'card') { const e = over(p, .22, .8, .06, .14); title.style.opacity = e.toFixed(3); title.style.transform = `scale(${lerp(.94, 1.06, p).toFixed(4)})` }
  if (title && a.name === 'logo') title.parentNode.style.opacity = smooth(prog(p, .36, .52)).toFixed(3)
}

// Lower the resolution if this computer cannot keep up, but only for as long as that helps.
let spent = 0, frames = -30, was = 0
function pace(dt) {
  if (++frames <= 0) return; spent += dt; if (frames < 50) return
  const mean = spent / frames; frames = -10; spent = 0
  if (was && mean > was * .88) { S.scale = Math.min(1, S.scale / .8); was = 0; frames = -600 } // it did not help
  else if (mean > .026 && S.scale > .55) { was = mean; S.scale *= .8 } else was = 0
}
function frame(ms) {
  requestAnimationFrame(frame); const dt = Math.min((ms - last) / 1000 || 0, .1); last = ms
  if (document.hidden || film.open) return
  if (scrollY > end + 40) { $('#bar').classList.add('away'); return }
  $('#bar').classList.toggle('away', scrollY > end - 70)
  const still = calm.matches; clock += dt; world.edit += dt; world.wrong += dt; world.mouse.on *= Math.exp(-dt * .9)
  y = still ? scrollY : lerp(y, scrollY, 1 - Math.exp(-dt * 10)); if (Math.abs(y - scrollY) < .3) y = scrollY
  world.doze = still ? +!awake : clamp(world.doze + (awake ? 1 : -1) * -dt * 1.6)
  const [a, p] = where(y), { act } = a
  if (a !== before) {
    // the note falls when you come from the hand; from below it already hangs there
    if (a.name === 'slam') world.slam = before?.name === 'reach' || pressed ? 0 : 99; else if (a.name === 'words') world.slam = 99
    pressed = false; before = a
  } else if (a.name === 'slam') world.slam += dt
  if (still) world.slam = 99; else for (const s of strip) if (s.top < y + vh * 1.2 && s.top + s.h > y - vh * .2) words(s, s === a ? p : s.top > a.top ? 0 : 1)
  if (!act.scene) { if (key !== 'dark') { S.canvas.style.visibility = 'hidden'; key = 'dark' } return }
  if (key === 'dark' || S.canvas.style.visibility) { S.canvas.style.visibility = ''; key = '' }
  const t = still ? act.still : typeof act.t === 'function' ? act.t() : lerp(act.t[0], act.t[1], p)
  if (still) { const k = [a.name, awake, world.typed, note.text, note.paper, note.ink, note.style].join(); if (k === key) return; key = k }
  const dip = .32 * vh / a.h, fade = still ? 1 : (act.from === 'dip' ? smooth(prog(p, 0, dip)) : 1) * (act.to === 'dip' ? 1 - smooth(prog(p, 1 - dip, 1)) : 1)
  world.back = a.name === 'words' && S.aspect >= 1.1 ? 1.5 : 0
  const [ox, oy] = act.shift?.(S.aspect < 1.1, still ? 1 : p) || [0, 0]
  S.draw(Q[act.scene], t, still ? 20 : clock, fade, ox, oy)
  pace(dt)
}

let pressed = false
function hit() { const s = strip.find(a => a.name === 'slam'); if (before === s) { world.slam = 0; return } pressed = true; $('#hit').classList.add('down'); setTimeout(() => $('#hit').classList.remove('down'), 200); scrollTo({ top: s.top + vh * .02, behavior: 'instant' }); y = scrollY }
$('#hit').addEventListener('click', hit)
addEventListener('keydown', e => { if (e.ctrlKey && e.altKey && e.metaKey && e.code === 'KeyH') { e.preventDefault(); hit() } })
addEventListener('pointermove', e => { const m = world.mouse; m.x = e.clientX / innerWidth * 2 - 1; m.y = 1 - e.clientY / innerHeight * 2; m.on = Math.min(1, m.on + .08) }, { passive: true })

async function start() {
  const hand = fetch('hand.bin').then(r => { if (!r.ok) throw Error('hand'); return r.arrayBuffer() })
  await Promise.all(['64px Overused', '64px Caveat', '64px CaveatBold', '64px ReenieBeanie'].map(f => document.fonts.load(f)))
  const light = small.matches || touch.matches
  S = stage($('#stage'), { budget: light ? 1.3e6 : 2.6e6 }); Q = scenes(S.env, await hand, { dots: light ? 45000 : 90000, mirror: !light, upload: l => S.upload(l) })
  paint(); world.edit = 9
  if (!calm.matches) document.querySelectorAll('[data-letters]').forEach(split)
  root.classList.add('live'); measure(); if (location.hash === '#install') $('#install').scrollIntoView(); y = scrollY; new ResizeObserver(measure).observe(document.body); addEventListener('resize', measure)
  calm.addEventListener('change', () => location.reload())
  S.compile(Object.values(Q)); requestAnimationFrame(frame); return 'ok'
}
// Without WebGL the page is still a page: all the text, a still picture behind it.
window.ready = start().catch(e => { console.warn(e); return String(e) })

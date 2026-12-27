// The film's scenes, one function per shot. t is film time and comes from the scroll position;
// now is a clock that always runs, so the agents keep working when the page stands still.
import { THREE, clamp, lerp, prog, outExpo, inExpo, outCubic, inCubic, inOut, ring, kick, rnd, flat, canvasTex, rr, person, PAPERS, SF, note, laptop, monitor, mug, stopSign } from './kit.js'
import { agents, hand } from './clouds.js'

const V = (x, y, z) => new THREE.Vector3(x, y, z)
const smooth = k => k * k * (3 - 2 * k), seg = (t, a, b) => smooth(prog(t, a, b))
const win = (t, a, b, i = .7, o = .6) => Math.min(seg(t, a, a + i), 1 - seg(t, b - o, b))
const PROMPT = "Build it. I'm going to bed."
const breathe = (t, s = 1) => [Math.sin(t * .7) * .006 * s + Math.sin(t * 1.9 + 1) * .002 * s, Math.sin(t * .9 + 2) * .005 * s]

/** What the visitor has changed. The page writes, the scenes read. */
export const world = {
  doze: 0,                  // 0 awake, 1 asleep
  slam: -1,                 // seconds since the note came down
  edit: 9,                  // seconds since the note was last written on
  typed: 0, wrong: 9,       // the fake login: characters in the field, seconds since the last refusal
  mouse: { x: 0, y: 0, on: 0 }, // -1..1, and how much it moved lately
  side: 1,                  // 1 on a wide screen, 0 on a tall one: how far the subject may sit off centre
  back: 0,                  // how far the camera stands back from the hanging note
}

// ---------- textures ----------
const TASKS = ['reading the codebase', 'writing tests', 'fixing the flaky one', 'refactoring', 'checking types', 'updating docs', 'running the build', 'reviewing the diff']
// The laptop's screen is a loop of LOOP pictures, made once: sending a new one to the graphics card costs too much.
const LOOP = 12
const term = (step, done) => {
  const t = canvasTex(1024, 640, (x, w, h) => {
    x.scale(w / 1600, h / 1000); x.fillStyle = '#05070c'; x.fillRect(0, 0, 1600, 1000); x.textBaseline = 'middle'
    for (let p = 0; p < 6; p++) {
      const a = 30 + (p % 3) * 520, b = 40 + Math.floor(p / 3) * 480; x.fillStyle = '#0b0f18'; rr(x, a, b, 500, 455, 18); x.fill()
      x.save(); rr(x, a, b, 500, 455, 18); x.clip(); x.font = '600 24px ui-monospace, Menlo, monospace'; x.fillStyle = done ? '#8ff0b0' : '#dfe8ff'; x.fillText((done ? '✓ ' : '◐◓◑◒'[(step + p) % 4] + ' ') + 'agent ' + (p + 1), a + 26, b + 38)
      x.font = '400 19px ui-monospace, Menlo, monospace'; const n = step * (p % 2 ? 1 : 2)
      for (let i = 0; i < 13; i++) { const id = (n + i) % LOOP + p * 9, y = b + 84 + i * 28; x.fillStyle = `rgba(150,180,235,${.25 + i * .05})`; if (rnd(id, p) < .3) x.fillText('› ' + TASKS[Math.floor(rnd(id, p + 3) * 8)], a + 26, y); else { let q = a + 26 + (rnd(id, 5) < .5 ? 24 : 0); for (let k = 0; k < 3; k++) { const l = 30 + rnd(id * 3 + k, p) * 110; rr(x, q, y - 5, l, 9, 4); x.fill(); q += l + 12 } } }
      x.restore()
    }
  }); t.redraw(1); return t
}
const screen = { loop: [], done: null }
const lockTex = () => canvasTex(1600, 1000, (x, w, h, day, time, dots, dx) => {
  x.fillStyle = '#2B1B6B'; x.fillRect(0, 0, w, h)
  const blob = (cx, cy, r, c) => { const g = x.createRadialGradient(cx * w, cy * h, 0, cx * w, cy * h, r * w); g.addColorStop(0, c); g.addColorStop(.25, c + 'aa'); g.addColorStop(1, c + '00'); x.fillStyle = g; x.fillRect(0, 0, w, h) }
  blob(.85, .1, .55, '#3C5BE8'); blob(.2, .95, .6, '#E8467C'); blob(.75, .9, .42, '#FFB35C'); x.fillStyle = 'rgba(0,0,0,.24)'; x.fillRect(0, 0, w, h)
  x.textAlign = 'center'; x.fillStyle = 'rgba(255,255,255,.95)'; x.font = `500 46px ${SF}`; x.fillText(day, w / 2, 180); x.font = `600 200px ${SF}`; x.fillText(time, w / 2, 365)
  const y = 655, c = w / 2 + dx; person(x, w / 2, y, 72); x.textAlign = 'center'; x.fillStyle = '#fff'; x.font = `600 34px ${SF}`; x.fillText('Definitely Locked', w / 2, y + 122)
  x.fillStyle = 'rgba(255,255,255,.28)'; rr(x, c - 215, y + 152, 430, 62, 31); x.fill()
  if (!dots) { x.fillStyle = 'rgba(255,255,255,.75)'; x.font = `400 27px ${SF}`; x.fillText('Enter Password', c, y + 192) }
  else { x.fillStyle = '#fff'; const n = Math.min(dots, 14); for (let i = 0; i < n; i++) { x.beginPath(); x.arc(c + (i - (n - 1) / 2) * 24, y + 183, 7.5, 0, 7); x.fill() } }
})
// studio light lifts dark colours, so the ink on the 3D note is darker than in the app
const DEEP = { Blue: '#0b1a6b', Black: '#050506', Red: '#a30c12', Green: '#04451f' }
export const FONTS = { Regular: 'Caveat', Bold: 'CaveatBold', Sloppy: 'ReenieBeanie' }
/** One note for the whole page, so the visitor's own words also hang on every other screen. */
export const noteTex = canvasTex(1600, 1132, (x, w, h, str, paper, ink, style) => {
  const g = x.createLinearGradient(0, 0, 0, h); PAPERS[paper].forEach((c, i) => g.addColorStop(i, c)); x.fillStyle = g; x.fillRect(0, 0, w, h)
  if (paper !== 'White') { x.fillStyle = 'rgba(0,0,0,.05)'; x.fillRect(0, 0, w, 136) }
  let fs = 430, L; const wide = () => Math.max(...L.map(s => x.measureText(s).width))
  // long lines wrap, then everything shrinks until it fits, like in the app
  for (; fs > 40; fs -= 10) {
    x.font = `${fs}px ${FONTS[style]}, "Marker Felt", cursive`; L = []
    for (const line of str.split('\n')) { let cur = ''; for (const word of line.split(' ')) { const next = cur ? cur + ' ' + word : word; if (cur && fs < 260 && x.measureText(next).width > w - 230) { L.push(cur); cur = word } else cur = next } L.push(cur) }
    if (wide() <= w - 230 && fs * .92 * L.length <= h - 240) break
  }
  x.fillStyle = DEEP[ink]; x.textAlign = 'center'; x.textBaseline = 'middle'; L.forEach((s, i) => x.fillText(s, w / 2, h / 2 + 40 + (i - (L.length - 1) / 2) * fs * .92))
})
const glowTex = stops => { const t = canvasTex(512, 512, x => { const g = x.createRadialGradient(256, 256, 0, 256, 256, 256); stops.forEach(([k, c]) => g.addColorStop(k, c)); x.fillStyle = g; x.fillRect(0, 0, 512, 512) }); t.redraw(1); return t }

function base(env) {
  const scene = new THREE.Scene(), cam = new THREE.PerspectiveCamera(26, 1, .006, 120); scene.background = new THREE.Color('#010103'); scene.environment = env; scene.add(cam)
  const sun = new THREE.DirectionalLight('#fff', 0); sun.position.set(-4, 5, -3); sun.castShadow = true; sun.shadow.mapSize.set(1024, 1024); sun.shadow.bias = -.0004; sun.shadow.normalBias = .015; sun.shadow.radius = 5
  Object.assign(sun.shadow.camera, { left: -5, right: 5, top: 5, bottom: -5, near: .5, far: 30 }); scene.add(sun, sun.target)
  const S = { scene, cam, sun, look: V(0, 0, 0), ca: 0, flash: 0, bloom: 1, fade: 1, fov: 26, roll: 0 }
  S.aim = (x, y, z, a, b, c, fov = 26, roll = 0) => { cam.position.set(x, y, z); S.look.set(a, b, c); S.roll = roll; S.fov = fov }
  return S
}

// ================================================================ the desk at night
function desk(env, handData, { dots, mirror }) {
  const S = base(env), { scene } = S, tex = screen.loop[0], lockT = lockTex()
  // everything exists twice: the second copy hangs under a near-black desk as its reflection
  const first = agents(dots)
  const mk = A => { const g = new THREE.Group(), L = laptop(tex), N = note(noteTex), cup = mug(); N.scale.setScalar(.335); A.position.set(0, .13, -.02); L.screen.material = flat('#fff', { map: tex }); g.add(L, N, A, cup); return { g, L, N, A, cup } }
  const second = new THREE.Points(first.geometry, first.material); second.frustumCulled = false; second.renderOrder = 2
  const a = mk(first), b = mk(second); b.g.scale.y = -1; scene.add(a.g, b.g); S.mirror = on => { mirror = on }
  const top = new THREE.Mesh(new THREE.PlaneGeometry(60, 60), new THREE.MeshBasicMaterial({ color: '#010103', transparent: true, opacity: .84 })); top.rotation.x = -Math.PI / 2; top.position.y = -.002; top.renderOrder = 1; scene.add(top)
  const shade = new THREE.Mesh(new THREE.PlaneGeometry(60, 60), new THREE.MeshStandardMaterial({ color: '#8a8580', roughness: .7, transparent: true, opacity: 0, depthWrite: false })); shade.rotation.x = -Math.PI / 2; shade.receiveShadow = true; shade.renderOrder = 1; scene.add(shade)
  const h = hand(handData); scene.add(h)
  const spill = new THREE.PointLight('#8fb4ff', 0, 7, 1.6); spill.position.set(0, 1.1, .3); scene.add(spill)
  const back = new THREE.Mesh(new THREE.PlaneGeometry(26, 26), new THREE.MeshBasicMaterial({ map: glowTex([[0, 'rgba(255,214,150,1)'], [.1, 'rgba(255,160,80,.85)'], [.3, 'rgba(220,90,50,.4)'], [.6, 'rgba(90,40,70,.14)'], [1, 'rgba(10,10,30,0)']]), transparent: true, depthWrite: false })); back.position.z = -11; scene.add(back)
  const U = a.A.U, HU = h.U, ink = 170000 / dots // fewer dots, so each one shines more
  const each = f => { f(a); f(b) }
  const state = o => {
    const d = { laptop: 1, env: .5, screen: 1, note: 0, city: 1, hand: 0, cup: 0, spill: .8, sun: 0, shade: 0, back: 0, rot: 0, lock: 0, done: 0, tick: 0, ...o }
    b.g.visible = mirror && d.laptop > 0
    each(k => { k.L.visible = d.laptop > 0; k.N.visible = !!d.note; k.A.visible = !!d.city; k.cup.visible = !!d.cup; k.cup.position.set(2.45, 0, .5); k.cup.rotation.y = .5; const m = k.L.screen.material, want = d.lock ? lockT : d.done ? screen.done : screen.loop[Math.floor(d.tick * 4) % LOOP]; m.map = want; m.color.setScalar(d.screen) })
    scene.environmentIntensity = d.env; scene.environmentRotation.set(0, d.rot, 0); h.visible = !!d.hand; spill.intensity = d.spill; S.sun.intensity = d.sun; S.sun.castShadow = d.sun > .5; shade.material.opacity = d.shade; shade.visible = d.shade > 0; back.visible = d.back > 0; back.material.opacity = d.back; top.visible = d.laptop > 0
  }
  const ray = new THREE.Raycaster(), plane = new THREE.Plane(), hit = V(0, 0, 0), eye = V(0, 0, 0), tip = V(0, -9, 0)
  /** The dots shy away from the pointer, as they will from the hand. Call after aim(). */
  const shy = (height, k = 1) => {
    const { x, y, on } = world.mouse; if (on < .01) { U.scare.value = 0; return }
    S.place(); ray.setFromCamera({ x, y }, S.cam)
    if (height === null) plane.setFromNormalAndCoplanarPoint(S.cam.getWorldDirection(eye).negate(), eye.clone().set(0, U.C.value.y + .13, 0)); else plane.set(V(0, 1, 0), -height)
    if (ray.ray.intersectPlane(plane, hit)) { tip.lerp(hit.sub(a.A.position), .25); U.tip.value.copy(tip); U.scare.value = on * k }
  }
  const reset = now => { Object.entries({ T: now, level: 12, gal: 1, build: 1, grow: 1, dim: ink ** .7, shock: 0, scare: 0, fold: 0, warm: 0, size: .0042 * ink ** .15, maxPx: 34 }).forEach(([k, v]) => U[k].value = v); U.C.value.set(0, .9, 0); HU.burst.value = 0; HU.dim.value = 1; HU.T.value = now; HU.key.value.set(-.4, .5, -.8).normalize(); h.body.visible = true; pm.visible = false; S.ca = S.flash = 0; S.bloom = .8; S.fade = 1 }
  const dim = v => { U.dim.value = v * ink ** .7 }
  const hang = (t, amp = 1) => { const e = world.edit, m = world.mouse.x * .02; each(k => { k.N.position.set(0, 2.27, -.98); k.N.rotation.set(-.13 - Math.abs(ring(t, .8, 1.6)) * .3 * amp, 0, -.03 + ring(t, 1.1, 1.3) * .1 * amp + ring(e, 1.3, 2.2) * .022 - m); k.N.bend(.1 + Math.abs(ring(t, 1.1, 2)) * .8 * amp + Math.abs(ring(e, 1.2, 2.4)) * .16, ring(t, 1.6, 2) * .25 * amp) }) }

  // ---- one dot, a prompt, then everyone
  const prompt = canvasTex(1800, 200, (x, w, hh, n, al) => { x.clearRect(0, 0, w, hh); x.globalAlpha = al; x.fillStyle = '#fff'; x.font = '64px Overused'; x.letterSpacing = '-1px'; x.textBaseline = 'middle'; x.fillText(PROMPT.slice(0, n), 10, 100) })
  const pm = new THREE.Mesh(new THREE.PlaneGeometry(1.8, .2), new THREE.MeshBasicMaterial({ map: prompt, transparent: true, depthTest: false, depthWrite: false })); scene.add(pm)
  const ruler = document.createElement('canvas').getContext('2d'); ruler.font = '64px Overused'; ruler.letterSpacing = '-1px'
  const widths = Array.from({ length: PROMPT.length + 1 }, (_, i) => ruler.measureText(PROMPT.slice(0, i)).width / 1000)
  function open(t, now) {
    reset(now); state({ laptop: 0, env: 0, spill: 0, screen: 0 }); const go = 5.6, wd0 = widths.at(-1)
    const n = Math.floor(PROMPT.length * clamp((t - 2.1) / 2.5)), al = 1 - seg(t, 5.2, 5.6), wd = widths[n]
    prompt.redraw(n, Math.round(al * 24) / 24); pm.visible = t < go && n > 0
    const back_ = inOut(prog(t, 5.15, 5.65)), off = lerp(0, wd / 2 + .03, 1 - back_) * (n ? 1 : 0), cy = .9 + .13
    U.C.value.set(off, .9, 0); pm.position.set(off - wd - .035 + .9 - .01, cy, 0)
    const blink = t < 2 ? .5 + .5 * Math.cos((t - .9) * 6.283) : t < 4.6 ? 1 : .55 + .45 * Math.cos(now * 5)
    U.level.value = t < go ? 0 : Math.min(12, (t - go) * lerp(1.65, 3.1, prog(t, go, 9.4))); U.gal.value = prog(t, 8.7, 11.3); U.build.value = 0
    U.size.value = .0042 * (t < go ? 1 : lerp(1, ink ** .15, prog(t, go, 9))); const d1 = t < go ? seg(t, .35, 1.1) * lerp(.35, 1, blink) * (1 + (t > 5.4 ? inExpo(prog(t, 5.4, 5.6)) * 2 : 0)) : lerp(1.6, .5, prog(t, go, 9.6)) * (1 - .5 * win(t, 11.2, 14.7, .8, .6))
    U.dim.value = d1 * lerp(1, ink ** .7, prog(t, go, 9)); S.bloom = 1.4
    const k = inOut(prog(t, 5.4, 10.8)), o = .5 * inOut(prog(t, 7, 15.2)) + world.mouse.x * .06 * k, d = lerp(2.6, 3.7, k) - inCubic(prog(t, 11, 15.2)) * 1.6, el = lerp(0, .42, inOut(prog(t, 8, 12.5)))
    S.aim(Math.sin(o) * d * Math.cos(el), cy + Math.sin(el) * d, Math.cos(o) * d * Math.cos(el), 0, cy, 0, 26, o * .12)
    if (t > 7) shy(null, 1.4 * prog(t, 7, 8.5))
  }
  // ---- the city goes up; one long pull back to a laptop in the dark
  function city(t, now) {
    const u = t - 15.2, doze = world.doze, on = seg(t, 18.6, 21)
    reset(now); state({ env: on * .55 * (1 - doze * .8), screen: on * lerp(1, .012, doze), spill: on * 1.5 * (1 - doze), tick: now * (1 - doze), rot: t * .05 })
    U.build.value = lerp(.35, 1, outCubic(prog(u, 0, 2.6))); U.grow.value = lerp(.02, 1, prog(u, .3, 4.6)) * lerp(1, .5, doze); dim(lerp(1, .75, on) * (1 - .5 * win(t, 15.8, 18.6)) * lerp(1, .05, doze))
    const k = prog(u, 0, 7.6), e = inOut(k), [bx, by] = breathe(now), x = .058
    const z = lerp(-.42, 7.1, Math.pow(e, 1.55)), y = lerp(.24, 1.75, Math.pow(e, 1.35)); S.aim(lerp(x, 0, seg(k, .3, .75)) + bx + world.mouse.x * .25 * e, y + by, z, lerp(x, 0, e) + bx * .4, lerp(.36, .78, e), lerp(-3, -.45, seg(k, .1, .8)), lerp(40, 26, e), (1 - e) * .03)
    S.bloom = 1.15; if (e > .15) shy(.35, 1.5 * prog(e, .15, .5) * (1 - doze))
  }
  // ---- somebody comes; the hand goes where the pointer goes
  let px = 0, py = 0
  function reach(t, now) {
    const u = t - 26, k = inOut(prog(u, .3, 4.9)); reset(now); state({ env: .32, screen: .8, spill: 1.1, hand: 1, tick: now, rot: 1.3 })
    px += (world.mouse.x * .3 * k - px) * .06; py += (world.mouse.y * .12 * k - py) * .06
    const tx = .52 + px, tz = .2, y = lerp(1.75, .72, k) + py + Math.sin(now * 5) * .006, jit = Math.sin(now * 13) * .002
    h.point(tx + lerp(1.7, 0, k) + jit, y, tz + lerp(.9, 0, k), Math.PI - .42 + (1 - k) * -.2, lerp(-.28, -.62, k), .12); U.tip.value.set(tx, y - .13, tz + .02); U.scare.value = seg(u, 2.2, 5) * 1.25
    HU.dim.value = seg(u, 0, 1.4) * .95; HU.under.value = lerp(.5, 1.5, k); dim(.68 + Math.sin(now * 31) * .05 * seg(u, 3, 5)); U.grow.value = lerp(.95, .55, seg(u, 2.5, 5.2))
    const [bx, by] = breathe(now, 1.6), q = inOut(prog(u, 0, 5.45)), s = world.side; S.aim(lerp(-2.1, -1.35, q) + bx, lerp(.5, .42, q) + by, lerp(3.1, 2.15, q) + (1 - s) * .5, lerp(.5, .42, q), lerp(.98, .62, q), 0, 30, lerp(.02, -.035, q))
  }
  // ---- the note comes down in real time, however fast the visitor scrolls
  function slam(t, now) {
    const u = Math.max(world.slam, 0), drop = clamp(u / .05), slow = u < .12 ? u * 2.2 : .264 + (1 - Math.exp(-(u - .12) * .75)) * 1.5; reset(now)
    state({ env: lerp(1.5, .8, outExpo(prog(u, 0, 2))), rot: .4 + Math.min(u, 4) * .12, screen: .75, note: 1, hand: u < 5, spill: .15, tick: now, sun: 2.1 }); S.sun.color.set('#fff'); S.sun.position.set(1.6, 4.4, 7)
    hang(u); each(k => { k.N.position.y += (1 - drop) * 2.4; k.L.open(102 + ring(u, 3, 5) * 4) })
    h.point(1.05, .72, .75, Math.PI - .42, -.55, .12); h.body.visible = false; HU.burst.value = slow * 1.25; HU.dim.value = 2.4 * (1 - prog(u, 3.5, 5)); HU.under.value = 1; U.shock.value = kick(u, 1.5) * .9 + .12; U.grow.value = .5; dim(.5)
    const k = outExpo(prog(u, 0, 3.6)), sh = kick(u, 6) * .06, [bx, by] = breathe(now); S.aim(Math.sin(now * 60) * sh + lerp(.15, -.28, Math.min(u / 3.9, 1)) + bx + world.mouse.x * .3 * k, lerp(1.36, 1.28, k) + Math.cos(now * 71) * sh + by, lerp(3.9, 6.1, k) + world.back, 0, lerp(1.32, 1.12, k), -.7, 26, lerp(.03, -.004, k)); S.bloom = .45; S.flash = kick(u, 20) * .7; S.ca = kick(u, 5) * 1.6
  }
  // ---- awake through the night; the sun goes round twice
  function awake(t, now) {
    const u = t - 38, a_ = u / 3 * 4 * Math.PI, el = Math.sin(a_), up = clamp(el * 1.6 + .1), s = world.side; reset(now); each(k => k.L.open(102)); state({ env: .35 + up * .35, rot: a_ * .5, note: 1, spill: .3 * (1 - up), sun: .35 + up * 3.4, shade: .42 * up + .001, tick: now }); hang(9)
    S.sun.color.set('#ff9a52').lerp(new THREE.Color('#fff3dd'), clamp(el * 1.3)); S.sun.position.set(-Math.cos(a_) * 7, .9 + Math.max(0, el) * 4.5, 3.2); dim(.8 - up * .25)
    const [bx, by] = breathe(now), sx = -1.35 * s; S.aim(sx - 1.65 + u * .16 + bx + world.mouse.x * .2, 1.05 + by, 5.4 - u * .1, sx + u * .05, .98, -.4, 27); shy(.35, 1.2)
  }
  // ---- looks locked; the hand thinks again
  let shyHand = 0
  function locked(t, now) {
    const u = t - 44, s = world.side, d = new Date(), no = world.wrong < 1.4 ? 1 : 0; shyHand += (no - shyHand) * .08; const k = (u < 1.1 ? inOut(prog(u, 0, 1.1)) : 1 - inOut(prog(u, 2.2, 3))) * (1 - shyHand)
    reset(now); state({ env: .42, rot: 2.1, lock: 1, screen: 1.05, spill: 1.1, hand: 1, city: 0 })
    lockT.redraw(d.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' }), d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }), world.typed, world.wrong < .45 ? Math.round(Math.sin(world.wrong / .45 * Math.PI * 6) * 26) : 0)
    h.point(lerp(2.7, lerp(1.12, .8, s), k) + Math.sin(now * 9) * .004, lerp(1.25, 1, k), lerp(1.4, .25, k), Math.PI - .5, lerp(-.15, -.3, k), .1); HU.dim.value = .95; HU.under.value = .8; HU.key.value.set(-.7, .3, -.6).normalize()
    const [bx, by] = breathe(now), sx = -1.02 * s; S.aim(sx - .68 + bx + world.mouse.x * .2, 1.35 + by, 5.9, sx, 1.12, -.6, 27)
  }
  // ---- morning, then everything folds into one dot
  function morning(t, now) {
    const u = t - 47, r = inOut(prog(u, 0, 3.6)), f = prog(t, 51.3, 53.6), out = seg(t, 51.5, 53); reset(now)
    state({ env: lerp(.35, 1.25, r) * (1 - out), rot: 2.6 + u * .1, note: 1, cup: 1, screen: 1 - out, back: r * .95 * (1 - out), sun: (.3 + r * 2.4) * (1 - out), spill: .25 * (1 - out), tick: t > 48.5 ? 0 : now, done: t > 48.5 ? 1 : 0, laptop: out < 1 ? 1 : 0 }); if (out >= 1) each(k => { k.N.visible = k.cup.visible = false })
    back.position.set(1.5, lerp(-7, .6, r), -11); S.sun.color.set('#ffb070'); S.sun.position.set(3.5, 3.2, -6); hang(9); if (out > .02) each(k => { k.N.position.y += inCubic(out) * 5 })
    U.warm.value = r * (1 - f); dim(lerp(.75, 1.15, r) * (1 + f * .3)); U.fold.value = f; if (f >= 1) U.dim.value = 1
    const e = inOut(prog(u, 0, 5)), [bx, by] = breathe(now), q = inOut(prog(t, 51, 54)); S.aim(lerp(lerp(2.5, .4, e), 0, q) + (bx + world.mouse.x * .2) * (1 - q), lerp(lerp(.75, 1.25, e), 1.03, q) + by * (1 - q), lerp(lerp(6.9, 7.8, e), 2.6, q), 0, lerp(lerp(1.52, 1.42, e), 1.03, q), lerp(-.4, 0, q), 26); S.bloom = lerp(.7, 1.3, q)
    if (q < .05) shy(.35, 1.2)
  }
  const wrap = update => ({ S, update }); return { open: wrap(open), city: wrap(city), reach: wrap(reach), slam: wrap(slam), awake: wrap(awake), locked: wrap(locked), morning: wrap(morning) }
}

// ================================================================ every screen
function row(env, mirror) {
  const S = base(env), G = [], tx = [0, 3, 7].map(i => screen.loop[i])
  for (const flip of mirror ? [1, -1] : [1]) { const w = new THREE.Group(); w.scale.y = flip; S.scene.add(w); for (let i = 0; i < 9; i++) { const m = monitor(tx[i % 3]), n = note(noteTex); m.position.set((i - 2) * 3.75, 0, 0); n.scale.setScalar(.31); m.add(n); w.add(m); G.push({ n, i }) } }
  const f = new THREE.Mesh(new THREE.PlaneGeometry(90, 60), new THREE.MeshBasicMaterial({ color: '#010103', transparent: true, opacity: .84 })); f.rotation.x = -Math.PI / 2; f.position.y = -.002; S.scene.add(f)
  S.scene.environmentIntensity = .5; S.sun.intensity = 2; S.sun.castShadow = false; S.sun.position.set(-3, 5, 7)
  return { S, update: (t, now) => {
    const u = t - 41; S.bloom = .55; S.scene.environmentRotation.set(0, .5 + u * .2, 0)
    for (const { n, i } of G) { const q = u - .35 - i * .22; n.visible = q > -.08; n.position.set(0, 2.96 + (1 - clamp((q + .08) / .08)) * 2, .1); n.rotation.z = -.02 + ring(q, 1.3, 2) * .16 * (i % 2 ? 1 : -1) + Math.sin(now * .8 + i) * .004; n.bend(.07 + (q > 0 ? Math.abs(ring(q, 1.1, 2.6)) * .8 : .4), 0) }
    const k = inOut(prog(u, -.4, 3.4)), [bx, by] = breathe(now); S.aim(lerp(-7.2, -5.4, k) + bx + world.mouse.x * .3, 1.75 + by, lerp(6.2, 7.6, k), lerp(-1.5, 3.6, k) - (1 - world.side) * 3 * k, 1.45, 0, 28)
  } }
}
// ================================================================ the dot becomes the sign
function logo(env) {
  const S = base(env), sign = stopSign(); S.scene.add(sign); const dot = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: glowTex([[0, '#fff'], [.42, '#fff'], [.5, 'rgba(255,255,255,0)'], [1, 'rgba(255,255,255,0)']]), transparent: true, depthWrite: false })); S.scene.add(dot)
  S.scene.environmentIntensity = .8; S.sun.castShadow = false; let rx = 0, ry = 0
  return { S, update: (t, now) => {
    const u = t - 54.4, k = outExpo(prog(u, .55, 1.9)), y = .62; S.bloom = .7; S.sun.intensity = 1.3 * k; S.sun.position.set(-2, 3, 8); S.scene.environmentRotation.set(0, -.8 + now * .08, 0)
    dot.visible = u < .75; dot.scale.setScalar(.085 * (1 + inExpo(prog(u, .3, .75)) * 6)); dot.material.opacity = 1 - prog(u, .5, .75); dot.position.set(0, lerp(0, y, inOut(prog(u, .1, .6))), .3)
    rx += (-world.mouse.y * .3 - rx) * .07; ry += (world.mouse.x * .6 - ry) * .07
    sign.visible = u > .5; sign.position.set(0, y, 0); sign.scale.setScalar(Math.max(.001, .62 * k)); sign.rotation.set(rx, (1 - k) * -7 + Math.sin(now * .8) * .16 + ry, 0)
    S.aim(0, 0, 7.4, 0, 0, 0, 26)
  } }
}

export function scenes(env, handData, opts) {
  screen.loop = Array.from({ length: LOOP }, (_, i) => term(i, false)); screen.done = term(0, true); opts.upload([...screen.loop, screen.done, noteTex])
  const D = desk(env, handData, opts); return { ...D, row: row(env, opts.mirror), logo: logo(env) }
}

// Maths, materials and props, from the launch film.
import * as THREE from 'three'
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js'
import glyphData from '../assets/glyphs.json'

export const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
export const lerp = (a, b, k) => a + (b - a) * k
export const prog = (t, a, b) => clamp((t - a) / (b - a))
export const outExpo = k => k >= 1 ? 1 : 1 - Math.pow(2, -10 * k)
export const inExpo = k => k <= 0 ? 0 : Math.pow(2, 10 * k - 10)
export const outCubic = k => 1 - Math.pow(1 - k, 3)
export const inCubic = k => k * k * k
export const inOut = k => k < .5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2
/** 0 -> 1 with overshoot, starting at t=0 */
export const spring = (t, f = 3, d = 7) => t <= 0 ? 0 : 1 - Math.exp(-d * t) * Math.cos(2 * Math.PI * f * t)
/** decaying wobble that starts at full strength */
export const ring = (t, f = 3, d = 5) => t < 0 ? 0 : Math.exp(-d * t) * Math.cos(2 * Math.PI * f * t)
export const kick = (t, d = 9) => t < 0 ? 0 : Math.exp(-d * t)
export const rnd = (i, s = 0) => { const x = Math.sin(i * 127.1 + s * 311.7 + 17.3) * 43758.5453; return x - Math.floor(x) }

export const C = { yellow: '#FFD02B', red: '#E2231A', ink: '#172B8C', night: '#0B1030', paper: '#F3F2EC', black: '#121216', blue: '#2C62F0', mint: '#7BE0A4', pink: '#FF8FBB', orange: '#FF9A3D', sky: '#7CC8F8' }

/** Ink for lit 3D type: mostly emissive, because studio light turns dark blue grey. */
export const INKL = '#0A1766'
const matCache = {}
export const std = (color, roughness = .42, metalness = 0, extra = {}) => {
  const k = color + roughness + metalness + JSON.stringify(extra)
  return matCache[k] ||= new THREE.MeshStandardMaterial({ color, roughness, metalness, ...extra })
}
export const flat = (color, extra = {}) => new THREE.MeshBasicMaterial({ color, ...extra })

// ---------- type ----------
const { upm, glyphs } = glyphData, cap = 666
export const CAP = cap / upm
const geoCache = {}
function glyphGeo(ch, depth, bevel) {
  const k = ch + depth + '/' + bevel
  if (geoCache[k] !== undefined) return geoCache[k]
  const cmds = glyphs[ch]
  if (!cmds || !cmds.length) return geoCache[k] = null
  const sp = new THREE.ShapePath(), u = v => v / upm
  for (const [op, ...a] of cmds) {
    const p = a.map(u)
    if (op === 'M') sp.moveTo(...p); else if (op === 'L') sp.lineTo(...p)
    else if (op === 'Q') sp.quadraticCurveTo(...p); else sp.bezierCurveTo(...p)
  }
  const g = new THREE.ExtrudeGeometry(sp.toShapes(), { depth, curveSegments: 10, bevelEnabled: bevel > 0, bevelSize: bevel * .6, bevelThickness: bevel, bevelSegments: 3 })
  g.translate(0, 0, -depth / 2)
  return geoCache[k] = g
}
/** Row of letter meshes. Size is the cap height. Each letter pivots on its own centre-bottom. */
export function text(str, { size = 1, width = 0, depth = .22, bevel = .012, front = C.ink, side = null, lit = true, track = -.02, align = 'center' } = {}) {
  const g = new THREE.Group(); g.letters = []
  const adv = s => [...s].reduce((w, c) => w + glyphData.adv[c], 0) / upm
  const xs = []; let total = 0
  ;[...str].forEach((c, i) => { const pre = str.slice(0, i + 1); xs.push(adv(pre) - adv(c) + i * track); total = adv(pre) + i * track })
  const scale = width ? width / total : size / CAP
  const mk = c => !lit ? flat(c) : c === INKL ? std('#060d4e', .7, 0, { emissive: '#0a1a78' }) : std(c, .38)
  const mats = [mk(front), mk(side || front)]
  const off = align === 'center' ? -total / 2 : align === 'right' ? -total : 0
  ;[...str].forEach((c, i) => {
    const geo = glyphGeo(c, depth, bevel); if (!geo) return
    const w = adv(c), piv = new THREE.Group(), m = new THREE.Mesh(geo, mats)
    m.position.x = -w / 2; m.castShadow = lit; m.receiveShadow = false
    piv.add(m); piv.position.x = xs[i] + off + w / 2; piv.userData.x = piv.position.x
    g.add(piv); g.letters.push(piv)
  })
  g.scale.setScalar(scale); g.w = total * scale; g.h = CAP * scale; g.k = scale; g.mats = mats
  return g
}

// ---------- canvas textures ----------
export function canvasTex(w, h, draw) {
  const c = document.createElement('canvas'); c.width = w; c.height = h
  const x = c.getContext('2d', { willReadFrequently: true }); const t = new THREE.CanvasTexture(c) // drawn by the processor: much faster to hand over
  t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 8
  t.redraw = (...a) => { const k = JSON.stringify(a); if (k === t.key) return; t.key = k; x.save(); draw(x, w, h, ...a); x.restore(); t.needsUpdate = true }
  return t
}
export const rr = (x, a, b, w, h, r) => { x.beginPath(); x.roundRect(a, b, w, h, r) }

export const SF = '-apple-system, BlinkMacSystemFont, sans-serif'
export function person(x, cx, cy, r) {
  const g = x.createLinearGradient(0, cy - r, 0, cy + r); g.addColorStop(0, '#d2d2d2'); g.addColorStop(1, '#9c9c9c')
  x.save(); x.beginPath(); x.arc(cx, cy, r, 0, 7); x.fillStyle = g; x.fill(); x.clip(); x.fillStyle = '#fff'
  x.beginPath(); x.arc(cx, cy - r * .18, r * .33, 0, 7); x.fill(); x.beginPath(); x.ellipse(cx, cy + r * .82, r * .62, r * .52, 0, 0, 7); x.fill(); x.restore()
}
// ---------- props ----------
export const PAPERS = { White: ['#F6F6F5', '#EFEFEE'], Yellow: ['#FFF28C', '#FCDB54'], Pink: ['#FFB8D1', '#FA8CB8'], Green: ['#CCF59E', '#A3E073'], Blue: ['#ADE3FF', '#7AC7F7'], Orange: ['#FFCC80', '#FCA84D'] }
export const INKS = { Blue: '#172B8C', Black: '#1A1A1F', Red: '#C71A1F', Green: '#0D6B38' }
/** Paper, 8 x 5.66, hanging from its top centre. bend(curl, twist) rolls it like real paper. */
export function note(tex) {
  const g = new THREE.Group(), W = 8, H = 5.66, geo = new THREE.PlaneGeometry(W, H, 16, 24)
  const mat = new THREE.MeshStandardMaterial({ map: tex, roughness: 1, envMapIntensity: .8, side: THREE.DoubleSide, transparent: true })
  const m = new THREE.Mesh(geo, mat); m.castShadow = m.receiveShadow = true; m.frustumCulled = false; g.add(m)
  const base = geo.attributes.position.array.slice()
  g.bend = (curl = 0, twist = 0) => {
    const p = geo.attributes.position, key = curl.toFixed(4) + twist.toFixed(4); if (key === g.key) return; g.key = key
    for (let i = 0; i < p.count; i++) {
      const x = base[i * 3], v = (H / 2 - base[i * 3 + 1]) / H; let c = curl + twist * x / W; if (Math.abs(c) < 1e-3) c = 1e-3
      p.setXYZ(i, x, -H * Math.sin(c * v) / c, H * (1 - Math.cos(c * v)) / c)
    }
    p.needsUpdate = true; geo.computeVertexNormals()
  }
  g.bend(0, 0)
  const tape = new THREE.Mesh(new THREE.PlaneGeometry(1.5, .34), new THREE.MeshStandardMaterial({ color: '#fffdf2', transparent: true, opacity: .62, roughness: .25, side: THREE.DoubleSide }))
  tape.position.set(0, .04, .03); tape.rotation.z = .03; g.add(tape)
  g.paper = m; g.tape = tape
  g.set = t => { if (mat.map !== t) { mat.map = t; mat.needsUpdate = true } }
  g.fade = o => { mat.opacity = o; tape.material.opacity = .62 * o; m.castShadow = o > .5 }
  return g
}

const LW = 3.2, LD = 2.15, LH = 2.08
export const LAP = { LW, LD, LH }
const shared = {}
export function laptop(tex) {
  const g = new THREE.Group(), alu = std('#c4c8cf', .36, .75), dark = std('#15161a', .5)
  shared.base ||= new RoundedBoxGeometry(LW, .11, LD, 5, .05); shared.lid ||= new RoundedBoxGeometry(LW, LH, .06, 5, .03)
  shared.key ||= new RoundedBoxGeometry(.182, .03, .155, 2, .012)
  const add = (p, geo, mat, x, y, z) => { const m = new THREE.Mesh(geo, mat); m.position.set(x, y, z); m.castShadow = m.receiveShadow = true; p.add(m); return m }
  add(g, shared.base, alu, 0, .055, 0); add(g, new THREE.BoxGeometry(2.86, .004, 1.02), dark, 0, .111, -.36); add(g, new RoundedBoxGeometry(1.15, .006, .66, 2, .003), std('#b4b8bf', .3, .7), 0, .112, .62)
  const keys = new THREE.InstancedMesh(shared.key, std('#24262c', .55), 14 * 5), M = new THREE.Matrix4()
  for (let i = 0; i < 70; i++) keys.setMatrixAt(i, M.makeTranslation((i % 14 - 6.5) * .202, .125, -.76 + Math.floor(i / 14) * .2)); keys.receiveShadow = true; g.add(keys)
  const lid = new THREE.Group(); lid.position.set(0, .1, -LD / 2 + .02); g.add(lid)
  add(lid, shared.lid, alu, 0, LH / 2, -.03); add(lid, new RoundedBoxGeometry(LW - .06, LH - .06, .01, 3, .005), dark, 0, LH / 2, .003)
  const scr = new THREE.Mesh(new THREE.PlaneGeometry(LW - .2, (LW - .2) / 1.6), flat('#fff', { map: tex })); scr.position.set(0, LH / 2 + .0, .0095); lid.add(scr)
  g.lid = lid; g.screen = scr; g.open = d => lid.rotation.x = -(d - 90) * Math.PI / 180; g.open(104); return g
}
export function monitor(tex) {
  const g = new THREE.Group(), alu = std('#d4d7dc', .4, .6)
  shared.mon ||= new RoundedBoxGeometry(3.4, 2.2, .12, 4, .05); shared.scr ||= new THREE.PlaneGeometry(3.2, 2.0); shared.foot ||= new RoundedBoxGeometry(1.1, .06, .8, 3, .03); shared.neck ||= new THREE.BoxGeometry(.3, .8, .08)
  const add = (geo, mat, y, z) => { const m = new THREE.Mesh(geo, mat); m.position.set(0, y, z); m.castShadow = m.receiveShadow = true; g.add(m) }
  add(shared.mon, std('#1a1b20', .4), 1.8, 0); add(shared.foot, alu, .03, -.1); add(shared.neck, alu, .4, -.12)
  const s = new THREE.Mesh(shared.scr, flat('#fff', { map: tex })); s.position.set(0, 1.8, .065); g.add(s); return g
}
export function mug() {
  const g = new THREE.Group(), pts = [[0, 0], [.36, 0], [.4, .04], [.42, .5], [.43, .92], [.41, .95], [.38, .92], [.37, .5], [.35, .1], [0, .08]].map(p => new THREE.Vector2(...p))
  const c = std('#E2231A', .25, 0, { side: THREE.DoubleSide }), a = new THREE.Mesh(new THREE.LatheGeometry(pts, 48), c), h = new THREE.Mesh(new THREE.TorusGeometry(.24, .06, 14, 32, Math.PI * 1.15), c)
  h.position.set(.41, .48, 0); h.rotation.z = -Math.PI * .575
  const co = new THREE.Mesh(new THREE.CircleGeometry(.375, 40), std('#3b2013', .15)); co.rotation.x = -Math.PI / 2; co.position.y = .8
  for (const m of [a, h, co]) { m.castShadow = m.receiveShadow = true; g.add(m) } return g
}
export function stopSign() {
  const oct = r => { const s = new THREE.Shape(); for (let i = 0; i < 8; i++) { const a = Math.PI / 8 + i * Math.PI / 4; s[i ? 'lineTo' : 'moveTo'](r * Math.cos(a), r * Math.sin(a)) } s.closePath(); return s }
  const ex = (r, d) => { const e = new THREE.ExtrudeGeometry(oct(r), { depth: d, bevelEnabled: true, bevelSize: .025, bevelThickness: .025, bevelSegments: 4 }); e.translate(0, 0, -d / 2); return e }
  const g = new THREE.Group()
  for (const [r, d, c] of [[1.08, .2, '#ffffff'], [.98, .25, C.red]]) { const m = new THREE.Mesh(ex(r, d), std(c, .28)); m.castShadow = true; g.add(m) }
  for (const s of [1, -1]) { const t = text('STOP', { width: 1.52, depth: .06, front: '#ffffff' }); t.position.set(0, -t.h / 2, s * .16); t.rotation.y = s < 0 ? Math.PI : 0; g.add(t) }
  return g
}
export { THREE, RoundedBoxGeometry }

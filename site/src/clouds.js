// The two casts made of light: the agents (one dot -> many -> a city) and the hand.
import { THREE, rnd } from './kit.js'
// repeatable random numbers
Math.random2 = (i, s) => { let h = Math.imul(i + 1, 374761393) ^ Math.imul(s + 11, 668265263); h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296 }

const PITCH = .116, STREET = .03, NX = 25, NZ = 15
export const streetX = k => k * PITCH - PITCH / 2
const heightAt = (i, j) => { const x = (i - (NX - 1) / 2) / NX * 2, z = (j - (NZ - 1) / 2) / NZ * 2; const c = Math.exp(-(x * x * 1.6 + (z + .15) ** 2 * 1.5)); return .035 + (.1 + .62 * c) * Math.pow(rnd(i * 31 + j, 4), 1.7) * (1.15 - .25 * z) }

const COMMON = `
  float h1(float n){ return fract(sin(n * 12.9898) * 43758.5453); }
  vec3 wob(vec3 p, float t){ return vec3(sin(p.y * 3.1 + t * .9 + p.z * 2.3), sin(p.z * 2.7 + t * .7 + p.x * 1.9), sin(p.x * 3.3 + t * .8 + p.y * 2.1)); }`
const FRAG = `varying float vB; varying vec3 vC; void main(){ float r = length(gl_PointCoord - .5) * 2.; float a = smoothstep(1., .35, r); if (a < .002) discard; gl_FragColor = vec4(vC * vB * a, 1.); }`
const mat = (uniforms, vertexShader) => new THREE.ShaderMaterial({ uniforms, vertexShader, fragmentShader: FRAG, transparent: true, depthWrite: false, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneFactor })

export function agents(N) {
  const city = new Float32Array(N * 3), r = new Float32Array(N * 4), kind = new Float32Array(N * 2)
  for (let n = 0; n < N; n++) {
    for (let k = 0; k < 4; k++) r[n * 4 + k] = Math.random2(n, k)
    const u = r[n * 4]
    if (n % 7 === 0) { // traffic: agents running along the streets
      const alongX = n % 2; const line = Math.floor(Math.random2(n, 5) * ((alongX ? NZ : NX) + 1)) - (alongX ? NZ : NX) / 2
      const lane = (Math.random2(n, 6) - .5) * .012
      city.set(alongX ? [(u - .5) * NX * PITCH, .004, line * PITCH + lane] : [line * PITCH + lane, .004, (u - .5) * NZ * PITCH], n * 3); kind.set([alongX ? 1 : 2, .9], n * 2); continue
    }
    let i, j, h, tries = 0
    do { i = Math.floor(Math.random2(n, 7 + tries) * NX); j = Math.floor(Math.random2(n, 40 + tries) * NZ); h = heightAt(i, j); tries++ } while (Math.random2(n, 80 + tries) > .25 + h * 1.6 && tries < 12)
    const s = (PITCH - STREET) / 2, face = Math.floor(Math.random2(n, 9) * 4.6), a = Math.random2(n, 10), q = Math.random2(n, 11), edge = Math.random2(n, 12) < .2
    const nW = 7, w = edge ? (a < .5 ? -1 : 1) : (Math.floor(a * nW) + .5) / nW * 2 - 1, fl = .0135, y = edge ? q * h : Math.round(q * h / fl) * fl
    const cx = (i - (NX - 1) / 2) * PITCH, cz = (j - (NZ - 1) / 2) * PITCH
    const p = face === 0 ? [w * s, y, s] : face === 1 ? [w * s, y, -s] : face === 2 ? [s, y, w * s] : face === 3 ? [-s, y, w * s] : [w * s, h, (q * 2 - 1) * s]
    const lit = Math.random2(Math.floor(y / fl) * 57 + i * 13 + j * 7 + Math.floor(a * nW), 3)
    city.set([cx + p[0], p[1], cz + p[2]], n * 3); kind.set([0, edge ? .55 : lit > .6 ? 1 : .13], n * 2)
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(city, 3)); g.setAttribute('r', new THREE.BufferAttribute(r, 4)); g.setAttribute('kind', new THREE.BufferAttribute(kind, 2))
  const idx = new Float32Array(N); for (let n = 0; n < N; n++) idx[n] = n; g.setAttribute('idx', new THREE.BufferAttribute(idx, 1))
  const U = { T: { value: 0 }, level: { value: 0 }, gal: { value: 0 }, build: { value: 0 }, grow: { value: 1 }, dim: { value: 1 }, shock: { value: 0 }, scare: { value: 0 }, tip: { value: new THREE.Vector3() }, fold: { value: 0 }, foldAt: { value: new THREE.Vector3(0, .9, 0) }, warm: { value: 0 }, size: { value: .0042 }, px: { value: 1000 }, C: { value: new THREE.Vector3(0, .9, 0) }, maxPx: { value: 30 } }
  const m = mat(U, `
    attribute vec4 r; attribute vec2 kind; attribute float idx; varying float vB; varying vec3 vC;
    uniform float T, level, gal, build, grow, dim, shock, scare, fold, warm, size, px, maxPx; uniform vec3 C, tip, foldAt;
    ${COMMON}
    vec3 grp(float L){ // particle belongs to one of 2^L dots, evenly spread over a ball
      float n = exp2(L); float id = mod(idx, n); if (n < 1.5) return vec3(0.);
      float y = 1. - 2. * (id + .5) / n, q = sqrt(max(0., 1. - y * y)), a = id * 2.39996 + L * .7; float R = .13 * pow(1.29, L);
      float inner = L > 6.5 ? pow(h1(id + L), .4) : 1.; return vec3(cos(a) * q, y * .8, sin(a) * q) * R * inner; }
    void main(){
      float L = floor(level), f = smoothstep(0., 1., fract(level)); f = f * f * (3. - 2. * f);
      vec3 p = mix(grp(L), grp(min(L + 1., 12.)), f); float a0 = T * .35; p.xz = mat2(cos(a0), -sin(a0), sin(a0), cos(a0)) * p.xz;
      float tw = .5 + .5 * sin(T * (1.5 + r.z * 4.) + r.w * 40.), b = 1.;
      // galaxy
      float arm = floor(r.y * 3.) * 2.0944, g1 = h1(idx * .371 + 3.) + h1(idx * .713 + 9.) + h1(idx * .137 + 5.) - 1.5, g2 = h1(idx * .517 + 2.) + h1(idx * .291 + 7.) - 1., rad = .05 + 1.5 * pow(r.x, .8) * (1. + g2 * .55), an = arm + log(rad + .15) * 2.6 + g1 * .62 + (h1(idx * .93) > .87 ? g2 * 4. : 0.) + T * .42 / (rad + .28);
      vec3 gp = vec3(cos(an) * rad, (r.z - .5) * .34 * exp(-rad * 1.5) + sin(an * 2. + T) * .03, sin(an) * rad) + wob(vec3(r.xyz * 4.), T) * .03;
      p = mix(p, gp, smoothstep(r.y * .5, r.y * .5 + .5, gal)) + C;
      b = mix(1., mix(.35, 1.2, tw), gal);
      // city
      vec3 c = position; if (kind.x > .5) { float sp = (.05 + .16 * r.z) * (r.w > .5 ? 1. : -1.) * T; if (kind.x < 1.5) c.x = (fract(c.x / 2.9 + .5 + sp) - .5) * 2.9; else c.z = (fract(c.z / 1.74 + .5 + sp) - .5) * 1.74; }
      float gy = smoothstep(r.y * .25, r.y * .25 + .7, grow); c.y *= gy; float up = smoothstep(gy * .9, 1.02, position.y / .8);
      float bk = smoothstep(r.x * .55, r.x * .55 + .45, build); bk = bk * bk * (3. - 2. * bk);
      vec3 mid = mix(p, c, bk); mid.y += sin(bk * 3.1416) * .25 * r.z; mid += wob(mid * 2., T) * .05 * sin(bk * 3.1416); p = mid;
      float pulse = .75 + .35 * sin(T * 2.2 - position.y * 9. + position.x * 2.); // light climbs the towers
      b = mix(b, kind.y * pulse * (kind.x > .5 ? 1.5 : 1.), bk);
      // fear: the dots under the finger scatter
      vec3 d = p - tip; float near = exp(-dot(d, d) * 7.) * scare; p += normalize(d + vec3(.001, .3, 0.)) * near * (.16 + .2 * r.w); p.y = max(p.y, .002);
      // shock wave
      float sd = length(p.xz); p.y *= 1. - .85 * shock; p.xz += normalize(p.xz + .0001) * shock * .16 * r.x;
      // everything folds back into one dot
      float fk = smoothstep(r.w * .5, r.w * .5 + .5, fold); fk = fk * fk; vec3 e = p - foldAt; float sw = fk * 5.; e.xz = mat2(cos(sw), -sin(sw), sin(sw), cos(sw)) * e.xz; p = foldAt + e * (1. - fk);
      vec4 mv = modelViewMatrix * vec4(p, 1.); gl_Position = projectionMatrix * mv;
      // many particles share one dot early on: share the light too
      float share = mix(exp2(min(level, 12.)) / ${N}., 1., max(gal, bk)); share *= mix(4., 1., clamp(level / 8., 0., 1.)); share = mix(share, 1. / ${N}., fk * step(.999, fold));
      float big = mix(mix(8., 1.1, pow(clamp(level / 11., 0., 1.), .6)), 1., max(gal, bk)); big = mix(big, 8., smoothstep(.93, 1., fold));
      float s = size * big * px / -mv.z; float fade = 1.; if (s < 1.6) { fade = s * s / 2.56; s = 1.6; } if (s > maxPx) { fade *= .7; s = maxPx; }
      gl_PointSize = s; vB = b * dim * fade * (max(gal, bk) > .001 ? mix(share * 9., 1., max(gal, bk)) : share * 9.) * (fold > .97 ? mix(1., .00035, (fold - .97) / .03) : 1.);
      vC = mix(mix(vec3(.62, .78, 1.), vec3(1.), r.z), mix(vec3(1., .55, .22), vec3(1., .86, .62), r.z), warm);
    }`)
  const pts = new THREE.Points(g, m); pts.frustumCulled = false; pts.U = U; pts.renderOrder = 2; return pts
}

// ---------- the hand: round cones melted together, dots projected on to the surface ----------
const V = (x, y, z) => new THREE.Vector3(x, y, z)
const chain = (pts, rs) => pts.slice(1).map((p, i) => [V(...pts[i]), V(...p), rs[i], rs[i + 1]])
const BONES = [
  ...chain([[.98, .03, -.3], [1.47, .1, -.32], [1.8, .03, -.32], [2.05, -.09, -.32]], [.118, .105, .094, .078]),       // index, pointing
  ...chain([[1.03, .06, -.07], [1.42, .0, -.07], [1.4, -.33, -.07], [1.16, -.4, -.07]], [.12, .108, .097, .082]),       // curled
  ...chain([[.99, .04, .15], [1.36, -.04, .15], [1.33, -.35, .15], [1.1, -.4, .15]], [.115, .103, .092, .078]),
  ...chain([[.9, -.01, .35], [1.19, -.09, .36], [1.17, -.34, .35], [.98, -.38, .33]], [.1, .088, .08, .068]),
  ...chain([[.2, -.08, -.26], [.62, -.24, -.46], [.98, -.31, -.42], [1.24, -.28, -.35]], [.15, .125, .1, .082]),        // thumb
  ...[[.98, .02, -.29], [1.03, .04, -.07], [.99, .02, .15], [.9, -.02, .34]].map((k, i) => [V(.02, 0, -.14 + i * .09), V(...k), .165, .118]), // palm
  ...[[.92, -.05, -.2], [.95, -.05, .02], [.88, -.06, .24]].map((k, i) => [V(.1, -.05, -.1 + i * .1), V(...k), .165, .12]),
  ...chain([[.05, 0, 0], [-.45, .02, 0], [-3.4, .3, .05]], [.17, .185, .3])]                                             // wrist, arm
const CUFF = [[V(-.62, .035, 0), V(-3.4, .3, .05), .3, .42]]
export const TIP = V(2.09, -.16, -.32)
/** data: 42,000 points on the hand, 10 bytes each (position, normal, cuff), made with the film's code. */
export function hand(data) {
  const d = new DataView(data), N = data.byteLength / 10, P = new Float32Array(N * 3), Nn = new Float32Array(N * 3), R = new Float32Array(N * 4)
  for (let i = 0; i < N; i++) { for (let k = 0; k < 3; k++) { P[i * 3 + k] = d.getInt16(i * 10 + k * 2, true) / 32767 * 3.5; Nn[i * 3 + k] = d.getInt8(i * 10 + 6 + k) / 127 } R.set([Math.random2(i, 6), Math.random2(i, 7), Math.random2(i, 8), d.getInt8(i * 10 + 9)], i * 4) }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(P, 3)); g.setAttribute('nrm', new THREE.BufferAttribute(Nn, 3)); g.setAttribute('r', new THREE.BufferAttribute(R, 4))
  const U = { T: { value: 0 }, burst: { value: 0 }, dim: { value: 1 }, size: { value: .0115 }, px: { value: 1000 }, key: { value: V(-.4, .5, -.8).normalize() }, under: { value: 1 } }
  const m = mat(U, `attribute vec3 nrm; attribute vec4 r; varying float vB; varying vec3 vC; uniform float T, burst, dim, size, px, under; uniform vec3 key; ${COMMON}
    void main(){ vec3 p = position + nrm * (r.x * .006 + .004 * sin(T * 3. + r.y * 40.)); 
      vec4 w = modelMatrix * vec4(p, 1.); vec3 n = normalize(mat3(modelMatrix) * nrm);
      vec3 dir = normalize(n * .6 + wob(w.xyz * 1.7, r.x * 6.) * .7 + vec3(.5, .55, .5)); w.xyz += dir * burst * (.5 + 3.2 * r.x) + wob(w.xyz * 1.3, T) * burst * .25; w.y -= burst * burst * .22 * r.y;
      vec3 v = normalize(cameraPosition - w.xyz); float f = dot(n, v), rim = pow(1. - max(f, 0.), 2.4), lit = pow(max(dot(n, key), 0.), 1.5), lo = pow(max(-n.y, 0.), 1.4) * under * smoothstep(-1.2, 1.8, position.x);
      vec4 mv = viewMatrix * w; gl_Position = projectionMatrix * mv; float s = size * (.55 + r.z * .8) * (1. + burst * .3) * px / -mv.z; float fd = 1.; if (s < 1.6) { fd = s * s / 2.56; s = 1.6; } gl_PointSize = min(s, 24.);
      float shade = (.08 + rim * 1. + lit * .8 + lo * .8) * (r.w > .5 ? .45 : 1.); shade = mix(step(0., f) * shade, .5, min(burst * 4., 1.));
      vB = shade * fd * dim * (.5 + r.y) * exp(-burst * 1.7); vC = mix(vec3(.62, .76, 1.), vec3(1.), r.z); }`)
  const G = new THREE.Group(), pts = new THREE.Points(g, m); pts.frustumCulled = false; pts.renderOrder = 3; G.add(pts); G.U = U
  // a black body inside, so the far side and the background do not shine through
  const blk = new THREE.MeshBasicMaterial({ color: '#010103' }); G.body = new THREE.Group(); G.add(G.body)
  for (const [a, b, r1, r2] of [...BONES, ...CUFF]) {
    const q = new THREE.Mesh(new THREE.CylinderGeometry(r2 * .95, r1 * .95, a.distanceTo(b), 20), blk); q.position.copy(a).lerp(b, .5); q.quaternion.setFromUnitVectors(V(0, 1, 0), b.clone().sub(a).normalize()); G.body.add(q)
    for (const [c, r] of [[a, r1], [b, r2]]) { const s = new THREE.Mesh(new THREE.SphereGeometry(r * .95, 20, 14), blk); s.position.copy(c); G.body.add(s) }
  }
  /** Put the fingertip at a world point, with the arm coming in at the given angles. */
  G.point = (x, y, z, yaw, pitch, roll = 0) => { G.rotation.set(0, yaw, 0); G.rotateZ(pitch); G.rotateX(roll); const o = TIP.clone().applyQuaternion(G.quaternion); G.position.set(x - o.x, y - o.y, z - o.z) }
  return G
}

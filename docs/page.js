// Hands Off web page. One canvas, two point clouds: the agents and the hand from film 2.
// No libraries, no glow: white dots on black. Overlapping dots never get brighter than white (MAX blending).
(() => {
const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)]
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), lerp = (a, b, k) => a + (b - a) * k
const seg = (v, a, b) => { const k = clamp((v - a) / (b - a)); return k * k * (3 - 2 * k) }
const calm = matchMedia('(prefers-reduced-motion: reduce)').matches

// ---------------------------------------------------------------- small things to touch
const film = $('#film'), video = film.querySelector('video')
$$('[data-film]').forEach(b => b.onclick = () => { film.showModal(); video.play().catch(() => {}) })
film.addEventListener('close', () => video.pause())
if (location.hash === '#film') film.showModal() // the link in the README; browsers want a click before they play with sound
const text = $('#text'); text.oninput = () => { const l = text.value.split('\n'); if (l.length > 3) text.value = l.slice(0, 3).join('\n'); text.rows = Math.max(1, text.value.split('\n').length) }
// keep a visitor's text when a new version of the preview loads
const hot = window.claude?.hot; hot?.snapshot?.(() => ({ text: text.value })); hot?.ready?.(d => { if (d?.text) { text.value = d.text; text.oninput() } })

// ---------------------------------------------------------------- WebGL
const canvas = $('#stage'), gl = canvas.getContext('webgl2', { antialias: true, alpha: false, powerPreference: 'high-performance' })
if (!gl || !window.HAND) return
const program = (v, f) => { const p = gl.createProgram(); for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) { const h = gl.createShader(t); gl.shaderSource(h, '#version 300 es\nprecision highp float;\n' + s); gl.compileShader(h); if (!gl.getShaderParameter(h, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(h)); gl.attachShader(p, h) } gl.linkProgram(p); const u = {}; for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) { const n = gl.getActiveUniform(p, i).name; u[n] = gl.getUniformLocation(p, n) } return { p, u } }
const cloud = (prog, attrs) => { const a = gl.createVertexArray(); gl.bindVertexArray(a); for (const [n, d, s] of attrs) { const l = gl.getAttribLocation(prog.p, n); if (l < 0) continue; gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, d, gl.STATIC_DRAW); gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, s, gl.FLOAT, false, 0, 0) } gl.bindVertexArray(null); return a }
const DOT = 'in float vB; uniform vec2 clear; out vec4 o; void main(){ float r = length(gl_PointCoord - .5) * 2., w = fwidth(r); float a = 1. - smoothstep(1. - w * 1.5, 1., r); a *= smoothstep(clear.x, clear.y, gl_FragCoord.y); if (a * vB < .004) discard; o = vec4(vec3(vB * a), 1.); }'
const rnd = (i, s) => { let h = Math.imul(i + 1, 374761393) ^ Math.imul(s + 11, 668265263); h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296 }
const WOB = 'vec3 wob(vec3 p, float t){ return vec3(sin(p.y * 3.1 + t * .9 + p.z * 2.3), sin(p.z * 2.7 + t * .7 + p.x * 1.9), sin(p.x * 3.3 + t * .8 + p.y * 2.1)); }\n'

// column-major 4x4 matrices
const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k]; return o }
const sub = (a, b) => a.map((v, i) => v - b[i]), dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], unit = a => { const l = Math.hypot(...a); return a.map(v => v / l) }
const look = (e, t) => { const z = unit(sub(e, t)), x = unit(cross([0, 1, 0], z)), y = cross(z, x); return new Float32Array([x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, e), -dot(y, e), -dot(z, e), 1]) }
const persp = (f, a) => new Float32Array([f / a, 0, 0, 0, 0, f, 0, 0, 0, 0, -1.002, -1, 0, 0, -.1, 0])
const turn = (yaw, pitch, roll) => { const [a, b, c] = [yaw, pitch, roll], C = Math.cos, S = Math.sin; return mul(mul(new Float32Array([C(a), 0, -S(a), 0, 0, 1, 0, 0, S(a), 0, C(a), 0, 0, 0, 0, 1]), new Float32Array([C(b), S(b), 0, 0, -S(b), C(b), 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])), new Float32Array([1, 0, 0, 0, 0, C(c), S(c), 0, 0, -S(c), C(c), 0, 0, 0, 0, 1])) }
const at = (m, v) => [0, 1, 2, 3].map(r => m[r] * v[0] + m[4 + r] * v[1] + m[8 + r] * v[2] + m[12 + r])

// ---- the agents: one dot -> many -> a galaxy -> a grid -> a laptop
const N = innerWidth < 820 ? 14000 : 26000
const agents = (() => {
  const r = new Float32Array(N * 4), id = new Float32Array(N), lap = new Float32Array(N * 4)
  const W = 1.36, D = 1.8, H = 1.72, lean = .22, on = (x, y) => [x, .06 + y * Math.cos(lean), -.86 - y * Math.sin(lean)] // a point on the screen
  const edge = (u, w, h) => { const t = u * 2 * (2 * w + h); return t < 2 * w ? [t - w, 0] : t < 2 * w + h ? [w, t - 2 * w] : t < 4 * w + h ? [w - (t - 2 * w - h), h] : [-w, h - (t - 4 * w - h)] }
  for (let n = 0; n < N; n++) {
    id[n] = n; for (let k = 0; k < 4; k++) r[n * 4 + k] = rnd(n, k)
    const q = rnd(n, 5), u = rnd(n, 6), v = rnd(n, 7); let p, kind = 1
    if (q < .15) { const [x, y] = edge(u, W, H); p = on(x, y) }
    else if (q < .28) { const [x, z] = edge(u, W, D); p = [x, v < .5 ? .05 : 0, z - .86] }
    else if (q < .5) { const row = Math.floor(rnd(n, 8) * 5), c = Math.floor(rnd(n, 9) * 13), kw = .183, [x, z] = edge(u, .074, .12); p = [(c - 6) * kw + x, .06, -.62 + row * .165 + z]; kind = .6 }
    else if (q < .54) { const [x, z] = edge(u, .42, .52); p = [x, .06, .3 + z]; kind = .6 }
    else { // six agents, each with its own lines of code
      const pane = Math.floor(rnd(n, 8) * 6), line = Math.floor(rnd(n, 9) * 8), len = .16 + .5 * rnd(pane * 40 + line, 21), ind = line === 0 ? 0 : .07 * Math.floor(rnd(pane * 40 + line, 22) * 3)
      p = on(-W + .13 + (pane % 3) * .87 + ind + u * Math.min(len, .72 - ind), H - .16 - Math.floor(pane / 3) * .8 - line * .082); kind = 2 + u * .5 + rnd(pane * 40 + line, 23) * .49 }
    lap.set([...p, kind], n * 4)
  }
  const P = program(`in vec4 r, lap; in float id; out float vB;
    uniform mat4 V, P; uniform float T, level, gal, grid, laptop, sweep, awake, dim, px, scare, pitch, dist, shift; uniform vec2 cells, tip, res; uniform vec4 hole;
    ${WOB} float h1(float n){ return fract(sin(n * 12.9898) * 43758.5453); }
    vec3 grp(float L){ float n = exp2(L), i = mod(id, n); if (n < 1.5) return vec3(0.); float y = 1. - 2. * (i + .5) / n, q = sqrt(max(0., 1. - y * y)), a = i * 2.39996 + L * .7; return vec3(cos(a) * q, y, sin(a) * q) * .11 * pow(1.27, L) * (L > 6.5 ? pow(h1(i + L), .4) : 1.); }
    float ease(float k){ return k * k * (3. - 2. * k); }
    void main(){
      float L = floor(level); vec3 p = mix(grp(L), grp(min(L + 1., 12.)), ease(fract(level))); float a0 = T * .3; p.xz = mat2(cos(a0), -sin(a0), sin(a0), cos(a0)) * p.xz;
      float size = mix(9., 1.9, pow(clamp(level / 11., 0., 1.), .5)), b = 1., tw = .5 + .5 * sin(T * (1. + r.z * 3.) + r.w * 40.);
      float g1 = h1(id * .371 + 3.) + h1(id * .713 + 9.) + h1(id * .137 + 5.) - 1.5, g2 = h1(id * .517 + 2.) + h1(id * .291 + 7.) - 1., rad = .05 + 1.7 * pow(r.x, .8) * (1. + g2 * .55), an = floor(r.y * 3.) * 2.0944 + log(rad + .15) * 2.6 + g1 * .62 + T * .3 / (rad + .28);
      vec3 gp = vec3(cos(an) * rad, (r.z - .5) * .34 * exp(-rad * 1.5), sin(an) * rad) + wob(r.xyz * 4., T) * .03; gp.yz = mat2(cos(.5), sin(.5), -sin(.5), cos(.5)) * gp.yz;
      float kg = ease(smoothstep(r.y * .5, r.y * .5 + .5, gal)); p = mix(p, gp, kg); b = mix(b, .45 + .55 * tw, kg);
      vec3 v = (V * vec4(p + vec3(0., .85, 0.), 1.)).xyz;
      // the grid: straight in front of the camera, one dot per cell; time fills it up
      float c = mod(id, cells.x * cells.y), cx = mod(c, cells.x), cy = floor(c / cells.x); vec3 gv = vec3((cx - (cells.x - 1.) / 2.) * pitch, ((cells.y - 1.) / 2. - cy) * pitch, -dist);
      float ki = ease(smoothstep(r.x * .5, r.x * .5 + .5, grid)); v = mix(v, gv + vec3(0., shift, 0.), ki); size = mix(size, 2.6, ki);
      vec2 s = vec2(gv.x / (cells.x * pitch), -gv.y / (cells.y * pitch)) * 2.; float done = smoothstep(0., .02, sweep * 1.05 - (cy + cx / cells.x) / cells.y);
      vec2 hd = abs(s - hole.xy) - hole.zw; float inside = step(max(hd.x, hd.y), 0.);
      b = mix(b, mix(.42, 1., done) * (1. - inside), ki); size += ki * done * 1.4;
      // the laptop
      float kl = ease(smoothstep(r.z * .5, r.z * .5 + .5, laptop)); v = mix(v, (V * vec4(lap.xyz, 1.)).xyz, kl); size = mix(size, 2., kl);
      float code = step(1.5, lap.w), typed = fract((lap.w - 2.) * 2.); float lb = mix(lap.w * mix(.3, 1., awake), awake * step(fract(typed * .5 + h1(floor((lap.w - 2.) * 97.)) * .1), fract(T * .11 + r.w * .02) * 1.6 + .15) * (.75 + .25 * tw), code); b = mix(b, lb, kl);
      gl_Position = P * vec4(v, 1.);
      // dots near the fingertip move away
      vec2 d = gl_Position.xy / gl_Position.w - tip; d.x *= res.x / res.y; float tall = max(1., res.y / res.x * 1.15), near = exp(-dot(d, d) * 9. * tall * tall) * scare; vec2 e = normalize(d + .0001) * near * (.1 + .3 * r.w) / tall; e.x *= res.y / res.x; gl_Position.xy += e * gl_Position.w;
      gl_PointSize = size * px; vB = b * dim; if (vB < .01) gl_Position = vec4(2., 2., 2., 1.); }`, DOT)
  return { ...P, vao: cloud(P, [['r', r, 4], ['id', id, 1], ['lap', lap, 4]]) }
})()

// ---- the hand: same points, same light and same camera as the film
const TIP = [2.09, -.16, -.32]
const hand = (() => {
  const s = atob(HAND), M = s.length / 10, X = innerWidth < 820 ? 2 : 4, d = new DataView(Uint8Array.from(s, c => c.charCodeAt(0)).buffer), pos = new Float32Array(M * X * 3), nrm = new Float32Array(M * X * 3), r = new Float32Array(M * X * 4)
  for (let i = 0; i < M; i++) {
    const p = [0, 2, 4].map(k => d.getInt16(i * 10 + k, true) / 32767 * 3.5), n = unit([6, 7, 8].map(k => d.getInt8(i * 10 + k) / 127)), a = unit(cross(Math.abs(n[1]) > .9 ? [1, 0, 0] : [0, 1, 0], n)), b = cross(n, a)
    // X points for each stored one: the extra ones sit close by, on the same bit of surface
    for (let x = 0; x < X; x++) { const j = i * X + x, q = rnd(j, 11) * 6.283, l = x ? .012 + .02 * rnd(j, 12) : 0; pos.set(p.map((v, k) => v + (a[k] * Math.cos(q) + b[k] * Math.sin(q)) * l), j * 3); nrm.set(n, j * 3); r.set([rnd(j, 6), rnd(j, 7), rnd(j, 8), d.getInt8(i * 10 + 9)], j * 4) }
  }
  const FIT = 'uniform mat4 M, V, P; uniform vec3 fit; vec4 put(vec3 w){ vec4 c = P * V * vec4(w, 1.); c.xy = c.xy * fit.z + fit.xy * c.w; return c; }\n'
  const P = program(`in vec3 pos, nrm; in vec4 r; out float vB; uniform float T, burst, dim, px, size, under; uniform vec3 eye; ${FIT}${WOB}
    void main(){ vec3 p = pos + nrm * (r.x * .006 + .004 * sin(T * 3. + r.y * 40.)); vec3 w = (M * vec4(p, 1.)).xyz, n = normalize(mat3(M) * nrm);
      vec3 dir = normalize(n * .6 + wob(w * 1.7, r.x * 6.) * .7 + vec3(.5, .55, .5)); w += dir * burst * (.5 + 3.2 * r.x) + wob(w * 1.3, T) * burst * .25; w.y -= burst * burst * .22 * r.y;
      vec3 v = normalize(eye - w); float f = dot(n, v), rim = pow(1. - max(f, 0.), 2.4), lit = pow(max(dot(n, normalize(vec3(-.4, .5, -.8))), 0.), 1.5), lo = pow(max(-n.y, 0.), 1.4) * under * smoothstep(-1.2, 1.8, pos.x);
      gl_Position = put(w); float s = size * (.55 + r.z * .8) * px * fit.z / gl_Position.w, fd = 1.; if (s < 1.5) { fd = s * s / 2.25; s = 1.5; } gl_PointSize = min(s, 24.);
      float shade = (.08 + rim + lit * .8 + lo * .8) * (r.w > .5 ? .45 : 1.); shade = mix(step(0., f) * shade, .7, min(burst * 4., 1.));
      vB = pow(clamp(shade * fd * (.5 + r.y) * exp(-burst * 1.3), 0., 1.), .4545) * dim; }`, DOT)
  // a black body inside, so the far side and the agents behind do not shine through
  const chain = (p, q) => p.slice(1).map((b, i) => [p[i], b, q[i], q[i + 1]])
  const B = [...chain([[.98, .03, -.3], [1.47, .1, -.32], [1.8, .03, -.32], [2.05, -.09, -.32]], [.118, .105, .094, .078]), ...chain([[1.03, .06, -.07], [1.42, 0, -.07], [1.4, -.33, -.07], [1.16, -.4, -.07]], [.12, .108, .097, .082]), ...chain([[.99, .04, .15], [1.36, -.04, .15], [1.33, -.35, .15], [1.1, -.4, .15]], [.115, .103, .092, .078]), ...chain([[.9, -.01, .35], [1.19, -.09, .36], [1.17, -.34, .35], [.98, -.38, .33]], [.1, .088, .08, .068]), ...chain([[.2, -.08, -.26], [.62, -.24, -.46], [.98, -.31, -.42], [1.24, -.28, -.35]], [.15, .125, .1, .082]),
    ...[[.98, .02, -.29], [1.03, .04, -.07], [.99, .02, .15], [.9, -.02, .34]].map((k, i) => [[.02, 0, -.14 + i * .09], k, .165, .118]), ...[[.92, -.05, -.2], [.95, -.05, .02], [.88, -.06, .24]].map((k, i) => [[.1, -.05, -.1 + i * .1], k, .165, .12]), ...chain([[.05, 0, 0], [-.45, .02, 0], [-3.4, .3, .05]], [.17, .185, .3]), [[-.62, .035, 0], [-3.4, .3, .05], .3, .42]]
  const tri = [], K = 14
  for (const [a, b, r1, r2] of B) { const z = unit(sub(b, a)), x = unit(cross(Math.abs(z[1]) > .9 ? [1, 0, 0] : [0, 1, 0], z)), y = cross(z, x)
    // capsule: rings from the back cap to the front cap
    const rings = []; for (let i = 0; i <= 12; i++) { const front = i > 6, t = (front ? i - 7 : i - 6) / 6 * Math.PI / 2 * (front ? 1.2 : 1), c = front ? b : a, R = (front ? r2 : r1) * .95; rings.push([...Array(K)].map((_, j) => { const q = j / K * 2 * Math.PI, u = Math.cos(t) * R, s = Math.sin(t) * R; return c.map((v, k) => v + (x[k] * Math.cos(q) + y[k] * Math.sin(q)) * u + z[k] * s) })) }
    for (let i = 0; i < 12; i++) for (let j = 0; j < K; j++) { const j2 = (j + 1) % K; tri.push(...rings[i][j], ...rings[i + 1][j], ...rings[i][j2], ...rings[i][j2], ...rings[i + 1][j], ...rings[i + 1][j2]) } }
  const Q = program(`in vec3 pos; ${FIT} void main(){ gl_Position = put((M * vec4(pos, 1.)).xyz); }`, 'out vec4 o; void main(){ o = vec4(0., 0., 0., 1.); }')
  return { ...P, M: M * X, vao: cloud(P, [['pos', pos, 3], ['nrm', nrm, 3], ['r', r, 4]]), body: { ...Q, n: tri.length / 3, vao: cloud(Q, [['pos', new Float32Array(tri), 3]]) } }
})()

let W = 1, H = 1, dpr = 1, small = false
const fit = () => { dpr = Math.min(devicePixelRatio || 1, 2); W = canvas.clientWidth; H = canvas.clientHeight; small = W < 820; canvas.width = W * dpr; canvas.height = H * dpr }
const set = (P, o) => { o = { clear: [canvas.height - 62 * dpr, canvas.height - 130 * dpr], ...o }; for (const k in o) { const l = P.u[k], v = o[k]; if (l == null) continue; v.length === 16 ? gl.uniformMatrix4fv(l, false, v) : v.length ? gl['uniform' + v.length + 'f'](l, ...v) : gl.uniform1f(l, v) } }

const CAPS = .064 // middle of the capitals, below the middle of the line box, in em
function drawAgents(T, s) {
  const eye = [0, 1.35, 6.4], target = [0, .85, 0], V = look(eye, target), tan = Math.tan(17 * Math.PI / 180) * Math.max(1, 1.02 / (W / H)), P = persp(1 / tan, W / H), dist = 6.4, hh = dist * tan, pitchPx = small ? 24 : clamp(W / 44, 26, 40), pitch = pitchPx / H * 2 * hh, cells = [Math.ceil(W / pitchPx) + 1, Math.ceil(H / pitchPx) + 1]
  P[9] = -(s.up || 0) // move the picture up, to make room for text
  // the text sits in a gap in the grid, whole cells only
  // and the whole grid is centred on the letters (capitals, not the line box), so the gap is even above and below
  const h = $('#hole'), b = h.getBoundingClientRect(), dy = b.top - h.parentNode.getBoundingClientRect().top + b.height / 2 + parseFloat(getComputedStyle(h).fontSize) * CAPS - H / 2, shift = -dy / H * 2 * hh
  cells[1] += 2 * Math.ceil(Math.abs(dy) / pitchPx)
  const hw = Math.ceil((b.width / 2 + pitchPx * .6) / pitchPx) * pitchPx, hv = Math.ceil((b.height / 2 + pitchPx * .4) / pitchPx) * pitchPx
  gl.useProgram(agents.p); set(agents, { V, P, T, level: 12, gal: 0, grid: 0, laptop: 0, sweep: 0, awake: 1, dim: 1, scare: 0, tip: [9, 9], px: dpr, res: [W, H], cells, pitch, dist, shift, hole: [0, 0, hw / (cells[0] * pitchPx / 2), hv / (cells[1] * pitchPx / 2)], ...s })
  gl.bindVertexArray(agents.vao); gl.drawArrays(gl.POINTS, 0, N)
}
/** Fingertip at (x, y) in screen shares from the centre (-1..1); zoom 1 = the hand as big as in the film. k: how far it has reached. */
function drawHand(T, { x, y, zoom, k = 1, burst = 0, dim = 1, sway = [0, 0] }) {
  const eye = [-1.35 + sway[0] * .5, .42 + sway[1] * .3, 2.15], V = look(eye, [.5, .62, 0]), f = 1 / Math.tan(15 * Math.PI / 180), P = persp(f, W / H)
  const M = turn(Math.PI - .42 + (1 - k) * -.2, lerp(-.28, -.62, k), .12), o = at(M, TIP), t = [.52, .72, .2]; for (let i = 0; i < 3; i++) M[12 + i] = t[i] - (o[i])
  const c = at(mul(P, V), t), F = [x - c[0] / c[3] * zoom, y - c[1] / c[3] * zoom, zoom]
  if (burst < .01) { gl.useProgram(hand.body.p); set(hand.body, { M, V, P, fit: F }); gl.bindVertexArray(hand.body.vao); gl.disable(gl.BLEND); gl.drawArrays(gl.TRIANGLES, 0, hand.body.n); gl.enable(gl.BLEND) }
  gl.useProgram(hand.p); set(hand, { M, V, P, fit: F, T, burst, dim, eye, under: 1.5, size: small ? .009 : .0068, px: H * dpr * f / 2 }); gl.bindVertexArray(hand.vao); gl.drawArrays(gl.POINTS, 0, hand.M)
}

// ---------------------------------------------------------------- scroll -> picture
const acts = $$('main section').map(el => ({ el, name: el.dataset.act, say: el.querySelector('.say') })), root = document.documentElement
root.classList.add('live')
const SAY = { agents: [.58, .98], time: [.2, .92], awake: [.24, .98], reach: [.16, 1] }
let awake = 1, awakeTo = 1, offAt = 0, mouse = [0, 0], sway = [0, 0], last = 0, frozen = null
addEventListener('pointermove', e => { mouse = [e.clientX / innerWidth * 2 - 1, 1 - e.clientY / innerHeight * 2] }, { passive: true })
$('#awake').onclick = e => { awakeTo = 1 - awakeTo; e.currentTarget.setAttribute('aria-checked', !!awakeTo) }
const press = () => { $('#hit').classList.add('down'); setTimeout(() => $('#hit').classList.remove('down'), 250); const a = acts.at(-1).el; scrollTo({ top: a.offsetTop + innerHeight * .25, behavior: calm ? 'auto' : 'instant' }) }
$('#hit').onclick = press
addEventListener('keydown', e => { if (e.code === 'KeyH' && e.ctrlKey && e.altKey && e.metaKey) press() })

function frame(ms) {
  requestAnimationFrame(frame)
  const now = frozen ?? ms / 1000, dt = Math.min(.05, now - last) || .016; last = now
  const end = $('#rest').getBoundingClientRect().top; $('#bar').classList.toggle('solid', end < 70)
  if (end < 0) return
  const vh = innerHeight; let act = acts[0], p = 0
  for (const a of acts) { const r = a.el.getBoundingClientRect(); if (r.top <= vh * (calm ? .5 : .001)) { act = a; p = calm ? .75 : clamp(-r.top / Math.max(1, r.height - vh)) } }
  if (calm) p = { hero: 0, agents: .75, time: .7, awake: .7, reach: .8, off: 1 }[act.name]
  else for (const a of acts) if (a.say) { const [i, o] = SAY[a.name], k = a === act ? Math.min(seg(p, i, i + .1), 1 - seg(p, o - .08, o)) : 0; a.say.style.opacity = k; a.say.style.visibility = k > .01 ? 'visible' : 'hidden' }
  const T = calm ? 20 : now; awake += (awakeTo - awake) * Math.min(1, dt * 5); sway = sway.map((v, i) => v + ((calm ? 0 : mouse[i]) - v) * Math.min(1, dt * 3))
  const box = $('.stick.off'); if (act.name === 'off' && p > .02) { if (!offAt) { offAt = now; box.classList.add('down') } } else { offAt = 0; box.classList.remove('down') }

  gl.viewport(0, 0, canvas.width, canvas.height); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
  gl.enable(gl.BLEND); gl.blendEquation(gl.MAX); gl.enable(gl.DEPTH_TEST); gl.depthMask(false)
  const withHand = h => { gl.depthMask(true); drawHand(T, h); gl.depthMask(false) }
  const jit = Math.sin(T * 5) * .006, up = small ? .3 : .22
  if (act.name === 'hero') withHand({ x: (small ? .02 : .06) + p * .5 + sway[0] * .015, y: (small ? .1 : -.12) + p * .45 + jit + sway[1] * .015, zoom: small ? .62 : .84, dim: 1 - seg(p, .3, 1), sway })
  if (act.name === 'agents') drawAgents(T, { level: seg(p, 0, .5) * 12 * .999 || 0, gal: clamp((p - .42) / .26), dim: 1 - .35 * seg(p, .56, .66) })
  if (act.name === 'time') drawAgents(T, { gal: 1, grid: clamp(p / .26), sweep: seg(p, .24, .9), dim: lerp(.65, 1, seg(p, 0, .15)) })
  if (act.name === 'awake') drawAgents(T, { gal: 1, grid: 1, sweep: 1, laptop: clamp(p / .34), awake, up: up * seg(p, 0, .3), hole: [0, 0, 0, 0].map((v, i) => i < 2 ? 0 : -1) })
  if (act.name === 'reach') { const k = seg(p, .08, .85), x = lerp(1.5, small ? .3 : .24, k) + sway[0] * .02, y = lerp(.95, small ? .2 : .1, k) + jit + sway[1] * .02
    drawAgents(T, { gal: 1, grid: 1, laptop: 1, awake: 1, up, tip: [x, y], scare: seg(p, .4, .9) }); withHand({ x, y, zoom: small ? .5 : .72, k: lerp(.3, 1, k), sway }) }
  if (act.name === 'off') { const u = offAt ? now - offAt : 0, hit = Math.max(0, u - .2), slow = hit < .12 ? hit * 2.2 : .264 + (1 - Math.exp(-(hit - .12) * .75)) * 1.5
    if (!calm && u < 7) withHand({ x: small ? .3 : .24, y: small ? .2 : .1, zoom: small ? .5 : .72, burst: hit ? slow * 1.1 : 0, dim: 1 - seg(u, 3.5, 7), sway }) 
    if (u < .5) drawAgents(T, { gal: 1, grid: 1, laptop: 1, awake: 1, up, tip: [small ? .3 : .24, small ? .2 : .1], scare: 1, dim: 1 - seg(u, .15, .5) }) }
}
fit(); addEventListener('resize', fit)
window.handsOff = { at(name, p, t) { const a = acts.find(a => a.name === name).el; scrollTo({ top: a.offsetTop + (a.offsetHeight - innerHeight) * p, behavior: 'instant' }) } } // for screenshots
requestAnimationFrame(frame)
})()

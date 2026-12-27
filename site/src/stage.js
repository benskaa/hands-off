// The renderer: one antialiased frame, glow, film grain. The film averages 32 frames per frame;
// a web page has to do it in one.
import { THREE } from './kit.js'

const vs = 'varying vec2 v; void main(){ v = uv; gl_Position = vec4(position.xy, 0., 1.); }'
export function stage(canvas, { budget }) {
  const R = new THREE.WebGLRenderer({ canvas, antialias: false, alpha: false, powerPreference: 'high-performance' })
  R.setPixelRatio(1); R.shadowMap.enabled = true; R.shadowMap.type = THREE.PCFShadowMap
  const one = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, samples: 4 }), B = [4, 4, 16, 16].map(k => Object.assign(new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, depthBuffer: false }), { k }))
  const quadCam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1), quad = m => { const s = new THREE.Scene(), k = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), m); k.frustumCulled = false; s.add(k); return s }
  const outM = new THREE.ShaderMaterial({ uniforms: { t: { value: one.texture }, b1: { value: B[1].texture }, b2: { value: B[2].texture }, res: { value: new THREE.Vector2() }, ca: { value: 0 }, flash: { value: 0 }, fade: { value: 1 }, bloom: { value: 1 }, seed: { value: 0 } }, vertexShader: vs, depthTest: false, fragmentShader: `
    varying vec2 v; uniform sampler2D t, b1, b2; uniform vec2 res; uniform float ca, flash, seed, fade, bloom;
    float h(vec2 p){ vec3 q = fract(vec3(p.xyx) * .1031 + seed); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
    vec3 wide(vec2 p){ vec2 s = 16. / res; vec3 c = vec3(0.); float w = 0.; for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) { vec2 o = vec2(float(x), float(y)) * .8; float k = exp(-dot(o, o)); c += texture2D(b2, p + o * s).rgb * k; w += k; } return c / w; }
    void main(){
      vec2 d = v - .5; float r = dot(d, d); vec2 o = d * r * ca * .03;
      vec3 c = min(vec3(texture2D(t, v + o).r, texture2D(t, v).g, texture2D(t, v - o).b), vec3(6.));
      c += (texture2D(b1, v).rgb * .16 + wide(v) * vec3(.2, .22, .3)) * bloom;
      c = mix(c, vec3(1.), clamp(flash, 0., 1.)); c *= (1. - r * .55) * fade;
      float p = max(c.r, max(c.g, c.b)); // colours below .8 stay exact, highlights roll off
      if (p > .8) { float n = 1. - .04 / (p - .8 + .2); n = max(n, .8); c *= n / p; }
      c = mix(12.92 * c, 1.055 * pow(max(c, 0.), vec3(1. / 2.4)) - .055, step(.0031308, c));
      c += (h(gl_FragCoord.xy) - .5) * (.02 + .02 * (1. - p)) * fade; gl_FragColor = vec4(c, 1.);
    }` })
  const blurM = new THREE.ShaderMaterial({ uniforms: { t: { value: null }, d: { value: new THREE.Vector2() }, cut: { value: 0 } }, vertexShader: vs, depthTest: false, fragmentShader: `varying vec2 v; uniform sampler2D t; uniform vec2 d; uniform float cut;
    void main(){ vec3 c = vec3(0.); float w = 0.; for (int i = -8; i <= 8; i++) { float k = exp(-float(i * i) / 26.); vec3 s = min(texture2D(t, v + d * float(i)).rgb, vec3(6.)); s = cut > 0. ? s * smoothstep(0., cut, max(s.r, max(s.g, s.b))) : s; c += s * k; w += k; } gl_FragColor = vec4(c / w, 1.); }` })
  const blurS = quad(blurM), outS = quad(outM); let W = 4, H = 4, cw = 1, ch = 1, scale = 1
  const blur = (src, dst, x, y, cut = 0) => { blurM.uniforms.t.value = src.texture; blurM.uniforms.d.value.set(x, y); blurM.uniforms.cut.value = cut; R.setRenderTarget(dst); R.render(blurS, quadCam) }
  const fit = () => {
    const dpr = Math.min(devicePixelRatio || 1, 2, Math.sqrt(budget / (cw * ch))) * scale; W = Math.max(16, Math.round(cw * dpr)); H = Math.max(16, Math.round(ch * dpr))
    R.setSize(W, H, false); one.setSize(W, H); B.forEach(b => b.setSize(Math.ceil(W / b.k), Math.ceil(H / b.k))); outM.uniforms.res.value.set(W, H)
  }
  const points = S => S.points ||= (() => { const l = []; S.scene.traverse(o => { if (o.isPoints) l.push(o.material.uniforms.px) }); return l })()

  /** A dark room with a few long softboxes: that is what draws the thin highlights on the metal. */
  const room = new THREE.Scene(); room.background = new THREE.Color('#020307')
  for (const [w, h, x, y, z, c, k] of [[9, 1.2, 0, 7, -3, '#ffffff', 14], [1, 7, -8, 2.5, -2, '#a9c6ff', 16], [.7, 7, 8, 2.5, 1, '#ffffff', 9], [12, .5, 0, 2.2, 9, '#cfdcff', 3], [8, 3, 0, 5, -9, '#5a78c8', 1.2]]) { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(c).multiplyScalar(k), side: THREE.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); room.add(m) }
  const env = new THREE.PMREMGenerator(R).fromScene(room, .015).texture

  return {
    env, canvas,
    get aspect() { return cw / ch }, get scale() { return scale },
    resize(w, h) { cw = w; ch = h; fit() },
    set scale(k) { scale = k; fit() },
    /** ox, oy: move the picture by a share of the screen, to make room for text. */
    draw({ S, update }, t, now, fade = 1, ox = 0, oy = 0) {
      const cam = S.cam, need = Math.tan(16.5 * Math.PI / 180) * 2 // never see less than 33 degrees sideways
      S.place = () => { const a = cw / ch, tan = Math.max(Math.tan(S.fov * Math.PI / 360), need / 2 / a); cam.fov = Math.atan(tan) * 360 / Math.PI; cam.aspect = a; cam.lookAt(S.look); cam.rotateZ(S.roll); cam.setViewOffset(W, H, -ox * W, oy * H, W, H); cam.updateMatrixWorld(true) }
      update(t, now); S.place(); for (const p of points(S)) p.value = H / (2 * Math.tan(cam.fov * Math.PI / 360))
      R.setRenderTarget(one); R.render(S.scene, cam)
      blur(one, B[0], 4 / W * .8, 0, .35); blur(B[0], B[1], 0, 4 / H * .8); blur(B[1], B[3], 16 / W, 0); blur(B[3], B[2], 0, 16 / H)
      const u = outM.uniforms; u.fade.value = S.fade * fade; u.bloom.value = S.bloom; u.ca.value = S.ca; u.flash.value = S.flash; u.seed.value = (Math.floor(now * 24) % 97) / 97
      R.setRenderTarget(null); R.render(outS, quadCam)
    },
    upload(list) { list.forEach(t => R.initTexture(t)) },
    compile(list) { for (const { S } of list) R.compile(S.scene, S.cam) },
  }
}

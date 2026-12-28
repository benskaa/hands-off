# Renders the real-paper layers for the note. Blender 4.5, Cycles.
#   Blender -b -P paper.py -- <out-folder> <pixels per point> <samples>
# The app must put any text on any paper colour, so nothing is baked in. Every pixel is
#   picture = albedo * M + S      (albedo = paper colour x ink, M = light that the paper gives back, S = light that never touched the paper)
# M and S come from two renders, one with white paper and one with black. UV says which spot of the sheet a pixel shows.
import bpy, sys, math, numpy as np, os
from mathutils import noise, Vector
OUT, PPP, SPP = sys.argv[-3], float(sys.argv[-2]), int(sys.argv[-1]); os.makedirs(OUT, exist_ok=True)
PT = 70.0                       # points per unit; the sheet is 10 x 8 units = 700 x 560 points
WIN = (1000, 800); PIVOT = 50    # window in points; the middle of the sheet's top edge is this far below its top
TILT, DIST = math.radians(5), 20.0

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; c = sc.cycles
c.samples = SPP; c.use_adaptive_sampling = False; c.use_denoising = False; c.max_bounces = 8; c.transparent_max_bounces = 8; c.seed = 7
sc.render.film_transparent = True; sc.render.resolution_x = round(WIN[0] * PPP); sc.render.resolution_y = round(WIN[1] * PPP); sc.render.resolution_percentage = 100
sc.view_settings.view_transform = 'Raw'; sc.render.image_settings.file_format = 'OPEN_EXR'; sc.render.image_settings.color_depth = '32'; sc.render.image_settings.color_mode = 'RGBA'; sc.render.image_settings.exr_codec = 'ZIP'

# ---- the sheet: taped at the top, leaning out at the bottom, one corner curling
NX, NY = 240, 192
def lift(x, t):  # x -1..1, t 0 (top) .. 1 (bottom)
    z = .025 + .36 * t ** 1.9
    z += .95 * max(0, (x * .75 + t * 1.25 - 1.12) / .88) ** 2.1        # bottom right corner comes up
    z += .20 * max(0, (-x * .8 + t * 1.2 - 1.2) / .8) ** 2.0           # bottom left, less
    z += .17 * max(0, abs(x) - .32) ** 2 * (1 - t) ** 2 * 1.8          # loose top corners
    z += .13 * t * noise.noise(Vector((x * 1.3, t * 1.5, 3.1))) + .030 * min(1, t * 4) * noise.noise(Vector((x * 4.2, t * 3.4, 8.3)))
    return max(z, .02)
Z = np.array([[lift(i / NX * 2 - 1, j / NY) for i in range(NX + 1)] for j in range(NY + 1)])
# paper does not stretch: where it rises it covers less ground
dx, dy = 10 / NX, 8 / NY
sx = np.sqrt(np.clip(dx ** 2 - np.diff(Z, axis=1) ** 2, 0, None)); X = np.concatenate([np.zeros((NY + 1, 1)), np.cumsum(sx, 1)], 1); X -= X[:, NX // 2][:, None]
sy = np.sqrt(np.clip(dy ** 2 - np.diff(Z, axis=0) ** 2, 0, None)); Y = -np.concatenate([np.zeros((1, NX + 1)), np.cumsum(sy, 0)], 0)
def mesh(name, P, uv, quads):
    m = bpy.data.meshes.new(name); m.from_pydata(P, [], quads); l = m.uv_layers.new(name='UV')
    for lo in m.loops: l.data[lo.index].uv = uv[lo.vertex_index]
    for p in m.polygons: p.use_smooth = True
    o = bpy.data.objects.new(name, m); sc.collection.objects.link(o); return o
def grid(nx, ny): return [(j * (nx + 1) + i, (j + 1) * (nx + 1) + i, (j + 1) * (nx + 1) + i + 1, j * (nx + 1) + i + 1) for j in range(ny) for i in range(nx)]
sheet = mesh('sheet', [(X[j, i], Y[j, i], Z[j, i]) for j in range(NY + 1) for i in range(NX + 1)], [(i / NX, 1 - j / NY) for j in range(NY + 1) for i in range(NX + 1)], grid(NX, NY)); sheet.rotation_euler.z = TILT

# ---- the tape: half on the paper, half on the screen, cut by a toothed dispenser
TX, TY, TW, TH = 160, 48, 3.1, 1.25
def tape_z(x, y):
    a = -math.radians(3) - TILT; px, py = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)   # in sheet space
    on = lift(max(-1, min(1, px / 5)), max(0, -py / 8)) + .016; k = max(0, min(1, (.09 - py) / .16)); k = k * k * (3 - 2 * k)
    return .008 + (on - .008) * k + .010 * noise.noise(Vector((x * 1.3, y * 2.6, 1))) * k + .004
tp = []
for j in range(TY + 1):
    for i in range(TX + 1):
        x, y = (i / TX - .5) * TW, (.5 - j / TY) * TH; e = abs(i / TX - .5) * 2
        if e > .98: tooth = abs(((j / TY * TH / .105) % 1) - .5) * 2; x += math.copysign((tooth - .5) * .055 + .02 * noise.noise(Vector((y * 3, x, 0))), x)
        tp.append((x, y, tape_z(x, y)))
tape = mesh('tape', tp, [(i / TX, 1 - j / TY) for j in range(TY + 1) for i in range(TX + 1)], grid(TX, TY)); tape.rotation_euler.z = -math.radians(3)

# ---- materials
def mat(name):
    m = bpy.data.materials.new(name); m.use_nodes = True; n = m.node_tree; n.nodes.clear(); return m, n, n.nodes.new('ShaderNodeOutputMaterial')
def node(n, t, **k):
    o = n.nodes.new(t)
    for a, v in k.items():
        if a.startswith('i_'): o.inputs[a[2:].replace('_', ' ')].default_value = v
        else: setattr(o, a, v)
    return o
def paper(albedo):
    m, n, out = mat('paper'); L = n.links.new; tc = node(n, 'ShaderNodeTexCoord')
    fine = node(n, 'ShaderNodeTexNoise', i_Scale=26, i_Detail=5, i_Roughness=.75); L(tc.outputs['Object'], fine.inputs['Vector'])
    st = node(n, 'ShaderNodeMapping'); st.inputs['Scale'].default_value = (3.2, 11, 1); st.inputs['Rotation'].default_value = (0, 0, .4); L(tc.outputs['Object'], st.inputs['Vector'])
    fib = node(n, 'ShaderNodeTexNoise', i_Scale=2.4, i_Detail=6, i_Roughness=.7, i_Distortion=1.4); L(st.outputs[0], fib.inputs['Vector'])
    add = node(n, 'ShaderNodeMath', operation='ADD'); L(fine.outputs[0], add.inputs[0]); L(fib.outputs[0], add.inputs[1])
    b = node(n, 'ShaderNodeBump', i_Strength=.55, i_Distance=.012); L(add.outputs[0], b.inputs['Height'])
    d = node(n, 'ShaderNodeBsdfDiffuse', i_Color=(albedo,) * 3 + (1,), i_Roughness=.6); t = node(n, 'ShaderNodeBsdfTranslucent', i_Color=(albedo,) * 3 + (1,)); g = node(n, 'ShaderNodeBsdfGlossy', i_Color=(1, 1, 1, 1), i_Roughness=.55)
    for s in (d, t, g): L(b.outputs[0], s.inputs['Normal'])
    a = node(n, 'ShaderNodeMixShader', i_Fac=.16); L(d.outputs[0], a.inputs[1]); L(t.outputs[0], a.inputs[2])
    f = node(n, 'ShaderNodeMixShader', i_Fac=.018); L(a.outputs[0], f.inputs[1]); L(g.outputs[0], f.inputs[2]); L(f.outputs[0], out.inputs[0]); return m
def tape_mat():
    m, n, out = mat('tape'); L = n.links.new; tc = node(n, 'ShaderNodeTexCoord')
    s = node(n, 'ShaderNodeTexNoise', i_Scale=3.2, i_Detail=4, i_Distortion=.8); L(tc.outputs['Object'], s.inputs['Vector']); f = node(n, 'ShaderNodeTexNoise', i_Scale=60, i_Detail=3); L(tc.outputs['Object'], f.inputs['Vector'])
    b1 = node(n, 'ShaderNodeBump', i_Strength=.22, i_Distance=.03); L(s.outputs[0], b1.inputs['Height']); b2 = node(n, 'ShaderNodeBump', i_Strength=.12, i_Distance=.006); L(f.outputs[0], b2.inputs['Height']); L(b1.outputs[0], b2.inputs['Normal'])
    d = node(n, 'ShaderNodeBsdfDiffuse', i_Color=(.93, .93, .92, 1)); tr = node(n, 'ShaderNodeBsdfTranslucent', i_Color=(.93, .93, .92, 1)); g = node(n, 'ShaderNodeBsdfGlossy', i_Color=(1, 1, 1, 1), i_Roughness=.32)
    for q in (d, tr, g): L(b2.outputs[0], q.inputs['Normal'])
    a = node(n, 'ShaderNodeMixShader', i_Fac=.3); L(d.outputs[0], a.inputs[1]); L(tr.outputs[0], a.inputs[2])
    fr = node(n, 'ShaderNodeFresnel', i_IOR=1.45); h = node(n, 'ShaderNodeMixShader'); L(fr.outputs[0], h.inputs[0]); L(a.outputs[0], h.inputs[1]); L(g.outputs[0], h.inputs[2])
    clear = node(n, 'ShaderNodeBsdfTransparent'); lo = node(n, 'ShaderNodeMapRange'); lo.inputs['From Min'].default_value = .3; lo.inputs['From Max'].default_value = .7; lo.inputs['To Min'].default_value = .86; lo.inputs['To Max'].default_value = .95; L(s.outputs[0], lo.inputs[0])
    o = node(n, 'ShaderNodeMixShader'); L(lo.outputs[0], o.inputs[0]); L(clear.outputs[0], o.inputs[1]); L(h.outputs[0], o.inputs[2]); L(o.outputs[0], out.inputs[0]); return m
def uv_mat():
    m, n, out = mat('uv'); tc = node(n, 'ShaderNodeTexCoord'); e = node(n, 'ShaderNodeEmission'); n.links.new(tc.outputs['UV'], e.inputs['Color']); n.links.new(e.outputs[0], out.inputs[0]); return m
tape.data.materials.append(tape_mat()); sheet.data.materials.append(paper(.86))

# ---- the screen behind it only catches the shadow
bpy.ops.mesh.primitive_plane_add(size=60); scr = bpy.context.object; scr.is_shadow_catcher = True
sm, sn, so = mat('screen'); sd = node(sn, 'ShaderNodeBsdfDiffuse', i_Color=(.35, .35, .35, 1)); sn.links.new(sd.outputs[0], so.inputs[0]); scr.data.materials.append(sm)

# ---- light: a window up on the left, a weak lamp on the right, a soft room
def area(loc, size, power, col):
    l = bpy.data.lights.new('l', 'AREA'); l.energy = power; l.size = size; l.color = col; o = bpy.data.objects.new('l', l); o.location = loc; o.rotation_euler = (Vector((0, -4, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); sc.collection.objects.link(o)
area((-9, 7, 15), 4.2, 5200, (1, .975, .94)); area((14, -2, 14), 9, 700, (.88, .93, 1))
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.92, .96, 1, 1); w.node_tree.nodes['Background'].inputs[1].default_value = .42

cam = bpy.data.cameras.new('c'); co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
co.location = (0, (PIVOT - WIN[1] / 2) / PT, DIST); cam.sensor_fit = 'HORIZONTAL'; cam.sensor_width = 36; cam.lens = 36 * DIST / (WIN[0] / PT); cam.clip_end = 200

def shoot(name):
    p = os.path.join(OUT, name + '.exr'); sc.render.filepath = p; bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(p); im.colorspace_settings.name = 'Non-Color'; a = np.empty(len(im.pixels), 'f4'); im.pixels.foreach_get(a); return a.reshape(im.size[1], im.size[0], 4)[::-1]
# ---- three bakes. The app moves the sheet and the tape itself, so each part gets its own light.
D2 = DIST; CY = co.location.y
def project(P, tilt):  # local points -> pixel positions
    x = P[..., 0] * math.cos(tilt) - P[..., 1] * math.sin(tilt); y = P[..., 0] * math.sin(tilt) + P[..., 1] * math.cos(tilt); k = D2 / (D2 - P[..., 2])
    return (WIN[0] / 2 + x * k * PT) * PPP, (WIN[1] / 2 - (y - CY) * k * PT) * PPP
def sample(im, px, py):
    px = np.clip(px - .5, 0, im.shape[1] - 1.001); py = np.clip(py - .5, 0, im.shape[0] - 1.001); i, j = px.astype(int), py.astype(int); f, g = (px - i)[..., None], (py - j)[..., None]
    return (im[j, i] * (1 - f) + im[j, i + 1] * f) * (1 - g) + (im[j + 1, i] * (1 - f) + im[j + 1, i + 1] * f) * g
def spread(P, w, h):  # a (rows, columns, 3) grid -> one point per texel
    v, u = np.meshgrid((np.arange(h) + .5) / h * (P.shape[0] - 1), (np.arange(w) + .5) / w * (P.shape[1] - 1), indexing='ij'); return sample(P, u + .5, v + .5)
def bake(name, im, P, tilt, w, h):
    t = sample(im, *project(spread(P, w, h), tilt)); t.astype('<f4').tofile(os.path.join(OUT, f'{name}_{w}x{h}.f32')); return t
SP = np.stack([X, Y, Z], 2); TP = np.array(tp).reshape(TY + 1, TX + 1, 3)
SP[::4, ::4].astype('<f4').tofile(os.path.join(OUT, f'sheet_{NX // 4 + 1}x{NY // 4 + 1}.f32')); TP[::4, ::4].astype('<f4').tofile(os.path.join(OUT, f'tapemesh_{TX // 4 + 1}x{TY // 4 + 1}.f32'))
scr.hide_render = True; tape.hide_render = True; im = shoot('paper'); a = im[..., 3:]; im = np.where(a > .5, im / np.maximum(a, .5), 0)
# the outermost pixels are half empty: take their light from just inside
for _ in range(2):
    e = im[..., 3] < .999; n = np.stack([np.roll(im, d, x) for d, x in ((1, 0), (-1, 0), (1, 1), (-1, 1))]); ok = n[..., 3:] > .999; im = np.where(e[..., None], (n * ok).sum(0) / np.maximum(ok.sum(0), 1), im)
gain = 1 / np.percentile(im[im[..., 3] > .999][:, :3].max(1), 85); bake('light', np.concatenate([np.clip(im[..., :3] * gain - .03, 0, None), im[..., 3:]], 2), SP, TILT, round(700 * PPP), round(560 * PPP))
tape.hide_render = False; sheet.visible_camera = False; im = shoot('tape'); im[..., :3] *= gain * .92; bake('tape', im, TP, -math.radians(3), round(217 * PPP), round(87.5 * PPP))
c.samples = max(32, SPP // 2); sc.render.resolution_percentage = round(100 / PPP); sheet.visible_camera = True; body = shoot('body')[..., 3]; scr.hide_render = False; al = shoot('shadow')[..., 3]
B = np.clip(body, 0, 1); sh = np.clip((al - B) / np.maximum(1 - B, 1e-2), 0, 1); known = B < .5   # what hides under the sheet does not matter, but it must not leave a hard edge
for _ in range(60): sh = np.where(known, sh, (np.roll(sh, 1, 0) + np.roll(sh, -1, 0) + np.roll(sh, 1, 1) + np.roll(sh, -1, 1)) / 4)
sh.astype('<f4').tofile(os.path.join(OUT, f'shadow_{sh.shape[1]}x{sh.shape[0]}.f32')); print('done gain', gain)

"""Makes Dots/hand.bin, the hand in the settings window, from the points of the web page (docs/hand.js).

The hand is only seen from one side, so everything is worked out here: the pose, the light and which
points are hidden behind a finger. The app then only has to draw 26,000 white dots.
Each point is 10 bytes: position and normal as the camera sees them (tip of the finger = 0, 0, 0), light.

    python3 Tools/hand_points.py      (needs numpy)
"""
import base64, os, re
import numpy as np

N, REACH = 26000, 4.2
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
raw = base64.b64decode(re.search(r'HAND="([^"]+)"', open(os.path.join(here, "docs/hand.js")).read()).group(1))
d = np.frombuffer(raw, np.dtype([("p", "<i2", 3), ("n", "i1", 3), ("cuff", "i1")]))
unit = lambda a: a / np.linalg.norm(a, axis=-1, keepdims=True)
rng = np.random.default_rng(7)

# four points for each stored one, close together on the same bit of surface, as on the web page
p = np.repeat(d["p"] / 32767 * 3.5, 4, 0); n = np.repeat(unit(d["n"] / 127), 4, 0); cuff = np.repeat(d["cuff"], 4)
a = unit(np.cross(np.where(np.abs(n[:, 1:2]) > .9, [[1., 0, 0]], [[0, 1., 0]]), n)); b = np.cross(n, a)
q = rng.random(len(p)) * 2 * np.pi; far = np.where(np.arange(len(p)) % 4, .012 + .02 * rng.random(len(p)), 0)
p = p + (a * np.cos(q)[:, None] + b * np.sin(q)[:, None]) * far[:, None]

def turn(yaw, pitch, roll):
    c, s = np.cos, np.sin
    Y = np.array([[c(yaw), 0, s(yaw)], [0, 1, 0], [-s(yaw), 0, c(yaw)]])
    Z = np.array([[c(pitch), -s(pitch), 0], [s(pitch), c(pitch), 0], [0, 0, 1]])
    X = np.array([[1, 0, 0], [0, c(roll), -s(roll)], [0, s(roll), c(roll)]])
    return Y @ Z @ X

M = turn(np.pi - .42, -.62, .12); tip = np.array([2.09, -.16, -.32]); at = np.array([.52, .72, .2]); eye = np.array([-1.35, .42, 2.15])
world = lambda v: (v - tip) @ M.T + at
z = unit(eye - np.array([.5, .62, 0])); x = unit(np.cross([0, 1, 0], z)); V = np.stack([x, np.cross(z, x), z])
w, wn = world(p), n @ M.T

# the bones: a point is hidden if one of them is between it and the camera
def chain(pts, r): return [(pts[i], pts[i + 1], r[i], r[i + 1]) for i in range(len(pts) - 1)]
B = [*chain([[.98, .03, -.3], [1.47, .1, -.32], [1.8, .03, -.32], [2.05, -.09, -.32]], [.118, .105, .094, .078]), *chain([[1.03, .06, -.07], [1.42, 0, -.07], [1.4, -.33, -.07], [1.16, -.4, -.07]], [.12, .108, .097, .082]),
     *chain([[.99, .04, .15], [1.36, -.04, .15], [1.33, -.35, .15], [1.1, -.4, .15]], [.115, .103, .092, .078]), *chain([[.9, -.01, .35], [1.19, -.09, .36], [1.17, -.34, .35], [.98, -.38, .33]], [.1, .088, .08, .068]),
     *chain([[.2, -.08, -.26], [.62, -.24, -.46], [.98, -.31, -.42], [1.24, -.28, -.35]], [.15, .125, .1, .082]),
     *[([.02, 0, -.14 + i * .09], k, .165, .118) for i, k in enumerate([[.98, .02, -.29], [1.03, .04, -.07], [.99, .02, .15], [.9, -.02, .34]])],
     *[([.1, -.05, -.1 + i * .1], k, .165, .12) for i, k in enumerate([[.92, -.05, -.2], [.95, -.05, .02], [.88, -.06, .24]])],
     *chain([[.05, 0, 0], [-.45, .02, 0], [-3.4, .3, .05]], [.17, .185, .3]), ([-.62, .035, 0], [-3.4, .3, .05], .3, .42)]
v = unit(eye - w); f = (wn * v).sum(1); seen = f > 0
for s in np.linspace(.03, 1.2, 48):
    q = w + v * s
    for a, b, r1, r2 in B:
        a, b = world(np.array(a)), world(np.array(b)); k = np.clip((q - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
        seen &= np.linalg.norm(q - (a + k[:, None] * (b - a)), axis=1) > (r1 + (r2 - r1) * k) * .93

lit = np.maximum(wn @ unit(np.array([-.4, .5, -.8])), 0) ** 1.5 * .8
t = np.clip((p[:, 0] + 1.2) / 3, 0, 1); lit += np.maximum(-wn[:, 1], 0) ** 1.4 * 1.5 * t * t * (3 - 2 * t) * .8
lit = np.where(cuff > 0, .45, 1) * lit
c = (w - at) @ V.T; cn = wn @ V.T
keep = np.flatnonzero(seen & (np.abs(c) < REACH).all(1)); print(len(keep), "points can be seen"); keep = rng.permutation(keep)[:N]
out = np.zeros(N, np.dtype([("p", "<i2", 3), ("n", "i1", 3), ("l", "u1")]))
out["p"] = np.round(c[keep] / REACH * 32767); out["n"] = np.round(cn[keep] * 127); out["l"] = np.round(np.clip(lit[keep], 0, 2) / 2 * 255)
out.tofile(os.path.join(here, "Dots/hand.bin"))
print("extent", c[keep].min(0), c[keep].max(0))

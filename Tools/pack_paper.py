"""Packs what paper.py made into the small files the app ships with.
    python3 Tools/pack_paper.py <folder from paper.py> Paper
Light is stored as the square root of value / 1.6, so that eight bits are enough. The shader turns it back."""
import sys, numpy as np
from PIL import Image

src, out = sys.argv[1:3]
def raw(name, *shape): return np.fromfile(f"{src}/{name}.f32", np.float32).reshape(shape)
def eight(v):
    noise = np.random.default_rng(1).random(v.shape) - .5   # hides the steps in smooth areas
    return np.clip(v * 255 + noise * .8 + .5, 0, 255).astype(np.uint8)
def light(v): return eight(np.sqrt(np.clip(v, 0, None) / 1.6))

sheet = raw("light_1400x1120", 1120, 1400, 4)
print("brightest", sheet[..., :3].max(), "sheet;", end=" ")
Image.fromarray(light(sheet[..., :3])).save(f"{out}/light.png", optimize=True)
tape = raw("tape_434x175", 175, 434, 4)
print(tape[..., :3].max(), "tape")
Image.fromarray(np.dstack([light(tape[..., :3]), np.clip(tape[..., 3] * 255 + .5, 0, 255).astype(np.uint8)])).save(f"{out}/tape.png", optimize=True)
Image.fromarray(eight(np.clip(raw("shadow_1000x800", 800, 1000), 0, 1))).save(f"{out}/shadow.png", optimize=True)
np.concatenate([raw("sheet_61x49", -1), raw("tapemesh_41x13", -1)]).tofile(f"{out}/shape.bin")

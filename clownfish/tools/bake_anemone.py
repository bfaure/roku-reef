# bake_anemone.py: turn the Blender anemone (clownfish/blender/anemone_scene.py) into the TV app's images.
#   python3 clownfish/tools/bake_anemone.py [--budget 2.5] [--samples 128] [--seed 1] [--stage all|select|pack]
# 1. index    one flat-colour render that says which tentacle covers each pixel, plus each tentacle's screen geometry
# 2. select   the visible surface tentacles, most visible first, until their crop boxes add up to the fill budget
#             (in screens of pixels: the TV blends every pixel of every swaying image each frame, and ~4 screens is
#             all it can do at 30 fps, fish included). Each crop box is what's visible of it plus a margin for its sway.
# 3. backdrop the full view with the selected tentacles hidden from the camera (they still cast their shadows): the
#             bed beneath them, an opaque JPEG
# 4. cutouts  each selected tentacle alone on transparent film, cropped to its box, lit and shadowed exactly as in
#             the full view
# 5. pack     roku/images/: bg + tentacle images in depth groups (far -> near), each swaying about its projected base;
#             the fish in meta.json (from bake_fish.py) are kept. Also a preview: backdrop + cut-outs composited, next
#             to the full render, to check they line up.
import os, sys, json, subprocess, random
import numpy as np
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG = os.path.join(ROOT, 'roku', 'images'); BAKE = '/tmp/anemone_bake'
BLENDER = '/Applications/Blender.app/Contents/MacOS/Blender'; SCENE = os.path.join(ROOT, 'blender', 'anemone_scene.py')
def opt(name, default): return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default
BUDGET = float(opt('--budget', 2.5)); SAMPLES = opt('--samples', '128'); SEED = opt('--seed', '1'); STAGE = opt('--stage', 'all')
W, H = 1920, 1080; MARGIN = 28; NGROUPS = 4
os.makedirs(BAKE, exist_ok=True)
def blender(*args):
    subprocess.run([BLENDER, '-b', '-P', SCENE, '--', '--bake', BAKE, '--res', '1', '--samples', SAMPLES, '--seed', SEED, *args],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if STAGE == 'all':
    blender('--mode', 'index'); print('index rendered', flush=True)

if STAGE in ('all', 'select'):
    a = np.asarray(Image.open(os.path.join(BAKE, 'index.png')).convert('RGB')).astype(int)
    pi = a[..., 0] // 4 + 64 * (a[..., 1] // 4)          # pass index = tentacle + 1; 0 = nothing
    ids, cnt = np.unique(pi[pi > 0], return_counts=True)
    cand = []
    for p_, c in zip(ids, cnt):
        if c < 400: continue
        ys, xs = np.nonzero(pi == p_)
        box = [max(0, int(xs.min()) - MARGIN), max(0, int(ys.min()) - MARGIN), min(W, int(xs.max()) + 1 + MARGIN), min(H, int(ys.max()) + 1 + MARGIN)]
        cand.append((int(c), int(p_) - 1, box))
    cand.sort(reverse=True)
    sel, boxes, area = [], {}, 0
    for c, i, b in cand:
        ar = (b[2] - b[0]) * (b[3] - b[1])
        if (area + ar) / (W * H) > BUDGET: continue
        sel.append(i); boxes[str(i)] = b; area += ar
    json.dump({'selected': sel, 'boxes': boxes}, open(os.path.join(BAKE, 'selection.json'), 'w'))
    print(f'selected {len(sel)} of {len(cand)} visible tentacles, {area / (W * H):.2f} screens of pixels', flush=True)

if STAGE == 'all':
    blender('--mode', 'backdrop'); print('backdrop rendered', flush=True)
    blender('--mode', 'cutouts'); print('cut-outs rendered', flush=True)

if STAGE in ('all', 'pack'):
    selj = json.load(open(os.path.join(BAKE, 'selection.json'))); info = json.load(open(os.path.join(BAKE, 'tentacles.json')))
    os.makedirs(IMG, exist_ok=True)
    for f in os.listdir(IMG):
        if f.startswith(('ten_', 'cut_', 'bg')): os.remove(os.path.join(IMG, f))
    # the backdrop is the deep, out-of-focus part of the bed: stored at 1440x810 (the TV scales it to the screen),
    # which saves 3.6 MB of texture memory for the fish
    Image.open(os.path.join(BAKE, 'backdrop.png')).convert('RGB').resize((1440, 810), Image.LANCZOS).save(os.path.join(IMG, 'bg.jpg'), quality=94)
    rnd = random.Random(int(SEED))
    sel = sorted(selj['selected'], key=lambda i: -info[str(i)]['dist'])      # far -> near
    items = []
    for i in sel:
        x0, y0, x1, y1 = selj['boxes'][str(i)]
        im = Image.open(os.path.join(BAKE, 'cut', f'c{i:04d}.png')).convert('RGBA')
        if im.size != (x1 - x0, y1 - y0): im = im.resize((x1 - x0, y1 - y0))
        # fade out toward the crop box: the box is what's visible at rest plus MARGIN px, and the hidden parts of the
        # tentacle in that margin come into view as it sways; ending them in a soft fade (inside the margin, so
        # nothing visible at rest changes) avoids a straight cut edge. Screen edges stay sharp.
        A = np.asarray(im).astype(np.float32); hh, ww = A.shape[:2]
        yy, xx = np.mgrid[0:hh, 0:ww]
        dl = xx + (1e9 if x0 == 0 else 0); dr = ww - 1 - xx + (1e9 if x1 == W else 0)
        dt = yy + (1e9 if y0 == 0 else 0); db = hh - 1 - yy + (1e9 if y1 == H else 0)
        dmin = np.minimum(np.minimum(dl, dr), np.minimum(dt, db))
        k = np.clip(dmin / (MARGIN - 6), 0, 1); k = k * k * (3 - 2 * k)
        A[..., 3] *= k; im = Image.fromarray(A.astype(np.uint8))
        name = f'cut_{i:04d}.png'; im.save(os.path.join(IMG, name), optimize=True)
        bx, by = info[str(i)]['base']
        # sway about the projected base; nearer (bigger) tentacles a little less, so the bulbs move about the same
        # cut off by the screen edge: swaying would pull it in from the edge and uncover a sliver of the backdrop
        edge = x0 == 0 or x1 == W or y1 == H
        items.append(dict(uri=name, w=x1 - x0, h=y1 - y0, x=round(bx), y=round(by), px=round(bx - x0), py=round(by - y0),
                          a0=0.0, amp=round(rnd.uniform(.03, .05) * (.12 if edge else 1), 4), ph=round(rnd.uniform(0, 6.28), 2), d=round(info[str(i)]['dist'], 2)))
    n = len(items); layers = [dict(items=items[k * n // NGROUPS:(k + 1) * n // NGROUPS]) for k in range(NGROUPS)]
    meta_p = os.path.join(IMG, 'meta.json'); meta = json.load(open(meta_p)) if os.path.exists(meta_p) else {}
    # perspective: distance from the camera as a function of screen height (the camera looks down into the bed, so
    # higher on screen is further away); the TV scales a fish by dref / dist(y), so it matches the tentacles around it
    ys_ = np.array([info[str(i)]['bulb'][1] for i in sel]); ds_ = np.array([info[str(i)]['dist'] for i in sel])
    pb, pa = np.polyfit(ys_, ds_, 1)
    meta.update(bg='bg.jpg', layers=layers, persp=dict(a=round(float(pa), 4), b=round(float(pb), 6), dref=round(float(pa + pb * H * .75), 4)))
    meta.setdefault('nFish', 4); meta['bench'] = '--bench' in sys.argv
    # the fish live in the same 3D space as the tentacles: the camera to project them with, and the bulbs of the
    # visible tentacles (world position + bulb radius) as places to swim to and nestle among
    meta['cam'] = json.load(open(os.path.join(BAKE, 'cam.json')))
    meta['anchors'] = [info[str(i)]['bw'] + [info[str(i)]['rb']] for i in sel]
    json.dump(meta, open(meta_p, 'w'), separators=(',', ':'))
    # preview: backdrop + cut-outs (unswayed) composited far -> near, next to the full render if there is one
    comp = Image.open(os.path.join(BAKE, 'backdrop.png')).convert('RGBA')
    for it in items:
        comp.alpha_composite(Image.open(os.path.join(IMG, it['uri'])), (it['x'] - it['px'], it['y'] - it['py']))
    comp.convert('RGB').save(os.path.join(BAKE, 'preview.jpg'), quality=90)
    area = sum(it['w'] * it['h'] for it in items) / (W * H)
    print(f'packed {n} tentacles in {NGROUPS} depth groups, {area:.2f} screens of pixels; preview {BAKE}/preview.jpg', flush=True)

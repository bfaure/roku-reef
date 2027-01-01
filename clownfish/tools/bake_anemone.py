# bake_anemone.py: turn the Blender anemone (clownfish/blender/anemone_scene.py) into the TV app's images.
#   python3 clownfish/tools/bake_anemone.py [--budget 1.3] [--fresh] [--samples 128] [--seed 1] [--stage all|select|pack]
# 1. index    one flat-colour render that says which tentacle covers each pixel, plus each tentacle's screen geometry
# 2. select   the surface tentacles to sway, with everything in front of them, until their crop boxes reach the fill budget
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
IMG = os.path.join(ROOT, 'roku', 'images'); BAKE = os.path.join(ROOT, 'blender', 'bake', 'anemone')   # kept: a rerun carries on; --fresh starts over
BLENDER = '/Applications/Blender.app/Contents/MacOS/Blender'; SCENE = os.path.join(ROOT, 'blender', 'anemone_scene.py')
def opt(name, default): return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default
BUDGET = float(opt('--budget', 1.3)); SAMPLES = opt('--samples', '128'); SEED = opt('--seed', '1'); STAGE = opt('--stage', 'all')
W, H = 1920, 1080; MARGIN = 28; MARGINY = 16;   # they mostly move sideways
NGROUPS = 4
os.makedirs(BAKE, exist_ok=True)
def power_ok():
    """False on battery below 40%: a bake is a long, heavy GPU job"""
    o = subprocess.run(['pmset', '-g', 'batt'], capture_output=True, text=True).stdout; import re
    m = re.search(r'(\d+)%', o); return 'AC Power' in o or not m or int(m.group(1)) >= 40
def blender(*args):
    if not power_ok(): sys.exit('battery low: plug in and run this again (it carries on from here)')
    subprocess.run(['nice', '-n', '15', BLENDER, '-b', '-P', SCENE, '--', '--bake', BAKE, '--res', '1', '--samples', SAMPLES, '--seed', SEED, *args],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def step(name, *args):
    # one Blender at a time: several at once starved the screen of the GPU and crashed the Mac
    done = os.path.join(BAKE, name + '.done')
    if os.path.exists(done): return
    blender(*args); open(done, 'w').close(); print(name, 'rendered', flush=True)
if '--fresh' in sys.argv:
    for f in os.listdir(BAKE):
        if f.endswith('.done'): os.remove(os.path.join(BAKE, f))

if STAGE == 'all':
    step('index', '--mode', 'index')

def owners():
    a = np.asarray(Image.open(os.path.join(BAKE, 'index.png')).convert('RGB')).astype(int)
    return a[..., 0] // 4 + 64 * (a[..., 1] // 4) - 1     # which tentacle each pixel shows; -1 = none
def in_front():
    """{(back, front): True} for every two tentacles that touch on screen, from the measured depth either side of their
    shared edge (the distance to a bulb's centre gets some pairs wrong)"""
    own = owners(); Z = np.asarray(Image.open(os.path.join(BAKE, 'depth.png'))).astype(np.float64) / 65535 * 35 + 5; vote = {}
    for s0, s1 in (((slice(None), slice(None, -1)), (slice(None), slice(1, None))), ((slice(None, -1), slice(None)), (slice(1, None), slice(None)))):
        A, B, za, zb = own[s0], own[s1], Z[s0], Z[s1]; k = (A != B) & (A >= 0) & (B >= 0)
        for p_, q_, dz in zip(A[k], B[k], (zb - za)[k]):      # dz > 0: p is nearer
            if p_ > q_: p_, q_, dz = q_, p_, -dz
            v = vote.setdefault((int(p_), int(q_)), [0, 0]); v[0 if dz > 0 else 1] += 1
    return {((q_, p_) if v[0] >= v[1] else (p_, q_)): v for (p_, q_), v in vote.items() if sum(v) >= 6}

if STAGE in ('all', 'select'):
    # choose the swaying tentacles. Rule: whatever is in front of a swaying tentacle is a cut-out too. The backdrop is
    # drawn behind everything, so a backdrop tentacle that looked nearer than a swaying one behaved as if it were
    # further away: swaying tentacles and fish passed over it. So each choice brings everything in front of it along
    own = owners(); info = json.load(open(os.path.join(BAKE, 'tentacles.json'))); rel = in_front()
    cnt = {int(i): int(c) for i, c in zip(*np.unique(own[own >= 0], return_counts=True))}; boxes = {}
    for i in cnt:
        ys, xs = np.nonzero(own == i)
        boxes[i] = [max(0, int(xs.min()) - MARGIN), max(0, int(ys.min()) - MARGINY), min(W, int(xs.max()) + 1 + MARGIN), min(H, int(ys.max()) + 1 + MARGINY)]
    ar = {i: (b[2] - b[0]) * (b[3] - b[1]) / (W * H) for i, b in boxes.items()}
    front = {i: set() for i in cnt}
    for b_, f_ in rel: front[b_].add(f_)
    def closure(i, have):
        st, out = [i], set()
        while st:
            x = st.pop()
            if x not in out and x not in have: out.add(x); st += front[x]
        return out
    have, area = set(), 0.0
    while True:
        best = None
        for i in cnt:
            if i in have or cnt[i] < 400: continue
            c = closure(i, have); A = sum(ar[x] for x in c)
            if area + A > BUDGET: continue
            bx, by = info[str(i)]['bulb']      # most visible for its cost, spread over the screen
            g = sum(cnt[x] for x in c) / A / (1 + .5 * sum(np.hypot(info[str(h)]['bulb'][0] - bx, info[str(h)]['bulb'][1] - by) < 250 for h in have))
            if best is None or g > best[0]: best = (g, c, A)
        if best is None: break
        have |= best[1]; area += best[2]
    sel = sorted(have)
    assert not [1 for b_, f_ in rel if b_ in have and f_ not in have]
    json.dump({'selected': sel, 'boxes': {str(i): boxes[i] for i in sel}}, open(os.path.join(BAKE, 'selection.json'), 'w'))
    mixed = sum(min(v) > .25 * sum(v) for v in rel.values())
    print(f'selected {len(sel)} of {len(cnt)} tentacles, {area:.2f} screens of pixels; {mixed} of {len(rel)} touching pairs intersect', flush=True)

if STAGE == 'all':
    # the full view too (--mode beauty): fills the slivers beside the cut-outs (see pack) and gives the light map. The
    # cut-outs go in batches, so an interrupted bake carries on where it stopped
    sel = json.load(open(os.path.join(BAKE, 'selection.json')))['selected']
    step('backdrop', '--mode', 'backdrop'); step('full', '--mode', 'beauty', '--out', os.path.join(BAKE, 'full.png'))
    for k in range(4): step(f'cutouts{k}', '--mode', 'cutouts', '--only', ','.join(map(str, sel[k::4])))

if STAGE in ('all', 'pack'):
    selj = json.load(open(os.path.join(BAKE, 'selection.json'))); info = json.load(open(os.path.join(BAKE, 'tentacles.json')))
    os.makedirs(IMG, exist_ok=True)
    for f in os.listdir(IMG):
        if f.startswith(('ten_', 'cut_', 'bg')): os.remove(os.path.join(IMG, f))
    # the backdrop is the deep, out-of-focus part of the bed: stored at 1024x576 (the TV scales it to the screen),
    # which saves 5.9 MB of texture memory for the fish
    # slivers: where a backdrop tentacle hides part of a swaying one, the cut-out ends at its edge, and swaying away
    # from it uncovered a thin line of the black bed. The backdrop gets a narrow band of the swaying tentacle's own
    # pixels there (not along its free outline, where a still copy of it would show)
    from scipy import ndimage as ndi
    full = Image.open(os.path.join(BAKE, 'full.png')).convert('RGB'); F_ = np.asarray(full).astype(np.float32)
    BD = np.asarray(Image.open(os.path.join(BAKE, 'backdrop.png')).convert('RGB')).astype(np.float32)
    own = owners()
    dist = np.full(5000, 1e9); [dist.__setitem__(int(k), v['dist']) for k, v in info.items()]
    selm = np.zeros(5000, bool); selm[selj['selected']] = True
    band = np.zeros((H, W), bool)
    for i in selj['selected']:
        x0, y0, x1, y1 = selj['boxes'][str(i)]; o = own[y0:y1, x0:x1]; me_ = o == i; near = dist[o] < dist[i]
        front = near & ~selm[o] & (o >= 0); free = ~me_ & ~near
        band[y0:y1, x0:x1] |= me_ & ndi.binary_dilation(front, iterations=20) & ~ndi.binary_dilation(free, iterations=16)
    ba = np.clip(ndi.gaussian_filter(ndi.binary_dilation(band, iterations=2).astype(np.float32), 1.5), 0, 1)[..., None]
    Image.fromarray((BD * (1 - ba) + F_ * ba).astype(np.uint8)).resize((1024, 576), Image.LANCZOS).save(os.path.join(IMG, 'bg.jpg'), quality=95)
    rnd = random.Random(int(SEED))
    # drawing order, far -> near: by distance, but never a tentacle before one it is in front of on screen
    todo = set(selj['selected']); behind = {i: set() for i in todo}; sel = []
    for b_, f_ in in_front():
        if b_ in todo and f_ in todo: behind[f_].add(b_)
    while todo:
        free = [i for i in todo if not behind[i] & todo] or list(todo)
        i = max(free, key=lambda i: info[str(i)]['dist']); sel.append(i); todo.remove(i)
    # the distance each acts at for the fish: as measured, evened out where the order above differs (never increasing)
    blk = []
    for i in sel:
        blk.append([info[str(i)]['dist'], 1])
        while len(blk) > 1 and blk[-2][0] < blk[-1][0]: v, n_ = blk.pop(); u, m_ = blk.pop(); blk.append([(v * n_ + u * m_) / (n_ + m_), n_ + m_])
    dist_of = dict(zip(sel, [v for v, n_ in blk for _ in range(n_)]))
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
        k = np.clip(np.minimum(np.minimum(dl, dr) / (MARGIN - 6), np.minimum(dt, db) / (MARGINY - 4)), 0, 1); k = k * k * (3 - 2 * k)
        A[..., 3] *= k; im = Image.fromarray(A.astype(np.uint8))
        # tentacles away from the focus are blurred by the lens: stored smaller (the TV stretches them back), which looks the
        # same and frees memory for more fish frames. blur: its width in pixels (lens 50 mm f/.3, focused 17 away)
        d_ = info[str(i)]['dist']; blur = .05 / .3 * abs(d_ - 17) / 17 * 2667 / d_; k_ = min(1, max(.6, 2.6 / max(blur, .1)))
        if k_ < .95: im = im.convert('RGBa').resize((round(im.size[0] * k_), round(im.size[1] * k_)), Image.LANCZOS).convert('RGBA')
        name = f'cut_{i:04d}.png'; im.save(os.path.join(IMG, name), optimize=True)
        bx, by = info[str(i)]['base']
        # sway about the projected base; nearer (bigger) tentacles a little less, so the bulbs move about the same
        # cut off by the screen edge: swaying would pull it in from the edge and uncover a sliver of the backdrop
        edge = x0 == 0 or x1 == W or y1 == H
        # and it sits 3 px past that edge, so the little it does move never shows a gap there
        ox = 3 * ((x1 == W) - (x0 == 0)); oy = 3 * ((y1 == H) - (y0 == 0))
        items.append(dict(uri=name, w=x1 - x0, h=y1 - y0, x=round(bx) + ox, y=round(by) + oy, px=round(bx - x0), py=round(by - y0),
                          a0=0.0, amp=round(rnd.uniform(.03, .05) * (.12 if edge else 1), 4), ph=round(rnd.uniform(0, 6.28), 2), d=round(dist_of[i], 2)))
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
    # how bright the bed is around every spot (32 x 18 grid, 0..1): the TV lights each fish to match where it is
    L_ = ndi.gaussian_filter(F_ @ np.array([.3, .59, .11], np.float32), 45); L_ = np.clip(L_ / np.percentile(L_, 88), 0, 1)
    meta['light'] = [[round(float(L_[int((r + .5) * H / 18), int((c + .5) * W / 32)]), 3) for c in range(32)] for r in range(18)]
    # the nearest backdrop tentacle around every spot (same grid): fish stay nearer than this, since the backdrop is
    # always drawn behind them
    dpt = np.full(5000, 99.0); [dpt.__setitem__(int(k), v['dist'] - v['rb'] * .5) for k, v in info.items()]; dpt[selj['selected']] = 99.0
    far = np.where(own >= 0, dpt[own], 99.0)
    meta['far'] = [[round(float(far[max(0, r * 60 - 40):r * 60 + 100, max(0, c * 60 - 60):c * 60 + 120].min()), 2) for c in range(32)] for r in range(18)]
    meta['margin'] = [MARGIN, MARGINY]
    # two tiny soft images: the shadow under a fish, and a drifting speck
    def soft(name, w, h, p, peak, rgb):
        yy, xx = np.mgrid[0:h, 0:w]; d = np.hypot((xx + .5) / w * 2 - 1, (yy + .5) / h * 2 - 1)
        k = np.clip(1 - d, 0, 1); k = (k * k * (3 - 2 * k)) ** p
        im = np.zeros((h, w, 4), np.uint8); im[..., :3] = rgb; im[..., 3] = (k * peak * 255).astype(np.uint8); Image.fromarray(im).save(os.path.join(IMG, name))
    soft('fish_shadow.png', 96, 96, .8, 1, (0, 8, 4)); soft('speck.png', 16, 16, 1.2, 1, (215, 255, 215))
    meta['cam'] = json.load(open(os.path.join(BAKE, 'cam.json')))
    meta['anchors'] = [info[str(i)]['bw'] + [info[str(i)]['rb']] for i in sel]
    json.dump(meta, open(meta_p, 'w'), separators=(',', ':'))
    # preview: backdrop + cut-outs (unswayed) composited far -> near, next to the full render if there is one
    comp = Image.open(os.path.join(BAKE, 'backdrop.png')).convert('RGBA')
    for it in items:
        q = Image.new('RGBA', comp.size); q.paste(Image.open(os.path.join(IMG, it['uri'])).resize((it['w'], it['h']), Image.BILINEAR), (it['x'] - it['px'], it['y'] - it['py'])); comp.alpha_composite(q)
    comp.convert('RGB').save(os.path.join(BAKE, 'preview.jpg'), quality=90)
    area = sum(it['w'] * it['h'] for it in items) / (W * H)
    print(f'packed {n} tentacles in {NGROUPS} depth groups, {area:.2f} screens of pixels; preview {BAKE}/preview.jpg', flush=True)

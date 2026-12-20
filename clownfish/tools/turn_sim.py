# turn_sim.py: draw a fish turn frame by frame exactly as the TV app does (same views, weights, scaling) and measure
# how much the fish's outline changes from one frame to the next. A smooth turn changes a little every frame; a
# flicker or stutter shows up as a spike. Writes a filmstrip and prints the per-frame change.
#   python3 clownfish/tools/turn_sim.py [--turn 162] [--dur .62] [--frames 20] [--out /tmp/turnsim.jpg] [--tkfix]
import json, math, sys, os
import numpy as np
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def opt(n, d): return sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
m = json.load(open(os.path.join(ROOT, 'roku', 'images', 'meta.json'))); fm = m['fish']
nH, nF, nT, tk, hw = fm['nH'], fm['nF'], fm['nT'], fm['tk'], fm['hw']; thw = fm.get('thw')
P = json.load(open(os.path.join(ROOT, 'tools', 'turn_params.json'))) if os.path.exists(os.path.join(ROOT, 'tools', 'turn_params.json')) else {}
sheets = [Image.open(os.path.join(ROOT, 'roku', 'images', s['uri'])).convert('RGBA') for s in fm['sheets']]
TAU = 2 * math.pi; cl = lambda v, a, b: max(a, min(b, v))
def view(ci):
    c = fm['cells'][ci]; return sheets[c[0]].crop((c[1], c[2], c[1] + c[3], c[2] + c[4])), c[5], c[6]
def draw(out, ci, op, sx, sy, cx, cy, k):
    im, ax, ay = view(ci); im = im.resize((max(1, round(im.size[0] * sx * k)), max(1, round(im.size[1] * sy * k))), Image.BILINEAR)
    if op < 1: im.putalpha(im.getchannel('A').point(lambda v: int(v * op)))
    out.alpha_composite(im, (int(round(cx - ax * sx * k)), int(round(cy - ay * sy * k))))
E = math.radians(float(opt('--turn', 162))); dur = float(opt('--dur', min(1.15, max(.6, .55 + float(opt('--turn', 162)) / 180 * .6)))); N = int(opt('--frames', 20)); side = 1
h0 = .3; dt = 1 / 30; ph = 3.03; phSet = False
TL = fm['turn']
def rot(p):
    # trapezoidal angular speed: ease in over rin, steady, ease out over rout; done by rotEnd
    q = cl(p / TL['rotEnd'], 0, 1); r1, r2 = TL['rin'], TL['rout']; v = 1 / (1 - r1 / 2 - r2 / 2)
    if q < r1: return v * q * q / (2 * r1)
    if q < 1 - r2: return v * (q - r1 / 2)
    return 1 - v * (1 - q) ** 2 / (2 * r2)
frames = []; prev = None; out_rows = []; hprev = h0; T = 0.0
nfr = int(dur / dt) + 8
for n in range(nfr):
    p = cl(n * dt / dur, 0, 1); h = h0 + E * rot(p)
    if p > .6 and not phSet: phSet = True; ph = 6.17
    ph = (ph + TAU * 1.7 * (1.6 if .5 < p < 1 else 1) * dt) % TAU
    r = lambda a, b: cl((p - TL[a]) / (TL[b] - TL[a]), 0, 1)
    if p < 1:
        wC = cl(p / TL['cin'], 0, 1) * (1 - r('cma', 'cmb')); wM = r('cma', 'cmb') * (1 - r('msa', 'msb')); wS = r('msa', 'msb') * (1 - r('sa', 'sb'))
    else: wC = wM = wS = 0
    sw = cl(1 - wC - wM - wS, 0, 1)
    hf = h / TAU * nH; hd = int(hf + .5) % nH; i0 = int(hf) % nH; a = hf - int(hf); wT = hw[i0] * (1 - a) + hw[(i0 + 1) % nH] * a
    ff = ph / TAU * nF; f0 = int(ff) % nF; b = ff - int(ff); f1 = (f0 + 1) % nF
    tf = h / TAU * nT; t0 = int(tf) % nT; t1 = (t0 + 1) % nT; ta = tf - int(tf); tb = nH * nF
    # neighbouring turn views are blended only while the rotation is slow (< 3 deg a frame, fading out by 6): at
    # speed they're a new picture every frame anyway, and a blend there showed a doubled tail
    dpf = abs(math.degrees(h - hprev)); hprev = h
    bl = cl((6 - dpf) / 3, 0, 1)
    tn = t0 if ta < .5 else t1
    wt0 = (1 - ta) * bl + (1 - bl) * (tn == t0); wt1 = 1 - wt0
    def tsx(pose, ti):
        base = (pose * 2 + side) * nT
        return tk * (thw[base + t0] * (1 - ta) + thw[base + t1] * ta) / thw[base + ti]
    cand = [(hd * nF + f0, sw * (1 - b), wT / hw[hd], 1), (hd * nF + f1, sw * b, wT / hw[hd], 1)]
    for pose, wp in ((0, wC), (1, wM), (2, wS)):
        for ti, wt in ((t0, wt0), (t1, wt1)):
            cand.append((tb + (pose * 2 + side) * nT + ti, wp * wt, tsx(pose, ti), tk))
    th = .02
    cand = [c for c in sorted(cand, key=lambda c: -c[1]) if c[1] >= th][:4]
    out = Image.new('RGBA', (300, 260), (14, 52, 34, 255)); acc = 0
    for i, (ci, w, sx, sy) in enumerate(cand):
        acc += w; draw(out, ci, 1 if i == 0 else w / acc, sx, sy, 150, 130, .72)
    frames.append(out)
    A = np.asarray(out.convert('RGB')).astype(np.float32)
    if prev is not None:
        diff = np.abs(A - prev).mean()
        out_rows.append((n, round(p, 2), round(diff, 2), round(dpf, 1), '+'.join(f'{"swim" if c[0] < tb else "CMS"[(c[0] - tb) // (2 * nT)]}{c[1]:.2f}' for c in cand)))
    prev = A
for r in out_rows: print(*r)
d = [r[2] for r in out_rows if r[1] < 1]; med = float(np.median(d))
print(f'median change {med:.2f}, max {max(d):.2f} (frame {out_rows[int(np.argmax(d))][0]}), spikes over 2x median: {sum(1 for v in d if v > 2 * med)}')
cols = 10; S = Image.new('RGBA', (300 * cols, 260 * ((len(frames) + cols - 1) // cols)), (0, 0, 0, 255))
for i, f in enumerate(frames): S.paste(f, ((i % cols) * 300, (i // cols) * 260))
S.convert('RGB').save(opt('--out', '/tmp/turnsim.jpg'), quality=86)

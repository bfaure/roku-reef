# turn_sim.py: draw a fish turn frame by frame exactly as the TV app does (ClownScene.brs drawFish/updFish: same views,
# weights, scaling, timeline) at 60 frames a second, and measure how much the picture changes from one frame to the
# next. A fluid turn changes a little every frame; a jump shows up as a spike. Writes a filmstrip.
#   python3 clownfish/tools/turn_sim.py [--start 30] [--turn 150] [--out /tmp/turnsim.jpg]
# (start and end are on the swimming directions, as in the app: turns end exactly on one of them)
import json, math, sys, os
import numpy as np
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def opt(n, d): return sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
m = json.load(open(os.path.join(ROOT, 'roku', 'images', 'meta.json'))); fm = m['fish']
nH, nF, nT, nHF, tk = fm['nH'], fm['nF'], fm['nT'], fm['nHF'], fm['tk']; thw = fm['thw']; TL = fm['turn']
sheets = [Image.open(os.path.join(ROOT, 'roku', 'images', s['uri'])).convert('RGBA') for s in fm['sheets']]
TAU = 2 * math.pi; cl = lambda v, a, b: max(a, min(b, v))
def view(ci):
    c = fm['cells'][ci]; return sheets[c[0]].crop((c[1], c[2], c[1] + c[3], c[2] + c[4])), c[5], c[6]
def draw(out, ci, op, sx, sy, cx, cy, k):
    im, ax, ay = view(ci); im = im.resize((max(1, round(im.size[0] * sx * k)), max(1, round(im.size[1] * sy * k))), Image.BILINEAR)
    if op < 1: im.putalpha(im.getchannel('A').point(lambda v: int(v * op)))
    out.alpha_composite(im, (int(round(cx - ax * sx * k)), int(round(cy - ay * sy * k))))
def rot(p):
    q = cl(p / TL['rotEnd'], 0, 1); r1, r2 = TL['rin'], TL['rout']; v = 1 / (1 - r1 / 2 - r2 / 2)
    if q < r1: return v * q * q / (2 * r1)
    if q < 1 - r2: return v * (q - r1 / 2)
    return 1 - v * (1 - q) ** 2 / (2 * r2)
step = 360 / nH
h0 = math.radians(float(opt('--start', 30))); E = math.radians(float(opt('--turn', 150))); sd = 1 if E > 0 else 0
tDur = min(1.15, max(.6, .55 + abs(math.degrees(E)) / 180 * .6)); dt = 1 / 60
hs = int(round(math.degrees(h0) / step)) % nH; he = int(round(math.degrees(h0 + E) / step)) % nH
ph = 3.03 if E > 0 else 6.17; phSet = False
eB = nH * nF + 6 * nT + nH * nHF
frames, prev, rows = [], None, []
for n in range(int(tDur / dt) + 10):
    tT = n * dt / tDur; p = cl(tT, 0, 1); turning = tT < 1
    h = h0 + E * rot(cl((p - .12 / tDur) / (1 - .12 / tDur), 0, 1))
    hwT = float(opt('--handoff', .002)) / tDur; pxT = .12 / tDur
    mS2 = (TL['sa'] + TL['sb']) / 2 + .08 / tDur
    if turning and p > mS2 and not phSet: phSet = True; ph = 3.03 if E > 0 else 6.17
    ph = (ph + TAU * fm['beat'] * (1.1 + .6 * .5) * (1.6 if .5 < p < 1 else 1) * dt) % TAU
    mC = (TL['cma'] + TL['cmb']) / 2; mM = (TL['msa'] + TL['msb']) / 2; mS = (TL['sa'] + TL['sb']) / 2 + pxT * 2 / 3 - hwT
    r = lambda a, c: cl((p - a + hwT) / (2 * hwT), 0, 1)
    if turning:
        wC = cl((p - pxT + 2 * hwT) / (2 * hwT), 0, 1) * (1 - r(mC, 0)); wM = r(mC, 0) * (1 - r(mM, 0)); wS = r(mM, 0) * (1 - r(mS, 0))
    else: wC = wM = wS = 0
    sw = cl(1 - wC - wM - wS, 0, 1)
    hd = int(round(math.degrees(h) / step)) % nH; f0 = int(round(ph / TAU * nF)) % nF
    ti = int(round(math.degrees(h) / (360 / nT))) % nT; tb = nH * nF
    cand = [(hd * nF + f0, sw, 1, 1)] + [(tb + (pose * 2 + sd) * nT + ti, w, tk, tk) for pose, w in ((0, wC), (1, wM), (2, wS))]
    eCell = None
    if turning:
        pE = .12 / tDur
        if p < pE:
            k = int(p / pE * 4)
            if k >= 1: eCell = eB + ((k - 1) * 2 + sd) * nH + hs
        else:
            mSx = (TL['sa'] + TL['sb']) / 2; pX = .12 / tDur
            if mSx <= p < mSx + pX * 2 / 3:
                k = min(1, int((p - mSx) / (pX / 3))); eCell = eB + 6 * nH + (k * 2 + sd) * nH + he
    if eCell is not None: cand = [(eCell, 1, tk, tk)]
    cand = [c for c in sorted(cand, key=lambda c: -c[1]) if c[1] >= .02][:4]
    out = Image.new('RGBA', (300, 260), (14, 52, 34, 255)); acc = 0
    for i, (ci, w, sx, sy) in enumerate(cand):
        acc += w; draw(out, ci, 1 if i == 0 else w / acc, sx, sy, 150, 130, .72)
    frames.append(out)
    A = np.asarray(out.convert('RGB')).astype(np.float32)
    if prev is not None:
        lab = '+'.join(('swim' if c[0] < tb else 'CMS'[(c[0] - tb) // (2 * nT)] if c[0] < eB else ('in' if c[0] < eB + 6 * nH else 'out')) + f'{c[1]:.2f}' for c in cand)
        rows.append((n, round(p, 2), round(float(np.abs(A - prev).mean()), 2), lab))
    prev = A
for r_ in rows: print(*r_)
d = [r_[2] for r_ in rows]; med = float(np.median([v for v in d if v > 0.05] or [0]))
print(f'median change {med:.2f}, max {max(d):.2f} (frame {rows[int(np.argmax(d))][0]}), spikes over 2.5x median: {sum(1 for v in d if v > 2.5 * med)}')
cols = 12; S = Image.new('RGBA', (300 * cols, 260 * ((len(frames) + cols - 1) // cols)), (0, 0, 0, 255))
for i, f in enumerate(frames): S.paste(f, ((i % cols) * 300, (i // cols) * 260))
S.convert('RGB').resize((S.size[0] // 2, S.size[1] // 2)).save(opt('--out', '/tmp/turnsim.jpg'), quality=86)

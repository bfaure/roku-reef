# bake_fish.py: render the 3D clownfish (clownfish/blender/fish_model.py) in every view the TV app needs and pack the
# views into sheets, replacing the fish in clownfish/roku/images/meta.json:
#   swimming      12 headings x 16 tail-beat frames                       (--headings, --frames, --cell 290x262)
#   turn poses    C wind-up / M mid-whip / S power stroke x 2 directions x 64 angles  (--turn-headings, --turn-cell)
#   hover/rowing  12 headings x 12 even steps of one stroke, played back and forth  (--hover-frames, --hover-cell)
# One Blender at a time, at low priority (several at once starved the screen of the GPU and crashed the Mac). Renders are
# kept in clownfish/blender/bake/fish, and a bake that was interrupted carries on where it stopped; --fresh starts over
# (needed after changing the model)
#   turn entry    3 part-curled C poses and 2 part-relaxed S poses at the 12 headings
#   python3 clownfish/tools/bake_fish.py [--samples 96] [--swim-only | --turn-only | --hover-only | --ends-only | --pack-only]
# (the --*-only flags do one group and re-pack, keeping the other renders)
# Each view is cropped to its content; all views share the fish's centre as anchor (ax, ay), so the TV can cross-fade
# any two of them without the fish jumping. Sheets are at most 1920x1080 (the screen size: larger textures may be
# scaled down on some Rokus).
import os, sys, json, subprocess, shutil
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG = os.path.join(ROOT, 'roku', 'images'); TMP = os.path.join(ROOT, 'blender', 'bake', 'fish')
BLENDER = '/Applications/Blender.app/Contents/MacOS/Blender'
def opt(name, default): return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default
NH, NF = int(opt('--headings', 12)), int(opt('--frames', 16)); CELL = opt('--cell', '290x262'); SAMPLES = opt('--samples', 96)
BEND = .5   # the turn poses: body curved into a C, one each way
NT, TCELL = int(opt('--turn-headings', 64)), opt('--turn-cell', '166x176')   # turn poses every 5.6 degrees (~34 a second at turning speed)
# hover: a fish holding still makes small, quick tail movements and sculls with its pectorals (slow-motion swimming
# showed only ~12 tail positions a second): its own cycle, small tail amplitude, stronger fin strokes
NHF, HCELL, HAMP, HPECT = int(opt('--hover-frames', 12)), opt('--hover-cell', '250x226'), .035, 1.25
HW, HH = [int(v) for v in HCELL.split('x')]
POSES = ('C', 'M', 'S')   # wind-up, mid-whip, power stroke
# where the tail is in its swing for each pose (swim cycle phase, 0..1), so each pose continues the swim pose it comes
# from / goes to: C (and the entry curls) with the tail on the inside of the turn, M with it crossing the centre
# line, S (and the exit poses) with it on the outside. dir +1 (turning right): inside is the fish's right.
PH = {('C', 1): .482, ('C', -1): .982, ('M', 1): .732, ('M', -1): .232, ('S', 1): .982, ('S', -1): .482}
TW, TH = [int(v) for v in TCELL.split('x')]
TILT = float(opt('--tilt', 0))   # the most the TV tilts a fish (rad); sheet gaps are sized for it. 0: fish are never rotated
CW, CH = [int(v) for v in CELL.split('x')]
heads = ','.join(str(round(h * 360 / NH, 3)) for h in range(NH))
PARTIAL = any(a in sys.argv for a in ('--pack-only', '--turn-only', '--swim-only', '--hover-only', '--ends-only'))   # keep earlier renders
if '--fresh' in sys.argv and not PARTIAL:
  shutil.rmtree(TMP, ignore_errors=True)
os.makedirs(TMP, exist_ok=True)
theads = ','.join(str(round(h * 360 / NT, 3)) for h in range(NT))
runs = []
if '--pack-only' not in sys.argv and '--turn-only' not in sys.argv:
    runs += [(f'f{f:02d}', ['--headings', heads, '--cell', CELL, '--phase', str(f / NF)]) for f in range(NF)]
if '--pack-only' not in sys.argv and '--swim-only' not in sys.argv and '--hover-only' not in sys.argv:
    # the two phases of a turn (C wind-up, S power stroke), each for both turn directions
    runs += [(f't{st}{k}', ['--headings', theads, '--cell', TCELL, '--phase', str(PH[(st, d)]), '--pose', st, '--dir', str(d)]) for st in POSES for k, d in ((0, -1), (1, 1))]
if '--pack-only' not in sys.argv and '--turn-only' not in sys.argv and '--swim-only' not in sys.argv:
    runs += [(f'v{g:02d}', ['--headings', heads, '--cell', HCELL, '--stroke', str(round(-1 + 2 * g / (NHF - 1), 4)), '--amp', str(HAMP), '--pect', str(HPECT)]) for g in range(NHF)]
# going into and out of a turn: in-between poses at the swimming headings only (turns start and end on them):
# entry: a quarter, half and three-quarter C; exit: two-thirds and one-third S
ENTRY, EXIT = (.3, .55, .8), (.66, .33)
if '--pack-only' not in sys.argv and '--turn-only' not in sys.argv and '--swim-only' not in sys.argv and '--hover-only' not in sys.argv:
    runs += [(f'e{st}{k}', ['--headings', heads, '--cell', TCELL, '--phase', str(PH[('C', d)]), '--pose', 'C', '--dir', str(d), '--curl', str(c)]) for st, c in enumerate(ENTRY) for k, d in ((0, -1), (1, 1))]
    runs += [(f'x{st}{k}', ['--headings', heads, '--cell', TCELL, '--phase', str(PH[('S', d)]), '--pose', 'S', '--dir', str(d), '--curl', str(c)]) for st, c in enumerate(EXIT) for k, d in ((0, -1), (1, 1))]
if '--ends-only' in sys.argv: runs = [(f'e{st}{k}', ['--headings', heads, '--cell', TCELL, '--phase', str(PH[('C', d)]), '--pose', 'C', '--dir', str(d), '--curl', str(c)]) for st, c in enumerate(ENTRY) for k, d in ((0, -1), (1, 1))] + [(f'x{st}{k}', ['--headings', heads, '--cell', TCELL, '--phase', str(PH[('S', d)]), '--pose', 'S', '--dir', str(d), '--curl', str(c)]) for st, c in enumerate(EXIT) for k, d in ((0, -1), (1, 1))]
if '--hover-only' in sys.argv: runs = [r for r in runs if r[0].startswith('v')]
def power_ok():
    """False on battery below 40%: a bake is a long, heavy GPU job"""
    o = subprocess.run(['pmset', '-g', 'batt'], capture_output=True, text=True).stdout; import re
    m = re.search(r'(\d+)%', o); return 'AC Power' in o or not m or int(m.group(1)) >= 40
def render(run):
    # one Blender run per swim frame (or turn pose) renders all the headings for it
    tag, extra = run; done = f'{TMP}/{tag}.done'
    if os.path.exists(done): return
    if not power_ok(): sys.exit('battery low: plug in and run this again (it carries on from here)')
    subprocess.run(['nice', '-n', '15', BLENDER, '-b', '-P', os.path.join(ROOT, 'blender', 'fish_model.py'), '--', '--out', f'{TMP}/{tag}.png',
                    '--samples', str(SAMPLES), *extra],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    open(done, 'w').close(); print(f'{tag} rendered', flush=True)
for r_ in runs: render(r_)
# pack: cell order = heading * NF + frame (what ClownScene.brs expects)
views = []
# order: swim frames (heading * NF + frame), then the turn poses (NH * NF + (pose * 2 + side) * NT + turn heading;
# pose 0 = C wind-up, 1 = M mid-whip, 2 = S power stroke; side 0 = turning left, i.e. heading decreasing). Each crop keeps the fish
# centre as its anchor.
def fname(tag, deg): return f'{TMP}/{tag}_h{int(deg):03d}.png'
src = [(fname(f'f{f:02d}', h * 360 / NH), CW, CH) for h in range(NH) for f in range(NF)] + [(fname(f't{st}{k}', h * 360 / NT), TW, TH) for st in POSES for k in (0, 1) for h in range(NT)] \
    + [(fname(f'v{g:02d}', h * 360 / NH), HW, HH) for h in range(NH) for g in range(NHF)] \
    + [(fname(f'e{st}{k}', h * 360 / NH), TW, TH) for st in range(len(ENTRY)) for k in (0, 1) for h in range(NH)] \
    + [(fname(f'x{st}{k}', h * 360 / NH), TW, TH) for st in range(len(EXIT)) for k in (0, 1) for h in range(NH)]
# after the hover views: entry poses (base + (stage * 2 + side) * NH + heading), then exit poses (same layout)
for path, CW_, CH_ in src:
        im = Image.open(path).convert('RGBA')
        bb = im.getchannel('A').point(lambda v: 255 if v > 3 else 0).getbbox() or (0, 0, 2, 2)
        x0, y0, x1, y1 = max(0, bb[0] - 2), max(0, bb[1] - 2), min(CW_, bb[2] + 2), min(CH_, bb[3] + 2)
        im = im.crop((x0, y0, x1, y1))
        # the TV draws the fish ~1.3x larger than rendered (memory), and its bilinear filtering softens them: a light
        # unsharp mask on the colour (not the alpha edge) keeps them crisp
        from PIL import ImageFilter
        a_ = im.getchannel('A'); im = im.convert('RGB').filter(ImageFilter.UnsharpMask(radius=1.1, percent=70, threshold=1)).convert('RGBA'); im.putalpha(a_)
        views.append((im, CW_ // 2 - x0, CH_ // 2 - y0))
# Roku clips a rotated window to the screen-aligned box around it, so each view needs a transparent gap around it
# wide enough for that box at the maximum tilt (as in Roku Reef's fish sheets)
import math
mw = max(v[0].size[0] for v in views); mh = max(v[0].size[1] for v in views); C, S = math.cos(TILT), math.sin(TILT)
G = int(math.ceil(max((mw * C + mh * S - mw) / 2, (mw * S + mh * C - mh) / 2))) + 3
SW, SH = 1920, 1080; sheets = []; cells = []; X = Y = rowH = 0; cur = None
def new_sheet():
    global cur, X, Y, rowH
    cur = Image.new('RGBA', (SW, SH), (0, 0, 0, 0)); sheets.append(cur); X = Y = G; rowH = 0
new_sheet()
# shelf packing, tallest views first (rows of similar height waste less), cells keep their view order
order = sorted(range(len(views)), key=lambda i: -views[i][0].size[1])
cells = [None] * len(views)
for vi in order:
    im, ax, ay = views[vi]
    w, h = im.size
    # 6 px apart: the TV scales the fish up, and filtering would otherwise pull in a neighbouring view's edge
    if X + w + G > SW: X = G; Y += rowH + 2 * G; rowH = 0
    if Y + h + G > SH: new_sheet()
    cur.paste(im, (X, Y)); cells[vi] = [len(sheets) - 1, X, Y, w, h, ax, ay]; X += w + 2 * G; rowH = max(rowH, h)
for f in os.listdir(IMG):
    if f.startswith('fish_') and f != 'fish_shadow.png': os.remove(os.path.join(IMG, f))
sheet_meta = []
for i, sh in enumerate(sheets):
    bb = sh.getbbox(); hh = min(SH, (bb[3] if bb else 4) + G); sh = sh.crop((0, 0, SW, hh))
    name = f'fish_{i}.png'; sh.save(os.path.join(IMG, name), optimize=True); sheet_meta.append(dict(uri=name, w=SW, h=hh))
meta_p = os.path.join(IMG, 'meta.json'); meta = json.load(open(meta_p))
# scale: the fish should be ~1/4.5 of the screen wide when nearest (the TV draws it at zk * scale, zk up to 1)
side_w = CW * .78
# hw: each heading's view width (frame 0): the TV stretches the two views it blends to the in-between width
hw = [cells[h * NF][3] for h in range(NH)]
# pxu: pixels per world unit in the renders (orthographic: the fish model is 3.4 units long, framed 1.28x that)
# tk: how much bigger a turn view is drawn than a swim view (it was rendered at lower resolution)
# Blender fits the orthographic frame (3.4 * 1.28 units) to the LONGER side of the render: so pixels per unit is
# max(w, h) / 4.352, and the turn views (taller than wide) are drawn tk = that ratio larger (it was taken from the
# widths, which drew them ~5% too big: the fish jumped in size going into and out of a turn)
pxu = max(CW, CH) / (3.4 * 1.28); pxuT = max(TW, TH) / (3.4 * 1.28)
nS = NH * NF; thw = [cells[nS + i][3] for i in range(2 * len(POSES) * NT)]          # each turn view's width (stretch between angles)
# the turn timeline (fractions of the turn): the TV app and clownfish/tools/turn_sim.py both read it from here
turn = dict(cin=.12, cma=.28, cmb=.4, msa=.4, msb=.52, sa=.66, sb=.84, rin=.16, rout=.24, rotEnd=.78)
pxuH = max(HW, HH) / (3.4 * 1.28)
meta['fish'] = dict(sheets=sheet_meta, cells=cells, nH=NH, nF=NF, nT=NT, nHF=NHF, nEntry=len(ENTRY), nExit=len(EXIT), hk=round(pxu / pxuH, 4), hoverBeat=3.0, poses=len(POSES), tk=round(pxu / pxuT, 4), thw=thw, turn=turn, beat=1.7, tilt=TILT, hw=hw, pxu=round(pxu, 3), scale=round(1920 / 4.5 / side_w, 3))
json.dump(meta, open(meta_p, 'w'), separators=(',', ':'))
tex = sum(s['w'] * s['h'] * 4 for s in sheet_meta) / 1048576
print(f'{len(views)} views in {len(sheets)} sheets, {tex:.1f} MB of textures; display scale {meta["fish"]["scale"]}')

# bake_fish.py: render the 3D clownfish (clownfish/blender/fish_model.py) at every heading x swim frame and pack the
# views into sheets for the TV app, replacing the stand-in fish in clownfish/roku/images/meta.json.
#   python3 clownfish/tools/bake_fish.py [--headings 16] [--frames 12] [--cell 300x200] [--samples 48]
# Each view is cropped to its content; all views share the fish's centre as anchor (ax, ay), so the TV can cross-fade
# any two of them without the fish jumping. Sheets are at most 1920x1080 (the screen size: larger textures may be
# scaled down on some Rokus).
import os, sys, json, subprocess, shutil
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMG = os.path.join(ROOT, 'roku', 'images'); TMP = '/tmp/clownfish_bake'
BLENDER = '/Applications/Blender.app/Contents/MacOS/Blender'
def opt(name, default): return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default
NH, NF = int(opt('--headings', 24)), int(opt('--frames', 8)); CELL = opt('--cell', '300x200'); SAMPLES = opt('--samples', 48)
CW, CH = [int(v) for v in CELL.split('x')]
shutil.rmtree(TMP, ignore_errors=True); os.makedirs(TMP)
heads = ','.join(str(round(h * 360 / NH, 3)) for h in range(NH))
for f in range(NF):
    # one Blender run per swim frame renders all the headings for it
    subprocess.run([BLENDER, '-b', '-P', os.path.join(ROOT, 'blender', 'fish_model.py'), '--', '--out', f'{TMP}/f{f:02d}.png',
                    '--headings', heads, '--phase', str(f / NF), '--cell', CELL, '--samples', str(SAMPLES)],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(f'frame {f + 1}/{NF} rendered', flush=True)
# pack: cell order = heading * NF + frame (what ClownScene.brs expects)
views = []
for h in range(NH):
    for f in range(NF):
        im = Image.open(f'{TMP}/f{f:02d}_h{int(h * 360 / NH):03d}.png').convert('RGBA')
        bb = im.getchannel('A').point(lambda v: 255 if v > 3 else 0).getbbox() or (0, 0, 2, 2)
        x0, y0, x1, y1 = max(0, bb[0] - 2), max(0, bb[1] - 2), min(CW, bb[2] + 2), min(CH, bb[3] + 2)
        views.append((im.crop((x0, y0, x1, y1)), CW // 2 - x0, CH // 2 - y0))
SW, SH = 1920, 1080; sheets = []; cells = []; X = Y = rowH = 0; cur = None
def new_sheet():
    global cur, X, Y, rowH
    cur = Image.new('RGBA', (SW, SH), (0, 0, 0, 0)); sheets.append(cur); X = Y = rowH = 0
new_sheet()
for im, ax, ay in views:
    w, h = im.size
    # 6 px apart: the TV scales the fish up, and filtering would otherwise pull in a neighbouring view's edge
    if X + w + 6 > SW: X = 0; Y += rowH + 6; rowH = 0
    if Y + h > SH: new_sheet()
    cur.paste(im, (X, Y)); cells.append([len(sheets) - 1, X, Y, w, h, ax, ay]); X += w + 6; rowH = max(rowH, h)
for f in os.listdir(IMG):
    if f.startswith('fish_'): os.remove(os.path.join(IMG, f))
sheet_meta = []
for i, sh in enumerate(sheets):
    bb = sh.getbbox(); hh = bb[3] if bb else 4; sh = sh.crop((0, 0, SW, hh))
    name = f'fish_{i}.png'; sh.save(os.path.join(IMG, name), optimize=True); sheet_meta.append(dict(uri=name, w=SW, h=hh))
meta_p = os.path.join(IMG, 'meta.json'); meta = json.load(open(meta_p))
# scale: the fish should be ~1/4.5 of the screen wide when nearest (the TV draws it at zk * scale, zk up to 1)
side_w = CW * .78
meta['fish'] = dict(sheets=sheet_meta, cells=cells, nH=NH, nF=NF, beat=2.6, scale=round(1920 / 4.5 / side_w, 3))
json.dump(meta, open(meta_p, 'w'), separators=(',', ':'))
tex = sum(s['w'] * s['h'] * 4 for s in sheet_meta) / 1048576
print(f'{len(views)} views in {len(sheets)} sheets, {tex:.1f} MB of textures; display scale {meta["fish"]["scale"]}')

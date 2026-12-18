# make_test_assets.py: stand-in images for the clownfish TV app at the planned sizes and counts, for measuring frame
# rate and texture memory on the TV before the real Blender renders exist. Writes clownfish/roku/images/ (+ meta.json).
#   python3 clownfish/tools/make_test_assets.py [--no-bench]
# The real bake will write the same meta.json layout, so the app doesn't change when the stand-ins are replaced.
import os, sys, json, math, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'roku', 'images')
os.makedirs(OUT, exist_ok=True)
for f in os.listdir(OUT): os.remove(os.path.join(OUT, f))
rnd = random.Random(1)
W, H = 1920, 1080

# ---------------------------------------------------------------- backdrop (opaque)
bg = Image.new('RGB', (W, H), (3, 16, 9)); d = ImageDraw.Draw(bg)
for _ in range(900):
    r = rnd.uniform(18, 34); x = rnd.uniform(-20, W + 20); y = rnd.uniform(-20, H + 20); g = rnd.randint(40, 80)
    d.ellipse((x - r, y - r, x + r, y + r), fill=(10, g, 30))
bg = bg.filter(ImageFilter.GaussianBlur(4)); bg.save(os.path.join(OUT, 'bg.jpg'), quality=88)

# ---------------------------------------------------------------- tentacle sprites
def bulb(dr, cx, cy, r, col):
    for k in range(12, 0, -1):   # a rough shaded ball (only size and alpha matter for the test)
        t = k / 12; rr_ = r * t
        c = tuple(int(v * (1.25 - .45 * t)) for v in col)
        dr.ellipse((cx - rr_, cy - rr_ * 1.05, cx + rr_, cy + rr_ * 1.05), fill=c + (255,))

def tentacle_sprite(name, r, n):
    w = int(2.4 * r * (1 if n == 1 else 1.6)); h = int(3.6 * r)
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0)); dr = ImageDraw.Draw(im)
    col = (40 + rnd.randint(0, 30), 150 + rnd.randint(0, 50), 60 + rnd.randint(0, 30))
    pts = [(w / 2, h - r * 1.4)] if n == 1 else [(w / 2 + (i - (n - 1) / 2) * r * 1.1, h - r * 1.4 - rnd.uniform(0, r * .5)) for i in range(n)]
    for (bx, by) in pts:
        dr.rectangle((bx - r * .35, by, bx + r * .35, h - r * .2), fill=(20, 70, 30, 255))
    for (bx, by) in pts:
        bulb(dr, bx, by - r * .6, r, col)
    im = im.filter(ImageFilter.GaussianBlur(.6))
    im.save(os.path.join(OUT, name), optimize=True)
    return w, h

# back -> front: bulb radius, bulbs per sprite (deeper layers in small clumps: fewer, larger sprites), coverage
LAYERS = [dict(r=40, n=3, cover=1.0), dict(r=52, n=2, cover=1.0), dict(r=66, n=1, cover=.7), dict(r=82, n=1, cover=.4)]
layers = []
for li, L in enumerate(LAYERS):
    r, n = L['r'], L['n']
    vars_ = []
    for v in range(12):
        name = f'ten_{li}_{v}.png'; w, h = tentacle_sprite(name, r, n); vars_.append((name, w, h))
    dx = 1.75 * r * (1 if n == 1 else 1.5 * (n / 2)); dy = 1.45 * r * (1.4 if n > 1 else 1)
    items = []
    row = 0; y = -r * .5
    while y < H + r * 3:
        x = -r + (row % 2) * dx / 2
        while x < W + r * 2:
            if rnd.random() <= L['cover']:
                name, w, h = rnd.choice(vars_)
                items.append(dict(uri=name, w=w, h=h, x=round(x + rnd.uniform(-.3, .3) * dx), y=round(y + rnd.uniform(-.3, .3) * dy + h * .45),
                                  px=w // 2, py=h - int(r * .2), a0=round(rnd.uniform(-.25, .25), 3), amp=round(rnd.uniform(.04, .08), 3), ph=round(rnd.uniform(0, 6.28), 2)))
            x += dx
        y += dy; row += 1
    items.sort(key=lambda it: it['y'])
    layers.append(dict(items=items))
    print(f'layer {li}: r {r}, {len(items)} sprites, {len(vars_)} images')

# ---------------------------------------------------------------- fish: nH headings x nF swim frames, packed in sheets
nH, nF = 16, 12
def fish_cell(hi, fi):
    th = hi / nH * math.tau            # 0 right, pi/2 toward the camera, pi left, 3pi/2 away
    side = abs(math.cos(th)); w = int(280 * side + 120 * (1 - side)) + 16; h = 190
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0)); dr = ImageDraw.Draw(im)
    bw = (w - 16) * .5; cx, cy = w / 2, h / 2
    tail = math.sin(fi / nF * math.tau) * 14 * side
    dr.ellipse((cx - bw, cy - 58, cx + bw, cy + 58), fill=(240, 110, 20, 255))
    for k in (-.55, 0, .55):
        x = cx + k * bw * math.cos(th) ; dr.rectangle((x - 8 * side - 3, cy - 52, x + 8 * side + 3, cy + 52), fill=(250, 250, 250, 255))
    tx = cx - math.copysign(bw, math.cos(th) or 1) * side
    dr.polygon([(tx, cy), (tx - 40 * math.copysign(1, math.cos(th) or 1) * side, cy - 40 + tail), (tx - 40 * math.copysign(1, math.cos(th) or 1) * side, cy + 40 + tail)], fill=(230, 100, 15, 255))
    dr.text((cx - 12, cy - 8), f'{hi}', fill=(0, 0, 0, 255))
    return im
cells_img = [fish_cell(hi, fi) for hi in range(nH) for fi in range(nF)]
SW, SH = 1920, 1080; sheets = []; cells = []; cur = None; X = Y = rowH = 0
def new_sheet():
    global cur, X, Y, rowH
    cur = Image.new('RGBA', (SW, SH), (0, 0, 0, 0)); sheets.append(cur); X = Y = rowH = 0
new_sheet()
for im in cells_img:
    w, h = im.size
    if X + w + 2 > SW: X = 0; Y += rowH + 2; rowH = 0
    if Y + h > SH: new_sheet()
    cur.paste(im, (X, Y)); cells.append([len(sheets) - 1, X, Y, w, h, w // 2, h // 2]); X += w + 2; rowH = max(rowH, h)
sheet_meta = []
for i, sh in enumerate(sheets):
    bb = sh.getbbox(); hh = bb[3] if bb else 4; sh = sh.crop((0, 0, SW, hh))
    name = f'fish_{i}.png'; sh.save(os.path.join(OUT, name), optimize=True); sheet_meta.append(dict(uri=name, w=SW, h=hh))
    print(f'fish sheet {i}: {SW}x{hh} = {SW * hh * 4 / 1048576:.1f} MB')

# icons for the --app build
for n, (w, h) in (('icon_fhd.png', (540, 405)), ('icon_hd.png', (290, 218))):
    Image.new('RGB', (w, h), (10, 70, 40)).save(os.path.join(OUT, n))

meta = dict(bg='bg.jpg', layers=layers, nFish=4, bench='--no-bench' not in sys.argv,
            fish=dict(sheets=sheet_meta, cells=cells, nH=nH, nF=nF, beat=2.6, scale=1.5))
json.dump(meta, open(os.path.join(OUT, 'meta.json'), 'w'), separators=(',', ':'))
tot = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
tex = W * H * 4 + sum(s['w'] * s['h'] * 4 for s in sheet_meta) + sum(Image.open(os.path.join(OUT, f)).size[0] * Image.open(os.path.join(OUT, f)).size[1] * 4 for f in os.listdir(OUT) if f.startswith('ten_'))
print(f'{len(os.listdir(OUT))} files, {tot / 1e6:.1f} MB on disk, ~{tex / 1048576:.0f} MB of textures, {sum(len(l["items"]) for l in layers)} tentacle sprites')

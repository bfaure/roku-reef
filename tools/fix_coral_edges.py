# fix_coral_edges.py: round off coral cut-outs whose photo was cropped through the coral (a straight, flat edge
# where the coral ran out of frame). The half of the silhouette on each cut side is trimmed to a soft superellipse
# fitted to the coral's bounding box, so a dome that was sliced flat on top gets its round top back.
# Each fixed PNG gets an "edges=fixed" text chunk, so running this again leaves it alone.
#   python3 tools/fix_coral_edges.py
import os
from PIL import Image, PngImagePlugin
DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'poc', 'assets', 'coral')
# asset: (cut sides, superellipse exponent, feather as a fraction of the radius)
FIX = {'porites_a': ('t', 2.6, .04), 'brain_a': ('t', 2.4, .03), 'brain_d': ('tl', 2.4, .03), 'sun_b': ('t', 2.6, .04),
       'brain_f': ('tl', 2.6, .03), 'fan_d': ('r', 2.2, .10), 'anem_a': ('tr', 2.6, .05), 'stag_b': ('lr', 3.0, .12)}

for name, (sides, p, fe) in FIX.items():
    path = os.path.join(DIR, name + '.png')
    im = Image.open(path)
    if im.info.get('edges') == 'fixed':
        print(name, 'already fixed'); continue
    im = im.convert('RGBA'); w, h = im.size
    a = im.getchannel('A'); x0, y0, x1, y1 = a.point(lambda v: 255 if v > 128 else 0).getbbox()
    cx, cy, rx, ry = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2
    px = a.load(); n = 0
    for y in range(h):
        v = (y - cy) / ry
        for x in range(w):
            if px[x, y] == 0: continue
            u = (x - cx) / rx
            if not (('t' in sides and v < 0) or ('l' in sides and u < 0) or ('r' in sides and u > 0)): continue
            s = abs(u) ** p + abs(v) ** p
            k = min(1.0, max(0.0, (1 - s) / fe))
            if k < 1: px[x, y] = int(px[x, y] * k); n += 1
    im.putalpha(a)
    info = PngImagePlugin.PngInfo(); info.add_text('edges', 'fixed')
    im.save(path, pnginfo=info, optimize=True)
    print(f'{name}: {sides} trimmed {n} px')

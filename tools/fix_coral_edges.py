# fix_coral_edges.py: round off coral (and creature) cut-outs whose photo was cropped through the coral (a straight, flat edge
# where the coral ran out of frame). The half of the silhouette on each cut side is trimmed to a soft superellipse
# fitted to the coral's bounding box, so a dome that was sliced flat on top gets its round top back.
# Each fixed PNG gets an "edges=fixed" text chunk, so running this again leaves it alone.
#   python3 tools/fix_coral_edges.py
import os
from PIL import Image, PngImagePlugin
DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'poc', 'assets')
# asset: (cut sides, superellipse exponent, feather as a fraction of the radius)
FIX = {'coral/porites_a': ('t', 2.6, .04), 'coral/brain_a': ('t', 2.4, .03), 'coral/brain_d': ('tl', 2.4, .03), 'coral/sun_b': ('t', 2.6, .04),
       'coral/brain_f': ('tl', 2.6, .03), 'coral/fan_d': ('r', 2.2, .10), 'coral/anem_a': ('tr', 2.6, .05), 'coral/stag_b': ('lr', 3.0, .12),
       'fx/hermit_a': ('l', 2.4, .05)}
# pixels to clear before rounding: the hermit crab photo has a pink sponge (or finger) poking in at the top left
ERASE = {'fx/hermit_a': lambda r, g, b, x, y: (x < 100 and y < 96) or (x < 140 and y < 108 and r - g > 12 and b > g - 6)}

for name, (sides, p, fe) in FIX.items():
    path = os.path.join(DIR, name + '.png')
    im = Image.open(path)
    if im.info.get('edges') == 'fixed':
        print(name, 'already fixed'); continue
    im = im.convert('RGBA'); w, h = im.size
    if name in ERASE:
        px0 = im.load(); er = ERASE[name]
        for y in range(h):
            for x in range(w):
                r, g, b, al = px0[x, y]
                if al and er(r, g, b, x, y): px0[x, y] = (r, g, b, 0)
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

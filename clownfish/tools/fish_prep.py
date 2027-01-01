# fish_prep.py: prepare the clownfish photo for the 3D model (clownfish/blender/fish_model.py).
#   python3 clownfish/tools/fish_prep.py
# From clownfish/poc/assets/clown_a.png (side view, facing right) it writes clownfish/blender/fish/:
#   body.png     the photo with the pectoral fin painted out (the fin becomes its own moving part): the orange under it
#                filled in from the surrounding orange, the hidden part of the middle white band continued with its
#                dark edge, and skin texture copied from clean areas so the patch has the same grain
#   pect.png     the pectoral fin alone (cropped), pect.json its crop box and hinge (where it joins the body)
#   thick.npy    half-thickness of the fish at every pixel, in pixels: an elliptical cross-section over the body
#                (width about 42% of the local depth, a clownfish's proportions), about 2 px for the fins, 0 at the edge
#   preview.png  body.png on green with the outlines, for checking
import os, json
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as ndi
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'poc', 'assets', 'clown_a.png'); OUT = os.path.join(ROOT, 'blender', 'fish')
os.makedirs(OUT, exist_ok=True)
im = Image.open(SRC).convert('RGBA'); W, H = im.size
A = np.asarray(im).astype(np.float32) / 255.0
rgb, alpha = A[..., :3].copy(), A[..., 3]

# outlines in photo pixels (checked against the photo by eye)
BODY = [(1197, 560), (1175, 470), (1140, 400), (1090, 330), (1030, 270), (980, 225), (900, 190), (820, 150), (770, 110), (700, 100),
        (640, 105), (560, 135), (470, 170), (380, 200), (300, 170), (255, 150), (240, 250), (250, 350), (300, 355), (360, 390), (430, 450),
        (500, 530), (560, 585), (640, 620), (720, 650), (820, 690), (930, 690), (1050, 670), (1150, 640), (1190, 600)]
PECT = [(838, 325), (805, 282), (745, 258), (682, 266), (632, 300), (606, 360), (600, 450), (612, 540), (650, 590), (720, 603), (792, 594),
        (838, 560), (850, 450), (846, 380)]
HINGE = [(845, 330), (845, 560)]          # the fin's base: it rotates about this line
BAND_EDGE = [(775, 250), (655, 600)]      # the middle band's right edge, hidden under the fin

def poly_mask(pts):
    m = Image.new('L', (W, H), 0); ImageDraw.Draw(m).polygon(pts, fill=255); return np.asarray(m) > 127
body = poly_mask(BODY) & (alpha > .5)

# ---------------------------------------------------------------- the dorsal fin where it crosses the middle white band
# in the photo this low stretch of fin is a murky blue-purple (the dark water seen through it) with a ragged cut-out
# edge, which read as a bite out of the fish's back in every side view: repainted as a white membrane with faint rays
# and the thin black margin the other fins have, its edge a smooth shallow dip
def saddle(alpha, rgb):
    X0, X1 = 641, 838
    xs_ = np.arange(W, dtype=np.float32); t_ = np.clip((xs_ - X0) / (X1 - X0), 0, 1)
    top = 78 + (64 - 78) * t_ + 50 * np.clip(np.sin(np.pi * t_), 0, 1) ** .8            # the new edge (y) at every x
    yy_, xx_ = np.mgrid[0:H, 0:W].astype(np.float32)
    dy = yy_ - top[None, :]
    # the region between the two orange fin lobes: bounded by their black edge lines
    l_ = np.interp(yy_, [60, 100, 140, 190, 230], [643, 651, 651, 645, 632]); r_ = np.interp(yy_, [50, 75, 110, 150, 200], [845, 832, 810, 788, 765])
    reg = np.clip((xx_ - l_) / 3, 0, 1) * np.clip((r_ - xx_) / 3, 0, 1) * np.clip((176 - yy_) / 22, 0, 1)
    ray = .5 + .5 * np.sin((xx_ + .35 * (yy_ - 100)) / 15 * 2 * np.pi)
    sh = np.clip((dy - 8) / 60, 0, 1)
    col = (np.array([.80, .82, .88]) * (1 - sh[..., None]) + np.array([.93, .94, .97]) * sh[..., None]) * (1 - .07 * (ray * (1 - sh))[..., None])
    wob = 9 + 1.5 * np.sin(xx_ / 7.0) + 1.0 * np.sin(xx_ / 3.1)
    mar = np.clip((wob - dy) / 2.5, 0, 1)[..., None]
    col = col * (1 - mar) + np.array([.05, .04, .05]) * mar
    a_new = np.clip(dy / 2.0, 0, 1)
    rgb = rgb * (1 - reg[..., None]) + col * reg[..., None]
    alpha = alpha * (1 - reg) + a_new * reg
    return alpha.astype(np.float32), rgb.astype(np.float32), (reg > .01) & (dy < 42)
alpha, rgb, membrane = saddle(alpha, rgb)
body &= ~membrane          # thin fin, not body: given body thickness, its black margin bulged into a blob
pect = poly_mask(PECT)
pect_d = ndi.binary_dilation(pect, iterations=9) & (alpha > .02)   # include the fin's black margin

# ---------------------------------------------------------------- the pectoral fin on its own
pa = np.clip(ndi.gaussian_filter(ndi.binary_dilation(pect, iterations=6).astype(np.float32), 1.5), 0, 1) * alpha
ys, xs = np.nonzero(pa > .01); x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
pimg = np.dstack([rgb, pa])[y0:y1, x0:x1]
Image.fromarray((pimg * 255).astype(np.uint8)).save(os.path.join(OUT, 'pect.png'))
json.dump({'box': [int(x0), int(y0), int(x1), int(y1)], 'hinge': HINGE, 'size': [W, H]}, open(os.path.join(OUT, 'pect.json'), 'w'))

# ---------------------------------------------------------------- paint the body in under it
lum = rgb @ np.array([.3, .59, .11], np.float32)
hole = pect_d.copy()
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
ring = ndi.binary_dilation(hole, iterations=45) & ~ndi.binary_dilation(hole, iterations=4) & body
def linfit(mask):
    """colour as a smooth (quadratic) function of position, fitted to the pixels in mask"""
    X = np.stack([np.ones(mask.sum()), xx[mask], yy[mask], xx[mask] ** 2, yy[mask] ** 2, xx[mask] * yy[mask]], 1) / np.array([1, W, H, W * W, H * H, W * H])
    coef, *_ = np.linalg.lstsq(X, rgb[mask], rcond=None)
    def ev(m):
        Xm = np.stack([np.ones(m.sum()), xx[m], yy[m], xx[m] ** 2, yy[m] ** 2, xx[m] * yy[m]], 1) / np.array([1, W, H, W * W, H * H, W * H])
        return np.clip(Xm @ coef, 0, 1)
    return ev
r_, g_, b_ = rgb[..., 0], rgb[..., 1], rgb[..., 2]
orange = ring & (r_ > .75) & (g_ > .3) & (g_ < .62) & (b_ < .2)
white = ring & (lum > .84) & (b_ > .75)
fill = rgb.copy()
# the hidden edge of the middle band: a soft curve that bulges forward (toward the head) at mid-height, as the
# middle band of A. ocellaris does, drawn at 4x and scaled down so it's antialiased
S4 = 4
(ax, ay), (bx, by) = BAND_EDGE; cx_, cy_ = 800, 430
curve = [((1 - t) ** 2 * ax + 2 * (1 - t) * t * cx_ + t * t * bx, (1 - t) ** 2 * ay + 2 * (1 - t) * t * cy_ + t * t * by) for t in np.linspace(0, 1, 40)]
def aa(draw_fn):
    m = Image.new('L', (W * S4, H * S4), 0); draw_fn(ImageDraw.Draw(m)); return np.asarray(m.resize((W, H), Image.LANCZOS)).astype(np.float32) / 255
band_a = aa(lambda d: d.polygon([(x * S4, y * S4) for x, y in curve] + [(300 * S4, 700 * S4), (300 * S4, 150 * S4)], fill=255))
line_a = aa(lambda d: d.line([(x * S4, y * S4) for x, y in curve], fill=255, width=int(2.6 * S4)))
line_a = ndi.gaussian_filter(line_a, .6)
col_o = np.zeros_like(rgb); col_w = np.zeros_like(rgb)
col_o[hole] = linfit(orange)(hole); col_w[hole] = linfit(white)(hole)
# fine grain: blurred random noise (no tiled copies, which showed as repeats)
rs = np.random.RandomState(3)
grain = ndi.gaussian_filter(rs.randn(H, W).astype(np.float32), .8) * .035
col_o += grain[..., None] * np.array([1, .7, .3], np.float32); col_w += grain[..., None] * .6
# the small pale scale-spots dotted over the orange flank (copied as high-pass detail from a clean orange patch, mirrored so it doesn't repeat visibly)
sx0, sy0, sx1, sy1 = 400, 210, 560, 400
patch = rgb[sy0:sy1, sx0:sx1]; hp = patch - ndi.gaussian_filter(patch, sigma=(5, 5, 0))
tile = np.concatenate([hp, hp[:, ::-1]], 1); tile = np.concatenate([tile, tile[::-1]], 0)
ph, pw = tile.shape[:2]; tiled = np.tile(tile, (H // ph + 2, W // pw + 2, 1))[:H, :W]
col_o += tiled * .8
ba = band_a[..., None]; la = line_a[..., None]
patched = col_o * (1 - ba) + col_w * ba
patched = patched * (1 - la * .85) + np.array([.2, .1, .06], np.float32) * la * .85
fill[hole] = np.clip(patched[hole], 0, 1)
# blend the patch edge into the photo over a few pixels
soft = ndi.gaussian_filter(hole.astype(np.float32), 2.0)[..., None]
fill = rgb * (1 - soft) + fill * soft
# the body is solid: the cut-out's soft, partly transparent pixels along the top of the back and the belly are fine
# seen side-on, but seen head-on you look along that strip and it showed as a see-through patch behind the head. Only
# the fins keep their soft, see-through edges (fin membranes are translucent at the edge)
solid = ndi.binary_dilation(poly_mask(BODY) & (alpha > .5), iterations=3) & poly_mask(BODY) & (alpha > .08) & ~membrane
alpha_out = np.where(solid, 1.0, alpha)
out = np.dstack([np.clip(fill, 0, 1), alpha_out])
Image.fromarray((out * 255).astype(np.uint8)).save(os.path.join(OUT, 'body.png'))

# ---------------------------------------------------------------- thickness
D = ndi.distance_transform_edt(body)
# local half-depth: the largest distance in each column (smoothed along the fish), so each vertical slice is an ellipse
hcol = ndi.grey_dilation(D.max(axis=0), size=31); hcol = ndi.gaussian_filter1d(np.maximum(hcol, 1), 12)
h = hcol[None, :]
t_body = .42 * np.sqrt(np.clip(D * (2 * h - D), 0, None))
edge = ndi.distance_transform_edt(alpha > .5)                     # distance to the silhouette edge
t_fin = 2.0 * np.clip(edge / 4, 0, 1)
t = np.where(body, np.maximum(t_body, t_fin), t_fin).astype(np.float32)
t[alpha < .02] = 0
np.save(os.path.join(OUT, 'thick.npy'), t)
print('max half-thickness', t.max(), 'px; body depth max', 2 * hcol.max(), 'px')

# ---------------------------------------------------------------- preview
pv = Image.new('RGBA', (W, H), (40, 80, 60, 255)); pv.alpha_composite(Image.open(os.path.join(OUT, 'body.png')))
d = ImageDraw.Draw(pv); d.line(BODY + [BODY[0]], fill=(0, 255, 255, 160), width=2); d.line(PECT + [PECT[0]], fill=(255, 0, 255, 160), width=2)
pv.convert('RGB').save(os.path.join(OUT, 'preview.jpg'), quality=88)
print('wrote', OUT)

# fish_model.py: a 3D clownfish built from the photo (clownfish/tools/fish_prep.py output), rendered from any heading.
#   /Applications/Blender.app/Contents/MacOS/Blender -b -P clownfish/blender/fish_model.py -- [options]
# options: --out PATH.png  --headings 0,45,90,...  (degrees: 0 facing right, 90 facing the camera, 180 left, 270 away)
#          --phase 0..1 (swim cycle)  --amp .07 (tail-beat amplitude, fraction of length)  --pect 1 (pectoral rowing)
#          --cell 480x320 (size of each rendered view)  --samples 64  --sheet (all headings in one image, labelled)
# The model: the side photo becomes a two-sided surface, pushed out to the fish's real thickness (elliptical over the
# body, ~2 px for the fins), with the photo's own detail on both flanks (mirrored on the far side, as the pattern is
# symmetric). The pectoral fins are separate, hinged plates (the body under them was painted in by fish_prep.py).
# Swimming: a wave travelling back along the body, growing toward the tail; the pectorals row alternately.
import bpy, bmesh, math, sys, os, json
import numpy as np
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
def arg(name, default, cast=str):
    return cast(argv[argv.index(name) + 1]) if name in argv else default
HERE = os.path.dirname(os.path.abspath(__file__)); FD = os.path.join(HERE, 'fish')
OUT = arg('--out', '/tmp/fish.png'); HEAD = [float(v) for v in arg('--headings', '0,45,90,135,180,225,270,315').split(',')]
PHASE = arg('--phase', 0.0, float); AMP = arg('--amp', .07, float); PECT = arg('--pect', 1.0, float)
BEND = arg('--bend', 0.0, float)    # (old) turn pose: the body curved into a C (+: into a turn to the fish's right)
# turn poses, as a fish actually turns: --pose C (wind-up: head and tail both swing to the inside, the body curls into
# a C, inside pectoral flared as a brake/pivot, outside one folded) or S (power stroke: the head still points in, the
# tail whips across to the outside); --dir +1 = turning to the fish's right (heading increasing), -1 = to its left
POSE = arg('--pose', ''); TDIR = arg('--dir', 1.0, float)
CURL = arg('--curl', 1.0, float)   # how far into the pose (in-between poses for going into / coming out of a turn)
CW, CH = [int(v) for v in arg('--cell', '480x320').split('x')]; SAMPLES = arg('--samples', 64, int)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
T = np.load(os.path.join(FD, 'thick.npy')); PH, PW = T.shape
LEN = 3.4; K = LEN / PW                       # model units per photo pixel (fish 3.4 long, as in the anemone scene)
NOSE_X = 1197.0

def to3(px, py, side_t):
    return Vector(((px - PW / 2) * K, side_t * K, -(py - PH / 2) * K))

# ---------------------------------------------------------------- body: two-sided surface from the thickness map
STEP = 4
img_body = bpy.data.images.load(os.path.join(FD, 'body.png'))
alpha = np.array(img_body.pixels[:], dtype=np.float32).reshape(PH, PW, 4)[::-1, :, 3]   # Blender stores bottom-up
gx = np.arange(0, PW, STEP); gy = np.arange(0, PH, STEP)
inside = np.zeros((len(gy), len(gx)), bool)
for j, y in enumerate(gy):
    for i, x in enumerate(gx):
        y0, y1, x0, x1 = max(0, y - STEP), min(PH, y + STEP + 1), max(0, x - STEP), min(PW, x + STEP + 1)
        inside[j, i] = alpha[y0:y1, x0:x1].max() > .01
bm = bmesh.new(); uvl = bm.loops.layers.uv.new('UVMap'); fin_l = bm.verts.layers.float.new('fin'); u_l = bm.verts.layers.float.new('u')
idx = {}
for side in (-1, 1):
    for j, y in enumerate(gy):
        for i, x in enumerate(gx):
            if not inside[j, i]: continue
            t = float(T[min(y, PH - 1), min(x, PW - 1)])
            v = bm.verts.new(to3(x, y, side * t)); v[fin_l] = 1.0 if t < 3 else 0.0; v[u_l] = (NOSE_X - x) / NOSE_X
            idx[(side, j, i)] = v
for side in (-1, 1):
    for j in range(len(gy) - 1):
        for i in range(len(gx) - 1):
            q = [(side, j, i), (side, j, i + 1), (side, j + 1, i + 1), (side, j + 1, i)]
            if not all(k in idx for k in q): continue
            vs = [idx[k] for k in q]
            if side > 0: vs = vs[::-1]
            f = bm.faces.new(vs)
            for loop in f.loops:
                p = loop.vert.co
                loop[uvl].uv = (p.x / K / PW + .5, p.z / K / PH + .5)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=K * .5)    # the two sides meet along the outline
me = bpy.data.meshes.new('fish'); bm.to_mesh(me); bm.free()
for p in me.polygons: p.use_smooth = True
body = bpy.data.objects.new('fish', me); scene.collection.objects.link(body)
REST = np.array([v.co[:] for v in me.vertices], dtype=np.float64)

def fish_material(img, name):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; N = nt.nodes; L = nt.links
    bs = N['Principled BSDF']; tex = N.new('ShaderNodeTexImage'); tex.image = img; tex.interpolation = 'Cubic'
    L.new(tex.outputs['Color'], bs.inputs['Base Color']); L.new(tex.outputs['Alpha'], bs.inputs['Alpha'])
    bs.inputs['Roughness'].default_value = .38
    bs.inputs['Coat Weight'].default_value = .35; bs.inputs['Coat Roughness'].default_value = .12
    bs.inputs['Subsurface Weight'].default_value = .25; bs.inputs['Subsurface Radius'].default_value = (1.0, .45, .2)
    bs.inputs['Subsurface Scale'].default_value = .05
    # fins: thin membranes that let light through
    at = N.new('ShaderNodeAttribute'); at.attribute_name = 'fin'
    tr = N.new('ShaderNodeBsdfTranslucent'); L.new(tex.outputs['Color'], tr.inputs['Color'])
    mix = N.new('ShaderNodeMixShader'); mk = N.new('ShaderNodeMath'); mk.operation = 'MULTIPLY'; mk.inputs[1].default_value = .45
    L.new(at.outputs['Fac'], mk.inputs[0]); L.new(mk.outputs[0], mix.inputs['Fac'])
    L.new(bs.outputs[0], mix.inputs[1]); L.new(tr.outputs[0], mix.inputs[2])
    # keep the photo's alpha (soft outline) on the mixed result
    tp = N.new('ShaderNodeBsdfTransparent'); mx2 = N.new('ShaderNodeMixShader')
    L.new(tex.outputs['Alpha'], mx2.inputs['Fac']); L.new(tp.outputs[0], mx2.inputs[1]); L.new(mix.outputs[0], mx2.inputs[2])
    L.new(mx2.outputs[0], N['Material Output'].inputs['Surface'])
    return m
body.data.materials.append(fish_material(img_body, 'fish_body'))

# ---------------------------------------------------------------- pectoral fins: hinged plates on both sides
pj = json.load(open(os.path.join(FD, 'pect.json'))); bx0, by0, bx1, by1 = pj['box']
img_p = bpy.data.images.load(os.path.join(FD, 'pect.png'))
pmat = fish_material(img_p, 'fish_pect')
(hx, hy0), (_, hy1) = pj['hinge']
fins = []
for side in (-1, 1):
    pm = bpy.data.meshes.new(f'pect{side}'); pb = bmesh.new(); puv = pb.loops.layers.uv.new('UVMap'); pfin = pb.verts.layers.float.new('fin')
    # local frame: origin at the hinge midpoint; the plate lies in the photo plane (x back along the fish, z up)
    hmid = (hy0 + hy1) / 2
    vs = []
    for (px, py) in ((bx0, by0), (bx1, by0), (bx1, by1), (bx0, by1)):
        v = pb.verts.new(Vector(((px - hx) * K, 0, -(py - hmid) * K))); v[pfin] = 1.0; vs.append(v)
    f = pb.faces.new(vs if side < 0 else vs[::-1])
    for loop, uv in zip(f.loops, ((0, 1), (1, 1), (1, 0), (0, 0)) if side < 0 else ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop[puv].uv = uv
    pb.to_mesh(pm); pb.free()
    ob = bpy.data.objects.new(f'pect{side}', pm); ob.data.materials.append(pmat); scene.collection.objects.link(ob)
    th = float(T[int(hmid), int(hx) - 6])
    ob.location = to3(hx, hmid, side * (th + 1.5)); ob.parent = body
    fins.append((ob, side, th))

STROKE = arg('--stroke', 9.0, float)   # hover: how far through the stroke, -1..1 (see pose)
def pose(phase):
    """swim pose: the body wave and the pectoral stroke at this point of the cycle (0..1)"""
    ph = phase * math.tau
    co = REST.copy()
    u = np.clip((NOSE_X - (co[:, 0] / K + PW / 2)) / NOSE_X, 0, 1.2)
    env = np.clip((u - .3) / .7, 0, 1) ** 1.5
    off = AMP * LEN * env * np.sin(ph - 4.6 * u)
    if abs(STROKE) <= 1:
        # slow swimming and hovering: the whole pose depends on one number, the stroke, so the same pictures serve the
        # stroke going out and coming back, and evenly spaced strokes give even steps of movement (evenly spaced moments
        # of a cycle gave big jumps mid-stroke). The tail lags by bending most at its end
        off = AMP * LEN * env * STROKE
    # turning: a C-bend about the middle of the body (head and tail both swing toward the inside of the turn, the
    # tail more), on top of the swim wave; the body length along the curve is kept roughly constant by pulling the
    # ends in a little
    if POSE:
        inside = -TDIR      # lateral (model Y) direction of the inside of the turn: a right turn curls toward -Y
        c = u - .38
        if POSE == 'C':
            # a C: everything ahead of the pivot (~38% back) swings in with the head, everything behind with the tail
            shape = (c * c) * np.where(c < 0, 1.6, 1.15)
            off = off * (1 - .7 * CURL) + CURL * inside * LEN * .62 * shape
        elif POSE == 'M':
            # mid-whip, between the C and the S: the front still curved in, the tail sweeping back across the
            # centre line (just past it, on its way out)
            front = np.where(c < 0, c * c * 1.6, 0) ; rear = np.clip(u - .45, 0, None) ** 1.7
            off = off * .25 + inside * LEN * (.55 * front + .25 * np.where(c > 0, c * c, 0) - .45 * rear)
        else:
            # an S: the front stays curved in, the rear (tail and peduncle) is flung out to the other side
            front = np.where(c < 0, c * c * 1.6, 0) ; rear = np.clip(u - .45, 0, None) ** 1.7
            off = off * (1 - .8 * CURL) + CURL * inside * LEN * (.45 * front - 1.15 * rear)
        co[:, 0] += np.sign(co[:, 0]) * -LEN * .045 * CURL * (c * c)
    elif BEND:
        c = u - .4
        off = off - BEND * LEN * (.55 * c * c * (1 + .8 * (c > 0)))
        co[:, 0] += np.sign(co[:, 0]) * -abs(BEND) * LEN * .05 * (c * c)
    co[:, 1] += off
    body.data.vertices.foreach_set('co', co.astype(np.float32).ravel()); body.data.update()
    for ob, side, th in fins:
        # rowing: the fin swings out from the body and back once per swim cycle, the two sides half a stroke apart
        # (two strokes per cycle looked like a hummingbird's wings)
        a = math.radians(28 + 18 * PECT * math.sin(ph - 4.6 + (0 if side < 0 else math.pi)))     # (- 4.6: in step with the tail, as in the hover pictures)
        if abs(STROKE) <= 1: a = math.radians(28 + 18 * PECT * STROKE * (1 if side < 0 else -1))
        if POSE:
            # turning: the fin on the inside of the turn flares out (brake and pivot), the outside one tucks in
            ins = (side == -TDIR)
            full = {'C': (68, 14), 'M': (56, 22), 'S': (45, 30)}[POSE][0 if ins else 1]
            a = (1 - CURL) * a + CURL * math.radians(full)
        ob.rotation_euler = (0, 0, -side * a)

# ---------------------------------------------------------------- camera & light (as in the anemone scene)
cam_d = bpy.data.cameras.new('cam'); cam = bpy.data.objects.new('cam', cam_d); scene.collection.objects.link(cam); scene.camera = cam
cam_d.type = 'ORTHO'; cam_d.ortho_scale = LEN * 1.28
EL = math.atan2(8.5 - 1.4, 5.5 + 3.0)     # the anemone camera looks down ~40 degrees
cam.location = Vector((0, -math.cos(EL), math.sin(EL))) * 20
cam.rotation_euler = (-cam.location).to_track_quat('-Z', 'Y').to_euler()
world = bpy.data.worlds.new('w'); scene.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (.004, .02, .014, 1)
def area(name, loc, size, energy, color):
    ld = bpy.data.lights.new(name, 'AREA'); ld.shape = 'DISK'; ld.size = size; ld.energy = energy; ld.color = color
    ob = bpy.data.objects.new(name, ld); scene.collection.objects.link(ob); ob.location = loc
    ob.rotation_euler = (-Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
area('sun', (2, 1, 12), 8, 5200, (.9, 1.0, .9))
area('back', (0, 14, 5), 8, 2400, (.8, 1.0, .75))
area('fill', (-3, -10, 4), 6, 1100, (.85, .97, .9))
# the green of the anemone bouncing up from below
area('bounce', (0, -2, -8), 12, 700, (.45, 1.0, .55))

scene.render.engine = 'CYCLES'
pr = bpy.context.preferences.addons['cycles'].preferences
try:
    pr.compute_device_type = 'METAL'; pr.get_devices()
    for d in pr.devices: d.use = True
    scene.cycles.device = 'GPU'
except Exception as e: print('GPU:', e)
scene.cycles.samples = SAMPLES; scene.cycles.use_denoising = True
scene.cycles.filter_width = 1.0   # sharper than the default 1.5 px pixel filter
scene.render.film_transparent = True
scene.render.resolution_x, scene.render.resolution_y = CW, CH; scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'AgX'; scene.view_settings.look = 'AgX - Punchy'
scene.view_settings.exposure = arg('--exposure', .3, float)   # a little bright: the TV darkens each fish to match the light where it is, and can't brighten
scene.render.image_settings.file_format = 'PNG'; scene.render.image_settings.color_mode = 'RGBA'

pose(PHASE)
outs = []
for hdeg in HEAD:
    body.rotation_euler = (0, 0, -math.radians(hdeg))
    p = OUT.replace('.png', f'_h{int(hdeg):03d}.png'); scene.render.filepath = p
    bpy.ops.render.render(write_still=True); outs.append(p)
if '--sheet' in argv:
    # contact sheet of the headings (for checking), via Blender's own image API
    cols = 4; rows = (len(outs) + cols - 1) // cols
    sheet = np.zeros((rows * CH, cols * CW, 4), np.float32); sheet[..., :3] = (.05, .2, .12); sheet[..., 3] = 1
    for n, p in enumerate(outs):
        im = bpy.data.images.load(p); a = np.array(im.pixels[:], np.float32).reshape(CH, CW, 4)
        r, c = n // cols, n % cols
        y0 = (rows - 1 - r) * CH
        sheet[y0:y0 + CH, c * CW:(c + 1) * CW, :3] = sheet[y0:y0 + CH, c * CW:(c + 1) * CW, :3] * (1 - a[..., 3:]) + a[..., :3] * a[..., 3:]
    out = bpy.data.images.new('sheet', cols * CW, rows * CH); out.pixels = sheet.ravel(); out.filepath_raw = OUT; out.file_format = 'PNG'; out.save()
print('wrote', outs)

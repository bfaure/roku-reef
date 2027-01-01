# anemone_scene.py: build a bubble-tip anemone (Entacmaea quadricolor) close-up in Blender and render it with Cycles.
#   /Applications/Blender.app/Contents/MacOS/Blender -b -P clownfish/blender/anemone_scene.py -- [options]
# options: --out PATH (png), --res 0.5 (fraction of 1920x1080), --samples 128, --seed 1, --frame N (sway phase),
#          --save PATH.blend (keep the scene for inspection)
# The tentacles are real geometry: a stem that swells into a bulb with a pigmented tip, each with a slight lean, on a
# gently domed oral disc. The material is translucent tissue (subsurface scattering) with a wet coat, fine lengthwise
# ribs and a colour that runs from olive-brown at the base to glowing yellow-green at the bulb. Lit from above and
# from behind (light through the bulbs gives the glowing rims), with a real lens blur.
import bpy, bmesh, math, random, sys, os, json
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
def arg(name, default, cast=str):
    return cast(argv[argv.index(name) + 1]) if name in argv else default
OUT = arg('--out', '/tmp/anemone.png'); RES = arg('--res', .5, float); SAMPLES = arg('--samples', 128, int)
SEED = arg('--seed', 1, int); FRAME = arg('--frame', 0, int); SAVE = arg('--save', '')
DIST = arg('--dist', 18.0, float)          # camera distance to the focus point (18: ~14 bulbs across the frame)
FISH = arg('--fish', '')                  # path to a clownfish cut-out: placed in the bed at true scale, for scale
FISH_L = arg('--fish-len', 3.4, float)    # its length in bulb-diameter units (real: ~3-5 bulbs; the classic photo ~2)
MODE = arg('--mode', 'beauty')          # beauty | index | backdrop | cutouts (the TV bake, see tools/bake_anemone.py)
BAKE = arg('--bake', '/tmp/anemone_bake')  # bake directory (selection.json in, renders out)
SPRITES = arg('--sprites', '')            # directory: render single tentacles on transparent film instead of the bed
NSPR = arg('--count', 24, int); SPR_RES = arg('--sprite-res', '360x560')
FSTOP = arg('--fstop', .3, float)        # lens blur: in scene units the lens is tiny, so a visible blur needs a small number
LINES = arg('--lines', .65, float)         # strength of the fine lengthwise lines (1: strong, the bulbs looked striped)
VARY = arg('--vary', 1.0, float)          # how much tentacles differ in shape and colour (0: all alike)
rnd = random.Random(SEED)

# ---------------------------------------------------------------- clean scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'

# ---------------------------------------------------------------- tentacle mesh
NU, NV = 40, 72  # around, along

def radius(s, rs, rb, L=2.5):
    """Tentacle radius along its length s (0 = base, 1 = tip): a slim stem that swells into the bubble, rounded at the
    tip, with a slight pinch just below the very tip (the 'bubble' is the swollen part, the tip a small knob)."""
    stem = rs * (1 - .12 * s)
    hl = min(.42, rb * 1.12 / L); c = 1 - hl   # bulb half-length (about its radius: a round bubble) and centre
    u = (s - c) / hl
    bulb = rb * math.sqrt(max(0.0, 1 - u * u)) if u < 1 else 0.0
    if s > c: bulb = rb * math.sqrt(max(0.0, 1 - u * u)) ** .85
    # smooth max of stem and bulb (no crease where they meet)
    k = rs * .6
    h = max(0.0, min(1.0, .5 + .5 * (bulb - stem) / k))
    r = stem * (1 - h) + bulb * h + k * h * (1 - h) * .5
    if s > .985: r = min(r, rs * .55 * math.sqrt(max(0.0, (1 - s) / .015)) + 1e-4)
    return r

def make_tentacle(name, L, rs, rb, lean, lean_dir, org=None):
    """Mesh along a gently curved spine (local +Z, leaning toward lean_dir), origin at the base. org (a random.Random)
    makes it organic: a slightly oval, lumpy cross-section, a soft S-bend in the stem, a bulb that is a little
    lopsided and sometimes squashed or drawn out at the tip, so no two tentacles are the same."""
    org = org or random.Random(0)
    lobes = [(k, org.uniform(-1, 1) * a, org.uniform(0, math.tau)) for k, a in ((2, .05), (3, .02), (4, .008))]
    lumps = [(org.uniform(2, 6), org.uniform(0, math.tau), org.uniform(.01, .03)) for _ in range(3)]
    sb, sp, sd = org.uniform(-.06, .06), org.uniform(0, math.tau), org.uniform(0, math.tau)   # S-bend
    squash = org.uniform(.88, 1.12 + .35 * VARY)            # bulb drawn out (>1) or squashed (<1) along its length
    tilt = org.uniform(-.04, .04)              # bulb leaning off the stem axis
    bm = bmesh.new()
    s_layer = bm.verts.layers.float.new('s')
    uv_layer = bm.loops.layers.uv.new('UVMap')
    lx, ly = math.cos(lean_dir) * lean, math.sin(lean_dir) * lean
    ox, oy = math.cos(sd), math.sin(sd)
    def spine(s):
        w = sb * L * math.sin(math.pi * s * 1.4 + sp) * s + tilt * L * max(0.0, s - .6) ** 2 * 6
        return Vector((lx * L * s * s + ox * w, ly * L * s * s + oy * w, L * s * (1 + (squash - 1) * max(0.0, s - .55))))
    def tangent(s, e=1e-3): return (spine(min(1.0, s + e)) - spine(max(0.0, s - e))).normalized()
    rings = []
    ref = Vector((1, 0, 0))
    for j in range(NV + 1):
        s = j / NV
        # more rings toward the bulb (where the shape changes)
        s = 1 - (1 - s) ** 1.35
        p, t = spine(s), tangent(s)
        n = (ref - t * ref.dot(t)).normalized(); b = t.cross(n); ref = n
        r = radius(s, rs, rb, L)
        ring = []
        for i in range(NU):
            a = i / NU * math.tau
            k = 1.0
            for kk, amp, ph in lobes: k += amp * math.sin(kk * a + ph) * (.4 + .6 * s)
            for fr, ph, amp in lumps: k += amp * math.sin(fr * s * math.tau + ph) * math.cos(a * 2 + ph)
            v = bm.verts.new(p + (n * math.cos(a) + b * math.sin(a)) * r * k)
            v[s_layer] = s
            ring.append(v)
        rings.append((ring, s))
    tip = bm.verts.new(spine(1.0) + tangent(1.0) * 1e-4); tip[s_layer] = 1.0
    for j in range(NV):
        (r0, s0), (r1, s1) = rings[j], rings[j + 1]
        for i in range(NU):
            i2 = (i + 1) % NU
            f = bm.faces.new((r0[i], r0[i2], r1[i2], r1[i]))
            for loop, (uu, vv) in zip(f.loops, ((i / NU, s0), ((i + 1) / NU, s0), ((i + 1) / NU, s1), (i / NU, s1))):
                loop[uv_layer].uv = (uu, vv)
    last = rings[-1][0]
    for i in range(NU):
        f = bm.faces.new((last[i], last[(i + 1) % NU], tip))
        for loop, (uu, vv) in zip(f.loops, ((i / NU, 1), ((i + 1) / NU, 1), ((i + .5) / NU, 1))):
            loop[uv_layer].uv = (uu, vv)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    for poly in me.polygons: poly.use_smooth = True
    return me

# ---------------------------------------------------------------- material
def tissue_material():
    m = bpy.data.materials.new('anemone'); m.use_nodes = True
    nt = m.node_tree; N = nt.nodes; Lk = nt.links; N.clear()
    out = N.new('ShaderNodeOutputMaterial'); bsdf = N.new('ShaderNodeBsdfPrincipled')
    Lk.new(bsdf.outputs[0], out.inputs['Surface'])
    attr = N.new('ShaderNodeAttribute'); attr.attribute_name = 's'
    # colour along the tentacle
    ramp = N.new('ShaderNodeValToRGB'); cr = ramp.color_ramp
    stops = [(0.0, (.008, .03, .014)), (.4, (.014, .08, .03)), (.6, (.025, .16, .06)), (.85, (.06, .3, .1)),
             (.985, (.05, .26, .09)), (.996, (.1, .05, .05)), (1.0, (.07, .02, .04))]
    cr.elements[0].position, cr.elements[0].color = stops[0][0], (*stops[0][1], 1)
    cr.elements[1].position, cr.elements[1].color = stops[-1][0], (*stops[-1][1], 1)
    for pos, col in stops[1:-1]:
        e = cr.elements.new(pos); e.color = (*col, 1)
    Lk.new(attr.outputs['Fac'], ramp.inputs['Fac'])
    # per-tentacle variation: some yellower, some deeper green
    info = N.new('ShaderNodeObjectInfo')
    hsv = N.new('ShaderNodeHueSaturation')
    mr = N.new('ShaderNodeMapRange'); mr.inputs['To Min'].default_value = .5 - .03 - .035 * VARY; mr.inputs['To Max'].default_value = .53
    Lk.new(info.outputs['Random'], mr.inputs['Value']); Lk.new(mr.outputs['Result'], hsv.inputs['Hue'])
    mv = N.new('ShaderNodeMapRange'); mv.inputs['To Min'].default_value = .8; mv.inputs['To Max'].default_value = 1.2
    Lk.new(info.outputs['Random'], mv.inputs['Value']); Lk.new(mv.outputs['Result'], hsv.inputs['Value'])
    Lk.new(ramp.outputs['Color'], hsv.inputs['Color'])
    # saturation varies independently of hue (a second random number from the first): some bulbs paler and olive-tan
    r2 = N.new('ShaderNodeMath'); r2.operation = 'MULTIPLY'; r2.inputs[1].default_value = 7.31; Lk.new(info.outputs['Random'], r2.inputs[0])
    r3 = N.new('ShaderNodeMath'); r3.operation = 'FRACT'; Lk.new(r2.outputs[0], r3.inputs[0])
    ms = N.new('ShaderNodeMapRange'); ms.inputs['To Min'].default_value = 1 - .22 * VARY; ms.inputs['To Max'].default_value = 1.12
    Lk.new(r3.outputs[0], ms.inputs['Value']); Lk.new(ms.outputs['Result'], hsv.inputs['Saturation'])
    # fine lengthwise ribs (bands around the circumference): a little darker in the grooves, and as bump
    uv = N.new('ShaderNodeTexCoord')
    sep = N.new('ShaderNodeSeparateXYZ'); Lk.new(uv.outputs['UV'], sep.inputs[0])
    mul = N.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 52 * math.tau
    wn = N.new('ShaderNodeTexNoise'); wn.inputs['Scale'].default_value = 6; wn.inputs['Detail'].default_value = 3
    Lk.new(uv.outputs['UV'], wn.inputs['Vector'])
    wo = N.new('ShaderNodeMath'); wo.operation = 'MULTIPLY_ADD'; wo.inputs[1].default_value = .035
    Lk.new(wn.outputs['Fac'], wo.inputs[0]); Lk.new(sep.outputs['X'], wo.inputs[2])
    Lk.new(wo.outputs[0], mul.inputs[0])
    sn = N.new('ShaderNodeMath'); sn.operation = 'SINE'; Lk.new(mul.outputs[0], sn.inputs[0])
    rib = N.new('ShaderNodeMapRange'); rib.inputs['From Min'].default_value = -1; rib.inputs['To Min'].default_value = 1 - .45 * LINES
    ribk = N.new('ShaderNodeMath'); ribk.operation = 'MULTIPLY'; Lk.new(sn.outputs[0], ribk.inputs[0])
    fade = N.new('ShaderNodeTexNoise'); fade.inputs['Scale'].default_value = 9; Lk.new(uv.outputs['UV'], fade.inputs['Vector'])
    fr = N.new('ShaderNodeMapRange'); fr.inputs['From Min'].default_value = .35; fr.inputs['From Max'].default_value = .65
    Lk.new(fade.outputs['Fac'], fr.inputs['Value'])
    snf = N.new('ShaderNodeMath'); snf.operation = 'MULTIPLY'; Lk.new(sn.outputs[0], snf.inputs[0]); Lk.new(fr.outputs['Result'], snf.inputs[1])
    Lk.new(snf.outputs[0], rib.inputs['Value'])
    mix = N.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs['Factor'].default_value = 1
    Lk.new(hsv.outputs['Color'], mix.inputs[6]); Lk.new(rib.outputs['Result'], mix.inputs[7])
    # pale internal lines (the mesenteries seen through the translucent wall), irregular in width and brightness
    wv = N.new('ShaderNodeTexWave'); wv.wave_type = 'BANDS'; wv.bands_direction = 'X'
    wv.inputs['Scale'].default_value = 61; wv.inputs['Distortion'].default_value = 4; wv.inputs['Detail'].default_value = 2
    Lk.new(uv.outputs['UV'], wv.inputs['Vector'])
    lr = N.new('ShaderNodeMapRange'); lr.inputs['From Min'].default_value = .8; lr.inputs['From Max'].default_value = 1.0; lr.inputs['To Max'].default_value = .28 * (.4 + .6 * LINES)
    Lk.new(wv.outputs['Fac'], lr.inputs['Value'])
    bulbmask = N.new('ShaderNodeMapRange'); bulbmask.inputs['From Min'].default_value = .5; bulbmask.inputs['From Max'].default_value = .8
    Lk.new(attr.outputs['Fac'], bulbmask.inputs['Value'])
    lm = N.new('ShaderNodeMath'); lm.operation = 'MULTIPLY'; Lk.new(lr.outputs['Result'], lm.inputs[0]); Lk.new(bulbmask.outputs['Result'], lm.inputs[1])
    pale = N.new('ShaderNodeMix'); pale.data_type = 'RGBA'; pale.blend_type = 'SCREEN'
    pale.inputs[7].default_value = (.35, .7, .3, 1)
    Lk.new(lm.outputs[0], pale.inputs['Factor']); Lk.new(mix.outputs[2], pale.inputs[6])
    # glowing rims: where the bulb wall is seen edge-on it is thin and lets the light through, so the outline glows a
    # brighter yellow-green and the middle stays a deeper green (the look of the classic photographs)
    lw = N.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = .45
    rp = N.new('ShaderNodeMath'); rp.operation = 'POWER'; rp.inputs[1].default_value = 1.6; Lk.new(lw.outputs['Facing'], rp.inputs[0])
    rk = N.new('ShaderNodeMath'); rk.operation = 'MULTIPLY'; rk.inputs[1].default_value = 1.0; Lk.new(rp.outputs[0], rk.inputs[0])
    rk2 = N.new('ShaderNodeMath'); rk2.operation = 'MULTIPLY'; Lk.new(rk.outputs[0], rk2.inputs[0]); Lk.new(bulbmask.outputs['Result'], rk2.inputs[1])
    glow = N.new('ShaderNodeMix'); glow.data_type = 'RGBA'; glow.blend_type = 'MIX'; glow.inputs[7].default_value = (.3, .72, .22, 1)
    Lk.new(rk2.outputs[0], glow.inputs['Factor']); Lk.new(pale.outputs[2], glow.inputs[6])
    # the tip, as in real bubble-tips: a pale ring, then a soft pink-magenta end
    tr_ = N.new('ShaderNodeValToRGB'); te = tr_.color_ramp; te.elements[0].position = .945; te.elements[0].color = (0, 0, 0, 1)
    te.elements[1].position = .982; te.elements[1].color = (.3, .3, .3, 1)
    Lk.new(attr.outputs['Fac'], tr_.inputs['Fac'])
    ring = N.new('ShaderNodeMix'); ring.data_type = 'RGBA'; ring.inputs[7].default_value = (.42, .66, .34, 1)
    Lk.new(tr_.outputs['Color'], ring.inputs['Factor']); Lk.new(glow.outputs[2], ring.inputs[6])
    tp_ = N.new('ShaderNodeMapRange'); tp_.interpolation_type = 'SMOOTHSTEP'; tp_.inputs['From Min'].default_value = .981; tp_.inputs['From Max'].default_value = .997; tp_.inputs['To Max'].default_value = .85
    Lk.new(attr.outputs['Fac'], tp_.inputs['Value'])
    tipc = N.new('ShaderNodeMix'); tipc.data_type = 'RGBA'; tipc.inputs[7].default_value = (.42, .05, .17, 1)
    Lk.new(tp_.outputs['Result'], tipc.inputs['Factor']); Lk.new(ring.outputs[2], tipc.inputs[6])
    glow = tipc
    Lk.new(glow.outputs[2], bsdf.inputs['Base Color'])
    # a little of that glow as light of its own (light scattered out of the thin rim)
    em = N.new('ShaderNodeMath'); em.operation = 'MULTIPLY'; em.inputs[1].default_value = .3; Lk.new(rk2.outputs[0], em.inputs[0])
    Lk.new(glow.outputs[2], bsdf.inputs['Emission Color']); Lk.new(em.outputs[0], bsdf.inputs['Emission Strength'])
    bump = N.new('ShaderNodeBump'); bump.inputs['Strength'].default_value = .16; bump.inputs['Distance'].default_value = .004
    noise = N.new('ShaderNodeTexNoise'); noise.inputs['Scale'].default_value = 38; noise.inputs['Detail'].default_value = 6
    hsum = N.new('ShaderNodeMath'); hsum.operation = 'MULTIPLY_ADD'; hsum.inputs[1].default_value = .6
    Lk.new(noise.outputs['Fac'], hsum.inputs[0]); Lk.new(sn.outputs[0], hsum.inputs[2])
    Lk.new(hsum.outputs[0], bump.inputs['Height']); Lk.new(bump.outputs['Normal'], bsdf.inputs['Normal'])
    # translucent tissue + a wet coat
    bsdf.inputs['Subsurface Weight'].default_value = 1.0
    bsdf.inputs['Subsurface Radius'].default_value = (.5, 1.0, .22)
    bsdf.inputs['Subsurface Scale'].default_value = .65
    bsdf.inputs['Roughness'].default_value = .45
    bsdf.inputs['IOR'].default_value = 1.38
    bsdf.inputs['Specular IOR Level'].default_value = .2
    bsdf.inputs['Coat Weight'].default_value = .3
    bsdf.inputs['Coat Roughness'].default_value = .16
    return m

mat = tissue_material()

# ---------------------------------------------------------------- the anemone bed
# Units: metres-like, tentacles ~2.5 long, bulbs ~1 across. Bases on a domed disc; tentacles lean outward from the
# centre and a little toward the camera (which is at -Y).
col = bpy.data.collections.new('tentacles'); scene.collection.children.link(col)
if not SPRITES:
    variants = []
    for k in range(18):
        L = rnd.uniform(1.5, 2.9); rs = rnd.uniform(.15, .2); rb = rnd.uniform(.44 - .12 * VARY, .58)
        variants.append((L, rs, rb))
    meshes = {}
    placed = []
    cx, cy = 0.0, 4.0
    attempts = 0
    while len(placed) < 3400 and attempts < 160000:
        attempts += 1
        x = rnd.uniform(-22, 22); y = rnd.uniform(-7, 18)
        d = math.hypot((x - cx) / 1.7, y - cy)
        if d > 14: continue
        if any((x - px) ** 2 + (y - py) ** 2 < .74 ** 2 for px, py, _ in placed): continue
        z = 1.6 * math.cos(min(d / 14, 1) * math.pi / 2) ** 1.5  # domed oral disc
        placed.append((x, y, z))
    for idx, (x, y, z) in enumerate(placed):
        vi = rnd.randrange(len(variants)); L, rs, rb = variants[vi]
        out_dir = math.atan2(y - cy, x - cx)
        lean = rnd.uniform(.08, .32); ld = out_dir + rnd.uniform(-.8, .8)
        key = (vi, round(lean, 2), round(ld % math.tau, 1))
        me = make_tentacle(f't{idx}', L * rnd.uniform(.85, 1.15), rs, rb * rnd.uniform(.92, 1.08), lean, ld, random.Random(rnd.random()))
        me.materials.append(mat)
        ob = bpy.data.objects.new(f't{idx}', me); col.objects.link(ob); ob.pass_index = idx + 1
        ob.location = (x, y, z)
        ob.rotation_euler = (rnd.uniform(-.06, .06) - .1, rnd.uniform(-.06, .06), rnd.uniform(0, math.tau))

    # no two tentacles through one another: bulbs that intersect have no front one (each is partly in front), so once they
    # sway separately their depth looks swapped. Bulbs as upright ellipsoids, plus each stem where it passes another bulb;
    # overlapping pairs slide apart a little at a time
    import numpy as np
    bpy.context.view_layer.update()
    C_, R_, Hh, Bz = [], [], [], []
    for ob in col.objects:
        n_ = len(ob.data.vertices); co = np.empty(n_ * 3, np.float32); ob.data.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
        sv = np.empty(n_, np.float32); ob.data.attributes['s'].data.foreach_get('value', sv)
        M_ = np.array(ob.matrix_world); w_ = co @ M_[:3, :3].T + M_[:3, 3]; b_ = w_[sv > .62]
        lo, hi = b_.min(0), b_.max(0); C_.append((lo + hi) / 2); R_.append((hi - lo)[:2].mean() / 2); Hh.append((hi - lo)[2] / 2); Bz.append(M_[:3, 3])
    C_, R_, Hh, Bz = map(np.array, (C_, R_, Hh, Bz)); C0 = C_.copy(); sh_ = np.zeros((len(C_), 2))
    D2 = ((C_[:, None, :2] - C_[None, :, :2]) ** 2).sum(-1); I_, J_ = np.nonzero(np.triu(D2 < 3.0 ** 2, 1))
    for it_ in range(400):
        P = C_[:, :2] + sh_; v_ = P[J_] - P[I_]; dz = (C_[J_, 2] - C_[I_, 2]) / (Hh[I_] + Hh[J_]); h_ = np.hypot(v_[:, 0], v_[:, 1]) + 1e-6
        need = (R_[I_] + R_[J_]) * np.sqrt(np.clip(1 - dz ** 2, 0, 1)) * 1.0
        ov = np.clip(need - h_, 0, None); push = np.zeros_like(sh_); u_ = v_ / h_[:, None] * (ov * .3)[:, None]
        np.add.at(push, I_, -u_); np.add.at(push, J_, u_); left = int((ov > .03).sum())
        for a_, b_ in ((I_, J_), (J_, I_)):           # a's stem past b's bulb
            t_ = (C_[b_, 2] - Bz[a_, 2]) / np.maximum(C_[a_, 2] - Bz[a_, 2], .1); ok = (C_[a_, 2] - C_[b_, 2] > .3 * (Hh[a_] + Hh[b_])) & (t_ > 0)
            q_ = Bz[a_, :2] + (C_[a_, :2] - Bz[a_, :2]) * np.clip(t_, 0, 1)[:, None] + sh_[a_]; w_ = P[b_] - q_; k_ = np.hypot(w_[:, 0], w_[:, 1]) + 1e-6
            os_ = np.where(ok, np.clip(R_[b_] + .19 - k_, 0, None), 0); u_ = w_ / k_[:, None] * (os_ * .3)[:, None]
            np.add.at(push, b_, u_); np.add.at(push, a_, -u_); left += int((os_ > .03).sum())
        sh_ += np.clip(push, -.08, .08)
        if left == 0: break
    for ob, s_ in zip(col.objects, sh_): ob.location.x += float(s_[0]); ob.location.y += float(s_[1])
    bpy.context.view_layer.update()
    print('separated tentacles:', it_ + 1, 'rounds,', left, 'overlaps left, moved on average', round(float(np.hypot(*sh_.T).mean()), 3))

    # the oral disc / column under the tentacles (only glimpsed in the deep gaps)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=(cx, cy, -1.2), segments=64, ring_count=32)
    disc = bpy.context.active_object; disc.scale = (26, 15.5, 2.8)
    dm = bpy.data.materials.new('disc'); dm.use_nodes = True
    db = dm.node_tree.nodes['Principled BSDF']; db.inputs['Base Color'].default_value = (.004, .01, .003, 1); db.inputs['Roughness'].default_value = .6
    disc.data.materials.append(dm)

# ---------------------------------------------------------------- scale reference: a clownfish photo in the bed
if FISH:
    img = bpy.data.images.load(os.path.abspath(FISH))
    fm = bpy.data.materials.new('fish'); fm.use_nodes = True; fn = fm.node_tree.nodes; fl = fm.node_tree.links
    fb = fn['Principled BSDF']; tex = fn.new('ShaderNodeTexImage'); tex.image = img
    fl.new(tex.outputs['Color'], fb.inputs['Base Color']); fl.new(tex.outputs['Alpha'], fb.inputs['Alpha'])
    fb.inputs['Roughness'].default_value = .5
    bpy.ops.mesh.primitive_plane_add(size=1, location=(-1.2, 2.2, 3.1))
    fish = bpy.context.active_object; fish.data.materials.append(fm)
    L = FISH_L * 1.06; fish.scale = (L, L * img.size[1] / img.size[0], 1)
    fish.rotation_euler = (math.radians(90) - math.radians(22), 0, 0)   # facing the camera's side, tilted to its view

# ---------------------------------------------------------------- camera, light, world
cam_data = bpy.data.cameras.new('cam'); cam = bpy.data.objects.new('cam', cam_data); scene.collection.objects.link(cam)
scene.camera = cam
target = Vector((0, 3.0, 1.8))
_dir = Vector((0, -5.5 - 3.0, 8.5 - 1.4)).normalized()
cam.location = target + _dir * DIST
cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
cam_data.lens = 50
cam_data.dof.use_dof = True
cam_data.dof.focus_distance = (target - cam.location).length - 1.0
cam_data.dof.aperture_fstop = FSTOP

world = bpy.data.worlds.new('water'); scene.world = world; world.use_nodes = True
bg = world.node_tree.nodes['Background']; bg.inputs['Color'].default_value = (.001, .006, .004, 1); bg.inputs['Strength'].default_value = 1.0

def area(name, loc, rot, size, energy, color):
    ld = bpy.data.lights.new(name, 'AREA'); ld.shape = 'DISK'; ld.size = size; ld.energy = energy; ld.color = color
    ob = bpy.data.objects.new(name, ld); scene.collection.objects.link(ob); ob.location = loc; ob.rotation_euler = rot
    return ob
# sunlight from above through the water (soft, slightly cyan), a back light behind the bed (light through the bulbs),
# and a weak fill from the camera side
area('sun', (4, 2, 20), (0, 0, 0), 16, 2400, (.85, 1.0, .88))
area('back', (0, 26, 8), (math.radians(-72), 0, 0), 16, 22000, (.8, 1.0, .75))
area('fill', (-4, -10, 6), (math.radians(60), 0, math.radians(-20)), 8, 220, (.7, .9, 1.0))

# ---------------------------------------------------------------- render
scene.render.engine = 'CYCLES'
prefs = bpy.context.preferences.addons['cycles'].preferences
try:
    prefs.compute_device_type = 'METAL'; prefs.get_devices()
    for d in prefs.devices: d.use = True
    scene.cycles.device = 'GPU'
except Exception as e:
    print('GPU setup failed, using CPU:', e)
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 8; scene.cycles.transmission_bounces = 8
scene.render.resolution_x = 1920; scene.render.resolution_y = 1080; scene.render.resolution_percentage = int(RES * 100)
scene.view_settings.view_transform = 'AgX'; scene.view_settings.look = 'AgX - Punchy'
scene.render.image_settings.file_format = 'PNG'
if SPRITES:
    # single tentacles for the TV's sway layers: same material, lights and viewing angle as the bed, transparent film,
    # orthographic, each framed on its own; sprites.json records where its base (the sway pivot) and bulb are
    from bpy_extras.object_utils import world_to_camera_view
    os.makedirs(SPRITES, exist_ok=True)
    scene.render.film_transparent = True; scene.render.image_settings.color_mode = 'RGBA'
    cam_data.dof.use_dof = False; cam_data.type = 'ORTHO'
    sw, sh = [int(v) for v in SPR_RES.split('x')]
    scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = sw, sh, 100
    el = math.atan2(8.5 - 1.4, 5.5 + 3.0)
    info = []
    for i in range(NSPR):
        r2 = random.Random(SEED * 1000 + i)
        L = r2.uniform(1.5, 2.6); rs = r2.uniform(.15, .2); rb = r2.uniform(.44, .58)
        me = make_tentacle(f's{i}', L, rs, rb, r2.uniform(.04, .2), r2.uniform(0, math.tau), random.Random(r2.random()))
        me.materials.append(mat)
        ob = bpy.data.objects.new(f's{i}', me); col.objects.link(ob); ob.location = (0, 3, 0)
        ctr = Vector((0, 3, L * .62))
        cam.location = ctr + Vector((0, -math.cos(el), math.sin(el))) * 30
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        cam_data.ortho_scale = L * 1.05 + rb * 1.6
        scene.render.filepath = os.path.join(SPRITES, f't{i:02d}.png')
        bpy.ops.render.render(write_still=True)
        base = world_to_camera_view(scene, cam, Vector((0, 3, 0)))
        tip = world_to_camera_view(scene, cam, ob.matrix_world @ Vector((0, 0, L)))
        info.append({'i': i, 'px': round(base.x * sw, 1), 'py': round((1 - base.y) * sh, 1), 'tx': round(tip.x * sw, 1), 'ty': round((1 - tip.y) * sh, 1),
                     'rb_px': round(rb / cam_data.ortho_scale * sh, 1)})
        bpy.data.objects.remove(ob, do_unlink=True)
    json.dump(info, open(os.path.join(SPRITES, 'sprites.json'), 'w'))
    print('wrote', NSPR, 'sprites to', SPRITES)
elif MODE == 'index':
    # every tentacle in a flat colour that encodes its number (r = idx % 64, g = idx // 64, in steps of 4/255), no
    # lens blur, no anti-aliasing: counting the pixels of each colour says how much of each tentacle is visible
    from bpy_extras.object_utils import world_to_camera_view
    im_ = bpy.data.materials.new('index'); im_.use_nodes = True; N = im_.node_tree.nodes; Lk = im_.node_tree.links; N.clear()
    o_ = N.new('ShaderNodeOutputMaterial'); em = N.new('ShaderNodeEmission'); oi = N.new('ShaderNodeObjectInfo')
    md = N.new('ShaderNodeMath'); md.operation = 'MODULO'; md.inputs[1].default_value = 64
    dv = N.new('ShaderNodeMath'); dv.operation = 'DIVIDE'; dv.inputs[1].default_value = 64
    fl_ = N.new('ShaderNodeMath'); fl_.operation = 'FLOOR'
    r4 = N.new('ShaderNodeMath'); r4.operation = 'MULTIPLY'; r4.inputs[1].default_value = 4 / 255
    g4 = N.new('ShaderNodeMath'); g4.operation = 'MULTIPLY'; g4.inputs[1].default_value = 4 / 255
    cmb = N.new('ShaderNodeCombineColor')
    Lk.new(oi.outputs['Object Index'], md.inputs[0]); Lk.new(md.outputs[0], r4.inputs[0]); Lk.new(r4.outputs[0], cmb.inputs[0])
    Lk.new(oi.outputs['Object Index'], dv.inputs[0]); Lk.new(dv.outputs[0], fl_.inputs[0]); Lk.new(fl_.outputs[0], g4.inputs[0]); Lk.new(g4.outputs[0], cmb.inputs[1])
    Lk.new(cmb.outputs[0], em.inputs['Color']); Lk.new(em.outputs[0], o_.inputs['Surface'])
    for ob in col.objects: ob.data.materials[0] = im_
    blk = bpy.data.materials.new('black'); blk.use_nodes = True; bn = blk.node_tree.nodes; bn.clear()
    bo = bn.new('ShaderNodeOutputMaterial'); be = bn.new('ShaderNodeEmission'); be.inputs['Strength'].default_value = 0
    blk.node_tree.links.new(be.outputs[0], bo.inputs['Surface']); disc.data.materials[0] = blk
    bg.inputs['Strength'].default_value = 0
    scene.cycles.samples = 1; scene.cycles.use_denoising = False; scene.cycles.filter_width = .01
    cam_data.dof.use_dof = False
    scene.view_settings.view_transform = 'Raw'; scene.view_settings.look = 'None'; scene.render.dither_intensity = 0
    scene.render.resolution_percentage = 100
    os.makedirs(BAKE, exist_ok=True)
    scene.render.filepath = os.path.join(BAKE, 'index.png'); bpy.ops.render.render(write_still=True)
    # the same view as distance from the camera (16-bit, 5..40 units): which of two touching tentacles is really in front
    dm_ = bpy.data.materials.new('depth'); dm_.use_nodes = True; N = dm_.node_tree.nodes; Lk = dm_.node_tree.links; N.clear()
    o_ = N.new('ShaderNodeOutputMaterial'); em = N.new('ShaderNodeEmission'); cd_ = N.new('ShaderNodeCameraData')
    mr_ = N.new('ShaderNodeMapRange'); mr_.inputs['From Min'].default_value = 5; mr_.inputs['From Max'].default_value = 40
    Lk.new(cd_.outputs['View Distance'], mr_.inputs['Value']); Lk.new(mr_.outputs['Result'], em.inputs['Color']); Lk.new(em.outputs[0], o_.inputs['Surface'])
    for ob in col.objects: ob.data.materials[0] = dm_
    scene.render.image_settings.color_mode = 'BW'; scene.render.image_settings.color_depth = '16'
    scene.render.filepath = os.path.join(BAKE, 'depth.png'); bpy.ops.render.render(write_still=True)
    # each tentacle's screen geometry: base (the sway pivot), bulb centre, distance from the camera
    W_, H_ = scene.render.resolution_x, scene.render.resolution_y
    info = {}
    for ob in col.objects:
        me_ = ob.data; sl = me_.attributes['s'].data
        bulb = [ob.matrix_world @ v.co for v, a_ in zip(me_.vertices, sl) if .7 < a_.value < .92]
        bc = sum(bulb, Vector()) / max(1, len(bulb))
        b = world_to_camera_view(scene, cam, ob.matrix_world.translation); c = world_to_camera_view(scene, cam, bc)
        info[ob.pass_index - 1] = {'base': [b.x * W_, (1 - b.y) * H_], 'bulb': [c.x * W_, (1 - c.y) * H_], 'dist': (bc - cam.location).length,
                                   'bw': [round(bc.x, 3), round(bc.y, 3), round(bc.z, 3)], 'rb': round(max((v - bc).length for v in bulb) if bulb else .5, 3)}
    json.dump(info, open(os.path.join(BAKE, 'tentacles.json'), 'w'))
    # the camera, for projecting the fish (they live in the same 3D space as the tentacles): position, right/up/forward
    # unit vectors, focal length in pixels (sensor fit: horizontal)
    mw = cam.matrix_world
    json.dump({'c': list(cam.location), 'r': list(mw.col[0].xyz), 'u': list(mw.col[1].xyz), 'f': list(-mw.col[2].xyz),
               'focal': cam_data.lens / cam_data.sensor_width * W_}, open(os.path.join(BAKE, 'cam.json'), 'w'))
    print('wrote index render and tentacles.json')
elif MODE in ('backdrop', 'cutouts'):
    from bpy_extras.object_utils import world_to_camera_view
    _selj = json.load(open(os.path.join(BAKE, 'selection.json'))); sel = set(_selj['selected']); boxsel = _selj['boxes']
    obs = {ob.pass_index - 1: ob for ob in col.objects}
    scene.render.resolution_percentage = 100
    W_, H_ = scene.render.resolution_x, scene.render.resolution_y
    if MODE == 'backdrop':
        # the bed under the surface tentacles: those are hidden from the camera but still cast their shadows
        for i in sel: obs[i].visible_camera = False
        scene.render.filepath = os.path.join(BAKE, 'backdrop.png'); bpy.ops.render.render(write_still=True)
        print('wrote backdrop')
    else:
        # each surface tentacle alone on transparent film, cropped to its own box: exactly how it looks in the full
        # render. Everything that stays in the backdrop (the other tentacles, the disc) is a holdout: where it's in
        # front, the cut-out is transparent. (Rendered without them, a cut-out included the parts hidden behind
        # nearer backdrop tentacles, 7.5% of all cut-out pixels, and the TV drew those over the tentacles in front,
        # ending in the straight edge of the crop box.) The other cut-outs are left out: they're drawn separately,
        # nearer ones on top. Everything still lights and shadows it.
        scene.render.film_transparent = True; scene.render.image_settings.color_mode = 'RGBA'
        for ob in col.objects:
            if ob.pass_index - 1 in sel: ob.visible_camera = False
            else: ob.is_holdout = True
        disc.is_holdout = True
        boxes = {}
        only = arg('--only', '')
        todo = sorted(sel) if not only else [int(v) for v in only.split(',')]
        for i in todo:
            ob = obs[i]; ob.visible_camera = True
            # crop box (pixels, top-left origin) from the selection: what's visible of it plus a margin for its sway
            bx0, by0, bx1, by1 = boxsel[str(i)]
            x0, x1, y0, y1 = bx0 / W_, bx1 / W_, 1 - by1 / H_, 1 - by0 / H_
            scene.render.use_border = True; scene.render.use_crop_to_border = True
            scene.render.border_min_x, scene.render.border_max_x, scene.render.border_min_y, scene.render.border_max_y = x0, x1, y0, y1
            scene.render.filepath = os.path.join(BAKE, 'cut', f'c{i:04d}.png'); bpy.ops.render.render(write_still=True)
            boxes[i] = [round(x0 * W_), round((1 - y1) * H_), round(x1 * W_), round((1 - y0) * H_)]
            ob.visible_camera = False
            print('cutout', i, flush=True)
        json.dump(boxes, open(os.path.join(BAKE, 'boxes%s.json' % ('_' + only.replace(',', '_') if only else '')), 'w'))
else:
    scene.render.filepath = OUT
    scene.frame_set(FRAME)
    if SAVE: bpy.ops.wm.save_as_mainfile(filepath=SAVE)
    bpy.ops.render.render(write_still=True)
    print('wrote', OUT)

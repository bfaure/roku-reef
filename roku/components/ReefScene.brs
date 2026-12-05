' ============================================================================================
' Roku Reef: SceneGraph port of poc/index.html.
' Everything per-pixel was pre-rendered by tools/bake_roku.py (reef layers, sprite sheets of swim cycles & turns,
' turtles/rays/jellies, light sprites). This file ports the behaviour: steering, kick-and-glide, turns, schooling,
' grazing heights, fleeing the shark, passing turtles/rays/jellies, bubbles, light, camera pan and reef changes.
' Coordinates: each depth band is a Group translated by the camera; creatures live in band coordinates.
' ============================================================================================
sub init()
  m.meta = ParseJson(ReadAsciiFile("pkg:/images/meta.json"))
  m.W = 1920 : m.H = 1080 : m.PAN = m.meta.PAN : m.TAU = 6.2831853
  m.world = m.top.findNode("world")
  ' flat colours come graded from the bake (meta.colors) so they match the images; the Scene's own background is the
  ' cover colour, so nothing else can show between the splash screen and the first frame
  m.colors = {cover: "0x062A44FF", water: "0x0A4F7EFF", dim: "0x03182AFF"}
  if m.meta.DoesExist("colors") then m.colors = m.meta.colors
  m.top.backgroundURI = ""
  m.top.backgroundColor = m.colors.cover
  m.top.findNode("bg").color = m.colors.water
  ' the far water layer always covers the whole screen (its width allows for the full camera pan), so the background
  ' rectangle under it would only cost a full-screen fill every frame (this TV is fill-rate bound)
  m.top.findNode("bg").visible = false
  ' look preset from the bake (poc/bake_roku.js RL): fish counts & sizes, camera speed, vignette, bubble column, depth wander.
  ' Without one, the original reef look's numbers.
  m.look = {name: "reef", vignette: true, panSpeed: 1.0, column: false, depth: 0.0, pop: {near: {school: [9, 12], cloud: [5, 7], solo: 5, soloSz: [0.82, 1.15]}, mid: {school: [8, 11], cloud: [0, 0], solo: 5, soloSz: [0.82, 1.15]}}}
  if m.meta.DoesExist("look") then m.look = m.meta.look
  ' fish further away (depth wander) are seen through more water: a little dimmer
  m.depthTint = ["0xD2DCE0FF", "0xE4EAEDFF", "0xF2F5F6FF", "0xFFFFFFFF"]
  m.T = 0.0 : m.camx = m.PAN / 2 : m.SURGE = 0.0 : m.SUN = 1.0 : m.DAY = 1.0
  m.regenEvery = 1200.0 : m.regenAge = 0.0
  ' the scene starts covered (same colour as the splash) and only fades in once every image it shows has loaded,
  ' so the far water, reef layers, foreground and creatures appear together instead of popping in one by one
  m.fadeDir = 2 : m.fade = 1.0 : m.waitT = 0.0 : m.fadeInRate = 1.2
  m.wait = []
  m.variant = Int(Rnd(0) * m.meta.variants.Count())
  m.ticks = 0 : m.workMs = 0 : m.statT = 0.0 : m.hMax = 0 : m.hN = 0
  buildStatic()
  loadVariant(m.variant)
  m.clock = CreateObject("roTimespan")
  m.work = CreateObject("roTimespan")
  m.timer = m.top.createChild("Timer")
  ' 30 Hz, steady. (Measured on a TCL 4-series: drawing the layered reef alone takes ~22 ms/frame, so 60 Hz isn't
  ' reachable; an even 30 looks smoother than an uneven 35-40.)
  m.timer.duration = 0.033
  m.timer.repeat = true
  m.timer.observeField("fire", "onTick")
  m.timer.control = "start"
  m.top.setFocus(true)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
  if not press then return false
  if key = "back" then
    m.top.close = true
    return true
  else if key = "options" then
    m.hud.visible = not m.hud.visible
    return true
  else if key = "fastforward" then
    if m.fadeDir = 0 then m.fadeDir = 1
    return true
  else if key = "play" then
    spawnShark()
    return true
  else if key = "OK" then
    spawnGlider()
    return true
  end if
  return false
end function

' ---------------------------------------------------------------------------- helpers
function rr(a as float, b as float) as float
  return a + (b - a) * Rnd(0)
end function

function cl(v as float, a as float, b as float) as float
  if v < a then return a
  if v > b then return b
  return v
end function

' reef height between the 16 px samples (linear), so things that follow it (fish shadows) glide instead of stepping
function topAtL(b as object, x as float) as float
  u = x / 16 : i = Int(u) : n = b.top.Count()
  if i < 0 then return b.top[0]
  if i >= n - 1 then return b.top[n - 1]
  fr = u - i
  return b.top[i] + (b.top[i + 1] - b.top[i]) * fr
end function

function topAt(b as object, x as float) as float
  i = Int(x / 16)
  n = b.top.Count()
  if i < 0 then i = 0
  if i >= n then i = n - 1
  return b.top[i]
end function

function wpick(o as object) as string
  s = 0.0
  for each k in o
    s = s + o[k]
  end for
  r = Rnd(0) * s
  for each k in o
    r = r - o[k]
    if r <= 0 then return k
  end for
  for each k in o
    return k
  end for
  return ""
end function

function img(name as string) as string
  return "pkg:/images/" + name
end function

' frame lists: "pkg:/images/<pre><i>.png", built once per sheet
function frameUris(sh as object) as object
  if sh.uris = invalid
    u = []
    for i = 0 to sh.n - 1
      u.Push("pkg:/images/" + sh.pre + i.ToStr() + ".png")
    end for
    sh.uris = u
  end if
  return sh.uris
end function

' an animated sprite, double-buffered: two Posters in a Group. The front one shows the current frame; the back one (at
' opacity 0) loads the frame that's needed next, and they only swap once it reports loadStatus "ready". So a frame
' change never shows a blank Poster (a plain uri swap flickers), and each creature costs two nodes, not one per frame.
'  - no negative scale: this device ignores it, or turns the sprite upside down once rotated, so left-facing frames are
'    baked (frames half..n-1 of a mirrored set)
'  - opacity is set per Poster, never on the Group (Group opacity tints its whole bounding box)
'  - [i0, i1] is the block of frames this sprite cycles through when it isn't told otherwise (prefetch wraps inside it)
function newSprite(parent as object, sh as object, blend as dynamic, i0 as integer, i1 as integer, op as float) as object
  u = frameUris(sh)
  g = parent.createChild("Group")
  g.scaleRotateCenter = [sh.fw / 2, sh.fh / 2]
  ps = []
  for k = 0 to 1
    p = g.createChild("Poster")
    p.width = sh.fw : p.height = sh.fh
    if blend <> invalid then p.blendColor = blend
    ps.Push(p)
  end for
  ps[0].uri = u[i0] : ps[0].opacity = op
  if m.fadeDir >= 1 then m.wait.Push(ps[0])
  nx = i0 + 1 : if nx > i1 then nx = i0
  ps[1].uri = u[nx] : ps[1].opacity = 0
  return {g: g, front: ps[0], back: ps[1], top: ps[1], fr: i0, bfr: nx, vis: true, rot: 0.0, op: op}
end function

' frame that usually follows fr: the next one in its block (swim cycles wrap, turns run on)
function nextFrame(sh as object, fr as integer) as integer
  half = sh.n : if sh.DoesExist("half") then half = sh.half
  base = 0 : if fr >= half then base = half
  i = fr - base
  if sh.DoesExist("nS")
    if i < sh.nS
      i = i + 1 : if i >= sh.nS then i = 0
      return base + i
    end if
    if i + 1 < half then return fr + 1
    return base
  end if
  i = i + 1 : if i >= half then i = 0
  return base + i
end function

sub setFrame(s as object, sh as object, fr as integer)
  if s.fr = fr then return
  if s.bfr <> fr
    s.back.uri = sh.uris[fr]
    s.bfr = fr
  end if
  if s.back.loadStatus <> "ready" then return
  s.back.opacity = s.op
  s.front.opacity = 0
  t = s.front : s.front = s.back : s.back = t
  s.fr = fr
  nx = nextFrame(sh, fr)
  s.back.uri = sh.uris[nx]
  s.bfr = nx
end sub

' slow loops (turtles, rays, jellies, eels, octopus, crabs): show frame fr and fade the next frame nx in by a (0..1),
' so a few frames still give continuous motion. Front shows fr; back holds nx; the top poster carries the fade.
sub setBlend(s as object, sh as object, fr as integer, nx as integer, a as float)
  if s.fr <> fr
    if s.bfr = fr and s.back.loadStatus = "ready"
      t = s.front : s.front = s.back : s.back = t : s.fr = fr
      s.back.uri = sh.uris[nx] : s.bfr = nx
    else
      if s.bfr <> fr then s.back.uri = sh.uris[fr] : s.bfr = fr
      s.back.opacity = 0 : s.front.opacity = s.op
      return
    end if
  end if
  if s.bfr <> nx then s.back.uri = sh.uris[nx] : s.bfr = nx
  if s.back.loadStatus <> "ready" then a = 0
  if s.back.isSameNode(s.top)
    s.back.opacity = s.op * a : s.front.opacity = s.op
  else
    s.front.opacity = s.op * (1 - a) : s.back.opacity = s.op
  end if
end sub

sub setSpriteOpacity(s as object, op as float)
  s.op = op
  s.front.opacity = op
end sub

' fish: a clipped window onto the species' sprite sheet. A frame change only moves the sheet (no image loading), so
' fish animate at the full 30 fps without flicker. The window may be tilted: Roku clips to a screen-aligned box around
' it, and the sheet's cells carry gaps wide enough (for |tilt| <= 0.3) that a neighbouring frame never shows.
function newFishSprite(parent as object, sh as object, blend as dynamic, op as float) as object
  g = parent.createChild("Group")
  p = g.createChild("Poster")
  p.uri = img(sh.sheet) : p.width = sh.sw : p.height = sh.sh
  if blend <> invalid then p.blendColor = blend
  if op < 1 then p.opacity = op
  if m.fadeDir >= 1 then m.wait.Push(p)
  return {g: g, p: p, fr: -1, cw: -1, ch: -1, ax: 0, ay: 0, vis: true, rot: 0.0}
end function

sub setFishFrame(s as object, sh as object, fr as integer)
  if s.fr = fr then return
  c = sh.cells[fr]
  s.p.translation = [-c[0], -c[1]]
  if c[2] <> s.cw or c[3] <> s.ch or c[4] <> s.ax or c[5] <> s.ay
    s.cw = c[2] : s.ch = c[3] : s.ax = c[4] : s.ay = c[5]
    s.g.clippingRect = [0, 0, c[2], c[3]]
    s.g.scaleRotateCenter = [c[4], c[5]]
  end if
  s.fr = fr
end sub

' a sheet sprite that cross-fades between two frames: two clipped windows onto the same sheet texture (no extra
' memory, unlike more frames), the lower one on frame fr at full opacity, the upper on the next frame fading in. When fr
' moves on, the lower window takes the frame the upper one had just finished fading in, so there's no jump.
function newBlendSheet(parent as object, sh as object, blend as dynamic, op as float) as object
  g = parent.createChild("Group")
  wins = []
  for k = 0 to 1
    w = g.createChild("Group") : p = w.createChild("Poster")
    p.uri = img(sh.sheet) : p.width = sh.sw : p.height = sh.sh
    if blend <> invalid then p.blendColor = blend
    p.opacity = op
    if m.fadeDir >= 1 then m.wait.Push(p)
    wins.Push({w: w, p: p, fr: -1, cw: -1, ch: -1})
  end for
  return {g: g, wins: wins, ax: 0, ay: 0, op: op, vis: true, rot: 0.0, fr: -1}
end function

sub setSheetWin(s as object, win as object, sh as object, fr as integer)
  if win.fr = fr then return
  c = sh.cells[fr]
  win.p.translation = [-c[0], -c[1]]
  if c[2] <> win.cw or c[3] <> win.ch
    win.cw = c[2] : win.ch = c[3] : win.w.clippingRect = [0, 0, c[2], c[3]]
  end if
  if c[4] <> s.ax or c[5] <> s.ay
    s.ax = c[4] : s.ay = c[5] : s.g.scaleRotateCenter = [c[4], c[5]]
  end if
  win.fr = fr
end sub

sub setSheetBlend(s as object, sh as object, fr as integer, nx as integer, a as float)
  setSheetWin(s, s.wins[0], sh, fr)
  setSheetWin(s, s.wins[1], sh, nx)
  s.wins[1].p.opacity = s.op * a
end sub

' sheet layout: swim right [0, nS), swim left [nS, 2nS), turn right->left [2nS, 2nS+nT) (played backwards for left->right)
function fishFrame(f as object) as integer
  sh = f.sh
  if f.turnT >= 0 and sh.nT > 0
    t = Int(f.turnT * sh.nT) : if t > sh.nT - 1 then t = sh.nT - 1
    if f.dir > 0 then return 2 * sh.nS + t
    return 2 * sh.nS + sh.nT - 1 - t
  end if
  i = Int(f.ph / m.TAU * sh.nS) : if i >= sh.nS then i = sh.nS - 1
  if f.dir < 0 then i = i + sh.nS
  return i
end function

' first frame of the facing direction: right-facing frames first, then the baked left-facing copies
function dirBase(sh as object, dir as integer) as integer
  if dir < 0 and sh.DoesExist("mir")
    if sh.mir then return sh.half
  end if
  return 0
end function

' ---------------------------------------------------------------------------- static scene (never rebuilt)
sub buildStatic()
  w = m.world
  fx = m.meta.fx
  m.farG = w.createChild("Group")
  m.bands = []
  for each name in ["mid", "near"]
    g = w.createChild("Group")
    tiles = g.createChild("Group")
    under = g.createChild("Group")
    swayG = g.createChild("Group")
    life = g.createChild("Group")
    b = {name: name, grp: g, tiles: tiles, under: under, swayG: swayG, life: life}
    if name = "mid"
      ' mid-band creatures are seen through more water: tinted & slightly transparent per sprite
      ' (never set opacity on the Group: Roku composites it through an offscreen buffer that tints its whole bounding box)
      b.blend = "0xD2DADCFF"
      ' god rays sit between the mid and near reefs
      m.raysG = w.createChild("Group")
    else
      b.blend = invalid
    end if
    m.bands.Push(b)
  end for
  ' caustics (clear look): the light net from the waves, two copies of one texture drifting apart so they shimmer where
  ' they cross. Above the near reef & its fish, below the foreground. No masking on Roku, so the texture itself fades
  ' out toward the top and the layers sit low, over the reef and sand rather than the open water.
  m.caus = invalid
  if m.look.DoesExist("caustics") and fx.DoesExist("caustic")
    if m.look.caustics
      m.caus = []
      cg = w.createChild("Group")
      for each c in [{k: 0.78, vx: 11.0, a: 0.2, wa: 7.0, wf: 0.21, ph: 0.0, low: 0.98}, {k: 0.6, vx: -8.0, a: 0.17, wa: 6.0, wf: 0.29, ph: 2.0, low: 0.98}]
        L = {w: fx.caustic.w * c.k, per: fx.caustic.period * c.k, vx: c.vx, a: c.a, wa: c.wa, wf: c.wf, ph: c.ph, ps: []}
        L.y0 = m.H - fx.caustic.h * c.k * c.low
        n = Int(m.W / L.w) + 2
        for i = 1 to n
          p = cg.createChild("Poster")
          p.uri = img(fx.caustic.uri) : p.width = L.w : p.height = fx.caustic.h * c.k : p.opacity = c.a
          m.wait.Push(p)
          L.ps.Push(p)
        end for
        m.caus.Push(L)
      end for
    end if
  end if
  m.fgG = w.createChild("Group")
  ' surface shimmer (tileable every 1024 px)
  m.surfG = w.createChild("Group")
  for i = 0 to 2
    p = m.surfG.createChild("Poster")
    p.opacity = 0.3
    p.uri = img(fx.surface.uri) : p.width = 1024 : p.height = 140
    m.wait.Push(p)
    p.translation = [i * 1024, 0]
  end for
  ' marine snow: sparse small motes drifting with the water (fine specks, and a few big soft out-of-focus ones near the lens)
  m.motes = []
  sg = w.createChild("Group")
  for i = 0 to 33
    big = i < 8
    if big then d = rr(14, 28) else d = rr(3, 6)
    z = rr(0.3, 0.9) : if big then z = rr(1.2, 1.6)
    p = sg.createChild("Poster")
    p.uri = img(fx.mote.uri) : p.width = d : p.height = d
    if big then p.opacity = rr(0.08, 0.16) else p.opacity = rr(0.15, 0.45)
    m.motes.Push({x: rr(0, 1920), y: rr(0, 1080), z: z, vx: rr(-3, 3), vy: rr(-2, 4), p: p})
  end for
  ' vignette: edge bands only (none in the clear look)
  vgs = fx.vignette : if not m.look.vignette then vgs = []
  for each vg in vgs
    p = w.createChild("Poster")
    p.uri = img(vg.uri) : p.width = vg.w : p.height = vg.h : p.translation = [vg.x, vg.y]
    m.wait.Push(p)
  end for
  ' the shark's sprite sheet (the largest single texture, ~7 MB) is loaded once here, under the start-up cover, and kept:
  ' loaded when the shark arrived, its upload stalled the render thread for ~120 ms (a visible hitch)
  if m.meta.fish.DoesExist("shark")
    m.sharkPre = w.createChild("Poster")
    m.sharkPre.uri = img(m.meta.fish.shark.sheet) : m.sharkPre.width = 2 : m.sharkPre.height = 2 : m.sharkPre.opacity = 0
    m.wait.Push(m.sharkPre)
  end if
  m.dim = w.createChild("Rectangle")
  m.dim.width = 1920 : m.dim.height = 1080 : m.dim.color = m.colors.dim : m.dim.opacity = 0
  m.fadeR = w.createChild("Rectangle")
  m.fadeR.width = 1920 : m.fadeR.height = 1080 : m.fadeR.color = m.colors.cover : m.fadeR.opacity = 1
  m.hud = w.createChild("Label")
  m.hud.translation = [30, 30] : m.hud.width = 900 : m.hud.wrap = true : m.hud.visible = false
  m.hud.color = "0xCCEEFFFF"
  ' god rays: soft shafts that drift and pulse
  m.rays = []
  sk = rr(0.12, 0.28)
  for i = 0 to 7
    r = {x: rr(-300, 1920 + m.PAN * 0.2 + 300), w: rr(70, 200), ph: rr(0, 6.28), sp: rr(0.03, 0.1), a: rr(0.035, 0.09), dr: rr(-6, 6)}
    p = m.raysG.createChild("Poster")
    p.uri = img(fx.ray.uri) : p.width = r.w : p.height = 1134
    m.wait.Push(p)
    p.scaleRotateCenter = [r.w / 2, 0]
    p.rotation = -(sk + rr(-0.04, 0.04))
    r.p = p
    m.rays.Push(r)
  end for
end sub

' ---------------------------------------------------------------------------- one reef variant (rebuilt on each regen)
sub clearChildren(g as object)
  n = g.getChildCount()
  if n > 0 then g.removeChildrenIndex(n, 0)
end sub

sub addTiles(parent as object, tiles as object, scaleX as float)
  for each t in tiles
    p = parent.createChild("Poster")
    p.uri = img(t.uri)
    m.wait.Push(p)
    p.width = t.w : p.height = t.h
    p.translation = [t.x, t.y]
  end for
end sub

sub loadVariant(vi as integer)
  lt = CreateObject("roTimespan")
  v = m.meta.variants[vi]
  clearChildren(m.farG)
  far = v.bands.far
  m.farPar = far.par
  addTiles(m.farG, far.tiles, 1)
  clearChildren(m.fgG)
  addTiles(m.fgG, v.fg.tiles, 1)
  m.fg = v.fg
  m.fgG.translation = [0, v.fg.y]
  m.shark = invalid
  m.gliders = []
  m.jellies = []
  for each b in m.bands
    bm = v.bands[b.name]
    b.par = bm.par : b.scale = bm.scale : b.width = bm.width : b.top = bm.top
    if bm.DoesExist("voids") then b.voids = bm.voids else b.voids = []
    clearChildren(b.tiles)
    clearChildren(b.under)
    clearChildren(b.swayG)
    clearChildren(b.life)
    addTiles(b.tiles, bm.tiles, 1)
    addSway(b, bm)
    addEels(b, bm)
    addGlints(b, bm)
    b.crawlers = [] : b.octo = invalid
    if b.name = "near"
      b.walk = []
      for i = 1 to Len(bm.walk)
        b.walk.Push(Mid(bm.walk, i, 1) = "1")
      end for
      b.octoOk = bm.octo : b.floor = bm.floor
      nC = 1 : if Rnd(0) < 0.6 then nC = 2
      for i = 1 to nC
        addCrawler(b)
      end for
      if m.meta.octo <> invalid and Rnd(0) < 0.75 then addOcto(b)
    end if
    b.fish = [] : b.schools = [] : b.bubbles = [] : b.pool = []
    b.emit = []
    for each e in bm.emit
      b.emit.Push({x: e[0], y: e[1], t: rr(1, 8), on: 0.0, acc: 0.0, burst: [0.8, 2.5], gap: [4.0, 14.0]})
    end for
    ' the chest and the diver's helmet let air out now and then
    for each e in bm.eggs
      if e.src <> invalid
        if e.kind = "chest" then gp = [18.0, 55.0] else gp = [5.0, 14.0]
        b.emit.Push({x: e.src[0], y: e.src[1], t: rr(3, 20), on: 0.0, acc: 0.0, burst: [0.3, 0.8], gap: gp})
      end if
    end for
    populate(b, bm)
  end for
  m.ev = {shark: rr(18, 30), glider: rr(25, 50), jelly: rr(6, 15)}
  print "reef: loaded variant "; vi; " in "; lt.TotalMilliseconds(); " ms"
end sub

sub populate(b as object, bm as object)
  s = b.scale
  pp = m.look.pop[b.name]
  ' a school in open water
  if b.name = "near"
    if Rnd(0) < 0.5 then k = "anthias" else k = "chromis"
  else
    k = "anthias"
  end if
  newSchool(b, k, Int(rr(pp.school[0], pp.school[1] + 0.99)), rr(300, b.width - 300), rr(m.H * 0.2, m.H * 0.45), invalid)
  ' a damselfish cloud hovering over a coral head
  if pp.cloud[1] > 0
    x = rr(400, b.width - 400)
    newSchool(b, "chromis", Int(rr(pp.cloud[0], pp.cloud[1] + 0.99)), x, topAt(b, x) - 50 * s, [x, topAt(b, x)])
  end if
  ' solitary reef fish (in the clear look fewer, bigger, and wandering nearer & further: depth)
  for i = 1 to pp.solo
    x = rr(100, b.width - 100)
    f = newFish(b, wpick(m.meta.solo), x, rr(m.H * 0.15, topAt(b, x) - 60 * s), {sz: rr(pp.soloSz[0], pp.soloSz[1])})
    if f <> invalid and m.look.depth > 0 and b.blend = invalid
      f.zA = m.look.depth * rr(0.7, 1.0) : f.zF = m.TAU / rr(25, 45) : f.zP = rr(0, 6.28) : f.zk = 1.0 : f.zt = 3
    end if
  end for
  ' a steady stream of bubbles from a vent in the reef (clear look)
  if m.look.column and b.name = "near"
    x = rr(m.W * 0.3, b.width - m.W * 0.3)
    b.emit.Push({x: x, y: topAt(b, x) + 10 * s, t: 0.0, on: 0.0, acc: 0.0, burst: [600.0, 900.0], gap: [0.5, 1.0], rate: [0.12, 0.3]})
  end if
  ' clownfish pairs in the anemones
  for each a in bm.anem
    for i = 0 to 1
      sz = 1.05 : if i = 1 then sz = 0.8
      newFish(b, "clown", a[0] + rr(-30, 30) * s, a[1] - 40 * s, {home: {x: a[0], y: a[1], w: a[2], h: a[3]}, sz: sz})
    end for
  end for
  ' a royal gramma has moved into the diver's helmet
  for each e in bm.eggs
    if e.kind = "helmet" and e.port <> invalid and m.meta.fish.gramma <> invalid
      newFish(b, "gramma", e.port[0], e.port[1] - 10 * s, {home: {x: e.port[0], y: e.port[1] + e.h * 0.2, w: e.w * 0.5, h: e.h * 0.45, free: true}, sz: 0.75})
    end if
  end for
end sub

function newFish(b as object, sp as string, x as float, y as float, o as object) as object
  sh = m.meta.fish[sp]
  if sh = invalid then return invalid
  sz = rr(0.82, 1.15)
  if o.sz <> invalid then sz = o.sz
  L = sh.L * sz * b.scale
  f = {sp: sp, sh: sh, b: b, x: x, y: y, L: L, k: L / sh.bakedL, dir: 1, pitch: 0.0, spd: 0.0, thrust: 0.5, ph: rr(0, 6.28)}
  if Rnd(0) < 0.5 then f.dir = -1
  if o.dir <> invalid then f.dir = o.dir
  f.cruise = sh.speed * b.scale * rr(0.85, 1.15) * (0.75 + 0.25 * sz)
  f.spd = f.cruise * rr(0.3, 0.8)
  f.turnT = -1.0 : f.turnDur = 1.0 : f.turnCd = rr(0, 2) : f.kickT = rr(0, 2) : f.kickP = rr(1.3, 2.4)
  f.seed = rr(0, 100) : f.state = "swim" : f.timer = rr(1, 5) : f.life = rr(120, 300)
  f.home = o.home : f.school = o.school : f.free = false
  if f.home <> invalid
    if f.home.DoesExist("free") then f.free = f.home.free
  end if
  f.tx = x : f.ty = y : f.acc = 0.0 : f.slot = Int(Rnd(0) * 6)
  f.cvx = f.spd : f.vy = 0.0 : f.drift = 0.0 : f.phr = m.TAU * sh.beat * 0.6
  op = 1.0 : if b.blend <> invalid then op = 0.9
  f.spr = newFishSprite(b.life, sh, b.blend, op)
  f.spr.g.scale = [f.k, f.k]
  ' a soft shadow on the reef below (clear look, near reef): in b.under, so over the rock & sand but under corals & fish
  f.shd = invalid : f.shdOn = false
  if m.look.DoesExist("fishShadows") and b.name = "near" and L > 30 * b.scale
    if m.look.fishShadows
      f.shd = b.under.createChild("Poster")
      f.shd.uri = img("fish_shadow.png") : f.shd.visible = false
    end if
  end if
  if f.school = invalid then pickTarget(f)
  b.fish.Push(f)
  return f
end function

sub newSchool(b as object, sp as string, n as integer, x as float, y as float, home as dynamic)
  sc = {b: b, sp: sp, x: x, y: y, tx: x, ty: y, timer: 0.0, home: home, members: []}
  sc.speed = m.meta.fish[sp].speed * b.scale * 0.7
  if home <> invalid then sc.speed = sc.speed * 0.5
  dir = 1 : if Rnd(0) < 0.5 then dir = -1
  for i = 1 to n
    sz = rr(0.9, 1.1) : if home <> invalid then sz = sz * 0.8
    f = newFish(b, sp, x + rr(-1, 1) * 140 * b.scale, y + rr(-1, 1) * 60 * b.scale, {school: sc, sz: sz, dir: dir})
    if f <> invalid
      spread = 3.5 : if home <> invalid then spread = 2.0
      f.ox = rr(-1, 1) * f.L * spread : f.oy = rr(-1, 1) * f.L * spread * 0.45
      if home <> invalid then f.cruise = f.cruise * 0.6
      sc.members.Push(f)
    end if
  end for
  b.schools.Push(sc)
end sub

sub pickTarget(f as object)
  b = f.b : s = b.scale
  if f.home <> invalid
    h = f.home
    f.tx = h.x + rr(-0.45, 0.45) * h.w
    f.ty = h.y - h.h * rr(0.35, 1.05)
    f.timer = rr(1, 3)
    return
  end if
  rng = 800.0 : if f.sh.beh = "hover" then rng = 300.0
  tx = f.x + rr(-rng, rng) * s
  if Rnd(0) < 0.6 then tx = f.x + f.dir * rr(150, rng) * s
  tx = cl(tx, 60, b.width - 60)
  t = topAt(b, tx)
  if f.sh.beh = "reef" or (f.sh.beh = "hover" and Rnd(0) < 0.6)
    f.ty = t - rr(15, 90) * s
  else
    lo = m.H * 0.12 : hi = t - 60 * s
    if hi < lo + 20 then hi = lo + 20
    f.ty = rr(lo, hi)
  end if
  f.tx = tx
  f.timer = rr(5, 12)
end sub

' ---------------------------------------------------------------------------- behaviour
sub updSchool(sc as object, dt as float)
  b = sc.b : s = b.scale
  sc.timer = sc.timer - dt
  scared = false
  if m.shark <> invalid and m.shark.b.name = b.name
    if Abs(m.shark.x - sc.x) < m.shark.L * 1.6 then scared = true
  end if
  if sc.home <> invalid
    if sc.timer < 0 or scared
      sc.tx = sc.home[0] + rr(-30, 30) * s
      dy = rr(25, 70) : if scared then dy = 5
      sc.ty = sc.home[1] - dy * s
      sc.timer = rr(1, 2.5) : if scared then sc.timer = 0.3
    end if
  else if scared
    sc.ty = cl(sc.y + 200 * s * Sgn(sc.y - m.shark.y + 0.1), m.H * 0.1, topAt(b, sc.x) - 60 * s)
    sc.tx = sc.x + 400 * s * Sgn(sc.x - m.shark.x + 0.1)
    sc.timer = 2
  else if sc.timer < 0
    sc.tx = cl(sc.x + rr(-900, 900) * s, 100, b.width - 100)
    sc.ty = rr(m.H * 0.14, topAt(b, sc.tx) - 90 * s)
    sc.timer = rr(6, 14)
  end if
  dx = sc.tx - sc.x : dy = sc.ty - sc.y : d = Sqr(dx * dx + dy * dy) + 0.001
  v = sc.speed : if scared then v = v * 2.5
  st = v * dt : if st > d then st = d
  sc.x = sc.x + dx / d * st
  sc.y = sc.y + dy / d * st
end sub

sub updFish(f as object, dt as float)
  b = f.b : sh = f.sh : s = b.scale : T = m.T
  f.timer = f.timer - dt : f.turnCd = f.turnCd - dt : f.life = f.life - dt
  want = f.cruise : urgent = false
  if f.school <> invalid
    sc = f.school
    tx = sc.x + f.ox + Sin(T * 0.4 + f.seed) * f.L * 0.8
    ty = sc.y + f.oy + Cos(T * 0.33 + f.seed * 1.7) * f.L * 0.4
    dx = tx - f.x : dy = ty - f.y : d = Sqr(dx * dx + dy * dy) + 0.001
    want = f.cruise * cl(d / (f.L * 2.5), 0.55, 1.7)
  else
    if f.state <> "swim"
      if f.timer < 0 then
        f.state = "swim"
        pickTarget(f)
      end if
    else
      d = Sqr((f.tx - f.x) * (f.tx - f.x) + (f.ty - f.y) * (f.ty - f.y))
      if d < 30 * s or f.timer < 0
        r = Rnd(0)
        if (sh.beh = "hover" and r < 0.7) or (f.home <> invalid and r < 0.4) or r < 0.12
          f.state = "hover" : f.timer = rr(1.5, 5)
        else
          pickTarget(f)
        end if
      end if
    end if
    dx = f.tx - f.x : dy = f.ty - f.y : d = Sqr(dx * dx + dy * dy) + 0.001
    if f.state <> "swim"
      want = f.cruise * 0.08
    else
      want = f.cruise * cl(d / (90 * s) + 0.3, 0, 1)
    end if
    ' organic meander: slowly rotate the desired heading
    wa = Sin(T * 0.31 + f.seed) * 0.3 + Sin(T * 0.11 + f.seed * 2.3) * 0.25
    ca = Cos(wa) : sa = Sin(wa)
    ndx = dx * ca - dy * sa : dy = dx * sa + dy * ca : dx = ndx
  end if
  ' everything flees the shark
  if m.shark <> invalid and m.shark.b.name = b.name
    ex = f.x - m.shark.x : ey = f.y - m.shark.y : dd = Sqr(ex * ex + ey * ey) + 0.001 : R = m.shark.L * 0.9 + 170 * s
    if dd < R
      k = 1 - dd / R
      dx = dx + ex / dd * k * f.cruise * 12 : dy = dy + ey / dd * k * f.cruise * 8
      if want < f.cruise * (1.5 + 2 * k) then want = f.cruise * (1.5 + 2 * k)
      urgent = true
      if f.state <> "swim" then f.state = "swim" : f.timer = 0
    end if
  end if
  ' stay above the reef (look ahead), below the surface
  tp = b.top : nt = tp.Count() - 1
  i = Int((f.x + f.dir * (f.L + 70 * s)) / 16) : if i < 0 then i = 0
  if i > nt then i = nt
  ahead = tp[i]
  i = Int((f.x + f.dir * (f.L * 2.5 + 140 * s)) / 16) : if i < 0 then i = 0
  if i > nt then i = nt
  if tp[i] < ahead then ahead = tp[i]
  i = Int(f.x / 16) : if i < 0 then i = 0
  if i > nt then i = nt
  here = tp[i]
  fl = here : if ahead < fl then fl = ahead
  fl = fl - f.L * 0.4
  if f.y > fl and not f.free
    dy = dy - (f.y - fl) * 7
    if ahead < f.y then want = want * 0.7
  end if
  if f.y < m.H * 0.08 then dy = dy + (m.H * 0.08 - f.y) * 3
  ' kick-and-glide gait
  if sh.gait = "kick" and not urgent and f.state = "swim"
    f.kickT = f.kickT + dt
    kp = f.kickT - Int(f.kickT / f.kickP) * f.kickP
    if kp / f.kickP < 0.38 then want = want * 1.45 else want = want * 0.5
  end if
  ' turning (the sheet has a real head-on turn; mirrored for left -> right)
  if f.turnT < 0
    dl = Sqr(dx * dx + dy * dy) + 0.000001
    ux = dx / dl
    wantDir = f.dir
    if ux < -0.35 then wantDir = -1
    if ux > 0.35 then wantDir = 1
    if wantDir <> f.dir and (f.turnCd <= 0 or urgent) and Abs(dx) > f.L * 0.25 and sh.nT > 0
      f.turnT = 0
      f.turnDur = sh.turn * rr(0.85, 1.2) * 1.6
      if urgent then f.turnDur = sh.turn * 0.85
    end if
  end if
  wantPitch = cl(Atn(dy / (Abs(dx) + f.L * 0.6)), -0.5, 0.5)
  if f.state = "hover" then wantPitch = wantPitch * 0.3
  face = f.dir
  if f.turnT >= 0
    want = want * 0.45 : wantPitch = wantPitch * 0.3
  end if
  pr = 0.8 * dt : if f.school <> invalid then pr = 1.2 * dt
  f.pitch = f.pitch + cl(wantPitch - f.pitch, -pr, pr)
  acc = f.cruise * 1.5 : if urgent then acc = f.cruise * 4
  if want > f.spd
    st = acc * dt : if st > want - f.spd then st = want - f.spd
    f.spd = f.spd + st
    f.thrust = f.thrust + (1 - f.thrust) * dt * 6
  else
    f.spd = f.spd + (want - f.spd) * dt * 0.8
    f.thrust = f.thrust + (0.06 - f.thrust) * dt * 2.5
  end if
  if f.turnT >= 0 and f.thrust < 0.85 then f.thrust = 0.85
  f.cvx = Cos(f.pitch) * f.spd
  f.vy = Sin(f.pitch) * f.spd
  f.drift = 0.0
  if f.state <> "swim"
    f.vy = f.vy + Sin(T * 1.2 + f.seed) * 3 * s
    fl2 = Sin(T * 0.8 + f.seed * 2.3)
    if fl2 > 0 then fl2 = fl2 * fl2 * fl2 * fl2 * fl2 * fl2 * 0.55 else fl2 = 0
    if f.thrust < fl2 then f.thrust = fl2
  end if
  if f.L < 80 * s or f.state <> "swim"
    sw = 5 : if f.state <> "swim" then sw = 9
    f.drift = m.SURGE * sw * s
  end if
  if f.free then hf = m.H - f.L * 0.3 else hf = here - f.L * 0.15
  if f.y > hf then f.y = f.y + (hf - f.y) * dt * 6
  rate = 1.0 : if urgent then rate = 1.4
  f.phr = m.TAU * sh.beat * (0.3 + 0.9 * f.thrust) * rate
end sub

' every display frame: integrate position, tail-beat phase and the turn (cheap; steering runs at 30 Hz)
sub moveFish(f as object, dt as float)
  face = f.dir
  if f.turnT >= 0
    f.turnT = f.turnT + dt / f.turnDur
    if f.turnT >= 1
      f.turnT = -1 : f.dir = -f.dir : face = f.dir
      f.turnCd = rr(1.5, 3.5) : if f.home <> invalid then f.turnCd = rr(0.5, 1.5)
    else
      face = f.dir * Cos(3.14159 * f.turnT)
    end if
  end if
  f.x = f.x + (face * f.cvx + f.drift) * dt
  f.y = f.y + f.vy * dt
  f.ph = f.ph + f.phr * dt
  if f.ph > m.TAU then f.ph = f.ph - m.TAU
end sub

sub drawFish(f as object, camL as float)
  s = f.spr : sh = f.sh
  sx = f.x - camL
  vis = sx > -f.L * 1.5 and sx < m.W + f.L * 1.5
  if vis <> s.vis
    s.vis = vis
    s.g.visible = vis
  end if
  if not vis
    if f.shd <> invalid
      if f.shdOn then f.shd.visible = false : f.shdOn = false
    end if
    return
  end if
  setFishFrame(s, sh, fishFrame(f))
  if f.shd <> invalid then fishShadow(f)
  if f.turnT >= 0 then rot = 0.0 else rot = cl(-f.pitch * f.dir, -0.3, 0.3)
  if Abs(rot - s.rot) > 0.01
    s.rot = rot
    s.g.rotation = rot
  end if
  if f.DoesExist("zA")
    z = 1 + f.zA * Sin(m.T * f.zF + f.zP)
    if Abs(z - f.zk) > 0.004
      f.zk = z : s.g.scale = [f.k * z, f.k * z]
      t = Int((z - (1 - f.zA)) / (2 * f.zA) * 4) : if t < 0 then t = 0
      if t > 3 then t = 3
      if t <> f.zt then f.zt = t : s.p.blendColor = m.depthTint[t]
    end if
  end if
  s.g.translation = [f.x - s.ax, f.y - s.ay]
end sub

' the shadow a fish (or the shark, a turtle, a ray) casts on the reef, as the browser draws it: darker & tighter close
' to the reef, fading out by ~460 px above it, offset as if the sun were high and a little to one side, only when the
' sun is out. It must only ever fall on the reef or sand, never on the water behind it: so its visible top edge is put
' at the lowest point of the reef surface across its whole width, it fades where the ground under it is very uneven,
' and it's hidden if it would overlap an opening in the reef (arch, cave mouth).
sub fishShadow(f as object)
  b = f.b : s = b.scale
  h = topAtL(b, f.x + 40 * s) - f.y : maxH = 460 * s
  sunK = cl((m.SUN - 0.3) / 0.5, 0, 1)
  if h < 0 or h > maxH or sunK < 0.05
    shadowOff(f) : return
  end if
  t = h / maxH
  if not f.shdOn or (m.ticks + f.slot) mod 2 = 0
    zk = 1.0 : if f.DoesExist("zk") then zk = f.zk
    f.shw = f.L * zk * (1.0 + t * 1.1) : f.sht = t
  end if
  w = f.shw : hh = w * 0.28 : cx = f.x + h * 0.18
  ' reef surface under the visible part of the shadow (the texture has faded out beyond ~80% of its radius)
  lo = -1.0e9 : hi = 1.0e9
  for i = -2 to 2
    y = topAtL(b, cx + i * w * 0.2)
    if y > lo then lo = y
    if y < hi then hi = y
  end for
  cy = lo + hh * 0.4
  if cy > m.H then shadowOff(f) : return
  fade = 1.0 : d = lo - hi
  if d > hh * 1.2 then fade = cl(1 - (d - hh * 1.2) / (hh * 2), 0, 1)
  if fade > 0 and b.DoesExist("voids")
    x0 = cx - w * 0.42 : x1 = cx + w * 0.42 : y0 = cy - hh * 0.4 : y1 = cy + hh * 0.4
    for each v in b.voids
      if x1 > v[0] and x0 < v[2] and y1 > v[1] and y0 < v[3] then fade = 0
    end for
  end if
  if fade <= 0.02 then shadowOff(f) : return
  p = f.shd
  if not f.shdOn or (m.ticks + f.slot) mod 2 = 0
    p.width = w : p.height = hh
    p.opacity = 0.75 * (1 - f.sht) * (1 - f.sht) * sunK * fade
  end if
  p.translation = [cx - w / 2, cy - hh / 2]
  if not f.shdOn then p.visible = true : f.shdOn = true
end sub

sub shadowOff(f as object)
  if f.shdOn then f.shd.visible = false : f.shdOn = false
end sub

' a shadow Poster for a visitor (shark, turtle, ray) in the near reef, when the look has fish shadows
sub addShadow(o as object)
  o.shd = invalid : o.shdOn = false : o.slot = 0
  if m.look.DoesExist("fishShadows") and o.b.name = "near"
    if m.look.fishShadows
      o.shd = o.b.under.createChild("Poster")
      o.shd.uri = img("fish_shadow.png") : o.shd.visible = false
    end if
  end if
end sub

' ---------------------------------------------------------------------------- visitors: shark, turtles & rays, jellies
function camLeft(par as float) as float
  return 100 + m.camx * par
end function

sub spawnShark()
  if m.shark <> invalid then return
  sh = m.meta.fish.shark
  if sh = invalid then return
  b = m.bands[1] : if Rnd(0) < 0.4 then b = m.bands[0]
  dir = 1 : if Rnd(0) < 0.5 then dir = -1
  sz = [0.85, 1.1] : if m.look.DoesExist("sharkSz") then sz = m.look.sharkSz
  L = sh.L * rr(sz[0], sz[1]) * b.scale
  cL = camLeft(b.par)
  if dir > 0 then x = cL - L * 0.8 else x = cL + m.W + L * 0.8
  y = rr(m.H * 0.25, m.H * 0.48)
  f = {sh: sh, b: b, x: x, y: y, baseY: y, L: L, k: L / sh.bakedL, dir: dir, spd: sh.speed * b.scale * rr(0.9, 1.1), ph: 0.0, pitch: 0.0, vy: 0.0, seed: rr(0, 100)}
  op = 1.0 : if b.blend <> invalid then op = 0.9
  f.turnT = -1.0
  f.blend = m.look.DoesExist("sharkBlend")
  if f.blend then f.blend = m.look.sharkBlend
  if f.blend then f.spr = newBlendSheet(b.life, sh, b.blend, op) else f.spr = newFishSprite(b.life, sh, b.blend, op)
  f.spr.g.scale = [f.k, f.k]
  addShadow(f)
  m.shark = f
end sub

sub updShark(dt as float)
  f = m.shark : b = f.b : s = b.scale
  ty = f.baseY + Sin(m.T * 0.06 + f.seed) * 70 * s + Sin(m.T * 0.017 + f.seed * 3) * 40 * s
  a1 = topAt(b, f.x + f.dir * f.L * 0.8) : a2 = topAt(b, f.x + f.dir * f.L * 1.6)
  ahead = a1 : if a2 < ahead then ahead = a2
  if ty > ahead - f.L * 0.25 then ty = ahead - f.L * 0.25
  if ty < m.H * 0.2 then ty = m.H * 0.2
  f.vy = f.vy + (cl((ty - f.y) * 0.2, -9 * s, 9 * s) - f.vy) * cl(dt * 0.6, 0, 1)
  f.x = f.x + f.dir * f.spd * dt : f.y = f.y + f.vy * dt
  f.pitch = f.pitch + (cl(Atn(f.vy / f.spd) * 0.6, -0.06, 0.06) - f.pitch) * cl(dt * 0.6, 0, 1)
  f.ph = f.ph + m.TAU * f.sh.beat * 0.85 * dt
  if f.ph > m.TAU then f.ph = f.ph - m.TAU
  sx = f.x - camLeft(b.par)
  if sx < -f.L * 2 - 400 or sx > m.W + f.L * 2 + 400
    b.life.removeChild(f.spr.g)
    if f.shd <> invalid then b.under.removeChild(f.shd)
    m.shark = invalid
    return
  end if
  if f.blend
    ' cross-fade between neighbouring tail frames (two windows onto the same sheet: no extra texture memory)
    fpos = f.ph / m.TAU * f.sh.nS : fr = Int(fpos) : if fr >= f.sh.nS then fr = f.sh.nS - 1
    base = 0 : if f.dir < 0 then base = f.sh.nS
    setSheetBlend(f.spr, f.sh, fr + base, (fr + 1) mod f.sh.nS + base, fpos - fr)
  else
    setFishFrame(f.spr, f.sh, fishFrame(f))
  end if
  if f.shd <> invalid then fishShadow(f)
  f.spr.g.rotation = cl(-f.pitch * f.dir, -0.07, 0.07)
  f.spr.g.translation = [f.x - f.spr.ax, f.y - f.spr.ay]
end sub

sub spawnGlider()
  keys = []
  for each k in m.meta.gliders
    keys.Push(k)
  end for
  if keys.Count() = 0 then return
  key = keys[Int(Rnd(0) * keys.Count())]
  gm = m.meta.gliders[key]
  b = m.bands[1] : if Rnd(0) < 0.4 then b = m.bands[0]
  dir = 1 : if Rnd(0) < 0.5 then dir = -1
  if gm.kind = "turtle" then L = rr(230, 300) else L = rr(260, 380)
  L = L * b.scale
  cL = camLeft(b.par)
  if dir > 0 then x = cL - L else x = cL + m.W + L
  v = rr(38, 55) : if gm.kind = "turtle" then v = rr(22, 32)
  g = {gm: gm, b: b, x: x, y: rr(m.H * 0.18, m.H * 0.45), dir: dir, L: L, k: L / gm.L, v: v * b.scale, ph: rr(0, 6.28), vy: 0.0, ty: 0.0}
  g.ty = g.y
  op = 1.0 : if b.blend <> invalid then op = 0.9
  g.base = dirBase(gm, dir)
  g.spr = newSprite(b.life, gm, b.blend, g.base, g.base + gm.half - 1, op)
  g.cy = gm.fh / 2 : if gm.DoesExist("cy") then g.cy = gm.cy
  g.spr.g.scaleRotateCenter = [gm.fw / 2, g.cy]
  g.spr.g.scale = [g.k, g.k]
  addShadow(g)
  m.gliders.Push(g)
end sub

sub spawnJellies()
  keys = []
  for each k in m.meta.jellies
    keys.Push(k)
  end for
  if keys.Count() = 0 then return
  ' at most 6 at a time: they rise only a few px/s, so uncapped they piled up into the dozens over a few minutes (each
  ' one loading a new frame several times a second), which is what made the screensaver stutter more the longer it ran
  if m.jellies.Count() >= 4 then return
  b = m.bands[1] : if Rnd(0) < 0.6 then b = m.bands[0]
  x0 = camLeft(b.par) + rr(150, m.W - 150)
  n = Int(rr(1, 4.99)) : if n > 6 - m.jellies.Count() then n = 6 - m.jellies.Count()
  for i = 1 to n
    key = keys[Int(Rnd(0) * keys.Count())]
    jm = m.meta.jellies[key]
    r = rr(18, 38) : if key = "jelly_gold" then r = r * 0.8
    j = {jm: jm, b: b, x: x0 + rr(-150, 150) * b.scale, y: m.H + rr(40, 250) * b.scale, k: r * b.scale / jm.r, ph: rr(0, 6.28), vx: rr(-8, 8) * b.scale, life: rr(150, 240), op: 1.0, vis: true}
    jop = 0.9
    if m.look.DoesExist("jellyOp") then jop = m.look.jellyOp
    j.op = jop
    j.spr = newSprite(b.life, jm, b.blend, 0, jm.n - 1, jop)
    j.spr.g.scale = [j.k, j.k]
    m.jellies.Push(j)
  end for
end sub

' ---------------------------------------------------------------------------- swaying corals & anemones
sub addSway(b as object, bm as object)
  b.sway = []
  if bm.sway = invalid then return
  for each it in bm.sway
    p = b.swayG.createChild("Poster")
    p.uri = img(it.uri) : p.width = it.w : p.height = it.h
    m.wait.Push(p)
    p.translation = [it.x - it.w / 2, it.y - it.h]
    p.scaleRotateCenter = [it.w / 2, it.h]
    b.sway.Push({p: p, x: it.x, w: it.w, amp: it.amp, ph: it.ph})
  end for
end sub

sub updSway(b as object, camL as float)
  T = m.T
  for each it in b.sway
    sx = it.x - camL
    if sx > -it.w and sx < m.W + it.w
      ' rooted at the base, the top follows the surge (same terms as the browser's strip warp, as a rotation)
      a = ((Sin(T * 0.7 + it.ph) * 0.8 + Sin(T * 1.7 + it.ph * 2) * 0.2) * 0.6 + m.SURGE) * it.amp * 0.8
      it.p.rotation = -a
    end if
  end for
end sub

' ---------------------------------------------------------------------------- moray eels in their burrows
sub addEels(b as object, bm as object)
  b.eels = []
  if bm.eels = invalid then return
  for each em in bm.eels
    sp = newSprite(b.under, em, invalid, 0, em.n - 1, 1.0)
    sp.g.translation = [em.x - em.ax, em.y - em.ay]
    sp.g.scaleRotateCenter = [em.ax, em.ay]
    b.eels.Push({em: em, spr: sp, ext: 0.1, target: 0.3, timer: rr(2, 6), ph: rr(0, 6.28)})
  end for
end sub

sub updEels(b as object, dt as float)
  targets = [0.12, 0.25, 0.35, 0.5, 0.65, 0.8, 0.95]
  for each e in b.eels
    e.timer = e.timer - dt : e.ph = e.ph + dt
    if e.timer < 0 then e.target = targets[Int(Rnd(0) * 7)] : e.timer = rr(4, 12)
    tg = e.target
    if m.shark <> invalid and m.shark.b.name = b.name
      if Abs(m.shark.x - e.em.x) < m.shark.L then tg = 0.08
    end if
    e.ext = e.ext + (tg - e.ext) * cl(dt * 0.7, 0, 1)
    fpos = cl((e.ext - 0.06) / 0.9 * (e.em.n - 1), 0, e.em.n - 1)
    fr = Int(fpos) : nx = fr + 1 : if nx > e.em.n - 1 then nx = e.em.n - 1
    setBlend(e.spr, e.em, fr, nx, fpos - fr)
    e.spr.g.rotation = -Sin(e.ph * 0.35) * 0.08 * e.ext
  end for
end sub

' ---------------------------------------------------------------------------- crabs, hermit crabs, lobster, shrimp on the sand
function canWalk(b as object, x as float) as boolean
  i = Int(x / 16)
  if i < 0 or i >= b.walk.Count() then return false
  return b.walk[i]
end function

sub addCrawler(b as object)
  w8 = {crab_a: 3, crab_b: 3, hermit_a: 2, lobster_a: 1, shrimp_a: 1}
  ks = {}
  for each k in w8
    if m.meta.crawlers[k] <> invalid then ks[k] = w8[k]
  end for
  if ks.Count() = 0 then return
  key = wpick(ks) : cm = m.meta.crawlers[key]
  x = -1.0
  for k = 1 to 80
    t = rr(150, b.width - 150)
    if canWalk(b, t) then x = t : exit for
  end for
  if x < 0 then return
  s = b.scale
  c = {cm: cm, b: b, x: x, fy: rr(b.floor[0], b.floor[1]), dir: 1, state: "pause", timer: rr(0, 4), speed: 0.0, ph: rr(0, 6.28), turnCd: 0.0, fr: -1}
  if Rnd(0) < 0.5 then c.dir = -1
  c.k = rr(cm.wr[0], cm.wr[1]) * s / cm.w
  c.vmax = 3 * s
  if cm.kind = "crab" then c.vmax = rr(28, 36) * s
  if cm.kind = "hermit" then c.vmax = 8 * s
  if cm.kind = "lobster" then c.vmax = 6 * s
  c.spr = newSprite(b.under, cm, invalid, 0, cm.n - 1, 1.0)
  ' steady contact shadow underneath the cross-faded frames (in the frames it would pulse with every step)
  if cm.DoesExist("shadow")
    sd = CreateObject("roSGNode", "Poster")
    sd.uri = img("cr_shadow.png")
    sd.width = cm.shadow[2] * 2 : sd.height = cm.shadow[3] * 2
    sd.translation = [cm.shadow[0] - cm.shadow[2], cm.shadow[1] - cm.shadow[3]]
    c.spr.g.insertChild(sd, 0)
  end if
  c.spr.g.scaleRotateCenter = [cm.fw / 2, cm.ay]
  c.spr.g.scale = [c.k, c.k]
  b.crawlers.Push(c)
end sub

sub updCrawlers(b as object, dt as float, camL as float)
  for each c in b.crawlers
    s = b.scale : cm = c.cm
    c.timer = c.timer - dt : c.turnCd = c.turnCd - dt
    scared = false
    if m.shark <> invalid and m.shark.b.name = b.name
      if Abs(m.shark.x - c.x) < m.shark.L then scared = true
    end if
    if c.timer < 0
      if c.state = "walk" or scared
        c.state = "pause" : c.timer = rr(1, 8) : if cm.kind = "crab" then c.timer = rr(1, 4)
      else
        c.state = "walk" : c.timer = rr(2, 6) : if cm.kind = "crab" then c.timer = rr(0.8, 3)
        if Rnd(0) < 0.4 and c.turnCd <= 0 then c.dir = -c.dir : c.turnCd = rr(3, 6)
      end if
    end if
    want = 0.0 : if c.state = "walk" and not scared then want = c.vmax
    rate = 2 : if cm.kind = "crab" then rate = 8
    c.speed = c.speed + (want - c.speed) * cl(dt * rate, 0, 1)
    nx = c.x + c.dir * c.speed * dt
    if not canWalk(b, nx + c.dir * cm.w * c.k * 0.3)
      if c.turnCd <= 0 then c.dir = -c.dir : c.turnCd = rr(3, 6)
      c.speed = 0 : c.state = "pause" : c.timer = rr(1, 2.5)
    else
      c.x = nx
    end if
    k2 = 1.2 : if cm.kind = "crab" then k2 = 2.2
    c.ph = c.ph + dt * (1 + c.speed / (4 * s)) * k2
    sx = c.x - camL
    vis = sx > -150 and sx < m.W + 150
    if vis <> c.spr.vis then c.spr.vis = vis : c.spr.g.visible = vis
    if vis
      ' walking legs while moving, claws picking at the bottom while paused
      db = dirBase(cm, c.dir)
      if c.speed > 1 * s
        per = m.TAU / 2.2 : q = c.ph - Int(c.ph / per) * per
        fpos = q / per * cm.nW : fr = Int(fpos) : nx = (fr + 1) mod cm.nW
      else
        per = m.TAU / 2.3 : q = m.T - Int(m.T / per) * per
        fpos = q / per * cm.nP : fr = Int(fpos) : nx = cm.nW + (fr + 1) mod cm.nP : fr = cm.nW + fr
      end if
      setBlend(c.spr, cm, fr + db, nx + db, fpos - Int(fpos))
      i = Int(c.x / 16) : if i < 0 then i = 0
      if i > b.top.Count() - 1 then i = b.top.Count() - 1
      y = b.top[i] + 4 * s : if y < c.fy then y = c.fy
      if y > m.H - 6 * s then y = m.H - 6 * s
      c.spr.g.translation = [c.x - cm.fw / 2, y - cm.ay]
    end if
  end for
end sub

' ---------------------------------------------------------------------------- octopus: emerges, rests (breathing), crawls in reach-and-pull strokes, hides
sub octoPlace(o as object)
  b = o.b
  for k = 1 to 60
    x = rr(200, b.width - 200) : i = Int(x / 16)
    if i < Len(b.octoOk)
      if Mid(b.octoOk, i + 1, 1) = "1" then o.x = x : return
    end if
  end for
  o.x = rr(200, b.width - 200)
end sub

sub addOcto(b as object)
  om = m.meta.octo : s = b.scale
  o = {om: om, b: b, x: 0.0, off: rr(0, 120) * s, dir: 1, state: "emerge", t: 0.0, dur: 0.0, cyc: 0.0, fr: -1, vis: 0.0}
  if Rnd(0) < 0.5 then o.dir = -1
  o.k = rr(190, 250) * s / om.w
  octoPlace(o)
  o.spr = newSprite(b.under, om, invalid, 0, om.n - 1, 0.0)
  setFrame(o.spr, om, om.nC)
  o.spr.g.scaleRotateCenter = [om.fw / 2, om.ay]
  o.spr.g.scale = [o.k, o.k]
  b.octo = o
end sub

sub updOcto(b as object, dt as float, camL as float)
  o = b.octo : om = o.om : s = b.scale
  o.t = o.t + dt
  threat = false
  if m.shark <> invalid and m.shark.b.name = b.name
    if Abs(m.shark.x - o.x) < m.shark.L * 1.1 then threat = true
  end if
  if threat and (o.state = "crawl" or o.state = "rest") then o.state = "hide" : o.t = 0
  if o.state = "emerge"
    o.vis = cl(o.t / 3.2 * 1.6, 0, 1)
    if o.t > 3.2 then o.state = "rest" : o.t = 0 : o.dur = rr(2, 5)
  else if o.state = "rest"
    if o.t > o.dur
      r = Rnd(0)
      if r < 0.65
        o.state = "crawl" : o.t = 0 : o.dur = rr(5, 12) : o.cyc = 0
        if Rnd(0) < 0.4 then o.dir = -o.dir
      else if r < 0.85
        o.t = 0 : o.dur = rr(3, 7)
      else
        o.state = "hide" : o.t = 0
      end if
    end if
  else if o.state = "crawl"
    if o.t > o.dur
      o.state = "rest" : o.t = 0 : o.dur = rr(4, 12)
    else
      o.cyc = o.cyc + dt * m.TAU / 2.6
      if o.cyc > m.TAU then o.cyc = o.cyc - m.TAU
      pull = -Sin(o.cyc) : if pull < 0 then pull = 0
      nx = o.x + o.dir * pull * 30 * s * dt
      i = Int(nx / 16) : ok = false
      if i >= 0 and i < Len(o.b.octoOk) then ok = Mid(o.b.octoOk, i + 1, 1) = "1"
      if ok then o.x = nx else o.dir = -o.dir : o.state = "rest" : o.t = 0 : o.dur = rr(2, 5)
    end if
  else if o.state = "hide"
    o.vis = 1 - cl((o.t / 2 - 0.45) / 0.55, 0, 1)
    if o.t > 2 then o.state = "hidden" : o.t = 0 : o.dur = rr(18, 45)
  else if o.state = "hidden"
    o.vis = 0
    if o.t > o.dur and not threat then octoPlace(o) : o.state = "emerge" : o.t = 0
  end if
  sx = o.x - camL
  show = o.vis > 0.02 and sx > -300 and sx < m.W + 300
  if show <> o.spr.vis then o.spr.vis = show : o.spr.g.visible = show
  if not show then return
  if o.state = "crawl"
    fpos = o.cyc / m.TAU * om.nC : fr = Int(fpos) : nx = (fr + 1) mod om.nC
    if fr >= om.nC then fr = om.nC - 1
  else
    ' resting: breathing / idle arm curl, played forwards then backwards (ping-pong, no loop seam)
    q = m.T / 2.4 : q = q - Int(q / 2) * 2
    if q < 1 then u = q else u = 2 - q
    fpos = u * (om.nR - 1) : fr = Int(fpos) : nx = fr + 1 : if nx > om.nR - 1 then nx = om.nR - 1
    fr = om.nC + fr : nx = om.nC + nx : fpos = fpos + om.nC
  end if
  setBlend(o.spr, om, fr, nx, fpos - Int(fpos))
  if Abs(o.spr.op - o.vis) > 0.01 then setSpriteOpacity(o.spr, o.vis)
  i = Int(o.x / 16) : if i < 0 then i = 0
  if i > b.top.Count() - 1 then i = b.top.Count() - 1
  y = b.top[i] + o.off : if y > m.H + 10 then y = m.H + 10
  o.spr.g.translation = [o.x - om.fw / 2, y - om.ay]
end sub

' ---------------------------------------------------------------------------- sun glints on the treasure & glass
sub addGlints(b as object, bm as object)
  b.glints = []
  if bm.glints = invalid then return
  d = 30 * b.scale
  for each g in bm.glints
    p = b.life.createChild("Poster")
    p.uri = img(m.meta.fx.glint.uri) : p.width = d : p.height = d
    p.translation = [g[0] - d / 2, g[1] - d / 2] : p.opacity = 0
    b.glints.Push({p: p, x: g[0], t: rr(0, 6), f: 0.0})
  end for
end sub

sub updGlints(b as object, dt as float)
  sun = cl((m.SUN - 0.5) / 0.5, 0, 1) * (0.5 + 0.5 * m.DAY)
  for each g in b.glints
    g.t = g.t - dt
    if g.t < 0 then g.f = 1 : g.t = rr(1.5, 7)
    if g.f > 0
      g.f = g.f - dt * 2.2 : if g.f < 0 then g.f = 0
      g.p.opacity = g.f * g.f * sun
    end if
  end for
end sub

' ---------------------------------------------------------------------------- bubbles
sub updBubbles(b as object, dt as float, camL as float)
  s = b.scale
  for each e in b.emit
    e.t = e.t - dt
    if e.t < 0 and e.on <= 0
      e.on = rr(e.burst[0], e.burst[1]) : e.t = rr(e.gap[0], e.gap[1])
    end if
    if e.on > 0
      e.on = e.on - dt : e.acc = e.acc - dt
      if e.acc < 0 and Abs(e.x - camL - m.W / 2) < m.W
        if e.DoesExist("rate") then e.acc = rr(e.rate[0], e.rate[1]) else e.acc = rr(0.04, 0.18)
        if b.pool.Count() > 0 then p = b.pool.Pop() else p = b.life.createChild("Poster") : p.uri = img(m.meta.fx.bubble.uri)
        ' size & place it before it's shown: a fresh Poster would otherwise draw at the sprite's native 64 px
        ' (or a reused one at its old size) until the next resize tick
        bb = {x: e.x + rr(-4, 4), y: e.y, r: rr(1.5, 6) * s, ph: rr(0, 6.28), p: p}
        p.width = bb.r * 2 : p.height = bb.r * 2
        p.translation = [bb.x - bb.r, bb.y - bb.r]
        p.visible = true
        b.bubbles.Push(bb)
      end if
    end if
  end for
  keep = []
  for each bb in b.bubbles
    bb.y = bb.y - (45 + bb.r * 9) * s * dt
    bb.x = bb.x + (m.SURGE * 10 + Sin(m.T * 3 + bb.ph) * 14) * s * dt
    bb.r = bb.r * (1 + 0.04 * dt)
    if bb.y < -20
      bb.p.visible = false
      b.pool.Push(bb.p)
    else
      ' size & wobble only every 4th tick (each field set costs render-thread time)
      if (m.ticks + Int(bb.ph * 10)) mod 4 = 0
        wb = 0.0
        if bb.r > 2.5 * s then wb = Sin(m.T * 15 + bb.ph) * 0.12
        d = bb.r * 2
        bb.p.width = d * (1 + wb) : bb.p.height = d * (1 - wb)
      end if
      bb.p.translation = [bb.x - bb.r, bb.y - bb.r]
      keep.Push(bb)
    end if
  end for
  b.bubbles = keep
end sub

' ---------------------------------------------------------------------------- frame
sub onTick()
  rawMs = m.clock.TotalMilliseconds()
  dt = rawMs / 1000.0
  m.clock.Mark()
  ' stutter diagnostics: worst gap between ticks & how many ran long (a steady 30 Hz is ~33 ms); a long one is logged
  ' at once with what was going on, so hitches can be matched to their cause
  if rawMs > m.hMax then m.hMax = rawMs
  if rawMs > 45 then m.hN = m.hN + 1
  if rawMs > 70 and m.T > 5
    shk = 0 : if m.shark <> invalid then shk = 1
    print "reef: HITCH "; rawMs; " ms (gliders "; m.gliders.Count(); ", jellies "; m.jellies.Count(); ", shark "; shk; ", fade "; m.fadeDir; ")"
  end if
  if dt > 0.1 then dt = 0.1
  m.work.Mark()
  m.T = m.T + dt
  T = m.T
  m.SURGE = Sin(T * m.TAU / 7.5) * 0.7 + Sin(T * m.TAU / 3.1 + 1) * 0.3
  c = Sin(T * m.TAU / 95 + 0.7) * 0.55 + Sin(T * m.TAU / 37 + 2.1) * 0.3 + Sin(T * m.TAU / 211) * 0.15
  sg = 1 : if c < 0 then sg = -1
  m.SUN = cl(0.78 + 0.22 * sg * (Abs(c) ^ 0.6) * 1.3, 0.4, 1)
  m.DAY = 0.5 + 0.5 * Cos(T * m.TAU / 2400)
  Tp = T * m.look.panSpeed
  u = 0.7 * Sin(Tp * m.TAU / 160 + 1.3) + 0.3 * Sin(Tp * m.TAU / 71 + 0.4)
  m.camx = m.PAN / 2 + m.PAN / 2 * u
  ' reef change: fade out, swap variant, fade in
  m.regenAge = m.regenAge + dt
  if m.fadeDir = 0 and m.regenAge > m.regenEvery then m.fadeDir = 1
  if m.fadeDir = 1
    m.fade = m.fade + dt / 4
    if m.fade >= 1
      m.fade = 1 : m.variant = (m.variant + 1) mod m.meta.variants.Count()
      m.wait = []
      loadVariant(m.variant)
      m.fadeDir = 2 : m.waitT = 0 : m.regenAge = 0 : m.fadeInRate = 5
    end if
  else if m.fadeDir = 2
    ' covered: reveal once every tracked image reports ready (or failed), or after 12 s whatever happens
    m.waitT = m.waitT + dt
    if m.ticks mod 3 = 0
      pending = []
      for each p in m.wait
        st = p.loadStatus
        if st <> "ready" and st <> "failed" then pending.Push(p)
      end for
      m.wait = pending
    end if
    if m.wait.Count() = 0 or m.waitT > 12
      print "reef: revealed after "; Int(m.waitT * 1000); " ms ("; m.wait.Count(); " images still loading)"
      m.wait = [] : m.fadeDir = -1
    end if
  else if m.fadeDir = -1
    m.fade = m.fade - dt / m.fadeInRate
    if m.fade <= 0 then m.fade = 0 : m.fadeDir = 0
  end if
  m.fadeR.opacity = m.fade
  m.fadeR.visible = m.fade > 0.003
  ' parallax
  m.farG.translation = [-camLeft(m.farPar), 0]
  if m.caus <> invalid
    cN = camLeft(1.0)
    for each L in m.caus
      v = cN + T * L.vx : off = v - Int(v / L.per) * L.per
      yy = L.y0 + Sin(T * L.wf + L.ph) * L.wa
      for i = 0 to L.ps.Count() - 1
        L.ps[i].translation = [i * L.w - off, yy]
      end for
      ' brighter when the sun is out (every 6th tick: each field set costs render-thread time)
      if m.ticks mod 6 = 0
        op = L.a * (0.45 + 0.55 * m.SUN * m.SUN)
        for each p in L.ps
          p.opacity = op
        end for
      end if
    end for
  end if
  m.fgG.translation = [m.fg.x0 - m.camx * m.fg.par, m.fg.y]
  nFish = 0
  for each b in m.bands
    camL = camLeft(b.par)
    b.grp.translation = [-camL, 0]
    for each sc in b.schools
      updSchool(sc, dt)
    end for
    ' fish out of view are simulated at a third of the rate (with the time they skipped): half the CPU for the same behaviour
    ' steering every tick for fish in view (a third of the rate out of view); motion & animation every tick
    for each f in b.fish
      f.acc = f.acc + dt
      if f.spr.vis then due = true else due = (m.ticks + f.slot) mod 3 = 0
      if due
        dtf = f.acc : if dtf > 0.15 then dtf = 0.15
        f.acc = 0
        updFish(f, dtf)
      end if
      moveFish(f, dt)
      drawFish(f, camL)
    end for
    nFish = nFish + b.fish.Count()
    updBubbles(b, dt, camL)
    updEels(b, dt)
    if b.crawlers <> invalid then updCrawlers(b, dt, camL)
    if b.octo <> invalid then updOcto(b, dt, camL)
    if m.ticks mod 2 = 0
      updSway(b, camL)
      updGlints(b, dt * 2)
    end if
  end for
  if m.shark <> invalid then updShark(dt)
  ' turtles & rays
  keep = []
  for each g in m.gliders
    b = g.b
    g.x = g.x + g.v * g.dir * dt
    g.ph = g.ph + dt * 1.08
    if g.ph > m.TAU then g.ph = g.ph - m.TAU
    if Rnd(0) < dt * 0.1 then g.ty = cl(g.y + rr(-120, 120) * b.scale, m.H * 0.12, m.H * 0.55)
    g.vy = g.vy + ((g.ty - g.y) * 0.05 - g.vy) * dt
    g.y = g.y + g.vy * dt + Sin(g.ph * 0.5) * 4 * b.scale * dt
    sx = g.x - camLeft(b.par)
    if sx < -g.L * 2 or sx > m.W + g.L * 2
      b.life.removeChild(g.spr.g)
      if g.shd <> invalid then b.under.removeChild(g.shd)
    else
      if g.shd <> invalid then fishShadow(g)
      fpos = g.ph / m.TAU * g.gm.half : fr = Int(fpos) : if fr >= g.gm.half then fr = g.gm.half - 1
      setBlend(g.spr, g.gm, fr + g.base, (fr + 1) mod g.gm.half + g.base, fpos - fr)
      g.spr.g.rotation = Sin(g.ph * 0.5) * 0.035
      g.spr.g.translation = [g.x - g.gm.fw / 2, g.y - g.cy]
      keep.Push(g)
    end if
  end for
  m.gliders = keep
  ' jellies: thrust in step with the bell's stroke
  keep = []
  for each j in m.jellies
    j.ph = j.ph + dt * 1.7
    if j.ph > m.TAU then j.ph = j.ph - m.TAU
    fpos = j.ph / m.TAU * j.jm.n : fr = Int(fpos) : if fr >= j.jm.n then fr = j.jm.n - 1
    nx = (fr + 1) mod j.jm.n : a = fpos - fr
    j.y = j.y - ((j.jm.thrust[fr] * (1 - a) + j.jm.thrust[nx] * a) * 50 - 7) * j.b.scale * dt
    j.x = j.x + (j.vx + m.SURGE * 7 * j.b.scale) * dt
    j.life = j.life - dt
    sx = j.x - camLeft(j.b.par)
    if j.y < -300 or j.life < -3 or sx < -m.W or sx > m.W * 2
      j.b.life.removeChild(j.spr.g)
    else
      ' off screen: hidden and not animated (no frame loads)
      vis = sx > -200 and sx < m.W + 200
      if vis <> j.vis then j.vis = vis : j.spr.g.visible = vis
      if vis
        ' at the end of its time it fades out over 3 s
        if j.life < 0 then setSpriteOpacity(j.spr, j.op * cl(1 + j.life / 3, 0, 1))
        setBlend(j.spr, j.jm, fr, nx, a)
        j.spr.g.translation = [j.x - j.jm.fw / 2, j.y - j.jm.fh * 0.35]
      end if
      keep.Push(j)
    end if
  end for
  m.jellies = keep
  ' events
  m.ev.shark = m.ev.shark - dt
  ' one big visitor at a time: measured on the TV, a shark and a turtle/ray on screen together (or two turtles/rays)
  ' push the render past 33 ms for a few frames in every second (a visible stutter); each on its own is smooth.
  ' A visitor that's due while another is passing waits for it to leave.
  big = m.gliders.Count() : if m.shark <> invalid then big = big + 1
  if m.ev.shark < 0
    if big = 0
      spawnShark() : m.ev.shark = rr(70, 160) : print "reef: event shark"
      big = big + 1
    else
      m.ev.shark = rr(8, 15)
    end if
  end if
  m.ev.glider = m.ev.glider - dt
  if m.ev.glider < 0
    if big = 0
      spawnGlider() : m.ev.glider = rr(45, 100) : print "reef: event glider"
    else
      m.ev.glider = rr(8, 15)
    end if
  end if
  m.ev.jelly = m.ev.jelly - dt
  if m.ev.jelly < 0 then spawnJellies() : m.ev.jelly = rr(20, 50) : print "reef: event jellies "; m.jellies.Count()
  ' light: rays pulse and drift (every other tick is plenty)
  m.ticks = m.ticks + 1
  if m.ticks mod 2 = 0
    span = m.W + m.PAN * 0.2 + 600
    lit = m.SUN * m.SUN * (0.55 + 0.45 * m.DAY)
    for each r in m.rays
      x = r.x - m.camx * 0.2 + T * r.dr
      x = x + 300 : x = x - Int(x / span) * span - 300
      I = r.a * (0.5 + 0.5 * Sin(T * r.sp * m.TAU + r.ph)) * (0.8 + 0.2 * Sin(T * 1.7 + r.ph * 3))
      r.p.opacity = cl(I * 3.4 * lit, 0, 1)
      r.p.translation = [x - r.w / 2, 0]
    end for
    ox = m.camx * 0.15 + T * 22 : ox = ox - Int(ox / 1024) * 1024
    m.surfG.translation = [-ox, 0]
    for each mo in m.motes
      x = mo.x + (mo.vx * T + m.SURGE * 3 * mo.z) - m.camx * mo.z * 0.5 : x = x - Int(x / 1940) * 1940 - 10
      y = mo.y + mo.vy * T + Sin(T * 0.5 + mo.x * 0.01) * 6 : y = y - Int(y / 1100) * 1100 - 10
      mo.p.translation = [x, y]
    end for
    dm = (1 - m.SUN) * 0.22 + (1 - m.DAY) * 0.16
    m.dim.opacity = dm
    m.dim.visible = dm > 0.01
  end if
  ' stats on the debug console (telnet <tv> 8085) and the HUD (* key)
  m.workMs = m.workMs + m.work.TotalMilliseconds()
  m.statT = m.statT + dt
  if m.statT >= 5
    nJv = 0 : nSh = 0
    for each j in m.jellies
      if j.vis then nJv = nJv + 1
    end for
    if m.shark <> invalid then nSh = 1
    nShd = 0
    for each b in m.bands
      for each f in b.fish
        if f.shdOn = true then nShd = nShd + 1
      end for
    end for
    msg = "reef: " + Str(Int(m.ticks / m.statT * 10) / 10) + " ticks/s, sim " + Str(Int(m.workMs / m.ticks * 10) / 10) + " ms/tick, fish " + Str(nFish) + ", shadows " + Str(nShd) + ", variant " + Str(m.variant) + ", worst" + Str(m.hMax) + " ms, long ticks" + Str(m.hN) + " | gl" + Str(m.gliders.Count()) + " jv" + Str(nJv) + " sh" + Str(nSh)
    print msg
    m.hud.text = msg
    m.statT = 0 : m.ticks = 0 : m.workMs = 0 : m.hMax = 0 : m.hN = 0
  end if
end sub

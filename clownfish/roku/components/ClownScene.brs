' ============================================================================================
' Clownfish: a close-up of clownfish weaving through a bubble-tip anemone (SceneGraph).
' Everything is pre-rendered (Blender: clownfish/blender/) into images described by images/meta.json:
'   bg       an opaque full-screen backdrop (the deep, out-of-focus part of the anemone)
'   layers   back -> front, each a list of tentacle sprites; every sprite sways about its base, every tick
'   fish     nH headings x nF swim frames, packed into sheets; a fish is drawn as four clipped windows onto them
'            (the two nearest headings x the two nearest swim frames, cross-faded), so turning and swimming are
'            continuous at 30 Hz with no frame stepping
' A fish has a depth z (0 .. layer count): it is drawn inside the layer group floor(z), after that layer's tentacles,
' so the layers in front of it hide it. It moves between groups as it swims nearer or further.
' With meta.bench, the scene runs a benchmark first: backdrop only, then one layer at a time, then the fish, printing
' the frame rate and worst frame for each step (debug console: telnet <tv> 8085).
' ============================================================================================
sub init()
  m.meta = ParseJson(ReadAsciiFile("pkg:/images/meta.json"))
  m.W = 1920 : m.H = 1080 : m.TAU = 6.2831853
  m.top.backgroundURI = ""
  m.top.backgroundColor = "0x020A05FF"
  m.world = m.top.findNode("world")
  ' the scene starts covered and is revealed in one fade once every image reports loaded (no pieces popping in)
  m.wait = []
  ' every fish sheet stays resident: a 2x2 px copy of each is drawn under the (opaque) backdrop. A sheet that nothing
  ' on screen used was dropped by the TV and reloaded when a fish next needed it (a turn): a 50 ms stall
  m.holders = []
  for each sh in m.meta.fish.sheets
    hold = m.world.createChild("Poster") : hold.uri = img(sh.uri) : hold.width = 2 : hold.height = 2
    m.wait.Push(hold) : m.holders.Push(hold)
  end for
  m.bg = m.world.createChild("Poster")
  m.bg.uri = img(m.meta.bg) : m.bg.width = m.W : m.bg.height = m.H
  m.wait.Push(m.bg)
  ' tentacle layers (back -> front). After every tentacle image there's an empty Group: an insertion point, so a fish
  ' can be drawn at any depth, between any two tentacles (m.slots[k]: just in front of the k nearest-but-one... i.e.
  ' after the k farthest tentacles; slot 0 is behind them all)
  m.slots = [m.world.createChild("Group")]
  m.items = []
  m.layers = []
  for each L in m.meta.layers
    g = m.world.createChild("Group")
    items = []
    for each it in L.items
      p = g.createChild("Poster")
      p.uri = img(it.uri) : p.width = it.w : p.height = it.h
      p.translation = [it.x - it.px, it.y - it.py]
      p.scaleRotateCenter = [it.px, it.py]
      p.rotation = it.a0
      m.wait.Push(p)
      ent = {p: p, x: it.x, y: it.y, a0: it.a0, amp: it.amp, ph: it.ph, rot: it.a0, bend: 0.0, d: it.d, x0: it.x - it.px, y0: it.y - it.py, x1: it.x - it.px + it.w, y1: it.y - it.py + it.h}
      items.Push(ent) : m.items.Push(ent)
      m.slots.Push(g.createChild("Group"))
    end for
    m.layers.Push({g: g, items: items})
  end for
  m.dFar = m.items[0].d : m.dNear = m.items[m.items.Count() - 1].d
  m.cam = m.meta.cam
  m.fishK = 0.52
  m.stuck = "" : m.stayMax = 0.0 : m.vSum = 0.0 : m.vT = 0.0 : m.vMax = 0.0 : m.blankBy = {} : m.flk = [] : m.flkN = 0 : m.blankN = 0 : m.flkT = 0.0
  m.poseStats = {swim: {n: 0, t: 0.0}, slowing: {n: 0, t: 0.0}, still: {n: 0, t: 0.0}, turn: {n: 0, t: 0.0}}
  ' fish sheets (each at most screen size: bigger textures may be scaled down on some devices)
  m.fm = m.meta.fish
  m.sheetUri = []
  for each sh in m.fm.sheets
    m.sheetUri.Push(img(sh.uri))
  end for
  m.fish = []
  for i = 0 to m.meta.nFish - 1   ' (pickTarget looks at the fish created so far)
    m.fish.Push(newFish(i))
  end for
  m.cover = m.top.createChild("Rectangle") : m.cover.width = m.W : m.cover.height = m.H : m.cover.color = "0x020A05FF"
  m.fadeDir = 2 : m.fade = 1.0 : m.waitT = 0.0
  ' stats & benchmark
  m.T = 0.0 : m.ticks = 0 : m.workMs = 0 : m.statT = 0.0 : m.hMax = 0 : m.hN = 0 : m.hMin = 999
  m.bench = -1
  if m.meta.DoesExist("bench") then
    if m.meta.bench then m.bench = 0
  end if
  m.benchT = 0.0
  ' results panel (the debug console doesn't reliably carry the app's own output, so the benchmark shows its numbers
  ' on screen too, for a screenshot)
  m.benchLines = []
  m.panel = m.top.createChild("Rectangle") : m.panel.color = "0x000000C0" : m.panel.translation = [30, 30]
  m.panel.width = 1100 : m.panel.height = 60 : m.panel.visible = (m.bench >= 0)
  m.label = m.panel.createChild("Label") : m.label.translation = [16, 10] : m.label.width = 1070
  m.label.wrap = true : m.label.color = "0xFFFFFFFF" : m.label.font = "font:SmallSystemFont"
  m.label.text = "benchmark starting"
  if m.bench >= 0 then applyBench()
  m.clock = CreateObject("roTimespan")
  m.work = CreateObject("roTimespan")
  ' the update runs once per frame the TV actually draws: an Animation (which the TV steps on every redraw) drives a
  ' dummy interpolator, and its "fraction" changing calls onTick. A Timer (every 33 ms) wasn't in step with the 60 Hz
  ' screen: most updates showed for two refreshes, some for one or three, which made moving fish judder ("laggy").
  ' Motion uses the measured time between frames, so it's correct at whatever rate the TV draws.
  m.tickDummy = m.top.createChild("Rectangle") : m.tickDummy.id = "tickDummy" : m.tickDummy.width = 1 : m.tickDummy.height = 1 : m.tickDummy.opacity = 0
  m.anim = m.top.createChild("Animation") : m.anim.duration = 1.0 : m.anim.repeat = true : m.anim.easeFunction = "linear"
  m.interp = m.anim.createChild("FloatFieldInterpolator")
  m.interp.key = [0.0, 1.0] : m.interp.keyValue = [0.0, 0.001] : m.interp.fieldToInterp = "tickDummy.opacity"
  m.interp.observeField("fraction", "onTick")
  m.anim.control = "start"
  ' a slow Timer as a safety net: if the frame callback ever stops, the scene keeps moving (onTick ignores calls that
  ' come too soon after the last one)
  m.timer = m.top.createChild("Timer")
  m.timer.duration = 0.1
  m.timer.repeat = true
  m.timer.observeField("fire", "onTimer")
  m.timer.control = "start"
  m.top.setFocus(true)
  print "clown: started, layers "; m.layers.Count(); ", tentacles "; countItems(); ", fish "; m.fish.Count(); ", sheets "; m.sheetUri.Count()
end sub

function onKeyEvent(key as string, press as boolean) as boolean
  if not press then return false
  if key = "back" then
    m.top.close = true
    return true
  end if
  return false
end function

function img(name as string) as string
  return "pkg:/images/" + name
end function

function rr(a as float, b as float) as float
  return a + (b - a) * Rnd(0)
end function

' how far through its rotation a turn is at point p (0..1) of the turn: the angular speed ramps up over rin, holds
' steady, and ramps down over rout, done by rotEnd (meta.fish.turn; clownfish/tools/turn_sim.py uses the same). Steady
' speed means each frame advances about the same angle: with a smooth-step profile the slow start and end held the
' same picture for two frames and then jumped (a stutter)
function turnRot(p as float) as float
  tl = m.fm.turn
  q = cl(p / tl.rotEnd, 0, 1) : r1 = tl.rin : r2 = tl.rout : v = 1 / (1 - r1 / 2 - r2 / 2)
  if q < r1 then return v * q * q / (2 * r1)
  if q < 1 - r2 then return v * (q - r1 / 2)
  return 1 - v * (1 - q) * (1 - q) / (2 * r2)
end function

' BrightScript has only Atn(x); result in (-pi, pi]
function atan2(y as float, x as float) as float
  if x > 0 then return Atn(y / x)
  if x < 0 then
    if y >= 0 then return Atn(y / x) + 3.14159265
    return Atn(y / x) - 3.14159265
  end if
  if y > 0 then return 1.5707963
  if y < 0 then return -1.5707963
  return 0.0
end function

function cl(v as float, a as float, b as float) as float
  if v < a then return a
  if v > b then return b
  return v
end function

' total pixel area of the visible tentacle sprites, in screens (the TV blends every pixel of every sprite)
function visibleArea() as float
  a = 0.0
  for each l in m.layers
    if l.g.visible then
      for each it in l.items
        a = a + it.p.width * it.p.height
      end for
    end if
  end for
  return a / 2073600.0
end function

function countVisible() as integer
  n = 0
  for each l in m.layers
    if l.g.visible then n = n + l.items.Count()
  end for
  return n
end function

function countItems() as integer
  n = 0
  for each l in m.layers
    n = n + l.items.Count()
  end for
  return n
end function

' ---------------------------------------------------------------------------- benchmark steps
' 0 backdrop only, 1..K the first k layers, K+1 everything plus the fish; then it stays on the full scene
' (BrightScript names are case-insensitive: a loop variable k would overwrite K)
sub applyBench()
  K = m.layers.Count()
  for li = 0 to K - 1
    m.layers[li].g.visible = (m.bench >= li + 1)
  end for
  for each f in m.fish
    f.g.visible = (m.bench >= K + 1)
  end for
  print "clown: BENCH step "; m.bench; " (layers "; cl(m.bench, 0, K); ", fish "; (m.bench >= K + 1); ")"
end sub

' ---------------------------------------------------------------------------- fish
' The fish live in the same 3D space as the tentacles (world units; Z up, Y away from the camera) and are projected
' with the camera the anemone was rendered with (meta.cam), so a fish swimming toward the camera moves down the screen
' and grows, exactly as its picture shows. They swim nearly level (clownfish barely climb or dive, and the pictures are
' rendered level), from bulb to bulb (meta.anchors: the visible tentacles' bulbs), sometimes hovering among them.
' Heading h: 0 = facing right (+X), pi/2 = facing the camera (-Y), the order of the rendered views.
function proj(X as float, Y as float, Z as float) as object
  c = m.cam.c : dx = X - c[0] : dy = Y - c[1] : dz = Z - c[2]
  zc = dx * m.cam.f[0] + dy * m.cam.f[1] + dz * m.cam.f[2]
  if zc < 0.5 then zc = 0.5
  k = m.cam.focal / zc
  return {x: 960 + k * (dx * m.cam.r[0] + dy * m.cam.r[1] + dz * m.cam.r[2]), y: 540 - k * (dx * m.cam.u[0] + dy * m.cam.u[1] + dz * m.cam.u[2]), k: k, d: Sqr(dx * dx + dy * dy + dz * dz)}
end function

function newFish(i as integer) as object
  an = m.meta.anchors[Int(Rnd(0) * m.meta.anchors.Count())]
  f = {i: i, X: an[0] + rr(-1, 1), Y: an[1] + rr(-1, 1), Z: an[2] + rr(0.2, 0.9), h: rr(0, m.TAU), v: 0.0, vz: 0.0, ph: rr(0, m.TAU)}
  f.tX = f.X : f.tY = f.Y : f.tZ = f.Z : f.timer = 0.0 : f.hover = 0.0 : f.tint = -1 : f.slot = -1 : f.legK = 1.0
  f.tT = -1.0 : f.h0 = f.h : f.tE = 0.0 : f.tDur = 0.3 : f.boost = 1.0 : f.phSet = true : f.turnWait = 0.0 : f.hPrev = f.h : f.hph = rr(0, m.TAU) : f.near = 99.0 : f.sepT = 0.0 : f.lastPause = false : f.prog = 0.0 : f.progT = 0.0 : f.stX = f.X : f.stY = f.Y : f.stZ = f.Z : f.stT = 0.0 : f.dom = -1 : f.dPrev = -1 : f.dRun = 0 : f.mode = "swim" : f.mt = 1.0 : f.hs = 0 : f.he = 0
  f.hd = Int(f.h / m.TAU * m.meta.fish.nH + 0.5) mod m.meta.fish.nH : f.hp = f.hd : f.ht = 1.0
  f.sx = 960.0 : f.sy = 540.0 : f.sk = 1.0 : f.dist = 20.0
  f.g = m.world.createChild("Group")
  f.wins = []
  ' each window holds one Poster per sheet and shows only the one it needs: setting a Poster's uri to another sheet
  ' makes the TV decode that whole sheet again (measured: several 2048 px reloads a second). The ones not in use are
  ' never hidden, only parked far outside the window (clipped, off screen: nothing drawn): a hidden Poster made visible
  ' again reports "loading" for a few frames and draws nothing (measured: the fish blinked out ~20 times a second,
  ' mostly in turns, which change sheets several times)
  for wi = 0 to 3
    w = f.g.createChild("Group")
    ps = []
    for si = 0 to m.sheetUri.Count() - 1
      p = w.createChild("Poster") : sh = m.fm.sheets[si]
      p.uri = m.sheetUri[si] : p.width = sh.w : p.height = sh.h : p.translation = [-20000, -20000]
      if i = 0 and wi = 0 then m.wait.Push(p)
      ps.Push(p)
    end for
    f.wins.Push({w: w, ps: ps, p: ps[0], sheet: -1, cell: -1, cw: -1, ch: -1, on: false, tx: 0, ty: 0, sx: 1.0, sy: 1.0})
  end for
  pickTarget(f)
  return f
end function

' next place to swim to: beside or just above a bulb near where the fish is, well inside the screen, and not where
' another fish is or is heading (two fish never end up in the same spot). Each trip has its own pace: mostly ordinary
' swimming at a slightly different speed, sometimes a slow meander or a quick dart, and fairly often a real pause,
' hovering in place for a few seconds with just the fins working.
sub pickTarget(f as object)
  ' a pause never follows a pause (back to back they added up to 12-18 s in one spot)
  r = Rnd(0)
  if r < 0.3 and f.hover <= 0 and not f.lastPause then
    f.lastPause = true
    f.hover = rr(2.5, 5) : f.tX = f.X : f.tY = f.Y : f.tZ = f.Z : f.timer = f.hover + 0.5
    f.prog = 0.0 : f.progT = 0.0
    return
  end if
  f.lastPause = false
  f.hover = 0.0
  ' an unhurried pace: mostly a gentle cruise, often a slow meander (rowing with the pectoral fins, tail nearly
  ' still, as clownfish potter about), now and then a brisker swim
  r = Rnd(0)
  if r < 0.55 then
    f.legK = rr(0.5, 0.68)
  else if r < 0.85 then
    f.legK = rr(0.3, 0.45)
  else
    f.legK = rr(0.8, 1.0)
  end if
  found = false
  ' a spot beside or above a bulb, on screen, not enlarged past ~1.5x, at least 2.5 away (a real trip, not a shuffle
  ' on the spot) and clear of every other fish and where it's heading. Clearances of 2.6 left no free spot in ~40% of
  ' picks (measured with the real anchors and camera), and a fish with nowhere to go sat still, sometimes for ~20 s:
  ' now 1.8 (the swimming separation keeps them apart anyway), and if no spot is fully clear the fish takes the
  ' clearest one it found, so it always has somewhere to go
  ans = m.meta.anchors : bestS = -99.0 : bX = 0.0 : bY = 0.0 : bZ = 0.0
  for tries = 1 to 24
    an = ans[Int(Rnd(0) * ans.Count())]
    dxa = an[0] - f.X : dya = an[1] - f.Y
    if dxa * dxa + dya * dya < 49 or tries > 12 then
      a = rr(0, m.TAU) : rd = an[3] * rr(1.1, 2.2)
      tX = an[0] + Cos(a) * rd : tY = an[1] + Sin(a) * rd
      tZ = an[2] + rr(-0.1, 0.7) : if Rnd(0) < 0.2 then tZ = an[2] + rr(0.9, 1.6)
      pp = proj(tX, tY, tZ)
      if pp.x > 170 and pp.x < 1750 and pp.y > 140 and pp.y < 960 and pp.k / m.fm.pxu * m.fishK < 1.5 then
        ' clearance: the nearest other fish or other fish's destination (index loops: a nested "for each" over
        ' m.fish, which onTick is already iterating, ends the outer loop too)
        clr = 99.0
        for gi = 0 to m.fish.Count() - 1
          g = m.fish[gi]
          if g.i <> f.i then
            dg = dist3(tX, tY, tZ, g.X, g.Y, g.Z) : if dg < clr then clr = dg
            dg = dist3(tX, tY, tZ, g.tX, g.tY, g.tZ) : if dg < clr then clr = dg
            ' a nearby fish (within 3.5) less than ~55 degrees off the way there: the path runs into it
            gx = g.X - f.X : gy = g.Y - f.Y : gd = Sqr(gx * gx + gy * gy)
            ux = tX - f.X : uy = tY - f.Y : ud = Sqr(ux * ux + uy * uy)
            if gd < 3.5 and gd < ud and ud > 0.01 and gd > 0.01 then
              if (gx * ux + gy * uy) / (gd * ud) > 0.57 and clr > 0.9 then clr = 0.9
            end if
          end if
        end for
        trip = dist3(tX, tY, tZ, f.X, f.Y, f.Z)
        sc = clr : if trip < 2.5 then sc = sc - 2.5 + trip
        if sc > bestS then bestS = sc : bX = tX : bY = tY : bZ = tZ
        if clr >= 1.8 and trip >= 2.5 then
          found = true
          exit for
        end if
      end if
    end if
  end for
  if bestS > -98.0 then
    f.tX = bX : f.tY = bY : f.tZ = bZ : found = true
  end if
  ' the trip gets as long as it needs at this pace (plus slack); with no free spot found (other fish in the way),
  ' try again in a moment rather than sitting out a whole trip
  if found then
    f.timer = cl(dist3(f.X, f.Y, f.Z, f.tX, f.tY, f.tZ) / (0.6 * f.legK + 0.05) * 1.6 + 2, 4, 20)
  else
    f.timer = 0.7
  end if
  f.prog = dist3(f.X, f.Y, f.Z, f.tX, f.tY, f.tZ) : f.progT = 0.0
end sub

function dist3(ax as float, ay as float, az as float, bx as float, by as float, bz as float) as float
  return Sqr((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))
end function

sub updFish(f as object, dt as float)
  f.timer = f.timer - dt
  if f.hover > 0 then f.hover = f.hover - dt
  dx = f.tX - f.X : dy = f.tY - f.Y : dz = f.tZ - f.Z
  d = Sqr(dx * dx + dy * dy)
  if f.hover <= 0 and (f.timer < 0 or (d < 0.6 and Abs(dz) < 0.4)) then pickTarget(f)
  ' never stuck: a fish that hasn't got 0.3 closer to where it's going in 4 s (boxed in by another fish, circling a
  ' spot it can't settle on) picks somewhere new, and swims off rather than pausing
  if f.hover <= 0 then
    dx = f.tX - f.X : dy = f.tY - f.Y : dz = f.tZ - f.Z : d = Sqr(dx * dx + dy * dy)
    dcur = Sqr(dx * dx + dy * dy + dz * dz)
    if dcur < f.prog - 0.3 then
      f.prog = dcur : f.progT = 0.0
    else
      f.progT = f.progT + dt
      if f.progT > 4 then f.lastPause = true : pickTarget(f)
    end if
  end if
  want = 0.0
  if f.hover <= 0 then want = cl(d / 1.5, 0, 1) * 1.05 * f.legK
  ' keeping apart: a fish closer than ~2 body widths to another eases away sideways, and one coming up behind another
  ' slows down rather than swimming into it
  ' (index loop: a nested "for each" over m.fish, which onTick is already iterating, would end the outer loop too:
  ' only the first fish was ever drawn)
  f.near = 99.0 : blk = false
  for gi = 0 to m.fish.Count() - 1
    g = m.fish[gi]
    if g.i <> f.i then
      ex = f.X - g.X : ey = f.Y - g.Y : ez = f.Z - g.Z : dd = Sqr(ex * ex + ey * ey + ez * ez)
      if dd < 2.4 and dd > 0.01 then
        pk = (2.4 - dd) * 0.5 * dt / dd
        f.X = f.X + ex * pk : f.Y = f.Y + ey * pk : f.Z = f.Z + ez * pk * 0.5
        ' g ahead of f (along f's heading)?
        if -(ex * Cos(f.h) - ey * Sin(f.h)) > 0.5 * dd then blk = true      ' within ~60 degrees of straight ahead
        if dd < f.near then f.near = dd
      end if
    end if
  end for
  ' a fish in the way: ease off (once, however many are there: compounded, two fish ahead stopped it dead while the
  ' separation pushed it back), and if it's still blocked after 1.5 s, go somewhere else (pickTarget avoids paths
  ' through nearby fish)
  if blk then
    want = want * 0.6 : f.sepT = f.sepT + dt
    if f.sepT > 1.5 and f.hover <= 0 then f.sepT = 0.0 : f.lastPause = true : pickTarget(f)
  else
    f.sepT = 0.0
  end if
  ' turning, the way clownfish do it: hold a heading, then turn in one quick flick (eased in and out) when the target
  ' is more than ~12 degrees off. A slow, steady swivel showed each rendered view for several frames (robotic); a
  ' flick passes a new view nearly every frame. Hovering fish turn too, at a gentler pace.
  ' a turn has the phases of a real one (the TV shows the matching poses, see drawFish): a wind-up where the fish
  ' slows and curls into a C, which swings the head round (most of the rotation), a power stroke where the tail whips
  ' across and drives it forward out of the turn, and a recovery back to normal swimming
  spdK = 1.0 : f.boost = 1.0
  if f.tT >= 0 then
    f.tT = f.tT + dt / f.tDur
    p = cl(f.tT, 0, 1)
    ' the fish curls in place first (the in-between curls, ~0.12 s, are at the start direction), then swings round
    pR = cl((p - 0.12 / f.tDur) / (1 - 0.12 / f.tDur), 0, 1)
    f.h = f.h0 + f.tE * turnRot(pR)
    if p < 0.25 then
      spdK = 1 - 0.7 * p / 0.25
    else if p < 0.42 then
      spdK = 0.3
    else if p < 0.56 then
      spdK = 0.3 + 1.1 * (p - 0.42) / 0.14
    else if p < 0.85 then
      spdK = 1.4 - 0.4 * (p - 0.56) / 0.29
    end if
    if p > 0.5 then f.boost = 1.6
    ' the swim cycle resumes (after the exit poses) with the tail on the outside, matching the last S pose
    tl = m.fm.turn : mS2 = (tl.sa + tl.sb) / 2 + 0.08 / f.tDur
    if p > mS2 and not f.phSet then
      f.phSet = true : f.ph = 3.03 : if f.tE > 0 then f.ph = 6.17
    end if
    if f.tT >= 1 then f.tT = -1.0
  else if d > 0.2 then
    th = atan2(-dy, dx)
    e = th - f.h
    if e > 3.14159 then e = e - m.TAU
    if e < -3.14159 then e = e + m.TAU
    ' turns start on the tail beat, when the tail is already on the inside of the turn (as real fish time them), so
    ' the swimming pose and the C wind-up pose are nearly the same shape where one fades into the other.
    ' Swim cycle phase with the tail fully to the fish's right (model -Y): 3.03; to its left: 6.17.
    phIn = 6.17 : if e > 0 then phIn = 3.03
    dph = f.ph - phIn
    if dph > 3.14159 then dph = dph - m.TAU
    if dph < -3.14159 then dph = dph + m.TAU
    if Abs(e) > 0.21 and (f.hover <= 0 or Abs(e) > 1.2) then f.turnWait = f.turnWait + dt else f.turnWait = 0.0
    ' a turn ends exactly on one of the swimming directions (the in-between poses for going into and coming out of a
    ' turn are rendered at those), so a fish always swims in the direction its picture shows
    stp = m.TAU / m.fm.nH : hEnd = Int((f.h + e) / stp + 0.5) * stp
    tE = hEnd - f.h
    if tE > 3.14159 then tE = tE - m.TAU
    if tE < -3.14159 then tE = tE + m.TAU
    if Abs(e) > 0.21 and Abs(tE) > 0.05 and (f.hover <= 0 or Abs(e) > 1.2) and (Abs(dph) < 0.5 or f.turnWait > 0.35) then
      f.h0 = f.h : f.tE = tE : f.tT = 0.0 : f.phSet = false : f.turnWait = 0.0
      f.hs = Int(f.h / stp + 0.5) mod m.fm.nH
      he = Int(hEnd / stp + 0.5) mod m.fm.nH : if he < 0 then he = he + m.fm.nH
      f.he = he
      f.tDur = cl(0.55 + Abs(e) / 3.14159 * 0.6, 0.6, 1.15)
      if f.hover > 0 then f.tDur = f.tDur * 1.3
    end if
  end if
  if f.h < 0 then f.h = f.h + m.TAU
  if f.h >= m.TAU then f.h = f.h - m.TAU
  ' during a turn the speed follows the turn's phases (slow in the wind-up, a burst from the power stroke), quickly
  if f.tT >= 0 then
    wv = want : if wv < 0.35 then wv = 0.35
    f.v = f.v + (wv * spdK - f.v) * cl(dt * 5, 0, 1)
  else
    f.v = f.v + (want - f.v) * cl(dt * 1.5, 0, 1)
  end if
  ' forward along the heading (nearly level: the climb is at most a gentle angle of the forward speed)
  f.X = f.X + Cos(f.h) * f.v * dt
  f.Y = f.Y - Sin(f.h) * f.v * dt
  wantVz = cl(dz * 0.8, -0.22 * f.v - 0.18, 0.22 * f.v + 0.18)
  f.vz = f.vz + (wantVz - f.vz) * cl(dt * 2, 0, 1)
  f.Z = f.Z + f.vz * dt
  if f.hover > 0 then f.Z = f.Z + Sin(m.T * 2.3 + f.i) * 0.06 * dt
  ' the swimming tail beat (only used above ~0.5: a cruise) never drops below ~1.9 beats a second (16 frames: 30+
  ' poses a second), rising gently with speed; slower than that a fish rows with its pectoral fins (the hover cycle)
  ef = cl((f.v - 0.5) / 0.5, 0, 1)
  f.ph = f.ph + m.TAU * m.fm.beat * (1.12 + 0.3 * ef) * f.boost * dt
  ' the pectoral rowing / hover cycle follows the pace: about one slow stroke a second holding still, ~2 at a slow
  ' cruise. Its frames are blended continuously (its movements are small: no doubled fins), so it's smooth at any pace
  f.hph = f.hph + m.TAU * (0.9 + 1.2 * cl(f.v / 0.5, 0, 1)) * dt
  if f.hph >= m.TAU then f.hph = f.hph - m.TAU
  ' swimming <-> hovering is one quick (0.15 s) switch, not a blend by speed: the two cycles run at different rates,
  ' so blending them showed the tail in two places at once. At the switch the incoming cycle starts at the outgoing
  ' one's phase (same tail position), and the two stay locked together until the switch is done. Different speeds to
  ' switch down and up, so a fish at an in-between speed doesn't flicker between them.
  if f.mode = "swim" and f.tT < 0 and f.v < 0.42 then
    f.mode = "hover" : f.mt = 0.0 : f.hph = f.ph
  else if f.mode = "hover" and (f.v > 0.52 or f.tT >= 0) then
    f.mode = "swim" : f.mt = 0.0 : f.ph = f.hph
  end if
  ' (debug panel) the longest any fish has stayed within ~half a body length of one spot, and the average speed
  if dist3(f.X, f.Y, f.Z, f.stX, f.stY, f.stZ) > 0.8 then
    f.stX = f.X : f.stY = f.Y : f.stZ = f.Z : f.stT = 0.0
  else
    f.stT = f.stT + dt : if f.stT > m.stayMax then m.stayMax = f.stT
    if f.stT > 8 and f.stT - dt <= 8 or (f.stT > 8 and Int(f.stT) <> Int(f.stT - dt) and f.stT >= m.stayMax) then
      m.stuck = "fish" + Str(f.i).Trim() + " " + Str(Int(f.stT)).Trim() + "s: pause " + Str(Int(f.hover * 10) / 10).Trim() + " d " + Str(Int(d * 100) / 100).Trim() + " dz " + Str(Int(dz * 100) / 100).Trim() + " v " + Str(Int(f.v * 100) / 100).Trim() + " want " + Str(Int(want * 100) / 100).Trim() + " legK " + Str(Int(f.legK * 100) / 100).Trim() + " turn " + Str(Int(f.tT * 100) / 100).Trim() + " timer " + Str(Int(f.timer * 10) / 10).Trim() + " progT " + Str(Int(f.progT * 10) / 10).Trim() + " " + f.mode + " near " + Str(Int(f.near * 100) / 100).Trim() + " blocked " + Str(Int(f.sepT * 10) / 10).Trim()
    end if
  end if
  m.vSum = m.vSum + f.v * dt : m.vT = m.vT + dt : if f.v > m.vMax then m.vMax = f.v
  if f.mt < 1 then
    f.mt = cl(f.mt + dt / 0.15, 0, 1)
    if f.mode = "hover" then f.ph = f.hph else f.hph = f.ph
  end if
  if f.ph >= m.TAU then f.ph = f.ph - m.TAU
end sub

sub setWin(win as object, cell as integer, op as float, sx as float, sy as float)
  c = m.fm.cells[cell]   ' [sheet, x, y, w, h, ax, ay]
  if win.cell <> cell then
    if win.sheet <> c[0] then
      win.p.translation = [-20000, -20000]          ' park the old sheet (stays loaded, draws nothing)
      win.sheet = c[0] : win.p = win.ps[c[0]] : win.on = false
    end if
    win.tx = -c[1] : win.ty = -c[2]
    if win.on then win.p.translation = [win.tx, win.ty]
    if c[3] <> win.cw or c[4] <> win.ch then
      win.cw = c[3] : win.ch = c[4] : win.w.clippingRect = [0, 0, c[3], c[4]]
    end if
    win.w.translation = [-c[5], -c[6]]
    win.w.scaleRotateCenter = [c[5], c[6]]
    win.cell = cell
  end if
  if Abs(sx - win.sx) > 0.002 or Abs(sy - win.sy) > 0.002 then
    win.sx = sx : win.sy = sy : win.w.scale = [sx, sy]
  end if
  ' a view that contributes almost nothing isn't drawn at all (each one costs its full area in fill): parked, not hidden
  show = op > 0.015
  if show <> win.on then
    win.on = show
    if show then win.p.translation = [win.tx, win.ty] else win.p.translation = [-20000, -20000]
  end if
  if show then win.p.opacity = op
end sub

' where the fish belongs in the drawing order: after every tentacle that is farther from the camera than it is.
' It only moves there when none of the tentacles it would pass over overlaps it on screen, so it never pops from in
' front of a tentacle to behind it (or back) in one frame; it waits until it's clear.
sub placeFish(f as object)
  n = m.items.Count()
  lo = 0 : hi = n          ' first item nearer than the fish (items are sorted far -> near)
  while lo < hi
    mid = Int((lo + hi) / 2)
    if m.items[mid].d > f.dist then lo = mid + 1 else hi = mid
  end while
  want = lo
  if want = f.slot then return
  ' step past the tentacles in between one at a time, stopping at the first one that overlaps the fish on screen (it
  ' waits there until it's clear of that tentacle); all at once, one overlapping tentacle anywhere in the range kept
  ' the fish in the wrong order for seconds
  ns = want
  if f.slot >= 0 then
    hwid = m.fm.hw[f.hd] * f.sk * 0.5 + 10 : hh = 110 * f.sk + 10
    fx0 = f.sx - hwid : fx1 = f.sx + hwid : fy0 = f.sy - hh : fy1 = f.sy + hh
    ns = f.slot
    stp = 1 : if want < f.slot then stp = -1
    while ns <> want
      j = ns : if stp < 0 then j = ns - 1
      it = m.items[j]
      if it.x1 > fx0 and it.x0 < fx1 and it.y1 > fy0 and it.y0 < fy1 then exit while
      ns = ns + stp
    end while
    if ns = f.slot then return
  end if
  par = f.g.getParent()
  if par <> invalid then par.removeChild(f.g)
  m.slots[ns].appendChild(f.g)
  f.slot = ns
end sub

sub drawFish(f as object)
  pp = proj(f.X, f.Y, f.Z)
  f.sx = pp.x : f.sy = pp.y : f.dist = pp.d
  f.sk = pp.k / m.fm.pxu * m.fishK
  placeFish(f)
  nH = m.fm.nH : nF = m.fm.nF
  ' heading: the nearest rendered view, stretched horizontally to the fish's exact in-between length (meta hw: each
  ' view's width), so its outline changes every frame; when the nearest view changes, the old one fades out over two
  ' frames (a constant 50/50 blend of neighbouring views showed a doubled face)
  hf = f.h / m.TAU * nH
  hn = Int(hf + 0.5) mod nH
  if hn <> f.hd then
    f.hp = f.hd : f.hd = hn : f.ht = 0.0
  end if
  f.ht = cl(f.ht + m.dt / 0.07, 0, 1)
  h0 = Int(hf) : a = hf - h0 : h0 = h0 mod nH : h1 = (h0 + 1) mod nH
  hw = m.fm.hw : wT = hw[h0] * (1 - a) + hw[h1] * a
  sxd = wT / hw[f.hd] : sxp = wT / hw[f.hp]
  ' the nearest swim frame only (40+ poses a second on a 60 Hz screen): blending neighbouring frames showed two tails
  ff = f.ph / m.TAU * nF : f0 = Int(ff + 0.5) mod nF : b = 0.0 : f1 = f0
  ' turning: the turn poses (every 10 degrees, rendered at lower resolution: drawn tk times larger), on the timeline in
  ' meta.fish.turn: the C wind-up fades in, hands over to the S power stroke (the tail whip), which gives way to the
  ' normal swimming views (the swim cycle is set to match the S pose there, see updFish). Each turn view is stretched
  ' to the in-between width (meta thw), like the swimming views. Neighbouring turn views are blended only while the
  ' rotation is slow (under 3 degrees a frame, fading out by 6): at speed they're a new picture every frame anyway,
  ' and a blend there showed a doubled tail.
  wPc = 0.0 : wPm = 0.0 : wPs = 0.0 : tc = [0, 0, 0, 0, 0, 0] : tsx = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0] : wt0 = 1.0 : wt1 = 0.0
  dpf = Abs(f.h - f.hPrev) : if dpf > 3.14159 then dpf = m.TAU - dpf
  f.hPrev = f.h
  if f.tT >= 0 then
    p = cl(f.tT, 0, 1) : tl = m.fm.turn
    ' the poses in turn: C wind-up, M mid-whip, S power stroke (each fading into the next)
    ' each hand-off lasts ~0.045 s (2-3 frames), centred where the timeline puts it: cross-fading two body shapes over
    ' 8-12 frames at 60 fps showed the tail in two places
    hwT = 0.0225 / f.tDur
    ' S -> swimming happens after the exit poses (see below), ~0.12 s later than the timeline's S hand-off
    pxT = 0.12 / f.tDur
    mC = (tl.cma + tl.cmb) / 2 : mM = (tl.msa + tl.msb) / 2 : mS = (tl.sa + tl.sb) / 2 + pxT * 2 / 3 - hwT
    ' the full C comes in right after the entry poses (first ~0.12 s), the S leaves as the exit poses end
    wPc = cl((p - pxT + 2 * hwT) / (2 * hwT), 0, 1) * (1 - cl((p - mC + hwT) / (2 * hwT), 0, 1))
    wPm = cl((p - mC + hwT) / (2 * hwT), 0, 1) * (1 - cl((p - mM + hwT) / (2 * hwT), 0, 1))
    wPs = cl((p - mM + hwT) / (2 * hwT), 0, 1) * (1 - cl((p - mS + hwT) / (2 * hwT), 0, 1))
    nT = m.fm.nT : side = 0 : if f.tE > 0 then side = 1
    tf = f.h / m.TAU * nT : ti = Int(tf) : ta = tf - ti : ti = ti mod nT : ti2 = (ti + 1) mod nT
    ' the nearest turn angle only (a blend of neighbours showed a doubled tail; ~36 angles a second is enough)
    bl = 0.0
    near0 = 0.0 : if ta < 0.5 then near0 = 1.0
    wt0 = (1 - ta) * bl + (1 - bl) * near0 : wt1 = 1 - wt0
    tb = nH * nF : thw = m.fm.thw : tk = m.fm.tk
    for pi = 0 to 2
      bp = (pi * 2 + side) * nT
      wP = thw[bp + ti] * (1 - ta) + thw[bp + ti2] * ta
      tc[pi * 2] = tb + bp + ti : tc[pi * 2 + 1] = tb + bp + ti2
      tsx[pi * 2] = tk * wP / thw[bp + ti] : tsx[pi * 2 + 1] = tk * wP / thw[bp + ti2]
    end for
  end if
  ' candidate views: (new / old heading) x (swim frame f0 / f1), and the two nearest of each turn pose; the four
  ' heaviest are drawn, views under 2% dropped and the rest renormalised: the heaviest as the opaque base, each further
  ' one "over" it at w / (sum of weights so far), which gives each its weight on opaque pixels
  ' a fish that is (nearly) still shows the hover cycle instead of the swim cycle, blended by speed
  hvW = f.mt : if f.mode = "swim" then hvW = 1 - f.mt
  nHF = m.fm.nHF : hbase = nH * nF + 6 * m.fm.nT
  gf = f.hph / m.TAU * nHF : g0 = Int(gf) : gb = gf - g0 : g0 = g0 mod nHF : g1 = (g0 + 1) mod nHF
  hk = m.fm.hk
  t = f.ht : sw = cl(1 - wPc - wPm - wPs, 0, 1) : tkk = m.fm.tk : swS = sw * (1 - hvW) : swH = sw * hvW
  cells = [f.hd * nF + f0, f.hd * nF + f1, f.hp * nF + f0, f.hp * nF + f1, tc[0], tc[1], tc[2], tc[3], tc[4], tc[5], hbase + f.hd * nHF + g0, hbase + f.hd * nHF + g1, hbase + f.hp * nHF + g0, hbase + f.hp * nHF + g1]
  sxs = [sxd, sxd, sxp, sxp, tsx[0], tsx[1], tsx[2], tsx[3], tsx[4], tsx[5], sxd * hk, sxd * hk, sxp * hk, sxp * hk]
  sya = [1.0, 1.0, 1.0, 1.0, tkk, tkk, tkk, tkk, tkk, tkk, hk, hk, hk, hk]
  ws = [swS * t * (1 - b), swS * t * b, swS * (1 - t) * (1 - b), swS * (1 - t) * b, wPc * wt0, wPc * wt1, wPm * wt0, wPm * wt1, wPs * wt0, wPs * wt1, swH * t * (1 - gb), swH * t * gb, swH * (1 - t) * (1 - gb), swH * (1 - t) * gb]
  ' going into a turn: swimming -> a quarter, half, three-quarter C (at the start direction) over the first ~0.12 s,
  ' then the full C turn views; coming out: the S turn views -> two-thirds, one-third S (at the end direction) ->
  ' swimming. Each step is a single picture (a new one every 2-3 frames), so nothing is shown twice.
  eCell = -1
  if f.tT >= 0 then
    pE = 0.12 / f.tDur : pq = cl(f.tT, 0, 1) : sd = 0 : if f.tE > 0 then sd = 1
    eB = nH * nF + 6 * m.fm.nT + nH * m.fm.nHF
    if pq < pE then
      k = Int(pq / pE * 4)
      if k >= 1 then eCell = eB + ((k - 1) * 2 + sd) * nH + f.hs
    else
      mSx = (m.fm.turn.sa + m.fm.turn.sb) / 2 : pX = 0.12 / f.tDur
      if pq >= mSx and pq < mSx + pX * 2 / 3 then
        k = Int((pq - mSx) / (pX / 3)) : if k > 1 then k = 1
        eCell = eB + 6 * nH + (k * 2 + sd) * nH + f.he
      end if
    end if
  end if
  if eCell >= 0 then
    for i = 0 to ws.Count() - 1
      ws[i] = 0.0
    end for
    ws.Push(1.0) : cells.Push(eCell) : sxs.Push(m.fm.tk) : sya.Push(m.fm.tk)
  else
    ws.Push(0.0) : cells.Push(cells[0]) : sxs.Push(1.0) : sya.Push(1.0)
  end if
  order = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]
  for i = 1 to 14       ' sort by weight, heaviest first
    j = i
    while j > 0
      if ws[order[j]] <= ws[order[j - 1]] then exit while
      t0 = order[j] : order[j] = order[j - 1] : order[j - 1] = t0 : j = j - 1
    end while
  end for
  ' measurement: how many distinct poses a second the fish shows, per state (printed with the stats)
  dom = cells[order[0]]
  if hvW > 0.5 and f.tT < 0 then dom = dom * 8 + Int(gb * 8)
  stt = "swim"
  if f.tT >= 0 then
    stt = "turn"
  else if hvW > 0.7 then
    stt = "still"
  else if hvW > 0.05 then
    stt = "slowing"
  end if
  ps = m.poseStats[stt] : ps.t = ps.t + m.dt
  ' flicker detector (meta.debug): a picture that changes and changes straight back within 3 frames, and frames where
  ' the main picture's sheet isn't loaded (the fish would blink out)
  f.dRun = f.dRun + 1
  if dom <> f.dom then
    ps.n = ps.n + 1
    if dom = f.dPrev and f.dRun <= 3 then
      m.flkN = m.flkN + 1
      pT = -1.0 : if f.tT >= 0 then pT = Int(cl(f.tT, 0, 1) * 100) / 100
      m.flk.Push(stt + " p" + Str(pT).Trim() + " " + cellName(f.dPrev) + ">" + cellName(f.dom) + "(" + Str(f.dRun).Trim() + "f)>back")
      if m.flk.Count() > 5 then m.flk.Shift()
    end if
    f.dPrev = f.dom : f.dom = dom : f.dRun = 0
  end if
  w0 = f.wins[0]
  if w0.p.loadStatus <> "ready" then
    m.blankN = m.blankN + 1
    kk = "s" + Str(w0.sheet).Trim() + " " + w0.p.loadStatus
    if m.blankBy.DoesExist(kk) then m.blankBy[kk] = m.blankBy[kk] + 1 else m.blankBy[kk] = 1
  end if
  acc = 0.0
  for i = 0 to 3
    k6 = order[i] : wk = ws[k6]
    if wk < 0.02 and i > 0 then
      setWin(f.wins[i], cells[k6], 0.0, 1.0, 1.0)
    else
      acc = acc + wk
      op = 1.0 : if i > 0 then op = wk / acc
      setWin(f.wins[i], cells[k6], op, sxs[k6], sya[k6])
    end if
  end for
  f.g.scale = [f.sk, f.sk]
  f.g.translation = [f.sx, f.sy]
  ' further fish are seen through more water: a little greener and dimmer
  tq = Int(cl((f.dist - m.dNear) / (m.dFar - m.dNear + 0.01), 0, 1) * 3.99)
  tints = ["0xFFFFFFFF", "0xE6EEE8FF", "0xCCDCD2FF", "0xB4CABCFF"]
  if tq <> f.tint then
    f.tint = tq
    for each w in f.wins
      for each p in w.ps
        p.blendColor = tints[tq]
      end for
    end for
  end if
end sub

' ---------------------------------------------------------------------------- tick
sub onTimer()
  if m.clock.TotalMilliseconds() > 90 then onTick()
end sub

sub onTick()
  rawMs = m.clock.TotalMilliseconds()
  if rawMs < 4 then return     ' two calls for the same frame
  dt = rawMs / 1000.0
  m.clock.Mark()
  if rawMs > m.hMax then m.hMax = rawMs
  if rawMs < m.hMin then m.hMin = rawMs
  if rawMs > 45 then m.hN = m.hN + 1
  if rawMs > 70 and m.T > 3 then print "clown: HITCH "; rawMs; " ms"
  if dt > 0.1 then dt = 0.1
  m.work.Mark()
  m.T = m.T + dt : m.dt = dt
  T = m.T
  ' sway: a surge wave travelling across the bed, plus a little of each tentacle's own motion
  w1 = T * m.TAU / 6.5 : w2 = T * m.TAU / 2.9
  for each l in m.layers
    if l.g.visible then
      for each it in l.items
        r = it.a0 + it.amp * (Sin(w1 - it.x * 0.0021 - it.y * 0.0008) * 0.8 + Sin(w2 + it.x * 0.004) * 0.2) + 0.015 * Sin(T * 1.3 + it.ph)
        if Abs(r - it.rot) > 0.0004 then
          it.rot = r : it.p.rotation = r
        end if
      end for
    end if
  end for
  for each f in m.fish
    updFish(f, dt)
    if f.g.visible then drawFish(f)
  end for
  ' reveal: wait until every image is loaded (or 12 s), then fade the cover out over 1.2 s
  if m.fadeDir = 2 then
    m.waitT = m.waitT + dt
    pending = []
    for each p in m.wait
      st = p.loadStatus
      if st <> "ready" and st <> "failed" then pending.Push(p)
    end for
    m.wait = pending
    if m.wait.Count() = 0 or m.waitT > 12 then
      print "clown: revealed after "; Int(m.waitT * 1000); " ms ("; m.wait.Count(); " still loading)"
      m.wait = [] : m.fadeDir = -1
    end if
  else if m.fadeDir = -1 then
    m.fade = m.fade - dt / 1.2
    if m.fade <= 0 then m.fade = 0 : m.fadeDir = 0
    m.cover.opacity = m.fade
    m.cover.visible = m.fade > 0.003
  end if
  m.workMs = m.workMs + m.work.TotalMilliseconds()
  m.ticks = m.ticks + 1
  m.statT = m.statT + dt
  if m.bench >= 0 and m.fadeDir <> 2 then
    m.benchT = m.benchT + dt
    if m.benchT > 15 then
      printStats()
      m.benchT = 0.0
      if m.bench <= m.layers.Count() then
        m.bench = m.bench + 1 : applyBench()
      else
        m.bench = -1 : print "clown: BENCH done"
      end if
    end if
  else if m.statT > 5 then
    printStats()
  end if
end sub

function cellName(c as integer) as string
  nH = m.fm.nH : nF = m.fm.nF : nT = m.fm.nT : nHF = m.fm.nHF
  if c < 0 then return "none"
  if c < nH * nF then return "sw" + Str(Int(c / nF)).Trim() + "." + Str(c mod nF).Trim()
  c = c - nH * nF
  if c < 6 * nT then return Mid("CMS", Int(c / (2 * nT)) + 1, 1) + Str(Int(c / nT) mod 2).Trim() + "." + Str(c mod nT).Trim()
  c = c - 6 * nT
  if c < nH * nHF then return "hv" + Str(Int(c / nHF)).Trim() + "." + Str(c mod nHF).Trim()
  c = c - nH * nHF
  if c < 6 * nH then return "in" + Str(Int(c / (2 * nH))).Trim() + Str(Int(c / nH) mod 2).Trim() + "." + Str(c mod nH).Trim()
  c = c - 6 * nH
  return "out" + Str(Int(c / (2 * nH))).Trim() + Str(Int(c / nH) mod 2).Trim() + "." + Str(c mod nH).Trim()
end function

sub printStats()
  msg = Str(Int(m.ticks / m.statT * 10) / 10) + " frames/s, sim " + Str(Int(m.workMs / m.ticks * 10) / 10) + " ms, frame" + Str(m.hMin) + "-" + Str(m.hMax).Trim() + " ms, long" + Str(m.hN)
  print "clown: STATS " + msg
  if m.bench >= 0 and m.panel <> invalid then
    K = m.layers.Count()
    what = "backdrop only"
    if m.bench >= 1 and m.bench <= K then what = "+ layer " + Str(m.bench).Trim() + " (" + Str(countVisible()).Trim() + " tentacles, " + Str(Int(visibleArea() * 10) / 10).Trim() + " screens of pixels)"
    if m.bench > K then what = "+ 4 fish"
    m.benchLines.Push("step " + Str(m.bench).Trim() + " " + what + ": " + msg)
    m.label.text = m.benchLines.Join(Chr(10))
    m.panel.height = 30 + 36 * m.benchLines.Count()
  end if
  ' distinct poses a second per state, over all fish (each count is a change of the main picture)
  pm = "clown: poses/s"
  for each k in ["swim", "slowing", "still", "turn"]
    ps = m.poseStats[k]
    if ps.t > 0.5 then pm = pm + " " + k + Str(Int(ps.n / ps.t * 10) / 10) else pm = pm + " " + k + " -"
  end for
  print pm
  ' meta.debug: show the measurements on screen as well (the debug console doesn't reliably carry them)
  if m.meta.DoesExist("debug") and m.panel <> invalid then
    if m.meta.debug then
      m.flkT = m.flkT + m.statT
      fl = "flicker: back-and-forth " + Str(m.flkN).Trim() + " in " + Str(Int(m.flkT)).Trim() + " s, frames not loaded " + Str(m.blankN).Trim() + "  sheets:"
      for each hd in m.holders
        fl = fl + " " + hd.loadStatus.Left(4)
      end for
      fl = fl + Chr(10) + "longest in one spot " + Str(Int(m.stayMax * 10) / 10).Trim() + " s, speed avg " + Str(Int(m.vSum / (m.vT + 0.001) * 100) / 100).Trim() + " max " + Str(Int(m.vMax * 100) / 100).Trim()
      fl = fl + Chr(10) + m.stuck
      fl = fl + Chr(10) + "not loaded by sheet:"
      for each kk in m.blankBy
        fl = fl + "  " + kk + " x" + Str(m.blankBy[kk]).Trim()
      end for
      m.panel.visible = true : m.label.text = "STATS " + msg + Chr(10) + pm.Replace("clown: ", "") + Chr(10) + fl + Chr(10) + m.flk.Join(Chr(10))
      m.panel.height = 30 + 36 * (6 + m.flk.Count())
    end if
  end if
  ' where the fish are (debug console): screen position, distance from the camera, drawing slot / tentacles, state
  for each f in m.fish
    st = "swim" : if f.hover > 0 then st = "pause"
    if f.tT >= 0 then st = "turn"
    print "clown: fish "; f.i; " at"; Int(f.sx); ","; Int(f.sy); " d"; Int(f.dist * 10) / 10; " slot"; f.slot; "/"; m.items.Count(); " "; st; " k"; Int(f.sk * 100) / 100
  end for
  m.ticks = 0 : m.workMs = 0 : m.statT = 0.0 : m.hMax = 0 : m.hN = 0 : m.hMin = 999
end sub

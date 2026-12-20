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
  m.bg = m.world.createChild("Poster")
  m.bg.uri = img(m.meta.bg) : m.bg.width = m.W : m.bg.height = m.H
  m.wait.Push(m.bg)
  ' tentacle layers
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
      items.Push({p: p, x: it.x, y: it.y, a0: it.a0, amp: it.amp, ph: it.ph, rot: it.a0, bend: 0.0})
    end for
    m.layers.Push({g: g, items: items})
  end for
  m.front = m.world.createChild("Group")   ' fish in front of every layer
  ' fish sheets (each at most screen size: bigger textures may be scaled down on some devices)
  m.fm = m.meta.fish
  m.sheetUri = []
  for each sh in m.fm.sheets
    m.sheetUri.Push(img(sh.uri))
  end for
  m.fish = []
  for i = 0 to m.meta.nFish - 1
    m.fish.Push(newFish(i))
  end for
  m.cover = m.top.createChild("Rectangle") : m.cover.width = m.W : m.cover.height = m.H : m.cover.color = "0x020A05FF"
  m.fadeDir = 2 : m.fade = 1.0 : m.waitT = 0.0
  ' stats & benchmark
  m.T = 0.0 : m.ticks = 0 : m.workMs = 0 : m.statT = 0.0 : m.hMax = 0 : m.hN = 0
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
  m.timer = m.top.createChild("Timer")
  m.timer.duration = 0.033
  m.timer.repeat = true
  m.timer.observeField("fire", "onTick")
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
function newFish(i as integer) as object
  f = {i: i, x: rr(300, 1620), y: rr(250, 830), z: rr(1.5, m.layers.Count() - 0.3), h: rr(0, m.TAU), v: 0.0, ph: rr(0, m.TAU)}
  f.tx = f.x : f.ty = f.y : f.tz = f.z : f.timer = 0.0 : f.hover = 0.0 : f.pitch = 0.0 : f.li = -2 : f.tint = -1
  f.tT = -1.0 : f.h0 = f.h : f.tE = 0.0 : f.tDur = 0.3
  f.hd = Int(f.h / m.TAU * m.meta.fish.nH + 0.5) mod m.meta.fish.nH : f.hp = f.hd : f.ht = 1.0
  f.g = m.world.createChild("Group")
  f.wins = []
  ' each window holds one Poster per sheet and shows only the one it needs: setting a Poster's uri to another sheet
  ' makes the TV decode that whole sheet again (measured: several 2048 px reloads a second), toggling visibility doesn't
  for wi = 0 to 3
    w = f.g.createChild("Group")
    ps = []
    for si = 0 to m.sheetUri.Count() - 1
      p = w.createChild("Poster") : sh = m.fm.sheets[si]
      p.uri = m.sheetUri[si] : p.width = sh.w : p.height = sh.h : p.visible = false
      if i = 0 and wi = 0 then m.wait.Push(p)
      ps.Push(p)
    end for
    f.wins.Push({w: w, ps: ps, p: ps[0], sheet: -1, cell: -1, cw: -1, ch: -1, on: true, sx: 1.0})
  end for
  pickTarget(f)
  return f
end function

sub pickTarget(f as object)
  K = m.layers.Count()
  f.tx = cl(f.x + rr(-700, 700), 160, 1760)
  f.ty = cl(f.y + rr(-300, 300), 180, 900)
  r = Rnd(0)
  if r < 0.15 then
    f.tz = rr(0.6, 1.4)
  else if r < 0.4 then
    f.tz = rr(K - 0.2, K + 0.4)
  else
    f.tz = rr(1.6, K - 0.3)
  end if
  f.timer = rr(3, 9)
  f.hover = 0.0
  if Rnd(0) < 0.35 then f.hover = rr(1.5, 4)
end sub

' heading h: 0 = facing right, pi/2 = facing the camera, pi = facing left, 3pi/2 = facing away (the sheet's order)
sub updFish(f as object, dt as float)
  f.timer = f.timer - dt
  if f.hover > 0 then f.hover = f.hover - dt
  dx = f.tx - f.x : dy = f.ty - f.y : dz = (f.tz - f.z) * 260
  d = Sqr(dx * dx + dz * dz)
  if f.timer < 0 or (d < 40 and Abs(dy) < 40) then pickTarget(f)
  want = 0.0
  if f.hover <= 0 then want = cl(d / 200, 0, 1) * 130
  ' turning, the way clownfish do it: hold a heading, then turn in one quick flick (eased in and out) when the target
  ' is more than ~12 degrees off. A slow, steady swivel showed each rendered view for several frames (robotic); a
  ' flick passes a new view nearly every frame. Hovering fish turn too, at a gentler pace.
  if f.tT >= 0 then
    f.tT = f.tT + dt / f.tDur
    k = cl(f.tT, 0, 1) : k = k * k * (3 - 2 * k)
    f.h = f.h0 + f.tE * k
    if f.tT >= 1 then f.tT = -1.0
  else if d > 20 then
    th = atan2(dz, dx)
    e = th - f.h
    if e > 3.14159 then e = e - m.TAU
    if e < -3.14159 then e = e + m.TAU
    if Abs(e) > 0.21 and (f.hover <= 0 or Abs(e) > 1.2) then
      f.h0 = f.h : f.tE = e : f.tT = 0.0
      f.tDur = cl(0.14 + Abs(e) / 3.14159 * 0.36, 0.16, 0.5)
      if f.hover > 0 then f.tDur = f.tDur * 1.8
    end if
  end if
  if f.h < 0 then f.h = f.h + m.TAU
  if f.h >= m.TAU then f.h = f.h - m.TAU
  f.v = f.v + (want - f.v) * cl(dt * 1.5, 0, 1)
  f.x = f.x + Cos(f.h) * f.v * dt
  f.z = cl(f.z + Sin(f.h) * f.v * dt / 260, 0.3, m.layers.Count() + 0.5)
  vy = cl(dy * 0.6, -60, 60)
  if f.hover > 0 then vy = vy + Sin(m.T * 3.1 + f.i) * 12
  f.y = f.y + vy * dt
  f.pitch = f.pitch + (cl(-vy / 400, -m.fm.tilt, m.fm.tilt) * Cos(f.h) - f.pitch) * cl(dt * 3, 0, 1)
  ef = cl(f.v / 120, 0, 1)
  f.ph = f.ph + m.TAU * m.fm.beat * (0.45 + 0.75 * ef) * dt
  if f.ph >= m.TAU then f.ph = f.ph - m.TAU
end sub

sub setWin(win as object, cell as integer, op as float, sx as float)
  c = m.fm.cells[cell]   ' [sheet, x, y, w, h, ax, ay]
  if win.cell <> cell then
    if win.sheet <> c[0] then
      win.p.visible = false
      win.sheet = c[0] : win.p = win.ps[c[0]] : win.p.visible = true
    end if
    win.p.translation = [-c[1], -c[2]]
    if c[3] <> win.cw or c[4] <> win.ch then
      win.cw = c[3] : win.ch = c[4] : win.w.clippingRect = [0, 0, c[3], c[4]]
    end if
    win.w.translation = [-c[5], -c[6]]
    win.w.scaleRotateCenter = [c[5], c[6]]
    win.cell = cell
  end if
  if Abs(sx - win.sx) > 0.002 then
    win.sx = sx : win.w.scale = [sx, 1.0]
  end if
  ' a view that contributes almost nothing isn't drawn at all (each one costs its full area in fill)
  show = op > 0.04
  if show <> win.on then
    win.on = show : win.w.visible = show
  end if
  if show then win.p.opacity = op
end sub

sub drawFish(f as object)
  K = m.layers.Count()
  ' which group: inside layer floor(z) (after its tentacles) or in front of everything
  li = Int(f.z) : if li > K - 1 then li = K
  if li <> f.li then
    par = f.g.getParent()
    if par <> invalid then par.removeChild(f.g)
    if li >= K then
      m.front.appendChild(f.g)
    else
      m.layers[li].g.appendChild(f.g)
    end if
    f.li = li
  end if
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
  ff = f.ph / m.TAU * nF : f0 = Int(ff) : b = ff - f0 : f0 = f0 mod nF : f1 = (f0 + 1) mod nF
  ' up to four views (new and old heading x two swim frames). Views under 4% are dropped (each costs its full area in
  ' fill) and the rest renormalised; the heaviest is drawn as the opaque base and each further one "over" it at
  ' w / (sum of weights so far), which gives each its weight on opaque pixels
  t = f.ht
  cells = [f.hd * nF + f0, f.hd * nF + f1, f.hp * nF + f0, f.hp * nF + f1]
  sxs = [sxd, sxd, sxp, sxp]
  ws = [t * (1 - b), t * b, (1 - t) * (1 - b), (1 - t) * b]
  order = [0, 1, 2, 3]
  for i = 1 to 3        ' sort by weight, heaviest first (insertion sort of 4)
    j = i
    while j > 0
      if ws[order[j]] <= ws[order[j - 1]] then exit while
      t0 = order[j] : order[j] = order[j - 1] : order[j - 1] = t0 : j = j - 1
    end while
  end for
  acc = 0.0
  for i = 0 to 3
    k4 = order[i] : wk = ws[k4]
    if wk < 0.04 and i > 0 then
      setWin(f.wins[i], cells[k4], 0.0, 1.0)
    else
      acc = acc + wk
      op = 1.0 : if i > 0 then op = wk / acc
      setWin(f.wins[i], cells[k4], op, sxs[k4])
    end if
  end for
  ' nearer fish are larger and clearer; further ones smaller and greener
  zk = 0.62 + 0.38 * cl(f.z / K, 0, 1.1)
  ' perspective: higher on screen is further from the camera (meta.persp: distance = a + b * y)
  yk = 1.0
  if m.meta.DoesExist("persp") then
    pp = m.meta.persp
    yk = cl(pp.dref / (pp.a + pp.b * f.y), 0.55, 1.35)
  end if
  s = zk * yk * m.fm.scale
  f.g.scale = [s, s]
  f.g.rotation = f.pitch
  f.g.translation = [f.x, f.y]
  t = Int(cl(f.z / K, 0, 1) * 3.99)
  tints = ["0x8FB09AFF", "0xB4CCBBFF", "0xD8E6DCFF", "0xFFFFFFFF"]
  if t <> f.tint then
    f.tint = t
    for each w in f.wins
      for each p in w.ps
        p.blendColor = tints[t]
      end for
    end for
  end if
end sub

' ---------------------------------------------------------------------------- tick
sub onTick()
  rawMs = m.clock.TotalMilliseconds()
  dt = rawMs / 1000.0
  m.clock.Mark()
  if rawMs > m.hMax then m.hMax = rawMs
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

sub printStats()
  msg = Str(Int(m.ticks / m.statT * 10) / 10) + " ticks/s, sim " + Str(Int(m.workMs / m.ticks * 10) / 10) + " ms/tick, worst" + Str(m.hMax) + " ms, long ticks" + Str(m.hN)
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
  m.ticks = 0 : m.workMs = 0 : m.statT = 0.0 : m.hMax = 0 : m.hN = 0
end sub

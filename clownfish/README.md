# Clownfish (second screensaver)

A photoreal close-up: four clownfish weaving through a bubble-tip anemone that fills the whole screen, passing in
front of some tentacles and behind others. Fewer assets than Roku Reef, each of much higher quality, and everything
moving smoothly at 60 fps on the TV.

![Clownfish running on a Roku TV: four clownfish at different angles among the green bulbs of a bubble-tip anemone](docs/screenshots/tv-four-fish.jpg)

| Slipping behind a tentacle | Seen head-on and tail-on |
|---|---|
| ![A clownfish half hidden behind an anemone bulb, with three more around it](docs/screenshots/tv-behind-tentacle.jpg) | ![Clownfish swimming toward and away from the camera among the anemone bulbs](docs/screenshots/tv-turning.jpg) |

*Screenshots from the TV (TCL Roku TV, Roku OS 16).*

**▶ [Watch it live in your browser](https://bfaure.github.io/roku-reef/clownfish/web/)**: `web/index.html` is a port of the
TV app that draws the same images with the same movement code (click for full screen, D for the frame rate). Locally:
`python3 -m http.server` in the repository root, then open http://127.0.0.1:8000/clownfish/web/.

## How it works

**Live on the TV, pre-rendered in Blender.** The TV can't render 3D, so everything that needs real lighting is
rendered once on the Mac with Blender (Cycles), and the TV moves and layers those images in real time. The movement is
generated live (pseudo-random), so nothing repeats and no video needs storing.

- **Anemone** (`blender/anemone_scene.py`, `tools/bake_anemone.py`): a procedural bubble-tip anemone (*Entacmaea
  quadricolor*). Every tentacle is real geometry, a stem swelling into a slightly lopsided bulb with a pigmented tip,
  made of translucent tissue (subsurface scattering) with a wet coat, glowing rims where light passes through the thin
  wall, fine lengthwise lines and a pink tip, varied in shape, length and colour (emerald to olive), with a soft lens
  blur. On the TV it's an opaque backdrop (the deep part of the bed,
  with the chosen tentacles hidden from the camera but still casting their shadows) plus 54 surface
  tentacles as separate cut-outs that each sway about their base. Whatever is in front of a swaying tentacle is a
  cut-out too: the backdrop is drawn behind everything, so a backdrop bulb that looked nearer used to act further away.
  Which one is in front is measured from a depth render, and tentacles are moved apart so none pass through another.
- **Clownfish** (`tools/fish_prep.py`, `blender/fish_model.py`): a 3D model built from a high-resolution photo. The
  side photo becomes a two-sided surface at the real thickness of a clownfish (an elliptical body about 42% as wide as
  it is deep, thin translucent fins), with the photo's detail on both flanks. The pectoral fins are separate, hinged
  parts; the body under them was painted in.
- **Fish views** (`tools/bake_fish.py`): 840 renders packed into 8 sheets:
  - swimming: 12 headings x 16 tail-beat frames
  - turning: three body poses (a C-shaped wind-up, a mid-whip and the power stroke of the tail) x 2 directions x 64
    angles, plus in-between curls at the start and end of a turn
  - hovering and slow swimming, rowing with the pectoral fins: 12 headings x 12 even steps of one stroke, played back
    and forth and blended, so slow movement stays smooth (evenly timed frames of a loop jumped mid-stroke)
- **TV app** (`roku/`):
  - The fish live in the same 3D space as the anemone, projected with the Blender camera. Each fish is drawn between
    the right two tentacles for its depth, moving past one tentacle at a time (and only when it isn't overlapping
    it), so it never pops in front of or behind a tentacle. While they overlap, the fish is held on the side it's drawn on,
    and it stays nearer than the backdrop's bulbs (`far` in `meta.json`).
  - Turns are flick turns, timed to the tail beat: the fish curls into a C, swings round and drives out with a power
    stroke, with each pose shown on its own (blending two body shapes showed the tail twice).
  - Now and then a fish snuggles up against a bulb and wriggles there, pushing it about. Small fish give way to bigger
    ones.
  - An unhurried pace: mostly a gentle cruise, often a slow meander rowing with the pectoral fins (the tail nearly
    still), sometimes a brisker swim, and short pauses. Fins slow down with the fish. Fish keep apart, steer around
    one another and always have somewhere to go.
  - Each fish takes the brightness of the anemone around it (`light` in `meta.json`) and drops a soft shadow on the
    bulbs below it. Bulbs lean aside as a fish brushes past and swing back. The fish come in four sizes, as in a real
    group. The light on the tentacles drifts slowly, and a few specks float in the water.
  - Every 1.5 to 3 minutes a current sweeps across: the tentacles lean with it one after another and swing back, and it
    carries the fish and specks along a little (C starts one in the browser version).
  - Updates are tied to the display (60 frames a second, or 50 when the TV runs at 50 Hz), and every kind of movement shows at least 30 distinct
    poses a second.

**TV limits that shaped it** (TCL 65S425): about 4 screens of transparent pixels a frame, 84 MB of texture memory (the
TV starts dropping and reloading images above about 74 MB, so the app stays near 71 MB), images at most 1920x1080.
Renders are kept in `blender/bake/` (not committed): an interrupted bake carries on where it stopped, and `--fresh` starts
over. Bakes run one Blender at a time: several at once starved the Mac's screen of the GPU and crashed it.
Every fish sheet is kept loaded (a tiny copy of each sits under the backdrop), fish views are never rotated (a rotated
window shows neighbouring views in its corners), and a sheet that isn't in use is parked rather than hidden (a hidden
image takes a few frames to come back).

The browser sketch in `poc/` was the first draft of the layout (tentacles drawn in code); the Blender renders
replaced its drawing. Renders in `blender/tests/` show the progress.

## Tools

| | |
|---|---|
| `blender/anemone_scene.py` | render the anemone: `Blender -b -P clownfish/blender/anemone_scene.py -- --out x.png --res 1 --samples 128` |
| `tools/bake_anemone.py` | turn the anemone into the TV images: choose the tentacles, render backdrop and cut-outs, pack (`--stage pack` to re-pack) |
| `tools/fish_prep.py` | prepare the clownfish photo (pectoral fin cut out, body painted in, thickness map) into `blender/fish/` |
| `blender/fish_model.py` | render the 3D clownfish: `-- --out x.png --headings 0,90,180 --phase 0.25 [--pose C\|M\|S --dir 1 --curl 1]` |
| `tools/bake_fish.py` | render and pack every fish view for the TV app (`--swim-only`, `--turn-only`, `--hover-only`, `--ends-only`, `--pack-only`) |
| `tools/turn_sim.py` | draw a turn frame by frame exactly as the TV does and flag any jumps between frames (writes a filmstrip) |
| `tools/tv_perf_test.sh` | install the app on the TV, record its benchmark (frame rate per layer, texture memory), reinstall Roku Reef |
| `tools/make_test_assets.py` | stand-in images at the planned sizes and counts, for TV performance tests |

`Blender` is `/Applications/Blender.app/Contents/MacOS/Blender` (5.3).

**On the TV:** `APP=clownfish/roku ROKU_IP=... ROKU_PASS=... tools/deploy_roku.sh` installs it as a screensaver (add
`--app` to run it as an app). Developer Mode allows one sideloaded app, so installing this replaces Roku Reef, and the
screensaver has to be chosen again afterwards (Settings > Theme > Screensavers). Setting `"debug": true` in
`roku/images/meta.json` shows a measurement panel: frame rate, poses a second per movement, flicker (pictures not
loaded, poses flipping back and forth), the longest time any fish stayed in one spot, and average speed.

## Credits

- Clownfish photo: [Amphiprion ocellaris (Clown anemonefish) Nemo](https://commons.wikimedia.org/wiki/File:Amphiprion_ocellaris_(Clown_anemonefish)_Nemo.jpg)
  by Nick Hobgood, CC BY-SA 3.0 (cut out, mirrored, pectoral fin separated, body painted in under it, mapped onto a
  3D model).
- The anemone is generated in Blender; the classic Apple clownfish wallpaper was used only as a colour reference.

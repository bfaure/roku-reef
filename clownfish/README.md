# Clownfish (second screensaver, work in progress)

A photoreal close-up: three or four clownfish weaving through a bubble-tip anemone that fills the whole screen,
passing in front of some tentacles and behind others. Fewer assets than Roku Reef, each of much higher quality, and
everything moving smoothly at 30 fps.

![Blender render of the anemone (with a flat clownfish photo for scale)](blender/tests/05_emerald_full.jpg)

![The 3D clownfish from eight headings](blender/tests/06_fish_turntable.jpg)

## How it works

**Live on the TV, pre-rendered in Blender.** The TV can't render 3D, so everything that needs real lighting is
rendered once on the Mac with Blender (Cycles), and the TV moves and blends those images in real time. The movement is
generated live (pseudo-random), so nothing repeats and no video needs storing.

- **Anemone** (`blender/anemone_scene.py`): a procedural bubble-tip anemone (*Entacmaea quadricolor*). Every tentacle is
  real geometry, a stem swelling into a slightly lopsided bulb with a pigmented tip, made of translucent tissue
  (subsurface scattering) with a wet coat, glowing rims where light passes through the thin wall, and fine wandering
  lines running out from the tip. Lit from above and behind, with a real lens blur. On the TV it becomes an opaque
  backdrop (the deep part of the bed) plus layers of tentacle images that each sway smoothly about their base.
- **Clownfish** (`tools/fish_prep.py`, `blender/fish_model.py`): a 3D model built from a high-resolution photo. The
  side photo becomes a two-sided surface at the real thickness of a clownfish (an elliptical body about 42% as wide as
  it is deep, thin translucent fins), with the photo's detail on both flanks. The pectoral fins are separate, hinged
  parts; the body under them was painted in. It swims with a wave travelling back along the body and alternating
  pectoral strokes, and can be rendered from any heading: side-on, head-on, tail-on and everything between.
- **TV app** (`roku/`): the fish are baked at 16 headings x 12 swim frames (`tools/bake_fish.py`). Each fish on screen
  blends its two nearest headings and two nearest swim frames, so it turns and swims with no visible steps. A fish
  has a depth and is drawn inside the matching tentacle layer, so the layers in front of it hide it.

The browser prototype in `poc/` was the first sketch of the layout (tentacles drawn in code); the Blender renders
replace its drawing.

## Tools

| | |
|---|---|
| `blender/anemone_scene.py` | render the anemone: `Blender -b -P clownfish/blender/anemone_scene.py -- --out x.png --res 1 --samples 128 [--fish photo.png]` |
| `tools/fish_prep.py` | prepare the clownfish photo (pectoral fin cut out, body painted in, thickness map) into `blender/fish/` |
| `blender/fish_model.py` | render the 3D clownfish: `-- --out x.png --headings 0,90,180 --phase 0.25 [--sheet]` |
| `tools/bake_fish.py` | bake all fish views into sheets for the TV app (`roku/images/`) |
| `tools/make_test_assets.py` | stand-in images at the planned sizes and counts, for TV performance tests |
| `tools/tv_perf_test.sh` | install the app on the TV, record its benchmark (frame rate per layer, texture memory), reinstall Roku Reef |

`Blender` is `/Applications/Blender.app/Contents/MacOS/Blender` (5.3). Renders in `blender/tests/` show the progress.

**On the TV:** Developer Mode allows one sideloaded app, so installing this replaces Roku Reef (the test script puts
Roku Reef back afterwards). `tools/deploy_roku.sh` takes `APP=clownfish/roku` to deploy this app.

## Credits

- Clownfish photo: [Amphiprion ocellaris (Clown anemonefish) Nemo](https://commons.wikimedia.org/wiki/File:Amphiprion_ocellaris_(Clown_anemonefish)_Nemo.jpg)
  by Nick Hobgood, CC BY-SA 3.0 (cut out, mirrored, pectoral fin separated, body painted in under it, mapped onto a
  3D model).
- The anemone is generated in Blender; the classic Apple clownfish wallpaper was used only as a colour reference.

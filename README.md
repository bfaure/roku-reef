# Roku Reef

A photoreal, never-repeating coral reef screensaver. Real photo cut-outs of fish, corals and creatures are animated procedurally: the fish swim with lateral tail motion, school, graze and flee. In the browser the reef is generated fresh each time; on the TV the scenery comes from pre-rendered reef layouts, while the creatures still move and behave live. The goal is to run it as a screensaver on a Roku TV.

**▶ Watch both screensavers live in your browser: [bfaure.github.io/roku-reef](https://bfaure.github.io/roku-reef/)** ([Roku Reef](https://bfaure.github.io/roku-reef/poc/) · [Clownfish](https://bfaure.github.io/roku-reef/clownfish/web/)). Nothing there is a video: the movement is generated as you watch. Click inside for full screen.

**Status:** the browser prototype in `poc/` is the reference, and it carries every visual improvement made for the TV. The Roku app in `roku/` is a working port: it runs at about 30 updates per second on an entry-level Roku TV and can be set as the screensaver. See [Getting it onto a Roku TV](#getting-it-onto-a-roku-tv).

![Roku Reef running on a Roku TV: a blacktip reef shark and a sea turtle over the reef, with a treasure chest on the sand](docs/screenshots/roku-clear-shark-turtle.jpg)

<sub>These first three screenshots are taken on the TV itself (a TCL Roku TV) with the Roku's developer screenshot tool (`tools/tv_screenshots.sh`).</sub>

| A manta ray passing over | The second reef layout |
|---|---|
| ![Manta ray, blue tang and clownfish over the reef](docs/screenshots/roku-clear-manta.jpg) | ![Blue tang and Moorish idol over a reef with a large brain coral and sea fan](docs/screenshots/roku-clear-reef2.jpg) |

**The same look in the browser prototype** (December 2026, with every improvement since the TV screenshots above: the
smoother shark, true-colour clownfish, solid jellyfish, fold-free turns):

| Shark, turtle, angelfish, Moorish idol and clownfish | A manta ray, clownfish and yellow tang |
|---|---|
| ![Browser prototype: a blacktip reef shark and a sea turtle over the reef, with an angelfish, a Moorish idol and clownfish in their anemones](docs/screenshots/browser-shark-turtle.jpg) | ![Browser prototype: a manta ray over the reef, clownfish in an anemone, a yellow tang and a solid golden jellyfish](docs/screenshots/browser-manta.jpg) |

The TV build uses the **clear** look shown above: open water, a crisp reef, and fewer, bigger fish. The original deep-reef look is still one setting away: `LOOK=reef` (see the **Look** note under [Getting it onto a Roku TV](#getting-it-onto-a-roku-tv)).

<details><summary>Original deep-reef look</summary>

![The original look: three hazy reef layers from edge to edge, with darker, bluer water](docs/screenshots/roku-reef-look.jpg)

</details>

---

**Also in this repo:** [`clownfish/`](clownfish/README.md), a second screensaver: a photoreal close-up of clownfish
weaving through a bubble-tip anemone, rendered in Blender and animated live on the TV at 60 fps
([watch it live](https://bfaure.github.io/roku-reef/clownfish/web/)).

[![Clownfish running on a Roku TV: four clownfish among the green bulbs of a bubble-tip anemone](clownfish/docs/screenshots/tv-four-fish.jpg)](clownfish/README.md)

## Run the prototype (Mac / any desktop browser)

**Quickest:** [watch it online](https://bfaure.github.io/roku-reef/poc/), or open `poc/index.html` in Chrome.

```bash
open -a "Google Chrome" poc/index.html
```

**Recommended (needed for the `?bench` / `?fpsprof` debug modes):** serve it locally.

```bash
cd poc && python3 -m http.server 8765
# then visit http://127.0.0.1:8765/
```

The scene renders at 1920×1080 and scales to fit the window. Go full screen (⌃⌘F) for screensaver mode.

> **Frame rate:** Chrome caps animations at 30 fps when Energy Saver is on (automatically below 20% battery). Plug in, or turn it off in Chrome → Settings → Performance.

### Keyboard controls

| Key | Action |
|---|---|
| **S** | send a shark past |
| **T** | sea turtle |
| **M** | manta / eagle ray |
| **J** | jellyfish |
| **O** | bring the octopus out at the centre of the screen |
| **C** | start a chase between two fish |
| **R** | drift (fade) to a newly generated reef |
| **N** | instantly load a new reef (new random seed) |
| **P** | pause |
| **F** | full screen (or click) |
| **D** | stats overlay (fps, seed, counts) |

### URL options

| Param | Meaning |
|---|---|
| `?seed=123` | reproducible reef layout |
| `?regen=1200` | seconds between automatic reef regenerations (default 20 min) |
| `?day=2400` | seconds per day-light cycle (default 40 min) |
| `?eggs=chest,bottle` | force specific easter eggs into the near reef (`all`, or any of `chest bottle anchor cannon amphora wheel helmet wreck`) |
| `?cam=750` | freeze the camera pan at this offset (0–1500), useful with `?t=` snapshots |
| `?look=reef` | the original deep-reef look. The default is `clear`, the look the TV uses (open water, crisp reef, fewer & bigger corals and fish). Presets live in `LOOKS` in `poc/index.html` |
| `?warm=0` | turn off the warm colour grade (the same grade the TV bake applies; default 1) |

Debug and test modes (for development): `?t=30` renders one frame after 30 simulated seconds (add `&spawn=1` to force a turtle, ray, jellies and octopus, or `&shark=25` to set when the shark arrives). The others are `?film=<species>[&turn=1][&peck=1]` (filmstrip of one fish), `?swimtest`, `?turntest=yellowtang,lion`, `?pitchtest`, `?raytest`, `?rigtest`, `?crawltest`, `?octotest`, `?eeltest&ext=.6`, `?eggtest` (every easter-egg prop on a plain backdrop), `?jellytest` (jelly pulse phases), `?sharklog`, `?bench` (per-stage cost; serve over http) and `?fpsprof` (real-fps sweep that toggles each feature).

---

## What's in the scene

- **Three parallax depth layers** (far / mid / near), with depth-of-field blur, water fog and a slow side-to-side camera pan.
- **Fish:** about 20 photo species, drawn as 2.5D sliced bodies (real lateral yaw while swimming; turns swing the head toward the camera with a head-on photo cross-fade where one exists) (tangs, angelfish, moorish idols, clownfish in anemones, lionfish, groupers, parrotfish, wrasse, triggerfish, puffers, anthias and chromis schools, damselfish clouds). They move with heading-based steering, turns, kick-and-glide gaits and body arcs when pitching. Grazers bite the coral (parrotfish leave grit puffs). Everything flees the shark.
- **Other creatures:** blacktip reef sharks, sea turtles (rigged flippers), manta and eagle rays, moon and golden jellies, moray eels in burrows, an octopus (crawls, camouflages, hides, inks), and crabs, hermit crabs, shrimp and (original look only) a lobster.
- **Reef:** procedurally generated, with about 40 photo coral and sponge types, rock and sand textures, tall pinnacles, see-through arches and caves.
- **Light:** god rays, caustics (original look only), surface shimmer, fish shadows, passing clouds, a slow midday-to-afternoon cycle and water surge.
- **Easter eggs:** every reef hides two or three sunken objects on the sand (and sometimes one on the middle reef): a treasure chest with spilled coins and a string of pearls, a message in a bottle that rocks in the surge, an anchor with its chain, a cannon, amphorae, a ship's wheel, or an old diving helmet. Roughly 40% of reefs also have a shipwreck in the distance. They're built from photo wood/rust textures, then silted, encrusted with algae and coral and half-buried. Gold and glass catch glints of sun, air escapes from the chest and helmet now and then, and a royal gramma may have moved into the helmet (or the chest). A new set appears every time the reef regenerates.

## Repository layout

```
poc/                     the prototype (open index.html)
  index.html             all simulation + rendering code
  eggs.js                easter eggs: procedural sunken props (chest, bottle, anchor, cannon, amphorae, wheel, helmet, wreck)
  v1.html                first vector-art prototype (historical)
  assets/fish/           normalized fish cut-outs + fish.js metadata
  assets/coral/          coral/sponge/anemone cut-outs + coral.js metadata
  assets/fx/             rays, turtles, jellies, crustaceans, octopus + fx.js
roku/                    the Roku app (SceneGraph/BrightScript): manifest, source/main.brs, components/ReefScene.*
  images/                baked by tools/bake_roku.py (generated, not committed)
tools/                   asset pipeline
  commons_search.py      search Wikimedia Commons -> contact sheets
  inat_search.py         search iNaturalist (CC0/BY/BY-SA, research grade) -> contact sheets
  fetch.py, fetch_inat.py  download chosen photos (records attribution)
  cutout.js              Apple Vision subject lift (run with: osascript -l JavaScript tools/cutout.js in.jpg out.png [largest|all|N])
  lumakey.py             alpha from brightness, for subjects shot on black
  normalize.py           fish cut-outs -> poc/assets/fish (flip/rotate/crop/trim)
  normalize_coral.py     coral cut-outs -> poc/assets/coral (edge feathering)
  make_fronts.py         head-on photos -> poc/assets/front (colour-matched to the side photo they pair with)
  bake_textures.py       ambientCG (CC0) PBR sets -> pre-lit rock/sand/pebble/wood/rust textures in poc/assets/tex
  hires_corals.py        re-fetch coral photos at full resolution + re-cut (feeds normalize_coral.py)
  make_credits.py        regenerate CREDITS.md
  bake_roku.py           render the Roku app's images with the prototype (drives poc/bake_roku.js in headless Chrome)
  deploy_roku.sh         zip roku/ and sideload it onto a Developer Mode Roku (ROKU_IP, ROKU_PASS)
  tv_screenshots.sh      install the app build, take README screenshots on the TV, reinstall the screensaver
  sheet.py               contact sheet of PNG cut-outs
assets_src/
  fish_config.json, coral_config.json   which source photo becomes which asset
  candidates/*.json, inat/*.json        saved search results (license + attribution)
CREDITS.md               attribution for every photo used
```

### Adding or replacing an animal or coral

1. Search: `python3 tools/inat_search.py assets_src/inat "key=Genus species"`, then look at `assets_src/inat/key_sheet.jpg`.
2. Download: `python3 tools/fetch_inat.py assets_src/inat assets_src/raw key:INDEX`.
3. Cut out: `osascript -l JavaScript tools/cutout.js "$PWD/assets_src/raw/i_key_INDEX.jpg" "$PWD/assets_src/cut/i_key_INDEX.png" largest`.
4. Add an entry to `assets_src/fish_config.json` or `assets_src/coral_config.json`, then run `tools/normalize.py` or `tools/normalize_coral.py`. Fish must end up **facing right**; use `"flip": true` or `"rot": deg` to fix them.
5. Run `python3 tools/make_credits.py`.

Notes: use `osascript` (JavaScript for Automation) for the cutout. `swiftc` currently fails on this Mac because of a Command Line Tools/SDK mismatch. Wikimedia rate-limits aggressively (HTTP 429), and iNaturalist is more reliable.

---

## Getting it onto a Roku TV

The Roku app lives in `roku/`. It is a SceneGraph/BrightScript port of the prototype. Roku can't draw per pixel, so
`tools/bake_roku.py` uses the prototype's own renderer (headless Chrome) to render everything into images first:

- **Reef variants** (two by default, each with its own easter eggs). Far layer: an opaque JPEG at half resolution. Mid layer: PNG tiles at 75% resolution, cropped to their content. Near layer: full-resolution PNG tiles. Swaying corals and anemones are separate sprites, and the eels get their own frames. Also the foreground bank, plus each band's heightmap and the anemone, bubble-vent and helmet positions.
- **Fish:** one sprite sheet per species. It holds 16 swim frames facing right, the same 16 mirrored (Roku can't mirror a sprite: a negative scale is ignored, or turns the sprite upside down once it's rotated), and 16 frames of the real 2.5D turn, played backwards for left-to-right turns. On the TV each fish is a clipped window onto its sheet, so a frame change just moves the sheet and fish animate at the full 30 fps without loading anything. `Group.clippingRect` is a screen-aligned box around the rotated window, so swim cells carry transparent gaps sized for the maximum tilt (0.3 rad). Grouper, triggerfish, parrotfish and lionfish are left out to fit texture memory.
- **Turtles, rays, jellies, octopus, crawlers:** frame loops. The octopus has a crawl cycle and a breathing idle; the crawlers have walk and claw-picking loops. Each jelly frame carries its own thrust value, so the bell moves in step with its stroke.
- **Light and particles:** bubble, god-ray, surface-shimmer, marine-snow and vignette sprites.

`roku/components/ReefScene.brs` ports the behaviour:
- steering, kick-and-glide, turns, schooling and damselfish clouds
- clownfish in their anemones, and the royal gramma in the diver's helmet
- moray eels that extend and retract and duck when the shark passes, and an octopus that emerges, breathes, crawls and hides
- crabs, a hermit crab, a lobster and a shrimp walking and picking along the sand
- sea fans, soft corals and anemones rocking with the surge, and sun glints on the treasure
- fleeing the shark, and passing turtles, rays and jellies
- bubbles, including air escaping from the chest and helmet
- god rays, surface shimmer, marine snow, day and cloud light changes
- parallax panning, and a fade to the other reef every 20 minutes

**Look:** the TV build uses the **clear** look by default, modelled on Roku's bright Aquatic Life aquarium. The changes:
- no distant reef layer, and a lower reef line, so the top of the screen is open water
- the middle reef layer stays full resolution, with little haze
- bigger, more widely spaced crest corals, and brighter water and sand
- no darkened screen edges
- fewer fish: 5 larger solo species that drift nearer and further, and small schools
- a slower camera pan and a steady bubble column
- sunlight from above: the tops of the corals and the rock ridge are lit warmer and brighter
- fish:
  - vivid colour: near-full saturation, much less belly darkening and blue wash, and light on top
  - a clearer tail beat
  - a cleaner turn: the whole fish narrows smoothly as it swings round, instead of folding at a hinge, which showed a hard vertical cut mid-turn
  - soft shadows on the reef below them when they swim close to it
- turtles, rays and mantas: 36 frames per stroke instead of 12, so poses no longer sit for half a second and cross-fade (they load one at a time, so this costs package space, not texture memory)
- jellyfish: twice the frames; solid instead of see-through (the browser glows them with a blend mode the TV doesn't have), the moon jelly milky white, and no stripes in the tentacles
- shadows only ever fall on the reef or sand: each sits below the lowest point of the reef surface across its width, fades on very uneven ground, and never crosses an arch opening. The shark, turtles and rays cast them too
- turns look less flat: the head swings round slightly ahead of the tail, the near end grows a little, and the narrow body is shaded like a rounded shape
- clownfish use the photo with true colours (the other one has a strong green cast), brightened to match the other fish
- the shark's tail has 16 frames (was 10, about 5 poses a second) cross-faded through two windows onto the same sheet. It's baked and shown a little smaller to pay for the frames
- no spiny lobster: its head-on photo (two long antennae in a V over splayed legs) read as a spider
- smoothness on the TV, measured with the hitch log (`reef: HITCH` lines and the `worst`/`long ticks` stats on port 8085):
  - jellyfish are capped at 6 and expire. They rise only a few pixels a second, so before they piled up into the dozens, each loading frames several times a second, and stutter grew the longer it ran
  - only one big visitor (shark, turtle or ray) is on screen at a time; two together overloaded the graphics for a few frames a second
  - the shark's sheet is loaded at start-up, because loading it on arrival stalled for ~120 ms
  - the turtle and ray frames are cropped to their content
- paler, sharper sand: twice the texture resolution, finer grain, and patches of coral gravel; the foreground bank is in focus instead of blurred and blue
- caustics were tried as two drifting copies of a light pattern but looked like webs sliding over the reef, so they're off (`caustics:false` in the bake's look settings). Convincing caustics would need an animated loop, which this TV's memory and drawing time can't afford

**In the browser:** the clear look is the prototype's default too, with the same improvements: the 1.25x zoom, the warm colour grade (an SVG filter on the canvas), bigger solo fish that drift nearer and further, the livelier tail beat, the fold-free turn (drawn live, and mirrored for left-to-right turns so the head always leads), true-colour clownfish, solid jellies, no lobster, no caustics, no vignette, the slower pan and the bubble column. It runs at 60 fps on a Mac. The TV-only compromises stay on the TV: fewer species, the frame counts, the jelly cap, one visitor at a time, and the shadow placement (the browser clips shadows to the reef's own outline, so they never fall on the water). The browser's fish shadows, turtles, rays and shark were already drawn live, so they needed no change.

To go back to the original deep-reef look, run `LOOK=reef python3 tools/bake_roku.py` and redeploy. The TV reads everything from `meta.look`, and nothing else changes.

The world is baked at 1.25x zoom (`?zoom=` in the bake), so corals and creatures are larger and natively sharp. Every baked image also gets a warmer colour grade (`?warm=`, default 1; 0 turns it off; the browser applies the same grade), which takes the blue cast off the reef and turns the open water teal. The splash screen, the load cover and the Scene background share one colour, so start-up goes straight from the splash to the reef fading in. Measured on a TCL 65S425 (an entry-level Roku TV), it runs steadily at 30 updates per second, with about 9 ms of script time per update, about 48 fish and about 70 MB of the TV's 84 MB texture memory. Drawing the layered reef alone takes about 22 ms per frame on that TV, so 60 Hz isn't reachable; a steady 30 looks smoother than an uneven 35-40.

**Performance notes (small Rokus):**
- Fill rate is the limit, so avoid full-screen alpha layers. Snow is about 35 small posters, and the vignette is four edge bands.
- Never set `opacity` on a Group. Roku composites it through an offscreen buffer that visibly tints the group's whole bounding box, so set it per Poster.
- Fish outside the view are simulated at a third of the rate.
- Other animated sprites (turtles, rays, jellies, eels, octopus, crawlers) blend between neighbouring frames so slow loops stay fluid. They are double-buffered: two Posters, with the hidden one loading the next frame. They swap only when it reports `loadStatus = "ready"`, because a plain `uri` swap blanks the Poster for a moment and flickers. One Poster per frame (about 1,600 nodes) was too much for this TV and corrupted the display.
- Never use a negative `scale` (see above).

### Step 1: enable Developer Mode on the TV (one time, free, no account needed)

1. On the Roku remote press: **Home ×3, Up ×2, Right, Left, Right, Left, Right**.
2. The Developer Settings screen appears. **Write down the IP address** shown.
3. Choose **Enable installer and restart**, accept the SDK license, and **set a password** (the username is always `rokudev`).
4. Your Mac and the TV must be on the same network.

### Step 2: bake and sideload

```bash
python3 tools/bake_roku.py                      # renders roku/images/ (about 10 s; needs Google Chrome)
ROKU_IP=192.168.1.x ROKU_PASS=yourpassword tools/deploy_roku.sh          # the screensaver (Settings > Theme > Screensavers)
ROKU_IP=192.168.1.x ROKU_PASS=yourpassword tools/deploy_roku.sh --app    # or: a home-screen app, for testing
```

`deploy_roku.sh` packages `roku/` (about 33 MB), deletes the previous dev app (the TV only has room for one package this size) and installs the new one. Pass `--bake` to re-bake first.

**Screensaver vs app:** tested on a TCL Roku TV (Roku OS 16.0.4), the package only appears in Settings → Theme → Screensavers when:
- the manifest has no `splash_*` keys (with them it was silently left out; the scene's own cover handles the start-up fade instead)
- it is a screensaver only: `title` + `screensaver_title` and `RunScreenSaver()`, with no `Main()` and no `mm_icon_*`. An app with an in-app screensaver gets a home-screen tile but isn't listed. The `title` is the name the list shows.

So the default build is the screensaver, and `--app` builds the home-screen app, which can be launched remotely for testing.

The default seeds (`6797,81645`) between them show all eight easter eggs. Other reefs: `python3 tools/bake_roku.py 111,222`. Debug output, including a stats line every 5 s, is on `nc <TV-IP> 8085`.

### Step 3: make it the screensaver

On the TV: **Settings → Theme → Screensavers → Roku Reef**, then set the wait time under **Change wait time**. Use **Preview** to watch it on demand. In the `--app` build, launched from the home screen, the remote controls are:

| Button | Action |
|---|---|
| **OK** | a turtle or ray swims past |
| **Play** | send a shark past |
| **Fast-forward** | fade to the other reef |
| **\*** | stats overlay |
| **Back** | exit |

**If it isn't in the screensaver list:** check that the manifest has no `splash_*` keys (see above). Roku's own sample (`rokudev/samples`, `screen savers/animated-screensaver`) is a quick way to check that the TV lists sideloaded screensavers at all.

A sideloaded app stays installed until you sideload another, or turn Developer Mode off.

### Optional: publish to the Roku Channel Store

Sideloading is enough for your own TV. To make it installable on any Roku, or to share it:

1. Create a free account at **developer.roku.com**, then enroll in the developer program and accept the agreements.
2. Package the app: on the TV's developer page, use **Packager**, which needs a signing key generated on the device (`genkey` over telnet port 8080). That produces a signed `.pkg`.
3. In the developer dashboard, create a new app, upload the `.pkg`, and fill in the store listing (icons, description, screenshots, privacy policy).
4. Submit it for **certification**. Roku's certification rules for screensavers are strict, and developers have reported false positives for standalone screensavers, so expect some back-and-forth. Keep only `screensaver_title` (no plain `title`) if static analysis flags it as an "in-channel screensaver".
5. Alternatively, publish as a **beta channel**: invite-only, without full certification, and limited to a set number of testers' devices.

**Licensing:** before distributing, make sure every photo's license allows it and that credits are shown (for example on a screensaver settings or about screen). See `CREDITS.md`. CC BY-SA images require derivatives to be shared under the same license.

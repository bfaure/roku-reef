# Clownfish (second screensaver, work in progress)

A close-up companion to Roku Reef: three or four clownfish weaving through a bubble-tip anemone that fills the whole
screen, passing in front of some tentacles and behind others. The colours are after the classic clownfish-in-anemone
photograph: deep green shadows between the bulbs, glowing yellow-green rims, a dark pore at each tip.

![Browser prototype: clownfish among glowing green bubble-tip anemone tentacles](preview.jpg)

**Status:** browser prototype only (`poc/index.html`). The Roku port comes once the look is settled.

## Run it

```bash
open -a "Google Chrome" clownfish/poc/index.html
```

Go full screen (⌃⌘F). Keys: **D** stats (fps), **N** a new anemone.

Debug: `?sprites=4` shows one layer's tentacle variants (`&rot=.3` rotated), `?only=5` / `?skip=5` draws only / all but one live layer, `?fish=0` hides the fish.

| Param | Meaning |
|---|---|
| `?view=0.45` | camera angle: `0` looks down onto the tentacle tips (like the classic photo), `1` is level with them, looking into the anemone; default 0.45 |
| `?fish=3` | number of clownfish (default 3 or 4) |
| `?seed=123` | reproducible anemone |
| `?t=8` | render one frame after 8 simulated seconds (for snapshots) |

## How it's built

- **Tentacles** are drawn procedurally, not photographed: each is an egg-shaped bulb (rounder seen from the tip, longer
  seen from the side) on a stalk that fades into the shadows, with fine ribs running out from the tip pore, a glowing
  translucent rim, a soft sheen from above and a soft dark halo that shades whatever is behind it. Each layer has 14
  shape/colour variants reused across the bed.
- **Stalks and bulbs are drawn in two passes per layer** (all stalks, then all bulbs), so a long stalk never cuts across a bulb that should be in front of it. Every tentacle image fades to transparent at its edges, and only concentric gradients are used (Chrome draws off-centre radial gradients with a visible seam), so no straight lines show when the tentacles sway.
- **Seven depth layers.** The two farthest are baked once into a blurred, darkened backdrop. Four sway live with a surge
  that travels across the bed, and the nearest is a sparse, out-of-focus layer in front of everything. Tentacles near a
  fish lean out of its way.
- **Clownfish** use one high-resolution side photo, drawn as a sliced 2.5D body like the reef screensaver: the tail beats
  with a travelling wave, and turns narrow the fish smoothly instead of folding it. Each fish has a depth: it's drawn
  between the layers either side of it, smaller and greener the deeper it is, and drifts between nestling deep in the
  tentacles and coming up to the front.
- It runs at 60 fps in Chrome on a Mac.

**For the TV:** the layers map onto Roku Posters (a tentacle sways by rotating about its base, which Roku does cheaply),
with the fish moved between layer groups as they change depth. Developer Mode allows only one sideloaded app at a time,
so this and Roku Reef can't both be installed that way: installing one replaces the other, unless one is published as a
private (beta) channel.

## Credits

- Clownfish photo: [Amphiprion ocellaris (Clown anemonefish) Nemo](https://commons.wikimedia.org/wiki/File:Amphiprion_ocellaris_(Clown_anemonefish)_Nemo.jpg)
  by Nick Hobgood, CC BY-SA 3.0 (cut out and mirrored).
- The anemone is drawn in code; the classic Apple clownfish wallpaper was used only as a colour reference.

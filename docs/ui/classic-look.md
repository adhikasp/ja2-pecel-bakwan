# The classic look

The native UI looks and is laid out like the original Jagged Alliance 2, in high definition. The art is newly made: no
original picture is upscaled, traced, filtered or used as an input (policy: [open-art.md](../plan/open-art.md)). Text is
always drawn live, so it is sharp at any size and in every language.

Tracking issue: #445. Tokens and components: [design-system.md](design-system.md).

## What the look is, in words

This list is the whole brief for the art. It describes materials and habits, never a particular picture.

| Element | Description |
|---|---|
| Plates | dark reddish-brown wood, scratched and scuffed |
| Frames | thin bevelled bronze, lit from the top left |
| Recesses | near black, or dark speckled stone |
| Item slots | stained khaki canvas in a thin metal edge |
| Buttons | olive-grey square stone with a pictogram pressed into it; text buttons are the same stone |
| Selected merc, sector, item | a gold edge and a yellow name |
| Clock, sector, money | green lit figures on black |
| Captions | small orange-brown capitals |
| Strategic map | a brass rail with studs around the map |
| Inventory | a plain clay body figure, slots around it, thin tan leader lines; on the map the figure stands in a dark recess between the armour and face slots, and the sector pool is a dark tray |
| Menus | a wooden frame around dark speckled stone |
| Laptop | a grey-brown moulded plastic casing around a sunk display, with small green lights |
| Laptop programs | square 1990s windows: grey faces, light top and left edges, dark bottom and right edges, a blue title bar |
| Web sites | one material each: steel, planks, slate, stone |

## Layout

| Screen | Arrangement |
|---|---|
| Battle | one wooden shelf along the bottom, 240dp high: squad numbers, a slot per merc (portrait, three upright bars for health, energy and morale, name and action points, two hands), stone buttons, radar at the right end |
| Map | the selected merc above the team list on the left, the map in its brass rail, and a deck along the bottom (104dp) with messages, clock, time buttons, money and the exits |
| Menus | a framed panel centred over the picture |
| Laptop | the casing fills the screen; inside the display a column of program icons on the left and one program window beside it; under the display the power and disk lights, date, balance, team, help and the way back to the map |

Kept from the newer interface, because the original had no equivalent or it reads better: six and more visible mercs on
wide screens, map pan and zoom, the sector panel, filters and search, tooltips, every hotkey, and the UI scale setting.
Status colours stay colour-blind safe.

## The art kit

18 pieces, drawn at 2 pixels per dp:

| Pieces | Kind |
|---|---|
| `wood`, `canvas`, `stone`, `slate`, `plastic` | tiles, stored as a wear layer over a mean colour |
| `frame`, `plate`, `gold`, `well`, `slot`, `button`, `button-on` | nine-patch frames |
| `rail-h`, `rail-v`, `rail-c` | the map's studded rail and its corner |
| `doll`, `doll-big`, `doll-female` | the body figures |

**Wear layers.** A tile is split into its mean colour, which is a token (`--c-panel`, `--c-canvas`, `--c-stone`,
`--c-slate`, `--lt-plastic`), and a mostly transparent picture of the grain and scratches. A hover, selected or drop colour is then only a
`background-color` change, and the same material shows through.

**How it is made.** `tools/assets/uikit/synth.py` computes a height map and colours for each piece from noise and simple
shapes. `render_kit.py` turns that into a mesh in Blender and lights it from the top left. `render_figure.py` models the
figures from ellipsoids. `pack.py` writes the final PNGs and `provenance.json` (author, method, seed, licence, inputs).
None of these scripts opens a game file.

```sh
blender --background --factory-startup --python tools/assets/uikit/render_kit.py -- RENDER_DIR
blender --background --factory-startup --python tools/assets/uikit/render_figure.py -- RENDER_DIR
python tools/assets/uikit/pack.py RENDER_DIR ../pecel-bakwan-gfx
```

**Where it lives.** In the art repository `pecel-bakwan-gfx` (CC BY-SA 4.0), so no picture enters this repository's
history. The build copies `kit/` from a checkout beside this one; set `JA2_GFX_DIR` for another place. Without a checkout
the UI draws procedural stand-ins of the same sizes: everything works, but it looks plainer. The golden pictures in
`tests/e2e/golden` are made with the kit present.

**CI and packages.** `.github/workflows/github-ci.yml` checks the art repository out at a pinned commit, so the Windows
and Linux packages contain the kit. When the art changes, push it there first, then move the pin (`ref:` in the step
"Checkout the art kit") in the pull request that uses it.

**Adding a piece.** Add it to `PIECES` in `synth.py`, to the lists in `pack.py` and to `kKit` in
`src/nativeui/UiCore.cc` with its stand-in and size, then use it as `kit-<name>` in the style sheets.

## What still comes from the player's files

Faces, item pictures, the map picture and the main menu background are read from the player's own installation at run
time, as before. They are content, not interface chrome, and replacing them is a separate piece of work (#339).

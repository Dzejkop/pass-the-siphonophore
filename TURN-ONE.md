# Siphonophore · Turn one

An open pond for 1–6 players. Each swimmer starts as one head. A single Lantern and Echo float nearby at mid depth. Everyone shares these two cells. All depths are open from the start, and there is no win condition.

Drag a cell onto your head or tail tip to attach it, or press **R** to collect nearby inactive cells. Click the Lantern to switch its light on or off. Click the Echo to record three seconds of flashes and play them on a loop. Click again to stop.

## Play

Import `project.godot` in **Godot 4.8 Standard** and press F5. Use the Compatibility renderer. For co-op on one computer, open two copies, select the two-person icon and choose **Host room** in the first, then enter the five-letter code in the second. Use separate visible windows. For a private LAN, see [the relay instructions](net/README.md). The host keeps the pond in memory for the duration of the room.

| Control | Action |
|---|---|
| WASD | Apply thrust. Release to coast or tap the opposite direction to brake. |
| Shift | Hold for a close-up. The camera fits your colony and hides the interface. Release to return. |
| Space | Flash once or hold a continuous glow. |
| Q / E or wheel | Rise or dive one plane. |
| Click | Toggle an attached or loose segment on your plane. |
| Drag | Pull free, park, or place beside your tail tip to attach. Pulling from the middle scatters the rest. |
| R | Whistle for loose, inactive segments within reach on this plane. A glowing beacon stays put. |
| H or Esc | Toggle the field guide for controls and current depth. In solo, **Reset pond** restores the starting layout. |
| M | Toggle audio. |

Another player can take a dropped segment. You cannot pull one directly off their body.

## Build and test

Install matching 4.8 export templates. Make the `build/web` directory first. From this directory run the following commands with Godot on your path.

```sh
godot --headless --import
godot --headless --script res://sim/test_pond.gd
godot --headless --script res://sim/test_swim.gd
godot --headless --script res://sim/test_keys.gd
godot --headless --script res://tools/test_cytosol.gd
godot --headless --script res://net/smoke.gd
godot --headless --export-release Web build/web/index.html
godot --headless --export-release Windows build/Siphonophore.exe
```

To check the optics after a renderer change, run the following in a graphical session with NumPy and Pillow installed. The test captures two complementary charts, with and without overlapping swimmers. It measures how much detail follows the bent ray and fails if the original image leaks through. Captures go to `build/optics` by default.

```sh
godot --resolution 1440x900 --script res://tools/test_optics.gd
python tools/assess_optics.py
```

Keep the executable, PCK and web directory together. Copy `tools/Play in browser.cmd` beside the executable for the optional Windows launcher. Include the font and engine notices when distributing. To test a web export from source, run `godot --headless -- --serve --www=/absolute/path/to/build/web` and open [localhost](http://127.0.0.1:9176/). Use a desktop browser with WebGL 2 and a keyboard and mouse. Background browser tabs can pause a host.

## Extending the game

- **Simulation** runs at 60 Hz in `sim/pond.gd`. The host applies a dictionary of commands per player. The same logic runs offline. World units are logical pixels, positive Y down. Depth is 0 low, 1 mid, 2 high. Put static geometry in `sim/habitat.gd` so collision and rendering agree.
- **Segments** have stable integer IDs. Use `segments.spawn(state, kind, position, depth)` for a loose cell or `segments.give(state, player_id, kind, position)` for an attached one. The two starter cells are created once in `Pond._init()`, independently of player joins. Implement activation and ongoing effects in `sim/segments.gd`. The player tail lists IDs in order. Look up the segment's current owner instead of caching who discovered it. A loose segment has owner zero. Add art for new types in `art/cells.gd` and `art/life.gdshader`.
- **Swimming** uses two 120 Hz substeps per host tick in `sim/swim.gd`. Thrust accelerates the head and water drag opposes its velocity. `MAX_SPEED`, `VISCOSITY` and `FORM_DRAG` set cruise speed and coasting distance. A brief reverse input adds braking force. Four alternating constraint passes per substep solve joint length, bending and collision. `test_swim.gd` measures acceleration, turn carry, glide, and joint stability. `test_keys.gd` exercises full traversals and tail handling on all three planes using discrete WASD inputs at three steering intervals.
- **Cell surfaces** are drawn in `art/cells.gd` and `art/life.gdshader`. A smooth maximum of squared heights joins adjacent segments. `membrane.gdshaderinc` uses the gradient to trace the front hit, solves for the far wall of the whole colony, and projects the exiting ray onto the pond. Adjust `eta` in `life.gdshader` to change the refractive index ratio. Keep the footprint within `MAX_OFFSET` in `cells.gd`.
- **Drawing order** matters. The first cell reads the complete pond including transparent scenery. Each overlapping colony refreshes the relevant part of the back buffer. The camera's plane draws last. The focus pass needs a fresh full copy before the HUD. These are screen-space optics. Each layer samples what has already been drawn, with mirrored edges if a ray leaves the viewport. An attached chain shares one optical surface until a join breaks or stretches beyond reach.
- **Fluid motion** stays on the client. `art/cytosol.gd` integrates a surface wave and six suspended vesicles using local accelerations and collision pressure. `suspension.gdshaderinc` traces the vesicles and samples the nucleus along the refracted ray. `glints.gdshaderinc` handles the curved surface reflections and nearby signals. These effects have no gameplay collision bodies and add no network traffic.
- **Habitat** uses an orthographic 3D camera. `art/colony.gdshader` renders the reef rocks. It shares lighting functions with the cell surface in `optics.gdshaderinc`. Local vortices in `art/current.gd` distort the water and carry particles in `drift.gd`. `lens.gdshader` diffuses highlights and adjusts focus with depth before the HUD draws.
- **Transport** lives in `net/`. The relay forwards opaque packets. The host sends snapshots at 30 Hz. Keep snapshot values Godot-serializable without objects. Bump Session.BUILD for incompatible changes. Guest disconnection releases their segments. Host departure closes the room.
- **Assets** are included. The optional Python generators in `tools/` use NumPy and Pillow. Run `reef_atlas.py` to rebuild `art/abyss.webp`, `cytoplasm.py` for `art/tissue.png`, `grow_plankton.py` for `art/plankton.webp`, or `synthesize_choir.py` for audio. In the tissue texture, red carries low-frequency displacement, green carries fibers and blue carries droplets. Keep mipmaps enabled on all three textures. Manrope's license is in `fonts/OFL.txt`. The original jam prompt is preserved in [README.md](README.md).

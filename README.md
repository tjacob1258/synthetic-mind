# Synthetic Mind

An experimental 3D simulation of hierarchical pattern recognition and
associative memory, inspired by Ray Kurzweil's *How to Create a Mind*. It is not
a model of the biological brain; see [LIMITATIONS](docs/LIMITATIONS.md).

![A drawing of a house lights up pixels, edges, shapes and the house concept, then the house memory](docs/images/recognition.png)

*A drawing of a house, recognized layer by layer from the bottom up, activates the
"house" memory.*

![Close-up of the house memory, its links, and a panel with its details](docs/images/memory.png)

*Activity spreads from "house" to linked memories. The panel on the right shows and
edits its links.*

**Status:** all eight planned phases are complete. The design is described in
[ARCHITECTURE](docs/ARCHITECTURE.md).

## Requirements

- Python 3.9 or later (no packages needed)
- Blender: tested on 5.2.1; 4.2 and later is the target
- Godot: tested on 4.7.2

## Run

On macOS, build the standalone app once, then open it. It needs neither Godot nor
this folder, and can be moved to Applications.

```bash
python3 tools/build_app.py
```

```bash
open "build/Synthetic Mind.app"
```

To run from the project instead, for example while changing it, import it once
and then start it:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path godot --import
```

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path godot
```

The app is signed for local use only, so other Macs will refuse to open it until
their owner allows it under Privacy & Security.

| To | Do this |
|---|---|
| Show a picture | Draw on the pad, open an image, drop a file on the window, or pick a starter drawing (1 to 8). Then press **Show to the mind** if you drew it |
| Teach | Type what the picture shows and press **Teach**. A few different examples help |
| Undo teaching | Open the concept or variant and press **Forget** |
| Find something | Type in the search field (`/`) and pick a result |
| Inspect a node | Click it. Double-click to go there |
| Link memories | Select one, then type the other's name under **Link to another memory** |
| Change or remove a link | Use its slider, or **x** |
| Save and reopen | **Save** (Cmd+S) and **Open** |
| Render it in Blender | **Export**; see below |
| Look inside | **Debug** (`` ` ``): event log, engine parameters, performance |
| Move around | Drag to turn, scroll to zoom, W A S D Q E to move, F for orbit or fly, H for the whole mind |
| Pause | Space. **Step** then runs one tick at a time |

The app reopens the mind you used last. The first time, it starts with one that has
learned one drawing for each of eight concepts; the links between its memories are
hand-written. **New** can start an empty one.

Images can be PNG, JPEG, WebP, BMP, TGA or SVG. Simple line drawings work best;
photos usually won't be recognized. Saved minds are JSON files in
`~/Library/Application Support/Godot/app_userdata/Synthetic Mind/minds/`.

## Test

```bash
python3 tools/test.py
```

This runs the tests in Python, Blender and Godot, and checks that all three read
the same spec. It also uses the whole app through simulated mouse and keyboard
events. Set `BLENDER_BIN` or `GODOT_BIN` if the apps are not found.

## Build the Blender mind

On macOS:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python-exit-code 1 --python blender/build_mind.py -- --still
```

This exports meshes and `layout.json` to `godot/assets/generated/`, and saves
`synthetic_mind.blend` and `still.png` in `blender/output/`. It draws a
**hand-written example**, not output from the engine. Add `--animation` for the
10-second loop (about 2 minutes on an M2).

To draw a real mind, show it a picture in the app, press **Export**, and pass the
file to Blender. Results are named after the file:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python-exit-code 1 --python blender/build_mind.py -- --snapshot ~/Desktop/my_mind.json --still
```

<img src="docs/images/blender_render.png" width="420" alt="Blender render of the mind recognizing a boat">

*A real mind recognizing a boat, exported from the app and rendered in Blender.*

## Change the shared spec

Edit files in `shared/` only, then refresh Godot's copy:

```bash
python3 tools/sync_shared.py
```

If you changed layers, positions or colors, build the Blender mind again too.

## Folders

| Folder | Contents |
|---|---|
| `shared/` | Spec, schemas and test fixtures used by both tools |
| `blender/synthmind/` | Blender-side Python package |
| `blender/output/` | Renders and .blend file; not kept in git |
| `godot/assets/generated/` | Blender exports; do not edit |
| `godot/app/` | Main scene, starter mind, and running the engine in real time |
| `godot/core/` | Engine code, with no scene or UI dependencies |
| `godot/view/`, `godot/shaders/` | The live 3D view |
| `godot/ui/` | Panels and dialogs |
| `godot/data/starter_*.json` | Starter concepts as strokes, and links between memories |
| `godot/data/shared/` | Generated copy of `shared/`; do not edit |
| `docs/` | Architecture, limitations and images |
| `tools/` | Sync, test and app build scripts |
| `build/` | The built app; not kept in git |

## License

[MIT](LICENSE). The built Mac app also contains [Godot Engine](https://godotengine.org/license/),
which has its own MIT license.

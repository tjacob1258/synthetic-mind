# Architecture

The engine runs without visuals. The 3D view and UI listen to its events and
send it commands.

```
Blender (offline) --- .glb meshes, layout.json ---> Godot view and UI
        ^                                               |  ^
        |                                      commands v  | events
        +--------------- snapshot.json ------------ Godot core --> save files
```

Blender and Godot exchange files, not live messages: users create memories at
runtime, so the network cannot be built in advance. Blender supplies reusable
meshes and positions; Godot assembles them. Blender materials do not survive
glTF export, so effects are rebuilt as Godot shaders.

## Shared contract

| Document | Written by | Read by |
|---|---|---|
| `mind_spec` | Hand, in `shared/` | Both |
| `layout` | Blender | Godot |
| `snapshot` | Godot | Blender |
| `mind_save` | Godot | Godot |

Each has a JSON Schema in `shared/schemas/`. Rules a schema cannot express, such
as valid references, live in `contract.py` and `contract.gd`.

Neither tool includes a schema validator, so each has a small one supporting the
same subset of JSON Schema. `shared/fixtures/cases.json` lists edits to valid
documents and the exact errors expected. Both must produce them, which keeps the
two implementations from drifting apart.

Positions are in meters with Y up (Godot's convention). Blender is Z up and must
convert on export.

## Blender

| Module | Job |
|---|---|
| `layout.py` | Slot positions, no bpy |
| `demo.py` | Hand-written example snapshot, no bpy |
| `geometry.py` | Node, pathway and frame meshes |
| `materials.py`, `lighting.py`, `animation.py` | Look and motion |
| `scene.py` | Assembles the scene from spec, layout and snapshot |
| `export.py` | `.glb` meshes and `layout.json` |
| `compat.py` | All Blender 4.2 to 5.x differences |

What Godot can rely on in the exports:

- Meshes are at real size in meters and centered on their origin.
- `node_edge` lies along X. Edge slots are ordered row, column, channel; turn
  each bar by channel x 45 degrees about Y.
- `pathway` runs from Y 0 to 1, and UV.y follows its length for pulses.
- `objects` and `concepts` have 24 and 16 slots, ordered so that early ones are
  far apart. A mind with more needs a new layout or a fallback position.

## Engine core

| Script | Job |
|---|---|
| `core/mind_engine.gd` | Public interface: commands, ticks, events |
| `core/model/` | Data types; `mind_state.gd` holds a whole mind |
| `core/memory/` | Per-tick memory update: spreading, links, expectation |
| `core/persistence/mind_store.gd` | Saving, backups, loading |
| `app/mind_controller.gd` | Real time: pause, single step, speed |

- **Changes go through commands** such as `add_memory` and `connect_memories`.
  Each is checked against the save schema, so a mind can always be saved. A
  rejected command changes nothing and explains why in `last_error`.
- **Views listen to signals:** `event_emitted`, `ticked`, `perceived` and `state_replaced`.
  They may read `engine.state` but must not change it.
- **Repeatable:** the engine uses no real time or randomness, so the same
  commands on the same ticks give the same result.
- **Links have a direction.** A two-way association is two links.

### Exact saves

Godot's JSON changes the last digits of about 30% of numbers. Every stored
fraction is therefore kept on a grid of one billionth (`core/model/exact.gd`) and
snapped again on load. New saved fields must do the same. Values that grow
without limit are whole numbers, such as `simulated_time_us`.

Minds are saved in `user://minds/`. A save is written to a temporary file and
read back before it replaces the old one, which is kept as `.bak`.

`format_version` is 1. Once people have saves worth keeping, any change to the
schema must raise it and add a migration.

## Recognition

| Layer | Script in `core/perception/` | Learned |
|---|---|---|
| 0 Pixels: 64x64 difference from the background | `pixel_layer.gd` | No |
| 1 Edges: 4 directions pooled to 16x16 | `edge_layer.gd` | No |
| 2 Shapes: enclosed areas and leftover strokes, scored by geometry | `shape_layer.gd` | No |
| 3 Objects: learned arrangements of shapes | `object_layer.gd` | Yes |
| 4 Concepts: any of several object variants | `concept_layer.gd` | Yes |

`pipeline.gd` runs the layers and never changes the mind. `learner.gd` creates and
refines recognizers. `engine.perceive()` and `engine.teach()` are the entry points.
One picture takes about 15 to 35 ms on an M2. `MindController.show_picture()` runs
the slow part, which does not touch the mind, on another thread, so the display
keeps moving.

An object recognizer computes:

```
fit_i      = exp(-(size error^2 + position error^2) / 2), errors in variabilities
evidence   = sum(min(shape_i, weight_i) * fit_i) / sum(weight_i)
             * (1 - 0.4 * share of the picture left unexplained)
activation = sigmoid(gain * (evidence - threshold + bias * expectation))
```

- **Position and size do not matter.** The recognizer lines up one of its parts
  with a shape, then checks whether the other parts are where they should be.
- **Weights are expected strengths.** A part learned as unclear need not be clear.
- **Related kinds count in part**, since real shapes fall between categories.
- **Expectation** comes from memory (see below) and applies only when evidence
  reaches `minimum_evidence`.
- **Competition:** the best match claims its shapes, and the other patterns are
  judged again on what is left. This also allows several objects in one picture.
- **Concepts** use their strongest input, not the average: a house only has to
  look like one kind of house.

Teaching a similar example refines the expected sizes, positions, tolerances and
weights. A different-looking example becomes another variant.

### Measured accuracy

Each concept is taught from clean drawings, then tested on new random variants:
320 pictures per row, or 400 for unfamiliar drawings (seed 424242).

| Condition | 1 example | 5 examples |
|---|---|---|
| **Shifted, scaled and noisy (the goal)** | 99.7% | 100% |
| Heavy noise | 100% | 100% |
| Line width | 100% | 100% |
| Rotated up to 12 degrees | 98.4% | 98.4% |
| Redrawn with shaky lines | 99.1% | 100% |
| 10 unfamiliar drawings, correctly rejected | 100% | 100% |

These are variants of the project's own line drawings, not other people's
drawings or photos. To measure again, with any seed:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path godot --script res://tests/evaluate_recognition.gd -- 424242
```

## Memory

Each tick runs three systems from `core/memory/`, in this order:

| Script | Rule |
|---|---|
| `activation_system.gd` | `a_j <- clamp(retention * a_j + input_j + spread * sum(a_i * w'_ij))` |
| `association_system.gd` | `w <- w * exp(-decay * seconds)`, then `w <- w + rate * trace_i * trace_j * (1 - w)` |
| `expectation_system.gd` | `expectation = min(activation / 0.25, 1)`, passed to the memory's concept and its objects |

- **Activity always fades.** `w'` is a memory's outgoing weights, scaled to sum to
  at most 1. With `retention + spread < 1`, which the contract enforces, total
  activity cannot grow without input.
- **Only direct activation strengthens links.** Seeing or activating a memory
  leaves a trace that fades over `association_window` (2 seconds by default).
  Memories whose traces overlap are linked in both directions, so things shown
  one after the other are associated too. Activation that merely spread leaves no
  trace, so the network does not reinforce its own guesses.
- **Attention is limited** to the 8 freshest traces, or activating many memories
  at once would create a link for every pair.
- **Forgetting** follows simulated time, not tick rate. At the default rate an
  unused link halves in about 12 minutes. Learned links are removed below 0.01;
  links made by hand fade but stay.
- **Expectation is used once,** in the object layer, and only when the picture
  gives enough evidence of its own.

A tick takes about 2.5 ms (5 ms at worst) with 500 memories and 2,500 links.

### Does expectation help?

The mind was taught one clean example per concept. Before each partly hidden
picture, a memory linked to one concept was activated (320 pictures per column,
seed 90210).

| | 20-40% of one side covered | A third of strokes missing |
|---|---|---|
| Recognized without context | 19.4% | 24.7% |
| **With the right expectation** | **44.7%** | **52.8%** |
| With a wrong expectation | 19.4% | 23.7% |
| Misled into seeing the wrongly expected object | 2.8% | 5.0% |

The threshold of 0.55 was chosen by comparing settings on one set of pictures and
confirming the result on another. Compared with 0.6, it finds more partly hidden
drawings and still rejects unfamiliar ones, but a wrong expectation misleads it
more often. At 0.5, or with a stronger expectation bias, that happens too often.
Minds saved earlier keep the threshold they were taught with.

Cut outlines are the hard part. The shape layer gives an open outline a second,
weaker reading as if its gap were closed (`ShapeDetection.completed`).

## 3D view

| Script in `view/` | Job |
|---|---|
| `mind_view.gd` | Follows the engine's signals; picking and selection |
| `memory_layout.gd` | Decides where memories sit |
| `instance_set.gd`, `node_set.gd`, `pathway_set.gd` | Draw thousands of nodes or links in one call |
| `label_pool.gd` | 34 labels, for the most important nodes in sight; none overlap |
| `picture_links.gd` | Traces which pixels and edges a shape came from |
| `snapshot_export.gd` | Writes what is on screen for Blender |
| `camera_rig.gd` | Orbit, fly, zoom, go to a node |
| `scenery.gd` | Frames, titles, light |

- **Shaders do the animation.** A script writes a glow's or pulse's start time
  once, and the shader works out how it looks at each moment.
- **The wave is slowed down.** The engine handles a picture in one go. The view
  shows each layer 0.28 seconds after the one below, and holds back the memory
  activity until the wave reaches it.
- **Brightness is not linear.** Memories show the square root of their activation,
  because spreading activity is too weak to see otherwise.
- **Position shows association.** Links pull memories together and crowding pushes
  them apart, so clusters form as links do. Color is that of the starter concept
  a memory is most strongly linked to. Neither has any effect on the engine.
- **Not everything is drawn.** At most 160 pathways each are shown from pixels to
  edges and from edges to shapes.

### Measured frame rate

M2, 1440 x 900 window, frame limit off, 500 memories, turning camera, 20
activations and one picture per second. Links start at 2,000 and grow to about
4,000 as the mind associates what is activated.

| Average | Median frame | Slowest 1% | Frames slower than 60 fps |
|---|---|---|---|
| 228 fps | 3.9 ms | 9.0 ms | 2 of 2,276 |

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path godot --script res://tests/view_benchmark.gd
```

This opens a window, so `tools/test.py` skips it.

## Export to Blender

**Export** writes a `snapshot`: every node's position, name and brightness, and
all links. Brightness is the peak since the latest picture, scaled as on screen,
because most activity has faded by the time anyone presses the button.

## Mac app

`tools/build_app.py` packs the project and puts it into a copy of the installed
Godot app, which runs a pack found in its `Resources` folder. The usual way needs
Godot's macOS export templates, a download of about 1 GB. The copy avoids that but
is larger (about 350 MB), as it still contains the unused editor.

`export_presets.cfg` decides what is packed: everything but the tests. JSON files
must be listed there, since Godot leaves them out otherwise.

## Interface

| Script | Job |
|---|---|
| `ui/interface.gd` | Places the panels; connects them to engine, view and camera |
| `ui/picture_panel.gd`, `ui/drawing_pad.gd` | Picture input, result, teaching |
| `ui/node_picker.gd` | Search field, also used to choose a memory to link |
| `ui/details_panel.gd` | The selected node: live values, links, forgetting |
| `ui/mind_bar.gd` | New, open, save, pause, step, speed |
| `ui/debug_panel.gd` | Events, parameters, performance |
| `ui/ui_kit.gd` | Theme and common controls |
| `core/node_search.gd` | Finds and names nodes |
| `app/mind_session.gd` | Current save file, unsaved changes, reopening the last mind |

- **Panels hold no simulation logic.** They read `engine.state` and send commands.
  A rejected command's reason appears on screen.
- **Teaching runs in the background**, like recognition. The mind then looks at the
  picture again, so the result can be seen.
- **Buttons never take the keyboard**, so camera keys keep working. A text field
  gives it back after Enter, Escape or a click in the scene.
- **Memories keep the first picture** they were taught, as a 64x64 thumbnail.

`tests/ui_walkthrough.gd` uses the real app through mouse and keyboard events. Run
it without `--headless` and with `-- FOLDER` to save screenshots.

## Roadmap

| Phase | Done when |
|---|---|
| 1. Foundation (complete) | Both tools load and validate the same spec |
| 2. Blender (complete) | Headless build succeeds, render looks right, Godot imports the assets |
| 3. Engine core (complete) | Save and reload gives an identical mind |
| 4. Recognition (complete) | At least 90% correct on shifted, scaled and noisy variants of 8 concepts |
| 5. Memory (complete) | Links strengthen, activity fades, expectation helps with hidden parts |
| 6. 3D view (complete) | 60 fps with 500 memories and 2,000 links |
| 7. Interface (complete) | Teach, recognize, associate and reload all work from the UI |
| 8. Polish (complete) | Clean run from a fresh copy |

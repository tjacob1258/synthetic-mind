extends RefCounted
## What one picture produced at every layer.

const ShapeDetection := preload("res://core/model/shape_detection.gd")


## How one object recognizer read the picture. Kept for the inspector.
## If a stronger pattern claimed some shapes, this describes the remaining ones.
class ObjectMatch:
	var recognizer_id := ""
	## Agreement with the learned pattern before the threshold, 0 to 1.
	var evidence := 0.0
	var activation := 0.0
	## Share of the picture's shapes that the pattern explains, 0 to 1.
	var coverage := 0.0
	## For each recognizer input, an index into shapes, or -1 if missing.
	var assigned := PackedInt32Array()
	## Fit of each input's size and position, 0 to 1.
	var fits := PackedFloat32Array()
	## Maps picture to pattern coordinates: pattern = picture * scale + offset.
	var scale := 1.0
	var offset := Vector2.ZERO


## Layer 0: 64 x 64 ink values.
var pixels := PackedFloat32Array()
## Layer 1: strengths in the order row, column, channel.
var edges := PackedFloat32Array()
## Layer 2: largest first.
var shapes: Array[ShapeDetection] = []
## Layer 3: every object recognizer, by id.
var objects: Dictionary[String, ObjectMatch] = {}
## Layer 4: activation of every concept recognizer, by id.
var concepts: Dictionary[String, float] = {}
## Concepts above the recognition level, strongest first.
var recognized: Array[String] = []


## The strongest recognized concept, or "".
func best() -> String:
	return recognized[0] if not recognized.is_empty() else ""


## 1 for something completely unfamiliar, 0 for a perfect match.
func novelty() -> float:
	return 1.0 - (concepts.values().max() if not concepts.is_empty() else 0.0)


func is_blank() -> bool:
	return shapes.is_empty()


## Strongest activation of each kind of shape, for the shapes layer.
func shape_activations() -> Dictionary[String, float]:
	var strongest: Dictionary[String, float] = {}
	for shape in shapes:
		for kind in shape.activations:
			strongest[kind] = maxf(strongest.get(kind, 0.0), shape.activations[kind])
	return strongest

extends RefCounted
## Runs a picture through all five layers. Reads the mind but never changes it.

const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const EdgeLayer := preload("res://core/perception/edge_layer.gd")
const ShapeLayer := preload("res://core/perception/shape_layer.gd")
const ObjectLayer := preload("res://core/perception/object_layer.gd")
const ConceptLayer := preload("res://core/perception/concept_layer.gd")
const MindState := preload("res://core/model/mind_state.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")


## values holds 64 x 64 brightness values from 0 to 1, row by row.
static func run(values: PackedFloat32Array, state: MindState) -> PerceptionResult:
	return recognize(sense(values), state)


## Layers 0 to 2, which are the same for every mind.
static func sense(values: PackedFloat32Array) -> PerceptionResult:
	var result := PerceptionResult.new()
	result.pixels = PixelLayer.process(values)
	result.edges = EdgeLayer.process(result.pixels)
	result.shapes = ShapeLayer.process(result.pixels, result.edges)
	return result


## Layers 3 and 4, which depend on what the mind has learned. Returns a new
## result that shares the lower layers with senses.
static func recognize(senses: PerceptionResult, state: MindState) -> PerceptionResult:
	var result := PerceptionResult.new()
	result.pixels = senses.pixels
	result.edges = senses.edges
	result.shapes = senses.shapes
	var parameters: Dictionary = state.parameters["recognition"]
	ObjectLayer.process(result, _in_layer(state, "objects"), parameters)
	ConceptLayer.process(result, _in_layer(state, "concepts"))
	return result


static func _in_layer(state: MindState, layer: String) -> Array[PatternRecognizer]:
	var found: Array[PatternRecognizer] = []
	for recognizer: PatternRecognizer in state.recognizers.values():
		if recognizer.layer == layer:
			found.append(recognizer)
	return found

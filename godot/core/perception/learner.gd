extends RefCounted
## Turns a labeled picture into a new or improved object recognizer.
##
## One example is enough to create a pattern. A similar example then adjusts
## its expected sizes and positions, and how much each may vary. An example
## that looks different becomes another variant of the same concept.

const ObjectLayer := preload("res://core/perception/object_layer.gd")
const PatternInput := preload("res://core/model/pattern_input.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const ShapeDetection := preload("res://core/model/shape_detection.gd")
const MAX_PARTS := 12
## Tolerance assumed after one example, as a fraction of the object's extent.
const INITIAL_VARIABILITY := 0.12
const MIN_VARIABILITY := 0.08
const MAX_VARIABILITY := 0.25
## How well an example must match a variant to refine it.
const REFINE_EVIDENCE := 0.7
const REFINE_COVERAGE := 0.85


## Returns an improved copy of the best-matching variant, or null if the
## example is too different from all of them.
static func refine(variants: Array[PatternRecognizer], shapes: Array[ShapeDetection]) -> PatternRecognizer:
	var best: PatternRecognizer = null
	var best_match: PerceptionResult.ObjectMatch = null
	for variant in variants:
		var found := ObjectLayer.find_match(variant, shapes)
		if found.evidence >= REFINE_EVIDENCE and found.coverage >= REFINE_COVERAGE \
				and (best == null or found.evidence > best_match.evidence):
			best = variant
			best_match = found
	if best == null:
		return null
	var improved: PatternRecognizer = PatternRecognizer.from_dict(best.to_dict())
	var seen := improved.examples_seen
	improved.examples_seen += 1
	for i in improved.inputs.size():
		var part := improved.inputs[i]
		var index := best_match.assigned[i]
		var strength := 0.0
		if index >= 0:
			var kind := part.source.trim_prefix(ObjectLayer.SHAPE_PREFIX)
			var shape: ShapeDetection = shapes[index].reading(kind)
			strength = ObjectLayer.resemblance(shapes[index], kind)
			var size := shape.size * best_match.scale
			var x := shape.x * best_match.scale + best_match.offset.x
			var y := shape.y * best_match.scale + best_match.offset.y
			var distance := Vector2(x - part.expected_x, y - part.expected_y).length_squared() / 2.0
			part.size_variability = _updated(part.size_variability, pow(size - part.expected_size, 2), seen)
			part.position_variability = _updated(part.position_variability, distance, seen)
			part.expected_size += (size - part.expected_size) / (seen + 1)
			part.expected_x += (x - part.expected_x) / (seen + 1)
			part.expected_y += (y - part.expected_y) / (seen + 1)
		# Parts that are often missing or unclear come to matter less.
		part.weight = clampf(part.weight + (strength - part.weight) / (seen + 1), 0.05, 1.0)
	return improved


## Running standard deviation, kept within sensible limits.
static func _updated(variability: float, squared_error: float, seen: int) -> float:
	var variance := (variability * variability * seen + squared_error) / (seen + 1)
	return clampf(sqrt(variance), MIN_VARIABILITY, MAX_VARIABILITY)


## Creates a recognizer from a single example. Returns null for a blank picture.
static func create(id: String, label: String, shapes: Array[ShapeDetection], parameters: Dictionary) -> PatternRecognizer:
	var parts: Array[ShapeDetection] = []
	for shape in shapes:
		if shape.strength() >= ObjectLayer.EXPLAINS and parts.size() < MAX_PARTS:
			parts.append(shape)
	if parts.is_empty():
		return null
	# Describe parts relative to the whole object: its extent becomes 1.
	var low := Vector2(INF, INF)
	var high := -low
	for shape in parts:
		low = low.min(Vector2(shape.x, shape.y) - Vector2.ONE * shape.size / 2.0)
		high = high.max(Vector2(shape.x, shape.y) + Vector2.ONE * shape.size / 2.0)
	var center := (low + high) / 2.0
	var extent := maxf(high.x - low.x, high.y - low.y)
	var recognizer := PatternRecognizer.new()
	recognizer.id = id
	recognizer.layer = "objects"
	recognizer.label = label
	recognizer.threshold = parameters["threshold"]
	recognizer.gain = parameters["gain"]
	recognizer.examples_seen = 1
	for shape in parts:
		var part := PatternInput.new()
		part.source = ObjectLayer.SHAPE_PREFIX + shape.kind()
		part.weight = shape.strength()
		part.expected_size = shape.size / extent
		part.expected_x = (shape.x - center.x) / extent
		part.expected_y = (shape.y - center.y) / extent
		part.size_variability = INITIAL_VARIABILITY
		part.position_variability = INITIAL_VARIABILITY
		recognizer.inputs.append(part)
	return recognizer

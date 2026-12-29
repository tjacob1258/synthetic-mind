extends RefCounted
## Layer 3: compares shapes with learned arrangements of shapes.
##
## A pattern does not know where in the picture it is or how large. It tries
## matching one of its parts to a shape, which fixes both, then checks whether
## the other parts are where they should be. This is what makes recognition
## independent of position and size, and lets it survive a missing part.
##
##     fit        = exp(-(size error^2 + position error^2) / 2, in variabilities)
##     evidence   = sum(min(shape activation, weight) * fit) / sum(weight)
##     activation = sigmoid(gain * (evidence - threshold + bias * expectation))

const PatternInput := preload("res://core/model/pattern_input.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const ShapeDetection := preload("res://core/model/shape_detection.gd")
const SHAPE_PREFIX := "shape:"
## Only the largest parts are used to find the position and size.
const MAX_ANCHORS := 3
const MIN_ANCHOR := 0.25
## Shapes the pattern cannot explain reduce its evidence by up to this share.
const UNEXPLAINED_PENALTY := 0.4
## An input counts as explaining a shape above this contribution.
const EXPLAINS := 0.3
## Real drawings fall between categories: a boat's hull is nearly a rectangle.
## A shape of a related kind therefore counts in part.
const RELATED := {
	"line": {"arc": 0.5},
	"arc": {"line": 0.5},
	"circle": {"ellipse": 0.7, "polygon": 0.5},
	"ellipse": {"circle": 0.7, "polygon": 0.6, "rectangle": 0.5},
	"triangle": {"polygon": 0.6},
	"rectangle": {"polygon": 0.6, "ellipse": 0.5},
	"polygon": {"rectangle": 0.6, "ellipse": 0.6, "triangle": 0.6, "circle": 0.5},
}


## Fills result.objects from result.shapes. parameters is the "recognition" group.
##
## The best explanation claims its shapes, and the other patterns are judged
## again on what is left. So rival readings of the same shapes suppress each
## other, while separate objects in one picture do not.
static func process(result: PerceptionResult, recognizers: Array[PatternRecognizer], parameters: Dictionary) -> void:
	var waiting := recognizers.duplicate()
	var free := PackedInt32Array(range(result.shapes.size()))
	while not waiting.is_empty():
		var shapes: Array[ShapeDetection] = []
		for index in free:
			shapes.append(result.shapes[index])
		var winner: PatternRecognizer = null
		for recognizer: PatternRecognizer in waiting:
			var found := find_match(recognizer, shapes)
			found.activation = activation(recognizer, found.evidence, parameters)
			for i in found.assigned.size():
				if found.assigned[i] >= 0:
					found.assigned[i] = free[found.assigned[i]]
			result.objects[recognizer.id] = found
			if found.activation >= 0.5 and (winner == null or found.activation > result.objects[winner.id].activation):
				winner = recognizer
		if winner == null:
			break
		waiting.erase(winner)
		for index in result.objects[winner.id].assigned:
			if index >= 0:
				free.remove_at(free.find(index))


## Leave parameters empty to ignore expectation.
static func activation(recognizer: PatternRecognizer, evidence: float, parameters: Dictionary = {}) -> float:
	var drive := evidence - recognizer.threshold
	# Expectation may tip the balance, but cannot create something from nothing.
	if not parameters.is_empty() and evidence >= parameters["minimum_evidence"]:
		drive += parameters["expectation_bias"] * recognizer.expectation
	return 1.0 / (1.0 + exp(-recognizer.gain * drive)) if evidence > 0.0 else 0.0


## Finds the placement of the pattern that gives the most evidence.
static func find_match(recognizer: PatternRecognizer, shapes: Array[ShapeDetection]) -> PerceptionResult.ObjectMatch:
	var inputs := recognizer.inputs
	var order := range(inputs.size())
	order.sort_custom(func(a: int, b: int) -> bool: return inputs[a].expected_size > inputs[b].expected_size)
	var best := _place(recognizer, shapes, order, 0.0, Vector2.ZERO)
	for anchor: int in order.slice(0, MAX_ANCHORS):
		var part := inputs[anchor]
		var kind := part.source.trim_prefix(SHAPE_PREFIX)
		for shape in shapes:
			if resemblance(shape, kind) < MIN_ANCHOR:
				continue
			var seen: ShapeDetection = shape.reading(kind)
			var scale := part.expected_size / seen.size
			var offset := Vector2(part.expected_x, part.expected_y) - Vector2(seen.x, seen.y) * scale
			var found := _place(recognizer, shapes, order, scale, offset)
			# One part gives a rough placement; all matched parts give a better one.
			var refined := _refine(recognizer, shapes, order, found)
			if refined.evidence > found.evidence:
				found = refined
			if found.evidence > best.evidence:
				best = found
	return best


## How well a shape can stand in for the given kind, 0 to 1.
static func resemblance(shape: ShapeDetection, kind: String) -> float:
	var activations: Dictionary[String, float] = shape.reading(kind).activations
	var best: float = activations.get(kind, 0.0)
	var related: Dictionary = RELATED.get(kind, {})
	for other: String in related:
		best = maxf(best, related[other] * activations.get(other, 0.0))
	return best


static func _seen(part: PatternInput, shape: ShapeDetection) -> ShapeDetection:
	return shape.reading(part.source.trim_prefix(SHAPE_PREFIX))


## Assigns shapes to inputs, largest input first, for a given placement.
static func _place(recognizer: PatternRecognizer, shapes: Array[ShapeDetection], order: Array, scale: float, offset: Vector2) -> PerceptionResult.ObjectMatch:
	var found := PerceptionResult.ObjectMatch.new()
	found.recognizer_id = recognizer.id
	found.scale = scale
	found.offset = offset
	found.assigned.resize(recognizer.inputs.size())
	found.assigned.fill(-1)
	found.fits.resize(recognizer.inputs.size())
	var used := PackedByteArray()
	used.resize(shapes.size())
	var total := 0.0
	var total_weight := 0.0
	var explained := 0.0
	for index: int in order:
		var part := recognizer.inputs[index]
		total_weight += part.weight
		var kind := part.source.trim_prefix(SHAPE_PREFIX)
		var best := 0.0
		for i in shapes.size():
			var shape := shapes[i]
			# A part is fully present at the strength it was learned with.
			var strength := minf(resemblance(shape, kind) / part.weight, 1.0)
			if used[i] or strength <= best or scale <= 0.0:
				continue
			var seen: ShapeDetection = shape.reading(kind)
			var size_error := (seen.size * scale - part.expected_size) / part.size_variability
			var x_error := (seen.x * scale + offset.x - part.expected_x) / part.position_variability
			var y_error := (seen.y * scale + offset.y - part.expected_y) / part.position_variability
			var fit := exp(-(size_error * size_error + x_error * x_error + y_error * y_error) / 2.0)
			if strength * fit > best:
				best = strength * fit
				found.assigned[index] = i
				found.fits[index] = fit
		if found.assigned[index] >= 0:
			used[found.assigned[index]] = 1
			total += part.weight * best
			if best >= EXPLAINS:
				explained += shapes[found.assigned[index]].size
	var all := 0.0
	for shape in shapes:
		all += shape.size
	found.coverage = explained / all if all > 0.0 else 0.0
	if total_weight > 0.0:
		found.evidence = total / total_weight * (1.0 - UNEXPLAINED_PENALTY * (1.0 - found.coverage))
	return found


## Least-squares placement over all matched parts, weighted by their fit.
static func _refine(recognizer: PatternRecognizer, shapes: Array[ShapeDetection], order: Array, found: PerceptionResult.ObjectMatch) -> PerceptionResult.ObjectMatch:
	var weight := 0.0
	var here := Vector2.ZERO
	var there := Vector2.ZERO
	for i in found.assigned.size():
		if found.assigned[i] >= 0:
			var part := recognizer.inputs[i]
			var shape := _seen(part, shapes[found.assigned[i]])
			weight += found.fits[i]
			here += Vector2(shape.x, shape.y) * found.fits[i]
			there += Vector2(part.expected_x, part.expected_y) * found.fits[i]
	if weight <= 0.0:
		return found
	here /= weight
	there /= weight
	var product := 0.0
	var square := 0.0
	for i in found.assigned.size():
		if found.assigned[i] >= 0:
			var part := recognizer.inputs[i]
			var shape := _seen(part, shapes[found.assigned[i]])
			var from := Vector2(shape.x, shape.y) - here
			var to := Vector2(part.expected_x, part.expected_y) - there
			product += found.fits[i] * (from.dot(to) + shape.size * part.expected_size)
			square += found.fits[i] * (from.length_squared() + shape.size * shape.size)
	var scale := product / square
	return _place(recognizer, shapes, order, scale, there - here * scale)

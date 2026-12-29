extends RefCounted
## One weighted input of a PatternRecognizer: what it looks for, and where.
##
## Positions are plain floats, not a Vector2, which would only keep 32 bits.

const Exact := preload("res://core/model/exact.gd")

## Id of the lower-level node this input listens to, e.g. "shape:triangle".
var source := ""
## Importance from 0 to 1.
var weight := 1.0:
	set(value): weight = Exact.snap(value)
var expected_size := 0.5:
	set(value): expected_size = Exact.snap(value)
var size_variability := 0.1:
	set(value): size_variability = Exact.snap(value)
var expected_x := 0.0:
	set(value): expected_x = Exact.snap(value)
var expected_y := 0.0:
	set(value): expected_y = Exact.snap(value)
var position_variability := 0.1:
	set(value): position_variability = Exact.snap(value)


func to_dict() -> Dictionary:
	return {
		"source": source,
		"weight": weight,
		"expected_size": expected_size,
		"size_variability": size_variability,
		"expected_position": [expected_x, expected_y],
		"position_variability": position_variability,
	}


static func from_dict(data: Dictionary) -> RefCounted:
	var input := new()
	input.source = data["source"]
	input.weight = data["weight"]
	input.expected_size = data["expected_size"]
	input.size_variability = data["size_variability"]
	input.expected_x = data["expected_position"][0]
	input.expected_y = data["expected_position"][1]
	input.position_variability = data["position_variability"]
	return input

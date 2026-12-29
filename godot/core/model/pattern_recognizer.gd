extends RefCounted
## A learned pattern in the objects or concepts layer.

const Exact := preload("res://core/model/exact.gd")
const PatternInput := preload("res://core/model/pattern_input.gd")

var id := ""
## "objects" or "concepts".
var layer := ""
var label := ""
var threshold := 0.6:
	set(value): threshold = Exact.snap(value)
var gain := 12.0:
	set(value): gain = Exact.snap(value)
var examples_seen := 0
var inputs: Array[PatternInput] = []

## Result of the latest perception. Not saved.
var activation := 0.0
## How strongly memory currently expects this pattern, from 0 to 1. Derived from
## memory activation by ExpectationSystem, so not saved.
var expectation := 0.0


func to_dict() -> Dictionary:
	return {
		"id": id,
		"layer": layer,
		"label": label,
		"threshold": threshold,
		"gain": gain,
		"examples_seen": examples_seen,
		"inputs": inputs.map(func(input: PatternInput) -> Dictionary: return input.to_dict()),
	}


static func from_dict(data: Dictionary) -> RefCounted:
	var recognizer := new()
	recognizer.id = data["id"]
	recognizer.layer = data["layer"]
	recognizer.label = data["label"]
	recognizer.threshold = data["threshold"]
	recognizer.gain = data["gain"]
	recognizer.examples_seen = int(data["examples_seen"])
	for input: Dictionary in data["inputs"]:
		recognizer.inputs.append(PatternInput.from_dict(input))
	return recognizer

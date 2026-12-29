extends RefCounted
## Layer 4: a concept is active when any of its object variants is.
##
## Evidence is the strongest weighted input, not the average, because a house
## only has to look like one kind of house.
##
## Expectation is not added here: the object layer has already used it, and
## counting it twice would make it too easy to see what is expected.

const ObjectLayer := preload("res://core/perception/object_layer.gd")
const PatternRecognizer := preload("res://core/model/pattern_recognizer.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const RECOGNITION_LEVEL := 0.5


## Fills result.concepts and result.recognized from result.objects.
static func process(result: PerceptionResult, recognizers: Array[PatternRecognizer]) -> void:
	for recognizer in recognizers:
		var evidence := 0.0
		for input in recognizer.inputs:
			if result.objects.has(input.source):
				evidence = maxf(evidence, input.weight * result.objects[input.source].activation)
		result.concepts[recognizer.id] = ObjectLayer.activation(recognizer, evidence)
	for id in result.concepts:
		if result.concepts[id] >= RECOGNITION_LEVEL:
			result.recognized.append(id)
	result.recognized.sort_custom(func(a: String, b: String) -> bool: return result.concepts[a] > result.concepts[b])

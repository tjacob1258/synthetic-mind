extends RefCounted
## One stored memory.

const Exact := preload("res://core/model/exact.gd")

var id := ""
var label := ""
## Id of the concept recognizer that evokes this memory, or "" if none does.
var concept_id := ""
## Current activity, from 0 to 1.
var activation := 0.0:
	set(value): activation = Exact.snap(value)
## Activation requested since the last tick; applied by the next one.
var pending_input := 0.0:
	set(value): pending_input = Exact.snap(value)
## How recently and strongly it was activated directly, from 0 to 1. Memories
## whose traces overlap become associated.
var trace := 0.0:
	set(value): trace = Exact.snap(value)
var times_activated := 0
var created_tick := 0
var thumbnail_png_base64 := ""


func to_dict() -> Dictionary:
	var data := {
		"id": id,
		"label": label,
		"activation": activation,
		"pending_input": pending_input,
		"trace": trace,
		"times_activated": times_activated,
		"created_tick": created_tick,
	}
	if concept_id != "":
		data["concept_id"] = concept_id
	if thumbnail_png_base64 != "":
		data["thumbnail_png_base64"] = thumbnail_png_base64
	return data


static func from_dict(data: Dictionary) -> RefCounted:
	var memory := new()
	memory.id = data["id"]
	memory.label = data["label"]
	memory.concept_id = data.get("concept_id", "")
	memory.activation = data["activation"]
	memory.pending_input = data["pending_input"]
	memory.trace = data["trace"]
	memory.times_activated = int(data["times_activated"])
	memory.created_tick = int(data["created_tick"])
	memory.thumbnail_png_base64 = data.get("thumbnail_png_base64", "")
	return memory

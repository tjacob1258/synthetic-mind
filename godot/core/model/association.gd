extends RefCounted
## A weighted link from one memory to another. Links have a direction.

const Exact := preload("res://core/model/exact.gd")
const LEARNED := "learned"
const MANUAL := "manual"

var source := ""
var target := ""
## Strength from 0 to 1.
var weight := 0.0:
	set(value): weight = Exact.snap(value)
## How often use has strengthened it.
var coactivations := 0
var last_used_tick := 0
## LEARNED or MANUAL.
var origin := MANUAL


func to_dict() -> Dictionary:
	return {
		"source": source,
		"target": target,
		"weight": weight,
		"coactivations": coactivations,
		"last_used_tick": last_used_tick,
		"origin": origin,
	}


static func from_dict(data: Dictionary) -> RefCounted:
	var link := new()
	link.source = data["source"]
	link.target = data["target"]
	link.weight = data["weight"]
	link.coactivations = int(data["coactivations"])
	link.last_used_tick = int(data["last_used_tick"])
	link.origin = data["origin"]
	return link

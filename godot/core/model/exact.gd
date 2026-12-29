extends RefCounted
## Keeps stored numbers on a fixed grid so that they survive saving exactly.
##
## Godot's JSON changes the last digits of about 30% of numbers, even at full
## precision. The error is far smaller than half a grid step, so snapping again
## after loading recovers the original value.
##
## Reliable for magnitudes up to about 1,000. Use whole numbers for anything
## that grows without limit, such as time.

const STEP := 1e-9


static func snap(value: float) -> float:
	return snappedf(value, STEP)


## Snaps every float in nested dictionaries and arrays. Returns a new copy.
static func snap_all(value: Variant) -> Variant:
	if value is float:
		return snap(value)
	if value is Dictionary:
		var copy := {}
		for key: Variant in value:
			copy[key] = snap_all(value[key])
		return copy
	if value is Array:
		return value.map(snap_all)
	return value

extends "res://view/instance_set.gd"
## Nodes that glow. See node.gdshader for the timing.


## Whether a node is glowing or about to.
func is_lit(key: Variant) -> bool:
	var at: int = _index[key] * STRIDE + CUSTOM
	return _data[at] > 0.0 or _data[at + 2] > 0.0


## Makes a node glow from the given time, which may be in the future.
func light(key: Variant, level: float, start: float, now: float) -> void:
	var state := custom(key)
	if state.w <= now:
		# The latest glow has begun, so it becomes the one that is ending.
		set_custom(key, state.z, state.w, level, start)
	else:
		# Replace one that has not begun yet.
		set_custom(key, state.x, state.y, level, start)

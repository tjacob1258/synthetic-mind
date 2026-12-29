extends "res://view/instance_set.gd"
## Links between nodes, with travelling pulses. See pathway.gdshader.

## The exported mesh is a tube from Y 0 to 1 with this radius.
const MESH_RADIUS := 0.03


## Adds or moves a link. radius and bow are in meters.
func connect_points(key: Variant, from: Vector3, to: Vector3, weight: float, radius: float, bow: float = 0.0) -> void:
	var along := to - from
	if along.length_squared() < 1e-8:
		along = Vector3.UP * 1e-3
	var reference := Vector3.UP if absf(along.normalized().y) < 0.95 else Vector3.RIGHT
	# Reversing the direction flips this side, so opposite links bow apart.
	var side := along.cross(reference).normalized()
	var other := side.cross(along).normalized()
	var thickness := radius / MESH_RADIUS
	place(key, Transform3D(Basis(side * thickness, along, other * thickness), from))
	var state := custom(key)
	set_custom(key, weight, state.y, state.z, bow / thickness)


func pulse(key: Variant, strength: float, start: float) -> void:
	var state := custom(key)
	set_custom(key, state.x, strength, start, state.w)

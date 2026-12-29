extends RefCounted
## One shape found in a picture.

## How well it matches each kind in the shape vocabulary, from 0 to 1.
var activations: Dictionary[String, float] = {}
## Center and size as fractions of the picture, with y down.
## Size is the square root of the area, or the length of a line or arc.
var x := 0.0
var y := 0.0
var size := 0.0
## Pixels of its outline, for highlighting: row * 64 + column.
var outline := PackedInt32Array()
## For an open outline: the shape it would be if its gap were closed, or null.
## Lets a partly hidden circle still count, in part, as a circle.
var completed: RefCounted = null


## The reading to use when looking for a given kind of shape.
func reading(wanted: String) -> RefCounted:
	return self if completed == null or wanted in ["line", "arc"] else completed


func kind() -> String:
	var best := ""
	for name: String in activations:
		if best == "" or activations[name] > activations[best]:
			best = name
	return best


func strength() -> float:
	return activations[kind()] if not activations.is_empty() else 0.0

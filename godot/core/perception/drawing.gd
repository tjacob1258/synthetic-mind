extends RefCounted
## Turns simple line drawings into 64x64 pictures: bright lines on black.
##
## A drawing is a list of strokes in coordinates from 0 to 1, with y down:
##     {"type": "line", "points": [[x, y], ...]}
##     {"type": "ellipse", "center": [x, y], "radius": [rx, ry]}
##     {"type": "arc", "center": [x, y], "radius": r, "from": deg, "to": deg}
##     {"type": "dot", "center": [x, y], "radius": r}   (filled)

const SIZE := 64
const CURVE_STEPS := 36


## How to place a drawing on the canvas.
class Placement:
	var scale := 1.0
	var offset := Vector2.ZERO
	## Clockwise, in radians, about the canvas center.
	var rotation := 0.0
	## Line width in pixels.
	var stroke := 2.2
	## Moves each point by up to this fraction of the canvas, like a shaky hand.
	var wobble := 0.0
	## Needed only when wobble is above 0.
	var random: RandomNumberGenerator = null


static func render(drawing: Array, placement: Placement = null) -> PackedFloat32Array:
	if placement == null:
		placement = Placement.new()
	var pixels := PackedFloat32Array()
	pixels.resize(SIZE * SIZE)
	for item: Dictionary in drawing:
		if item["type"] == "dot":
			var center := _place(_vector(item["center"]), placement)
			_draw_segment(pixels, center, center, item["radius"] * placement.scale * SIZE)
			continue
		var points := _points(item)
		if placement.wobble > 0.0:
			points = _wobble(points, item["type"] != "line", placement)
		for i in points.size():
			points[i] = _place(points[i], placement)
		for i in points.size() - 1:
			_draw_segment(pixels, points[i], points[i + 1], placement.stroke / 2.0)
	return pixels


static func _vector(pair: Array) -> Vector2:
	return Vector2(pair[0], pair[1])


static func _points(item: Dictionary) -> PackedVector2Array:
	var points := PackedVector2Array()
	if item["type"] == "line":
		for pair: Array in item["points"]:
			points.append(_vector(pair))
		return points
	var center := _vector(item["center"])
	var is_arc: bool = item["type"] == "arc"
	var radius := Vector2.ONE * float(item["radius"]) if is_arc else _vector(item["radius"])
	var from := deg_to_rad(item["from"]) if is_arc else 0.0
	var to := deg_to_rad(item["to"]) if is_arc else TAU
	for i in CURVE_STEPS + 1:
		points.append(center + radius * Vector2.from_angle(lerpf(from, to, float(i) / CURVE_STEPS)))
	return points


## Corners move independently. Curves are stretched and shifted as a whole, so
## they stay smooth. Closed strokes stay closed.
static func _wobble(points: PackedVector2Array, is_curve: bool, placement: Placement) -> PackedVector2Array:
	var random := placement.random
	var amount := placement.wobble
	var closed := points[0].is_equal_approx(points[-1])
	if is_curve:
		var center := Vector2.ZERO
		for point in points:
			center += point / points.size()
		var shift := Vector2(random.randf_range(-1, 1), random.randf_range(-1, 1)) * amount
		var stretch := Vector2(random.randf_range(-1, 1), random.randf_range(-1, 1)) * amount * 3.0 + Vector2.ONE
		for i in points.size():
			points[i] = center + shift + (points[i] - center) * stretch
	else:
		for i in points.size():
			points[i] += Vector2(random.randf_range(-1, 1), random.randf_range(-1, 1)) * amount
		if closed:
			points[-1] = points[0]
	return points


static func _place(point: Vector2, placement: Placement) -> Vector2:
	var centered := (point - Vector2(0.5, 0.5)).rotated(placement.rotation) * placement.scale
	return (centered + Vector2(0.5, 0.5) + placement.offset) * SIZE


static func _draw_segment(pixels: PackedFloat32Array, from: Vector2, to: Vector2, radius: float) -> void:
	var reach := Vector2.ONE * (radius + 1.0)
	var low := (from.min(to) - reach).clamp(Vector2.ZERO, Vector2.ONE * SIZE)
	var high := (from.max(to) + reach).clamp(Vector2.ZERO, Vector2.ONE * SIZE)
	for y in range(int(low.y), int(high.y)):
		for x in range(int(low.x), int(high.x)):
			var point := Vector2(x + 0.5, y + 0.5)
			var distance := point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))
			var value := clampf(radius + 0.5 - distance, 0.0, 1.0)
			if value > pixels[y * SIZE + x]:
				pixels[y * SIZE + x] = value

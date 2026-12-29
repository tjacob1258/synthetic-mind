extends RefCounted
## Layer 2: finds shapes and says how much each resembles a line, arc, circle,
## ellipse, triangle, rectangle or other polygon.
##
## Closed outlines are found as areas that lines fully enclose, so shapes that
## share a side, like a roof and a wall, are still told apart. Whatever ink is
## left over becomes lines, arcs and filled spots. The scores are geometric
## measurements, not learned.

const EdgeLayer := preload("res://core/perception/edge_layer.gd")
const ShapeDetection := preload("res://core/model/shape_detection.gd")
const SIZE := 64
const COUNT := SIZE * SIZE
const WALL_LEVEL := 0.35   # Ink that blocks an area from leaking out.
const INK_LEVEL := 0.5     # Ink that counts as part of a line.
const MIN_AREA := 8        # Smaller areas are gaps between lines.
const MIN_STROKE := 7      # Smaller leftovers are specks.
const CORNER_TIP := 2.5   # Shorter bits, in line widths, are tips of sharp corners.
const COMPLETION := 0.8     # Confidence in a shape whose outline has a gap.
const MAX_SHAPES := 16


static func process(ink: PackedFloat32Array, edges: PackedFloat32Array) -> Array[ShapeDetection]:
	var width := _line_width(ink)
	var claimed := PackedByteArray()
	claimed.resize(COUNT)
	var shapes: Array[ShapeDetection] = []
	for area in _enclosed_areas(ink):
		var filled := _fill_holes(area)
		var outline := _claim_outline(filled, ink, claimed, ceili(width) + 1)
		_add(shapes, _score_area(filled), filled, sqrt(filled.size()), outline, edges)
	for stroke in _leftover_strokes(ink, claimed):
		if _length(stroke) < CORNER_TIP * width and _touches(stroke, claimed):
			continue
		if _is_spot(stroke):
			_add(shapes, _score_area(stroke), stroke, sqrt(stroke.size()), stroke, edges)
		else:
			_add(shapes, _score_stroke(stroke, width), stroke, _length(stroke), stroke, edges)
			if shapes[-1].activations["line"] < 0.5:
				shapes[-1].completed = _complete(stroke, edges)
	shapes.sort_custom(func(a: ShapeDetection, b: ShapeDetection) -> bool: return a.size > b.size)
	return shapes.slice(0, MAX_SHAPES)


static func _add(shapes: Array[ShapeDetection], scores: Dictionary[String, float], pixels: PackedInt32Array,
		size: float, outline: PackedInt32Array, edges: PackedFloat32Array) -> void:
	# A real shape has edges along its outline; a smudge does not.
	var support := 0.0
	for pixel in outline:
		support += EdgeLayer.strength_at(edges, pixel) / outline.size()
	var shape := ShapeDetection.new()
	var center := _center(pixels)
	shape.x = (center.x + 0.5) / SIZE
	shape.y = (center.y + 0.5) / SIZE
	shape.size = size / SIZE
	shape.outline = outline
	for kind in scores:
		shape.activations[kind] = scores[kind] * smoothstep(0.1, 0.4, support)
	shapes.append(shape)


## Closes an open outline by filling its convex hull.
static func _complete(stroke: PackedInt32Array, edges: PackedFloat32Array) -> ShapeDetection:
	var hull := _hull(stroke)
	var filled := PackedInt32Array()
	for i in COUNT:
		if Geometry2D.is_point_in_polygon(Vector2(i % SIZE + 0.5, i / SIZE + 0.5), hull):
			filled.append(i)
	if filled.size() < MIN_AREA:
		return null
	var single: Array[ShapeDetection] = []
	_add(single, _score_area(filled), filled, sqrt(filled.size()), stroke, edges)
	for kind in single[0].activations:
		single[0].activations[kind] *= COMPLETION
	return single[0]


# --- Finding shapes ---------------------------------------------------------

## Typical line width in pixels, from how deep pixels lie inside the ink.
static func _line_width(ink: PackedFloat32Array) -> float:
	var total := 0.0
	var count := 0
	for y in range(1, SIZE - 1):
		for x in range(1, SIZE - 1):
			var i := y * SIZE + x
			if ink[i] < INK_LEVEL:
				continue
			count += 1
			if minf(minf(ink[i - 1], ink[i + 1]), minf(ink[i - SIZE], ink[i + SIZE])) < INK_LEVEL:
				total += 1.0
			else:
				total += 2.0
	return clampf(4.0 * (total / count - 0.5), 1.0, 4.0) if count > 0 else 1.0


static func _enclosed_areas(ink: PackedFloat32Array) -> Array[PackedInt32Array]:
	# Thicken lines by a pixel to close small gaps.
	var blocked := PackedByteArray()
	blocked.resize(COUNT)
	for i in COUNT:
		if ink[i] >= WALL_LEVEL:
			blocked[i] = 1
			if i % SIZE > 0: blocked[i - 1] = 1
			if i % SIZE < SIZE - 1: blocked[i + 1] = 1
			if i >= SIZE: blocked[i - SIZE] = 1
			if i < COUNT - SIZE: blocked[i + SIZE] = 1
	var areas: Array[PackedInt32Array] = []
	for i in COUNT:
		if blocked[i]:
			continue
		var area := _flood(i, blocked, false)
		var touches_border := false
		for pixel in area:
			if pixel < SIZE or pixel >= COUNT - SIZE or pixel % SIZE == 0 or pixel % SIZE == SIZE - 1:
				touches_border = true
				break
		if not touches_border and area.size() >= MIN_AREA:
			areas.append(area)
	return areas


## Returns the connected free pixels around start, and marks them blocked.
static func _flood(start: int, blocked: PackedByteArray, diagonal: bool) -> PackedInt32Array:
	var found := PackedInt32Array([start])
	blocked[start] = 1
	var next := 0
	while next < found.size():
		var pixel := found[next]
		next += 1
		var x := pixel % SIZE
		var y := pixel / SIZE
		for step_y in range(maxi(y - 1, 0), mini(y + 2, SIZE)):
			for step_x in range(maxi(x - 1, 0), mini(x + 2, SIZE)):
				if not diagonal and step_x != x and step_y != y:
					continue
				var neighbor := step_y * SIZE + step_x
				if blocked[neighbor] == 0:
					blocked[neighbor] = 1
					found.append(neighbor)
	return found


## Adds anything inside the area, such as the eyes in a face, and restores the
## pixel lost to thickened lines.
static func _fill_holes(area: PackedInt32Array) -> PackedInt32Array:
	var inside := PackedByteArray()
	inside.resize(COUNT)
	for pixel in area:
		inside[pixel] = 1
		# Areas never touch the border, so these neighbors exist.
		inside[pixel - 1] = 1
		inside[pixel + 1] = 1
		inside[pixel - SIZE] = 1
		inside[pixel + SIZE] = 1
	var reached := inside.duplicate()
	for i in SIZE:
		for pixel: int in [i, COUNT - SIZE + i, i * SIZE, i * SIZE + SIZE - 1]:
			if reached[pixel] == 0:
				_flood(pixel, reached, false)
	var filled := PackedInt32Array()
	for i in COUNT:
		if inside[i] or reached[i] == 0:
			filled.append(i)
	return filled


## Marks the ink around an area as used, so it is not found again as lines.
static func _claim_outline(filled: PackedInt32Array, ink: PackedFloat32Array, claimed: PackedByteArray, reach: int) -> PackedInt32Array:
	var seen := PackedByteArray()
	seen.resize(COUNT)
	for pixel in filled:
		seen[pixel] = 1
	var outline := PackedInt32Array()
	var edge := filled
	for step in reach:
		var next := PackedInt32Array()
		for pixel in edge:
			var x := pixel % SIZE
			for neighbor: int in [pixel - 1 if x > 0 else pixel, pixel + 1 if x < SIZE - 1 else pixel, pixel - SIZE, pixel + SIZE]:
				if neighbor < 0 or neighbor >= COUNT or seen[neighbor]:
					continue
				seen[neighbor] = 1
				if ink[neighbor] >= WALL_LEVEL * 0.5:
					next.append(neighbor)
					claimed[neighbor] = 1
					outline.append(neighbor)
		edge = next
	return outline


static func _leftover_strokes(ink: PackedFloat32Array, claimed: PackedByteArray) -> Array[PackedInt32Array]:
	var blocked := claimed.duplicate()
	for i in COUNT:
		if ink[i] < INK_LEVEL:
			blocked[i] = 1
	var strokes: Array[PackedInt32Array] = []
	for i in COUNT:
		if blocked[i] == 0:
			var stroke := _flood(i, blocked, true)
			if stroke.size() >= MIN_STROKE:
				strokes.append(stroke)
	return strokes


static func _touches(stroke: PackedInt32Array, claimed: PackedByteArray) -> bool:
	for pixel in stroke:
		var x := pixel % SIZE
		if (x > 0 and claimed[pixel - 1]) or (x < SIZE - 1 and claimed[pixel + 1]) \
				or (pixel >= SIZE and claimed[pixel - SIZE]) or (pixel < COUNT - SIZE and claimed[pixel + SIZE]):
			return true
	return false


# --- Measuring shapes -------------------------------------------------------

static func _center(pixels: PackedInt32Array) -> Vector2:
	var sum := Vector2.ZERO
	for pixel in pixels:
		sum += Vector2(pixel % SIZE, pixel / SIZE)
	return sum / pixels.size()


## Spread of the pixels: (xx, yy, xy). Includes each pixel's own width.
static func _spread(pixels: PackedInt32Array, center: Vector2) -> Vector3:
	var sum := Vector3.ZERO
	for pixel in pixels:
		var dx := pixel % SIZE - center.x
		var dy := pixel / SIZE - center.y
		sum += Vector3(dx * dx, dy * dy, dx * dy)
	return sum / pixels.size() + Vector3(1.0 / 12.0, 1.0 / 12.0, 0.0)


## Variance along the longest and shortest directions.
static func _axes(spread: Vector3) -> Vector2:
	var middle := (spread.x + spread.y) / 2.0
	var offset := sqrt(pow((spread.x - spread.y) / 2.0, 2) + spread.z * spread.z)
	return Vector2(middle + offset, maxf(middle - offset, 1e-6))


## Length of a straight stroke of evenly spread pixels.
static func _length(pixels: PackedInt32Array) -> float:
	return sqrt(12.0 * _axes(_spread(pixels, _center(pixels))).x)


## A filled spot is compact; a line or arc is long or leaves its box empty.
static func _is_spot(pixels: PackedInt32Array) -> bool:
	var axes := _axes(_spread(pixels, _center(pixels)))
	var solid := pixels.size() / (4.0 * PI * sqrt(axes.x * axes.y))  # 1 for a full ellipse.
	return axes.x / axes.y < 5.0 and solid > 0.85


## Compares an area with its best-fitting ellipse, triangle and rectangle.
static func _score_area(pixels: PackedInt32Array) -> Dictionary[String, float]:
	var center := _center(pixels)
	var spread := _spread(pixels, center)
	var axes := _axes(spread)

	# The ellipse with the same spread, overlapped with the area.
	var determinant := spread.x * spread.y - spread.z * spread.z
	var overlap := 0
	for pixel in pixels:
		var dx := pixel % SIZE - center.x
		var dy := pixel / SIZE - center.y
		if (spread.y * dx * dx - 2.0 * spread.z * dx * dy + spread.x * dy * dy) / determinant <= 4.0:
			overlap += 1
	var ellipse_area := 4.0 * PI * sqrt(determinant)
	var ellipse_fit := overlap / (pixels.size() + ellipse_area - overlap)

	var hull := _hull(pixels)
	var rectangle_fit := pixels.size() / _smallest_box_area(hull)
	var triangle_fit := pixels.size() / _smallest_triangle_area(hull)

	# Fits are compared on a common scale, on which a clean shape scores about 1.
	var fits: Dictionary[String, float] = {
		"ellipse": smoothstep(0.80, 0.95, ellipse_fit),
		"triangle": smoothstep(0.68, 0.86, triangle_fit),
		"rectangle": smoothstep(0.76, 0.93, rectangle_fit),
	}
	var best: float = fits.values().max()
	for kind in fits:
		fits[kind] *= exp(-(best - fits[kind]) / 0.35)  # The best fit suppresses others.
	var roundness := smoothstep(0.68, 0.86, sqrt(axes.y / axes.x))
	fits["circle"] = fits["ellipse"] * roundness
	fits["ellipse"] *= 1.0 - roundness
	fits["polygon"] = 1.0 - smoothstep(0.25, 0.75, best)
	return fits


## Scores a thin stroke as a line or an arc.
static func _score_stroke(pixels: PackedInt32Array, width: float) -> Dictionary[String, float]:
	var axes := _axes(_spread(pixels, _center(pixels)))
	# Thickness beyond the line's own width, relative to its length.
	var bend := maxf(sqrt(12.0 * axes.y) - width, 0.0) / sqrt(12.0 * axes.x)
	var line := 1.0 - smoothstep(0.04, 0.16, bend)
	return {"line": line, "arc": (1.0 - line) * (1.0 - smoothstep(0.08, 0.2, _circle_error(pixels, width)))}


## How far pixels stray from the best-fitting circle, relative to its radius.
static func _circle_error(pixels: PackedInt32Array, width: float) -> float:
	var center := _center(pixels)
	var suu := 0.0; var svv := 0.0; var suv := 0.0; var su := 0.0; var sv := 0.0
	for pixel in pixels:
		var u := pixel % SIZE - center.x
		var v := pixel / SIZE - center.y
		var square := u * u + v * v
		suu += u * u; svv += v * v; suv += u * v
		su += u * square / 2.0; sv += v * square / 2.0
	var determinant := suu * svv - suv * suv
	if determinant < 1e-6:
		return INF
	var middle := Vector2(su * svv - sv * suv, sv * suu - su * suv) / determinant
	var radius := sqrt(middle.length_squared() + (suu + svv) / pixels.size())
	var error := 0.0
	for pixel in pixels:
		var distance := (Vector2(pixel % SIZE, pixel / SIZE) - center - middle).length() - radius
		error += distance * distance
	return maxf(sqrt(error / pixels.size()) - width / 3.0, 0.0) / radius


static func _hull(pixels: PackedInt32Array) -> PackedVector2Array:
	# Only the ends of each row can be on the hull.
	var left := {}
	var right := {}
	for pixel in pixels:
		var y := pixel / SIZE
		var x := pixel % SIZE
		left[y] = mini(left.get(y, x), x)
		right[y] = maxi(right.get(y, x), x)
	var corners := PackedVector2Array()
	for y: int in left:
		corners.append_array([Vector2(left[y], y), Vector2(left[y], y + 1), Vector2(right[y] + 1, y), Vector2(right[y] + 1, y + 1)])
	var hull := Geometry2D.convex_hull(corners)
	hull.remove_at(hull.size() - 1)  # Godot repeats the first point.
	return hull


## Area of the smallest rectangle, at any angle, around a convex polygon.
static func _smallest_box_area(hull: PackedVector2Array) -> float:
	var smallest := INF
	for i in hull.size():
		var along := (hull[i] - hull[i - 1]).normalized()
		var across := along.orthogonal()
		var low := Vector2(INF, INF)
		var high := -low
		for point in hull:
			var turned := Vector2(point.dot(along), point.dot(across))
			low = low.min(turned)
			high = high.max(turned)
		# Square pixels stick out of a tilted edge; an upright one has none.
		var jagged := absf(along.x) + absf(along.y) - 1.0
		smallest = minf(smallest, (high.x - low.x - jagged) * (high.y - low.y - jagged))
	return smallest


## Area of the smallest triangle around a convex polygon, using its own sides.
## Measuring from outside means that corners rounded by thick lines still fit.
static func _smallest_triangle_area(hull: PackedVector2Array) -> float:
	var count := hull.size()
	var smallest := INF
	for i in count:
		for j in range(i + 1, count):
			for k in range(j + 1, count):
				var a := _crossing(hull, i, j)
				var b := _crossing(hull, j, k)
				var c := _crossing(hull, k, i)
				if a.is_finite() and b.is_finite() and c.is_finite():
					smallest = minf(smallest, absf((b - a).cross(c - a)) / 2.0)
	return smallest


## Where two sides of a hull meet when extended forward from the first, or INF
## if they only meet behind it and so cannot enclose the hull.
static func _crossing(hull: PackedVector2Array, first: int, second: int) -> Vector2:
	var from := hull[first - 1]
	var along := hull[first] - from
	var other := hull[second] - hull[second - 1]
	var turn := along.cross(other)
	var hull_turn := (hull[0] - hull[-1]).cross(hull[1] - hull[0])
	if turn * hull_turn <= 1e-9:
		return Vector2.INF
	return from + along * ((hull[second] - from).cross(other) / turn)

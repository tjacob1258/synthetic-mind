extends RefCounted
## Decides where memories sit inside the memory region.
##
## Links pull memories together and crowding pushes them apart, so related
## memories gather into clusters as associations form. The work is spread over
## many frames and stops once everything has settled. Uses no scene nodes.

const MindState := preload("res://core/model/mind_state.gd")
# Memories keep a distance that lets them fill the region, within these limits.
const MIN_SPACING := 0.9
const MAX_SPACING := 2.7
const PULL := 0.12
const PUSH := 0.5
# With more links than this, each one pulls less, or large minds would collapse
# into a dense ball.
const FULL_PULL_LINKS := 5.0
const MAX_STEP := 0.25
const SMALLEST_STEP := 0.004
const COOLING := 0.985
const LINK_LENGTH := 1.1     # Linked memories pull until this close, in spacings.
const MARGIN := 0.5          # Kept free inside the region's surface.
const GOLDEN_ANGLE := 2.399963

var positions: Dictionary[String, Vector3] = {}

var _center: Vector3
var _radius: float
var _ids: Array[String] = []
var _cells: Dictionary[Vector3i, Array] = {}
var _spacing := MAX_SPACING
var _next := 0
var _moved_this_pass := false
# How far memories may move, from 1 down to 0 as the layout settles.
var _heat := 0.0


func _init(center: Vector3, radius: float) -> void:
	_center = center
	_radius = radius - MARGIN


func is_settled() -> bool:
	return _heat <= 0.0


## Call when links change, so that memories can rearrange.
func disturb(amount: float = 0.4) -> void:
	_heat = maxf(_heat, amount)


func add(id: String) -> void:
	if positions.has(id):
		return
	# A sunflower pattern filling the ball, so new memories start apart.
	var i := _ids.size()
	var height := 1.0 - 2.0 * fposmod((i + 0.5) * 0.618034, 1.0)
	var around := sqrt(1.0 - height * height)
	var direction := Vector3(around * cos(i * GOLDEN_ANGLE), height, around * sin(i * GOLDEN_ANGLE))
	var distance := pow(fposmod((i + 0.5) * 0.754878, 1.0), 1.0 / 3.0)
	_ids.append(id)
	positions[id] = _center + direction * distance * _radius
	_cell_of(positions[id]).append(id)
	_update_spacing()
	disturb(1.0)


func remove(id: String) -> void:
	if not positions.has(id):
		return
	_cell_of(positions[id]).erase(id)
	positions.erase(id)
	_ids.erase(id)
	_update_spacing()
	disturb()


## Adjusts the next few memories. Returns the ones that moved.
func relax(state: MindState, count: int) -> Array[String]:
	var moved: Array[String] = []
	if is_settled() or _ids.is_empty():
		return moved
	for i in mini(count, _ids.size()):
		if _next >= _ids.size():
			_next = 0
			_heat = _heat * COOLING if _moved_this_pass else 0.0
			if _heat < 0.02:
				_heat = 0.0
			_moved_this_pass = false
			if is_settled():
				break
		var id := _ids[_next]
		_next += 1
		if _move(id, state):
			moved.append(id)
			_moved_this_pass = true
	return moved


## Settles completely, or until the time runs out. For newly loaded minds.
func settle(state: MindState, max_milliseconds: int) -> void:
	var deadline := Time.get_ticks_msec() + max_milliseconds
	while not is_settled() and Time.get_ticks_msec() < deadline:
		relax(state, _ids.size())


## The minimum distance memories try to keep.
func spacing() -> float:
	return _spacing


func _update_spacing() -> void:
	var volume := 4.0 / 3.0 * PI * pow(_radius, 3)
	var wanted := clampf(0.95 * pow(volume / maxi(_ids.size(), 1), 1.0 / 3.0), MIN_SPACING, MAX_SPACING)
	if absf(wanted - _spacing) < 0.05 * _spacing:
		return
	_spacing = wanted
	_cells.clear()  # Cells are as large as the spacing.
	for id in _ids:
		_cell_of(positions[id]).append(id)


func _move(id: String, state: MindState) -> bool:
	var here := positions[id]
	var force := Vector3.ZERO
	var outgoing := state.outgoing(id)
	var incoming := state.incoming(id)
	for link in outgoing:
		force += _pull(here, link.target, link.weight)
	for link in incoming:
		force += _pull(here, link.source, link.weight)
	force *= minf(1.0, FULL_PULL_LINKS / maxf(outgoing.size() + incoming.size(), 1.0))
	var cell := _cell(here)
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				for other: String in _cells.get(cell + Vector3i(x, y, z), []):
					var away := here - positions[other]
					var distance := away.length()
					if other != id and distance < _spacing:
						if distance < 0.001:
							away = Vector3(0.01, 0.02, 0.03)
							distance = away.length()
						force += away / distance * (_spacing - distance) * PUSH
	var there := here + force.limit_length(MAX_STEP) * _heat
	var from_center := there - _center
	if from_center.length() > _radius:
		there = _center + from_center.normalized() * _radius
	if there.distance_to(here) < SMALLEST_STEP:
		return false
	if _cell(there) != cell:
		_cell_of(here).erase(id)
		_cell_of(there).append(id)
	positions[id] = there
	return true


func _pull(here: Vector3, other: String, weight: float) -> Vector3:
	var toward: Vector3 = positions.get(other, here) - here
	var distance := toward.length()
	var rest := LINK_LENGTH * _spacing
	return toward / distance * (distance - rest) * PULL * weight if distance > rest else Vector3.ZERO


func _cell(point: Vector3) -> Vector3i:
	return Vector3i((point / _spacing).floor())


func _cell_of(point: Vector3) -> Array:
	return _cells.get_or_add(_cell(point), [])

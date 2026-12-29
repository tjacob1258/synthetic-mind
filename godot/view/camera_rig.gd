extends Camera3D
## Looks around the mind.
##
##   Drag            turn             Wheel, pinch   move closer or away
##   Shift+drag      slide            Two fingers    turn (trackpad)
##   W A S D Q E     move             F              switch orbit and fly
##   Click           select           Double-click   go to a node
##   H               whole mind
##
## In orbit mode dragging turns around the point of interest; in fly mode it
## turns the head.

signal clicked(screen_position: Vector2)
signal double_clicked(screen_position: Vector2)

const HOME_FOCUS := Vector3(0, 12.3, 0)
const HOME_DISTANCE := 41.0
const HOME_YAW := 0.42
const HOME_PITCH := 0.3
const TURN := 0.006
const MAX_PITCH := 1.5
const SMOOTHING := 10.0
const CLICK_DISTANCE := 5.0

var focus := HOME_FOCUS
var distance := HOME_DISTANCE
var yaw := HOME_YAW
var pitch := HOME_PITCH
var flying := false

# What is on screen, which follows the values above smoothly.
var _shown_focus := HOME_FOCUS
var _shown_distance := HOME_DISTANCE
var _shown_yaw := HOME_YAW
var _shown_pitch := HOME_PITCH
var _pressed := false
var _dragged := 0.0


func _init() -> void:
	fov = 45
	near = 0.1
	far = 300
	_apply()


func home() -> void:
	focus = HOME_FOCUS
	distance = HOME_DISTANCE
	yaw = HOME_YAW
	pitch = HOME_PITCH


func go_to(point: Vector3, new_distance: float = 9.0) -> void:
	focus = point
	distance = new_distance


## Turns by an amount of mouse movement, in pixels.
func turn(movement: Vector2) -> void:
	var eye := focus - _forward(yaw, pitch) * distance
	yaw -= movement.x * TURN
	pitch = clampf(pitch + movement.y * TURN, -MAX_PITCH, MAX_PITCH)
	if flying:
		focus = eye + _forward(yaw, pitch) * distance


func slide(movement: Vector2) -> void:
	focus += (basis.x * -movement.x + basis.y * movement.y) * distance * 0.0012


func zoom(factor: float) -> void:
	distance = clampf(distance * factor, 1.5, 120.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			zoom(0.92)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			zoom(1.09)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and event.double_click:
				double_clicked.emit(event.position)
			elif not event.pressed and _pressed and _dragged < CLICK_DISTANCE:
				clicked.emit(event.position)
			_pressed = event.pressed
			_dragged = 0.0
	elif event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
		_dragged += event.relative.length()
		if event.shift_pressed or event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			slide(event.relative)
		else:
			turn(event.relative)
	elif event is InputEventMagnifyGesture:
		zoom(1.0 / event.factor)
	elif event is InputEventPanGesture:
		turn(-event.delta * 8.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F:
			flying = not flying
		elif event.keycode == KEY_H:
			home()


func _process(delta: float) -> void:
	# Leave the keys alone while something else, such as a text field, has them.
	if get_viewport().gui_get_focus_owner() == null and not Input.is_key_pressed(KEY_META):
		var move := Vector3(
				float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
				float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
				float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		focus += basis * move * delta * maxf(distance, 6.0) * 0.6
	var blend := 1.0 - exp(-SMOOTHING * delta)
	_shown_focus = _shown_focus.lerp(focus, blend)
	_shown_distance = lerpf(_shown_distance, distance, blend)
	_shown_yaw = lerpf(_shown_yaw, yaw, blend)
	_shown_pitch = lerpf(_shown_pitch, pitch, blend)
	_apply()


func _apply() -> void:
	var forward := _forward(_shown_yaw, _shown_pitch)
	transform = Transform3D(Basis.looking_at(forward), _shown_focus - forward * _shown_distance)


static func _forward(at_yaw: float, at_pitch: float) -> Vector3:
	return Vector3(-sin(at_yaw) * cos(at_pitch), -sin(at_pitch), -cos(at_yaw) * cos(at_pitch))

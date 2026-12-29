extends Node3D
## A limited number of labels, given to the nodes that matter most right now.
## Naming hundreds of memories at once would be slow and unreadable.

const SIZE := 34
const INTERVAL := 0.1
const FONT_SIZE := 48

var _labels: Array[Label3D] = []
var _wait := 0.0


func _init() -> void:
	for i in SIZE:
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font_size = FONT_SIZE
		label.outline_size = 14
		label.outline_modulate = Color(0.01, 0.012, 0.03, 0.85)
		label.visible = false
		_labels.append(label)
		add_child(label)


## view is the MindView that owns this pool.
func advance(delta: float, view: Node3D) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = INTERVAL
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := camera.global_position if camera != null else Vector3(0, 12, 40)
	var used := 0
	var taken: Array[Rect2] = []
	for wanted: Array in view.label_candidates(eye, SIZE * 4):
		if used == SIZE:
			break
		var level: float = clampf(wanted[3], 0.0, 1.0)
		var pixel_size := lerpf(0.0065, 0.0105, level)
		if camera != null:
			var area := _screen_area(camera, wanted[2], wanted[1], pixel_size)
			# Overlapping names are unreadable, so the more important one wins.
			if not area.has_area() or taken.any(func(other: Rect2) -> bool: return other.intersects(area)):
				continue
			taken.append(area)
		var label := _labels[used]
		used += 1
		label.visible = true
		label.text = wanted[1]
		label.position = wanted[2]
		label.pixel_size = pixel_size
		label.modulate = Color(0.62, 0.67, 0.8, 0.75).lerp(Color.WHITE, level)
	for i in range(used, SIZE):
		_labels[i].visible = false


## Roughly where a label appears on screen, or an empty area if out of sight.
func _screen_area(camera: Camera3D, at: Vector3, text: String, pixel_size: float) -> Rect2:
	if camera.is_position_behind(at):
		return Rect2()
	var center := camera.unproject_position(at)
	var scale := camera.unproject_position(at + camera.global_basis.y).distance_to(center) * pixel_size
	var extent := Vector2(text.length() * FONT_SIZE * 0.55, FONT_SIZE * 0.9) * scale
	var area := Rect2(center - extent / 2.0, extent)
	return area if get_viewport().get_visible_rect().intersects(area) else Rect2()

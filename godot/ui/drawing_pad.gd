extends Control
## A picture to draw on: blank, a starter drawing or the user's own image.

const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const SIDE := 256
const MAX_UNDO := 20
## Half a line's width as a share of the picture, like the starter drawings.
const BRUSH := 1.1 / 64.0

signal changed

var _image: Image
var _texture := ImageTexture.new()
var _undo: Array[Image] = []
var _ink := Color.WHITE
var _drawing := false
var _last := Vector2.ZERO


func _init() -> void:
	custom_minimum_size = Vector2(SIDE, SIDE)
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	_set_image(_blank())


func clear() -> void:
	_remember()
	_set_image(_blank())


func undo() -> void:
	if not _undo.is_empty():
		_set_image(_undo.pop_back())


func can_undo() -> bool:
	return not _undo.is_empty()


## Shows a copy of any picture, scaled to fit.
func set_picture(image: Image) -> void:
	_remember()
	_set_image(PixelLayer.on_paper(image, SIDE))


## Shows 64 x 64 brightness values.
func set_values(values: PackedFloat32Array) -> void:
	var small := Image.create_empty(PixelLayer.SIZE, PixelLayer.SIZE, false, Image.FORMAT_RGBA8)
	for i in values.size():
		small.set_pixel(i % PixelLayer.SIZE, i / PixelLayer.SIZE, Color(values[i], values[i], values[i]))
	small.resize(SIDE, SIDE, Image.INTERPOLATE_BILINEAR)
	_remember()
	_set_image(small)


## What the mind will see.
func values() -> PackedFloat32Array:
	return PixelLayer.from_image(_image)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drawing = event.pressed
		if event.pressed:
			_remember()
			_last = _to_image(event.position)
			_line(_last, _last)
		accept_event()
	elif event is InputEventMouseMotion and _drawing:
		var to := _to_image(event.position)
		_line(_last, to)
		_last = to
		accept_event()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.07))
	draw_texture_rect(_texture, _area(), false)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.3, 0.38, 0.62, 0.6), false, 1.0)


## Where the picture is, inside this control.
func _area() -> Rect2:
	var picture := Vector2(_image.get_size())
	var shown := picture * minf(size.x / picture.x, size.y / picture.y)
	return Rect2((size - shown) / 2.0, shown)


func _to_image(point: Vector2) -> Vector2:
	var area := _area()
	return (point - area.position) / area.size * Vector2(_image.get_size())


func _line(from: Vector2, to: Vector2) -> void:
	var radius := BRUSH * maxi(_image.get_width(), _image.get_height())
	var limit := _image.get_size()
	var low := Vector2i((from.min(to) - Vector2.ONE * (radius + 1.0)).floor()).clamp(Vector2i.ZERO, limit)
	var high := Vector2i((from.max(to) + Vector2.ONE * (radius + 1.0)).ceil()).clamp(Vector2i.ZERO, limit)
	for y in range(low.y, high.y):
		for x in range(low.x, high.x):
			var point := Vector2(x + 0.5, y + 0.5)
			var distance := point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))
			var cover := clampf(radius + 0.5 - distance, 0.0, 1.0)
			if cover > 0.0:
				_image.set_pixel(x, y, _image.get_pixel(x, y).lerp(_ink, cover))
	_texture.update(_image)
	queue_redraw()
	changed.emit()


func _set_image(image: Image) -> void:
	_image = image
	_texture.set_image(image)
	# Draw in white on dark pictures and in black on light ones.
	var brightness := 0.0
	for i in 32:
		var x := i * (image.get_width() - 1) / 31
		brightness += (image.get_pixel(x, 0).get_luminance() + image.get_pixel(x, image.get_height() - 1).get_luminance()) / 64.0
	_ink = Color.WHITE if brightness < 0.5 else Color.BLACK
	queue_redraw()
	changed.emit()


func _remember() -> void:
	_undo.append(_image.duplicate())
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()


func _blank() -> Image:
	var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	return image

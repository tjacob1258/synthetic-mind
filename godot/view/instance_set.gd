extends MultiMeshInstance3D
## Draws many copies of one mesh in a single call, each found by its key.
##
## Changes are collected in memory and sent to the graphics card once per frame
## by flush(), however many there were.

# Per copy: a 3x4 transform, a color and four values for the shader.
const STRIDE := 20
const COLOR := 12
const CUSTOM := 16

var _keys: Array = []
var _index := {}
var _data := PackedFloat32Array()
var _dirty := false


func setup(mesh: Mesh, material: ShaderMaterial, bounds: AABB) -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	material_override = material
	# Copies move without telling Godot, so give fixed bounds for culling.
	custom_aabb = bounds
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func count() -> int:
	return _keys.size()


func has(key: Variant) -> bool:
	return _index.has(key)


func keys() -> Array:
	return _keys


## Adds a copy, or moves it if the key exists.
func place(key: Variant, where: Transform3D) -> void:
	var at := _offset_or_add(key)
	for row in 3:
		_data[at + row * 4] = where.basis.x[row]
		_data[at + row * 4 + 1] = where.basis.y[row]
		_data[at + row * 4 + 2] = where.basis.z[row]
		_data[at + row * 4 + 3] = where.origin[row]
	_dirty = true


func tint(key: Variant, color: Color) -> void:
	var linear := color.srgb_to_linear()
	_write(key, COLOR, linear.r, linear.g, linear.b, 1.0)


func set_custom(key: Variant, x: float, y: float, z: float, w: float) -> void:
	_write(key, CUSTOM, x, y, z, w)


func custom(key: Variant) -> Vector4:
	var at: int = _index[key] * STRIDE + CUSTOM
	return Vector4(_data[at], _data[at + 1], _data[at + 2], _data[at + 3])


## Removes a copy by moving the last one into its place.
func remove(key: Variant) -> void:
	if not _index.has(key):
		return
	var index: int = _index[key]
	var last := _keys.size() - 1
	if index != last:
		for i in STRIDE:
			_data[index * STRIDE + i] = _data[last * STRIDE + i]
		_keys[index] = _keys[last]
		_index[_keys[index]] = index
	_keys.pop_back()
	_index.erase(key)
	_dirty = true


func clear() -> void:
	_keys.clear()
	_index.clear()
	_dirty = true


func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	var capacity := _data.size() / STRIDE
	if multimesh.instance_count != capacity:
		multimesh.instance_count = capacity
	if capacity > 0:
		multimesh.buffer = _data
	multimesh.visible_instance_count = _keys.size()


func _write(key: Variant, part: int, x: float, y: float, z: float, w: float) -> void:
	var at: int = _index[key] * STRIDE + part
	_data[at] = x
	_data[at + 1] = y
	_data[at + 2] = z
	_data[at + 3] = w
	_dirty = true


func _offset_or_add(key: Variant) -> int:
	if _index.has(key):
		return _index[key] * STRIDE
	var index := _keys.size()
	_keys.append(key)
	_index[key] = index
	if (index + 1) * STRIDE > _data.size():
		_data.resize(maxi(64, (index + 1) * 2) * STRIDE)
	var at := index * STRIDE
	for i in STRIDE:
		_data[at + i] = 0.0
	return at

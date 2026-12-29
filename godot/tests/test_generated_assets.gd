extends "res://tests/test_case.gd"
## Checks the files Blender exports to res://assets/generated.

const Contract := preload("res://core/contract/contract.gd")
const FOLDER := "res://assets/generated"


func test_layout_matches_spec() -> void:
	var spec: Dictionary = Contract.load_spec().document
	var result := Contract.load_document("layout", FOLDER + "/layout.json")
	expect_equal(result.errors, [] as Array[String], "layout is valid")
	if not result.ok():
		return
	var layout: Dictionary = result.document
	expect_equal(layout["spec_version"], spec["spec_version"], "spec version")
	expect_equal(layout["memory_region"]["center"], spec["memory_region"]["center"], "memory center")
	for i in spec["layers"].size():
		var layer: Dictionary = spec["layers"][i]
		var placed: Dictionary = layout["layers"][i]
		expect_equal(placed["id"], layer["id"], "layer order")
		expect_equal(placed["origin"][1], layer["height"], "height of " + layer["id"])
		if layer.has("grid"):
			var grid: Dictionary = layer["grid"]
			expect_equal(placed["node_positions"].size(), int(grid["columns"] * grid["rows"] * grid["channels"]), "slots in " + layer["id"])


func test_meshes_load() -> void:
	for asset: Dictionary in Contract.load_spec().document["assets"]:
		var root := _load_scene(FOLDER.path_join(asset["file"]))
		expect_true(root != null, asset["file"] + " loads")
		if root == null:
			continue
		var found := root.find_children("*", "MeshInstance3D", true, false)
		expect_equal(found.size(), 1, asset["file"] + " has one mesh")
		if found.size() == 1:
			var instance: MeshInstance3D = found[0]
			expect_equal(instance.transform, Transform3D.IDENTITY, asset["file"] + " is not offset")
			expect_true(instance.mesh.surface_get_material(0) != null, asset["file"] + " has a material")
			if asset["id"] == "pathway":
				_check_pathway(instance.mesh)
			else:
				var center := instance.mesh.get_aabb().get_center()
				expect_true(center.length() < 0.01, asset["file"] + " is centered")
		root.free()


## Godot stretches the pathway along Y and moves pulses along UV.y.
func _check_pathway(mesh: Mesh) -> void:
	var box := mesh.get_aabb()
	expect_true(is_equal_approx(box.position.y, 0.0) and is_equal_approx(box.size.y, 1.0), "pathway spans Y 0 to 1")
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var aligned := uvs.size() == points.size()
	for i in uvs.size():
		aligned = aligned and absf(uvs[i].y - points[i].y) < 0.001
	expect_true(aligned, "pathway UV.y follows its length")


func _load_scene(path: String) -> Node:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return null
	return document.generate_scene(state)

extends RefCounted
## Builds the parts that never change: frames, titles, shell, light and sky.


static func environment() -> Node3D:
	var root := Node3D.new()
	var world := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.012, 0.016, 0.035)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.5, 0.58, 0.8)
	settings.ambient_light_energy = 0.5
	settings.tonemap_mode = Environment.TONE_MAPPER_AGX
	settings.glow_enabled = true
	settings.glow_intensity = 0.7
	settings.glow_bloom = 0.04
	settings.glow_hdr_threshold = 0.9
	world.environment = settings
	root.add_child(world)
	for light_settings: Array in [[Vector3(-35, -40, 0), Color(0.75, 0.85, 1.0), 0.8], [Vector3(-10, 150, 0), Color(0.7, 0.45, 1.0), 0.6]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = light_settings[0]
		light.light_color = light_settings[1]
		light.light_energy = light_settings[2]
		root.add_child(light)
	return root


## A square outline around a layer, with its name.
static func frame(center: Vector3, title: String, color: Color) -> Node3D:
	var root := Node3D.new()
	root.position = center
	var half := 5.1
	for side in 4:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(half * 2 + 0.03, 0.03, 0.03)
		bar.mesh = box
		bar.material_override = _flat(Color(color, 1.0) * 0.8)
		bar.rotation.y = side * PI / 2
		bar.position = Vector3(0, 0, half).rotated(Vector3.UP, side * PI / 2)
		root.add_child(bar)
	var label := _title(title, color)
	label.position = Vector3(half + 0.4, 0, half)
	root.add_child(label)
	return root


## Faint circles that outline the memory region.
static func shell(center: Vector3, radius: float, color: Color) -> Node3D:
	var root := Node3D.new()
	root.position = center
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for ring in 9:
		for i in 96:
			for step in 2:
				var angle := TAU * (i + step) / 96.0
				var point := Vector3(cos(angle), sin(angle), 0)
				if ring < 6:
					point = point.rotated(Vector3.UP, PI * ring / 6.0)
				else:
					var height := (ring - 7) * 0.5
					point = Vector3(cos(angle) * sqrt(1 - height * height), height, sin(angle) * sqrt(1 - height * height))
				mesh.surface_add_vertex(point * radius)
	mesh.surface_end()
	var lines := MeshInstance3D.new()
	lines.mesh = mesh
	var material := _flat(Color(color, 0.13))
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines.material_override = material
	root.add_child(lines)
	var label := _title("Memory", color)
	# Shifted on screen, not in space, so it stays beside the sphere.
	label.offset.x = (radius + 0.5) / label.pixel_size
	root.add_child(label)
	return root


## The ring around the selected node.
static func marker() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.6
	ring.mesh = torus
	ring.material_override = _flat(Color.WHITE)
	ring.visible = false
	return ring


static func _title(text: String, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.0085
	label.modulate = color
	label.outline_size = 0
	# Fades out nearby, where it would cover the nodes.
	label.visibility_range_begin = 20.0
	label.visibility_range_begin_margin = 4.0
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return label


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

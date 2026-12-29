extends "res://tests/test_case.gd"
## The 3D view's logic. How it looks and how fast it runs need a real window:
## see view_capture.gd and view_benchmark.gd.

const Contract := preload("res://core/contract/contract.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MemoryNode := preload("res://core/model/memory_node.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const StarterMind := preload("res://app/starter_mind.gd")
const MindView := preload("res://view/mind_view.gd")
const SnapshotExport := preload("res://view/snapshot_export.gd")
const MemoryLayout := preload("res://view/memory_layout.gd")
const InstanceSet := preload("res://view/instance_set.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const FRAME := 1.0 / 60.0


func test_instances_survive_removal() -> void:
	var instances := InstanceSet.new()
	instances.setup(BoxMesh.new(), ShaderMaterial.new(), AABB())
	for i in 100:
		instances.place(i, Transform3D(Basis.IDENTITY, Vector3(i, 0, 0)))
		instances.set_custom(i, i, 0, 0, 0)
	instances.remove(0)
	instances.remove(50)
	instances.remove(99)
	instances.remove(1234)
	instances.flush()
	expect_equal(instances.count(), 97, "count")
	expect_equal(instances.multimesh.visible_instance_count, 97, "drawn")
	var correct := true
	for key: int in instances.keys():
		correct = correct and instances.custom(key).x == key
	expect_true(correct, "every key still finds its own data")
	expect_true(not instances.has(50), "removed")
	instances.free()


func test_layout_groups_linked_memories() -> void:
	var engine := _engine()
	var layout := MemoryLayout.new(Vector3(0, 19.5, 0), 6.0)
	# Two groups of six, linked within but not between.
	for i in 12:
		layout.add(engine.add_memory("m%d" % i).id)
	for i in 12:
		for j in 12:
			if i != j and i / 6 == j / 6:
				engine.connect_memories("mem:m%d" % i, "mem:m%d" % j, 0.9)
	layout.settle(engine.state, 5000)
	expect_true(layout.is_settled(), "comes to rest")
	var within := 0.0
	var between := 0.0
	var closest := INF
	for i in 12:
		expect_true(layout.positions["mem:m%d" % i].distance_to(Vector3(0, 19.5, 0)) <= 6.0, "inside the region")
		for j in i:
			var distance := layout.positions["mem:m%d" % i].distance_to(layout.positions["mem:m%d" % j])
			closest = minf(closest, distance)
			if i / 6 == j / 6:
				within += distance / 30.0
			else:
				between += distance / 36.0
	expect_true(within < between * 0.8, "linked memories are closer: %.2f and %.2f" % [within, between])
	expect_true(closest > 0.8, "no overlap: %.2f" % closest)


func test_view_follows_changes() -> void:
	var engine := _engine()
	var view := _view(engine)
	StarterMind.fill(engine)
	view.advance(FRAME)
	_expect_match(view, engine, "after teaching")
	engine.remove_memory("mem:house")
	engine.disconnect_memories("mem:tree", "mem:leaf")
	view.advance(FRAME)
	_expect_match(view, engine, "after removal")
	expect_true(not view.has_node_at("mem:house", "memory"), "removed memory is gone")
	expect_true(engine.remove_recognizer("concept:house"), "concept removed")
	view.advance(FRAME)
	_expect_match(view, engine, "after removing a concept")
	view.free()


func test_replacing_the_mind() -> void:
	var engine := _engine()
	StarterMind.fill(engine)
	var saved := engine.state.to_dict()
	var view := _view(engine)
	engine.perceive(_picture("house"))
	view.select("mem:house", "memory")
	engine.new_mind("Empty")
	view.advance(FRAME)
	_expect_match(view, engine, "empty mind")
	expect_equal(view.selection(), "", "selection cleared")
	expect_equal(engine.load_document(saved), [] as Array[String], "loaded")
	view.advance(FRAME)
	_expect_match(view, engine, "loaded mind")
	view.free()


func test_more_recognizers_than_slots() -> void:
	var engine := _engine()
	StarterMind.fill(engine)
	var view := _view(engine)
	var concept: RefCounted = engine.state.recognizers["concept:house"]
	for i in 30:
		var data: Dictionary = concept.to_dict()
		data["id"] = "concept:extra_%d" % i
		data["label"] = "extra %d" % i
		expect_true(engine.add_recognizer(concept.get_script().from_dict(data)), "added %d" % i)
	view.advance(FRAME)
	var places := {}
	for id: String in engine.state.recognizers:
		if id.begins_with("concept:"):
			places[view.position_of(id, "concepts")] = true
	expect_equal(places.size(), 38, "every concept has its own place")
	view.free()


func test_wave_reaches_memory_last() -> void:
	var engine := _engine()
	StarterMind.fill(engine)
	var view := _view(engine)
	engine.perceive(_picture("house"))
	engine.step()
	engine.step()
	_run(view, 0.5)
	expect_equal(view.shown_level("mem:house"), 0.0, "still dark while the wave climbs")
	_run(view, MindView.WAVE)
	expect_true(view.shown_level("mem:house") > 0.3, "lit when the wave arrives")
	expect_true(view.shown_level("mem:door") > 0.05, "spreads to linked memories")
	expect_equal(view.shown_level("mem:cup"), 0.0, "unrelated memory stays dark")
	_run(view, 12.0)
	expect_true(view.shown_level("mem:house") < 0.01, "fades")
	view.free()


func test_view_does_not_change_the_mind() -> void:
	var engine := _engine()
	StarterMind.fill(engine)
	var alone := _engine()
	StarterMind.fill(alone)
	var view := _view(engine)
	for mind: MindEngine in [engine, alone]:
		mind.perceive(_picture("sun"))
		for i in 20:
			mind.step()
			if mind == engine:
				view.advance(FRAME)
	expect_equal(JSON.stringify(engine.state.to_dict()), JSON.stringify(alone.state.to_dict()), "same mind with and without a view")
	view.free()


func test_picking() -> void:
	var engine := _engine()
	StarterMind.fill(engine)
	var view := _view(engine)
	var eye := Vector3(9, 17, 38)
	for node: Array in [["mem:house", "memory"], ["concept:car", "concepts"], ["shape:circle", "shapes"]]:
		# Look from very close, so nothing else is in the way.
		var target := view.position_of(node[0], node[1])
		var direction := (target - eye).normalized()
		expect_equal(view.pick(target - direction, direction), node, "finds " + node[0])
	var pixel := view.position_of("2000", "pixels")
	expect_equal(view.pick(pixel + Vector3.UP, Vector3.DOWN), ["2000", "pixels"], "finds a pixel")
	expect_equal(view.pick(eye, Vector3.BACK), [], "nothing behind")
	view.free()


func test_export_for_blender() -> void:
	var engine := _engine()
	var view := _view(engine)
	expect_equal(Contract.check("snapshot", SnapshotExport.build(view)), [] as Array[String], "an empty mind")
	StarterMind.fill(engine)
	view.advance(FRAME)
	engine.perceive(_picture("house"))
	for i in 40:
		engine.step()
		view.advance(FRAME)
	var document := SnapshotExport.build(view)
	expect_equal(Contract.check("snapshot", document), [] as Array[String], "valid")
	var nodes := {}
	var memories := 0
	for node: Dictionary in document["nodes"]:
		nodes[node["id"]] = node
		memories += int(node["kind"] == "memory")
	expect_equal(memories, engine.state.memories.size(), "every memory")
	expect_true(nodes["mem:house"]["activation"] > 0.8, "bright although it has faded by now")
	expect_true(nodes["mem:door"]["activation"] > 0.1, "linked memory")
	expect_equal(nodes["mem:cup"]["activation"], 0.0, "unrelated memory")
	expect_true(nodes["concept:house"]["activation"] > 0.9 and nodes["shape:triangle"]["activation"] > 0.5, "patterns")
	var between: int = document["associations"].filter(func(link: Dictionary) -> bool:
		return nodes[link["source"]]["kind"] == "memory").size()
	expect_equal(between, engine.state.association_count(), "every link between memories")
	view.free()


func test_camera() -> void:
	var camera := CameraRig.new()
	var middle := camera.focus
	camera.turn(Vector2(100, 50))
	expect_equal(camera.focus, middle, "orbiting keeps the point of interest")
	camera.flying = true
	camera.turn(Vector2(100, 0))
	expect_true(camera.focus != middle, "flying turns the head")
	camera.turn(Vector2(0, 99999))
	expect_equal(camera.pitch, CameraRig.MAX_PITCH, "cannot flip over")
	for i in 200:
		camera.zoom(0.5)
	expect_equal(camera.distance, 1.5, "nearest")
	camera.home()
	expect_equal(camera.focus, CameraRig.HOME_FOCUS, "home")
	camera.free()


func _engine() -> MindEngine:
	return MindEngine.new(Contract.load_spec().document)


func _view(engine: MindEngine) -> MindView:
	var view := MindView.new()
	view.setup(engine)
	view.advance(FRAME)
	return view


func _picture(label: String) -> PackedFloat32Array:
	return Drawing.render(StarterMind.drawings()[label])


func _run(view: MindView, seconds: float) -> void:
	for i in ceili(seconds / FRAME):
		view.advance(FRAME)


## Checks that the view draws exactly what the mind contains.
func _expect_match(view: MindView, engine: MindEngine, when: String) -> void:
	expect_equal(view._memories.count(), engine.state.memories.size(), when + ": memories")
	expect_equal(view._links.count(), engine.state.association_count(), when + ": links")
	var recognizers: int = view._layers["objects"].count() + view._layers["concepts"].count()
	expect_equal(recognizers, engine.state.recognizers.size(), when + ": recognizers")
	# Source and target -> strongest weight.
	var expected := {}
	for recognizer: RefCounted in engine.state.recognizers.values():
		for input: RefCounted in recognizer.inputs:
			var key: String = input.source + ">" + recognizer.id
			expected[key] = maxf(expected.get(key, 0.0), input.weight)
	for memory: MemoryNode in engine.state.memories.values():
		if memory.concept_id != "":
			expected[memory.concept_id + ">" + memory.id] = 1.0
	expect_equal(view._structure.count(), expected.size(), when + ": links between layers")
	var correct := true
	for key: String in expected:
		correct = correct and view._structure.has(key) and absf(view._structure.custom(key).x - expected[key]) < 1e-5
	expect_true(correct, when + ": weights between layers")

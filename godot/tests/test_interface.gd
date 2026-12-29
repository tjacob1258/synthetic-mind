extends "res://tests/test_case.gd"
## Logic behind the interface. ui_walkthrough.gd covers the panels themselves.

const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const NodeSearch := preload("res://core/node_search.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindController := preload("res://app/mind_controller.gd")
const MindSession := preload("res://app/mind_session.gd")
const MindStore := preload("res://core/persistence/mind_store.gd")
const StarterMind := preload("res://app/starter_mind.gd")
const DrawingPad := preload("res://ui/drawing_pad.gd")
const FOLDER := "user://test_interface"


func test_search_order() -> void:
	var engine := _starter()
	engine.add_memory("Houseboat")
	engine.add_memory("big house")
	engine.add_memory("lighthouse")
	var titles := NodeSearch.find(engine.state, " HOUSE ", 10, true).map(func(m: NodeSearch.Match) -> String: return m.title)
	expect_equal(titles, ["house", "Houseboat", "big house", "lighthouse"], "exact, start, word, anywhere")
	var layers := NodeSearch.find(engine.state, "sun", 10).map(func(m: NodeSearch.Match) -> String: return m.layer)
	expect_equal(layers.slice(0, 2), ["memory", "concepts"], "memory before its concept")
	expect_true("objects" in layers, "variants are found")
	expect_equal(NodeSearch.find(engine.state, "zebra", 10).size(), 0, "no match")
	for i in 3:
		engine.activate_memory("mem:petal")
		engine.step()
	expect_equal(NodeSearch.find(engine.state, "", 5)[0].id, "mem:petal", "most used first when empty")
	expect_equal(NodeSearch.find(engine.state, "", 5).size(), 5, "limit")


func test_titles() -> void:
	var engine := _starter()
	expect_equal(NodeSearch.title(engine.state, "object:car_1", "objects"), "car, variant 1", "object")
	expect_equal(NodeSearch.title(engine.state, "shape:circle", "shapes"), "circle", "shape")
	expect_equal(NodeSearch.title(engine.state, "65", "pixels"), "row 2, column 2", "pixel")
	expect_equal(NodeSearch.title(engine.state, "66", "edges"), "vertical, row 2, column 1", "edge")


func test_edge_direction_names() -> void:
	# The names must match what each edge channel responds to.
	var lines := {
		"horizontal": [[0.1, 0.5], [0.9, 0.5]], "vertical": [[0.5, 0.1], [0.5, 0.9]],
		"rising": [[0.1, 0.9], [0.9, 0.1]], "falling": [[0.1, 0.1], [0.9, 0.9]],
	}
	for direction: String in NodeSearch.EDGE_DIRECTIONS:
		var result := _starter().perceive(Drawing.render([{"type": "line", "points": lines[direction]}]))
		var strongest := 0
		for i in result.edges.size():
			if result.edges[i] > result.edges[strongest]:
				strongest = i
		expect_equal(NodeSearch.EDGE_DIRECTIONS[strongest % 4], direction, "channel of a %s line" % direction)


func test_thumbnails() -> void:
	var engine := _starter()
	var memory := engine.find_memory("house")
	var first := memory.thumbnail_png_base64
	var image := Image.new()
	expect_equal(image.load_png_from_buffer(Marshalls.base64_to_raw(first)), OK, "a real PNG")
	expect_equal(image.get_size(), Vector2i(64, 64), "size")
	engine.teach("house", Drawing.render(StarterMind.drawings()["tree"]))
	expect_equal(memory.thumbnail_png_base64, first, "keeps the first picture")
	expect_equal(engine.load_document(engine.state.to_dict()), [] as Array[String], "still a valid save")
	expect_equal(engine.find_memory("house").thumbnail_png_base64, first, "saved")


func test_forgetting_patterns() -> void:
	var engine := _starter()
	var tree := Drawing.render(StarterMind.drawings()["tree"])
	var mistake := engine.teach("house", tree)
	expect_equal(mistake, "object:house_2", "a second variant")
	expect_true(engine.forget_pattern(mistake), "forget the mistake")
	expect_true(not engine.state.recognizers.has(mistake), "variant is gone")
	expect_equal(engine.find_concept("house").inputs.size(), 1, "concept keeps the good variant")
	expect_equal(engine.find_concept("house").examples_seen, 1, "example uncounted")
	expect_equal(engine.perceive(tree).best(), "concept:tree", "tree is a tree again")
	expect_true(engine.forget_pattern("object:sun_1"), "forget an only variant")
	expect_true(engine.find_concept("sun") == null, "its concept goes too")
	expect_true(engine.forget_pattern("concept:cup"), "forget a concept")
	expect_true(not engine.state.recognizers.has("object:cup_1"), "its variant goes too")
	expect_true(engine.find_memory("cup") != null and engine.find_memory("cup").concept_id == "", "memory stays")
	expect_true(not engine.forget_pattern("concept:cup"), "already forgotten")
	expect_equal(Contract.check("mind_save", engine.state.to_dict()), [] as Array[String], "still a valid mind")
	expect_true(engine.teach("cup", Drawing.render(StarterMind.drawings()["cup"])) != "", "can be taught again")
	expect_equal(engine.find_memory("cup").concept_id, "concept:cup", "memory is evoked again")


func test_session() -> void:
	var controller := MindController.new()
	controller.store = MindStore.new(FOLDER)
	var session := MindSession.new(controller)
	expect_true(session.start_new("First", true), "started")
	expect_true(not session.unsaved, "a new mind has nothing to save")
	controller.engine.activate_memory("mem:house")
	controller.step_once()
	expect_true(not session.unsaved, "activity alone does not ask to be saved")
	controller.engine.add_memory("idea")
	expect_true(session.unsaved, "changed")
	expect_equal(session.save_as("My Mind!"), [] as Array[String], "saved")
	expect_equal(session.slot, "my_mind", "file name")
	expect_true(not session.unsaved and controller.engine.state.name == "My Mind!", "clean and renamed")
	expect_true(not session.would_replace("my mind"), "own file is no conflict")
	session.start_new("Second", false)
	expect_true(session.would_replace("My mind"), "other mind's file is a conflict")
	expect_true(not session.start_new("  ", false), "needs a name")
	expect_true(session.open("my_mind").ok() and controller.engine.find_memory("idea") != null, "opened")
	expect_true(not session.open("missing").ok() and session.slot == "my_mind", "failed open keeps the session")
	var names: Array[String] = ["心", "こころ", "a", "A b", "x".repeat(200)]
	var slots := {}
	for mind_name in names:
		expect_true(MindStore.is_valid_slot(MindSession.slot_for(mind_name)), "valid file name for " + mind_name.left(5))
		slots[MindSession.slot_for(mind_name)] = true
	expect_equal(slots.size(), names.size(), "different names, different files")
	expect_true(session.resume().ok() and session.slot == "my_mind", "resumes the last mind")
	DirAccess.remove_absolute(controller.store.path_of("my_mind"))
	expect_true(session.resume() == null and controller.engine.state.name == "Starter mind", "starter mind if that save is gone")
	DirAccess.remove_absolute(FOLDER.path_join(MindStore.LAST))
	DirAccess.remove_absolute(FOLDER)
	controller.free()


func test_drawing_pad() -> void:
	var engine := _starter()
	var pad := DrawingPad.new()
	pad.size = Vector2(256, 256)
	expect_true(engine.perceive(pad.values()).is_blank(), "blank at first")
	pad.set_values(Drawing.render(StarterMind.drawings()["boat"]))
	expect_equal(engine.perceive(pad.values()).best(), "concept:boat", "survives display and back")
	# Dark lines on a light, wide picture with a transparent background.
	var page := Image.create_empty(800, 400, false, Image.FORMAT_RGBA8)
	pad.set_picture(page)
	expect_equal(pad._image.get_size(), Vector2i(256, 128), "keeps proportions")
	expect_equal(pad._ink, Color.BLACK, "draws in black on white")
	pad._line(Vector2(20, 60), Vector2(200, 60))
	expect_true(not engine.perceive(pad.values()).is_blank(), "stroke is visible")
	pad.undo()
	pad.undo()
	expect_equal(engine.perceive(pad.values()).best(), "", "undone")
	for i in 50:
		pad.clear()
	expect_equal(pad._undo.size(), DrawingPad.MAX_UNDO, "undo history is limited")
	pad.free()


func _starter() -> MindEngine:
	var engine := MindEngine.new(Contract.load_spec().document)
	StarterMind.fill(engine)
	return engine

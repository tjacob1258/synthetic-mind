extends "res://tests/test_case.gd"
## Real-time control of the engine.

const MindController := preload("res://app/mind_controller.gd")
const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const StarterMind := preload("res://app/starter_mind.gd")
const MindStore := preload("res://core/persistence/mind_store.gd")
const FOLDER := "user://test_controller"


func test_ticks_follow_elapsed_time() -> void:
	var controller := MindController.new()
	expect_equal(controller.advance(0.03), 0, "too early")
	expect_equal(controller.advance(0.03), 1, "one tick at 20 Hz")
	var count := 0
	for i in 600:
		count += controller.advance(1.0 / 60.0)
	expect_true(absi(count - 200) <= 1, "10 seconds is about 200 ticks, got %d" % count)
	controller.free()


func test_pause_step_and_speed() -> void:
	var controller := MindController.new()
	controller.paused = true
	expect_equal(controller.advance(1.0), 0, "paused")
	controller.step_once()
	expect_equal(controller.engine.state.tick, 1, "single step")
	controller.paused = false
	controller.speed = 2.0
	expect_equal(controller.advance(0.11), 4, "double speed")
	controller.speed = 0.0
	expect_equal(controller.advance(0.2), 0, "zero speed")
	controller.free()


func test_long_stall_is_skipped() -> void:
	var controller := MindController.new()
	expect_equal(controller.advance(60.0), MindController.MAX_TICKS_PER_FRAME, "limited")
	expect_equal(controller.advance(0.0), 0, "backlog dropped")
	controller.free()


func test_save_and_load() -> void:
	var controller := MindController.new()
	controller.store = MindStore.new(FOLDER)
	controller.engine.add_memory("house")
	expect_equal(controller.save_mind("one"), [] as Array[String], "saved")
	controller.engine.new_mind("Other")
	expect_true(controller.load_mind("one").ok(), "loaded")
	expect_true(controller.engine.find_memory("house") != null, "memory is back")
	expect_true(not controller.load_mind("nope").ok(), "missing")
	expect_true(controller.engine.find_memory("house") != null, "mind kept after failed load")
	DirAccess.remove_absolute(controller.store.path_of("one"))
	DirAccess.remove_absolute(FOLDER)
	controller.free()


func test_picture_in_the_background() -> void:
	var controller := MindController.new()
	controller.paused = true
	StarterMind.fill(controller.engine)
	var picture := Drawing.render(StarterMind.drawings()["boat"])
	var direct := MindEngine.new(Contract.load_spec().document)
	StarterMind.fill(direct)
	direct.perceive(picture)
	expect_true(not controller.show_picture(PackedFloat32Array([1.0])), "wrong size")
	expect_true(controller.show_picture(picture), "accepted")
	expect_true(not controller.show_picture(picture), "busy")
	var deadline := Time.get_ticks_msec() + 5000
	while controller.engine.perception == null and Time.get_ticks_msec() < deadline:
		OS.delay_msec(2)
		controller._process(0.0)
	expect_true(controller.engine.perception != null, "finished")
	if controller.engine.perception != null:
		expect_equal(controller.engine.perception.concepts, direct.perception.concepts, "same result as perceive()")
	expect_true(controller.show_picture(picture), "ready for another")
	controller._exit_tree()
	controller.free()


func test_teaching_in_the_background() -> void:
	var controller := MindController.new()
	controller.paused = true
	var results: Array[String] = []
	controller.picture_taught.connect(func(_label: String, id: String) -> void: results.append(id))
	var picture := Drawing.render(StarterMind.drawings()["cup"])
	expect_true(controller.teach_picture(" Cup ", picture), "accepted")
	_finish(controller)
	expect_equal(results, ["object:cup_1"] as Array[String], "learned")
	expect_equal(controller.engine.perception.best(), "concept:cup", "shown right after")
	controller.teach_picture("nothing", Drawing.render([]))
	_finish(controller)
	expect_equal(results[-1], "", "a blank picture teaches nothing")
	# Replacing the mind drops a picture that is still being processed.
	controller.teach_picture("cup", picture)
	controller.engine.new_mind("Other")
	_finish(controller)
	expect_true(controller.engine.state.recognizers.is_empty(), "new mind is untouched")
	controller.free()


func _finish(controller: MindController) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while controller.is_busy() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(2)
		controller._process(0.0)

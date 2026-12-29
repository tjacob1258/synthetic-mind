extends SceneTree
## Measures frame times in a real window with 500 memories, 2,000 links and
## constant activity: the Phase 6 goal. Takes about 15 seconds.
##
##     Godot --path godot --script res://tests/view_benchmark.gd
##
## Add "-- FILE.png" to save a screenshot too.

const MEMORIES := 500
const LINKS := 2000
const SECONDS := 10.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Node3D = load("res://app/main.tscn").instantiate()
	main.save_folder = "user://view_benchmark"  # Never the user's own minds.
	root.add_child(main)
	var engine: RefCounted = main.controller.engine
	var random := RandomNumberGenerator.new()
	random.seed = 1
	while engine.state.memories.size() < MEMORIES:
		engine.add_memory("memory %d" % engine.state.memories.size())
	var ids: Array = engine.state.memories.keys()
	while engine.state.association_count() < LINKS:
		# Mostly local links, so that clusters form.
		var a := random.randi() % MEMORIES
		var b := (a + random.randi_range(1, 12)) % MEMORIES if random.randf() < 0.9 else random.randi() % MEMORIES
		engine.connect_memories(ids[a], ids[b], random.randf_range(0.2, 0.9))
	await create_timer(1.0).timeout

	var times: Array[float] = []
	var elapsed := 0.0
	var next_activation := 0.0
	var next_picture := 0.0
	var previous := Time.get_ticks_usec()
	while elapsed < SECONDS:
		await process_frame
		var now := Time.get_ticks_usec()
		var frame := (now - previous) / 1000.0
		previous = now
		times.append(frame)
		elapsed += frame / 1000.0
		main.camera.turn(Vector2(0.6, 0))
		if elapsed > next_activation:
			next_activation += 0.25
			for i in 5:
				engine.activate_memory(ids[random.randi() % MEMORIES])
		if elapsed > next_picture:
			next_picture += 1.0
			main.interface.picture.show_starter_number(int(elapsed) % 8)
	var in_order := times.duplicate()
	in_order.sort()
	var slow := times.filter(func(time: float) -> bool: return time > 1000.0 / 60.0).size()
	print("%d memories, %d links, layout %s, window %s" % [engine.state.memories.size(), engine.state.association_count(),
			"settled" if main.view.memory_layout.is_settled() else "still moving", str(root.size)])
	print("average %.0f fps, median %.1f ms, slowest 1%% %.1f ms, worst %.1f ms" % [1000.0 * times.size() / (elapsed * 1000.0),
			in_order[in_order.size() / 2], in_order[int(in_order.size() * 0.99)], in_order[-1]])
	print("frames slower than 60 fps: %d of %d (%.2f%%)" % [slow, times.size(), 100.0 * slow / times.size()])
	if not OS.get_cmdline_user_args().is_empty():
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()

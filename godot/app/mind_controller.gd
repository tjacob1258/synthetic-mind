extends Node
## Runs a MindEngine in real time and connects it to storage.
##
## The engine only counts ticks. This node decides when they happen, so
## pausing, stepping and changing speed never alter what is simulated.

const Contract := preload("res://core/contract/contract.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const PerceptionResult := preload("res://core/model/perception_result.gd")
const Pipeline := preload("res://core/perception/pipeline.gd")
const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const MindStore := preload("res://core/persistence/mind_store.gd")
## After a long stall, skip the backlog instead of freezing to catch up.
const MAX_TICKS_PER_FRAME := 8
const MAX_SPEED := 10.0

## A picture from teach_picture() was handled. object_id is "" if rejected.
signal picture_taught(label: String, object_id: String)

var engine: MindEngine
var store := MindStore.new()
var paused := false
## 1 is real time.
var speed := 1.0:
	set(value): speed = clampf(value, 0.0, MAX_SPEED)

var _elapsed := 0.0
var _task := -1
var _senses: PerceptionResult
var _when_sensed := Callable()
## How long the latest tick took to compute.
var last_tick_ms := 0.0


func _init() -> void:
	var spec := Contract.load_spec()
	if spec.ok():
		engine = MindEngine.new(spec.document)
	else:
		push_error("Invalid mind_spec.json: " + ", ".join(spec.errors))
		return
	# A picture meant for the previous mind must not reach the next one.
	engine.state_replaced.connect(func() -> void: _when_sensed = Callable())


## Shows the mind 64 x 64 brightness values without interrupting the display.
## The engine emits perceived a few frames later. Returns false if it is still
## busy with the previous picture or the data has the wrong size.
func show_picture(values: PackedFloat32Array) -> bool:
	return _sense(values, func() -> void: engine.perceive_senses(_senses))


## Teaches a picture in the background, then shows it, so the result is visible.
## Returns false like show_picture(); otherwise picture_taught follows.
func teach_picture(label: String, values: PackedFloat32Array) -> bool:
	return _sense(values, func() -> void:
		var learned := engine.teach_senses(label, _senses)
		if learned != "":
			engine.perceive_senses(_senses)
		picture_taught.emit(label.strip_edges(), learned))


func is_busy() -> bool:
	return _task >= 0


func _sense(values: PackedFloat32Array, then: Callable) -> bool:
	if _task >= 0 or values.size() != PixelLayer.SIZE * PixelLayer.SIZE:
		return false
	_when_sensed = then
	_task = WorkerThreadPool.add_task(func() -> void: _senses = Pipeline.sense(values))
	return true


func _finish_picture() -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _when_sensed.is_valid():
			_when_sensed.call()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _process(delta: float) -> void:
	_finish_picture()
	advance(delta)


## Runs the ticks due after delta seconds. Returns how many ran.
func advance(delta: float) -> int:
	if paused or engine == null:
		return 0
	_elapsed += delta * speed
	var count := 0
	while _elapsed >= engine.tick_interval():
		if count == MAX_TICKS_PER_FRAME:
			_elapsed = 0.0
			break
		_elapsed -= engine.tick_interval()
		step_once()
		count += 1
	return count


## Runs exactly one tick, even while paused.
func step_once() -> void:
	var start := Time.get_ticks_usec()
	engine.step()
	last_tick_ms = (Time.get_ticks_usec() - start) / 1000.0


## Returns errors, empty on success.
func save_mind(slot: String) -> Array[String]:
	return store.save(engine.state, slot)


## Check ok() on the result, and from_backup to tell the user about a recovery.
func load_mind(slot: String) -> MindStore.LoadOutcome:
	var outcome := store.load_mind(slot)
	if outcome.ok():
		engine.load_document(outcome.document)
		_elapsed = 0.0
	return outcome

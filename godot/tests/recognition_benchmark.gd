extends RefCounted
## Measures recognition on pictures the mind was not taught.
##
## The mind learns each starter concept from one clean, centered drawing. Every
## tested picture is a new random variant. Used by test_recognition.gd and
## evaluate_recognition.gd.

const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const MindEngine := preload("res://core/mind_engine.gd")
const MindState := preload("res://core/model/mind_state.gd")
const Pipeline := preload("res://core/perception/pipeline.gd")
const STARTERS := "res://data/starter_drawings.json"
const UNFAMILIAR := "res://tests/data/unfamiliar_drawings.json"

## Ranges for each condition. "all" combines shift, scale and noise, which is
## the Phase 4 goal. The others show where the limits are.
const CONDITIONS := {
	"shift": {"shift": 0.12},
	"scale": {"scale": [0.7, 1.15]},
	"noise": {"noise": 0.12},
	"all": {"shift": 0.08, "scale": [0.7, 1.1], "noise": 0.12},
	"heavy noise": {"noise": 0.25},
	"line width": {"stroke": [1.4, 3.6]},
	"rotation": {"rotation": 12.0},
	"redrawn": {"wobble": 0.03, "shift": 0.05, "scale": [0.8, 1.1]},
}


class Score:
	var total := 0
	var correct := 0
	## "drawing -> answer" and how often it happened.
	var mistakes := {}

	func accuracy() -> float:
		return float(correct) / total


## Shares of partly hidden pictures recognized correctly, by what the mind was
## thinking of beforehand.
class HiddenScore:
	## Nothing.
	var none := 0.0
	## Something linked to the hidden object.
	var right := 0.0
	## Something linked to a different object.
	var wrong := 0.0
	## Mistaken for the expected object: hidden drawings, wrong context.
	var misled := 0.0
	## Mistaken for the expected object: unfamiliar drawings.
	var misled_unfamiliar := 0.0


static func load_drawings(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


static func taught_mind(examples: int = 1) -> MindEngine:
	var engine := MindEngine.new(Contract.load_spec().document, "Benchmark")
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var drawings := load_drawings(STARTERS)
	for label: String in drawings:
		engine.teach(label, Drawing.render(drawings[label]))
		for i in examples - 1:
			engine.teach(label, picture(drawings[label], CONDITIONS["redrawn"], random))
	return engine


## Draws a random variant within the condition's ranges.
static func picture(drawing: Array, condition: Dictionary, random: RandomNumberGenerator) -> PackedFloat32Array:
	var placement := Drawing.Placement.new()
	var shift: float = condition.get("shift", 0.0)
	placement.offset = Vector2(random.randf_range(-shift, shift), random.randf_range(-shift, shift))
	var scale: Array = condition.get("scale", [1.0, 1.0])
	placement.scale = random.randf_range(scale[0], scale[1])
	var stroke: Array = condition.get("stroke", [2.2, 2.2])
	placement.stroke = random.randf_range(stroke[0], stroke[1])
	var rotation := deg_to_rad(condition.get("rotation", 0.0))
	placement.rotation = random.randf_range(-rotation, rotation)
	placement.wobble = condition.get("wobble", 0.0)
	placement.random = random
	var pixels := Drawing.render(drawing, placement)
	var noise: float = condition.get("noise", 0.0)
	if noise > 0.0:
		for i in pixels.size():
			pixels[i] += random.randfn(0.0, noise)
	return pixels


## Shows count variants of every drawing to each mind; all see the same
## pictures. The right answer is the drawing's own name, or no answer at all if
## expect_unknown is true. Returns one score per mind.
static func run(minds: Array[MindState], drawings: Dictionary, condition: Dictionary, count: int, seed_value: int, expect_unknown: bool = false) -> Array[Score]:
	var names := drawings.keys()
	var pictures := names.size() * count
	var answers: Array[String] = []
	answers.resize(pictures * minds.size())
	# Recognition only reads the mind, so pictures can be tested in parallel.
	var work := func(index: int) -> void:
		var random := RandomNumberGenerator.new()
		random.seed = hash([seed_value, index])
		var senses := Pipeline.sense(picture(drawings[names[index / count]], condition, random))
		for mind in minds.size():
			answers[mind * pictures + index] = Pipeline.recognize(senses, minds[mind]).best()
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, pictures, -1, true))
	var scores: Array[Score] = []
	for mind in minds.size():
		var score := Score.new()
		score.total = pictures
		for index in pictures:
			var name: String = names[index / count]
			var answer := answers[mind * pictures + index].trim_prefix("concept:")
			if answer == ("" if expect_unknown else name):
				score.correct += 1
			else:
				var mistake := "%s -> %s" % [name, answer if answer != "" else "(unrecognized)"]
				score.mistakes[mistake] = score.mistakes.get(mistake, 0) + 1
		scores.append(score)
	return scores


## Hides part of each drawing and tests it with and without a context. The
## context is a memory linked to one concept, activated just before looking.
## Hides whole strokes if remove_strokes is true, otherwise covers one side.
static func run_hidden(count: int, seed_value: int, remove_strokes: bool) -> HiddenScore:
	var drawings := load_drawings(STARTERS)
	var unfamiliar := load_drawings(UNFAMILIAR)
	var names := drawings.keys()
	var strange := unfamiliar.keys()
	var plain := taught_mind().state
	var expecting: Array[MindState] = []
	for name: String in names:
		var engine := taught_mind()
		engine.add_memory("context")
		engine.connect_memories("mem:context", engine.find_memory(name).id, 0.8)
		engine.activate_memory("mem:context")
		for i in 3:
			engine.step()
		expecting.append(engine.state)

	var pictures := names.size() * count
	var tallies: Array[PackedInt32Array] = []
	tallies.resize(pictures)
	var work := func(index: int) -> void:
		var random := RandomNumberGenerator.new()
		random.seed = hash([seed_value, index])
		var subject := index / count
		var other := (subject + 1 + random.randi() % (names.size() - 1)) % names.size()
		var drawing: Array = drawings[names[subject]]
		var pixels: PackedFloat32Array
		if remove_strokes:
			pixels = picture(without_strokes(drawing, random), CONDITIONS["scale"], random)
		else:
			pixels = cover_side(picture(drawing, CONDITIONS["scale"], random), random)
		var senses := Pipeline.sense(pixels)
		var odd := Pipeline.sense(picture(unfamiliar[strange[index % strange.size()]], CONDITIONS["all"], random))
		var answer: String = "concept:" + names[subject]
		var mistaken: String = "concept:" + names[other]
		var with_wrong := Pipeline.recognize(senses, expecting[other])
		tallies[index] = PackedInt32Array([
			int(Pipeline.recognize(senses, plain).best() == answer),
			int(Pipeline.recognize(senses, expecting[subject]).best() == answer),
			int(with_wrong.best() == answer),
			int(mistaken in with_wrong.recognized),
			int(mistaken in Pipeline.recognize(odd, expecting[other]).recognized)])
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, pictures, -1, true))
	var score := HiddenScore.new()
	for tally in tallies:
		score.none += float(tally[0]) / pictures
		score.right += float(tally[1]) / pictures
		score.wrong += float(tally[2]) / pictures
		score.misled += float(tally[3]) / pictures
		score.misled_unfamiliar += float(tally[4]) / pictures
	return score


## Leaves out a random third of the strokes, and at least one.
static func without_strokes(drawing: Array, random: RandomNumberGenerator) -> Array:
	var remaining := drawing.duplicate()
	for i in maxi(1, roundi(drawing.size() / 3.0)):
		remaining.remove_at(random.randi() % remaining.size())
	return remaining


## Erases 20 to 40% of a drawing from a random side.
static func cover_side(pixels: PackedFloat32Array, random: RandomNumberGenerator) -> PackedFloat32Array:
	var low := Vector2i(Drawing.SIZE, Drawing.SIZE)
	var high := Vector2i.ZERO
	for i in pixels.size():
		if pixels[i] > 0.5:
			var point := Vector2i(i % Drawing.SIZE, i / Drawing.SIZE)
			low = low.min(point)
			high = high.max(point + Vector2i.ONE)
	var hidden := Rect2i(low, high - low)
	var share := random.randf_range(0.2, 0.4)
	var side := random.randi() % 4
	if side < 2:
		hidden.size.x = roundi(hidden.size.x * share)
	else:
		hidden.size.y = roundi(hidden.size.y * share)
	if side % 2 == 1:
		hidden.position = high - hidden.size
	for y in range(hidden.position.y, hidden.end.y):
		for x in range(hidden.position.x, hidden.end.x):
			pixels[y * Drawing.SIZE + x] = 0.0
	return pixels

extends "res://tests/test_case.gd"
## Layers 0 to 2: pixels, edges and shapes.

const Contract := preload("res://core/contract/contract.gd")
const Drawing := preload("res://core/perception/drawing.gd")
const EdgeLayer := preload("res://core/perception/edge_layer.gd")
const Pipeline := preload("res://core/perception/pipeline.gd")
const PixelLayer := preload("res://core/perception/pixel_layer.gd")
const TRIANGLE := {"type": "line", "points": [[0.2, 0.8], [0.5, 0.2], [0.8, 0.8], [0.2, 0.8]]}
const SQUARE := {"type": "line", "points": [[0.25, 0.25], [0.75, 0.25], [0.75, 0.75], [0.25, 0.75], [0.25, 0.25]]}


func test_layer_sizes_match_the_spec() -> void:
	var layers: Array = Contract.load_spec().document["layers"]
	expect_equal(int(layers[0]["grid"]["columns"]), PixelLayer.SIZE, "pixels")
	expect_equal(int(layers[1]["grid"]["columns"]), EdgeLayer.CELLS, "edge cells")
	expect_equal(int(layers[1]["grid"]["channels"]), EdgeLayer.CHANNELS, "edge channels")


func test_each_kind_of_shape() -> void:
	var known: Array = Contract.load_spec().document["shape_vocabulary"]
	var samples := {
		"line": {"type": "line", "points": [[0.2, 0.3], [0.8, 0.6]]},
		"arc": {"type": "arc", "center": [0.5, 0.5], "radius": 0.3, "from": 20, "to": 160},
		"circle": {"type": "ellipse", "center": [0.5, 0.5], "radius": [0.3, 0.3]},
		"ellipse": {"type": "ellipse", "center": [0.5, 0.5], "radius": [0.4, 0.2]},
		"triangle": TRIANGLE,
		"rectangle": SQUARE,
		"polygon": {"type": "line", "points": [[0.2, 0.2], [0.8, 0.2], [0.8, 0.45], [0.45, 0.45], [0.45, 0.8], [0.2, 0.8], [0.2, 0.2]]},
	}
	expect_equal(samples.size(), known.size(), "every kind is tested")
	for kind: String in samples:
		expect_true(kind in known, kind + " is in the spec")
		var shapes := Pipeline.sense(Drawing.render([samples[kind]])).shapes
		expect_equal(shapes.size(), 1, kind + " is one shape")
		if not shapes.is_empty():
			expect_equal(shapes[0].kind(), kind, "kind")
			expect_true(shapes[0].strength() > 0.8, "%s is clear: %.2f" % [kind, shapes[0].strength()])
			for name in shapes[0].activations:
				expect_true(name in known, name + " is in the spec")


func test_edge_directions() -> void:
	var ends := {0: [[0.2, 0.5], [0.8, 0.5]], 1: [[0.2, 0.8], [0.8, 0.2]], 2: [[0.5, 0.2], [0.5, 0.8]], 3: [[0.2, 0.2], [0.8, 0.8]]}
	for channel: int in ends:
		var edges := Pipeline.sense(Drawing.render([{"type": "line", "points": ends[channel]}])).edges
		var totals := [0.0, 0.0, 0.0, 0.0]
		for i in edges.size():
			totals[i % 4] += edges[i]
		expect_equal(totals.find(totals.max()), channel, "channel %d" % channel)


func test_shared_side_gives_two_shapes() -> void:
	var house: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/starter_drawings.json"))["house"]
	var kinds := Pipeline.sense(Drawing.render(house)).shapes.map(func(s: Object) -> String: return s.kind())
	expect_equal(kinds, ["rectangle", "triangle"], "roof and wall")


func test_dark_on_light_equals_light_on_dark() -> void:
	var light := Drawing.render([TRIANGLE])
	var dark := light.duplicate()
	for i in dark.size():
		dark[i] = 0.9 - 0.7 * light[i]
	var a := Pipeline.sense(light).shapes[0]
	var b := Pipeline.sense(dark).shapes[0]
	expect_equal(b.kind(), a.kind(), "kind")
	expect_true(absf(a.size - b.size) < 0.01, "size")


func test_large_image_files() -> void:
	# A wide picture with thin black lines on transparent paper.
	var image := Image.create_empty(900, 600, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(300, 150, 300, 6), Color.BLACK)
	image.fill_rect(Rect2i(300, 444, 300, 6), Color.BLACK)
	image.fill_rect(Rect2i(300, 150, 6, 300), Color.BLACK)
	image.fill_rect(Rect2i(594, 150, 6, 300), Color.BLACK)
	var shapes := Pipeline.sense(PixelLayer.from_image(image)).shapes
	expect_equal(shapes.size(), 1, "one shape")
	expect_equal(shapes[0].kind(), "rectangle", "kind")
	expect_true(Vector2(shapes[0].x - 0.5, shapes[0].y - 0.5).length() < 0.03, "centered")
	expect_true(absf(shapes[0].size - 0.33) < 0.05, "a third of the width: %.2f" % shapes[0].size)


func test_blank_and_noisy_pictures_have_no_shapes() -> void:
	var values := PackedFloat32Array()
	values.resize(64 * 64)
	for level: float in [0.0, 0.5, 1.0]:
		values.fill(level)
		expect_true(Pipeline.sense(values).is_blank(), "blank at %.1f" % level)
	var random := RandomNumberGenerator.new()
	random.seed = 3
	for trial in 10:
		for i in values.size():
			values[i] = 0.5 + random.randfn(0.0, 0.15)
		expect_true(Pipeline.sense(values).is_blank(), "noise %d" % trial)
	expect_true(PixelLayer.from_image(null).size() == 64 * 64, "no image")
	expect_true(PixelLayer.from_image(Image.create_empty(1, 1, false, Image.FORMAT_L8)).size() == 64 * 64, "tiny image")

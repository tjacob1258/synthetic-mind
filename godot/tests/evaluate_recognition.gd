extends SceneTree
## Prints recognition accuracy for every condition. Takes about 20 seconds.
## Add "-- SEED" to test a different set of random variants.
##
##     Godot --headless --path godot --script res://tests/evaluate_recognition.gd

const Benchmark := preload("res://tests/recognition_benchmark.gd")
const MindState := preload("res://core/model/mind_state.gd")
const VARIANTS := 40


func _initialize() -> void:
	var drawings := Benchmark.load_drawings(Benchmark.STARTERS)
	var unfamiliar := Benchmark.load_drawings(Benchmark.UNFAMILIAR)
	var arguments := OS.get_cmdline_user_args()
	var first_seed := int(arguments[0]) if not arguments.is_empty() else 1000
	print("Seed %d" % first_seed)
	var minds: Array[MindState] = [Benchmark.taught_mind(1).state, Benchmark.taught_mind(5).state]
	print("%-20s %8s %11s" % ["Correct answers", "1 example", "5 examples"])
	for name: String in Benchmark.CONDITIONS:
		_report(name, Benchmark.run(minds, drawings, Benchmark.CONDITIONS[name], VARIANTS, first_seed))
	_report("unfamiliar rejected", Benchmark.run(minds, unfamiliar, Benchmark.CONDITIONS["all"], VARIANTS, first_seed + 1, true))
	print("\nPartly hidden, 1 example       side covered  parts missing")
	var covered := Benchmark.run_hidden(VARIANTS, first_seed + 2, false)
	var missing := Benchmark.run_hidden(VARIANTS, first_seed + 3, true)
	for row: Array in [["recognized without context", "none"], ["  with the right expectation", "right"],
			["  with a wrong expectation", "wrong"], ["misled by a wrong expectation", "misled"],
			["  on unfamiliar drawings", "misled_unfamiliar"]]:
		print("%-30s %11.1f%% %13.1f%%" % [row[0], 100 * covered.get(row[1]), 100 * missing.get(row[1])])
	quit()


func _report(name: String, scores: Array[Benchmark.Score]) -> void:
	var mistakes := scores[0].mistakes.keys()
	mistakes.sort_custom(func(a: String, b: String) -> bool: return scores[0].mistakes[a] > scores[0].mistakes[b])
	var worst := mistakes.slice(0, 4).map(func(m: String) -> String: return "%s x%d" % [m, scores[0].mistakes[m]])
	print("%-20s %8.1f%% %10.1f%%  (%d pictures)  %s" % [name, 100.0 * scores[0].accuracy(),
			100.0 * scores[1].accuracy(), scores[0].total, ", ".join(worst)])

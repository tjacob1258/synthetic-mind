extends SceneTree
## Headless test runner. Runs every test_*.gd file in res://tests.
##
##     Godot --headless --path godot --script res://tests/run_tests.gd
##
## A GDScript runtime error stops a test without failing the process, so
## tools/test.py also treats any "SCRIPT ERROR" in the output as a failure.

const TEST_DIR := "res://tests"
const TestCase := preload("res://tests/test_case.gd")


func _initialize() -> void:
	print("HOST Godot " + Engine.get_version_info()["string"])
	var test_count := 0
	var failure_count := 0
	for file_name in DirAccess.get_files_at(TEST_DIR):
		if not file_name.begins_with("test_") or not file_name.ends_with(".gd") or file_name == "test_case.gd":
			continue
		var script: GDScript = load(TEST_DIR.path_join(file_name))
		if script == null or not script.can_instantiate():
			print("FAIL %s: does not compile" % file_name)
			failure_count += 1
			continue
		for method: Dictionary in script.get_script_method_list():
			var method_name: String = method["name"]
			if not method_name.begins_with("test_"):
				continue
			var test: TestCase = script.new()
			test.call(method_name)
			if test.checks == 0:
				test.failures.append("made no checks")
			test_count += 1
			failure_count += test.failures.size()
			print("%s %s.%s (%d checks)" % ["ok  " if test.failures.is_empty() else "FAIL", file_name.get_basename(), method_name, test.checks])
			for failure in test.failures:
				print("     " + failure)
	var passed := test_count > 0 and failure_count == 0
	print("TESTS_PASSED" if passed else "TESTS_FAILED")
	quit(0 if passed else 1)

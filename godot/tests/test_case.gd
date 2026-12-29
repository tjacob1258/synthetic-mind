extends RefCounted
## Base class for test scripts. Methods named test_* are run by run_tests.gd.

var checks := 0
var failures: Array[String] = []


func expect_equal(actual: Variant, expected: Variant, message: String) -> void:
	checks += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s: expected %s, got %s" % [message, expected, actual])


func expect_true(condition: bool, message: String) -> void:
	expect_equal(condition, true, message)

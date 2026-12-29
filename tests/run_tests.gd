extends SceneTree
## Headless-раннер: находит tests/test_*.gd и вызывает все методы test_*.
## Запуск: godot --headless --path . -s tests/run_tests.gd

const TESTS_DIR := "res://tests"


func _initialize() -> void:
	var passed: int = 0
	var failed: int = 0
	for suite_script in _discover_suites():
		var suite: Variant = suite_script.new()
		var method_names: PackedStringArray = PackedStringArray()
		for info in suite.get_method_list():
			var method_name: String = str(info["name"])
			if method_name.begins_with("test_"):
				method_names.append(method_name)
		method_names.sort()
		for method_name in method_names:
			suite.call("reset")
			suite.call(method_name)
			var failures: PackedStringArray = suite.get("failures")
			if failures.is_empty():
				passed += 1
				print("  OK   %s :: %s" % [suite_script.resource_path.get_file(), method_name])
			else:
				failed += 1
				printerr("  FAIL %s :: %s" % [suite_script.resource_path.get_file(), method_name])
				for failure in failures:
					printerr("       - %s" % failure)
	print("Тесты: %d пройдено, %d провалено" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _discover_suites() -> Array[Script]:
	var suites: Array[Script] = []
	var dir: DirAccess = DirAccess.open(TESTS_DIR)
	if dir == null:
		printerr("Не удалось открыть %s" % TESTS_DIR)
		return suites
	var files: PackedStringArray = PackedStringArray()
	for file_name in dir.get_files():
		if file_name.begins_with("test_") and file_name.ends_with(".gd") and file_name != "test_case.gd":
			files.append(file_name)
	files.sort()
	for file_name in files:
		var script: Script = load("%s/%s" % [TESTS_DIR, file_name]) as Script
		if script != null:
			suites.append(script)
	return suites

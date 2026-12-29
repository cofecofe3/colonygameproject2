extends RefCounted
## Мини-база для тестов без внешних зависимостей.

var failures: PackedStringArray = PackedStringArray()


func reset() -> void:
	failures.clear()


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual != expected:
		failures.append("%s: ожидалось [%s], получено [%s]" % [label, str(expected), str(actual)])

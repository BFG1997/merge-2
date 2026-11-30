extends SceneTree
## Точка входа автотестов:
##   godot --headless --path . --script res://tests/run_tests.gd
## Код возврата: 0 — успех, 1 — есть ошибки.

const TestRunnerClass = preload("res://tests/test_stage2.gd")


func _initialize() -> void:
        var runner: RefCounted = TestRunnerClass.new()
        var ok: bool = runner.run_all(self)
        quit(0 if ok else 1)

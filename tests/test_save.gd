extends "res://tests/test_work15.gd"

const SAVE_SEEDS := [991916657201244385, 1030399739547531045, 9007199254740991, 9007199254740992, 9007199254740993]


func _run_work15() -> void:
        await super()
        _test_save01()
        _test_save02()


func _test_save01() -> void:
        for value in SAVE_SEEDS:
                var svc := _work11_service()
                svc.repeat_seed = value
                svc.active_window()
                var data: Dictionary = JSON.parse_string(JSON.stringify(svc.to_dict()))
                var restored := _work11_service("other")
                restored.apply_dict(data)
                check(data.repeat.seed == str(value) if data.repeat.seed is String else false,
                        "SAVE-01 decimal %s" % value)
                check(restored.repeat_seed == value, "SAVE-01 roundtrip %s" % value)
                check(restored.next_story_number() == 31 and data.repeat.active.size() == 3
                        and restored.repeat_orders == data.repeat.active, "SAVE-01 active %s" % value)
        var legacy := _work11_service().to_dict()
        for value in [991916657201244416, 1030399739547531008]:
                legacy.repeat.seed = value
                var restored := _work11_service()
                restored.apply_dict(JSON.parse_string(JSON.stringify(legacy)))
                check(restored.repeat_seed == value, "SAVE-01 legacy %s" % value)
        for invalid in ["", "01", "-1", "+1", "0", "2e5", "1.1", "9223372036854775808", 1.5, -1, null]:
                var restored := _work11_service()
                var derived := restored.repeat_seed
                legacy.repeat.seed = invalid
                restored.apply_dict(legacy)
                check(restored.repeat_seed == derived, "SAVE-01 invalid %s" % str(invalid))
        var gs := _make_state()
        gs.orders.repeat_seed = SAVE_SEEDS[0]
        var snapshot: Dictionary = gs.build_cloud_snapshot()
        var received: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
        check(CloudSaveCompare.snapshots_equal(snapshot, received), "SAVE-01 cloud roundtrip")
        received.orders.repeat.seed = float(SAVE_SEEDS[0])
        check(not CloudSaveCompare.snapshots_equal(snapshot, received), "SAVE-01 cloud type mismatch")
        _drop_state(gs)


func _test_save02() -> void:
        var gs := _make_state()
        for action in ["first", "second", "auto"]:
                var count: int = gs.stats.total_saves
                var revision: int = gs.revision
                var previous: String = gs.last_write_id
                if action == "auto":
                        gs.request_autosave()
                        gs._process(gs.AUTOSAVE_DELAY + 0.01)
                else:
                        gs.save_now()
                var disk: Dictionary = gs.save_service.read_main()
                check(gs.stats.total_saves == count + 1, "SAVE-02 memory " + action)
                check(int(disk.statistics.total_saves) == count + 1, "SAVE-02 disk " + action)
                check(gs.revision == revision + 1 and int(disk.meta.revision) == gs.revision
                        and gs.last_write_id != previous and disk.meta.last_write_id == gs.last_write_id,
                        "SAVE-02 metadata " + action)
        var dir: String = gs.test_save_dir
        var expected: int = gs.stats.total_saves
        _drop_state(gs)
        gs = _make_state(dir)
        check(gs.stats.total_saves == expected, "SAVE-02 reload")
        _drop_state(gs)

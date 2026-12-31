extends SceneTree

const SAVE_STATE_SCRIPT := preload("res://autoload/save_state.gd")
const SHOP_SERVICE_SCRIPT := preload("res://scripts/secret_shop_service.gd")
const TEST_SLOT := 99

var _failures: Array[String] = []

func _initialize() -> void:
	var save_state: Node = SAVE_STATE_SCRIPT.new()
	root.add_child(save_state)
	_test_v2_to_v3(save_state)
	_test_bak_recovery(save_state)
	save_state.queue_free()
	quit(0 if _failures.is_empty() else 1)

func _test_v2_to_v3(save_state: Node) -> void:
	var path: String = save_state.slot_path(TEST_SLOT)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"schema_version": 2, "gold": 900, "secret_shop_stock": {"s1": {"i1": 1, "bad": -2}}}))
	f.close()
	if not save_state.load_slot(TEST_SLOT) or save_state.schema_version != 3:
		_failures.append("v2->v3 migration failed")

func _test_bak_recovery(save_state: Node) -> void:
	var path: String = save_state.slot_path(TEST_SLOT)
	var bad := FileAccess.open(path, FileAccess.WRITE)
	bad.store_string("{invalid")
	bad.close()
	var bak := FileAccess.open(path + ".bak", FileAccess.WRITE)
	bak.store_string(JSON.stringify({"schema_version": 2, "gold": 2500}))
	bak.close()
	if not save_state.load_slot(TEST_SLOT) or save_state.gold != 2500:
		_failures.append(".bak recovery failed")

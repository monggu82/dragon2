extends SceneTree

const SAVE_STATE_SCRIPT := preload("res://autoload/save_state.gd")
const TEST_SLOT := 99

var _failures: Array[String] = []

func _initialize() -> void:
	var save_state: Node = SAVE_STATE_SCRIPT.new()
	root.add_child(save_state)
	_test_v2_to_v3(save_state)
	_test_bak_recovery(save_state)
	_test_unit_and_zero_stock_persistence(save_state)
	_cleanup_test_slot(save_state)
	save_state.queue_free()
	if not _failures.is_empty():
		for msg in _failures:
			push_error("TEST FAIL: " + msg)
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

func _test_unit_and_zero_stock_persistence(save_state: Node) -> void:
	save_state.schema_version = 3
	save_state.gold = 500
	save_state.secret_shop_stock = {"shop_ch01_hidden": {"crest_knight": 0}}
	save_state.units = {
		"unit_vanguard_01": {
			"class_id": "knight",
			"tier": 1,
			"level": 6,
			"hp": 37,
			"max_hp": 42,
			"inventory": ["iron_sword", "herb_elixir"],
		}
	}
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	if not save_state.save_slot(TEST_SLOT, true):
		_failures.append("save_slot(99) failed")
		return

	var reloaded: Node = SAVE_STATE_SCRIPT.new()
	root.add_child(reloaded)
	if not reloaded.load_slot(TEST_SLOT):
		_failures.append("load_slot(99) failed")
		reloaded.queue_free()
		return

	var stock_val: Variant = reloaded.secret_shop_stock.get("shop_ch01_hidden", {}).get("crest_knight", null)
	if typeof(stock_val) != TYPE_INT or int(stock_val) != 0:
		_failures.append("zero stock not preserved as int: %s" % str(stock_val))

	var unit_dict: Dictionary = reloaded.units.get("unit_vanguard_01", {})
	if str(unit_dict.get("class_id", "")) != "knight" or int(unit_dict.get("hp", -1)) != 37:
		_failures.append("unit state not preserved across reload")
	reloaded.queue_free()

func _cleanup_test_slot(save_state: Node) -> void:
	var path: String = save_state.slot_path(TEST_SLOT)
	for p in [path, path + ".bak"]:
		var abs_path := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)

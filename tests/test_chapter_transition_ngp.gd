extends SceneTree

const SAVE_STATE_SCRIPT := preload("res://autoload/save_state.gd")
const CONTROLLER_SCRIPT := preload("res://autoload/chapter_transition_controller.gd")
const TEST_SLOT := 98

var _failures: Array[String] = []

func _initialize() -> void:
	var save_state: Node = SAVE_STATE_SCRIPT.new()
	root.add_child(save_state)
	save_state.chapter = 1
	save_state.turn_number = 3
	save_state.gold = 1200
	var relics: Array[String] = ["relic_dragon_crest"]
	save_state.collected_relics = relics
	save_state.active_flags = relics.duplicate()
	save_state.secret_shop_stock = {"shop_ch01_hidden": {"crest_knight": 0}}
	save_state.is_dirty = true

	var controller: Node = CONTROLLER_SCRIPT.new()
	root.add_child(controller)
	controller.auto_save_on_victory = false
	controller.save_slot_on_victory = TEST_SLOT
	controller.chapter_scene_template = "res://scenes/chapter_%02d.tscn"
	controller.ending_scene_path = "res://scenes/ending_scene.tscn"
	controller.defeat_scene_path = "res://scenes/game_over_scene.tscn"

	var spec := {"total_chapters": 2, "ending_flags": []}

	# 1) Chapter 1 -> 2 transition preserves relics and shop stock
	controller._campaign_spec = spec
	controller._current_chapter = 1
	controller._save_state = save_state
	controller.on_chapter_finished(true, "clear_ch1")
	if save_state.chapter != 2 or save_state.turn_number != 1:
		_failures.append("ch1->ch2 chapter/turn mismatch")
	if not save_state.collected_relics.has("relic_dragon_crest"):
		_failures.append("ch1->ch2 lost relic")
	if int(save_state.secret_shop_stock.get("shop_ch01_hidden", {}).get("crest_knight", -1)) != 0:
		_failures.append("ch1->ch2 lost zero stock")

	# 2) Final chapter clear records game_cleared, clear_count:1, ending_reached:*
	controller._is_transitioning = false
	controller._current_chapter = 2
	controller.on_chapter_finished(true, "clear_ch2")
	if not save_state.has_flag("game_cleared"):
		_failures.append("missing game_cleared flag")
	if NewGamePlusService.get_clear_count(save_state) != 1:
		_failures.append("clear_count should be 1")

	# 3) NG+ start keeps relics & clear records, resets shop stock
	var ngp_res: Dictionary = NewGamePlusService.start_new_game_plus(
		save_state,
		{"keep_relics": true, "keep_clear_records": true, "keep_shop_stock": false},
		TEST_SLOT,
		false
	)
	if not bool(ngp_res.get("ok", false)) or save_state.chapter != 1:
		_failures.append("ngp start failed")
	if NewGamePlusService.get_clear_count(save_state) != 1:
		_failures.append("ngp did not keep clear_count")
	if not save_state.collected_relics.has("relic_dragon_crest"):
		_failures.append("ngp did not keep relic")
	if not save_state.secret_shop_stock.is_empty():
		_failures.append("ngp should clear secret_shop_stock")

	controller.queue_free()
	save_state.queue_free()

	if not _failures.is_empty():
		for msg in _failures:
			push_error("TEST FAIL: " + msg)
	quit(0 if _failures.is_empty() else 1)

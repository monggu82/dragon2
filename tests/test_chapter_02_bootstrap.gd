extends SceneTree

const SAVE_STATE_SCRIPT := preload("res://autoload/save_state.gd")
const CONTROLLER_SCRIPT := preload("res://autoload/chapter_transition_controller.gd")
const BOOTSTRAP_SCRIPT := preload("res://scenes/chapter_02_bootstrap.gd")
const HANDLERS_SCRIPT := preload("res://scenes/chapter_02_handlers.gd")

var _failures: Array[String] = []

func _initialize() -> void:
	var save_state: Node = SAVE_STATE_SCRIPT.new()
	save_state.name = "SaveState"
	root.add_child(save_state)
	save_state.chapter = 1
	save_state.turn_number = 5
	save_state.secret_shop_stock = {"shop_ch02_hidden": {"crest_paladin": 0}}

	var controller: Node = CONTROLLER_SCRIPT.new()
	controller.name = "ChapterTransitionController"
	root.add_child(controller)

	var bootstrap: Node2D = BOOTSTRAP_SCRIPT.new()
	bootstrap.save_state_autoload_name = "SaveState"
	bootstrap.transition_controller_autoload_name = "ChapterTransitionController"
	root.add_child(bootstrap)

	var handlers: Node = HANDLERS_SCRIPT.new()
	handlers.name = "Handlers"
	bootstrap.add_child(handlers)
	handlers.connect_to_bootstrap(bootstrap)

	bootstrap.run_bootstrap(root, save_state, controller, null)

	# 1) Chapter sync & turn_number reset
	if save_state.chapter != 2 or save_state.turn_number != 1:
		_failures.append("chapter/turn sync failed (chapter=%s, turn=%s)" % [str(save_state.chapter), str(save_state.turn_number)])

	# 2) Existing shop_ch02_hidden stock must be preserved and missing items seeded
	var ch02_stock: Dictionary = save_state.secret_shop_stock.get("shop_ch02_hidden", {})
	if int(ch02_stock.get("crest_paladin", -1)) != 0:
		_failures.append("existing shop_ch02_hidden stock was overwritten")
	if int(ch02_stock.get("item_strength_tonic", -1)) != 2:
		_failures.append("missing seeded item_strength_tonic stock (stock=%s)" % str(ch02_stock))

	# 3) TransitionController should be bound with chapter_number == 2
	if int(controller.get("_current_chapter")) != 2:
		_failures.append("ChapterTransitionController not bound to chapter 2 (got=%s)" % str(controller.get("_current_chapter")))

	# 4) Handlers should have received all 3 signals
	if handlers.spawned_units.size() != 5:
		_failures.append("expected 5 spawned units, got %d" % handlers.spawned_units.size())
	if handlers.registered_hidden_tiles.size() != 2:
		_failures.append("expected 2 hidden tiles, got %d" % handlers.registered_hidden_tiles.size())
	if not handlers.active_shop_stocks.has("shop_ch02_hidden"):
		_failures.append("handlers did not receive shop_ch02_hidden stock")

	bootstrap.queue_free()
	controller.queue_free()
	save_state.queue_free()

	if not _failures.is_empty():
		for msg in _failures:
			push_error("TEST FAIL: " + msg)
	quit(0 if _failures.is_empty() else 1)

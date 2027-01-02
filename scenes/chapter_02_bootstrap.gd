extends Node2D

const DEFAULT_CHAPTER_NUMBER := 2
const DEFAULT_SAVE_SLOT := 1
const DEFAULT_TOTAL_CHAPTERS := 2
const AUTOLOAD_SAVE_STATE := "SaveState"
const AUTOLOAD_TRANSITION_CONTROLLER := "ChapterTransitionController"
signal chapter_initialized(chapter_number: int, chapter_data: Dictionary)
signal unit_spawn_requested(unit_entry: Dictionary, is_ally: bool)
signal hidden_tile_registered(tile_entry: Dictionary)
signal secret_shop_initialized(shop_id: String, stock: Dictionary)

@export var chapter_number: int = DEFAULT_CHAPTER_NUMBER
@export var save_slot: int = DEFAULT_SAVE_SLOT
@export var campaign_spec: Dictionary = {
	"total_chapters": DEFAULT_TOTAL_CHAPTERS,
	"ending_flags": [],
}

@export var turn_controller_path: NodePath = NodePath("")
@export var save_state_autoload_name: String = AUTOLOAD_SAVE_STATE
@export var transition_controller_autoload_name: String = AUTOLOAD_TRANSITION_CONTROLLER

var chapter_data: Dictionary = {}
var _bootstrapped: bool = false
var _override_root: Node = null

func _ready() -> void:
	run_bootstrap(_override_root)
	_setup_hud_fallback()

func _setup_hud_fallback() -> void:
	var ending_btn := get_node_or_null("HUD/Panel/VBox/EndingButton") as Button
	var return_btn := get_node_or_null("HUD/Panel/VBox/ReturnChapter1Button") as Button
	var info_label := get_node_or_null("HUD/Panel/VBox/InfoLabel") as Label
	if info_label != null:
		var ch_val := chapter_number
		var gold_val := 0
		var save_node := get_node_or_null("/root/SaveState")
		if save_node != null and "gold" in save_node:
			gold_val = int(save_node.gold)
		info_label.text = "챕터 %d | 골드 %d | 전용 맵 씬 준비 중" % [ch_val, gold_val]
	if ending_btn != null and not ending_btn.pressed.is_connected(_on_hud_ending_pressed):
		ending_btn.pressed.connect(_on_hud_ending_pressed)
	if return_btn != null and not return_btn.pressed.is_connected(_on_hud_return_ch1_pressed):
		return_btn.pressed.connect(_on_hud_return_ch1_pressed)

func _on_hud_ending_pressed() -> void:
	var ctrl := get_node_or_null("/root/ChapterTransitionController")
	if ctrl != null and "_is_transitioning" in ctrl:
		ctrl._is_transitioning = false
	var save_node := get_node_or_null("/root/SaveState")
	if save_node != null:
		NewGamePlusService.mark_game_cleared(save_node, "ending_normal", save_slot, true)
	if ResourceLoader.exists("res://scenes/ending_scene.tscn"):
		get_tree().change_scene_to_file("res://scenes/ending_scene.tscn")

func _on_hud_return_ch1_pressed() -> void:
	var ctrl := get_node_or_null("/root/ChapterTransitionController")
	if ctrl != null:
		if "_is_transitioning" in ctrl:
			ctrl._is_transitioning = false
		if "_current_chapter" in ctrl:
			ctrl._current_chapter = 1
	var save_node := get_node_or_null("/root/SaveState")
	if save_node != null and "chapter" in save_node:
		save_node.chapter = 1
	if ResourceLoader.exists("res://scenes/battle_scene.tscn"):
		get_tree().change_scene_to_file("res://scenes/battle_scene.tscn")

func run_bootstrap(
	root_override: Node = null,
	save_state_override: Node = null,
	transition_controller_override: Node = null,
	turn_controller_override: Node = null
) -> void:
	if _bootstrapped:
		return
	_bootstrapped = true

	chapter_data = ChapterDataLoader.load_chapter_data(chapter_number)
	if chapter_data.is_empty():
		push_error("Chapter %d bootstrap aborted: empty chapter data." % chapter_number)
		return

	var root_node := _resolve_root_node(root_override)
	var save_state := save_state_override if save_state_override != null else _resolve_autoload(root_node, save_state_autoload_name)
	var transition_controller := transition_controller_override if transition_controller_override != null else _resolve_autoload(root_node, transition_controller_autoload_name)
	var turn_controller := turn_controller_override if turn_controller_override != null else _resolve_turn_controller()

	_sync_save_state_chapter(save_state)
	_init_secret_shops(save_state)
	_register_hidden_tiles()
	_spawn_units()
	_bind_controllers(turn_controller, transition_controller, save_state)

	chapter_initialized.emit(chapter_number, chapter_data)

func _resolve_root_node(root_override: Node) -> Node:
	if root_override != null:
		return root_override
	if _override_root != null:
		return _override_root
	if is_inside_tree() and get_tree() != null:
		return get_tree().root
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root
	return null

func _resolve_autoload(root_node: Node, autoload_name: String) -> Node:
	if autoload_name.is_empty() or root_node == null:
		return null
	var found := root_node.get_node_or_null(autoload_name)
	if found != null:
		return found
	for child in root_node.get_children():
		if child != null and child.name == autoload_name:
			return child
	return null

func _resolve_turn_controller() -> Node:
	if not turn_controller_path.is_empty():
		var node := get_node_or_null(turn_controller_path)
		if node != null:
			return node

	for child in get_children():
		if child != null and child.name == "TurnController":
			return child
	return null

func _sync_save_state_chapter(save_state: Node) -> void:
	if save_state == null:
		return
	if "chapter" in save_state:
		save_state.chapter = chapter_number
	if "turn_number" in save_state:
		save_state.turn_number = 1
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()

func _init_secret_shops(save_state: Node) -> void:
	var shops_val: Variant = chapter_data.get("secret_shops", [])
	if typeof(shops_val) != TYPE_ARRAY:
		return

	var existing_stock: Dictionary = {}
	if save_state != null and ("secret_shop_stock" in save_state) and typeof(save_state.secret_shop_stock) == TYPE_DICTIONARY:
		existing_stock = save_state.secret_shop_stock

	for raw_shop in shops_val:
		if typeof(raw_shop) != TYPE_DICTIONARY:
			continue
		var shop: Dictionary = raw_shop
		var shop_id := str(shop.get("shop_id", ""))
		if shop_id.is_empty():
			continue

		var shop_stock: Dictionary = {}
		if existing_stock.has(shop_id) and typeof(existing_stock[shop_id]) == TYPE_DICTIONARY:
			var saved_items: Dictionary = existing_stock[shop_id]
			for item_key in saved_items.keys():
				shop_stock[str(item_key)] = maxi(0, int(saved_items[item_key]))

		var inv_val: Variant = shop.get("inventory", [])
		if typeof(inv_val) == TYPE_ARRAY:
			for raw_item in inv_val:
				if typeof(raw_item) != TYPE_DICTIONARY:
					continue
				var item: Dictionary = raw_item
				var item_id := str(item.get("item_id", ""))
				if item_id.is_empty():
					continue
				if not shop_stock.has(item_id):
					shop_stock[item_id] = maxi(0, int(item.get("initial_stock", 0)))

		existing_stock[shop_id] = shop_stock
		secret_shop_initialized.emit(shop_id, shop_stock.duplicate())

	if save_state != null and ("secret_shop_stock" in save_state):
		save_state.secret_shop_stock = existing_stock

func _register_hidden_tiles() -> void:
	var tiles_val: Variant = chapter_data.get("hidden_tiles", [])
	if typeof(tiles_val) != TYPE_ARRAY:
		return

	for raw_tile in tiles_val:
		if typeof(raw_tile) != TYPE_DICTIONARY:
			continue
		hidden_tile_registered.emit(raw_tile)

func _spawn_units() -> void:
	var allies_val: Variant = chapter_data.get("allies", [])
	if typeof(allies_val) == TYPE_ARRAY:
		for raw_ally in allies_val:
			if typeof(raw_ally) == TYPE_DICTIONARY:
				unit_spawn_requested.emit(raw_ally, true)

	var enemies_val: Variant = chapter_data.get("enemies", [])
	if typeof(enemies_val) == TYPE_ARRAY:
		for raw_enemy in enemies_val:
			if typeof(raw_enemy) == TYPE_DICTIONARY:
				unit_spawn_requested.emit(raw_enemy, false)

func _bind_controllers(turn_controller: Node, transition_controller: Node, save_state: Node) -> void:
	if transition_controller != null and transition_controller.has_method("bind"):
		if "save_slot_on_victory" in transition_controller:
			transition_controller.save_slot_on_victory = save_slot
		transition_controller.bind(turn_controller, campaign_spec, chapter_number, save_state)

	if turn_controller != null:
		if turn_controller.has_method("set_victory_condition"):
			turn_controller.set_victory_condition(chapter_data.get("victory_condition", {}))
		if turn_controller.has_method("set_defeat_condition"):
			turn_controller.set_defeat_condition(chapter_data.get("defeat_condition", {}))

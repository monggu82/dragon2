extends Node2D

@export var chapter_number: int = 1
@export var campaign_spec_path: String = "res://data/campaign_spec.json"
@export var chapter_data_path: String = "res://data/chapter_01.json"

@onready var terrain_layer: TileMapLayer = $TerrainLayer
@onready var pathfinder: GridPathfinder = $GridPathfinder
@onready var turn_controller: TurnController = $TurnController
@onready var action_menu: Control = $UI/ActionMenu
@onready var secret_shop_modal: SecretShopModal = $UI/SecretShopModal
@onready var status_label: Label = $UI/StatusLabel

var chapter_data: Dictionary = {}
var campaign_spec: Dictionary = {}
var map_size: Vector2i = Vector2i(16, 12)
var allies: Array[Node] = []
var enemies: Array[Node] = []
var _last_action_menu_state: Dictionary = {}

class DummyUnit extends Node2D:
	var unit_id: String = ""
	var faction: String = "ally"
	var class_id: String = "vanguard"
	var tier: int = 0
	var level: int = 1
	var exp: int = 0
	var hp: int = 20
	var max_hp: int = 20
	var atk: int = 8
	var def: int = 2
	var spd: int = 5
	var mov: int = 4
	var min_range: int = 1
	var max_range: int = 1
	var grid_pos: Vector2i = Vector2i.ZERO
	var inventory: Array = []

func _ready() -> void:
	campaign_spec = _load_json(campaign_spec_path)
	chapter_data = _load_json(chapter_data_path)
	_spawn_minimal_units()
	_connect_signals()

	var is_ng_plus: bool = false
	if "active_flags" in SaveState:
		is_ng_plus = SaveState.active_flags.has("game_cleared")
	if not is_ng_plus and int(SaveState.gold) <= 0:
		SaveState.gold = 600

	for u in allies:
		ProgressionSystem.sync_unit_to_save(u, SaveState)

	ChapterTransitionController.bind(turn_controller, campaign_spec, chapter_number, SaveState)
	turn_controller.start_chapter({
		"terrain_layer": terrain_layer,
		"pathfinder": pathfinder,
		"map_size": map_size,
		"allies": allies,
		"enemies": enemies,
		"get_occupied_cb": Callable(self, "_get_occupied_map"),
		"check_victory_cb": Callable(self, "_check_victory"),
		"check_defeat_cb": Callable(self, "_check_defeat"),
		"apply_exp_cb": Callable(self, "_apply_exp_callback"),
	})
	_update_status_label()

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _spawn_minimal_units() -> void:
	var hero := DummyUnit.new()
	hero.unit_id = "unit_vanguard_01"
	hero.faction = "ally"
	hero.grid_pos = Vector2i(2, 2)
	hero.hp = 24
	hero.max_hp = 24
	hero.atk = 10
	hero.def = 3
	hero.inventory = ["iron_sword"]
	add_child(hero)
	allies.append(hero)

	var foe := DummyUnit.new()
	foe.unit_id = "enemy_raider_01"
	foe.faction = "enemy"
	foe.grid_pos = Vector2i(3, 2)
	foe.hp = 12
	foe.max_hp = 12
	foe.atk = 6
	foe.def = 2
	add_child(foe)
	enemies.append(foe)

func _connect_signals() -> void:
	turn_controller.phase_changed.connect(_on_phase_changed)
	turn_controller.unit_moved.connect(func(_u, _p): _update_status_label())
	action_menu.attack_pressed.connect(on_attack_button_pressed)
	action_menu.promote_pressed.connect(on_promote_button_pressed)
	action_menu.secret_shop_pressed.connect(func(): on_secret_shop_button_pressed())
	action_menu.search_pressed.connect(on_search_button_pressed)
	action_menu.wait_pressed.connect(func(): turn_controller.wait_active_unit())
	secret_shop_modal.item_purchase_requested.connect(on_secret_shop_button_pressed)
	secret_shop_modal.closed.connect(func(): _refresh_action_menu(turn_controller.active_unit))

func _on_phase_changed(next_phase: TurnController.Phase) -> void:
	if next_phase == TurnController.Phase.PLAYER_ACTION_MENU:
		_refresh_action_menu(turn_controller.active_unit)
	else:
		action_menu.visible = false
	_update_status_label()

func _refresh_action_menu(unit: Node) -> void:
	if unit == null or unit.faction != "ally":
		action_menu.visible = false
		return
	var cells := pathfinder.compute_attack_range(unit.grid_pos, unit.min_range, unit.max_range, map_size, _get_occupied_map(null), "enemy", true)
	_last_action_menu_state = ActionMenuState.evaluate(unit, chapter_number, chapter_data, campaign_spec, SaveState, not cells.is_empty())
	action_menu.bind_state(_last_action_menu_state)
	action_menu.visible = true

func on_attack_button_pressed() -> void:
	var cells := turn_controller.request_attack_targets()
	if cells.is_empty():
		return
	var occ := _get_occupied_map(null)
	var target: Node = occ[cells[0]]["unit"]
	turn_controller.execute_player_attack(target)
	_update_status_label()

func on_promote_button_pressed() -> void:
	var rule: Dictionary = _last_action_menu_state.get("promote", {}).get("rule", {})
	var res := PromotionService.apply_promotion(turn_controller.active_unit, rule, SaveState, true, 6)
	print("Promote result: ", res)
	_refresh_action_menu(turn_controller.active_unit)
	_update_status_label()

func on_secret_shop_button_pressed(item_id: String = "", quantity: int = 1) -> void:
	var unit := turn_controller.active_unit
	var shop: Dictionary = _last_action_menu_state.get("secret_shop", {}).get("shop", {})
	if unit == null or shop.is_empty():
		return
	if item_id.is_empty():
		secret_shop_modal.open_shop(unit, shop, SaveState)
		return
	var res := SecretShopService.buy_item(shop, item_id, quantity, str(unit.unit_id), SaveState, chapter_number, unit.grid_pos, 6)
	secret_shop_modal.handle_purchase_result(res)
	_refresh_action_menu(unit)
	_update_status_label()

func on_search_button_pressed() -> void:
	var unit := turn_controller.active_unit
	var res := TreasureService.search_or_open_chest(chapter_data, unit.grid_pos, unit, SaveState, true, 6)
	print("Search result: ", res)
	_refresh_action_menu(unit)
	_update_status_label()

func _update_status_label() -> void:
	if status_label == null:
		return
	var h := allies[0] if not allies.is_empty() else null
	var e := enemies[0] if not enemies.is_empty() else null
	var clear_count := NewGamePlusService.get_clear_count(SaveState)
	status_label.text = "[Ch.%d | NG+%d] Turn %d | Gold %d | Hero HP %d/%d | Enemy HP %d/%d" % [
		int(SaveState.chapter),
		clear_count,
		turn_controller.turn_number,
		int(SaveState.gold),
		int(h.hp) if h else 0, int(h.max_hp) if h else 0,
		int(e.hp) if e else 0, int(e.max_hp) if e else 0,
	]

func _get_occupied_map(exclude_unit: Variant) -> Dictionary:
	var occ: Dictionary = {}
	for u in allies:
		if u != null and u.hp > 0 and u != exclude_unit:
			occ[u.grid_pos] = {"faction": "ally", "unit": u}
	for u in enemies:
		if u != null and u.hp > 0 and u != exclude_unit:
			occ[u.grid_pos] = {"faction": "enemy", "unit": u}
	return occ

func _check_victory() -> bool:
	for e in enemies:
		if e != null and e.hp > 0:
			return false
	return true

func _check_defeat() -> bool:
	for a in allies:
		if a != null and a.unit_id == "unit_vanguard_01" and a.hp <= 0:
			return true
	return false

func _apply_exp_callback(unit: Node, exp_gain: int) -> int:
	var res := ProgressionSystem.apply_exp(unit, exp_gain, {}, SaveState, null)
	return int(res.get("levels_gained", 0))

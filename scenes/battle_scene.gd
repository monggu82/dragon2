extends Node2D

const DEFAULT_CHAPTER_NUMBER := 1
const DEFAULT_CAMPAIGN_SPEC_PATH := "res://data/campaign_spec.json"
const DEFAULT_CHAPTER_DATA_PATH := "res://data/chapter_01.json"
const DEFAULT_TILE_SIZE := Vector2(64, 64)
const DEFAULT_SAVE_SLOT := 1
const DEFAULT_INITIAL_GOLD := 600
@export var chapter_number: int = DEFAULT_CHAPTER_NUMBER
@export var campaign_spec_path: String = DEFAULT_CAMPAIGN_SPEC_PATH
@export var chapter_data_path: String = DEFAULT_CHAPTER_DATA_PATH
@export var fallback_tile_size: Vector2 = DEFAULT_TILE_SIZE
@export var save_slot_index: int = DEFAULT_SAVE_SLOT
@export var show_debug_visuals: bool = true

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
var _movable_cells: Array[Vector2i] = []
var _attackable_cells: Array[Vector2i] = []
var _is_move_selection_active: bool = false
var _selected_cell: Vector2i = Vector2i(-1, -1)
var _has_tile_set: bool = false
var _tile_size: Vector2 = DEFAULT_TILE_SIZE

class DummyUnit extends Node2D:
	const DEFAULT_UNIT_ID: String = ""
	const DEFAULT_UNIT_FACTION: String = "ally"
	const DEFAULT_UNIT_CLASS_ID: String = "vanguard"
	const DEFAULT_UNIT_TIER: int = 0
	const DEFAULT_UNIT_LEVEL: int = 1
	const DEFAULT_UNIT_EXP: int = 0
	const DEFAULT_UNIT_HP: int = 20
	const DEFAULT_UNIT_MAX_HP: int = 20
	const DEFAULT_UNIT_ATK: int = 8
	const DEFAULT_UNIT_DEF: int = 2
	const DEFAULT_UNIT_SPD: int = 5
	const DEFAULT_UNIT_MOV: int = 4
	const DEFAULT_UNIT_MIN_RANGE: int = 1
	const DEFAULT_UNIT_MAX_RANGE: int = 1
	const DEFAULT_UNIT_GRID_POS: Vector2i = Vector2i.ZERO

	var unit_id: String = DEFAULT_UNIT_ID
	var unit_faction: String = DEFAULT_UNIT_FACTION
	var unit_class_id: String = DEFAULT_UNIT_CLASS_ID
	var unit_tier: int = DEFAULT_UNIT_TIER
	var unit_level: int = DEFAULT_UNIT_LEVEL
	var unit_exp: int = DEFAULT_UNIT_EXP
	var unit_hp: int = DEFAULT_UNIT_HP
	var unit_max_hp: int = DEFAULT_UNIT_MAX_HP
	var unit_atk: int = DEFAULT_UNIT_ATK
	var unit_def: int = DEFAULT_UNIT_DEF
	var unit_spd: int = DEFAULT_UNIT_SPD
	var unit_mov: int = DEFAULT_UNIT_MOV
	var unit_min_range: int = DEFAULT_UNIT_MIN_RANGE
	var unit_max_range: int = DEFAULT_UNIT_MAX_RANGE
	var unit_grid_pos: Vector2i = DEFAULT_UNIT_GRID_POS
	var unit_inventory: Array = []

func _ready() -> void:
	_cache_tile_metrics()
	if SaveState != null and "chapter" in SaveState and int(SaveState.chapter) > chapter_number:
		print("[CHAPTER] pre-load sync chapter_number %d -> %d from SaveState" % [chapter_number, int(SaveState.chapter)])
		chapter_number = int(SaveState.chapter)
	campaign_spec = _load_json(campaign_spec_path)
	var resolved_chapter_path := _resolve_chapter_data_path(chapter_number)
	if resolved_chapter_path != "":
		chapter_data_path = resolved_chapter_path
	chapter_data = _load_json(chapter_data_path)
	print("[CHAPTER] loaded %s (keys=%s)" % [chapter_data_path, str(chapter_data.keys())])
	_spawn_chapter_units_from_data(chapter_data)
	_connect_signals()

	if SaveState != null:
		var clear_cnt: int = _read_ng_plus_clear_count()
		var is_ng_plus: bool = "active_flags" in SaveState and SaveState.active_flags.has("game_cleared")
		if not is_ng_plus and int(SaveState.gold) <= 0:
			SaveState.gold = DEFAULT_INITIAL_GOLD
		_ng_plus_cycle_seen = clear_cnt
		_dismiss_external_ending_overlays("ready_sync")

	for u in allies:
		if u == null:
			continue
		_apply_saved_unit_state(u)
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
	_sync_unit_world_positions()
	_position_action_menu()
	_refresh_attackable_cells(turn_controller.active_unit)
	_update_status_label()
	queue_redraw()

func _cache_tile_metrics() -> void:
	_has_tile_set = terrain_layer != null and terrain_layer.tile_set != null
	_tile_size = Vector2(terrain_layer.tile_set.tile_size) if _has_tile_set else fallback_tile_size

func _apply_saved_unit_state(unit: Node) -> void:
	if unit == null or SaveState == null or typeof(SaveState.units) != TYPE_DICTIONARY:
		return
	var uid := str(unit.unit_id)
	if not SaveState.units.has(uid):
		return
	var saved_val: Variant = SaveState.units[uid]
	if typeof(saved_val) != TYPE_DICTIONARY:
		return
	var saved: Dictionary = saved_val

	if saved.has("class_id"):
		unit.unit_class_id = str(saved["class_id"])
	if saved.has("tier"):
		unit.unit_tier = int(saved["tier"])
	if saved.has("level"):
		unit.unit_level = int(saved["level"])
	if saved.has("exp"):
		unit.unit_exp = int(saved["exp"])
	if saved.has("max_hp"):
		unit.unit_max_hp = int(saved["max_hp"])
	if saved.has("hp"):
		unit.unit_hp = mini(int(saved["hp"]), int(unit.unit_max_hp))
	if saved.has("atk"):
		unit.unit_atk = int(saved["atk"])
	if saved.has("def"):
		unit.unit_def = int(saved["def"])
	if saved.has("spd"):
		unit.unit_spd = int(saved["spd"])
	if saved.has("mov"):
		unit.unit_mov = int(saved["mov"])
	if saved.has("inventory") and typeof(saved["inventory"]) == TYPE_ARRAY:
		unit.unit_inventory = (saved["inventory"] as Array).duplicate()

func _normalize_shop_stock_ints() -> void:
	if SaveState == null or not ("secret_shop_stock" in SaveState):
		return
	if typeof(SaveState.secret_shop_stock) != TYPE_DICTIONARY:
		return
	var stock_dict: Dictionary = SaveState.secret_shop_stock
	var needs_rebuild := false
	for shop_id in stock_dict.keys():
		if typeof(shop_id) != TYPE_STRING:
			needs_rebuild = true
			break
		var shop_val: Variant = stock_dict[shop_id]
		if typeof(shop_val) != TYPE_DICTIONARY:
			needs_rebuild = true
			break
		for item_id in (shop_val as Dictionary).keys():
			var qty_val: Variant = (shop_val as Dictionary)[item_id]
			if typeof(item_id) != TYPE_STRING or typeof(qty_val) != TYPE_INT or int(qty_val) < 0:
				needs_rebuild = true
				break
		if needs_rebuild:
			break
	if not needs_rebuild:
		return

	var normalized: Dictionary = {}
	for shop_id in stock_dict.keys():
		var shop_val: Variant = stock_dict[shop_id]
		if typeof(shop_val) != TYPE_DICTIONARY:
			continue
		var items_out: Dictionary = {}
		for item_id in (shop_val as Dictionary).keys():
			items_out[str(item_id)] = maxi(0, int((shop_val as Dictionary)[item_id]))
		normalized[str(shop_id)] = items_out
	SaveState.secret_shop_stock = normalized

func _resolve_chapter_data_path(ch: int) -> String:
	var candidates: Array[String] = [
		"res://data/chapter_%02d.json" % ch,
		"res://data/chapter_%d.json" % ch,
	]
	for p in candidates:
		if FileAccess.file_exists(p):
			return p
	return chapter_data_path

func _clear_spawned_units() -> void:
	for u in allies:
		if u != null and is_instance_valid(u):
			u.queue_free()
	for e in enemies:
		if e != null and is_instance_valid(e):
			e.queue_free()
	allies.clear()
	enemies.clear()

func _spawn_chapter_units_from_data(data: Dictionary) -> void:
	_clear_spawned_units()
	if data.has("map_size"):
		var ms: Variant = data["map_size"]
		if typeof(ms) == TYPE_ARRAY and (ms as Array).size() >= 2:
			map_size = Vector2i(int((ms as Array)[0]), int((ms as Array)[1]))
		elif typeof(ms) == TYPE_DICTIONARY:
			var d: Dictionary = ms
			if d.has("width") and d.has("height"):
				map_size = Vector2i(int(d["width"]), int(d["height"]))

	var ally_entries: Array = []
	var enemy_entries: Array = []
	if data.has("allies") and typeof(data["allies"]) == TYPE_ARRAY:
		ally_entries = data["allies"]
	elif data.has("units") and typeof(data["units"]) == TYPE_ARRAY:
		for entry in (data["units"] as Array):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var faction := str((entry as Dictionary).get("faction", "ally"))
			if faction == "enemy":
				enemy_entries.append(entry)
			else:
				ally_entries.append(entry)
	if data.has("enemies") and typeof(data["enemies"]) == TYPE_ARRAY:
		enemy_entries = data["enemies"]

	for entry in ally_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var coords := _extract_cell_from_entry(d)
		if coords.x < 0 or coords.y < 0:
			coords = Vector2i(2, 2)
		spawn_chapter_unit(d, true, coords, _cell_to_local_pos(coords))
		var u: Node = allies[allies.size() - 1]
		if d.has("hp"):
			u.unit_hp = int(d["hp"])
		if d.has("max_hp"):
			u.unit_max_hp = int(d["max_hp"])
		if d.has("atk"):
			u.unit_atk = int(d["atk"])
		if d.has("def"):
			u.unit_def = int(d["def"])
		if d.has("inventory") and typeof(d["inventory"]) == TYPE_ARRAY:
			u.unit_inventory = (d["inventory"] as Array).duplicate()

	for entry in enemy_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var coords := _extract_cell_from_entry(d)
		if coords.x < 0 or coords.y < 0:
			coords = Vector2i(3, 2)
		spawn_chapter_unit(d, false, coords, _cell_to_local_pos(coords))
		var e: Node = enemies[enemies.size() - 1]
		if d.has("hp"):
			e.unit_hp = int(d["hp"])
		if d.has("max_hp"):
			e.unit_max_hp = int(d["max_hp"])
		if d.has("atk"):
			e.unit_atk = int(d["atk"])
		if d.has("def"):
			e.unit_def = int(d["def"])

	if allies.is_empty() and enemies.is_empty():
		_spawn_minimal_units()

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _spawn_minimal_units() -> void:
	var hero := DummyUnit.new()
	hero.unit_id = "unit_vanguard_01"
	hero.unit_faction = "ally"
	hero.unit_grid_pos = Vector2i(2, 2)
	hero.unit_hp = 24
	hero.unit_max_hp = 24
	hero.unit_atk = 10
	hero.unit_def = 3
	hero.unit_inventory = ["iron_sword"]
	add_child(hero)
	allies.append(hero)

	var foe := DummyUnit.new()
	foe.unit_id = "enemy_raider_01"
	foe.unit_faction = "enemy"
	foe.unit_grid_pos = Vector2i(3, 2)
	foe.unit_hp = 12
	foe.unit_max_hp = 12
	foe.unit_atk = 6
	foe.unit_def = 2
	add_child(foe)
	enemies.append(foe)

func _cell_to_local_pos(cell: Vector2i) -> Vector2:
	if _has_tile_set:
		return terrain_layer.map_to_local(cell)
	return (Vector2(cell) + Vector2(0.5, 0.5)) * _tile_size

func _screen_to_map_cell(screen_pos: Vector2) -> Vector2i:
	if terrain_layer == null:
		return Vector2i(-1, -1)
	var world_pos := get_canvas_transform().affine_inverse() * screen_pos
	var local_pos := terrain_layer.to_local(world_pos)
	if _has_tile_set:
		return terrain_layer.local_to_map(local_pos)
	if _tile_size.x <= 0.0 or _tile_size.y <= 0.0:
		return Vector2i(-1, -1)
	return Vector2i(floori(local_pos.x / _tile_size.x), floori(local_pos.y / _tile_size.y))

func _sync_unit_world_positions() -> void:
	for u in allies:
		if u != null and u is Node2D:
			(u as Node2D).position = _cell_to_local_pos(u.unit_grid_pos)
	for u in enemies:
		if u != null and u is Node2D:
			(u as Node2D).position = _cell_to_local_pos(u.unit_grid_pos)

func _position_action_menu() -> void:
	if action_menu == null:
		return
	action_menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	var vp_size := get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	var menu_size := action_menu.size
	if menu_size.x <= 0.0:
		menu_size = action_menu.get_combined_minimum_size()
	var margin := 16.0
	var target_x := maxf(margin, vp_size.x - maxf(menu_size.x, 180.0) - margin)
	var target_y := 56.0
	if action_menu is Control:
		var ctrl := action_menu as Control
		ctrl.anchor_left = 0.0
		ctrl.anchor_right = 0.0
		ctrl.anchor_top = 0.0
		ctrl.anchor_bottom = 0.0
		ctrl.position = Vector2(target_x, target_y)
		ctrl.visible = true

func _connect_signals() -> void:
	turn_controller.phase_changed.connect(_on_phase_changed)
	turn_controller.unit_moved.connect(func(u, p):
		if u != null and u is Node2D:
			(u as Node2D).position = _cell_to_local_pos(p)
		_refresh_attackable_cells(turn_controller.active_unit)
		_update_status_label()
		queue_redraw()
	)
	if action_menu.has_signal("attack_pressed"):
		action_menu.attack_pressed.connect(on_attack_button_pressed)
	if action_menu.has_signal("move_pressed"):
		action_menu.move_pressed.connect(begin_move_selection)
	if action_menu.has_signal("promote_pressed"):
		action_menu.promote_pressed.connect(on_promote_button_pressed)
	if action_menu.has_signal("secret_shop_pressed"):
		action_menu.secret_shop_pressed.connect(func(): on_secret_shop_button_pressed())
	if action_menu.has_signal("search_pressed"):
		action_menu.search_pressed.connect(on_search_button_pressed)
	if action_menu.has_signal("wait_pressed"):
		action_menu.wait_pressed.connect(func(): turn_controller.wait_active_unit())
	secret_shop_modal.item_purchase_requested.connect(on_secret_shop_button_pressed)
	secret_shop_modal.closed.connect(func(): _refresh_action_menu(turn_controller.active_unit))

var _victory_layer: CanvasLayer = null
var _victory_title_label: Label = null
var _victory_info_label: Label = null
var _next_chapter_btn: Button = null
var _retry_btn: Button = null
var _victory_shown_for_chapter: int = -1
var _ng_plus_cycle_seen: int = -1
var _ng_plus_reload_pending: bool = false

func _ensure_victory_overlay() -> void:
	if _victory_layer != null and is_instance_valid(_victory_layer):
		return
	var layer := CanvasLayer.new()
	layer.name = "VictoryOverlayLayer"
	# Keep above BattleScene UI (0) while staying below modal ending/NG+ layers if any.
	layer.layer = 50
	add_child(layer)

	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.06, 0.08, 0.12, 0.86)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 220)
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.add_theme_font_size_override("font_size", 28)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35, 1.0))
	vbox.add_child(title_lbl)

	var info_lbl := Label.new()
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_lbl.add_theme_font_size_override("font_size", 15)
	vbox.add_child(info_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var next_btn := Button.new()
	next_btn.text = "다음 챕터로 이동"
	next_btn.custom_minimum_size = Vector2(180, 42)
	next_btn.pressed.connect(_on_next_chapter_pressed)
	btn_row.add_child(next_btn)

	var retry_btn := Button.new()
	retry_btn.text = "현재 챕터 다시하기"
	retry_btn.custom_minimum_size = Vector2(180, 42)
	retry_btn.pressed.connect(_on_retry_chapter_pressed)
	btn_row.add_child(retry_btn)

	layer.visible = false
	_victory_layer = layer
	_victory_title_label = title_lbl
	_victory_info_label = info_lbl
	_next_chapter_btn = next_btn
	_retry_btn = retry_btn

func _read_ng_plus_clear_count() -> int:
	if SaveState == null:
		return 0
	if "clear_count" in SaveState:
		return int(SaveState.clear_count)
	return int(NewGamePlusService.get_clear_count(SaveState))

func _is_ending_or_ng_plus_node(node: Node) -> bool:
	if node == null or node == self or node == _victory_layer:
		return false
	var n := str(node.name).to_lower()
	if "ending" in n or "ngplus" in n or "ng_plus" in n or "epilogue" in n or "credits" in n:
		return true
	return false

func _dismiss_external_ending_overlays(reason: String) -> int:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return 0
	var dismissed := 0
	var stack: Array[Node] = []
	for child in tree.root.get_children():
		if child != self:
			stack.append(child)
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur == null or not is_instance_valid(cur):
			continue
		if _is_ending_or_ng_plus_node(cur):
			if cur is CanvasItem:
				(cur as CanvasItem).visible = false
			if cur is CanvasLayer:
				(cur as CanvasLayer).visible = false
			cur.queue_free()
			dismissed += 1
			continue
		for c in cur.get_children():
			if c is Node:
				stack.append(c)
	if dismissed > 0:
		print("[NG+] dismissed %d external ending overlay(s) (%s)" % [dismissed, reason])
	return dismissed

func _trigger_ng_plus_chapter_reset(target_chapter: int) -> void:
	if _ng_plus_reload_pending:
		return
	_ng_plus_reload_pending = true
	_victory_shown_for_chapter = -1
	_sync_victory_overlay(false)
	_dismiss_external_ending_overlays("ng_plus_start")
	if SaveState != null and "chapter" in SaveState:
		SaveState.chapter = target_chapter
	chapter_number = target_chapter
	var data_path := _resolve_chapter_data_path(target_chapter)
	if data_path != "":
		chapter_data_path = data_path
	print("[NG+] restarting into chapter %d (%s)" % [target_chapter, chapter_data_path])
	var tree := get_tree()
	if tree != null:
		var dedicated := "res://scenes/chapter_%02d.tscn" % target_chapter
		if ResourceLoader.exists(dedicated):
			tree.change_scene_to_file(dedicated)
		else:
			tree.reload_current_scene()

func _process(_delta: float) -> void:
	if _ng_plus_reload_pending or SaveState == null:
		return
	var cur_clear := _read_ng_plus_clear_count()
	var save_ch: int = int(SaveState.chapter) if ("chapter" in SaveState) else chapter_number
	if _ng_plus_cycle_seen >= 0 and cur_clear > _ng_plus_cycle_seen and save_ch <= 1 and chapter_number > 1:
		print("[NG+] detected clear_count %d -> %d with save_chapter=%d" % [_ng_plus_cycle_seen, cur_clear, save_ch])
		_ng_plus_cycle_seen = cur_clear
		_trigger_ng_plus_chapter_reset(maxi(1, save_ch))

func _has_external_ending_or_transition_ui() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	for child in tree.root.get_children():
		if child == self or child == _victory_layer:
			continue
		if child is EndingScene:
			var es := child as EndingScene
			if es.visible:
				return true
		if child is CanvasLayer:
			var cl := child as CanvasLayer
			if cl.visible and cl.layer >= 100 and str(cl.name).to_lower().find("ending") != -1:
				return true
	return false

func _sync_victory_overlay(should_show: bool) -> void:
	_ensure_victory_overlay()
	if not should_show:
		_victory_layer.visible = false
		return
	if _has_external_ending_or_transition_ui():
		_victory_layer.visible = false
		return
	var saved_ch: int = int(SaveState.chapter) if (SaveState != null and "chapter" in SaveState) else chapter_number
	var display_ch: int = chapter_number
	var next_ch: int = saved_ch if saved_ch > chapter_number else chapter_number + 1
	var gold_val: int = int(SaveState.gold) if (SaveState != null and "gold" in SaveState) else 0
	_victory_title_label.text = "CHAPTER %d CLEAR" % display_ch
	_victory_info_label.text = "슬롯 %d 저장 완료 | 골드 %d | 챕터: %d -> %d" % [
		save_slot_index, gold_val, display_ch, next_ch
	]
	_victory_layer.layer = 120
	_victory_layer.visible = true
	_victory_shown_for_chapter = chapter_number

func _on_next_chapter_pressed() -> void:
	var saved_ch: int = int(SaveState.chapter) if (SaveState != null and "chapter" in SaveState) else 0
	var target_ch: int = saved_ch if saved_ch > chapter_number else chapter_number + 1
	print("[VICTORY] next chapter requested: scene=%d, save=%d -> target=%d" % [chapter_number, saved_ch, target_ch])
	if SaveState != null:
		SaveState.chapter = target_ch
		_persist_save_state("next_chapter")
	var dedicated_path := "res://scenes/chapter_%02d.tscn" % target_ch
	if ResourceLoader.exists(dedicated_path):
		print("[VICTORY] changing scene to %s" % dedicated_path)
		get_tree().change_scene_to_file(dedicated_path)
		return
	var fallback_path := "res://scenes/battle_scene.tscn"
	if ResourceLoader.exists(fallback_path):
		var packed: PackedScene = load(fallback_path)
		if packed != null:
			var next_scene := packed.instantiate()
			if "chapter_number" in next_scene:
				next_scene.chapter_number = target_ch
			var data_path := _resolve_chapter_data_path(target_ch)
			if "chapter_data_path" in next_scene and data_path != "":
				next_scene.chapter_data_path = data_path
			print("[VICTORY] instantiating fallback %s for chapter %d (%s)" % [fallback_path, target_ch, data_path])
			get_tree().change_scene_to_packed(packed)
			return
	push_warning("다음 챕터 씬을 찾지 못했습니다: %s" % str([dedicated_path, fallback_path]))

func _on_retry_chapter_pressed() -> void:
	print("[VICTORY] retry chapter %d" % chapter_number)
	if SaveState != null:
		SaveState.chapter = chapter_number
		_persist_save_state("retry_chapter")
	get_tree().reload_current_scene()

func _on_phase_changed(next_phase: TurnController.Phase) -> void:
	var tree := get_tree()
	var cur_scene: String = str(tree.current_scene.name) if (tree != null and tree.current_scene != null) else "null"
	var root_child_names: Array[String] = []
	if get_tree() != null and get_tree().root != null:
		for c in get_tree().root.get_children():
			root_child_names.append(str(c.name))
	print("[TURN] phase_changed -> %s (turn=%d, active=%s, scene=%s, root=%s, save_ch=%d)" % [
		str(next_phase),
		int(turn_controller.turn_number) if turn_controller != null else -1,
		str(turn_controller.active_unit.unit_id) if (turn_controller != null and turn_controller.active_unit != null) else "null",
		cur_scene,
		str(root_child_names),
		int(SaveState.chapter) if SaveState != null else -1,
	])
	_is_move_selection_active = false
	_movable_cells.clear()
	_refresh_attackable_cells(turn_controller.active_unit)
	if next_phase == TurnController.Phase.PLAYER_ACTION_MENU:
		_sync_victory_overlay(false)
		_refresh_action_menu(turn_controller.active_unit)
	elif next_phase == TurnController.Phase.PLAYER_MOVE_SELECT:
		_sync_victory_overlay(false)
		action_menu.visible = false
		begin_move_selection()
	elif int(next_phase) == 7:
		action_menu.visible = false
		if _victory_shown_for_chapter != chapter_number:
			_persist_save_state("victory_phase_7")
		_sync_victory_overlay(true)
	else:
		action_menu.visible = false
	_update_status_label()
	queue_redraw()

func begin_move_selection() -> void:
	var unit := turn_controller.active_unit
	if unit == null or unit.unit_faction != "ally" or unit.unit_hp <= 0:
		return
	_movable_cells = _compute_movable_cells(unit)
	_is_move_selection_active = true
	action_menu.visible = false
	queue_redraw()

func _compute_movable_cells(unit: Node) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var occ := _get_occupied_map(unit)
	if pathfinder != null and pathfinder.has_method("compute_move_range"):
		var raw = pathfinder.compute_move_range(unit.unit_grid_pos, int(unit.unit_mov), map_size, occ)
		if typeof(raw) == TYPE_ARRAY:
			for c in raw:
				if typeof(c) == TYPE_VECTOR2I:
					cells.append(c)
	if cells.is_empty():
		var blocked := {}
		for k in occ.keys():
			blocked[k] = true
		for e in enemies:
			if e != null and e.unit_hp > 0:
				blocked[e.unit_grid_pos] = true

		var mov := int(unit.unit_mov)
		var origin: Vector2i = unit.unit_grid_pos
		for y in range(map_size.y):
			for x in range(map_size.x):
				var cell := Vector2i(x, y)
				if absi(cell.x - origin.x) + absi(cell.y - origin.y) <= mov and not blocked.has(cell):
					cells.append(cell)
	if not cells.has(unit.unit_grid_pos):
		cells.append(unit.unit_grid_pos)
	return cells

func _refresh_attackable_cells(unit: Node) -> void:
	_attackable_cells.clear()
	if unit == null or unit.unit_faction != "ally" or unit.unit_hp <= 0:
		return
	if pathfinder != null and pathfinder.has_method("compute_attack_range"):
		var raw = pathfinder.compute_attack_range(
			unit.unit_grid_pos,
			int(unit.unit_min_range),
			int(unit.unit_max_range),
			map_size,
			_get_occupied_map(null),
			"enemy",
			true
		)
		if typeof(raw) == TYPE_ARRAY:
			for c in raw:
				if typeof(c) == TYPE_VECTOR2I:
					_attackable_cells.append(c)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hover_cell := _screen_to_map_cell(event.position)
		if hover_cell != _selected_cell:
			_selected_cell = hover_cell
			queue_redraw()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var cell := _screen_to_map_cell(event.position)
		_selected_cell = cell
		if _handle_tile_click(cell):
			get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			begin_move_selection()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_V:
			show_debug_visuals = not show_debug_visuals
			queue_redraw()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _is_move_selection_active:
			_is_move_selection_active = false
			_movable_cells.clear()
			_refresh_action_menu(turn_controller.active_unit)
			queue_redraw()
			get_viewport().set_input_as_handled()

func _handle_tile_click(cell: Vector2i) -> bool:
	var unit := turn_controller.active_unit
	if unit == null or unit.unit_faction != "ally":
		return false
	if not _is_move_selection_active:
		if cell == unit.unit_grid_pos:
			begin_move_selection()
			return true
		return false
	if not _movable_cells.has(cell):
		push_warning("이동 불가 칸 클릭: %s" % str(cell))
		return false
	return commit_move_to_cell(unit, cell)

func commit_move_to_cell(unit: Node, target_cell: Vector2i) -> bool:
	if not move_unit_to_cell(unit, target_cell):
		return false

	_is_move_selection_active = false
	_movable_cells.clear()

	if turn_controller.has_method("complete_player_move"):
		turn_controller.complete_player_move(target_cell)
	elif turn_controller.has_method("select_move_target"):
		turn_controller.select_move_target(target_cell)
	elif turn_controller.has_method("set_phase"):
		turn_controller.set_phase(TurnController.Phase.PLAYER_ACTION_MENU)

	_refresh_and_update_hud(unit)
	queue_redraw()
	return true

func _extract_cell_from_entry(entry: Variant) -> Vector2i:
	if typeof(entry) == TYPE_VECTOR2I:
		return entry
	if typeof(entry) != TYPE_DICTIONARY:
		return Vector2i(-1, -1)
	var d: Dictionary = entry
	if d.has("pos") and typeof(d["pos"]) == TYPE_VECTOR2I:
		return d["pos"]
	if d.has("coords") and typeof(d["coords"]) == TYPE_ARRAY and (d["coords"] as Array).size() >= 2:
		return Vector2i(int((d["coords"] as Array)[0]), int((d["coords"] as Array)[1]))
	if d.has("x") and d.has("y"):
		return Vector2i(int(d["x"]), int(d["y"]))
	return Vector2i(-1, -1)

func _short_unit_tag(unit: Node) -> String:
	var faction_tag := "A" if str(unit.unit_faction) == "ally" else "E"
	var uid := str(unit.unit_id)
	if uid.find("vanguard") != -1:
		faction_tag = "VAN"
	elif uid.find("raider") != -1:
		faction_tag = "RDR"
	return "%s %d/%d" % [faction_tag, int(unit.unit_hp), int(unit.unit_max_hp)]

func _draw() -> void:
	var half := _tile_size * 0.5
	var offset := terrain_layer.position if (_has_tile_set and terrain_layer != null) else Vector2.ZERO
	var font := ThemeDB.fallback_font

	if show_debug_visuals:
		for y in range(map_size.y):
			for x in range(map_size.x):
				var cell := Vector2i(x, y)
				var rect := Rect2(offset + _cell_to_local_pos(cell) - half, _tile_size)
				var bg := Color(0.16, 0.18, 0.22, 0.90) if (x + y) % 2 == 0 else Color(0.20, 0.22, 0.27, 0.90)
				draw_rect(rect, bg, true)
				draw_rect(rect, Color(0.35, 0.39, 0.46, 0.65), false, 1.0)

		var chests: Array = chapter_data.get("treasure_chests", [])
		if not chests.is_empty():
			for c in chests:
				var cell := _extract_cell_from_entry(c)
				if cell.x >= 0 and cell.y >= 0:
					var center := offset + _cell_to_local_pos(cell)
					draw_rect(Rect2(center - Vector2(10, 10), Vector2(20, 20)), Color(0.95, 0.78, 0.20, 0.95), true)
					draw_rect(Rect2(center - Vector2(10, 10), Vector2(20, 20)), Color(0.25, 0.18, 0.02, 1.0), false, 2.0)

		var secret_shops: Array = chapter_data.get("secret_shops", [])
		if not secret_shops.is_empty():
			for s in secret_shops:
				var cell := _extract_cell_from_entry(s)
				if cell.x >= 0 and cell.y >= 0:
					var center := offset + _cell_to_local_pos(cell)
					draw_circle(center, 11.0, Color(0.75, 0.35, 0.95, 0.95))

	if _is_move_selection_active:
		for cell in _movable_cells:
			var rect := Rect2(offset + _cell_to_local_pos(cell) - half, _tile_size)
			draw_rect(rect, Color(0.20, 0.65, 1.00, 0.30), true)
			draw_rect(rect, Color(0.55, 0.85, 1.00, 0.90), false, 2.0)

	if show_debug_visuals:
		for cell in _attackable_cells:
			var rect := Rect2(offset + _cell_to_local_pos(cell) - half, _tile_size)
			draw_rect(rect, Color(0.95, 0.25, 0.25, 0.24), true)
			draw_rect(rect, Color(1.00, 0.45, 0.45, 0.88), false, 2.0)

	if show_debug_visuals:
		var active_u: Node = turn_controller.active_unit if turn_controller != null else null
		for u in allies:
			if u == null or u.unit_hp <= 0:
				continue
			_draw_unit_marker(u, offset, half, font, Color(0.22, 0.56, 0.98, 1.0), u == active_u)
		for e in enemies:
			if e == null or e.unit_hp <= 0:
				continue
			_draw_unit_marker(e, offset, half, font, Color(0.92, 0.28, 0.28, 1.0), e == active_u)

	if _selected_cell.x >= 0 and _selected_cell.y >= 0 and _selected_cell.x < map_size.x and _selected_cell.y < map_size.y:
		var rect := Rect2(offset + _cell_to_local_pos(_selected_cell) - half, _tile_size)
		draw_rect(rect, Color(1.0, 0.9, 0.2, 0.85), false, 2.5)



func _draw_unit_marker(unit: Node, offset: Vector2, half: Vector2, font: Font, fill_color: Color, is_active: bool) -> void:
	var cell: Vector2i = unit.unit_grid_pos
	var rect := Rect2(offset + _cell_to_local_pos(cell) - half + Vector2(4, 4), _tile_size - Vector2(8, 8))
	draw_rect(rect, fill_color, true)
	if is_active:
		draw_rect(rect.grow(3.0), Color(1.0, 0.95, 0.35, 1.0), false, 3.0)
	else:
		draw_rect(rect, Color(0.08, 0.08, 0.10, 0.95), false, 2.0)

	var hp_ratio := clampf(float(unit.unit_hp) / maxf(1.0, float(unit.unit_max_hp)), 0.0, 1.0)
	var bar_bg := Rect2(rect.position.x + 3, rect.end.y - 10, rect.size.x - 6, 6)
	draw_rect(bar_bg, Color(0.10, 0.10, 0.12, 0.95), true)
	draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * hp_ratio, bar_bg.size.y)), Color(0.25, 0.90, 0.40, 1.0), true)

	if font != null:
		var faction_tag := "HERO" if str(unit.unit_faction) == "ally" else "ENEMY"
		var hp_line := "%d/%d" % [int(unit.unit_hp), int(unit.unit_max_hp)]
		var tag_pos := rect.position + Vector2(3, 13)
		var hp_pos := rect.position + Vector2(3, 25)
		draw_string(font, tag_pos + Vector2(1, 1), faction_tag, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 6, 10, Color(0.0, 0.0, 0.0, 0.9))
		draw_string(font, tag_pos, faction_tag, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 6, 10, Color(1, 1, 1, 1))
		draw_string(font, hp_pos + Vector2(1, 1), hp_line, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 6, 10, Color(0.0, 0.0, 0.0, 0.9))
		draw_string(font, hp_pos, hp_line, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 6, 10, Color(1, 1, 1, 1))

func _refresh_action_menu(unit: Node) -> void:
	if unit == null or unit.unit_faction != "ally":
		action_menu.visible = false
		return
	var cells := pathfinder.compute_attack_range(unit.unit_grid_pos, unit.unit_min_range, unit.unit_max_range, map_size, _get_occupied_map(null), "enemy", true)
	_last_action_menu_state = ActionMenuState.evaluate(unit, chapter_number, chapter_data, campaign_spec, SaveState, not cells.is_empty())
	action_menu.bind_state(_last_action_menu_state)
	_position_action_menu()
	action_menu.visible = true

func _refresh_and_update_hud(unit: Node) -> void:
	_refresh_action_menu(unit)
	_refresh_attackable_cells(unit)
	_update_status_label()
	queue_redraw()

func _is_enemy_at(cell: Vector2i) -> bool:
	for e in enemies:
		if e != null and e.unit_hp > 0 and e.unit_grid_pos == cell:
			return true
	return false

func _count_living_enemies() -> int:
	var count := 0
	for e in enemies:
		if e != null and e.unit_hp > 0:
			count += 1
	return count

func move_unit_to_cell(unit: Node, target_cell: Vector2i) -> bool:
	if unit == null or unit.unit_hp <= 0:
		return false
	if target_cell.x < 0 or target_cell.x >= map_size.x or target_cell.y < 0 or target_cell.y >= map_size.y:
		return false
	if _is_enemy_at(target_cell):
		push_warning("이동 차단: 대상 칸 %s 에 적이 있습니다." % str(target_cell))
		return false
	var occ := _get_occupied_map(unit)
	if occ.has(target_cell):
		push_warning("이동 차단: 대상 칸 %s 이 점유되어 있습니다." % str(target_cell))
		return false
	unit.unit_grid_pos = target_cell
	if unit is Node2D:
		(unit as Node2D).position = _cell_to_local_pos(target_cell)
	_refresh_attackable_cells(unit)
	_update_status_label()
	queue_redraw()
	return true

func _persist_save_state(reason: String) -> void:
	if SaveState == null:
		return
	var current_chapter := int(SaveState.chapter) if ("chapter" in SaveState and int(SaveState.chapter) > 0) else chapter_number
	SaveState.chapter = maxi(current_chapter, chapter_number)
	SaveState.turn_number = int(turn_controller.turn_number)
	_normalize_shop_stock_ints()
	for u in allies:
		if u != null:
			ProgressionSystem.sync_unit_to_save(u, SaveState)
	SaveState.mark_dirty()
	var ok := SaveState.save_slot(save_slot_index, true)
	print("SaveState persist (%s, slot=%d): ok=%s" % [reason, save_slot_index, str(ok)])

func on_attack_button_pressed() -> void:
	var attacker := turn_controller.active_unit if turn_controller != null else null
	var cells := turn_controller.request_attack_targets()
	if cells.is_empty():
		print("[COMBAT] attack aborted: no targets in range")
		return
	var occ := _get_occupied_map(null)
	var target: Node = occ[cells[0]]["unit"]
	var atk_hp_before := int(attacker.unit_hp) if attacker != null else -1
	var atk_exp_before := int(attacker.unit_exp) if attacker != null else -1
	var atk_lvl_before := int(attacker.unit_level) if attacker != null else -1
	var tgt_hp_before := int(target.unit_hp) if target != null else -1
	print("[COMBAT] attack start: attacker=%s (%d/%d, Lv.%d, EXP %d) -> target=%s (%d/%d) at %s" % [
		str(attacker.unit_id) if attacker != null else "null",
		atk_hp_before, int(attacker.unit_max_hp) if attacker != null else 0,
		atk_lvl_before, atk_exp_before,
		str(target.unit_id) if target != null else "null",
		tgt_hp_before, int(target.unit_max_hp) if target != null else 0,
		str(cells[0]),
	])
	turn_controller.execute_player_attack(target)
	print("[COMBAT] attack end: attacker HP %d->%d (Lv.%d->%d, EXP %d->%d) | target HP %d->%d | living_enemies=%d | victory=%s | defeat=%s" % [
		atk_hp_before, int(attacker.unit_hp) if attacker != null else -1,
		atk_lvl_before, int(attacker.unit_level) if attacker != null else -1,
		atk_exp_before, int(attacker.unit_exp) if attacker != null else -1,
		tgt_hp_before, int(target.unit_hp) if target != null else -1,
		_count_living_enemies(),
		str(_check_victory()),
		str(_check_defeat()),
	])
	_refresh_attackable_cells(turn_controller.active_unit)
	_update_status_label()
	queue_redraw()

func on_promote_button_pressed() -> void:
	var unit := turn_controller.active_unit
	var rule: Dictionary = _last_action_menu_state.get("promote", {}).get("rule", {})
	var res := PromotionService.apply_promotion(unit, rule, SaveState, true, 6)
	if res.get("ok", false) and unit != null:
		if rule.has("to_class"):
			unit.unit_class_id = str(rule["to_class"])
		if rule.has("to_tier"):
			unit.unit_tier = int(rule["to_tier"])
		_persist_save_state("promote")
	_refresh_and_update_hud(unit)

func on_secret_shop_button_pressed(item_id: String = "", quantity: int = 1) -> void:
	var unit := turn_controller.active_unit
	var secret_state: Dictionary = _last_action_menu_state.get("secret_shop", {})
	var shop: Dictionary = secret_state.get("shop", {})
	if unit == null:
		push_warning("SecretShop: active_unit is null")
		return
	if shop.is_empty():
		push_warning("SecretShop: shop is empty at %s (state=%s)" % [str(unit.unit_grid_pos), str(secret_state)])
		return
	if item_id.is_empty():
		secret_shop_modal.open_shop(unit, shop, SaveState)
		return
	var res := SecretShopService.buy_item(shop, item_id, quantity, str(unit.unit_id), SaveState, chapter_number, unit.unit_grid_pos, 6)
	if res.get("ok", false):
		if not unit.unit_inventory.has(item_id):
			unit.unit_inventory.append(item_id)
		_persist_save_state("secret_shop_buy")
	secret_shop_modal.handle_purchase_result(res)
	_refresh_and_update_hud(unit)

func on_search_button_pressed() -> void:
	var unit := turn_controller.active_unit
	if unit == null:
		return
	if _is_enemy_at(unit.unit_grid_pos):
		push_warning("탐색 차단: 현재 칸 %s 에 적이 있습니다." % str(unit.unit_grid_pos))
		return
	var res := TreasureService.search_or_open_chest(chapter_data, unit.unit_grid_pos, unit, SaveState, true, 6)
	if res.get("ok", false):
		_persist_save_state("search_chest")
	_refresh_and_update_hud(unit)

func _update_status_label() -> void:
	if status_label == null:
		return
	var h := allies[0] if not allies.is_empty() else null
	var e := enemies[0] if not enemies.is_empty() else null
	var clear_count := NewGamePlusService.get_clear_count(SaveState)
	var mode_str := "MOVE" if _is_move_selection_active else "MENU"
	var display_ch := maxi(int(SaveState.chapter) if SaveState != null else 0, chapter_number)
	status_label.text = "[Ch.%d | NG+%d] Turn %d | %s | Gold %d | Enemies %d | Hero HP %d/%d | Enemy HP %d/%d" % [
		display_ch,
		clear_count,
		turn_controller.turn_number,
		mode_str,
		int(SaveState.gold),
		_count_living_enemies(),
		int(h.unit_hp) if h else 0, int(h.unit_max_hp) if h else 0,
		int(e.unit_hp) if e else 0, int(e.unit_max_hp) if e else 0,
	]

func _get_occupied_map(exclude_unit: Variant) -> Dictionary:
	var occ: Dictionary = {}
	for u in allies:
		if u != null and u.unit_hp > 0 and u != exclude_unit:
			occ[u.unit_grid_pos] = {"faction": "ally", "unit": u}
	for u in enemies:
		if u != null and u.unit_hp > 0 and u != exclude_unit:
			occ[u.unit_grid_pos] = {"faction": "enemy", "unit": u}
	return occ

func _check_victory() -> bool:
	for e in enemies:
		if e != null and e.unit_hp > 0:
			return false
	print("[COMBAT] _check_victory() -> true (chapter=%d, save_chapter=%d)" % [chapter_number, int(SaveState.chapter) if SaveState != null else -1])
	return true

func _check_defeat() -> bool:
	for a in allies:
		if a != null and a.unit_id == "unit_vanguard_01" and a.unit_hp <= 0:
			print("[COMBAT] _check_defeat() -> true")
			return true
	return false

func _apply_exp_callback(unit: Node, exp_gain: int) -> int:
	var res := ProgressionSystem.apply_exp(unit, exp_gain, {}, SaveState, null)
	var gained := int(res.get("levels_gained", 0))
	print("[COMBAT] exp callback: unit=%s +%d EXP -> levels_gained=%d (res=%s)" % [
		str(unit.unit_id) if unit != null else "null",
		exp_gain,
		gained,
		str(res),
	])
	return gained

var _runtime_chapter_data: Dictionary = {}
var _runtime_treasure_chests: Array = []

func apply_chapter_runtime_data(_chapter_number: int, runtime_data: Dictionary) -> void:
	_runtime_chapter_data = runtime_data.duplicate(true)
	_runtime_treasure_chests = (runtime_data.get("treasure_chests", []) as Array).duplicate(true)
	chapter_data = _runtime_chapter_data
	if not _runtime_treasure_chests.is_empty():
		chapter_data["treasure_chests"] = _runtime_treasure_chests

func register_treasure_chest(chest: Dictionary) -> void:
	_runtime_treasure_chests.append(chest.duplicate(true))
	chapter_data["treasure_chests"] = _runtime_treasure_chests

func spawn_chapter_unit(unit_entry: Dictionary, is_ally: bool, coords: Vector2i, world_pos: Vector2) -> void:
	var u := DummyUnit.new()
	u.unit_id = str(unit_entry.get("unit_id", "unit_unknown"))
	u.unit_faction = "ally" if is_ally else "enemy"
	u.unit_class_id = str(unit_entry.get("archetype", "vanguard" if is_ally else "soldier"))
	u.unit_grid_pos = coords
	u.position = world_pos
	add_child(u)
	if is_ally:
		allies.append(u)
		if SaveState != null:
			_apply_saved_unit_state(u)
			ProgressionSystem.sync_unit_to_save(u, SaveState)
	else:
		enemies.append(u)

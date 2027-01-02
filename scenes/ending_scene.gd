class_name EndingScene
extends Control

@export var campaign_spec_path: String = "res://data/campaign_spec.json"
@export var title_scene_path: String = "res://scenes/title_scene.tscn"
@export var first_chapter_scene_path: String = "res://scenes/chapter_01.tscn"
@export var fallback_battle_scene_path: String = "res://scenes/battle_scene.tscn"
@export var transition_controller_path: NodePath = NodePath("/root/ChapterTransitionController")
@export var panel_size: Vector2 = Vector2(560, 380)

@onready var panel: PanelContainer = $Panel
@onready var title_label: Label = $Panel/VBox/TitleLabel
@onready var subtitle_label: Label = $Panel/VBox/SubtitleLabel
@onready var relic_list: ItemList = $Panel/VBox/RelicList
@onready var epilogue_label: RichTextLabel = $Panel/VBox/EpilogueLabel
@onready var flag_summary_label: Label = $Panel/VBox/FlagSummaryLabel
@onready var ng_plus_button: Button = $Panel/VBox/NewGamePlusButton
@onready var return_button: Button = $Panel/VBox/ReturnButton

var _campaign_spec: Dictionary = {}
var _ending_result: Dictionary = {}
var _is_starting_ng_plus: bool = false
var _is_returning: bool = false

func _ready() -> void:
	_apply_center_layout()

	if return_button and not return_button.pressed.is_connected(_on_return_pressed):
		return_button.pressed.connect(_on_return_pressed)
	if ng_plus_button and not ng_plus_button.pressed.is_connected(_on_ng_plus_pressed):
		ng_plus_button.pressed.connect(_on_ng_plus_pressed)

	_campaign_spec = _load_campaign_spec(campaign_spec_path)
	_ending_result = _resolve_ending_result()
	_render_ending()

	var save_node: Node = get_node_or_null("/root/SaveState")
	if save_node != null:
		NewGamePlusService.mark_game_cleared(
			save_node,
			str(_ending_result.get("ending_id", "ending_normal")),
			1,
			true
		)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_center_layout()

func _apply_center_layout() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if panel == null:
		return
	var viewport_size := get_viewport_rect().size
	if viewport_size == Vector2.ZERO:
		viewport_size = panel_size
	var target_size := Vector2(
		minf(panel_size.x, maxf(280.0, viewport_size.x - 48.0)),
		minf(panel_size.y, maxf(240.0, viewport_size.y - 48.0))
	)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.size = target_size
	panel.position = (viewport_size - target_size) * 0.5

func _load_campaign_spec(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _resolve_ending_result() -> Dictionary:
	var result: Dictionary = {}

	var ctrl: Node = get_node_or_null(transition_controller_path)
	if ctrl != null and ctrl.has_meta("last_ending_result"):
		var meta_val: Variant = ctrl.get_meta("last_ending_result")
		if typeof(meta_val) == TYPE_DICTIONARY:
			result = (meta_val as Dictionary).duplicate(true)

	var save_node: Node = get_node_or_null("/root/SaveState")
	if result.is_empty() and save_node != null and "active_flags" in save_node:
		for f in save_node.active_flags:
			var s := str(f)
			if s.begins_with("ending_reached:"):
				result = {
					"ending_id": s.trim_prefix("ending_reached:"),
					"priority": 0,
					"matched_relics": [],
				}
				break

	if result.is_empty():
		result = {"ending_id": "ending_normal", "priority": 0, "matched_relics": []}

	var ending_id := str(result.get("ending_id", "ending_normal"))
	var spec_entry := _find_ending_spec(ending_id)
	if not spec_entry.is_empty():
		if not result.has("priority"):
			result["priority"] = int(spec_entry.get("priority", 0))
		if not result.has("matched_relics"):
			result["matched_relics"] = _collect_matched_relics(spec_entry, save_node)

	return result

func _find_ending_spec(ending_id: String) -> Dictionary:
	var endings: Array = _campaign_spec.get("ending_flags", [])
	for entry in endings:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if str(entry.get("id", "")) == ending_id:
			return entry
	return {}

func _collect_matched_relics(spec_entry: Dictionary, save_node: Node) -> Array[String]:
	var matched: Array[String] = []
	var pool: Array = spec_entry.get("relic_pool", [])
	if save_node == null:
		return matched
	var collected: Array = save_node.get("collected_relics") if "collected_relics" in save_node else []
	var flags: Array = save_node.get("active_flags") if "active_flags" in save_node else []
	for raw_id in pool:
		var rel_id := str(raw_id)
		if collected.has(rel_id) or flags.has(rel_id):
			if not matched.has(rel_id):
				matched.append(rel_id)
	return matched

func _render_ending() -> void:
	var ending_id := str(_ending_result.get("ending_id", "ending_normal"))
	var spec_entry := _find_ending_spec(ending_id)

	var title := str(spec_entry.get("title", _default_title(ending_id)))
	var epilogue := str(spec_entry.get("epilogue", _default_epilogue(ending_id)))
	var priority := int(_ending_result.get("priority", spec_entry.get("priority", 0)))

	title_label.text = title
	subtitle_label.text = "코드: %s  |  우선순위: %d" % [ending_id, priority]
	epilogue_label.text = epilogue

	_populate_relics(spec_entry)
	_populate_flag_summary()

func _populate_relics(spec_entry: Dictionary) -> void:
	relic_list.clear()

	var save_node: Node = get_node_or_null("/root/SaveState")
	var collected: Array = []
	if save_node != null and "collected_relics" in save_node:
		collected = save_node.collected_relics

	var matched_set: Dictionary = {}
	for raw_id in _ending_result.get("matched_relics", []):
		matched_set[str(raw_id)] = true
	for raw_id in spec_entry.get("relic_pool", []):
		var rel_id := str(raw_id)
		if collected.has(rel_id):
			matched_set[rel_id] = true

	if collected.is_empty():
		relic_list.add_item("수집한 유물이 없습니다.")
		return

	for raw_relic in collected:
		var relic_id := str(raw_relic)
		var relic_name := _format_relic_name(relic_id)
		var suffix := " [엔딩 조건 반영]" if matched_set.has(relic_id) else ""
		relic_list.add_item("%s%s" % [relic_name, suffix])

func _format_relic_name(relic_id: String) -> String:
	var relics_meta: Dictionary = _campaign_spec.get("relics", {})
	if relics_meta.has(relic_id):
		var entry: Variant = relics_meta[relic_id]
		if typeof(entry) == TYPE_DICTIONARY:
			return str(entry.get("name", relic_id))
		if typeof(entry) == TYPE_STRING and not str(entry).is_empty():
			return str(entry)
	return relic_id

func _populate_flag_summary() -> void:
	if flag_summary_label == null:
		return
	var save_node: Node = get_node_or_null("/root/SaveState")
	if save_node == null or not ("active_flags" in save_node):
		flag_summary_label.text = ""
		return

	var flags: Array[String] = []
	for raw_flag in save_node.active_flags:
		var f := str(raw_flag)
		if f.begins_with("chest_opened:") or f.begins_with("ending_reached:"):
			continue
		flags.append(f)

	if flags.is_empty():
		flag_summary_label.text = "주요 플래그: 없음"
	else:
		flag_summary_label.text = "주요 플래그: %s" % ", ".join(flags)

func _default_title(ending_id: String) -> String:
	match ending_id:
		"ending_true":
			return "진정한 여명"
		_:
			return "여정의 끝"

func _default_epilogue(ending_id: String) -> String:
	match ending_id:
		"ending_true":
			return "모든 기록과 유물이 이어지며 대륙에 평화가 돌아왔습니다."
		_:
			return "여정의 기록이 저장되었습니다."

func _set_buttons_disabled(disabled: bool) -> void:
	if ng_plus_button != null:
		ng_plus_button.disabled = disabled
	if return_button != null:
		return_button.disabled = disabled

func _resolve_ng_plus_target_scene() -> String:
	if not first_chapter_scene_path.is_empty() and ResourceLoader.exists(first_chapter_scene_path):
		return first_chapter_scene_path
	if not fallback_battle_scene_path.is_empty() and ResourceLoader.exists(fallback_battle_scene_path):
		return fallback_battle_scene_path
	return ""

func _dismiss_overlay_if_not_current_scene() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	if tree.current_scene != self:
		visible = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_free()

func _on_ng_plus_pressed() -> void:
	if _is_starting_ng_plus:
		return
	_is_starting_ng_plus = true
	_set_buttons_disabled(true)

	var save_node: Node = get_node_or_null("/root/SaveState")
	if save_node != null:
		NewGamePlusService.start_new_game_plus(
			save_node,
			{"keep_relics": true, "keep_clear_records": true, "starting_gold": 500},
			1,
			true
		)

	var ctrl: Node = get_node_or_null(transition_controller_path)
	if ctrl != null:
		if "_is_transitioning" in ctrl:
			ctrl._is_transitioning = false
		if "_current_chapter" in ctrl:
			ctrl._current_chapter = 1

	var target_path := _resolve_ng_plus_target_scene()
	if target_path.is_empty():
		push_error("NG+ target scene not found: %s / %s" % [first_chapter_scene_path, fallback_battle_scene_path])
		_set_buttons_disabled(false)
		_is_starting_ng_plus = false
		return

	if not is_inside_tree():
		return
	var err := get_tree().change_scene_to_file(target_path)
	if err != OK:
		push_error("NG+ change_scene_to_file failed (%d): %s" % [err, target_path])
		_set_buttons_disabled(false)
		_is_starting_ng_plus = false
		return

	_dismiss_overlay_if_not_current_scene()

func _on_return_pressed() -> void:
	if _is_returning:
		return
	_is_returning = true
	_set_buttons_disabled(true)

	var ctrl: Node = get_node_or_null(transition_controller_path)
	if ctrl != null and "_is_transitioning" in ctrl:
		ctrl._is_transitioning = false

	if not is_inside_tree():
		return
	if not title_scene_path.is_empty() and ResourceLoader.exists(title_scene_path):
		var err := get_tree().change_scene_to_file(title_scene_path)
		if err != OK:
			push_error("Return change_scene_to_file failed (%d): %s" % [err, title_scene_path])
			_set_buttons_disabled(false)
			_is_returning = false
		else:
			_dismiss_overlay_if_not_current_scene()
	else:
		push_warning("Title scene not found: %s" % title_scene_path)
		_set_buttons_disabled(false)
		_is_returning = false

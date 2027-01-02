class_name TitleScene
extends Control

@export var battle_scene_path: String = "res://scenes/battle_scene.tscn"
@export var chapter_02_scene_path: String = "res://scenes/chapter_02.tscn"
@export var transition_controller_path: NodePath = NodePath("/root/ChapterTransitionController")
@export var save_slot_index: int = 1
@export var panel_size: Vector2 = Vector2(520, 360)

@onready var panel: PanelContainer = $Panel
@onready var status_label: Label = $Panel/VBox/StatusLabel
@onready var new_game_button: Button = $Panel/VBox/NewGameButton
@onready var continue_button: Button = $Panel/VBox/ContinueButton
@onready var ng_plus_button: Button = $Panel/VBox/NgPlusButton
@onready var quit_button: Button = $Panel/VBox/QuitButton

var _is_busy: bool = false

func _ready() -> void:
	_apply_center_layout()

	if new_game_button and not new_game_button.pressed.is_connected(_on_new_game_pressed):
		new_game_button.pressed.connect(_on_new_game_pressed)
	if continue_button and not continue_button.pressed.is_connected(_on_continue_pressed):
		continue_button.pressed.connect(_on_continue_pressed)
	if ng_plus_button and not ng_plus_button.pressed.is_connected(_on_ng_plus_pressed):
		ng_plus_button.pressed.connect(_on_ng_plus_pressed)
	if quit_button and not quit_button.pressed.is_connected(_on_quit_pressed):
		quit_button.pressed.connect(_on_quit_pressed)

	_refresh_save_summary()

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

func _get_save_node() -> Node:
	return get_node_or_null("/root/SaveState")

func _has_saved_progress(save_node: Node) -> bool:
	if save_node == null:
		return false
	if NewGamePlusService.get_clear_count(save_node) > 0:
		return true
	if "chapter" in save_node and int(save_node.chapter) > 1:
		return true
	if "turn_number" in save_node and int(save_node.turn_number) > 1:
		return true
	var path := "user://save_slot_%02d.json" % save_slot_index
	return FileAccess.file_exists(path)

func _can_start_ng_plus(save_node: Node) -> bool:
	if save_node == null:
		return false
	if "game_cleared" in save_node and bool(save_node.game_cleared):
		return true
	if NewGamePlusService.get_clear_count(save_node) > 0:
		return true
	return false

func _refresh_save_summary() -> void:
	var save_node := _get_save_node()
	if save_node == null:
		status_label.text = "세이브 상태 없음 | 1장 새 게임 가능"
		continue_button.disabled = true
		ng_plus_button.disabled = true
		return

	var ch := int(save_node.chapter) if "chapter" in save_node else 1
	var gold := int(save_node.gold) if "gold" in save_node else 0
	var clears := NewGamePlusService.get_clear_count(save_node)
	var relics_count := 0
	if "collected_relics" in save_node and typeof(save_node.collected_relics) == TYPE_ARRAY:
		relics_count = save_node.collected_relics.size()

	status_label.text = "슬롯 %d | 챕터 %d | 골드 %d | 유물 %d | 클리어 %d회" % [
		save_slot_index, ch, gold, relics_count, clears
	]
	continue_button.disabled = not _has_saved_progress(save_node)
	ng_plus_button.disabled = not _can_start_ng_plus(save_node)

func _reset_transition_controller(chapter_num: int) -> void:
	var ctrl := get_node_or_null(transition_controller_path)
	if ctrl != null:
		if "_is_transitioning" in ctrl:
			ctrl._is_transitioning = false
		if "_current_chapter" in ctrl:
			ctrl._current_chapter = chapter_num

func _set_buttons_disabled(disabled: bool) -> void:
	new_game_button.disabled = disabled
	continue_button.disabled = disabled
	ng_plus_button.disabled = disabled
	quit_button.disabled = disabled

func _go_to_scene(path: String) -> void:
	if not is_inside_tree():
		return
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("Target scene not found: %s" % path)
		_is_busy = false
		_refresh_save_summary()
		return
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Failed to load scene (%d): %s" % [err, path])
		_is_busy = false
		_refresh_save_summary()

func _on_new_game_pressed() -> void:
	if _is_busy:
		return
	_is_busy = true
	_set_buttons_disabled(true)

	var save_node := _get_save_node()
	if save_node != null:
		if save_node.has_method("reset_new_game"):
			save_node.reset_new_game(save_slot_index)
		else:
			if "chapter" in save_node:
				save_node.chapter = 1
			if "turn_number" in save_node:
				save_node.turn_number = 1
			if save_node.has_method("mark_dirty"):
				save_node.mark_dirty()

	_reset_transition_controller(1)
	_go_to_scene(battle_scene_path)

func _on_continue_pressed() -> void:
	if _is_busy:
		return
	_is_busy = true
	_set_buttons_disabled(true)

	var save_node := _get_save_node()
	if save_node != null and save_node.has_method("load_slot"):
		save_node.load_slot(save_slot_index)

	var ch := int(save_node.chapter) if (save_node != null and "chapter" in save_node) else 1
	_reset_transition_controller(ch)

	var target := battle_scene_path
	if ch >= 2 and ResourceLoader.exists(chapter_02_scene_path):
		target = chapter_02_scene_path
	_go_to_scene(target)

func _on_ng_plus_pressed() -> void:
	if _is_busy:
		return
	_is_busy = true
	_set_buttons_disabled(true)

	var save_node := _get_save_node()
	if save_node != null:
		NewGamePlusService.start_new_game_plus(
			save_node,
			{"keep_relics": true, "keep_clear_records": true, "starting_gold": 500},
			save_slot_index,
			true
		)

	_reset_transition_controller(1)
	_go_to_scene(battle_scene_path)

func _on_quit_pressed() -> void:
	if _is_busy or not is_inside_tree():
		return
	get_tree().quit()

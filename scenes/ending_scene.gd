class_name EndingScene
extends Control

const NgPlusRestartHelperScript := preload("res://scripts/ng_plus_restart_helper.gd")

@onready var ng_plus_button: Button = get_node_or_null("Panel/VBox/Actions/NewGamePlusButton")
@onready var replay_ch2_button: Button = get_node_or_null("Panel/VBox/Actions/ReplayChapter2Button")
@onready var title_button: Button = get_node_or_null("Panel/VBox/Actions/TitleButton")
@onready var status_label: Label = get_node_or_null("Panel/VBox/StatusLabel")

func _ready() -> void:
	if get_parent() is CanvasLayer:
		(get_parent() as CanvasLayer).layer = 200
	z_index = 200
	mouse_filter = Control.MOUSE_FILTER_STOP
	if ng_plus_button == null:
		ng_plus_button = find_child("NewGamePlusButton", true, false) as Button
	if replay_ch2_button == null:
		replay_ch2_button = find_child("ReplayChapter2Button", true, false) as Button
	if title_button == null:
		title_button = find_child("TitleButton", true, false) as Button
	if ng_plus_button and not ng_plus_button.pressed.is_connected(_on_ng_plus_pressed):
		ng_plus_button.pressed.connect(_on_ng_plus_pressed)
	if replay_ch2_button and not replay_ch2_button.pressed.is_connected(_on_replay_ch2_pressed):
		replay_ch2_button.pressed.connect(_on_replay_ch2_pressed)
	if title_button and not title_button.pressed.is_connected(_on_title_pressed):
		title_button.pressed.connect(_on_title_pressed)
	print("[ENDING] ready ng_plus=%s replay_ch2=%s title=%s" % [str(ng_plus_button != null), str(replay_ch2_button != null), str(title_button != null)])

func _find_save_state() -> Node:
	var s := get_node_or_null("/root/SaveState")
	if s != null:
		return s
	if Engine.has_singleton("SaveState"):
		return Engine.get_singleton("SaveState") as Node
	return null

func _set_status(msg: String) -> void:
	push_warning("[ENDING] " + msg)
	if status_label != null:
		status_label.text = msg
		status_label.visible = true

func _on_ng_plus_pressed() -> void:
	print("[ENDING] NG+ button pressed -> Ch.1 battle")
	var save_state := _find_save_state()
	if save_state == null:
		_set_status("SaveState 오토로드를 찾지 못했습니다.")
	NgPlusRestartHelperScript.apply_ng_plus_restart(get_tree(), save_state, self, 1)

func _on_replay_ch2_pressed() -> void:
	print("[ENDING] Replay Ch.2 button pressed -> Ch.2 battle")
	var save_state := _find_save_state()
	if save_state == null:
		_set_status("SaveState 오토로드를 찾지 못했습니다.")
	NgPlusRestartHelperScript.apply_chapter_replay(get_tree(), save_state, 2, self)

func _on_title_pressed() -> void:
	print("[ENDING] Title button pressed")
	var tree := get_tree()
	if tree == null:
		return
	for candidate in ["res://scenes/title_scene.tscn", "res://scenes/main_menu.tscn", "res://scenes/chapter_01.tscn"]:
		if ResourceLoader.exists(candidate):
			_close_self()
			tree.change_scene_to_file(candidate)
			return
	_set_status("타이틀 씬을 찾지 못했습니다.")

func _close_self() -> void:
	visible = false
	if get_parent() is CanvasLayer:
		(get_parent() as CanvasLayer).visible = false
	queue_free()

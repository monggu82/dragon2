class_name NgPlusRestartHelper
extends Node

# Helper for separating New Game+ (Chapter 1 campaign reset) from Chapter Replay (no clear_count increment).
static func apply_ng_plus_restart(tree: SceneTree, save_state: Node, modal_node: Node = null, target_chapter: int = 1) -> void:
	_close_modal(modal_node)
	if save_state != null:
		if save_state.has_meta("_ending_marked_this_visit"):
			save_state.remove_meta("_ending_marked_this_visit")
		NewGamePlusService.start_new_game_plus(
			save_state,
			{
				"keep_relics": true,
				"keep_clear_records": true,
				"keep_gold": true,
				"keep_shop_stock": false,
				"keep_units": false,
			},
			1,
			true
		)
		if target_chapter != 1 and "chapter" in save_state:
			save_state.chapter = target_chapter
			if save_state.has_method("save_slot"):
				save_state.save_slot(1, true)
	_navigate_to_chapter_battle(tree, target_chapter)

static func apply_chapter_replay(tree: SceneTree, save_state: Node, target_chapter: int, modal_node: Node = null) -> void:
	_close_modal(modal_node)
	if save_state != null:
		if save_state.has_meta("_ending_marked_this_visit"):
			save_state.remove_meta("_ending_marked_this_visit")
		save_state.set_meta("_suppress_clear_count_once", true)
		NewGamePlusService.replay_chapter(save_state, target_chapter, 1, true)
	_navigate_to_chapter_battle(tree, target_chapter)

static func _close_modal(modal_node: Node) -> void:
	if modal_node != null and is_instance_valid(modal_node):
		if modal_node is CanvasItem:
			(modal_node as CanvasItem).visible = false
		if modal_node is CanvasLayer:
			(modal_node as CanvasLayer).visible = false
		modal_node.queue_free()

static func _navigate_to_chapter_battle(tree: SceneTree, chapter_number: int) -> void:
	if tree == null:
		return
	var candidates := [
		"res://scenes/chapter_%02d_battle.tscn" % chapter_number,
		"res://scenes/battle_scene.tscn",
		"res://scenes/chapter_%02d.tscn" % chapter_number,
	]
	for path in candidates:
		if ResourceLoader.exists(path):
			tree.change_scene_to_file(path)
			return
	tree.reload_current_scene()

extends Node

# Helper for wiring NG+ start buttons to close ending overlays and reload Chapter 1 cleanly.
static func apply_ng_plus_restart(tree: SceneTree, save_state: Node, modal_node: Node = null, target_chapter: int = 1) -> void:
	if modal_node != null and is_instance_valid(modal_node):
		if modal_node is CanvasItem:
			(modal_node as CanvasItem).visible = false
		if modal_node is CanvasLayer:
			(modal_node as CanvasLayer).visible = false
		modal_node.queue_free()
	if save_state != null and "chapter" in save_state:
		save_state.chapter = target_chapter
		if save_state.has_method("mark_dirty"):
			save_state.mark_dirty()
		if save_state.has_method("save_slot"):
			save_state.save_slot(1, true)
	if tree == null:
		return
	var dedicated := "res://scenes/chapter_%02d.tscn" % target_chapter
	if ResourceLoader.exists(dedicated):
		tree.change_scene_to_file(dedicated)
	else:
		tree.reload_current_scene()

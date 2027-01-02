extends Node

signal transition_started(target_scene_path: String, mode: String, ending_id: String)
signal transition_failed(reason: String)

@export var chapter_scene_template: String = "res://scenes/chapter_%02d.tscn"
@export var fallback_battle_scene_path: String = "res://scenes/battle_scene.tscn"
@export var ending_scene_path: String = "res://scenes/ending_scene.tscn"
@export var defeat_scene_path: String = "res://scenes/game_over_scene.tscn"
@export var auto_save_on_victory: bool = true
@export var save_slot_on_victory: int = 1

var _campaign_spec: Dictionary = {}
var _current_chapter: int = 1
var _save_state: Node = null
var _is_transitioning: bool = false
var _transition_target_chapter: int = 0
var _transition_mode: String = ""

func bind(turn_controller: TurnController, campaign_spec: Dictionary, current_chapter: int, save_state: Node) -> void:
	_campaign_spec = campaign_spec
	var incoming_ch := maxi(1, int(current_chapter))
	# Prevent a stale/fallback bind(1) from clobbering an active chapter 2+ transition.
	if _current_chapter > incoming_ch and _transition_mode == "next_chapter":
		if save_state != null and "chapter" in save_state and int(save_state.chapter) >= _current_chapter:
			incoming_ch = _current_chapter
	_current_chapter = incoming_ch
	_save_state = save_state
	_is_transitioning = false
	_transition_target_chapter = 0
	_transition_mode = ""

	if turn_controller != null and not turn_controller.chapter_finished.is_connected(on_chapter_finished):
		turn_controller.chapter_finished.connect(on_chapter_finished)

func on_chapter_finished(victory: bool, _reason: String) -> void:
	var total_ch := int(_campaign_spec.get("total_chapters", _current_chapter))
	print("[TRANSITION] chapter_finished victory=%s reason=%s cur=%d total=%d transitioning=%s" % [
		str(victory), _reason, _current_chapter, total_ch, str(_is_transitioning)
	])
	if _is_transitioning:
		return
	_is_transitioning = true

	if not victory:
		_transition_mode = "defeat"
		_go_to_scene(defeat_scene_path, "defeat", "")
		return

	var total_chapters := int(_campaign_spec.get("total_chapters", _current_chapter))
	if _current_chapter < total_chapters:
		var next_chapter := _current_chapter + 1
		_transition_target_chapter = next_chapter
		_transition_mode = "next_chapter"
		if _save_state != null:
			var existing_ch := int(_save_state.chapter) if ("chapter" in _save_state) else 0
			_save_state.chapter = maxi(existing_ch, next_chapter)
			_save_state.turn_number = 1
			if _save_state.has_method("mark_dirty"):
				_save_state.mark_dirty()
			_save_if_enabled()

		var next_path := chapter_scene_template % next_chapter
		_go_to_scene(next_path, "next_chapter", "")
		return

	_transition_mode = "ending"
	var ending_result := resolve_ending(_campaign_spec, _save_state)
	var ending_id := str(ending_result.get("ending_id", "ending_normal"))

	if _save_state != null:
		_save_state.turn_number = 1
		var replay_guard := _save_state.has_meta("_suppress_clear_count_once") and bool(_save_state.get_meta("_suppress_clear_count_once"))
		var already_marked := _save_state.has_meta("_ending_marked_this_visit") and bool(_save_state.get_meta("_ending_marked_this_visit"))
		if replay_guard:
			_save_state.remove_meta("_suppress_clear_count_once")
			if _save_state.has_meta("_ending_marked_this_visit"):
				_save_state.remove_meta("_ending_marked_this_visit")
		elif not already_marked:
			_save_state.set_meta("_ending_marked_this_visit", true)
			NewGamePlusService.mark_game_cleared(
				_save_state,
				ending_id,
				save_slot_on_victory,
				auto_save_on_victory
			)

	var target_ending_scene := str(ending_result.get("scene_path", ending_scene_path))
	if target_ending_scene.is_empty():
		target_ending_scene = ending_scene_path

	set_meta("last_ending_result", ending_result)
	_go_to_scene(target_ending_scene, "ending", ending_id)

func _save_if_enabled() -> void:
	if not auto_save_on_victory or _save_state == null:
		return
	if _transition_mode == "next_chapter" and _transition_target_chapter > 0 and "chapter" in _save_state:
		_save_state.chapter = maxi(int(_save_state.chapter), _transition_target_chapter)
	if _save_state.has_method("save_slot"):
		_save_state.save_slot(save_slot_on_victory, true)

static func resolve_ending(campaign_spec: Dictionary, save_state: Node) -> Dictionary:
	var endings: Array = campaign_spec.get("ending_flags", [])
	var flag_set: Dictionary = {}
	var relic_set: Dictionary = {}

	if save_state != null:
		var flags_val: Variant = save_state.get("active_flags")
		if typeof(flags_val) == TYPE_ARRAY:
			for f in flags_val:
				flag_set[str(f)] = true

		var relics_val: Variant = save_state.get("collected_relics")
		if typeof(relics_val) == TYPE_ARRAY:
			for r in relics_val:
				var rel_id := str(r)
				relic_set[rel_id] = true
				flag_set[rel_id] = true

	var candidates: Array[Dictionary] = []
	for entry in endings:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var ending: Dictionary = entry
		if not _matches_ending_conditions(ending, flag_set, relic_set):
			continue
		candidates.append(ending)

	if candidates.is_empty():
		return {
			"ending_id": "ending_normal",
			"priority": 0,
			"matched_relics": relic_set.keys(),
			"scene_path": "",
		}

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("priority", 0)) > int(b.get("priority", 0))
	)

	var chosen: Dictionary = candidates[0]
	var relic_pool: Array = chosen.get("relic_pool", [])
	var matched_relics: Array[String] = []
	for rel in relic_pool:
		var rel_id := str(rel)
		if relic_set.has(rel_id) or flag_set.has(rel_id):
			matched_relics.append(rel_id)

	return {
		"ending_id": str(chosen.get("id", "ending_normal")),
		"priority": int(chosen.get("priority", 0)),
		"matched_relics": matched_relics,
		"scene_path": str(chosen.get("scene_path", "")),
		"reason": "matched_ending_rule",
	}

static func _matches_ending_conditions(ending: Dictionary, flag_set: Dictionary, relic_set: Dictionary) -> bool:
	for req_flag in ending.get("required_flags", []):
		if not flag_set.has(str(req_flag)):
			return false

	for forbidden_flag in ending.get("forbidden_flags", []):
		if flag_set.has(str(forbidden_flag)):
			return false

	var relic_pool: Array = ending.get("relic_pool", [])
	var min_relics := int(ending.get("min_relics", 0))
	if min_relics > 0:
		var count := 0
		for rel in relic_pool:
			var rel_id := str(rel)
			if relic_set.has(rel_id) or flag_set.has(rel_id):
				count += 1
		if count < min_relics:
			return false

	return true

func _resolve_fallback_scene(mode: String) -> String:
	var candidates: Array[String] = []
	if mode == "defeat":
		candidates = [
			"res://scenes/title_scene.tscn",
			fallback_battle_scene_path,
			ending_scene_path,
		]
	elif mode == "next_chapter":
		candidates = [
			fallback_battle_scene_path,
			ending_scene_path,
			"res://scenes/title_scene.tscn",
		]
	else:
		candidates = [
			ending_scene_path,
			fallback_battle_scene_path,
			"res://scenes/title_scene.tscn",
		]
	for path in candidates:
		if not path.is_empty() and ResourceLoader.exists(path):
			return path
	return ""

func _go_to_scene(scene_path: String, mode: String, ending_id: String) -> void:
	var resolved_path := scene_path
	if resolved_path.is_empty() or not ResourceLoader.exists(resolved_path):
		var fallback_path := _resolve_fallback_scene(mode)
		if fallback_path.is_empty():
			_is_transitioning = false
			_transition_target_chapter = 0
			_transition_mode = ""
			transition_failed.emit("missing_scene:" + scene_path)
			push_error("Target scene not found: " + scene_path)
			return
		push_warning("Target scene missing (%s), falling back to %s" % [scene_path, fallback_path])
		resolved_path = fallback_path

	print("[CH_FLOW] transition_started path=%s mode=%s ending=%s cur_ch=%d" % [
		resolved_path, mode, ending_id, _current_chapter
	])
	transition_started.emit(resolved_path, mode, ending_id)
	var tree := get_tree()
	if tree == null:
		_is_transitioning = false
		_transition_target_chapter = 0
		_transition_mode = ""
		transition_failed.emit("missing_scene_tree")
		return
	var err := tree.change_scene_to_file(resolved_path)
	if err != OK:
		_is_transitioning = false
		_transition_target_chapter = 0
		_transition_mode = ""
		transition_failed.emit("change_scene_error:%d" % err)

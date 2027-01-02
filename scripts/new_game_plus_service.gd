class_name NewGamePlusService
extends RefCounted

const CLEAR_FLAG_PREFIX := "game_cleared"
const CLEAR_COUNT_PREFIX := "clear_count:"
const ENDING_FLAG_PREFIX := "ending_reached:"
const SESSION_FLAG_PREFIXES := [
	"secret_shop_unlocked:",
	"chest_opened:",
	"hidden_found:",
]

static func mark_game_cleared(save_state: Node, ending_id: String, slot: int = 1, auto_save: bool = true) -> Dictionary:
	if save_state == null:
		return {"ok": false, "reason": "missing_save_state"}
	var clean_ending := ending_id if not ending_id.is_empty() else "ending_normal"
	var next_count := get_clear_count(save_state) + 1
	_replace_clear_count_flag(save_state, next_count)
	save_state.add_flag(CLEAR_FLAG_PREFIX)
	save_state.add_flag(ENDING_FLAG_PREFIX + clean_ending)
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	if auto_save and save_state.has_method("save_slot"):
		save_state.save_slot(slot, true)
	return {"ok": true, "clear_count": next_count, "ending_id": clean_ending}

static func get_clear_count(save_state: Node) -> int:
	if save_state == null or not ("active_flags" in save_state):
		return 0
	for raw_flag in save_state.active_flags:
		var s := str(raw_flag)
		if s.begins_with(CLEAR_COUNT_PREFIX):
			return int(s.trim_prefix(CLEAR_COUNT_PREFIX))
	return 1 if save_state.has_flag(CLEAR_FLAG_PREFIX) else 0

static func is_session_flag(flag_name: String) -> bool:
	for prefix in SESSION_FLAG_PREFIXES:
		if flag_name.begins_with(prefix):
			return true
	return false

static func start_new_game_plus(save_state: Node, options: Dictionary = {}, target_slot: int = 1, save_immediately: bool = true) -> Dictionary:
	if save_state == null:
		return {"ok": false, "reason": "missing_save_state"}
	var keep_relics := bool(options.get("keep_relics", true))
	var keep_clear_records := bool(options.get("keep_clear_records", true))
	var keep_gold := bool(options.get("keep_gold", true))
	var keep_shop_stock := bool(options.get("keep_shop_stock", false))
	var keep_units := bool(options.get("keep_units", false))
	var starting_gold := int(options.get("starting_gold", 500))
	var current_gold := int(save_state.gold) if ("gold" in save_state) else 0
	var retained_flags: Array[String] = []
	var retained_relics: Array[String] = []

	if keep_clear_records and "active_flags" in save_state:
		for raw_flag in save_state.active_flags:
			var f := str(raw_flag)
			if is_session_flag(f):
				continue
			if f == CLEAR_FLAG_PREFIX or f.begins_with(CLEAR_COUNT_PREFIX) or f.begins_with(ENDING_FLAG_PREFIX):
				if not retained_flags.has(f):
					retained_flags.append(f)

	if keep_relics and "collected_relics" in save_state:
		for raw_relic in save_state.collected_relics:
			var rel_id := str(raw_relic)
			if not rel_id.is_empty() and not retained_relics.has(rel_id):
				retained_relics.append(rel_id)
			if not retained_flags.has(rel_id):
				retained_flags.append(rel_id)

	save_state.chapter = 1
	save_state.turn_number = 1
	save_state.active_flags = retained_flags
	save_state.collected_relics = retained_relics
	if keep_gold:
		save_state.gold = maxi(current_gold, starting_gold)
	else:
		save_state.gold = maxi(0, starting_gold)
	if not keep_shop_stock and "secret_shop_stock" in save_state:
		save_state.secret_shop_stock = {}
	if not keep_units and "units" in save_state:
		save_state.units = {}
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	if save_immediately and save_state.has_method("save_slot"):
		save_state.save_slot(target_slot, true)
	return {
		"ok": true,
		"mode": "new_game_plus",
		"chapter": 1,
		"clear_count": get_clear_count(save_state),
		"kept_relics": retained_relics.size(),
		"kept_flags": retained_flags.size(),
		"gold": save_state.gold,
	}

static func replay_chapter(save_state: Node, chapter_number: int, target_slot: int = 1, save_immediately: bool = true) -> Dictionary:
	if save_state == null:
		return {"ok": false, "reason": "missing_save_state"}
	var target_ch := maxi(1, chapter_number)
	if "active_flags" in save_state:
		var filtered: Array[String] = []
		for raw_flag in save_state.active_flags:
			var f := str(raw_flag)
			if not is_session_flag(f) and not filtered.has(f):
				filtered.append(f)
		save_state.active_flags = filtered
	if "secret_shop_stock" in save_state:
		save_state.secret_shop_stock = {}
	save_state.chapter = target_ch
	save_state.turn_number = 1
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	if save_immediately and save_state.has_method("save_slot"):
		save_state.save_slot(target_slot, true)
	var current_clear := get_clear_count(save_state)
	if current_clear > 0:
		_replace_clear_count_flag(save_state, current_clear)
	return {
		"ok": true,
		"mode": "chapter_replay",
		"chapter": target_ch,
		"clear_count": current_clear,
	}

static func has_chapter_cleared(save_state: Node, chapter_number: int) -> bool:
	if save_state == null:
		return false
	var key := "chapter_%02d_cleared" % maxi(1, chapter_number)
	if save_state.has_method("has_flag"):
		return bool(save_state.has_flag(key))
	if "active_flags" in save_state:
		return save_state.active_flags.has(key)
	return false

static func _replace_clear_count_flag(save_state: Node, new_count: int) -> void:
	if not ("active_flags" in save_state):
		return
	var next_flags: Array[String] = []
	for raw_flag in save_state.active_flags:
		var s := str(raw_flag)
		if not s.begins_with(CLEAR_COUNT_PREFIX):
			next_flags.append(s)
	next_flags.append(CLEAR_COUNT_PREFIX + str(maxi(1, new_count)))
	save_state.active_flags = next_flags

extends Node
class_name NewGamePlusCarryoverGuard

# Reference guard for NewGamePlusService.start_new_game_plus(save_state, slot_index, carry_gold, carry_relics)
# 1. Increment clear_count once per NG+ start (do not double-increment in mark_game_cleared + start).
# 2. Preserve carry_gold (e.g. clamped/retained gold) and collected_relics / active_flags before saving.
# 3. Set chapter = 1 and turn_number = 1 only AFTER carry-over fields are copied.
# 4. Call save_slot(slot_index, true) once.

static func apply_carryover(save_state: Node, carried_gold: int, carried_relics: Array, carried_flags: Array = []) -> void:
	if save_state == null:
		return
	if "gold" in save_state:
		save_state.gold = maxi(int(save_state.gold), int(carried_gold))
	if "collected_relics" in save_state:
		var merged: Array = []
		if typeof(save_state.collected_relics) == TYPE_ARRAY:
			merged.append_array(save_state.collected_relics)
		for r in carried_relics:
			if not merged.has(r):
				merged.append(r)
		save_state.collected_relics = merged
	if "active_flags" in save_state and typeof(save_state.active_flags) == TYPE_ARRAY:
		for f in carried_flags:
			if not save_state.active_flags.has(f):
				save_state.active_flags.append(f)
	if "chapter" in save_state:
		save_state.chapter = 1
	if "turn_number" in save_state:
		save_state.turn_number = 1
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()

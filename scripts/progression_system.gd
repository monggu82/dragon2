class_name ProgressionSystem
extends RefCounted

static func sync_unit_to_save(unit_node: Node, save_state: Node) -> void:
	if unit_node == null or save_state == null:
		return
	var unit_id := str(unit_node.unit_id)
	var units_map: Dictionary = save_state.get("units")
	units_map[unit_id] = {
		"level": int(unit_node.unit_level),
		"exp": int(unit_node.unit_exp) if "unit_exp" in unit_node else 0,
		"class_id": str(unit_node.unit_class_id) if "unit_class_id" in unit_node else "vanguard",
		"tier": int(unit_node.unit_tier) if "unit_tier" in unit_node else 0,
		"hp": int(unit_node.unit_hp),
		"max_hp": int(unit_node.unit_max_hp),
		"atk": int(unit_node.unit_atk),
		"def": int(unit_node.unit_def),
		"spd": int(unit_node.unit_spd),
		"mov": int(unit_node.unit_mov),
		"inventory": (unit_node.unit_inventory as Array).duplicate() if "unit_inventory" in unit_node else [],
	}
	save_state.units = units_map
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()

static func apply_exp(unit_node: Node, exp_gain: int, _growth: Dictionary = {}, save_state: Node = null, _rng: Variant = null) -> Dictionary:
	if unit_node == null:
		return {"levels_gained": 0}
	var levels_gained := 0
	var cur_exp := (int(unit_node.unit_exp) if "unit_exp" in unit_node else 0) + maxi(0, exp_gain)
	while cur_exp >= 100:
		cur_exp -= 100
		unit_node.unit_level = int(unit_node.unit_level) + 1
		unit_node.unit_max_hp = int(unit_node.unit_max_hp) + 2
		unit_node.unit_hp = int(unit_node.unit_hp) + 2
		unit_node.unit_atk = int(unit_node.unit_atk) + 1
		unit_node.unit_def = int(unit_node.unit_def) + 1
		levels_gained += 1
	if "unit_exp" in unit_node:
		unit_node.unit_exp = cur_exp
	if save_state != null:
		sync_unit_to_save(unit_node, save_state)
	return {"levels_gained": levels_gained, "exp": cur_exp}

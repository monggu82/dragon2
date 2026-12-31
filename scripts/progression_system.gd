class_name ProgressionSystem
extends RefCounted

static func sync_unit_to_save(unit_node: Node, save_state: Node) -> void:
	if unit_node == null or save_state == null:
		return
	var unit_id := str(unit_node.unit_id)
	var units_map: Dictionary = save_state.get("units")
	units_map[unit_id] = {
		"level": int(unit_node.level),
		"exp": int(unit_node.exp) if "exp" in unit_node else 0,
		"class_id": str(unit_node.class_id) if "class_id" in unit_node else "vanguard",
		"tier": int(unit_node.tier) if "tier" in unit_node else 0,
		"hp": int(unit_node.hp),
		"max_hp": int(unit_node.max_hp),
		"atk": int(unit_node.atk),
		"def": int(unit_node.def),
		"spd": int(unit_node.spd),
		"mov": int(unit_node.mov),
		"inventory": (unit_node.inventory as Array).duplicate() if "inventory" in unit_node else [],
	}
	save_state.units = units_map
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()

static func apply_exp(unit_node: Node, exp_gain: int, _growth: Dictionary = {}, save_state: Node = null, _rng: Variant = null) -> Dictionary:
	if unit_node == null:
		return {"levels_gained": 0}
	var levels_gained := 0
	var cur_exp := (int(unit_node.exp) if "exp" in unit_node else 0) + maxi(0, exp_gain)
	while cur_exp >= 100:
		cur_exp -= 100
		unit_node.level = int(unit_node.level) + 1
		unit_node.max_hp = int(unit_node.max_hp) + 2
		unit_node.hp = int(unit_node.hp) + 2
		unit_node.atk = int(unit_node.atk) + 1
		unit_node.def = int(unit_node.def) + 1
		levels_gained += 1
	if "exp" in unit_node:
		unit_node.exp = cur_exp
	if save_state != null:
		sync_unit_to_save(unit_node, save_state)
	return {"levels_gained": levels_gained, "exp": cur_exp}

class_name PromotionService
extends RefCounted

const DEFAULT_MAX_INVENTORY := 6

static func can_promote(unit: Dictionary, rule: Dictionary) -> Dictionary:
	var reasons: Array[String] = []
	if unit.is_empty() or rule.is_empty():
		return {"ok": false, "reasons": ["invalid_input"]}
	var unit_id := str(unit.get("id", unit.get("unit_id", "")))
	var allowed_ids: Array = rule.get("allowed_unit_ids", [])
	if not allowed_ids.is_empty() and not allowed_ids.has(unit_id):
		reasons.append("unit_not_allowed")
	if str(unit.get("class_id", unit.get("base_class", ""))) != str(rule.get("from_class", "")):
		reasons.append("class_mismatch")
	if int(unit.get("level", 0)) < int(rule.get("min_level", 1)):
		reasons.append("level_too_low")
	var inventory: Array = unit.get("inventory", [])
	var missing: Array[String] = []
	for req_item in rule.get("required_items", []):
		if not inventory.has(str(req_item)):
			missing.append(str(req_item))
	if not missing.is_empty():
		reasons.append("missing_items:" + ",".join(missing))
	return {"ok": reasons.is_empty(), "reasons": reasons}

static func apply_promotion(unit_node: Node, rule: Dictionary, save_state: Node = null, consume_items: bool = true, max_inventory: int = DEFAULT_MAX_INVENTORY) -> Dictionary:
	if unit_node == null or rule.is_empty():
		return {"ok": false, "reasons": ["invalid_target"]}
	var unit_id := str(unit_node.unit_id)
	var current_inv: Array = (unit_node.unit_inventory as Array).duplicate()
	var check := can_promote({
		"id": unit_id,
		"unit_id": unit_id,
		"class_id": str(unit_node.unit_class_id) if "unit_class_id" in unit_node else "",
		"level": int(unit_node.unit_level),
		"inventory": current_inv,
	}, rule)
	if not bool(check.get("ok", false)):
		return {"ok": false, "reasons": check.get("reasons", [])}
	var next_inv: Array = current_inv.duplicate()
	var consumed_items: Array[String] = []
	if consume_items:
		for req_item in rule.get("required_items", []):
			var idx := next_inv.find(str(req_item))
			if idx == -1:
				return {"ok": false, "reasons": ["missing_items:" + str(req_item)]}
			next_inv.remove_at(idx)
			consumed_items.append(str(req_item))
	var granted_items: Array[String] = []
	for grant_item in rule.get("granted_items", []):
		granted_items.append(str(grant_item))
	if next_inv.size() + granted_items.size() > max_inventory:
		return {"ok": false, "reasons": ["inventory_full"], "capacity": max_inventory}
	for g in granted_items:
		next_inv.append(g)
	var delta: Dictionary = rule.get("stat_delta", {})
	var old_class := str(unit_node.unit_class_id) if "unit_class_id" in unit_node else ""
	var new_class := str(rule.get("to_class", old_class))
	var new_tier := int(rule.get("to_tier", (int(unit_node.unit_tier) if "unit_tier" in unit_node else 0) + 1))
	var prev_max_hp := int(unit_node.unit_max_hp)
	var prev_hp := int(unit_node.unit_hp)
	var next_max_hp := maxi(1, prev_max_hp + int(delta.get("hp", 0)))
	unit_node.unit_class_id = new_class
	if "unit_tier" in unit_node:
		unit_node.unit_tier = new_tier
	unit_node.unit_max_hp = next_max_hp
	unit_node.unit_hp = mini(next_max_hp, prev_hp + maxi(0, next_max_hp - prev_max_hp))
	unit_node.unit_atk = maxi(1, int(unit_node.unit_atk) + int(delta.get("atk", 0)))
	unit_node.unit_def = maxi(0, int(unit_node.unit_def) + int(delta.get("def", 0)))
	unit_node.unit_spd = maxi(1, int(unit_node.unit_spd) + int(delta.get("spd", 0)))
	unit_node.unit_mov = maxi(1, int(unit_node.unit_mov) + int(delta.get("mov", 0)))
	unit_node.unit_inventory = next_inv.duplicate()
	if save_state != null:
		ProgressionSystem.sync_unit_to_save(unit_node, save_state)
	return {"ok": true, "unit_id": unit_id, "from_class": old_class, "to_class": new_class, "tier": new_tier, "consumed_items": consumed_items, "granted_items": granted_items}

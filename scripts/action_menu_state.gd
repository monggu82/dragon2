class_name ActionMenuState
extends RefCounted

static func evaluate(
	unit_node: Node,
	chapter_number: int,
	chapter_data: Dictionary,
	campaign_spec: Dictionary,
	save_state: Node,
	has_attack_targets: bool = false
) -> Dictionary:
	var out := {
		"attack": {"enabled": has_attack_targets, "reason": "" if has_attack_targets else "no_target_in_range", "rule": {}, "shop": {}, "chest": {}},
		"promote": {"enabled": false, "reason": "no_rule", "reasons": [], "rule": {}},
		"secret_shop": {"enabled": false, "reason": "no_shop_at_tile", "shop": {}},
		"search": {"enabled": false, "reason": "no_chest_at_tile", "chest": {}},
		"wait": {"enabled": unit_node != null, "reason": ""},
	}
	if unit_node == null or save_state == null:
		return out

	var cell: Vector2i = unit_node.unit_grid_pos
	out["promote"] = _eval_promote(unit_node, campaign_spec)
	out["secret_shop"] = _eval_secret_shop(cell, chapter_number, campaign_spec, save_state, chapter_data)
	out["search"] = _eval_search(cell, chapter_data, save_state)
	return out

static func _eval_promote(unit_node: Node, campaign_spec: Dictionary) -> Dictionary:
	var unit_id := str(unit_node.unit_id)
	var unit_snapshot := {
		"id": unit_id,
		"unit_id": unit_id,
		"class_id": str(unit_node.unit_class_id) if "unit_class_id" in unit_node else "",
		"level": int(unit_node.unit_level),
		"inventory": (unit_node.unit_inventory as Array) if "unit_inventory" in unit_node else [],
	}
	var rules: Array = campaign_spec.get("promotion_rules", [])
	var matched_rule: Dictionary = {}
	var fallback_reasons: Array = ["no_rule"]
	for entry in rules:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var rule: Dictionary = entry
		var allowed_ids: Array = rule.get("allowed_unit_ids", [])
		var from_class := str(rule.get("from_class", ""))
		if not (allowed_ids.is_empty() or allowed_ids.has(unit_id)) and from_class != str(unit_snapshot["class_id"]):
			continue
		var check := PromotionService.can_promote(unit_snapshot, rule)
		if bool(check.get("ok", false)):
			return {"enabled": true, "reason": "", "reasons": [], "rule": rule}
		matched_rule = rule
		fallback_reasons = check.get("reasons", [])
	var primary_reason := str(fallback_reasons[0]) if not fallback_reasons.is_empty() else "no_rule"
	return {"enabled": false, "reason": primary_reason, "reasons": fallback_reasons, "rule": matched_rule}

static func _eval_secret_shop(cell: Vector2i, chapter_number: int, campaign_spec: Dictionary, save_state: Node, chapter_data: Dictionary = {}) -> Dictionary:
	var shops: Array = campaign_spec.get("secret_shops", [])
	for entry in shops:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var shop: Dictionary = entry
		if int(shop.get("chapter", -1)) != chapter_number:
			continue
		var tile: Dictionary = shop.get("tile", {})
		if int(tile.get("x", -1)) != cell.x or int(tile.get("y", -1)) != cell.y:
			continue
		if SecretShopService.is_unlocked(shop, chapter_number, save_state, cell):
			return {"enabled": true, "reason": "", "shop": shop}
		var unlock_flag := str(shop.get("unlock_flag", ""))
		return {"enabled": false, "reason": "missing_unlock_flag" if not unlock_flag.is_empty() else "shop_locked", "shop": shop}
	var ch_shops: Array = chapter_data.get("secret_shops", [])
	for raw in ch_shops:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = raw
		var tile_val: Variant = d.get("tile", [])
		var tx := -1
		var ty := -1
		if typeof(tile_val) == TYPE_ARRAY and (tile_val as Array).size() >= 2:
			tx = int((tile_val as Array)[0])
			ty = int((tile_val as Array)[1])
		elif typeof(tile_val) == TYPE_DICTIONARY:
			tx = int((tile_val as Dictionary).get("x", -1))
			ty = int((tile_val as Dictionary).get("y", -1))
		if tx == cell.x and ty == cell.y:
			var shop_id := str(d.get("shop_id", d.get("id", "shop_ch02_hidden")))
			var raw_items: Array = d.get("inventory", d.get("items", []))
			var items: Array = []
			for entry in raw_items:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				var e: Dictionary = entry
				items.append({
					"item_id": str(e.get("item_id", "")),
					"price": int(e.get("price", 0)),
					"stock": int(e.get("stock", e.get("initial_stock", 1))),
				})
			var normalized := {
				"id": shop_id,
				"shop_id": shop_id,
				"name": str(d.get("name", shop_id)),
				"chapter": int(d.get("chapter", chapter_number)),
				"unlock_flag": str(d.get("unlock_flag", "")),
				"tile": {"x": tx, "y": ty},
				"items": items,
			}
			return {"enabled": true, "reason": "", "shop": normalized}
	return {"enabled": false, "reason": "no_shop_at_tile", "shop": {}}

static func _eval_search(cell: Vector2i, chapter_data: Dictionary, save_state: Node) -> Dictionary:
	var chest := TreasureService.find_chest_at(chapter_data, cell)
	if chest.is_empty():
		return {"enabled": false, "reason": "no_chest_at_tile", "chest": {}}
	var chest_id := str(chest.get("chest_id", ""))
	if not chest_id.is_empty() and TreasureService.is_chest_opened(save_state, chest_id):
		return {"enabled": false, "reason": "already_opened", "chest": chest}
	var unlock_flag: Variant = chest.get("unlock_flag", null)
	if unlock_flag != null and not str(unlock_flag).is_empty() and not save_state.has_flag(str(unlock_flag)):
		return {"enabled": false, "reason": "missing_unlock_flag", "chest": chest}
	return {"enabled": true, "reason": "", "chest": chest}

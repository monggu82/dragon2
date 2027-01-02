class_name TreasureService
extends RefCounted

const DEFAULT_MAX_INVENTORY := 6

static func find_chest_at(chapter_data: Dictionary, cell: Vector2i) -> Dictionary:
	for entry in chapter_data.get("treasure_chests", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int(entry.get("x", -1)) == cell.x and int(entry.get("y", -1)) == cell.y:
			return entry
	var hidden_list: Array = chapter_data.get("hidden_tiles", [])
	for i in range(hidden_list.size()):
		var entry: Variant = hidden_list[i]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var tile_val: Variant = d.get("tile", [])
		if typeof(tile_val) == TYPE_ARRAY and (tile_val as Array).size() >= 2:
			var arr: Array = tile_val
			if int(arr[0]) == cell.x and int(arr[1]) == cell.y:
				var h_type := str(d.get("type", "treasure"))
				var reward := {}
				if h_type == "relic":
					reward = {"type": "relic", "relic_id": str(d.get("relic_id", ""))}
				elif h_type == "gold":
					reward = {"type": "gold", "amount": int(d.get("amount", 0))}
				else:
					reward = {"type": "item", "item_id": str(d.get("item_id", "")), "quantity": int(d.get("quantity", 1))}
				return {
					"chest_id": str(d.get("id", "hidden_%d_%d" % [cell.x, cell.y])),
					"x": cell.x,
					"y": cell.y,
					"hidden": true,
					"requires_search": true,
					"reward": reward,
				}
	return {}

static func is_chest_opened(save_state: Node, chest_id: String) -> bool:
	if chest_id.is_empty() or save_state == null:
		return false
	return save_state.has_flag("chest_opened:" + chest_id)

static func search_or_open_chest(chapter_data: Dictionary, cell: Vector2i, opener_unit: Node, save_state: Node, is_search_action: bool = true, max_inventory: int = DEFAULT_MAX_INVENTORY) -> Dictionary:
	if save_state == null or opener_unit == null:
		return {"ok": false, "reason": "invalid_context"}
	var chest := find_chest_at(chapter_data, cell)
	if chest.is_empty():
		return {"ok": false, "reason": "no_chest_at_tile"}
	var chest_id := str(chest.get("chest_id", ""))
	if chest_id.is_empty():
		return {"ok": false, "reason": "missing_chest_id"}
	if is_chest_opened(save_state, chest_id):
		return {"ok": false, "reason": "already_opened", "chest_id": chest_id}
	if bool(chest.get("requires_search", bool(chest.get("hidden", false)))) and not is_search_action:
		return {"ok": false, "reason": "requires_search_command", "chest_id": chest_id}
	var unlock_flag: Variant = chest.get("unlock_flag", null)
	if unlock_flag != null and not str(unlock_flag).is_empty() and not save_state.has_flag(str(unlock_flag)):
		return {"ok": false, "reason": "missing_unlock_flag", "chest_id": chest_id, "required_flag": str(unlock_flag)}
	var reward: Dictionary = chest.get("reward", {})
	var reward_type := str(reward.get("type", ""))
	var next_inv: Array = []
	var item_id := ""
	var quantity := 0
	if reward_type == "item":
		item_id = str(reward.get("item_id", ""))
		quantity = maxi(1, int(reward.get("quantity", 1)))
		var current_inv: Array = []
		if "unit_inventory" in opener_unit and typeof(opener_unit.unit_inventory) == TYPE_ARRAY:
			current_inv = opener_unit.unit_inventory as Array
		elif "inventory" in opener_unit and typeof(opener_unit.inventory) == TYPE_ARRAY:
			current_inv = opener_unit.inventory as Array
		if current_inv.size() + quantity > max_inventory:
			return {"ok": false, "reason": "inventory_full", "chest_id": chest_id}
		next_inv = current_inv.duplicate()
		for _i in range(quantity):
			next_inv.append(item_id)
	var granted := {"type": reward_type}
	match reward_type:
		"gold":
			var amount := maxi(0, int(reward.get("amount", 0)))
			save_state.gold = int(save_state.gold) + amount
			granted["amount"] = amount
		"item":
			if "unit_inventory" in opener_unit:
				opener_unit.unit_inventory = next_inv
			elif "inventory" in opener_unit:
				opener_unit.inventory = next_inv
			ProgressionSystem.sync_unit_to_save(opener_unit, save_state)
			granted["item_id"] = item_id
			granted["quantity"] = quantity
		"flag":
			var flag_id := str(reward.get("flag_id", ""))
			if not flag_id.is_empty():
				save_state.add_flag(flag_id)
			granted["flag_id"] = flag_id
		"relic":
			var relic_id := str(reward.get("relic_id", ""))
			if not relic_id.is_empty() and save_state.has_method("add_relic"):
				save_state.add_relic(relic_id)
			granted["relic_id"] = relic_id
		_:
			return {"ok": false, "reason": "unsupported_reward_type"}
	save_state.add_flag("chest_opened:" + chest_id)
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	return {"ok": true, "chest_id": chest_id, "hidden": bool(chest.get("hidden", false)), "cell": cell, "reward": granted}

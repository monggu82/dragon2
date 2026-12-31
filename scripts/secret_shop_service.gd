class_name SecretShopService
extends RefCounted

const DEFAULT_MAX_INVENTORY := 6

static func is_unlocked(shop: Dictionary, chapter: int, save_state: Node, player_tile: Variant = null) -> bool:
	if shop.is_empty() or save_state == null or int(shop.get("chapter", -1)) != chapter:
		return false
	var unlock_flag := str(shop.get("unlock_flag", ""))
	if unlock_flag.is_empty() or not save_state.has_flag(unlock_flag):
		return false
	if player_tile != null:
		var tile: Dictionary = shop.get("tile", {})
		var p_tile: Vector2i = player_tile
		if p_tile.x != int(tile.get("x", -1)) or p_tile.y != int(tile.get("y", -1)):
			return false
	return true

static func buy_item(shop: Dictionary, item_id: String, quantity: int, buyer_unit_id: String, save_state: Node, chapter: int, player_tile: Variant = null, max_inventory: int = DEFAULT_MAX_INVENTORY) -> Dictionary:
	if quantity <= 0:
		return {"ok": false, "reason": "invalid_quantity"}
	if not is_unlocked(shop, chapter, save_state, player_tile):
		return {"ok": false, "reason": "shop_locked"}
	var shop_id := str(shop.get("id", ""))
	var item_entry: Dictionary = {}
	for candidate in shop.get("items", []):
		if str(candidate.get("item_id", "")) == item_id:
			item_entry = candidate
			break
	if item_entry.is_empty():
		return {"ok": false, "reason": "item_not_in_shop"}
	var current_stock := _read_stock(save_state, shop_id, item_id, int(item_entry.get("stock", 0)))
	if current_stock == 0:
		return {"ok": false, "reason": "out_of_stock"}
	if current_stock > 0 and quantity > current_stock:
		return {"ok": false, "reason": "insufficient_stock", "available": current_stock}
	var total_cost := int(item_entry.get("price", 0)) * quantity
	var current_gold := int(save_state.get("gold"))
	if current_gold < total_cost:
		return {"ok": false, "reason": "insufficient_gold", "required": total_cost, "current": current_gold}
	var units_map: Dictionary = save_state.get("units")
	if not units_map.has(buyer_unit_id):
		return {"ok": false, "reason": "buyer_not_found"}
	var buyer_data: Dictionary = units_map[buyer_unit_id]
	var inventory: Array = buyer_data.get("inventory", [])
	if inventory.size() + quantity > max_inventory:
		return {"ok": false, "reason": "inventory_full", "capacity": max_inventory, "current_size": inventory.size()}
	save_state.gold = current_gold - total_cost
	for _i in range(quantity):
		inventory.append(item_id)
	buyer_data["inventory"] = inventory
	units_map[buyer_unit_id] = buyer_data
	save_state.units = units_map
	var remaining_stock := -1
	if current_stock > 0:
		remaining_stock = current_stock - quantity
		_write_stock(save_state, shop_id, item_id, remaining_stock)
	if save_state.has_method("mark_dirty"):
		save_state.mark_dirty()
	return {"ok": true, "shop_id": shop_id, "item_id": item_id, "quantity": quantity, "total_cost": total_cost, "remaining_gold": save_state.gold, "remaining_stock": remaining_stock}

static func _read_stock(save_state: Node, shop_id: String, item_id: String, base_stock: int) -> int:
	if base_stock < 0:
		return -1
	if save_state != null and save_state.has_method("get_shop_stock_override"):
		return int(save_state.get_shop_stock_override(shop_id, item_id, base_stock))
	return base_stock

static func _write_stock(save_state: Node, shop_id: String, item_id: String, remaining: int) -> void:
	if save_state != null and save_state.has_method("set_shop_stock_override"):
		save_state.set_shop_stock_override(shop_id, item_id, remaining)

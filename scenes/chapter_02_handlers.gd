extends Node

@export var bootstrap_path: NodePath = NodePath("..")
@export var battle_scene_path: NodePath = NodePath("..")
@export var unit_spawner_path: NodePath = NodePath("../UnitSpawner")
@export var hidden_tile_system_path: NodePath = NodePath("../HiddenTileSystem")
@export var secret_shop_ui_path: NodePath = NodePath("../UI/SecretShopModal")
@export var tile_size: Vector2 = Vector2(64, 64)
@export var warn_on_missing_nodes: bool = true

var registered_hidden_tiles: Array[Dictionary] = []
var adapted_treasure_chests: Array[Dictionary] = []
var active_shop_stocks: Dictionary = {}
var adapted_secret_shops: Array[Dictionary] = []
var spawned_units: Array[Dictionary] = []
var dispatch_log: Array[String] = []
var _connected: bool = false

func _ready() -> void:
	connect_to_bootstrap(get_node_or_null(bootstrap_path))

func connect_to_bootstrap(bootstrap: Node) -> void:
	if bootstrap == null or _connected:
		return
	if bootstrap.has_signal("chapter_initialized") and not bootstrap.chapter_initialized.is_connected(_on_chapter_initialized):
		bootstrap.chapter_initialized.connect(_on_chapter_initialized)
	if bootstrap.has_signal("unit_spawn_requested") and not bootstrap.unit_spawn_requested.is_connected(_on_unit_spawn_requested):
		bootstrap.unit_spawn_requested.connect(_on_unit_spawn_requested)
	if bootstrap.has_signal("hidden_tile_registered") and not bootstrap.hidden_tile_registered.is_connected(_on_hidden_tile_registered):
		bootstrap.hidden_tile_registered.connect(_on_hidden_tile_registered)
	if bootstrap.has_signal("secret_shop_initialized") and not bootstrap.secret_shop_initialized.is_connected(_on_secret_shop_initialized):
		bootstrap.secret_shop_initialized.connect(_on_secret_shop_initialized)
	_connected = true

func _on_chapter_initialized(chapter_number: int, chapter_data: Dictionary) -> void:
	var battle_scene := get_node_or_null(battle_scene_path)
	if battle_scene == null:
		return

	var payload := chapter_data.duplicate(true)
	payload["treasure_chests"] = adapted_treasure_chests.duplicate(true)
	payload["secret_shops_adapted"] = adapted_secret_shops.duplicate(true)

	if battle_scene.has_method("apply_chapter_runtime_data"):
		battle_scene.apply_chapter_runtime_data(chapter_number, payload)
		dispatch_log.append("battle_scene.apply_chapter_runtime_data")

func _on_unit_spawn_requested(unit_entry: Dictionary, is_ally: bool) -> void:
	var coords := _parse_tile_coords(unit_entry.get("spawn", [0, 0]))
	var world_pos := Vector2(coords.x * tile_size.x, coords.y * tile_size.y)
	var record := {
		"unit_id": str(unit_entry.get("unit_id", "")),
		"archetype": str(unit_entry.get("archetype", "")),
		"is_ally": is_ally,
		"coords": coords,
		"world_pos": world_pos,
	}
	spawned_units.append(record)

	var battle_scene := get_node_or_null(battle_scene_path)
	if battle_scene != null and battle_scene.has_method("spawn_chapter_unit"):
		battle_scene.spawn_chapter_unit(unit_entry, is_ally, coords, world_pos)
		dispatch_log.append("battle_scene.spawn_chapter_unit:" + record["unit_id"])
		return

	var spawner := get_node_or_null(unit_spawner_path)
	if spawner == null:
		_warn_missing("UnitSpawner", unit_spawner_path)
		return

	if is_ally and spawner.has_method("spawn_ally"):
		spawner.spawn_ally(unit_entry, coords, world_pos)
		dispatch_log.append("spawner.spawn_ally:" + record["unit_id"])
		return
	if not is_ally and spawner.has_method("spawn_enemy"):
		spawner.spawn_enemy(unit_entry, coords, world_pos)
		dispatch_log.append("spawner.spawn_enemy:" + record["unit_id"])
		return
	if spawner.has_method("spawn_unit"):
		spawner.spawn_unit(unit_entry, is_ally, coords, world_pos)
		dispatch_log.append("spawner.spawn_unit:" + record["unit_id"])
		return
	if spawner.has_method("spawn_unit_at"):
		spawner.spawn_unit_at(record["unit_id"], is_ally, coords)
		dispatch_log.append("spawner.spawn_unit_at:" + record["unit_id"])
		return
	if spawner.has_method("add_unit"):
		spawner.add_unit(unit_entry, is_ally)
		dispatch_log.append("spawner.add_unit:" + record["unit_id"])
		return

	_warn_missing("UnitSpawner method for " + record["unit_id"], unit_spawner_path)

func _on_hidden_tile_registered(tile_entry: Dictionary) -> void:
	var coords := _parse_tile_coords(tile_entry.get("tile", [0, 0]))
	var normalized := tile_entry.duplicate(true)
	normalized["coords"] = coords
	registered_hidden_tiles.append(normalized)

	var chest := _adapt_hidden_tile_to_chest(normalized, registered_hidden_tiles.size())
	adapted_treasure_chests.append(chest)

	var tile_system := get_node_or_null(hidden_tile_system_path)
	if tile_system != null:
		if tile_system.has_method("register_hidden_tile"):
			tile_system.register_hidden_tile(normalized)
			dispatch_log.append("tile_system.register_hidden_tile")
			return
		if tile_system.has_method("add_hidden_tile"):
			tile_system.add_hidden_tile(coords, normalized)
			dispatch_log.append("tile_system.add_hidden_tile")
			return
		if tile_system.has_method("set_hidden_tiles"):
			tile_system.set_hidden_tiles(registered_hidden_tiles.duplicate(true))
			dispatch_log.append("tile_system.set_hidden_tiles")
			return

	var battle_scene := get_node_or_null(battle_scene_path)
	if battle_scene != null and battle_scene.has_method("register_treasure_chest"):
		battle_scene.register_treasure_chest(chest)
		dispatch_log.append("battle_scene.register_treasure_chest:" + str(chest.get("chest_id", "")))
		return

	_warn_missing("HiddenTileSystem / BattleScene chest hook", hidden_tile_system_path)

func _on_secret_shop_initialized(shop_id: String, stock: Dictionary) -> void:
	active_shop_stocks[shop_id] = stock.duplicate(true)

	var adapted_shop := _adapt_shop_schema(shop_id, stock)
	adapted_secret_shops.append(adapted_shop)

	var shop_ui := get_node_or_null(secret_shop_ui_path)
	if shop_ui == null:
		_warn_missing("SecretShopModal", secret_shop_ui_path)
		return

	if shop_ui.has_method("set_shop_stock"):
		shop_ui.set_shop_stock(shop_id, stock)
		dispatch_log.append("shop_ui.set_shop_stock:" + shop_id)
		return
	if shop_ui.has_method("refresh_shop"):
		shop_ui.refresh_shop(shop_id, stock)
		dispatch_log.append("shop_ui.refresh_shop:" + shop_id)
		return
	if shop_ui.has_method("apply_stock"):
		shop_ui.apply_stock(shop_id, stock)
		dispatch_log.append("shop_ui.apply_stock:" + shop_id)
		return
	if shop_ui.has_method("refresh_ui"):
		shop_ui.set_meta("chapter_shop_override", adapted_shop)
		shop_ui.refresh_ui()
		dispatch_log.append("shop_ui.refresh_ui:" + shop_id)
		return
	if "shop_stock" in shop_ui:
		shop_ui.shop_stock = stock.duplicate(true)
		dispatch_log.append("shop_ui.shop_stock:" + shop_id)
		return

	_warn_missing("SecretShopModal method", secret_shop_ui_path)

func _adapt_hidden_tile_to_chest(tile_entry: Dictionary, index: int) -> Dictionary:
	var coords: Vector2i = tile_entry.get("coords", Vector2i.ZERO)
	var tile_type := str(tile_entry.get("type", "treasure"))
	var reward := {}
	if tile_type == "relic":
		reward = {"type": "relic", "relic_id": str(tile_entry.get("relic_id", ""))}
	else:
		reward = {
			"type": "item",
			"item_id": str(tile_entry.get("item_id", "")),
			"quantity": maxi(1, int(tile_entry.get("quantity", 1))),
		}

	return {
		"chest_id": "hidden_ch02_%02d" % index,
		"x": coords.x,
		"y": coords.y,
		"hidden": true,
		"requires_search": true,
		"unlock_flag": null,
		"reward": reward,
	}

func _adapt_shop_schema(shop_id: String, stock: Dictionary) -> Dictionary:
	var items: Array[Dictionary] = []
	for item_id in stock.keys():
		items.append({
			"item_id": str(item_id),
			"price": 0,
			"stock": int(stock[item_id]),
		})

	var bootstrap := get_node_or_null(bootstrap_path)
	var chapter_num := 2
	var tile_dict := {"x": 5, "y": 1}
	if bootstrap != null and "chapter_data" in bootstrap and typeof(bootstrap.chapter_data) == TYPE_DICTIONARY:
		chapter_num = int(bootstrap.chapter_data.get("chapter_id", 2))
		for raw_shop in bootstrap.chapter_data.get("secret_shops", []):
			if typeof(raw_shop) == TYPE_DICTIONARY and str(raw_shop.get("shop_id", "")) == shop_id:
				var coords := _parse_tile_coords(raw_shop.get("tile", [5, 1]))
				tile_dict = {"x": coords.x, "y": coords.y}
				var price_map := {}
				for inv_entry in raw_shop.get("inventory", []):
					if typeof(inv_entry) == TYPE_DICTIONARY:
						price_map[str(inv_entry.get("item_id", ""))] = int(inv_entry.get("price", 0))
				for item_entry in items:
					var iid := str(item_entry["item_id"])
					if price_map.has(iid):
						item_entry["price"] = int(price_map[iid])
				break

	return {
		"id": shop_id,
		"name": "숨겨진 상점",
		"chapter": chapter_num,
		"unlock_flag": "",
		"tile": tile_dict,
		"items": items,
	}

func _warn_missing(label: String, path: NodePath) -> void:
	if warn_on_missing_nodes:
		push_warning("Chapter02Handlers: missing %s (%s)" % [label, str(path)])

func _parse_tile_coords(raw_coords: Variant) -> Vector2i:
	if typeof(raw_coords) == TYPE_ARRAY and raw_coords.size() >= 2:
		return Vector2i(int(raw_coords[0]), int(raw_coords[1]))
	if typeof(raw_coords) == TYPE_VECTOR2I:
		return raw_coords
	return Vector2i.ZERO

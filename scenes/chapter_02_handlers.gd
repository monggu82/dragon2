extends Node

@export var bootstrap_path: NodePath = NodePath("..")
@export var unit_spawner_path: NodePath = NodePath("../UnitSpawner")
@export var hidden_tile_system_path: NodePath = NodePath("../HiddenTileSystem")
@export var secret_shop_ui_path: NodePath = NodePath("../SecretShopUI")
@export var tile_size: Vector2 = Vector2(64, 64)

var registered_hidden_tiles: Array[Dictionary] = []
var active_shop_stocks: Dictionary = {}
var spawned_units: Array[Dictionary] = []
var _connected: bool = false

func _ready() -> void:
	connect_to_bootstrap(get_node_or_null(bootstrap_path))

func connect_to_bootstrap(bootstrap: Node) -> void:
	if bootstrap == null or _connected:
		return
	if bootstrap.has_signal("unit_spawn_requested") and not bootstrap.unit_spawn_requested.is_connected(_on_unit_spawn_requested):
		bootstrap.unit_spawn_requested.connect(_on_unit_spawn_requested)
	if bootstrap.has_signal("hidden_tile_registered") and not bootstrap.hidden_tile_registered.is_connected(_on_hidden_tile_registered):
		bootstrap.hidden_tile_registered.connect(_on_hidden_tile_registered)
	if bootstrap.has_signal("secret_shop_initialized") and not bootstrap.secret_shop_initialized.is_connected(_on_secret_shop_initialized):
		bootstrap.secret_shop_initialized.connect(_on_secret_shop_initialized)
	_connected = true

func _on_unit_spawn_requested(unit_entry: Dictionary, is_ally: bool) -> void:
	var coords := _parse_tile_coords(unit_entry.get("spawn", [0, 0]))
	var world_pos := Vector2(coords.x * tile_size.x, coords.y * tile_size.y)
	spawned_units.append({
		"unit_id": str(unit_entry.get("unit_id", "")),
		"is_ally": is_ally,
		"coords": coords,
		"world_pos": world_pos,
	})

	var spawner := get_node_or_null(unit_spawner_path)
	if spawner != null:
		if is_ally and spawner.has_method("spawn_ally"):
			spawner.spawn_ally(unit_entry, coords, world_pos)
			return
		if not is_ally and spawner.has_method("spawn_enemy"):
			spawner.spawn_enemy(unit_entry, coords, world_pos)
			return
		if spawner.has_method("spawn_unit"):
			spawner.spawn_unit(unit_entry, is_ally, coords, world_pos)
			return

func _on_hidden_tile_registered(tile_entry: Dictionary) -> void:
	var normalized := tile_entry.duplicate(true)
	normalized["coords"] = _parse_tile_coords(tile_entry.get("tile", [0, 0]))
	registered_hidden_tiles.append(normalized)

	var tile_system := get_node_or_null(hidden_tile_system_path)
	if tile_system != null and tile_system.has_method("register_hidden_tile"):
		tile_system.register_hidden_tile(normalized)

func _on_secret_shop_initialized(shop_id: String, stock: Dictionary) -> void:
	active_shop_stocks[shop_id] = stock.duplicate(true)

	var shop_ui := get_node_or_null(secret_shop_ui_path)
	if shop_ui != null:
		if shop_ui.has_method("set_shop_stock"):
			shop_ui.set_shop_stock(shop_id, stock)
		elif shop_ui.has_method("refresh_shop"):
			shop_ui.refresh_shop(shop_id, stock)

func _parse_tile_coords(raw_coords: Variant) -> Vector2i:
	if typeof(raw_coords) == TYPE_ARRAY and raw_coords.size() >= 2:
		return Vector2i(int(raw_coords[0]), int(raw_coords[1]))
	if typeof(raw_coords) == TYPE_VECTOR2I:
		return raw_coords
	return Vector2i.ZERO

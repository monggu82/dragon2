extends Node

signal save_completed(slot: int, path: String)
signal load_completed(slot: int, ok: bool, migrated_from: int)
signal state_changed

const CURRENT_SCHEMA_VERSION := 3
const SAVE_DIR := "user://saves"

var schema_version: int = CURRENT_SCHEMA_VERSION
var chapter: int = 1
var turn_number: int = 1
var gold: int = 0
var units: Dictionary = {}
var collected_relics: Array[String] = []
var active_flags: Array[String] = []
var secret_shop_stock: Dictionary = {}
var is_dirty: bool = false

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	load_slot(1)

func mark_dirty() -> void:
	is_dirty = true
	state_changed.emit()

func slot_path(slot: int) -> String:
	return "%s/save_slot_%02d.json" % [SAVE_DIR, slot]

func to_dict() -> Dictionary:
	return {
		"schema_version": CURRENT_SCHEMA_VERSION,
		"chapter": chapter,
		"turn_number": turn_number,
		"gold": gold,
		"units": units.duplicate(true),
		"collected_relics": collected_relics.duplicate(),
		"active_flags": active_flags.duplicate(),
		"secret_shop_stock": _normalize_secret_shop_stock(secret_shop_stock),
	}

func save_slot(slot: int = 1, force: bool = false) -> bool:
	if not force and not is_dirty and FileAccess.file_exists(slot_path(slot)):
		return true

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var path := slot_path(slot)
	var tmp_path := path + ".tmp"

	var json_text := JSON.stringify(to_dict(), "\t")
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("Failed to open save temp file: " + tmp_path)
		return false

	file.store_string(json_text)
	file.close()

	var bak_path := path + ".bak"
	if FileAccess.file_exists(path):
		var prev_text := FileAccess.get_file_as_string(path)
		var bak_file := FileAccess.open(bak_path, FileAccess.WRITE)
		if bak_file != null:
			bak_file.store_string(prev_text)
			bak_file.close()

	var final_file := FileAccess.open(path, FileAccess.WRITE)
	if final_file == null:
		push_error("Failed to write save file: " + path)
		return false
	final_file.store_string(json_text)
	final_file.close()

	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

	schema_version = CURRENT_SCHEMA_VERSION
	is_dirty = false
	save_completed.emit(slot, path)
	return true

func load_slot(slot: int = 1) -> bool:
	var path := slot_path(slot)
	var raw := _read_json_with_backup(path)
	if raw.is_empty():
		load_completed.emit(slot, false, -1)
		return false

	var original_version := int(raw.get("schema_version", 1))
	var migrated := _migrate_data(raw, original_version)
	_apply_dict(migrated)

	is_dirty = original_version != CURRENT_SCHEMA_VERSION
	load_completed.emit(slot, true, original_version)
	return true

func add_relic(relic_id: String) -> void:
	if relic_id.is_empty() or collected_relics.has(relic_id):
		return
	collected_relics.append(relic_id)
	add_flag(relic_id)
	mark_dirty()

func add_flag(flag_id: String) -> void:
	if flag_id.is_empty() or active_flags.has(flag_id):
		return
	active_flags.append(flag_id)
	mark_dirty()

func has_flag(flag_id: String) -> bool:
	return active_flags.has(flag_id)

func get_shop_stock_override(shop_id: String, item_id: String, fallback: int) -> int:
	if not secret_shop_stock.has(shop_id):
		return fallback
	var shop_map: Variant = secret_shop_stock[shop_id]
	if typeof(shop_map) != TYPE_DICTIONARY or not shop_map.has(item_id):
		return fallback
	return int(shop_map[item_id])

func set_shop_stock_override(shop_id: String, item_id: String, remaining: int) -> void:
	if shop_id.is_empty() or item_id.is_empty():
		return
	var shop_map: Dictionary = {}
	if secret_shop_stock.has(shop_id) and typeof(secret_shop_stock[shop_id]) == TYPE_DICTIONARY:
		shop_map = (secret_shop_stock[shop_id] as Dictionary).duplicate()
	shop_map[item_id] = maxi(0, remaining)
	secret_shop_stock[shop_id] = shop_map
	mark_dirty()

func _read_json_with_backup(path: String) -> Dictionary:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var text := FileAccess.get_file_as_string(candidate)
		var parsed = JSON.parse_string(text)
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed
		push_warning("Corrupted save file ignored: " + candidate)
	return {}

func _migrate_data(data: Dictionary, from_version: int) -> Dictionary:
	var current: Dictionary = data.duplicate(true)
	var ver := from_version

	while ver < CURRENT_SCHEMA_VERSION:
		match ver:
			1:
				current = _migrate_v1_to_v2(current)
				ver = 2
			2:
				current = _migrate_v2_to_v3(current)
				ver = 3
			_:
				push_error("Unsupported save schema version: %d" % ver)
				break

	current["schema_version"] = CURRENT_SCHEMA_VERSION
	return current

func _migrate_v1_to_v2(data: Dictionary) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	var flags_val: Variant = out.get("flags", out.get("active_flags", []))
	var normalized_flags: Array[String] = []
	if typeof(flags_val) == TYPE_DICTIONARY:
		for k in flags_val.keys():
			if bool(flags_val[k]):
				normalized_flags.append(str(k))
	elif typeof(flags_val) == TYPE_ARRAY:
		for f in flags_val:
			normalized_flags.append(str(f))
	out["active_flags"] = normalized_flags
	out.erase("flags")

	var relics_val: Variant = out.get("collected_relics", [])
	var normalized_relics: Array[String] = []
	if typeof(relics_val) == TYPE_ARRAY:
		for r in relics_val:
			normalized_relics.append(str(r))
	out["collected_relics"] = normalized_relics

	if not out.has("gold"):
		out["gold"] = 0
	if not out.has("turn_number"):
		out["turn_number"] = 1

	var raw_units: Variant = out.get("units", {})
	var units_map: Dictionary = {}
	if typeof(raw_units) == TYPE_DICTIONARY:
		for unit_id in (raw_units as Dictionary).keys():
			var u_val: Variant = (raw_units as Dictionary)[unit_id]
			if typeof(u_val) != TYPE_DICTIONARY:
				continue
			var u: Dictionary = (u_val as Dictionary).duplicate(true)
			if not u.has("inventory"):
				u["inventory"] = []
			if not u.has("tier"):
				u["tier"] = 0
			units_map[str(unit_id)] = u
	out["units"] = units_map
	return out

func _migrate_v2_to_v3(data: Dictionary) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["secret_shop_stock"] = _normalize_secret_shop_stock(out.get("secret_shop_stock", {}))
	return out

func _normalize_secret_shop_stock(raw_stock: Variant) -> Dictionary:
	var normalized: Dictionary = {}
	if typeof(raw_stock) != TYPE_DICTIONARY:
		return normalized
	for shop_id in (raw_stock as Dictionary).keys():
		var items_val: Variant = (raw_stock as Dictionary)[shop_id]
		if typeof(items_val) != TYPE_DICTIONARY:
			continue
		var clean_items: Dictionary = {}
		for item_id in (items_val as Dictionary).keys():
			var qty := int((items_val as Dictionary)[item_id])
			if qty >= 0:
				clean_items[str(item_id)] = qty
		normalized[str(shop_id)] = clean_items
	return normalized

func _apply_dict(data: Dictionary) -> void:
	schema_version = int(data.get("schema_version", CURRENT_SCHEMA_VERSION))
	chapter = int(data.get("chapter", 1))
	turn_number = int(data.get("turn_number", 1))
	gold = int(data.get("gold", 0))

	var raw_units: Variant = data.get("units", {})
	units = raw_units.duplicate(true) if typeof(raw_units) == TYPE_DICTIONARY else {}

	collected_relics.clear()
	for r in data.get("collected_relics", []):
		collected_relics.append(str(r))

	active_flags.clear()
	for f in data.get("active_flags", []):
		active_flags.append(str(f))

	secret_shop_stock = _normalize_secret_shop_stock(data.get("secret_shop_stock", {}))
	state_changed.emit()

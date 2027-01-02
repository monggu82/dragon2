class_name TurnController
extends Node

enum Phase {
	IDLE,
	PLAYER_SELECT,
	PLAYER_MOVE_SELECT,
	PLAYER_ACTION_MENU,
	PLAYER_ATTACK_SELECT,
	PLAYER_ANIMATING,
	ENEMY_TURN,
	CHAPTER_END
}

signal phase_changed(next_phase: Phase)
signal unit_moved(unit: Node, path: Array[Vector2i])
signal chapter_finished(victory: bool, reason: String)

var turn_limit: int = 255
var turn_number: int = 1
var phase: Phase = Phase.IDLE
var active_unit: Node = null

var _allies: Array[Node] = []
var _enemies: Array[Node] = []
var _acted_unit_ids: Array[String] = []
var _get_occupied_cb: Callable
var _check_victory_cb: Callable
var _check_defeat_cb: Callable
var _apply_exp_cb: Callable
var _pathfinder: GridPathfinder = null
var _map_size: Vector2i = Vector2i(16, 12)

func start_chapter(cfg: Dictionary) -> void:
	_allies = cfg.get("allies", [])
	_enemies = cfg.get("enemies", [])
	_pathfinder = cfg.get("pathfinder", null)
	_map_size = cfg.get("map_size", Vector2i(16, 12))
	_get_occupied_cb = cfg.get("get_occupied_cb", Callable())
	_check_victory_cb = cfg.get("check_victory_cb", Callable())
	_check_defeat_cb = cfg.get("check_defeat_cb", Callable())
	_apply_exp_cb = cfg.get("apply_exp_cb", Callable())
	turn_number = 1
	_acted_unit_ids.clear()
	_begin_player_phase()

func _set_phase(next_phase: Phase) -> void:
	phase = next_phase
	phase_changed.emit(phase)

func _begin_player_phase() -> void:
	if _check_end_conditions():
		return
	active_unit = _find_next_ally()
	if active_unit == null:
		_begin_enemy_phase()
		return
	_set_phase(Phase.PLAYER_ACTION_MENU)

func _find_next_ally() -> Node:
	for u in _allies:
		if u != null and u.unit_hp > 0 and not _acted_unit_ids.has(str(u.unit_id)):
			return u
	return null

func move_active_unit(target_cell: Vector2i) -> void:
	if active_unit == null or phase != Phase.PLAYER_ACTION_MENU:
		return
	var path: Array[Vector2i] = [active_unit.unit_grid_pos, target_cell]
	active_unit.unit_grid_pos = target_cell
	unit_moved.emit(active_unit, path)
	_set_phase(Phase.PLAYER_ACTION_MENU)

func request_attack_targets() -> Array[Vector2i]:
	if active_unit == null or _pathfinder == null or not _get_occupied_cb.is_valid():
		return []
	var occ: Dictionary = _get_occupied_cb.call(null)
	var cells := _pathfinder.compute_attack_range(
		active_unit.unit_grid_pos,
		active_unit.unit_min_range,
		active_unit.unit_max_range,
		_map_size,
		occ,
		"enemy",
		true
	)
	if not cells.is_empty():
		_set_phase(Phase.PLAYER_ATTACK_SELECT)
	return cells

func execute_player_attack(target_unit: Node) -> bool:
	if active_unit == null or target_unit == null or target_unit.unit_hp <= 0:
		return false
	var dmg := maxi(1, int(active_unit.unit_atk) - int(target_unit.unit_def))
	target_unit.unit_hp = maxi(0, int(target_unit.unit_hp) - dmg)
	if _apply_exp_cb.is_valid():
		_apply_exp_cb.call(active_unit, 50 if target_unit.unit_hp > 0 else 100)
	wait_active_unit()
	return true

func wait_active_unit() -> void:
	if active_unit != null:
		_acted_unit_ids.append(str(active_unit.unit_id))
	_begin_player_phase()

func _begin_enemy_phase() -> void:
	_set_phase(Phase.ENEMY_TURN)
	# 최소 적 AI: 인접한 아군 1명 공격
	for e in _enemies:
		if e == null or e.unit_hp <= 0:
			continue
		for a in _allies:
			if a == null or a.unit_hp <= 0:
				continue
			var dist := absi(e.unit_grid_pos.x - a.unit_grid_pos.x) + absi(e.unit_grid_pos.y - a.unit_grid_pos.y)
			if dist <= e.unit_max_range:
				var dmg := maxi(1, int(e.unit_atk) - int(a.unit_def))
				a.unit_hp = maxi(0, int(a.unit_hp) - dmg)
				break
	turn_number += 1
	_acted_unit_ids.clear()
	_begin_player_phase()

func _check_end_conditions() -> bool:
	if _check_victory_cb.is_valid() and bool(_check_victory_cb.call()):
		_set_phase(Phase.CHAPTER_END)
		chapter_finished.emit(true, "victory")
		return true
	if _check_defeat_cb.is_valid() and bool(_check_defeat_cb.call()):
		_set_phase(Phase.CHAPTER_END)
		chapter_finished.emit(false, "defeat")
		return true
	if turn_number > turn_limit:
		_set_phase(Phase.CHAPTER_END)
		chapter_finished.emit(false, "turn_limit")
		return true
	return false

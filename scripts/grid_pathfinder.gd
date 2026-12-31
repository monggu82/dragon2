class_name GridPathfinder
extends Node

func compute_attack_range(
	origin: Vector2i,
	min_range: int,
	max_range: int,
	map_size: Vector2i,
	occupied: Dictionary = {},
	target_faction: String = "",
	only_occupied: bool = false
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for x in range(map_size.x):
		for y in range(map_size.y):
			var cell := Vector2i(x, y)
			var dist := absi(cell.x - origin.x) + absi(cell.y - origin.y)
			if dist < min_range or dist > max_range:
				continue
			if only_occupied:
				if not occupied.has(cell):
					continue
				if not target_faction.is_empty() and str(occupied[cell].get("faction", "")) != target_faction:
					continue
			result.append(cell)
	return result

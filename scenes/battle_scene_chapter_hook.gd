# battle_scene.gd에 복사해 넣을 챕터 런타임 진입점 스니펫

var _runtime_chapter_data: Dictionary = {}
var _runtime_treasure_chests: Array = []

func apply_chapter_runtime_data(_chapter_number: int, chapter_data: Dictionary) -> void:
	_runtime_chapter_data = chapter_data.duplicate(true)
	_runtime_treasure_chests = (chapter_data.get("treasure_chests", []) as Array).duplicate(true)

func register_treasure_chest(chest: Dictionary) -> void:
	_runtime_treasure_chests.append(chest.duplicate(true))

func spawn_chapter_unit(unit_entry: Dictionary, is_ally: bool, coords: Vector2i, _world_pos: Vector2) -> void:
	# 기존 battle_scene.gd의 유닛 생성/배치 루틴에 unit_id, archetype, is_ally, coords 연결
	push_warning("BattleScene.spawn_chapter_unit hook pending for %s (ally=%s, %s)" % [
		str(unit_entry.get("unit_id", "")),
		str(is_ally),
		str(coords),
	])

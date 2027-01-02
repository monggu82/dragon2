extends SceneTree

const LOADER_SCRIPT := preload("res://scripts/chapter_data_loader.gd")

func _initialize() -> void:
	var failures: Array[String] = []
	var data: Dictionary = LOADER_SCRIPT.load_chapter_data(2)

	if data.is_empty():
		failures.append("chapter_02.json failed to load")
	else:
		if int(data.get("chapter_id", -1)) != 2:
			failures.append("chapter_id should be 2")
		var shops: Array = data.get("secret_shops", [])
		if shops.is_empty() or str(shops[0].get("shop_id", "")) != "shop_ch02_hidden":
			failures.append("missing shop_ch02_hidden")
		var enemies: Array = data.get("enemies", [])
		if enemies.is_empty():
			failures.append("enemies array is empty")

	if not failures.is_empty():
		for msg in failures:
			push_error("TEST FAIL: " + msg)
	quit(0 if failures.is_empty() else 1)

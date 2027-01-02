extends SceneTree

const SAVE_STATE_SCRIPT := preload("res://autoload/save_state.gd")

func _initialize() -> void:
	var save_state := SAVE_STATE_SCRIPT.new()
	if save_state == null:
		push_error("save_state.gd 인스턴스를 만들 수 없습니다.")
		quit(1)
		return

	var slot := 1
	var slot_path := str(save_state.call("slot_path", slot)) if save_state.has_method("slot_path") else ("user://saves/save_slot_%02d.json" % slot)
	print("[VERIFY] path=", ProjectSettings.globalize_path(slot_path))

	var loaded_initial := bool(save_state.load_slot(slot))
	print("[VERIFY] initial load_slot(1)=", loaded_initial)
	_dump("BEFORE_SAVE", save_state)

	var saved_ok := bool(save_state.save_slot(slot, true))
	print("[VERIFY] save_slot(1, true)=", saved_ok)

	save_state.chapter = 0
	save_state.turn_number = 0
	save_state.gold = -1
	save_state.secret_shop_stock = {}
	save_state.collected_relics = []
	save_state.active_flags = []

	var loaded_ok := bool(save_state.load_slot(slot))
	print("[VERIFY] reload load_slot(1)=", loaded_ok)
	_dump("AFTER_RELOAD", save_state)

	if save_state is Node and (save_state as Node).get_parent() == null:
		(save_state as Node).free()
	quit(0 if loaded_ok else 1)

func _dump(tag: String, save_state: Object) -> void:
	print(
		"[VERIFY][%s] chapter=%s turn=%s gold=%s relics=%s flags=%s shop_stock=%s" % [
			tag,
			str(save_state.get("chapter")),
			str(save_state.get("turn_number")),
			str(save_state.get("gold")),
			JSON.stringify(save_state.get("collected_relics")),
			JSON.stringify(save_state.get("active_flags")),
			JSON.stringify(save_state.get("secret_shop_stock")),
		]
	)

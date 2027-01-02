extends Control

signal attack_pressed
signal move_pressed
signal promote_pressed
signal secret_shop_pressed
signal search_pressed
signal wait_pressed

@onready var vbox: VBoxContainer = _resolve_vbox()

var _move_btn: Button = null
var _attack_btn: Button = null
var _promote_btn: Button = null
var _secret_shop_btn: Button = null
var _search_btn: Button = null
var _wait_btn: Button = null

func _resolve_vbox() -> VBoxContainer:
	for path in ["Panel/VBox", "VBox", "PanelContainer/VBoxContainer", "VBoxContainer"]:
		var n := get_node_or_null(path)
		if n is VBoxContainer:
			return n as VBoxContainer
	return null

func _ready() -> void:
	_ensure_buttons()

func _ensure_buttons() -> void:
	if vbox == null:
		vbox = _resolve_vbox()
	if vbox == null:
		vbox = VBoxContainer.new()
		vbox.name = "VBox"
		add_child(vbox)

	_move_btn = _find_or_create_button("MoveButton", "이동", func(): move_pressed.emit())
	_attack_btn = _find_or_create_button("AttackButton", "공격", func(): attack_pressed.emit())
	_promote_btn = _find_or_create_button("PromoteButton", "전직", func(): promote_pressed.emit())
	_secret_shop_btn = _find_or_create_button("SecretShopButton", "비밀상점", func(): secret_shop_pressed.emit())
	_search_btn = _find_or_create_button("SearchButton", "탐색", func(): search_pressed.emit())
	_wait_btn = _find_or_create_button("WaitButton", "대기", func(): wait_pressed.emit())

	# Place 이동 right above 공격 so the action order is intuitive.
	if _move_btn != null and _attack_btn != null and _move_btn.get_parent() == vbox:
		var atk_idx := _attack_btn.get_index()
		if _move_btn.get_index() > atk_idx:
			vbox.move_child(_move_btn, atk_idx)

func _find_or_create_button(btn_name: String, label_text: String, cb: Callable) -> Button:
	var existing: Button = null
	if vbox != null:
		existing = vbox.get_node_or_null(btn_name) as Button
	if existing == null:
		existing = find_child(btn_name, true, false) as Button
	if existing == null:
		for child in (vbox.get_children() if vbox != null else []):
			if child is Button and (child as Button).text.strip_edges() == label_text:
				existing = child as Button
				break
	if existing == null:
		existing = Button.new()
		existing.name = btn_name
		existing.text = label_text
		existing.custom_minimum_size = Vector2(0, 32)
		vbox.add_child(existing)
	if not existing.pressed.is_connected(cb):
		existing.pressed.connect(cb)
	return existing

func bind_state(state: Dictionary) -> void:
	_ensure_buttons()

	var can_move := bool(state.get("can_move", true))
	var has_target := bool(state.get("has_attack_target", false))

	var promote_state: Variant = state.get("promote", {})
	var can_promote := typeof(promote_state) == TYPE_DICTIONARY and bool((promote_state as Dictionary).get("enabled", false))

	var shop_state: Variant = state.get("secret_shop", {})
	var can_shop := typeof(shop_state) == TYPE_DICTIONARY and bool((shop_state as Dictionary).get("enabled", false))

	var search_state: Variant = state.get("search", {})
	var can_search := typeof(search_state) == TYPE_DICTIONARY and bool((search_state as Dictionary).get("enabled", false))

	if _move_btn != null:
		_move_btn.visible = true
		_move_btn.disabled = not can_move
	if _attack_btn != null:
		_attack_btn.disabled = not has_target
	if _promote_btn != null:
		_promote_btn.disabled = not can_promote
	if _secret_shop_btn != null:
		_secret_shop_btn.disabled = not can_shop
	if _search_btn != null:
		_search_btn.disabled = not can_search
	if _wait_btn != null:
		_wait_btn.disabled = false

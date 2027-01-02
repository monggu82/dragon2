class_name SecretShopModal
extends Control

signal item_purchase_requested(item_id: String, quantity: int)
signal closed

@export var max_inventory: int = 6

@onready var title_label: Label = $Panel/VBox/Header/TitleLabel
@onready var gold_label: Label = $Panel/VBox/Header/GoldLabel
@onready var buyer_label: Label = $Panel/VBox/Header/BuyerLabel
@onready var item_list: VBoxContainer = $Panel/VBox/Scroll/ItemList
@onready var toast_label: Label = $Panel/VBox/ToastLabel
@onready var close_button: Button = $Panel/VBox/Footer/CloseButton

var _shop: Dictionary = {}
var _buyer_unit: Node = null
var _save_state: Node = null
var _row_controls: Dictionary = {}

func _ready() -> void:
	visible = false
	if close_button == null:
		var found := find_child("CloseButton", true, false)
		if found is Button:
			close_button = found as Button
	if close_button and not close_button.pressed.is_connected(_on_close_pressed):
		close_button.pressed.connect(_on_close_pressed)

func open_shop(buyer_unit: Node, shop: Dictionary, save_state: Node) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_buyer_unit = buyer_unit
	_shop = shop.duplicate(true)
	_save_state = save_state
	title_label.text = str(shop.get("name", shop.get("id", "비밀상점")))
	_rebuild_rows()
	refresh_ui()
	_clear_toast()
	visible = true

func refresh_ui() -> void:
	if _save_state == null:
		return
	var current_gold := int(_save_state.get("gold"))
	gold_label.text = "골드: %d G" % current_gold
	var inv_size := 0
	var unit_name := ""
	if _buyer_unit != null:
		unit_name = str(_buyer_unit.unit_id)
		if "unit_inventory" in _buyer_unit and typeof(_buyer_unit.unit_inventory) == TYPE_ARRAY:
			inv_size = (_buyer_unit.unit_inventory as Array).size()
	buyer_label.text = "대상: %s (%d/%d)" % [unit_name, inv_size, max_inventory]
	var shop_id := str(_shop.get("id", ""))
	for item_id in _row_controls.keys():
		var ctrl: Dictionary = _row_controls[item_id]
		var price := int(ctrl["price"])
		var base_stock := int(ctrl["base_stock"])
		var stock_label: Label = ctrl["stock_label"]
		var buy_btn: Button = ctrl["buy_btn"]
		var remaining := _resolve_remaining_stock(shop_id, item_id, base_stock)
		stock_label.text = "재고: ∞" if remaining < 0 else "재고: %d" % remaining
		var can_afford := current_gold >= price
		var has_stock := remaining < 0 or remaining > 0
		var has_space := (inv_size + 1) <= max_inventory
		buy_btn.disabled = not (can_afford and has_stock and has_space)

func handle_purchase_result(result: Dictionary) -> void:
	refresh_ui()
	if bool(result.get("ok", false)):
		show_toast("%s x%d 구매 완료 (-%d G)" % [str(result.get("item_id", "")), int(result.get("quantity", 1)), int(result.get("total_cost", 0))], false)
	else:
		show_toast("구매 실패: %s" % str(result.get("reason", "unknown_error")), true)

func show_toast(message: String, is_error: bool = true) -> void:
	toast_label.text = message
	toast_label.modulate = Color(1.0, 0.42, 0.42) if is_error else Color(0.55, 0.95, 0.65)
	toast_label.visible = true

func _clear_toast() -> void:
	toast_label.text = ""
	toast_label.visible = false

func _rebuild_rows() -> void:
	for child in item_list.get_children():
		child.queue_free()
	_row_controls.clear()
	for entry in _shop.get("items", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var item_id := str(entry.get("item_id", ""))
		if item_id.is_empty():
			continue
		var row := HBoxContainer.new()
		var name_lbl := Label.new()
		name_lbl.text = item_id
		var price_lbl := Label.new()
		price_lbl.text = "%d G" % int(entry.get("price", 0))
		var stock_lbl := Label.new()
		var buy_btn := Button.new()
		buy_btn.text = "구매"
		buy_btn.pressed.connect(func() -> void: item_purchase_requested.emit(item_id, 1))
		row.add_child(name_lbl)
		row.add_child(price_lbl)
		row.add_child(stock_lbl)
		row.add_child(buy_btn)
		item_list.add_child(row)
		_row_controls[item_id] = {"stock_label": stock_lbl, "buy_btn": buy_btn, "price": int(entry.get("price", 0)), "base_stock": int(entry.get("stock", 0))}

func _resolve_remaining_stock(shop_id: String, item_id: String, base_stock: int) -> int:
	if base_stock < 0:
		return -1
	if _save_state != null and _save_state.has_method("get_shop_stock_override"):
		return int(_save_state.get_shop_stock_override(shop_id, item_id, base_stock))
	return base_stock

func _on_close_pressed() -> void:
	visible = false
	closed.emit()

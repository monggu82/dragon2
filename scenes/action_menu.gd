extends Control

signal attack_pressed
signal promote_pressed
signal secret_shop_pressed
signal search_pressed
signal wait_pressed

@onready var attack_btn: Button = $Panel/VBox/AttackButton
@onready var promote_btn: Button = $Panel/VBox/PromoteButton
@onready var shop_btn: Button = $Panel/VBox/SecretShopButton
@onready var search_btn: Button = $Panel/VBox/SearchButton
@onready var wait_btn: Button = $Panel/VBox/WaitButton

func _ready() -> void:
	visible = false
	attack_btn.pressed.connect(func(): attack_pressed.emit())
	promote_btn.pressed.connect(func(): promote_pressed.emit())
	shop_btn.pressed.connect(func(): secret_shop_pressed.emit())
	search_btn.pressed.connect(func(): search_pressed.emit())
	wait_btn.pressed.connect(func(): wait_pressed.emit())

func bind_state(state: Dictionary) -> void:
	_apply_button(attack_btn, state.get("attack", {}), "공격")
	_apply_button(promote_btn, state.get("promote", {}), "전직")
	_apply_button(shop_btn, state.get("secret_shop", {}), "비밀상점")
	_apply_button(search_btn, state.get("search", {}), "탐색")
	_apply_button(wait_btn, state.get("wait", {}), "대기")

func _apply_button(btn: Button, info: Dictionary, label: String) -> void:
	var enabled := bool(info.get("enabled", false))
	btn.disabled = not enabled
	btn.text = label
	btn.tooltip_text = "" if enabled else str(info.get("reason", "사용 불가"))

extends Control


const SHOP_SLOT_COUNT: int = 6


@export var slot_scene: PackedScene

@export var shop_items: Array[ShopItemData] = []


@onready var shop_button: Button = (
	$ShopButton
)

@onready var shop_panel: PanelContainer = (
	$ShopPanel
)

@onready var item_grid: GridContainer = (
	$ShopPanel/MarginContainer/ShopContent/ItemGrid
)

@onready var message_label: Label = (
	$ShopPanel/MarginContainer/ShopContent/MessageLabel
)

@onready var close_button: Button = (
	$ShopPanel/MarginContainer/ShopContent/CloseButton
)


func _ready() -> void:
	# 商店入口按钮只负责打开
	if not shop_button.pressed.is_connected(
		open_shop
	):
		shop_button.pressed.connect(
			open_shop
		)

	# 商店内部关闭按钮只负责关闭
	if not close_button.pressed.is_connected(
		close_shop
	):
		close_button.pressed.connect(
			close_shop
		)

	build_shop_slots()

	# 游戏启动时强制关闭商店面板
	# ShopUI根节点和ShopButton不会被隐藏
	shop_panel.visible = false

	shop_button.text = "打开商店"
	message_label.text = ""


func build_shop_slots() -> void:
	GameState.register_shop_items(shop_items)
	if slot_scene == null:
		push_error(
			"ShopUI没有配置slot_scene"
		)
		return

	for old_child in item_grid.get_children():
		old_child.queue_free()

	for index in range(SHOP_SLOT_COUNT):
		var new_slot: ShopSlot = (
			slot_scene.instantiate()
			as ShopSlot
		)

		if new_slot == null:
			push_error(
				"slot_scene的根节点不是ShopSlot"
			)
			return

		var data: ShopItemData = null

		if index < shop_items.size():
			data = shop_items[index]

		new_slot.configure(data)

		new_slot.message_requested.connect(
			_on_message_requested
		)

		item_grid.add_child(new_slot)


func open_shop() -> void:
	shop_panel.visible = true
	message_label.text = ""


func close_shop() -> void:
	shop_panel.visible = false
	message_label.text = ""


func _on_message_requested(
	message: String
) -> void:
	message_label.text = message

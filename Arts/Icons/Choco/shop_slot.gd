class_name ShopSlot
extends Button


signal message_requested(message: String)


var item_data: ShopItemData = null


@onready var item_icon: TextureRect = (
	$Content/ItemIcon
)

@onready var name_label: Label = (
	$Content/NameLabel
)

@onready var price_label: Label = (
	$Content/PriceLabel
)

@onready var owned_label: Label = (
	$Content/OwnedLabel
)

@onready var lock_overlay: ColorRect = (
	$LockOverlay
)

@onready var lock_label: Label = (
	$LockOverlay/LockLabel
)


func _ready() -> void:
	pressed.connect(_on_pressed)

	GameState.progression_changed.connect(
		refresh
	)

	refresh()


func configure(
	new_item_data: ShopItemData
) -> void:
	item_data = new_item_data

	if is_node_ready():
		refresh()


func refresh() -> void:
	if item_data == null:
		disabled = true

		item_icon.texture = null
		name_label.text = "空"
		price_label.text = ""
		owned_label.text = ""
		lock_overlay.visible = false

		return

	disabled = false

	item_icon.texture = item_data.icon
	name_label.text = item_data.display_name

	price_label.text = (
		"%d 金币" % item_data.price
	)

	owned_label.text = (
		"拥有：%d"
		% GameState.get_item_count(
			item_data.item_id
		)
	)

	var unlocked: bool = (
		GameState.is_shop_item_unlocked(
			item_data
		)
	)

	lock_overlay.visible = not unlocked

	if unlocked:
		item_icon.modulate = Color.WHITE
		lock_label.text = ""
	else:
		item_icon.modulate = Color(
			0.35,
			0.35,
			0.35,
			1.0
		)

		lock_label.text = (
			"未解锁\n%s"
			% GameState.get_unlock_requirement_text(
				item_data
			)
		)

	tooltip_text = item_data.description


func _on_pressed() -> void:
	if item_data == null:
		return

	var result: int = (
		GameState.purchase_shop_item(
			item_data
		)
	)

	match result:
		GameState.PurchaseResult.SUCCESS:
			message_requested.emit(
				"购买成功：%s，已选中该种苗"
				% item_data.display_name
			)

		GameState.PurchaseResult.LOCKED:
			message_requested.emit(
				GameState.get_unlock_requirement_text(
					item_data
				)
			)

		GameState.PurchaseResult.NOT_ENOUGH_COINS:
			message_requested.emit(
				"金币不足，需要%d金币"
				% item_data.price
			)

		_:
			message_requested.emit(
				"商品配置错误"
			)

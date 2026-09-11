class_name SalesCounterSlot
extends ColorRect

signal stock_requested(slot_index: int)

@export_group("柜台外观")
@export var slot_minimum_size: Vector2 = Vector2(112, 100)
@export var icon_size: Vector2 = Vector2(32, 32)
@export var empty_color: Color = Color("4a3930")
@export var stocking_color: Color = Color("826044")
@export var stocked_color: Color = Color("486453")

var slot_index: int = -1
var product_data: ChocolateProductData
var content: VBoxContainer
var product_icon: TextureRect
var name_label: Label
var price_label: Label
var progress: ProgressBar

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = slot_minimum_size
	content = VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 4
	content.offset_top = 4
	content.offset_right = -4
	content.offset_bottom = -4
	content.add_theme_constant_override("separation", 2)
	add_child(content)
	product_icon = TextureRect.new()
	product_icon.custom_minimum_size = icon_size
	product_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	product_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	content.add_child(product_icon)
	name_label = Label.new()
	price_label = Label.new()
	for label in [name_label, price_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 12)
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		content.add_child(label)
	progress = ProgressBar.new()
	progress.custom_minimum_size.y = 5
	progress.show_percentage = false
	content.add_child(progress)
	_ignore_decorations(content)
	refresh(null, 0.0, 0.0)

func _ignore_decorations(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_decorations(child)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		stock_requested.emit(slot_index)
		accept_event()

func refresh(product: ChocolateProductData, remaining: float, total: float) -> void:
	product_data = product
	if not is_node_ready():
		return
	product_icon.texture = product.icon if product != null else null
	product_icon.visible = product != null and product.icon != null
	progress.visible = product != null and remaining > 0.0
	if product == null:
		color = empty_color
		name_label.text = "空位 %d" % (slot_index + 1)
		price_label.text = "点击上架"
		tooltip_text = "从背包选择成品巧克力"
	else:
		color = stocking_color if remaining > 0.0 else stocked_color
		name_label.text = product.get_display_name()
		price_label.text = "上架中 %.1f秒" % remaining if remaining > 0.0 else "%d 金币" % product.sell_price
		tooltip_text = "%s\n售价：%d 金币" % [product.get_display_name(), product.sell_price]
		progress.value = 100.0 * (1.0 - remaining / maxf(total, 0.001))

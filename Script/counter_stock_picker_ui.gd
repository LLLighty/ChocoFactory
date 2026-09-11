extends PanelContainer

var target_counter: SalesCounter
var preferred_slot: int = -1
var _refresh_pending: bool = false

@onready var product_grid: VBoxContainer = $Margin/Content/Scroll/ProductGrid
@onready var message_label: Label = $Margin/Content/MessageLabel
@onready var status_label: Label = $Margin/Content/StatusLabel
@onready var auto_toggle: CheckBox = $Margin/Content/AutoStock
@onready var cancel_button: Button = $Margin/Content/CancelStock

func _enter_tree() -> void:
	add_to_group(&"counter_stock_picker_ui")

func _ready() -> void:
	hide()
	$Margin/Content/CloseButton.pressed.connect(close_picker)
	auto_toggle.toggled.connect(_on_auto_toggled)
	cancel_button.pressed.connect(_cancel_stock)
	GameState.inventory_changed.connect(_on_inventory_changed)

func open_for_counter(counter: SalesCounter, index: int = -1) -> void:
	if is_instance_valid(target_counter) and target_counter.counter_changed.is_connected(_schedule_refresh):
		target_counter.counter_changed.disconnect(_schedule_refresh)
	target_counter = counter
	preferred_slot = index
	target_counter.counter_changed.connect(_schedule_refresh)
	message_label.text = ""
	show()
	_refresh()

func close_picker() -> void:
	hide()
	if is_instance_valid(target_counter) and target_counter.counter_changed.is_connected(_schedule_refresh):
		target_counter.counter_changed.disconnect(_schedule_refresh)
	target_counter = null

func _process(_delta: float) -> void:
	if visible and is_instance_valid(target_counter):
		status_label.text = target_counter.get_status_text()

func _on_inventory_changed(_item_id: StringName, _amount: int) -> void:
	_schedule_refresh()

func _schedule_refresh() -> void:
	if not visible or _refresh_pending:
		return
	_refresh_pending = true
	call_deferred("_refresh")

func _refresh() -> void:
	_refresh_pending = false
	if not visible or not is_instance_valid(target_counter):
		return
	for child in product_grid.get_children():
		product_grid.remove_child(child)
		child.queue_free()
	auto_toggle.set_pressed_no_signal(target_counter.auto_stock_enabled)
	var valid_index := preferred_slot >= 0 and preferred_slot < target_counter.slot_products.size()
	cancel_button.visible = valid_index and target_counter.stock_remaining[preferred_slot] > 0.0
	cancel_button.text = "取消此格上架并退回背包"
	# 已占用的格子只展示信息；继续上架自动寻找其他空位。
	var chosen_slot := preferred_slot if valid_index and target_counter.slot_products[preferred_slot] == null else -1
	var count := 0
	var seen: Array[StringName] = []
	for product in target_counter.sellable_products:
		if product == null or not product.is_valid_product() or seen.has(product.item_id):
			continue
		seen.append(product.item_id)
		var owned: int = GameState.get_item_count(product.item_id)
		if owned <= 0:
			continue
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 62)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text = "%s · 库存 %d\n售价 %d金币 · 上架 %.1f秒" % [product.get_display_name(), owned, product.sell_price, target_counter.get_stock_duration(product)]
		button.icon = product.icon
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 36)
		button.disabled = not target_counter.has_empty_slot()
		button.pressed.connect(_stock.bind(product, chosen_slot))
		product_grid.add_child(button)
		count += 1
	if count == 0:
		var label := Label.new()
		label.text = "背包中没有可上架的成品巧克力。\n先在巧克力制作机加工，再点击收取。"
		product_grid.add_child(label)
	if not target_counter.has_empty_slot():
		message_label.text = "柜台已满，背包商品保留；售出后可继续补货。"
	status_label.text = target_counter.get_status_text()

func _stock(product: ChocolateProductData, index: int) -> void:
	if not is_instance_valid(target_counter):
		return
	if target_counter.try_stock_product(product, index):
		message_label.text = "%s已安排上架" % product.get_display_name()
		preferred_slot = -1
	else:
		message_label.text = target_counter.last_error
	_schedule_refresh()

func _on_auto_toggled(enabled: bool) -> void:
	if is_instance_valid(target_counter):
		target_counter.set_auto_stock(enabled)
		message_label.text = "自动补货已开启" if enabled else "自动补货已关闭"

func _cancel_stock() -> void:
	if is_instance_valid(target_counter):
		# 取消时关闭自动补货，避免退回的商品下一帧又被自动上架。
		target_counter.set_auto_stock(false)
		if target_counter.cancel_stock(preferred_slot):
			message_label.text = "已退回背包，自动补货已关闭。"
		_schedule_refresh()

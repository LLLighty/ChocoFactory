class_name SalesCounter
extends Node2D

signal counter_changed
signal product_sold(item_id: StringName, sell_price: int)
signal product_stocked(item_id: StringName, slot_index: int)

@export_group("现有场景接入")
@export_node_path("Node2D") var shelves_path: NodePath = ^"../Shelves"
## 由现有柜台格子数量限制。运行中修改容量需重新运行场景。
@export_range(1, 6, 1) var slot_count: int = 6
@export var sellable_products: Array[ChocolateProductData] = []

@export_group("上架与补货")
@export_range(0.0, 3600.0, 0.1) var default_stock_duration: float = 3.0
@export var auto_stock_enabled: bool = false
@export_range(0, 9999, 1) var auto_stock_keep_in_inventory: int = 0

@export_group("顾客刷新")
@export var customer_profiles: Array[CustomerProfileData] = []
## 未配置有效顾客类型时使用此范围；颠倒的上下限会自动纠正。
@export_range(0.1, 3600.0, 0.1) var fallback_interval_min: float = 60.0
@export_range(0.1, 3600.0, 0.1) var fallback_interval_max: float = 180.0
@export_range(0.0, 10.0, 0.1) var sale_feedback_duration: float = 2.0

var slot_products: Array[ChocolateProductData] = []
var stock_remaining: Array[float] = []
var stock_totals: Array[float] = []
var slot_nodes: Array[SalesCounterSlot] = []
## 真正的上架先后顺序，补入左侧空位不会插队。
var sale_queue: Array[int] = []
var remaining_sale_time: float = 0.0
var total_sale_time: float = 0.0
var next_customer_name: String = ""
var last_error: String = ""
var feedback: String = ""
var feedback_remaining: float = 0.0
var _mutating: bool = false
var _auto_requested: bool = false
var _random := RandomNumberGenerator.new()

@onready var status_label: Label = $Footer/StatusLabel
@onready var progress_bar: ProgressBar = $Footer/SaleProgressBar
@onready var coins_label: Label = $Header/CoinsLabel

func _ready() -> void:
	sellable_products.clear()
	for id in RecipeResearch.IDS:
		sellable_products.append(load("res://Script/Data/ChocolateProductData/" + id + ".tres"))
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_random.randomize()
	var shelves := get_node_or_null(shelves_path)
	if shelves == null:
		push_error("SalesCounter 未配置 Shelves")
		return
	for child in shelves.get_children():
		if child is SalesCounterSlot:
			child.visible = slot_nodes.size() < slot_count
			if not child.visible:
				continue
			child.slot_index = slot_nodes.size()
			child.stock_requested.connect(open_stock_picker)
			slot_nodes.append(child)
			slot_products.append(null)
			stock_remaining.append(0.0)
			stock_totals.append(0.0)
	GameState.inventory_changed.connect(_on_inventory_changed)
	GameState.coins_changed.connect(_on_coins_changed)
	$Header/ManageButton.pressed.connect(open_stock_picker)
	_on_coins_changed(GameState.coins)
	_auto_requested = auto_stock_enabled
	_refresh()

func _process(delta: float) -> void:
	var was_waiting := not sale_queue.is_empty()
	for index in range(slot_products.size()):
		if slot_products[index] != null and stock_remaining[index] > 0.0:
			stock_remaining[index] = maxf(0.0, stock_remaining[index] - delta)
			if stock_remaining[index] == 0.0:
				_finish_stock(index)
	if was_waiting and not sale_queue.is_empty():
		remaining_sale_time = maxf(0.0, remaining_sale_time - delta * Technology.rate("traffic"))
		if remaining_sale_time == 0.0:
			_complete_sale()
	feedback_remaining = maxf(0.0, feedback_remaining - delta)
	if _auto_requested and auto_stock_enabled:
		_auto_requested = false
		_fill_automatically()
	_refresh_visuals()

func get_product(item_id: StringName) -> ChocolateProductData:
	for product in sellable_products:
		if product != null and product.item_id == item_id:
			return product
	return null

func get_stock_duration(product: ChocolateProductData) -> float:
	return maxf(0.0, default_stock_duration if product.stock_duration < 0.0 else product.stock_duration)

func get_empty_slot() -> int:
	return slot_products.find(null)

func has_empty_slot() -> bool:
	return get_empty_slot() >= 0

func needs_stocking() -> bool:
	if not has_empty_slot():
		return false
	for product in sellable_products:
		if product != null and product.is_valid_product() and GameState.get_item_count(product.item_id) > auto_stock_keep_in_inventory:
			return true
	return false

func try_stock_product(product: ChocolateProductData, preferred_slot: int = -1) -> bool:
	last_error = ""
	if _mutating:
		return false
	if product == null or not product.is_valid_product() or get_product(product.item_id) != product:
		last_error = "此物品未配置为可销售商品"
		return false
	var index := preferred_slot if preferred_slot >= 0 else get_empty_slot()
	if index < 0 or index >= slot_products.size() or slot_products[index] != null:
		last_error = "柜台已满或所选格子已被占用"
		return false
	# 扣除库存会同步发出信号，先加锁，避免自动补货或其他监听者重入。
	_mutating = true
	if not GameState.try_remove_item(product.item_id, 1):
		_mutating = false
		last_error = "背包中没有该巧克力"
		return false
	slot_products[index] = product
	stock_totals[index] = get_stock_duration(product)
	stock_remaining[index] = stock_totals[index]
	if stock_remaining[index] == 0.0:
		_finish_stock(index)
	_mutating = false
	_refresh()
	return true

func cancel_stock(index: int) -> bool:
	if _mutating or index < 0 or index >= slot_products.size() or stock_remaining[index] <= 0.0:
		return false
	_mutating = true
	var product := slot_products[index]
	slot_products[index] = null
	stock_remaining[index] = 0.0
	stock_totals[index] = 0.0
	GameState.add_item(product.item_id, 1)
	_mutating = false
	_refresh()
	return true

func _finish_stock(index: int) -> void:
	if sale_queue.has(index):
		return
	sale_queue.append(index)
	if sale_queue.size() == 1:
		_begin_next_sale()
	product_stocked.emit(slot_products[index].item_id, index)
	counter_changed.emit()

func _begin_next_sale() -> void:
	if sale_queue.is_empty():
		remaining_sale_time = 0.0
		total_sale_time = 0.0
		next_customer_name = ""
		return
	var weight_sum := 0.0
	for profile in customer_profiles:
		if profile != null and profile.enabled:
			weight_sum += maxf(0.0, profile.selection_weight)
	var selected: CustomerProfileData = null
	if weight_sum > 0.0:
		var ticket := _random.randf() * weight_sum
		for profile in customer_profiles:
			if profile == null or not profile.enabled or profile.selection_weight <= 0.0:
				continue
			ticket -= profile.selection_weight
			selected = profile
			if ticket <= 0.0:
				break
	if selected == null:
		var lower := maxf(0.1, minf(fallback_interval_min, fallback_interval_max))
		var upper := maxf(lower, maxf(fallback_interval_min, fallback_interval_max))
		total_sale_time = _random.randf_range(lower, upper)
		next_customer_name = "普通顾客"
	else:
		total_sale_time = selected.roll_interval(_random)
		next_customer_name = selected.display_name
	remaining_sale_time = total_sale_time

func _complete_sale() -> void:
	if _mutating or sale_queue.is_empty() or remaining_sale_time > 0.0:
		return
	_mutating = true
	var extra_purchase := Technology.bonus("purchase", _random.randf())
	var sold: Array[ChocolateProductData] = []
	var index: int = sale_queue.pop_front()
	var product := slot_products[index]
	# 在发出金币信号前移除商品，防止重复结算。
	slot_products[index] = null
	stock_remaining[index] = 0.0
	stock_totals[index] = 0.0
	sold.append(product)
	if extra_purchase and not sale_queue.is_empty():
		var extra_index: int = sale_queue.pop_front()
		sold.append(slot_products[extra_index])
		slot_products[extra_index] = null
		stock_remaining[extra_index] = 0.0
		stock_totals[extra_index] = 0.0
	feedback = "%s买走%s · +%d金币" % [next_customer_name, product.get_display_name(), product.sell_price]
	feedback_remaining = sale_feedback_duration
	var revenue := 0
	for bought in sold: revenue += maxi(0, bought.sell_price)
	if sold.size() == 2:
		feedback = "%s购买2份商品 · +%d金币" % [next_customer_name, revenue]
	GameState.add_coins(revenue)
	_begin_next_sale()
	for bought in sold: product_sold.emit(bought.item_id, bought.sell_price)
	_mutating = false
	_auto_requested = auto_stock_enabled
	_refresh()

func set_auto_stock(enabled: bool) -> void:
	auto_stock_enabled = enabled
	_auto_requested = enabled
	counter_changed.emit()

func _on_inventory_changed(_item_id: StringName, _amount: int) -> void:
	# 下一帧补货，不在 inventory_changed 的信号调用栈中再次扣库存。
	_auto_requested = auto_stock_enabled

func _fill_automatically() -> void:
	var candidates: Array[ChocolateProductData] = []
	for product in sellable_products:
		if product != null and product.is_valid_product() and not candidates.has(product):
			candidates.append(product)
	# 稳定插入排序，同优先级保留配置顺序。
	for i in range(1, candidates.size()):
		var j := i
		while j > 0 and candidates[j].stock_priority < candidates[j - 1].stock_priority:
			var previous := candidates[j - 1]
			candidates[j - 1] = candidates[j]
			candidates[j] = previous
			j -= 1
	for product in candidates:
		while has_empty_slot() and GameState.get_item_count(product.item_id) > maxi(0, auto_stock_keep_in_inventory):
			if not try_stock_product(product):
				break

func get_work_position() -> Vector2:
	return $WorkPoint.global_position

func open_stock_picker(index: int = -1) -> void:
	var picker := get_tree().get_first_node_in_group(&"counter_stock_picker_ui")
	if picker != null:
		picker.open_for_counter(self, index)

func _on_coins_changed(amount: int) -> void:
	coins_label.text = "金币 %d" % amount

func get_status_text() -> String:
	var occupied := slot_products.size() - slot_products.count(null)
	var pending := occupied - sale_queue.size()
	if occupied == 0:
		return "暂无商品 · 点击空位上架"
	var text := "商品 %d/%d" % [occupied, slot_products.size()]
	if pending > 0:
		text += " · 上架中 %d" % pending
	if not sale_queue.is_empty():
		var seconds := int(ceil(remaining_sale_time / Technology.rate("traffic")))
		text += " · %s %02d:%02d" % [next_customer_name, seconds / 60, seconds % 60]
	return text

func _refresh() -> void:
	_refresh_visuals()
	counter_changed.emit()

func _refresh_visuals() -> void:
	for index in range(slot_nodes.size()):
		slot_nodes[index].refresh(slot_products[index], stock_remaining[index], stock_totals[index])
	status_label.text = feedback if feedback_remaining > 0.0 else get_status_text()
	progress_bar.visible = not sale_queue.is_empty()
	progress_bar.value = 100.0 * (1.0 - remaining_sale_time / maxf(total_sale_time, 0.001))

## 仅提供快照接口，尚未写入磁盘，也不计算离线收入。
func get_save_data() -> Dictionary:
	var ids: Array[String] = []
	for product in slot_products:
		ids.append(String(product.item_id) if product != null else "")
	return {
		"slot_item_ids": ids,
		"stock_remaining": stock_remaining.duplicate(),
		"stock_totals": stock_totals.duplicate(),
		"sale_queue": sale_queue.duplicate(),
		"remaining_sale_time": remaining_sale_time,
		"total_sale_time": total_sale_time,
		"next_customer_name": next_customer_name,
		"auto_stock_enabled": auto_stock_enabled,
	}

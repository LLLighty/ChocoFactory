extends Node


signal coins_changed(
	current_coins: int
)

signal inventory_changed(
	item_id: StringName,
	current_amount: int
)

signal selected_seed_changed(
	seed_id: StringName
)

signal selected_shop_item_changed(
	item_data: ShopItemData
)

signal progression_changed()


enum PurchaseResult {
	SUCCESS,
	INVALID_ITEM,
	LOCKED,
	NOT_ENOUGH_COINS
}


var coins: int = 5000
var technology_spent: Dictionary = {}

var inventory: Dictionary = {}


# 兼容之前的种苗选择接口
# 新农田系统不再依靠它决定种植内容
var selected_seed_id: StringName = &""

var selected_shop_item: ShopItemData = null


var total_harvested: int = 0

var unlocked_recipe_count: int = 0

var unlock_flags: Dictionary = {}

var purchase_counts: Dictionary = {}


# 保存所有种苗商品的完整配置
var shop_item_catalog: Array[ShopItemData] = []


func can_afford(
	price: int
) -> bool:
	return coins >= price


func try_spend_coins(
	amount: int
) -> bool:
	if amount < 0:
		return false

	if coins < amount:
		return false

	coins -= amount

	coins_changed.emit(
		coins
	)

	progression_changed.emit()

	return true


func add_coins(
	amount: int
) -> void:
	if amount <= 0:
		return

	coins += amount

	coins_changed.emit(
		coins
	)

	progression_changed.emit()


func get_item_count(
	item_id: StringName
) -> int:
	return int(
		inventory.get(
			item_id,
			0
		)
	)


func add_item(
	item_id: StringName,
	amount: int = 1
) -> void:
	if item_id == &"":
		push_error(
			"尝试添加空item_id"
		)

		return

	if amount <= 0:
		return

	var current_amount: int = (
		get_item_count(
			item_id
		)
	)

	current_amount += amount

	inventory[item_id] = current_amount

	inventory_changed.emit(
		item_id,
		current_amount
	)

	progression_changed.emit()


func try_remove_item(
	item_id: StringName,
	amount: int = 1
) -> bool:
	if item_id == &"":
		return false

	if amount <= 0:
		return false

	var current_amount: int = (
		get_item_count(
			item_id
		)
	)

	if current_amount < amount:
		return false

	current_amount -= amount

	if current_amount <= 0:
		inventory.erase(
			item_id
		)
	else:
		inventory[item_id] = current_amount

	inventory_changed.emit(
		item_id,
		current_amount
	)

	progression_changed.emit()

	return true


# 登记单个商品
# 购买时也会调用，避免商品目录为空
func register_shop_item(
	item_data: ShopItemData
) -> bool:
	if item_data == null:
		return false

	if item_data.item_id == &"":
		push_warning(
			"无法登记没有item_id的商品"
		)

		return false

	var existing_item: ShopItemData = (
		get_shop_item_data(
			item_data.item_id
		)
	)

	if existing_item != null:
		return true

	shop_item_catalog.append(
		item_data
	)

	print(
		"登记商品：",
		item_data.item_id
	)

	return true


# ShopUI启动时调用
func register_shop_items(
	items: Array[ShopItemData]
) -> void:
	shop_item_catalog.clear()

	for index in range(
		items.size()
	):
		var item_data: ShopItemData = (
			items[index]
		)

		if item_data == null:
			continue

		if not register_shop_item(
			item_data
		):
			push_warning(
				"第%d个商品登记失败"
				% index
			)

	print(
		"GameState已登记商品数量：",
		shop_item_catalog.size()
	)


func get_shop_item_data(
	item_id: StringName
) -> ShopItemData:
	for index in range(
		shop_item_catalog.size()
	):
		var item_data: ShopItemData = (
			shop_item_catalog[index]
		)

		if item_data == null:
			continue

		if item_data.item_id == item_id:
			return item_data

	return null


# SeedPickerUI调用
# 返回库存数量大于0的所有种苗配置
func get_owned_seed_items() -> Array[ShopItemData]:
	var owned_items: Array[ShopItemData] = []

	print(
		"当前完整背包：",
		inventory
	)

	print(
		"当前商品目录数量：",
		shop_item_catalog.size()
	)

	for index in range(
		shop_item_catalog.size()
	):
		var item_data: ShopItemData = (
			shop_item_catalog[index]
		)

		if item_data == null:
			continue

		if item_data.item_id == &"":
			continue

		var owned_amount: int = (
			get_item_count(
				item_data.item_id
			)
		)

		print(
			"检查种苗：",
			item_data.item_id,
			" 数量：",
			owned_amount
		)

		if owned_amount > 0:
			owned_items.append(
				item_data
			)

	print(
		"当前可选择种苗种类：",
		owned_items.size()
	)

	return owned_items


# 以下为旧选择接口
# 暂时保留以防其他脚本仍然引用
func select_shop_item(
	item_data: ShopItemData
) -> void:
	selected_shop_item = item_data

	if item_data == null:
		selected_seed_id = &""
	else:
		selected_seed_id = item_data.item_id

	selected_shop_item_changed.emit(
		item_data
	)

	selected_seed_changed.emit(
		selected_seed_id
	)


func clear_selected_shop_item() -> void:
	selected_shop_item = null

	selected_seed_id = &""

	selected_shop_item_changed.emit(
		null
	)

	selected_seed_changed.emit(
		&""
	)


func get_selected_shop_item() -> ShopItemData:
	return selected_shop_item


func has_selected_seed() -> bool:
	if selected_shop_item == null:
		return false

	return (
		get_item_count(
			selected_shop_item.item_id
		) > 0
	)


# 旧种植接口
# 新FarmPlot不会调用
func try_take_selected_seed() -> ShopItemData:
	var item_data: ShopItemData = (
		selected_shop_item
	)

	if item_data == null:
		return null

	if item_data.item_id == &"":
		return null

	var removed_successfully: bool = (
		try_remove_item(
			item_data.item_id,
			1
		)
	)

	if not removed_successfully:
		return null

	return item_data


func purchase_shop_item(
	item_data: ShopItemData
) -> int:
	if item_data == null:
		return PurchaseResult.INVALID_ITEM

	if item_data.item_id == &"":
		push_error(
			"商品没有配置item_id"
		)

		return PurchaseResult.INVALID_ITEM

	if item_data.price < 0:
		push_error(
			"商品价格不能小于0"
		)

		return PurchaseResult.INVALID_ITEM

	if not is_shop_item_unlocked(
		item_data
	):
		return PurchaseResult.LOCKED

	if not try_spend_coins(
		item_data.price
	):
		return PurchaseResult.NOT_ENOUGH_COINS

	# 关键修改：
	# 购买时确保种苗配置进入商品目录
	register_shop_item(
		item_data
	)

	# 增加种苗库存
	add_item(
		item_data.item_id,
		1
	)

	# 记录购买次数
	var old_count: int = (
		get_purchase_count(
			item_data.item_id
		)
	)

	purchase_counts[item_data.item_id] = (
		old_count + 1
	)

	# 不自动选择种苗
	# 玩家点击农田后通过SeedPickerUI选择

	progression_changed.emit()

	print(
		"购买成功：",
		item_data.display_name,
		" ID：",
		item_data.item_id,
		" 当前数量：",
		get_item_count(
			item_data.item_id
		)
	)

	return PurchaseResult.SUCCESS


func get_purchase_count(
	item_id: StringName
) -> int:
	return int(
		purchase_counts.get(
			item_id,
			0
		)
	)


func is_shop_item_unlocked(
	item_data: ShopItemData
) -> bool:
	if item_data == null:
		return false

	for index in range(
		item_data.unlock_conditions.size()
	):
		var condition: ShopUnlockCondition = (
			item_data.unlock_conditions[index]
		)

		if condition == null:
			continue

		if not is_unlock_condition_met(
			condition
		):
			return false

	return true


func is_unlock_condition_met(
	condition: ShopUnlockCondition
) -> bool:
	match condition.condition_type:
		ShopUnlockCondition.ConditionType.COINS_HELD:
			return (
				coins
				>= condition.required_amount
			)

		ShopUnlockCondition.ConditionType.TOTAL_HARVESTED:
			return (
				total_harvested
				>= condition.required_amount
			)

		ShopUnlockCondition.ConditionType.RECIPE_COUNT:
			return (
				unlocked_recipe_count
				>= condition.required_amount
			)

		ShopUnlockCondition.ConditionType.ITEM_OWNED:
			return (
				get_item_count(
					condition.target_id
				)
				>= condition.required_amount
			)

		ShopUnlockCondition.ConditionType.PURCHASE_COUNT:
			return (
				get_purchase_count(
					condition.target_id
				)
				>= condition.required_amount
			)

		ShopUnlockCondition.ConditionType.FLAG_ENABLED:
			return bool(
				unlock_flags.get(
					condition.target_id,
					false
				)
			)

	return false


func get_unlock_requirement_text(
	item_data: ShopItemData
) -> String:
	if item_data == null:
		return "商品数据无效"

	for index in range(
		item_data.unlock_conditions.size()
	):
		var condition: ShopUnlockCondition = (
			item_data.unlock_conditions[index]
		)

		if condition == null:
			continue

		if is_unlock_condition_met(
			condition
		):
			continue

		if not condition.locked_hint.is_empty():
			return condition.locked_hint

		match condition.condition_type:
			ShopUnlockCondition.ConditionType.COINS_HELD:
				return (
					"需要持有%d金币"
					% condition.required_amount
				)

			ShopUnlockCondition.ConditionType.TOTAL_HARVESTED:
				return (
					"累计收获%d个作物"
					% condition.required_amount
				)

			ShopUnlockCondition.ConditionType.RECIPE_COUNT:
				return (
					"解锁%d个配方"
					% condition.required_amount
				)

			ShopUnlockCondition.ConditionType.ITEM_OWNED:
				return (
					"需要持有%s × %d"
					% [
						condition.target_id,
						condition.required_amount
					]
				)

			ShopUnlockCondition.ConditionType.PURCHASE_COUNT:
				return (
					"购买%s累计%d次"
					% [
						condition.target_id,
						condition.required_amount
					]
				)

			ShopUnlockCondition.ConditionType.FLAG_ENABLED:
				return (
					"尚未满足解锁条件"
				)

	return ""


func register_harvest(
	amount: int
) -> void:
	if amount <= 0:
		return

	total_harvested += amount

	progression_changed.emit()


func set_unlocked_recipe_count(
	recipe_count: int
) -> void:
	unlocked_recipe_count = maxi(
		recipe_count,
		0
	)

	progression_changed.emit()


func set_unlock_flag(
	flag_id: StringName,
	enabled: bool
) -> void:
	unlock_flags[flag_id] = enabled

	progression_changed.emit()

# 检查是否同时拥有requirements中的全部物品
#
# 示例：
# {
#     &"cocoa": 2,
#     &"strawberry": 1
# }
func has_items(
	requirements: Dictionary
) -> bool:
	if requirements.is_empty():
		return false

	for item_key: Variant in requirements.keys():
		var item_id: StringName = StringName(
			str(item_key)
		)

		var required_amount: int = int(
			requirements[item_key]
		)

		if item_id == &"":
			return false

		if required_amount <= 0:
			return false

		var owned_amount: int = (
			get_item_count(item_id)
		)

		if owned_amount < required_amount:
			return false

	return true

# 只有全部原料都足够时，才会统一扣除
func try_remove_items(
	requirements: Dictionary
) -> bool:
	if requirements.is_empty():
		return false

	# 先完整检查，避免只扣除一部分
	if not has_items(requirements):
		return false

	for item_key: Variant in requirements.keys():
		var item_id: StringName = StringName(
			str(item_key)
		)

		var remove_amount: int = int(
			requirements[item_key]
		)

		var new_amount: int = (
			get_item_count(item_id)
			- remove_amount
		)

		if new_amount <= 0:
			inventory.erase(item_id)
		else:
			inventory[item_id] = new_amount

		inventory_changed.emit(
			item_id,
			new_amount
		)

	progression_changed.emit()

	return true


func reset_game() -> void:
	technology_spent.clear()
	coins = 300

	inventory.clear()
	purchase_counts.clear()
	unlock_flags.clear()

	total_harvested = 0
	unlocked_recipe_count = 0

	selected_seed_id = &""
	selected_shop_item = null

	# 不清除shop_item_catalog
	# 商品目录属于配置，不属于玩家存档

	coins_changed.emit(
		coins
	)

	selected_seed_changed.emit(
		&""
	)

	selected_shop_item_changed.emit(
		null
	)

	progression_changed.emit()

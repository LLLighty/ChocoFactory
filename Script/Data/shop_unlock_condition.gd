class_name ShopUnlockCondition
extends Resource


enum ConditionType {
	COINS_HELD,
	TOTAL_HARVESTED,
	RECIPE_COUNT,
	ITEM_OWNED,
	PURCHASE_COUNT,
	FLAG_ENABLED
}


@export var condition_type: ConditionType = (
	ConditionType.TOTAL_HARVESTED
)

# 条件要求的数量
@export var required_amount: int = 1

# 某些条件需要指定ID
# 例如item_id、前置商品ID或者flag_id
@export var target_id: StringName = &""

# 玩家看到的自定义提示
# 留空时由系统自动生成
@export_multiline var locked_hint: String = ""

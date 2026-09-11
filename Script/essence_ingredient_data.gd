class_name EssenceIngredientData
extends Resource


@export_group("原料信息")

# 对应GameState库存中的物品ID
@export var item_id: StringName = &""

# 玩家能够看到的名称
@export var display_name: String = ""

# 该配方需要消耗的数量
@export_range(1, 999, 1)
var amount: int = 1

# 选择配方时显示的原料图标
@export var icon: Texture2D

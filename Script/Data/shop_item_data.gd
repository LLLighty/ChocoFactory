class_name ShopItemData
extends Resource


@export_group("商店信息")

# 玩家购买后获得的种苗ID
@export var item_id: StringName = &""

@export var display_name: String = ""

@export_multiline var description: String = ""

@export var icon: Texture2D

@export var price: int = 50


@export_group("种植信息")

# 收获后进入背包的作物ID
@export var harvest_item_id: StringName = &""

@export var crop_display_name: String = ""

# 单位为秒
@export var growth_duration: float = 180.0

# 随机收获数量，包含最小值和最大值
@export var harvest_min: int = 2

@export var harvest_max: int = 2


@export_group("解锁条件")

# 数组内所有条件都满足时，商品才会解锁
# 数组为空代表开局解锁
@export var unlock_conditions: Array[ShopUnlockCondition] = []

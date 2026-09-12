class_name EssenceRecipeData
extends Resource


@export_group("基本信息")

# 配方自身的唯一ID
@export var recipe_id: StringName = &""
@export var requires_research: bool = false

# 配方显示名称
@export var display_name: String = ""


@export_group("投入原料")

# 可以配置任意数量的原料
@export var ingredients: Array[EssenceIngredientData] = []

@export_group("产出精粹")

# 加工完成后获得的物品ID
@export var output_item_id: StringName = &""

# 基础产出数量
@export_range(1, 999, 1)
var output_amount: int = 1

# 加工完成时显示的图标
@export var output_icon: Texture2D


@export_group("加工参数")

# 完成一次加工需要的秒数
@export_range(0.1, 3600.0, 0.1)
var process_duration: float = 10.0

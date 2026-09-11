class_name ChocolateProductData
extends Resource

@export_group("基本信息")
## 必须与制作配方的 output_item_id 一致。
@export var item_id: StringName = &""
@export var display_name: String = ""
@export var icon: Texture2D

@export_group("销售与上架")
@export var sellable: bool = true
@export_range(0, 999999, 1) var sell_price: int = 100
## -1 使用柜台默认耗时；0 立即上架；正数为秒。
@export_range(-1.0, 3600.0, 0.1) var stock_duration: float = -1.0
## 自动补货时数值越小越优先，同值按商品数组顺序。
@export_range(0, 1000, 1) var stock_priority: int = 0

func is_valid_product() -> bool:
	return sellable and item_id != &"" and sell_price >= 0

func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(item_id)

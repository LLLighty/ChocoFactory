class_name ExplorationObjectData
extends Resource

enum Kind { TEXT, SWITCH, DOOR }

@export var object_id: StringName
@export var display_name: String = "互动物体"
@export_multiline var display_text: String = "测试文本"
@export var icon: Texture2D
@export var kind: Kind = Kind.TEXT
## 留空表示无需交付；配置时数量必须大于零。
@export var required_chocolate: ChocolateProductData
@export_range(1, 999) var required_amount: int = 1
## 开关写入 GameState.unlock_flags，门可要求另一个开关已开启。
@export var unlock_flag: StringName
@export var prerequisite_flag: StringName
@export var target_area_id: StringName

func state_key() -> StringName:
	return unlock_flag if unlock_flag != &"" else StringName("exploration/" + String(object_id))

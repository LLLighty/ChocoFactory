class_name WorkerTargetData
extends Resource

enum WorkPointMode { EXISTING_MARKER, BELOW_VISUAL }

@export_group("目标定位")
@export var target_id: StringName = &""
@export var display_name: String = ""
## 相对于 WorkerSystem 父节点 ZoneRoot。
@export var target_path: NodePath
## 相对于目标节点；其实际矩形作为导航障碍。
@export var visual_path: NodePath
@export var blocks_navigation: bool = true
@export var work_point_mode: WorkPointMode = WorkPointMode.BELOW_VISUAL
## BELOW_VISUAL 模式在外观底边中心加此偏移，不移动原有 WorkPoint。
@export var work_offset: Vector2 = Vector2(0, 8)

@export_group("农田收获")
@export var harvest_enabled: bool = true
## -1 使用 TaskManager 的默认优先级/耗时。
@export_range(-1, 10000, 1) var harvest_priority: int = -1
@export_range(-1.0, 600.0, 0.1) var harvest_duration: float = -1.0

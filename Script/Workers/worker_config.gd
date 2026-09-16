class_name WorkerConfig
extends Resource

@export_group("身份与能力")
@export var display_name: String = "可可工"
@export var unlocked: bool = true
@export var enabled: bool = true
@export var automatic_tasks: bool = true
@export_flags("收获农田", "测试任务", "种植作物", "启动加工", "收取产物") var allowed_task_types: int = 31
## 空数组表示所有目标；填写 WorkerTargetData 的 target_id 可限制负责范围。
@export var allowed_target_ids: Array[StringName] = []
## 每次工作最多收取的产物数量；科技加成在运行时计算，剩余产物留在目标中。
@export_range(1, 999, 1) var carry_capacity: int = 3

@export_group("移动与到达")
@export_range(1.0, 2000.0, 1.0) var move_speed: float = 100.0
@export_range(0.5, 32.0, 0.5) var arrival_distance: float = 5.0
@export_range(0.1, 10.0, 0.1) var path_refresh_interval: float = 0.5
@export_range(1.0, 32.0, 0.5) var body_radius: float = 4.0

@export_group("工作与恢复")
@export_range(0.05, 100.0, 0.05) var work_speed_multiplier: float = 1.0
@export_range(0.05, 10.0, 0.05) var task_check_interval: float = 0.5
@export_range(0.1, 60.0, 0.1) var stuck_timeout: float = 8.0
@export_range(0.1, 20.0, 0.1) var progress_distance: float = 2.0
@export_range(0.1, 3600.0, 0.5) var travel_timeout: float = 120.0
@export_range(0.0, 30.0, 0.1) var recovery_delay: float = 1.0

@export_group("外观与调试")
@export var body_color: Color = Color("b48ae2")
@export var working_color: Color = Color("efc56b")
@export var show_overhead_labels: bool = true
@export var show_path: bool = false
@export_range(10, 30, 1) var label_font_size: int = 12

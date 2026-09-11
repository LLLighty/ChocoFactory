class_name ExplorationAreaData
extends Resource

@export var area_id: StringName
@export var display_name: String = "探索区域"
## 地图世界宽度，与窗口宽度无关。
@export_range(320.0, 100000.0, 1.0) var map_width: float = 2400.0
@export var background_color: Color = Color("233c42")
## 原生地图场景包含 Spawn、Explorer、Objects 和 Ground。
@export var map_scene: PackedScene

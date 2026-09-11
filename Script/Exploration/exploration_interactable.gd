@tool
class_name ExplorationInteractable
extends Node2D

## 展开资源可编辑 ID、文字、图标和交付条件；位置直接在地图里拖动。
@export var data: ExplorationObjectData:
	set(value):
		if data != null and data.changed.is_connected(_refresh):
			data.changed.disconnect(_refresh)
		data = value
		if data != null and not data.changed.is_connected(_refresh):
			data.changed.connect(_refresh)
		_refresh()

func _ready() -> void:
	_refresh()

func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_refresh()

func _refresh() -> void:
	var visual := get_node_or_null("Visual") as Button
	if visual == null:
		return
	visual.text = data.display_name if data != null else "未配置物体"
	visual.icon = data.icon if data != null else null

func visual_rect() -> Rect2:
	var visual := $Visual as Button
	return Rect2(visual.position, visual.size)

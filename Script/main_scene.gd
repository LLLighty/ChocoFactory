extends Node


# 窗口距离桌面底部的距离
@export var bottom_margin: int = 0

# 是否让窗口在水平方向居中
@export var center_horizontally: bool = true


# 底板的可见范围。
# 这个节点只负责定义系统窗口的有效鼠标区域，
# 本身不应该阻挡WorldRoot中的农田、机器和员工。
@onready var interaction_region: Control = (
	$UILayer/WindowBackground
)


# 场景初始化
func _ready() -> void:
	# WindowBackground只作为视觉底板和范围参考，
	# 不直接接收Godot GUI鼠标事件。
	interaction_region.mouse_filter = (
		Control.MOUSE_FILTER_IGNORE
	)

	# 配置透明、无边框和置顶窗口。
	configure_window()

	# 等待Control完成第一次布局。
	await get_tree().process_frame

	# 将窗口放置到当前显示器底部。
	place_window_at_bottom()

	# 移动窗口后，再次等待UI完成布局。
	await get_tree().process_frame
	await get_tree().process_frame

	# 根据底板范围设置系统级鼠标交互区域。
	update_mouse_passthrough_region()

	# 窗口尺寸发生变化时，重新计算交互区域。
	if not get_window().size_changed.is_connected(
		_on_window_size_changed
	):
		get_window().size_changed.connect(
			_on_window_size_changed
		)

	# WindowBackground本身尺寸变化时，
	# 也重新计算交互区域。
	if not interaction_region.resized.is_connected(
		_on_interaction_region_resized
	):
		interaction_region.resized.connect(
			_on_interaction_region_resized
		)

	print("窗口位置：", get_window().position)
	print("窗口尺寸：", get_window().size)
	print(
		"鼠标交互区域：",
		interaction_region.get_global_rect()
	)


# 配置系统窗口属性
func configure_window() -> void:
	var window := get_window()

	# 使用普通窗口模式。
	window.mode = Window.MODE_WINDOWED

	# 移除Windows系统标题栏和边框。
	window.borderless = true

	# 开启透明窗口。
	window.transparent = true
	get_viewport().transparent_bg = true

	# 默认保持在其他窗口上方。
	window.always_on_top = true

	# 不能开启整个窗口的完全鼠标穿透。
	# 否则按钮和游戏物体都无法点击。
	window.mouse_passthrough = false

	# 启动阶段暂时清空局部穿透区域。
	# UI完成布局后再计算有效区域。
	window.mouse_passthrough_polygon = (
		PackedVector2Array()
	)


# 将窗口放置到当前显示器底部
func place_window_at_bottom() -> void:
	# 获取窗口当前所在显示器。
	var screen_id := (
		DisplayServer.window_get_current_screen()
	)

	# 获取排除Windows任务栏后的可用桌面范围。
	var usable_rect := (
		DisplayServer.screen_get_usable_rect(
			screen_id
		)
	)

	# 获取当前游戏窗口尺寸。
	var window_size := get_window().size

	# 默认放置在显示器可用区域左侧。
	var target_x := usable_rect.position.x

	# 根据设置决定是否水平居中。
	if center_horizontally:
		target_x = (
			usable_rect.position.x
			+ int(
				(
					usable_rect.size.x
					- window_size.x
				) / 2.0
			)
		)

	# 防止窗口左侧超出当前显示器。
	target_x = maxi(
		target_x,
		usable_rect.position.x
	)

	# 将游戏窗口底部贴住桌面可用区域底部。
	var target_y := (
		usable_rect.position.y
		+ usable_rect.size.y
		- window_size.y
		- bottom_margin
	)

	get_window().position = Vector2i(
		target_x,
		target_y
	)


# 根据WindowBackground设置系统级交互区域
func update_mouse_passthrough_region() -> void:
	# 获取底板相对于游戏窗口的矩形。
	var rect: Rect2 = (
		interaction_region.get_global_rect()
	)

	# 获取整个游戏窗口的有效矩形。
	var window_rect := Rect2(
		Vector2.ZERO,
		Vector2(get_window().size)
	)

	# 防止底板范围超出游戏窗口。
	rect = rect.intersection(window_rect)

	# 防止错误尺寸导致整个窗口失去交互。
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		push_error(
			"WindowBackground尺寸异常，"
			+ "暂时关闭局部鼠标穿透"
		)

		get_window().mouse_passthrough_polygon = (
			PackedVector2Array()
		)

		return

	# 获取矩形的四个顶点。
	var top_left := rect.position

	var top_right := Vector2(
		rect.end.x,
		rect.position.y
	)

	var bottom_right := rect.end

	var bottom_left := Vector2(
		rect.position.x,
		rect.end.y
	)

	# 多边形内部由Godot接收点击。
	# 多边形外部穿透到桌面和其他软件。
	get_window().mouse_passthrough_polygon = (
		PackedVector2Array([
			top_left,
			top_right,
			bottom_right,
			bottom_left
		])
	)

	print("已更新鼠标交互区域：", rect)


# 窗口尺寸发生变化
func _on_window_size_changed() -> void:
	# 等待Control根据新窗口尺寸完成布局。
	await get_tree().process_frame

	update_mouse_passthrough_region()


# WindowBackground尺寸发生变化
func _on_interaction_region_resized() -> void:
	# resized可能在布局过程中连续触发，
	# 延迟到本帧结束后再更新。
	call_deferred(
		"update_mouse_passthrough_region"
	)


# 切换窗口置顶
func _on_always_on_the_top_check_box_toggled(
	toggled_on: bool
) -> void:
	get_window().always_on_top = toggled_on


# 最小化窗口
func _on_minimize_button_pressed() -> void:
	get_window().mode = Window.MODE_MINIMIZED


# 按住DragButton时拖动系统窗口
func _on_drag_button_gui_input(
	event: InputEvent
) -> void:
	if event is not InputEventMouseButton:
		return

	var mouse_event := (
		event as InputEventMouseButton
	)

	if (
		mouse_event.button_index
		== MOUSE_BUTTON_LEFT
		and mouse_event.pressed
	):
		DisplayServer.window_start_drag()


# 退出游戏
func _on_exit_button_pressed() -> void:
	get_tree().quit()
	

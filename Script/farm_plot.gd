class_name FarmPlot
extends Area2D


enum PlotState {
	EMPTY,
	GROWING,
	MATURE
}


@export var plot_index: int = 1

@export_group("员工收获")
@export var worker_harvest_enabled: bool = true
@export var show_worker_reservation: bool = true
var worker_reserved_by: StringName = &""
var worker_crop_revision: int = 0
var _worker_badge: Label


# 当前农田状态
var current_state: int = PlotState.EMPTY

# 当前农田种植的完整商品配置
var planted_crop_data: ShopItemData = null

# 距离成熟的剩余时间
var remaining_time: float = 0.0
var pending_harvest: int = -1


@onready var plot_visual: TextureRect = (
	$PlotVisual
)

@onready var state_label: Label = (
	$StateLabel
)

@onready var growth_bar: ProgressBar = (
	get_node_or_null("GrowthBar")
	as ProgressBar
)

@onready var work_point: Marker2D = (
	$WorkPoint
)


func _ready() -> void:
	# Area2D必须允许接收鼠标输入
	input_pickable = true
	_worker_badge = Label.new()
	_worker_badge.name = "WorkerReservationLabel"
	_worker_badge.position = Vector2(0, -15)
	_worker_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_worker_badge.add_theme_font_size_override("font_size", 10)
	_worker_badge.modulate = Color("efc56b")
	add_child(_worker_badge)

	update_visual()


func _process(delta: float) -> void:
	if current_state != PlotState.GROWING:
		return

	remaining_time = maxf(
		remaining_time - delta * Technology.rate("grow"),
		0.0
	)

	if remaining_time <= 0.0:
		current_state = PlotState.MATURE

	update_visual()


func _input_event(
	_viewport: Node,
	event: InputEvent,
	_shape_index: int
) -> void:
	if event is not InputEventMouseButton:
		return

	var mouse_event: InputEventMouseButton = (
		event as InputEventMouseButton
	)

	if (
		mouse_event.button_index
		!= MOUSE_BUTTON_LEFT
	):
		return

	if not mouse_event.pressed:
		return

	handle_plot_click()

	get_viewport().set_input_as_handled()


func handle_plot_click() -> void:
	match current_state:
		PlotState.EMPTY:
			open_seed_picker()

		PlotState.GROWING:
			print(
				"农田%d尚未成熟，剩余%s"
				% [
					plot_index,
					format_remaining_time()
				]
			)

		PlotState.MATURE:
			harvest_crop()


# 点击空农田时打开库存种苗选择界面
func open_seed_picker() -> void:
	var current_scene: Node = (
		get_tree().current_scene
	)

	if current_scene == null:
		push_error(
			"当前没有正在运行的主场景"
		)
		return

	# 根据截图中的实际层级直接查找
	var picker_node: Node = (
		current_scene.get_node_or_null(
			"UILayer/SeedPickerUI"
		)
	)

	if picker_node == null:
		push_error(
			"没有在MainScene/UILayer下找到SeedPickerUI"
		)

		print(
			"当前运行场景：",
			current_scene.name
		)

		# 在输出中显示实际运行的节点树
		current_scene.print_tree_pretty()

		state_label.text = (
			"农田%d\n没有找到种苗选择界面"
			% plot_index
		)

		return

	var picker: SeedPickerUI = (
		picker_node as SeedPickerUI
	)

	if picker == null:
		push_error(
			"找到了SeedPickerUI节点，"
			+ "但根节点没有挂载seed_picker_ui.gd"
		)

		state_label.text = (
			"农田%d\n种苗选择脚本配置错误"
			% plot_index
		)

		return

	print(
		"成功找到种苗选择界面：",
		picker.get_path()
	)

	picker.open_for_plot(self)


# 玩家在种苗选择界面中点击种苗后调用
func plant_seed(
	item_data: ShopItemData
) -> bool:
	# 只有空农田可以种植
	if current_state != PlotState.EMPTY:
		print(
			"农田%d已经被占用"
			% plot_index
		)

		return false

	if item_data == null:
		push_error(
			"尝试种植空的ShopItemData"
		)

		return false

	if item_data.item_id == &"":
		push_error(
			"ShopItemData没有配置item_id"
		)

		return false

	if item_data.harvest_item_id == &"":
		push_error(
			"ShopItemData没有配置harvest_item_id"
		)

		return false

	var seed_amount: int = (
		GameState.get_item_count(
			item_data.item_id
		)
	)

	if seed_amount <= 0:
		print(
			"库存中没有种苗：",
			item_data.item_id
		)

		return false

	# 扣除一个对应种苗
	var removed_successfully: bool = (
		GameState.try_remove_item(
			item_data.item_id,
			1
		)
	)

	if not removed_successfully:
		print(
			"扣除种苗失败：",
			item_data.item_id
		)

		return false

	# 保存当前农田种植的数据
	planted_crop_data = item_data

	remaining_time = maxf(
		item_data.growth_duration,
		0.1
	)

	current_state = PlotState.GROWING

	print(
		"农田%d种下：%s，剩余库存：%d"
		% [
			plot_index,
			get_crop_display_name(),
			GameState.get_item_count(
				item_data.item_id
			)
		]
	)

	update_visual()

	return true


func harvest_crop() -> void:
	_perform_harvest()


func can_worker_harvest() -> bool:
	return worker_harvest_enabled and is_mature() and planted_crop_data != null and planted_crop_data.harvest_item_id != &""


func reserve_for_worker(worker_id: StringName) -> bool:
	if worker_id == &"" or not can_worker_harvest():
		return false
	if worker_reserved_by != &"" and worker_reserved_by != worker_id:
		return false
	worker_reserved_by = worker_id
	if _worker_badge != null:
		_worker_badge.text = "员工处理中" if show_worker_reservation else ""
	return true


func cancel_worker_reservation(worker_id: StringName) -> void:
	if worker_reserved_by == worker_id:
		worker_reserved_by = &""
		if _worker_badge != null:
			_worker_badge.text = ""


func worker_harvest(worker_id: StringName, capacity: int = 0) -> Dictionary:
	if worker_id == &"" or worker_reserved_by != worker_id or not can_worker_harvest():
		return {}
	return _perform_harvest(capacity)

func _perform_harvest(capacity: int = 0) -> Dictionary:
	if current_state != PlotState.MATURE:
		return {}
	if planted_crop_data == null:
		push_error(
			"农田成熟但没有planted_crop_data"
		)

		reset_plot()
		return {}
	if planted_crop_data.harvest_item_id == &"":
		push_error(
			"ShopItemData没有配置harvest_item_id"
		)

		return {}
	var minimum_amount: int = maxi(
		mini(
			planted_crop_data.harvest_min,
			planted_crop_data.harvest_max
		),
		1
	)

	var maximum_amount: int = maxi(
		maxi(
			planted_crop_data.harvest_min,
			planted_crop_data.harvest_max
		),
		minimum_amount
	)

	var final_amount: int = randi_range(
		minimum_amount,
		maximum_amount
	)

	var crop_name: String = (
		get_crop_display_name()
	)

	var item_id: StringName = planted_crop_data.harvest_item_id
	if pending_harvest < 0:
		pending_harvest = final_amount + (1 if Technology.bonus("harvest", randf()) else 0)
	final_amount = mini(pending_harvest, capacity) if capacity > 0 else pending_harvest
	pending_harvest -= final_amount
	# 先消费成熟状态，再发出库存信号，避免玩家/员工或监听者重入重复结算。
	if pending_harvest == 0:
		reset_plot()
	else:
		worker_reserved_by = &""
		worker_crop_revision += 1
		update_visual()
	GameState.add_item(
		item_id,
		final_amount
	)

	GameState.register_harvest(
		final_amount
	)

	print(
		"农田%d收获：%s × %d"
		% [
			plot_index,
			crop_name,
			final_amount
		]
	)

	return {"item_id": item_id, "amount": final_amount, "display_name": crop_name}


func reset_plot() -> void:
	pending_harvest = -1
	worker_reserved_by = &""
	if _worker_badge != null:
		_worker_badge.text = ""
	worker_crop_revision += 1
	current_state = PlotState.EMPTY

	planted_crop_data = null
	remaining_time = 0.0

	update_visual()


func update_visual() -> void:
	match current_state:
		PlotState.EMPTY:
			plot_visual.modulate = Color(
				1.0,
				1.0,
				1.0,
				1.0
			)

			state_label.text = (
				"农田%d\n空地｜点击选择种苗"
				% plot_index
			)

			if growth_bar != null:
				growth_bar.visible = false

		PlotState.GROWING:
			plot_visual.modulate = Color(
				0.82,
				1.0,
				0.82,
				1.0
			)

			state_label.text = (
				"农田%d｜%s\n剩余 %s"
				% [
					plot_index,
					get_crop_display_name(),
					format_remaining_time()
				]
			)

			if growth_bar != null:
				var total_duration: float = (
					get_growth_duration()
				)

				growth_bar.visible = true
				growth_bar.min_value = 0.0
				growth_bar.max_value = total_duration

				growth_bar.value = clampf(
					total_duration
					- remaining_time,
					0.0,
					total_duration
				)

		PlotState.MATURE:
			plot_visual.modulate = Color(
				1.0,
				0.86,
				0.52,
				1.0
			)

			state_label.text = (
				"农田%d｜%s\n可以收获"
				% [
					plot_index,
					get_crop_display_name()
				]
			)
			if pending_harvest >= 0:
				state_label.text += " · 剩余%d个" % pending_harvest

			if growth_bar != null:
				growth_bar.visible = true
				growth_bar.value = (
					growth_bar.max_value
				)


func get_growth_duration() -> float:
	if planted_crop_data == null:
		return 0.1

	return maxf(
		planted_crop_data.growth_duration,
		0.1
	)


func get_crop_display_name() -> String:
	if planted_crop_data == null:
		return "未知作物"

	if not planted_crop_data.crop_display_name.is_empty():
		return (
			planted_crop_data.crop_display_name
		)

	if not planted_crop_data.display_name.is_empty():
		return (
			planted_crop_data.display_name
		)

	return String(
		planted_crop_data.item_id
	)


func format_remaining_time() -> String:
	var total_seconds: int = int(
		ceil(
			maxf(
				remaining_time / Technology.rate("grow"),
				0.0
			)
		)
	)

	var minutes: int = int(
		total_seconds / 60.0
	)

	var seconds: int = (
		total_seconds % 60
	)

	return "%02d:%02d" % [
		minutes,
		seconds
	]


# 员工系统读取农田工作位置
func get_work_position() -> Vector2:
	return work_point.global_position


# 其他系统读取农田状态
func get_plot_state() -> int:
	return current_state


func get_planted_item_data() -> ShopItemData:
	return planted_crop_data


func get_remaining_time() -> float:
	return remaining_time


func is_empty() -> bool:
	return (
		current_state
		== PlotState.EMPTY
	)


func is_growing() -> bool:
	return (
		current_state
		== PlotState.GROWING
	)


func is_mature() -> bool:
	return (
		current_state
		== PlotState.MATURE
	)

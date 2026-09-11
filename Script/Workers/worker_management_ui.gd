extends CanvasLayer

@export var show_debug_controls: bool = true
var worker: FactoryWorker
var manager: WorkerTaskManager
var _target_ids: Array[StringName] = []
var _workers: Array[FactoryWorker] = []

@onready var panel: PanelContainer = $Panel
@onready var employee_list: OptionButton = $Panel/Margin/Content/EmployeeList
@onready var details: Label = $Panel/Margin/Content/Details
@onready var enabled_toggle: CheckBox = $Panel/Margin/Content/Flags/Enabled
@onready var auto_toggle: CheckBox = $Panel/Margin/Content/Flags/Automatic
@onready var speed: SpinBox = $Panel/Margin/Content/Settings/Speed
@onready var work_speed: SpinBox = $Panel/Margin/Content/Settings/WorkSpeed
@onready var targets: OptionButton = $Panel/Margin/Content/Debug/Targets
@onready var message: Label = $Panel/Margin/Content/Message

func _enter_tree() -> void:
	add_to_group(&"worker_management_ui")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel.hide()
	$OpenButton.pressed.connect(_open_first)
	$Panel/Margin/Content/Close.pressed.connect(panel.hide)
	employee_list.item_selected.connect(_select_employee)
	enabled_toggle.toggled.connect(_enable_worker)
	auto_toggle.toggled.connect(_set_auto)
	speed.value_changed.connect(func(value: float):
		if is_instance_valid(worker): worker.config.move_speed = value)
	work_speed.value_changed.connect(func(value: float):
		if is_instance_valid(worker): worker.config.work_speed_multiplier = value)
	$Panel/Margin/Content/Debug/Buttons/Move.pressed.connect(_test_move)
	$Panel/Margin/Content/Debug/Buttons/Task.pressed.connect(_test_task)
	$Panel/Margin/Content/Debug/Buttons/Stop.pressed.connect(_cancel)
	$Panel/Margin/Content/Debug/Navigation.toggled.connect(func(value: bool):
		if is_instance_valid(manager):
			manager.navigation.show_debug_grid = value
			manager.navigation.queue_redraw())
	$Panel/Margin/Content/Pause.toggled.connect(func(value: bool): get_tree().paused = value)
	$Panel/Margin/Content/Debug.visible = show_debug_controls

func _open_first() -> void:
	for child in get_parent().get_children():
		if child is FactoryWorker:
			open_for_worker(child)
			return

func open_for_worker(value: FactoryWorker) -> void:
	worker = value
	manager = worker.manager
	panel.show()
	employee_list.clear()
	_workers.clear()
	for child in worker.get_parent().get_children():
		if child is FactoryWorker:
			_workers.append(child)
			employee_list.add_item("%s（%s）" % [child.config.display_name, child.worker_id])
	employee_list.select(_workers.find(worker))
	targets.clear()
	_target_ids.clear()
	if manager != null:
		for data in manager.navigation.targets:
			if data == null:
				continue
			_target_ids.append(data.target_id)
			targets.add_item(data.display_name if not data.display_name.is_empty() else String(data.target_id))
	enabled_toggle.set_pressed_no_signal(worker.config.enabled)
	auto_toggle.set_pressed_no_signal(worker.config.automatic_tasks)
	speed.set_value_no_signal(worker.config.move_speed)
	work_speed.set_value_no_signal(worker.config.work_speed_multiplier)
	message.text = "移速即时生效，工作倍率用于下一次工作。"

func _select_employee(index: int) -> void:
	if index >= 0 and index < _workers.size() and is_instance_valid(_workers[index]):
		open_for_worker(_workers[index])

func _process(_delta: float) -> void:
	if not panel.visible:
		return
	if not is_instance_valid(worker):
		details.text = "员工已离开场景"
		return
	var task_text := "无"
	if worker.current_task != null:
		task_text = "%s → %s" % [worker.current_task.title(), worker.current_task.target_id]
	elif worker.manual_target_id != &"":
		task_text = "移动测试 → %s" % worker.manual_target_id
	var queued := 0
	var claimed := 0
	if is_instance_valid(manager):
		for task in manager.tasks:
			if task.claimed_by == &"": queued += 1
			else: claimed += 1
	details.text = "状态：%s\n任务：%s\n工作剩余：%.1f秒 · 完成：%d\n待领取：%d · 已领取：%d\n搬运容量：%d（本阶段收获直接入背包）" % [worker.state_text(), task_text, worker.remaining_work, worker.completed_count, queued, claimed, worker.config.carry_capacity]
	$Panel/Margin/Content/Pause.set_pressed_no_signal(get_tree().paused)
	if worker.last_failure != "":
		message.text = worker.last_failure

func _enable_worker(value: bool) -> void:
	if not is_instance_valid(worker): return
	worker.config.enabled = value
	if not value: worker.stop_work()

func _set_auto(value: bool) -> void:
	if not is_instance_valid(worker): return
	worker.config.automatic_tasks = value
	if not value: worker.cancel_current("已关闭自动接单")

func _test_move() -> void:
	if not is_instance_valid(worker) or targets.selected < 0: return
	worker.move_to_target(_target_ids[targets.selected])
	auto_toggle.set_pressed_no_signal(false)
	message.text = "移动测试期间关闭自动接单，完成后可重新勾选。"

func _test_task() -> void:
	if not is_instance_valid(manager) or targets.selected < 0: return
	if manager.add_test_task(_target_ids[targets.selected]):
		worker.config.automatic_tasks = true
		auto_toggle.set_pressed_no_signal(true)
		message.text = "已添加测试工作，按任务优先级领取。"
	else:
		message.text = "该目标已有任务，或目标已失效。"

func _cancel() -> void:
	if not is_instance_valid(worker): return
	worker.config.automatic_tasks = false
	worker.cancel_current("已取消当前任务，自动接单已关闭")
	auto_toggle.set_pressed_no_signal(false)

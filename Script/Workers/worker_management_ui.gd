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
	_setup_automation_controls()
	process_mode = Node.PROCESS_MODE_ALWAYS
	panel.hide()
	$OpenButton.pressed.connect(open_management)
	$Panel/Margin/Content/Close.pressed.connect(func():
		panel.hide()
		$AutomationPanel.hide())
	$AutomationPanel/Margin/Content/Close.pressed.connect(func():
		$AutomationPanel.hide())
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

func open_management() -> void:
	_open_first()

func open_recipe_management() -> void:
	for child in get_parent().get_children():
		if child is FactoryWorker:
			worker = child
			manager = worker.manager
			panel.hide()
			_refresh_automation_controls()
			return

func _open_first() -> void:
	for child in get_parent().get_children():
		if child is FactoryWorker:
			open_for_worker(child)
			return

func open_for_worker(value: FactoryWorker) -> void:
	worker = value
	manager = worker.manager
	panel.show()
	$AutomationPanel.hide()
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
	_refresh_worker_count_controls()
	message.text = "移速即时生效，工作倍率用于下一次工作。"

func _select_employee(index: int) -> void:
	if index >= 0 and index < _workers.size() and is_instance_valid(_workers[index]):
		open_for_worker(_workers[index])

func _process(_delta: float) -> void:
	_refresh_recipe_entry_button()
	if not panel.visible and not $AutomationPanel.visible:
		return
	if is_instance_valid(manager) and $AutomationPanel.visible:
		$AutomationPanel/Margin/Content/Status.text = manager.production_status if manager.automatic_production else "自动生产未开启"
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
	details.text = "状态：%s\n任务：%s\n工作剩余：%.1f秒 · 完成：%d\n待领取：%d · 已领取：%d\n移动速度：%.0f · 每次收取上限：%d（含科技加成）" % [worker.state_text(), task_text, worker.remaining_work, worker.completed_count, queued, claimed, worker.effective_move_speed(), worker.effective_carry_capacity()]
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


func _setup_automation_controls() -> void:
	$AutomationPanel.hide()
	$AutomationPanel/Margin/Content/Enabled.toggled.connect(_change_production)
	$AutomationPanel/Margin/Content/Recipe.item_selected.connect(_select_production_recipe)
	$AutomationPanel/Margin/Content/AutoBuy.toggled.connect(func(value: bool):
		if is_instance_valid(manager): manager.set_auto_buy_seeds(value))
	$Panel/Margin/Content/CustomCount.toggled.connect(_change_worker_count)
	$Panel/Margin/Content/CountRow/Apply.pressed.connect(func():
		_change_worker_count($Panel/Margin/Content/CustomCount.button_pressed))

func _refresh_automation_controls() -> void:
	if not is_instance_valid(manager):
		return
	var choice: OptionButton = $AutomationPanel/Margin/Content/Recipe
	choice.clear()
	choice.add_item("请选择自动生产配方")
	choice.set_item_metadata(0, &"")
	var selected_index := 0
	var maker := manager.navigation.resolve_target(&"chocolate_maker") as EssenceExtractor
	if maker != null:
		for recipe in maker.available_recipes:
			if recipe == null or not RecipeResearch.unlocked(recipe):
				continue
			choice.add_item(recipe.display_name)
			choice.set_item_metadata(choice.item_count - 1, recipe.recipe_id)
			choice.set_item_icon(choice.item_count - 1, recipe.output_icon)
			if recipe.recipe_id == manager.production_recipe_id:
				selected_index = choice.item_count - 1
	choice.select(selected_index)
	$AutomationPanel/Margin/Content/Enabled.set_pressed_no_signal(manager.automatic_production)
	$AutomationPanel/Margin/Content/AutoBuy.set_pressed_no_signal(manager.auto_buy_seeds)
	$AutomationPanel.show()
	_refresh_recipe_entry_button()

func _change_production(value: bool) -> void:
	if not is_instance_valid(manager):
		return
	var choice: OptionButton = $AutomationPanel/Margin/Content/Recipe
	var recipe_id := _selected_recipe_id(choice)
	if recipe_id == &"":
		$AutomationPanel/Margin/Content/Enabled.set_pressed_no_signal(false)
		manager.set_production(false, &"")
		manager.production_status = "请先选择要生产的巧克力"
		return
	manager.set_auto_buy_seeds($AutomationPanel/Margin/Content/AutoBuy.button_pressed)
	manager.set_production(value, recipe_id)
	_refresh_recipe_entry_button()
	if is_instance_valid(worker):
		auto_toggle.set_pressed_no_signal(worker.config.automatic_tasks)

func _select_production_recipe(index: int) -> void:
	if not is_instance_valid(manager):
		return
	var choice: OptionButton = $AutomationPanel/Margin/Content/Recipe
	if index < 0 or index >= choice.item_count:
		return
	var recipe_id := StringName(choice.get_item_metadata(index))
	if recipe_id == &"":
		$AutomationPanel/Margin/Content/Enabled.set_pressed_no_signal(false)
		manager.set_production(false, &"")
		manager.production_status = "请先选择要生产的巧克力"
		return
	# Choosing a concrete recipe is the user's start action; do not require a
	# second, easy-to-miss checkbox click before employees begin working.
	$AutomationPanel/Margin/Content/Enabled.set_pressed_no_signal(true)
	manager.set_auto_buy_seeds($AutomationPanel/Margin/Content/AutoBuy.button_pressed)
	manager.set_production(true, recipe_id)
	_refresh_recipe_entry_button()
	if is_instance_valid(worker):
		auto_toggle.set_pressed_no_signal(worker.config.automatic_tasks)

func _selected_recipe_id(choice: OptionButton) -> StringName:
	if choice.selected < 0 or choice.selected >= choice.item_count:
		return &""
	return StringName(choice.get_item_metadata(choice.selected))

func _refresh_recipe_entry_button() -> void:
	if not is_instance_valid(manager):
		return
	var factory := get_parent().get_parent().get_parent().get_parent()
	var entry := factory.get_node_or_null("UILayer/InteractiveFrame/QuickActionsMargin/QuickActions/RecipeButton") as Button
	if entry == null:
		return
	entry.text = "配方管理"
	entry.icon = null
	var maker := manager.navigation.resolve_target(&"chocolate_maker") as EssenceExtractor
	if maker == null:
		return
	for recipe in maker.available_recipes:
		if recipe != null and recipe.recipe_id == manager.production_recipe_id:
			entry.text = "生产：" + recipe.display_name + ("" if manager.automatic_production else "（暂停）")
			entry.icon = recipe.output_icon
			return

func _refresh_worker_count_controls() -> void:
	if not is_instance_valid(manager):
		return
	$Panel/Margin/Content/CustomCount.set_pressed_no_signal(manager.custom_worker_count_enabled)
	$Panel/Margin/Content/CountRow/Count.set_value_no_signal(manager.desired_worker_count)
	$Panel/Margin/Content/CountRow/Count.editable = manager.custom_worker_count_enabled

func _change_worker_count(custom: bool) -> void:
	if not is_instance_valid(manager):
		return
	var amount := int($Panel/Margin/Content/CountRow/Count.value)
	manager.set_custom_workers(custom, amount)
	var available := manager.get_workers()
	if available.is_empty():
		return
	open_for_worker(worker if is_instance_valid(worker) and worker.is_inside_tree() else available[0])

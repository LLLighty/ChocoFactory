class_name WorkerTaskManager
extends Node

signal tasks_changed

enum TieBreak { OLDEST, NEAREST }

@export_group("任务发现")
@export var enabled: bool = true
@export var automatic_harvest: bool = true
@export_range(0.05, 10.0, 0.05) var scan_interval: float = 0.5
@export_range(0, 10000, 1) var harvest_priority: int = 80
@export_range(0.0, 600.0, 0.1) var harvest_duration: float = 2.0
@export var tie_break: TieBreak = TieBreak.OLDEST
@export_range(1, 1000, 1) var max_pending_tasks: int = 100

@export_group("失败与测试")
@export_range(0.1, 600.0, 0.1) var retry_cooldown: float = 5.0
@export_range(1, 100, 1) var failures_before_backoff: int = 3
@export_range(0.1, 3600.0, 0.1) var target_backoff: float = 30.0
@export_range(0, 10000, 1) var test_priority: int = 100
@export_range(0.0, 600.0, 0.1) var test_duration: float = 1.0

@export_group("自动生产")
@export var automatic_production: bool = false
@export var production_recipe_id: StringName = &""
@export var auto_buy_seeds: bool = true
@export var plant_priority: int = 60
@export var machine_priority: int = 70
@export var production_work_duration: float = 1.0
@export var custom_worker_count_enabled: bool = false
@export_range(1, 20, 1) var desired_worker_count: int = 1
var plan_revision: int = 0
var production_status: String = "自动生产未开启"
var planner: ProductionPlanner

var tasks: Array[WorkerTask] = []
var completed_count: int = 0
var cancelled_count: int = 0
var failure_count: int = 0
var last_event: String = "等待成熟农田"
var _next_id: int = 1
var _scan_time: float = 0.0
var _clock: float = 0.0
var _cooldowns: Dictionary = {}
var _target_backoffs: Dictionary = {}
var _workers: Dictionary = {}

@onready var navigation: WorkerNavigation = $"../Navigation"

func _ready() -> void:
	planner = ProductionPlanner.new(self)
	add_to_group(&"worker_task_managers")
	process_mode = Node.PROCESS_MODE_PAUSABLE

func _process(delta: float) -> void:
	_clock += delta
	_scan_time -= delta
	if _scan_time <= 0.0:
		_scan_time = maxf(0.05, scan_interval)
		scan_tasks()

func register_worker(worker: Node) -> bool:
	if worker.worker_id == &"":
		return false
	var existing: WeakRef = _workers.get(worker.worker_id)
	if existing != null and existing.get_ref() != null and existing.get_ref() != worker:
		return false
	_workers[worker.worker_id] = weakref(worker)
	return true

func scan_tasks() -> void:
	for task in tasks.duplicate():
		if not is_task_valid(task):
			_remove(task, "目标已变化或已被玩家处理")
		elif task.claimed_by != &"" and (task.worker_ref == null or task.worker_ref.get_ref() == null):
			_release_target(task)
			task.claimed_by = &""
			task.worker_ref = null
	if enabled and automatic_production:
		planner.scan()
	if not enabled or not automatic_harvest:
		return
	for data in navigation.targets:
		if data == null or not data.harvest_enabled or tasks.size() >= max_pending_tasks:
			continue
		var target := navigation.resolve_target(data.target_id)
		if target == null or not target.has_method("can_worker_harvest") or not target.can_worker_harvest():
			continue
		if float(_target_backoffs.get(data.target_id, 0.0)) > _clock:
			continue
		var exists := false
		for task in tasks:
			if task.target_id == data.target_id:
				exists = true
				break
		if exists:
			continue
		var task := _new_task(data.target_id, WorkerTask.Kind.HARVEST)
		task.crop_revision = target.worker_crop_revision
		task.priority = data.harvest_priority if data.harvest_priority >= 0 else harvest_priority
		task.work_duration = data.harvest_duration if data.harvest_duration >= 0.0 else harvest_duration
		tasks.append(task)
	tasks_changed.emit()

func _new_task(id: StringName, kind: WorkerTask.Kind) -> WorkerTask:
	var task := WorkerTask.new()
	task.task_id = _next_id
	_next_id += 1
	task.target_id = id
	task.target_ref = weakref(navigation.resolve_target(id))
	task.kind = kind
	return task

func add_test_task(id: StringName) -> bool:
	if navigation.resolve_target(id) == null or tasks.size() >= max_pending_tasks:
		return false
	for task in tasks:
		if task.target_id == id:
			return false
	var task := _new_task(id, WorkerTask.Kind.TEST)
	task.priority = test_priority
	task.work_duration = test_duration
	tasks.append(task)
	tasks_changed.emit()
	return true

func is_task_valid(task: WorkerTask) -> bool:
	if task == null:
		return false
	var target := task.target()
	var data := navigation.get_definition(task.target_id)
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion() or data == null or navigation.resolve_target(task.target_id) != target:
		return false
	if task.kind == WorkerTask.Kind.HARVEST:
		return automatic_harvest and data.harvest_enabled and target.can_worker_harvest() and target.worker_crop_revision == task.crop_revision
	if task.kind >= WorkerTask.Kind.PLANT:
		return planner.valid(task)
	return true

func _eligible(task: WorkerTask, worker: Node) -> bool:
	if task.claimed_by != &"" or not is_task_valid(task):
		return false
	# Only one planting task runs at a time, in plot order even with multiple workers.
	if task.kind == WorkerTask.Kind.PLANT:
		for other in tasks:
			if other != task and other.kind == WorkerTask.Kind.PLANT and is_task_valid(other):
				if other.claimed_by != &"" or other.target().plot_index < task.target().plot_index:
					return false
	if (worker.config.allowed_task_types & (1 << task.kind)) == 0:
		return false
	if not worker.config.allowed_target_ids.is_empty() and not worker.config.allowed_target_ids.has(task.target_id):
		return false
	var key := String(worker.worker_id) + ":" + String(task.target_id)
	return float(_cooldowns.get(key, 0.0)) <= _clock

func request_task(worker: Node) -> WorkerTask:
	if not enabled or not worker.config.enabled or not worker.config.unlocked:
		return null
	for held in tasks:
		if held.claimed_by == worker.worker_id:
			return null
	var selected: WorkerTask = null
	for task in tasks:
		if not _eligible(task, worker):
			continue
		if selected == null or task.priority > selected.priority:
			selected = task
		elif task.priority == selected.priority:
			if tie_break == TieBreak.NEAREST:
				if worker.global_position.distance_to(navigation.get_work_position(task.target_id)) < worker.global_position.distance_to(navigation.get_work_position(selected.target_id)):
					selected = task
			elif task.task_id < selected.task_id:
				selected = task
	if selected == null:
		return null
	if selected.kind == WorkerTask.Kind.HARVEST and not selected.target().reserve_for_worker(worker.worker_id):
		return null
	selected.claimed_by = worker.worker_id
	selected.worker_ref = weakref(worker)
	last_event = "%s领取%s" % [worker.config.display_name, selected.title()]
	tasks_changed.emit()
	return selected

func owns(task: WorkerTask, worker_id: StringName) -> bool:
	return task != null and tasks.has(task) and task.claimed_by == worker_id and is_task_valid(task)

func complete(task: WorkerTask, worker_id: StringName) -> bool:
	if task == null or not tasks.has(task) or task.claimed_by != worker_id:
		return false
	completed_count += 1
	last_event = "完成：%s / %s" % [task.title(), task.target_id]
	_release_target(task)
	tasks.erase(task)
	tasks_changed.emit()
	return true

func release(task: WorkerTask, worker_id: StringName, reason: String, failed: bool = false) -> void:
	if task == null or not tasks.has(task) or task.claimed_by != worker_id:
		return
	_release_target(task)
	task.claimed_by = &""
	task.worker_ref = null
	task.last_failure = reason
	last_event = reason
	var key := String(worker_id) + ":" + String(task.target_id)
	_cooldowns[key] = _clock + maxf(0.1, retry_cooldown)
	if failed:
		failure_count += 1
		task.failure_count += 1
		if task.failure_count >= maxi(1, failures_before_backoff):
			_target_backoffs[task.target_id] = _clock + maxf(0.1, target_backoff)
			tasks.erase(task)
	else:
		cancelled_count += 1
	if task.kind == WorkerTask.Kind.TEST or not is_task_valid(task):
		tasks.erase(task)
	tasks_changed.emit()

func _release_target(task: WorkerTask) -> void:
	var target := task.target()
	if is_instance_valid(target) and target.has_method("cancel_worker_reservation"):
		target.cancel_worker_reservation(task.claimed_by)

func _remove(task: WorkerTask, reason: String) -> void:
	_release_target(task)
	tasks.erase(task)
	cancelled_count += 1
	last_event = reason

func cancel_all() -> void:
	for task in tasks.duplicate():
		_remove(task, "已清空任务")
	tasks_changed.emit()

func _exit_tree() -> void:
	for task in tasks:
		_release_target(task)


func set_production(enabled_plan: bool, recipe_id: StringName) -> void:
	automatic_production = enabled_plan and recipe_id != &""
	production_recipe_id = recipe_id
	plan_revision += 1
	for task in tasks.duplicate():
		if task.kind >= WorkerTask.Kind.PLANT:
			_remove(task, "生产计划已更改")
	if automatic_production:
		production_status = "准备自动生产所选巧克力"
		automatic_harvest = true
		for worker in get_workers():
			worker.config.allowed_task_types |= 29
			worker.config.automatic_tasks = true
			if worker.manual_target_id != &"":
				worker.cancel_current("开始自动生产")
	_scan_time = 0.0

func set_auto_buy_seeds(value: bool) -> void:
	auto_buy_seeds = value
	_scan_time = 0.0
	if automatic_production:
		production_status = "种苗不足时将自动购买" if value else "自动购买种苗已关闭"

func get_workers() -> Array[FactoryWorker]:
	var result: Array[FactoryWorker] = []
	for child in get_parent().get_children():
		if child is FactoryWorker:
			result.append(child)
	return result

func set_custom_workers(custom: bool, count: int) -> void:
	custom_worker_count_enabled = custom
	desired_worker_count = clampi(count, 1, 20)
	set_worker_count(desired_worker_count if custom else 1)

func set_worker_count(count: int) -> void:
	count = clampi(count, 1, 20)
	var workers := get_workers()
	while workers.size() > count:
		var removed: FactoryWorker = workers.pop_back()
		removed.cancel_current("员工数量减少")
		_workers.erase(removed.worker_id)
		get_parent().remove_child(removed)
		removed.queue_free()
	while workers.size() < count:
		var index := workers.size() + 1
		var worker: FactoryWorker = preload("res://Scene/Workers/worker.tscn").instantiate()
		worker.name = "Worker" if index == 1 else "Worker_%02d" % index
		worker.worker_id = StringName("worker_%02d" % index)
		worker.position = Vector2(84 + (index - 1) * 24, 300)
		get_parent().add_child(worker)
		worker.config.display_name = "可可工 %d" % index
		workers.append(worker)
	tasks_changed.emit()

class_name FactoryWorker
extends CharacterBody2D

signal selected(worker: FactoryWorker)

enum State { IDLE, MOVING, WORKING, BLOCKED, STOPPED }

@export var worker_id: StringName = &"worker_01"
@export var config: WorkerConfig
@export_node_path("WorkerTaskManager") var manager_path: NodePath = ^"../TaskManager"

var state: State = State.IDLE
var current_task: WorkerTask
var manual_target_id: StringName = &""
var remaining_work: float = 0.0
var last_failure: String = ""
var completed_count: int = 0
## 后续搬运阶段接入，当前恒为空。
var carried_items: Dictionary = {}
var manager: WorkerTaskManager
var navigation: WorkerNavigation
var _path := PackedVector2Array()
var _path_index: int = 0
var _path_revision: int = -1
var _target_position := Vector2.INF
var _query_time: float = 0.0
var _repath_time: float = 0.0
var _stuck_time: float = 0.0
var _travel_time: float = 0.0
var _progress_position: Vector2
var _recovery_time: float = 0.0
var _registered: bool = false

@onready var state_label: Label = $StateLabel
@onready var task_label: Label = $TaskLabel

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	config = config.duplicate(true) as WorkerConfig if config != null else WorkerConfig.new()
	manager = get_node_or_null(manager_path) as WorkerTaskManager
	if manager == null:
		last_failure = "未找到任务管理器"
		state = State.STOPPED
		return
	navigation = manager.navigation
	_registered = manager.register_worker(self)
	if not _registered:
		last_failure = "员工ID为空或重复，请配置唯一 Worker Id"
		state = State.STOPPED
		_refresh_visuals()
		return
	var shape := CircleShape2D.new()
	shape.radius = maxf(1.0, config.body_radius)
	$CollisionShape2D.shape = shape
	_progress_position = global_position
	$ClickArea.gui_input.connect(_on_click)
	_refresh_visuals()

func _on_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		selected.emit(self)
		var panel := get_tree().get_first_node_in_group(&"worker_management_ui")
		if panel != null:
			panel.open_for_worker(self)
		$ClickArea.accept_event()

func _physics_process(delta: float) -> void:
	velocity = Vector2.ZERO
	if not _registered:
		return
	if not config.enabled or not config.unlocked:
		if current_task != null or manual_target_id != &"":
			cancel_current("员工已停工")
		state = State.STOPPED
		_refresh_visuals()
		return
	if state == State.STOPPED:
		state = State.IDLE
	if current_task != null and (not manager.enabled or not manager.owns(current_task, worker_id)):
		cancel_current("目标失效、任务关闭或已被玩家处理")
		_refresh_visuals()
		return
	if state == State.BLOCKED:
		_recovery_time -= delta
		if _recovery_time <= 0.0:
			state = State.IDLE
	elif state == State.MOVING:
		_move(delta)
	elif state == State.WORKING:
		_work(delta)
	elif state == State.IDLE and config.automatic_tasks and navigation.ready_for_paths:
		_query_time -= delta
		if _query_time <= 0.0:
			_query_time = maxf(0.05, config.task_check_interval)
			current_task = manager.request_task(self)
			if current_task != null:
				_begin_movement()
	_refresh_visuals()

func target_id() -> StringName:
	return current_task.target_id if current_task != null else manual_target_id

func move_to_target(id: StringName) -> bool:
	if not _registered or not config.enabled or not config.unlocked:
		return false
	cancel_current("切换为手动移动测试")
	config.automatic_tasks = false
	manual_target_id = id
	return _begin_movement()

func _begin_movement() -> bool:
	if config.body_radius > navigation.clearance:
		_fail("员工半径大于导航 Clearance，请增大通道安全距离")
		return false
	_target_position = navigation.get_work_position(target_id())
	_recover_if_obstructed()
	_path = navigation.find_path(global_position, _target_position)
	_path_index = 0
	_path_revision = navigation.revision
	_repath_time = maxf(0.1, config.path_refresh_interval)
	if _path.is_empty():
		_fail(navigation.last_error)
		return false
	state = State.MOVING
	last_failure = ""
	_stuck_time = 0.0
	_travel_time = 0.0
	_progress_position = global_position
	return true

func _move(delta: float) -> void:
	_travel_time += delta
	_repath_time -= delta
	var destination := navigation.get_work_position(target_id())
	if not destination.is_finite():
		_fail("目标已删除")
		return
	if _path_revision != navigation.revision or (_repath_time <= 0.0 and destination.distance_to(_target_position) > 1.0):
		# 重规划不重置卡住和总路程超时计时。
		_recover_if_obstructed()
		_path = navigation.find_path(global_position, destination)
		_path_index = 0
		_target_position = destination
		_path_revision = navigation.revision
		_repath_time = maxf(0.1, config.path_refresh_interval)
		if _path.is_empty():
			_fail(navigation.last_error)
			return
	# 按实际移动预算沿路径逐段前进，高移速不会被网格尺寸限速或跨角穿墙。
	var budget := maxf(0.0, config.move_speed) * delta
	while _path_index < _path.size():
		var next_point := _path[_path_index]
		if not navigation.is_walkable(next_point):
			_fail("路径被新障碍阻挡")
			return
		var difference := next_point - global_position
		var tolerance := 0.01 if _path_index < _path.size() - 1 else minf(config.arrival_distance, navigation.cell_size * 0.4)
		if difference.length() <= maxf(0.01, tolerance):
			_path_index += 1
			continue
		if budget <= 0.0:
			break
		var motion := difference.normalized() * minf(budget, difference.length())
		velocity = difference.normalized() * maxf(0.0, config.move_speed)
		var collision := move_and_collide(motion)
		budget -= motion.length()
		if collision != null:
			break
	if _path_index >= _path.size():
		_arrived()
		return
	if global_position.distance_to(_progress_position) >= maxf(0.1, config.progress_distance):
		_progress_position = global_position
		_stuck_time = 0.0
	else:
		_stuck_time += delta
	if _stuck_time >= maxf(0.1, config.stuck_timeout):
		_fail("移动卡住，任务已释放")
	elif _travel_time >= maxf(0.1, config.travel_timeout):
		_fail("前往目标超时，任务已释放")

func _arrived() -> void:
	velocity = Vector2.ZERO
	if current_task == null:
		manual_target_id = &""
		state = State.IDLE
	else:
		state = State.WORKING
		remaining_work = maxf(0.0, current_task.work_duration) / maxf(0.05, config.work_speed_multiplier)

func _work(delta: float) -> void:
	var destination := navigation.get_work_position(target_id())
	if not destination.is_finite():
		_fail("工作目标已删除")
		return
	# 工作中目标被挪动时重新走过去，不隔空收获。
	if global_position.distance_to(destination) > navigation.endpoint_snap_distance + config.arrival_distance:
		_begin_movement()
		return
	remaining_work = maxf(0.0, remaining_work - delta)
	if remaining_work > 0.0:
		return
	var task := current_task
	if not manager.owns(task, worker_id):
		cancel_current("任务已失效")
		return
	if task.kind == WorkerTask.Kind.HARVEST:
		var result: Dictionary = task.target().worker_harvest(worker_id)
		if result.is_empty():
			cancel_current("农田已被处理，未重复收获")
			return
	elif task.kind >= WorkerTask.Kind.PLANT:
		if not manager.planner.execute(task):
			_fail("原料或种苗不足，稍后重试")
			return
	manager.complete(task, worker_id)
	completed_count += 1
	current_task = null
	state = State.IDLE
	_query_time = maxf(0.05, config.task_check_interval)

func cancel_current(reason: String = "已取消任务") -> void:
	if current_task != null and is_instance_valid(manager):
		manager.release(current_task, worker_id, reason)
	current_task = null
	manual_target_id = &""
	_path.clear()
	velocity = Vector2.ZERO
	remaining_work = 0.0
	state = State.IDLE
	last_failure = reason

func stop_work() -> void:
	config.enabled = false
	cancel_current("员工已停工")
	state = State.STOPPED

func _fail(reason: String) -> void:
	if current_task != null:
		manager.release(current_task, worker_id, reason, true)
	current_task = null
	manual_target_id = &""
	_path.clear()
	velocity = Vector2.ZERO
	state = State.BLOCKED
	last_failure = reason
	_recovery_time = maxf(0.0, config.recovery_delay)

func state_text() -> String:
	return ["待机", "前往目标", "工作中", "受阻，等待恢复", "停工"][state]

func _refresh_visuals() -> void:
	state_label.visible = config.show_overhead_labels
	task_label.visible = config.show_overhead_labels
	state_label.add_theme_font_size_override("font_size", config.label_font_size)
	task_label.add_theme_font_size_override("font_size", config.label_font_size)
	state_label.text = "%s · %s" % [config.display_name, state_text()]
	task_label.text = "%s / %s" % [current_task.title(), current_task.target_id] if current_task != null else ("移动测试：%s" % manual_target_id if manual_target_id != &"" else "")
	queue_redraw()

func _draw() -> void:
	if config == null:
		return
	var color := config.working_color if state == State.WORKING else config.body_color
	draw_circle(Vector2(0, -24), 8.0, color.lightened(0.25))
	draw_rect(Rect2(-8, -18, 16, 17), color)
	draw_line(Vector2(-4, -2), Vector2(-4, 2), color.darkened(0.25), 3.0)
	draw_line(Vector2(4, -2), Vector2(4, 2), color.darkened(0.25), 3.0)
	if config.show_path and _path.size() > 1:
		var points := PackedVector2Array()
		for point in _path:
			points.append(to_local(point))
		draw_polyline(points, Color("77dfeb"), 1.0)

func get_state_snapshot() -> Dictionary:
	return {"worker_id": String(worker_id), "position": global_position, "state": state, "task_id": current_task.task_id if current_task != null else -1, "carried_items": carried_items.duplicate(), "enabled": config.enabled, "automatic_tasks": config.automatic_tasks}

func _exit_tree() -> void:
	if current_task != null and is_instance_valid(manager):
		manager.release(current_task, worker_id, "员工离开场景")

func _recover_if_obstructed() -> void:
	if navigation.is_walkable(global_position): return
	var recovered := navigation.recovery_position(global_position)
	if recovered.is_finite():
		global_position = recovered
		_progress_position = recovered
		_stuck_time = 0.0

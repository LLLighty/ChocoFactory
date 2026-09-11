extends Node

var failures: int = 0
var scene: Node
var worker: FactoryWorker
var manager: WorkerTaskManager
var navigation: WorkerNavigation
var ui: CanvasLayer
var game_state: Node
var seed: ShopItemData

func _ready() -> void:
	call_deferred("run")

func check(value: bool, description: String) -> void:
	if value:
		print("PASS: ", description)
	else:
		failures += 1
		printerr("FAIL: ", description)

func frames(count: int = 4) -> void:
	for i in range(count):
		await get_tree().physics_frame
		await get_tree().process_frame

func click_at(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_tree().root.push_input(event)
		await frames(2)

func until(condition: Callable, limit: int = 1200) -> bool:
	for i in range(limit):
		if condition.call():
			return true
		await frames(1)
	return condition.call()

func prepare_plot(id: StringName = &"farm_1") -> FarmPlot:
	var plot := navigation.resolve_target(id) as FarmPlot
	plot.reset_plot()
	game_state.add_item(seed.item_id, 1)
	plot.plant_seed(seed)
	plot._process(seed.growth_duration + 1.0)
	return plot

func reset_tasks() -> void:
	worker.cancel_current("测试重置")
	worker.config.automatic_tasks = false
	manager.cancel_all()
	manager._cooldowns.clear()
	manager._target_backoffs.clear()
	for data in navigation.targets:
		var target := navigation.resolve_target(data.target_id)
		if target is FarmPlot:
			target.reset_plot()

func run() -> void:
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	get_tree().root.size = Vector2i(1920, 1080)
	scene = load("res://Scene/main_scene.tscn").instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	game_state = get_tree().root.get_node("GameState")
	await frames(10)
	worker = scene.get_node("WorldRoot/ZoneRoot/WorkerSystem/Worker")
	manager = worker.manager
	navigation = manager.navigation
	ui = scene.get_node("WorldRoot/ZoneRoot/WorkerSystem/WorkerManagementUI")
	seed = load("res://Script/Data/SeedData/cocoa_seed.tres").duplicate(true)
	seed.harvest_min = 2
	seed.harvest_max = 2
	check(worker.state == FactoryWorker.State.IDLE and manager.tasks.is_empty(), "idle with no task")
	check(worker.config.carry_capacity == 3 and worker.carried_items.is_empty(), "capacity configured, no premature carrying")
	check(navigation.ready_for_paths and navigation.is_walkable(worker.global_position), "navigation initialized and spawn walkable")
	await click_at(worker.global_position + Vector2(0, -18))
	check(ui.panel.visible and ui.worker == worker, "click employee opens status")
	await frames()
	var interaction: Rect2 = scene.get_node("UILayer/WindowBackground").get_global_rect()
	check(interaction.encloses(ui.panel.get_global_rect()), "employee panel fits mouse interaction region")
	await click_at(ui.get_node("Panel/Margin/Content/Close").get_global_rect().get_center())
	check(not ui.panel.visible, "employee panel close clickable")
	worker.config.move_speed = 1200.0
	worker.config.automatic_tasks = false
	# All target routes from previous target; inspect every actual movement position.
	for data in navigation.targets:
		check(not navigation.find_path(worker.global_position, navigation.get_work_position(data.target_id)).is_empty(), "route exists: " + String(data.target_id))
		var started := worker.move_to_target(data.target_id)
		var stayed_walkable := true
		for i in range(1600):
			if worker.state != FactoryWorker.State.MOVING:
				break
			await frames(1)
			stayed_walkable = stayed_walkable and navigation.is_walkable(worker.global_position)
		check(started and worker.state == FactoryWorker.State.IDLE and worker.global_position.distance_to(navigation.get_work_position(data.target_id)) <= navigation.endpoint_snap_distance + worker.config.arrival_distance, "arrives: " + String(data.target_id))
		check(stayed_walkable, "route avoids obstacles: " + String(data.target_id))
	var stationary := worker.global_position
	await frames(12)
	check(worker.global_position == stationary, "arrival does not jitter")
	worker.move_to_target(&"farm_1")
	worker.move_to_target(&"extractor")
	worker.move_to_target(&"farm_6")
	check(worker.manual_target_id == &"farm_6", "rapid target replacement")
	worker.cancel_current()
	check(worker.state == FactoryWorker.State.IDLE and worker.velocity == Vector2.ZERO, "stop movement")
	# Real harvest cycle.
	reset_tasks()
	var plot := prepare_plot()
	manager.scan_tasks()
	manager.scan_tasks()
	check(manager.tasks.size() == 1, "mature plot creates exactly one task")
	manager.harvest_duration = 0.2
	manager.tasks[0].work_duration = 0.2
	worker.config.automatic_tasks = true
	var before: int = game_state.get_item_count(seed.harvest_item_id)
	check(await until(func(): return plot.is_empty()), "employee moves and harvests automatically")
	check(game_state.get_item_count(seed.harvest_item_id) == before + 2 and worker.completed_count == 1, "harvest adds exact yield once")
	check(plot.worker_reserved_by == &"", "harvest releases reservation")
	# Player wins while employee is walking or working.
	reset_tasks()
	plot = prepare_plot()
	manager.scan_tasks()
	worker.config.move_speed = 30.0
	worker.global_position = navigation.get_zone().to_global(Vector2(1440, 300))
	worker.config.automatic_tasks = true
	check(await until(func(): return worker.current_task != null, 100), "employee claims harvest")
	before = game_state.get_item_count(seed.harvest_item_id)
	plot.harvest_crop()
	await frames(8)
	check(worker.current_task == null and game_state.get_item_count(seed.harvest_item_id) == before + 2, "player harvest while walking cancels without duplicate")
	# Synchronous inventory listeners cannot reenter harvest for a second reward.
	reset_tasks()
	plot = prepare_plot()
	var reenter := func(_id: StringName, _amount: int): plot.harvest_crop()
	game_state.inventory_changed.connect(reenter)
	before = game_state.get_item_count(seed.harvest_item_id)
	plot.harvest_crop()
	game_state.inventory_changed.disconnect(reenter)
	check(game_state.get_item_count(seed.harvest_item_id) == before + 2, "inventory-signal reentrancy cannot duplicate harvest")
	# Multiple employees cannot own one target; duplicate employee ID rejected.
	reset_tasks()
	plot = prepare_plot()
	manager.scan_tasks()
	var second: FactoryWorker = load("res://Scene/Workers/worker.tscn").instantiate()
	second.worker_id = &"worker_02"
	second.position = Vector2(100, 272)
	worker.get_parent().add_child(second)
	second.config.automatic_tasks = false
	var first_task := manager.request_task(worker)
	check(first_task != null and manager.request_task(second) == null, "one task can only be claimed once")
	check(manager.request_task(worker) == null, "one employee cannot claim a second task")
	check(plot.worker_harvest(&"wrong_owner").is_empty(), "wrong employee cannot harvest reserved plot")
	manager.release(first_task, worker.worker_id, "取消")
	check(plot.worker_reserved_by == &"" and manager.request_task(second) != null, "cancel frees task for another employee")
	var duplicate: FactoryWorker = load("res://Scene/Workers/worker.tscn").instantiate()
	duplicate.worker_id = worker.worker_id
	worker.get_parent().add_child(duplicate)
	check(not duplicate._registered and duplicate.state == FactoryWorker.State.STOPPED, "duplicate employee ID safely rejected")
	check(second.config != worker.config, "employee config resources independent at runtime")
	duplicate.queue_free()
	second.queue_free()
	await frames()
	manager.scan_tasks()
	check(plot.worker_reserved_by == &"", "deleted claimant releases reservation")
	# Worker scope and priority.
	reset_tasks()
	prepare_plot(&"farm_1")
	prepare_plot(&"farm_2")
	navigation.get_definition(&"farm_2").harvest_priority = 500
	manager.scan_tasks()
	worker.config.allowed_target_ids = [&"farm_1"]
	var scoped := manager.request_task(worker)
	check(scoped != null and scoped.target_id == &"farm_1", "employee scope limits task targets")
	manager.release(scoped, worker.worker_id, "测试")
	worker.config.allowed_target_ids.clear()
	var priority_task := manager.request_task(worker)
	check(priority_task != null and priority_task.target_id == &"farm_2", "configurable task priority")
	manager.release(priority_task, worker.worker_id, "测试")
	worker.config.allowed_task_types = 0
	check(manager.request_task(worker) == null, "task type permission respected")
	worker.config.allowed_task_types = 3
	reset_tasks()
	plot = prepare_plot()
	plot.worker_harvest_enabled = false
	manager.scan_tasks()
	check(manager.tasks.is_empty(), "farm can disable employee harvest")
	plot.worker_harvest_enabled = true
	# Test jobs share lifecycle but never change crops or inventory.
	reset_tasks()
	worker.config.move_speed = 1200.0
	manager.test_duration = 0.1
	check(manager.add_test_task(&"extractor") and not manager.add_test_task(&"extractor"), "test task creation and deduplication")
	worker.config.automatic_tasks = true
	var completed_before := worker.completed_count
	check(await until(func(): return worker.completed_count > completed_before), "test task travels, works, completes")
	# Pause, stop, and resume release resources appropriately.
	reset_tasks()
	plot = prepare_plot()
	manager.scan_tasks()
	worker.config.move_speed = 100.0
	worker.config.automatic_tasks = true
	await until(func(): return worker.current_task != null, 100)
	get_tree().paused = true
	var pause_position := worker.global_position
	var pause_state := worker.state
	await frames(12)
	check(worker.global_position == pause_position and worker.state == pause_state, "game pause freezes employee")
	ui.open_for_worker(worker)
	await click_at(ui.get_node("Panel/Margin/Content/Pause").get_global_rect().get_center())
	check(not get_tree().paused, "management UI can resume paused game")
	ui.panel.hide()
	worker.stop_work()
	check(worker.current_task == null and plot.worker_reserved_by == &"", "stop work releases reservation")
	worker.config.enabled = true
	manager._cooldowns.clear()
	await frames(40)
	check(worker.state != FactoryWorker.State.STOPPED, "employee can resume after stop")
	# Unreachable targets and stuck detection.
	reset_tasks()
	worker.global_position = navigation.get_zone().to_global(Vector2(84, 272))
	navigation.extra_obstacle_rects = [Rect2(600, 48, 32, 280)]
	navigation.rebuild()
	check(not worker.move_to_target(&"sales_counter") and worker.state == FactoryWorker.State.BLOCKED, "unreachable target becomes blocked instead of hanging")
	check(await until(func(): return worker.state == FactoryWorker.State.IDLE, 200), "blocked employee recovers to idle")
	navigation.extra_obstacle_rects.clear()
	navigation.rebuild()
	worker.config.move_speed = 0.0
	worker.config.stuck_timeout = 0.1
	worker.move_to_target(&"sales_counter")
	check(await until(func(): return worker.state == FactoryWorker.State.BLOCKED, 100), "stuck timeout triggers recovery")
	worker.config.move_speed = 1200.0
	worker.config.stuck_timeout = 8.0
	# Work multiplier and player priority during the working phase.
	reset_tasks()
	worker.global_position = navigation.get_zone().to_global(Vector2(112, 156))
	plot = prepare_plot()
	manager.harvest_duration = 4.0
	manager.scan_tasks()
	worker.config.work_speed_multiplier = 2.0
	worker.config.automatic_tasks = true
	check(await until(func(): return worker.state == FactoryWorker.State.WORKING, 100), "employee enters work phase")
	check(worker.remaining_work <= 2.0 and worker.remaining_work > 1.5, "work speed multiplier halves duration")
	before = game_state.get_item_count(seed.harvest_item_id)
	plot.harvest_crop()
	await frames(8)
	check(worker.current_task == null and game_state.get_item_count(seed.harvest_item_id) == before + 2, "player harvest during work phase wins once")
	worker.config.work_speed_multiplier = 1.0
	# Task failure backoff is configurable and returns the farm reservation.
	reset_tasks()
	plot = prepare_plot()
	manager.scan_tasks()
	manager.failures_before_backoff = 1
	var failed_task := manager.request_task(worker)
	manager.release(failed_task, worker.worker_id, "模拟不可达", true)
	manager.scan_tasks()
	check(manager.tasks.is_empty() and plot.worker_reserved_by == &"", "failure limit backs off target without leaving lock")
	manager._clock += manager.target_backoff + 0.1
	manager.scan_tasks()
	check(manager.tasks.size() == 1, "target becomes available after backoff")
	manager.failures_before_backoff = 3
	# Changing obstacles during movement forces a replan, not a pass through the wall.
	reset_tasks()
	worker.global_position = navigation.get_zone().to_global(Vector2(84, 272))
	worker.config.move_speed = 100.0
	worker.move_to_target(&"sales_counter")
	await frames(3)
	navigation.extra_obstacle_rects = [Rect2(600, 48, 32, 280)]
	navigation.rebuild()
	check(await until(func(): return worker.state == FactoryWorker.State.BLOCKED, 100), "dynamic obstacle rebuild invalidates route")
	navigation.extra_obstacle_rects.clear()
	navigation.rebuild()
	worker.config.move_speed = 1200.0
	# Deleting a claimed target cannot crash or leave a held task.
	reset_tasks()
	plot = prepare_plot(&"farm_6")
	manager.scan_tasks()
	worker.config.automatic_tasks = true
	await until(func(): return worker.current_task != null, 100)
	plot.queue_free()
	await frames(10)
	manager.scan_tasks()
	check(worker.current_task == null and manager.tasks.is_empty(), "deleted target releases task safely")
	check(worker.get_state_snapshot().has("carried_items"), "runtime state snapshot available")
	print("WORKER_TEST_FAILURES=", failures)
	get_tree().quit(0 if failures == 0 else 1)

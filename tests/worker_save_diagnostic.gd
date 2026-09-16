extends Node
func _ready() -> void:
	call_deferred("run")
func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	var slot := SaveManager.resume_slot()
	if slot < 0: slot = SaveManager.latest_slot()
	var saved := SaveManager.read_slot(slot)
	print("DIAG_SLOT=", slot)
	if saved.is_empty():
		get_tree().quit()
		return
	var game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	get_tree().paused = true
	print("DIAG_RESTORE=", GameSnapshot.restore(saved.data, game))
	var manager: WorkerTaskManager = game.get_node("WorldRoot/ZoneRoot/WorkerSystem/TaskManager")
	manager.navigation.rebuild()
	print("DIAG_PLAN=", manager.automatic_production, "/", manager.production_recipe_id, " buy=", manager.auto_buy_seeds, " coins=", GameState.coins)
	manager.scan_tasks()
	print("DIAG_STATUS=", manager.production_status, " tasks=", manager.tasks.size())
	for worker in manager.get_workers():
		print("DIAG_WORKER=", worker.worker_id, " pos=", worker.global_position, " walkable=", manager.navigation.is_walkable(worker.global_position), " auto=", worker.config.automatic_tasks, " enabled=", worker.config.enabled, " error=", worker.last_failure)
	for task in manager.tasks:
		print("DIAG_TASK=", task.kind, " target=", task.target_id, " claimed=", task.claimed_by)
	get_tree().quit()

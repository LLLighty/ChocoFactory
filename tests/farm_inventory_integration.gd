extends Node
var failures := 0
func check(ok: bool, title: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + title)
	if not ok: failures += 1
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("run")
func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	GameState.shop_item_catalog.clear()
	GameState.inventory = {&"cocoa_seed": 2}
	var game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	get_tree().paused = true
	var manager: WorkerTaskManager = game.get_node("WorldRoot/ZoneRoot/WorkerSystem/TaskManager")
	var plots := manager.planner.ordered_plots()
	var seed: ShopItemData = load("res://Script/Data/SeedData/cocoa_seed.tres")
	var picker: SeedPickerUI = game.get_node("UILayer/SeedPickerUI")
	check(GameState.get_owned_seed_items().size() == 1, "existing seed stock is available without purchasing again")
	picker.open_for_plot(plots[0])
	check(picker.seed_grid.get_child_count() == 1, "seed picker shows saved inventory")
	GameState.try_remove_item(&"cocoa_seed", 2)
	check(picker.seed_grid.get_child_count() == 0, "open picker immediately removes exhausted seeds")
	GameState.add_item(&"cocoa_seed", 1)
	check(picker.seed_grid.get_child_count() == 1, "open picker immediately shows added seeds")
	picker._on_seed_selected(seed)
	check(plots[0].is_growing() and GameState.get_item_count(&"cocoa_seed") == 0, "manual planting consumes the displayed stock")
	var shop = game.get_node("UILayer/ShopUI")
	check(shop.item_grid.get_child(0).owned_label.text == "拥有：0", "shop count matches consumed inventory")
	plots[0].reset_plot()
	plots[1].current_state = FarmPlot.PlotState.GROWING
	plots[1].planted_crop_data = seed
	plots[3].current_state = FarmPlot.PlotState.MATURE
	plots[3].planted_crop_data = seed
	manager.set_custom_workers(true, 2)
	var workers := manager.get_workers()
	workers[0].config.automatic_tasks = false
	manager.set_production(true, &"dark_chocolate_recipe")
	check(workers[0].config.automatic_tasks, "enabling production resumes automatic task acceptance")
	manager.navigation.targets.reverse()
	GameState.coins = 5000
	manager.planner.ensure_item(&"cocoa", 100, [])
	var order: Array[int] = []
	manager.tie_break = WorkerTaskManager.TieBreak.NEAREST
	for i in range(4):
		var task := manager.request_task(workers[0])
		if task == null:
			check(false, "plant task exists")
			break
		order.append(task.target().plot_index)
		check(manager.request_task(workers[1]) == null, "another worker cannot overtake planting order")
		check(manager.planner.execute(task), "employee buys missing seed and plants")
		manager.complete(task, workers[0].worker_id)
	check(order == [1, 3, 5, 6], "plant order skips growing plot2 and unharvested plot4")
	check(GameState.coins == 5000 - seed.price * 4, "automatic buying charges exactly four seeds")
	check(plots[1].is_growing() and plots[3].is_mature(), "occupied plots stay untouched")
	print("FARM_FIX_FAILURES=", failures)
	get_tree().quit(failures)

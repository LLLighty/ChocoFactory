extends Node

var failures := 0
var game: Node
var manager: WorkerTaskManager
var farms: Array[FarmPlot] = []
var machines: Array[EssenceExtractor] = []

func check(value: bool, title: String) -> void:
	if value:
		print("PASS: " + title)
	else:
		failures += 1
		printerr("FAIL: " + title)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("run")

func tick() -> void:
	for farm in farms:
		farm._process(0.25)
	for machine in machines:
		machine._process(0.25)
	manager._process(0.25)
	for worker in manager.get_workers():
		worker._physics_process(0.25)
	await get_tree().physics_frame

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = ProjectSettings.globalize_path("res://.godot/automation-fixture")
	var restoring := "--restore-auto" in OS.get_cmdline_user_args()
	if restoring:
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "read automatic production save in fresh process")
		if saved.is_empty():
			get_tree().quit(1)
			return
		SaveManager.pending = saved.data
		get_tree().paused = true
	game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	get_tree().paused = true
	manager = game.get_node("WorldRoot/ZoneRoot/WorkerSystem/TaskManager")
	var exploration: ExplorationPanel = game.get_node("ExplorationLayer/ExplorationPanel")
	check(exploration.get_node("AreaBackground").visible, "non-home exploration areas use the new illustrated background")
	check(exploration.enter_area(&"home") and not exploration.get_node("AreaBackground").visible and exploration.active_map.has_node("BackgroundImage"), "home keeps its existing background")
	check(exploration.enter_area(&"courtyard") and exploration.get_node("AreaBackground").visible, "returning to exploration restores the new background")
	for node in GameSnapshot.descendants(game):
		if node is FarmPlot: farms.append(node)
		if node is EssenceExtractor: machines.append(node)
	if restoring:
		check(manager.get_workers().size() == 3 and manager.desired_worker_count == 3, "custom roster restored")
		check(manager.automatic_production and manager.production_recipe_id == &"dark_chocolate_recipe", "production target restored")
		check(manager.get_workers()[1].config.move_speed == 1200, "individual worker settings restored")
	else:
		for recipe in RecipeResearch.recipes():
			GameState.set_unlock_flag(StringName("recipe/" + String(recipe.recipe_id)), true)
		manager.set_custom_workers(true, 3)
		check(manager.get_workers().size() == 3, "custom employee count creates three employees")
		var ids := {}
		for worker in manager.get_workers():
			ids[worker.worker_id] = true
		check(ids.size() == 3, "employee IDs unique")
		for worker in manager.get_workers():
			worker.config.move_speed = 1200
			worker.config.automatic_tasks = true
		GameState.inventory.clear()
		GameState.coins = 5000
		var ui := game.get_node("WorldRoot/ZoneRoot/WorkerSystem/WorkerManagementUI")
		ui.open_recipe_management()
		var recipe_choice: OptionButton = ui.get_node("AutomationPanel/Margin/Content/Recipe")
		var dark_index := -1
		for index in range(recipe_choice.item_count):
			if StringName(recipe_choice.get_item_metadata(index)) == &"dark_chocolate_recipe":
				dark_index = index
				break
		check(dark_index > 0, "recipe selector contains an explicit placeholder and unlocked recipe")
		if dark_index > 0:
			recipe_choice.select(dark_index)
			recipe_choice.item_selected.emit(dark_index)
		check(manager.automatic_production and manager.production_recipe_id == &"dark_chocolate_recipe", "selecting recipe immediately enables automatic production")
		check(manager.auto_buy_seeds, "recipe selection keeps automatic seed purchasing enabled")
		var recipe_entry: Button = game.get_node("UILayer/InteractiveFrame/QuickActionsMargin/QuickActions/RecipeButton")
		check(recipe_entry.icon != null and recipe_entry.text.contains("醇黑巧克力"), "recipe toolbar button shows selected chocolate icon and name")
		manager.set_production(true, &"dark_chocolate_recipe")
		manager.scan_tasks()
		check(manager.tasks.size() > 0 and manager.tasks[0].kind == WorkerTask.Kind.PLANT, "missing materials schedule planting")
		check(manager.tasks[0].priority == 60 and manager.harvest_priority == 80 and manager.test_priority == 100, "original priority values and ordering preserved")
		var saved_ok := SaveManager.save_slot(0, game)
		check(saved_ok, "save plan and dynamic employees" + ("：" + SaveManager.last_error if not saved_ok else ""))
	var target_before := GameState.get_item_count(&"dark_chocolate")
	for i in range(600):
		await tick()
		if GameState.get_item_count(&"dark_chocolate") > target_before:
			break
	check(GameState.get_item_count(&"dark_chocolate") > target_before, "employees complete buy/plant/harvest/extract/collect/make/collect chain")
	check(GameState.coins < 5000, "seeds paid for at shop price")
	if not restoring:
		# Change to a multi-ingredient recipe and finish it from empty inventory.
		manager.set_production(false, &"dark_chocolate_recipe")
		for worker in manager.get_workers(): worker.cancel_current()
		manager.cancel_all()
		manager._cooldowns.clear()
		for farm in farms: farm.reset_plot()
		for machine in machines: machine.reset_machine()
		GameState.inventory.clear()
		var strawberry: EssenceRecipeData
		for machine in machines:
			for recipe in machine.available_recipes:
				if recipe.recipe_id == &"strawberry_essence_recipe": strawberry = recipe
		var old_ingredients := strawberry.ingredients.duplicate()
		strawberry.ingredients.append(load("res://Script/Data/EssenceIngredientData/cocoa.tres"))
		manager.set_production(true, &"strawberry_chocolate_recipe")
		for i in range(1000):
			await tick()
			if GameState.get_item_count(&"strawberry_chocolate") > 0: break
		check(GameState.get_item_count(&"strawberry_chocolate") > 0, "multi-ingredient strawberry chain completes")
		strawberry.ingredients.assign(old_ingredients)
		manager.set_custom_workers(true, 1)
		check(manager.get_workers().size() == 1, "decreasing employee count releases removed employees")
		for task in manager.tasks:
			check(task.claimed_by == &"" or task.claimed_by == &"worker_01", "no orphaned task ownership")
		manager.set_production(false, &"strawberry_chocolate_recipe")
		for worker in manager.get_workers(): worker.cancel_current()
		manager.cancel_all()
		for farm in farms: farm.reset_plot()
		for machine in machines: machine.reset_machine()
		GameState.inventory.clear()
		GameState.coins = 0
		manager.set_production(true, &"dark_chocolate_recipe")
		manager.scan_tasks()
		check(manager.tasks.is_empty() and manager.production_status.contains("金币不足"), "insufficient coins wait without free resources")
		manager.auto_buy_seeds = false
		manager.scan_tasks()
		check(manager.production_status.contains("等待种苗"), "disabled auto-buy waits for manual seeds")
		var ui := game.get_node("WorldRoot/ZoneRoot/WorkerSystem/WorkerManagementUI")
		ui.open_for_worker(manager.get_workers()[0])
		for i in range(5): await get_tree().process_frame
		check(ui.get_node("Panel").visible and not ui.get_node("AutomationPanel").visible, "employee settings are separate from recipe management")
		ui.open_recipe_management()
		check(ui.get_node("AutomationPanel").visible and not ui.get_node("Panel").visible, "recipe toolbar button opens dedicated production controls")
		check(game.interaction_region.get_global_rect().encloses(ui.get_node("AutomationPanel").get_global_rect()), "automation controls fit clickable region")
		if "--capture" in OS.get_cmdline_user_args():
			await get_tree().process_frame
			var capture := get_viewport().get_texture().get_image()
			if capture != null:
				capture.save_png(ProjectSettings.globalize_path("res://.godot/automation-preview.png"))
	print("AUTOMATION_FAILURES=", failures)
	get_tree().quit(failures)

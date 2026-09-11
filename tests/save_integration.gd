extends Node

var failures := 0
var scene: Node
var farm: FarmPlot
var machine: EssenceExtractor
var counter: SalesCounter
var worker: FactoryWorker
var exploration: ExplorationPanel
var menu: Control
const TEST_DIR := "C:/Users/hi/Documents/Codex/2026-09-11/wo-x/work/save-fixture"

func check(value: bool, title: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: " + title)
	else:
		print("PASS: " + title)

func frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame

func click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_tree().root.push_input(event)
		await frames(2)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("run")

func bind_nodes() -> void:
	farm = scene.get_node("WorldRoot/ZoneRoot/ManufactureZone/FarmPlot")
	machine = scene.get_node("WorldRoot/ZoneRoot/ChocolateMaker")
	counter = scene.get_node("WorldRoot/ZoneRoot/SalesZone/SalesCounter")
	worker = scene.get_node("WorldRoot/ZoneRoot/WorkerSystem/Worker")
	exploration = scene.get_node("ExplorationLayer/ExplorationPanel")
	menu = scene.get_node("PauseLayer/PauseMenu")

func seed_progress() -> void:
	GameState.coins = 4321
	GameState.inventory = {&"dark_chocolate": 8, &"cocoa": 12}
	GameState.total_harvested = 17
	GameState.purchase_counts = {&"cocoa_seed": 3}
	GameState.unlock_flags = {&"exploration/test_door": true}
	farm.planted_crop_data = load("res://Script/Data/SeedData/cocoa_seed.tres")
	farm.current_state = FarmPlot.PlotState.GROWING
	farm.remaining_time = 42.25
	farm.update_visual()
	machine.current_recipe = load("res://Script/Data/ChocolateRecipeData/dark_chocolate_recipe.tres")
	machine.current_state = EssenceExtractor.MachineState.PROCESSING
	machine.remaining_time = 19.5
	machine.player_interacted_during_process = true
	machine.update_visual()
	counter.slot_products[0] = counter.get_product(&"dark_chocolate")
	counter.stock_remaining[0] = 0
	counter.stock_totals[0] = 3
	counter.sale_queue.assign([0])
	counter.remaining_sale_time = 31.5
	counter.total_sale_time = 60
	counter.next_customer_name = "测试顾客"
	counter._refresh()
	# Save a real claimed task while the employee is halfway through its work.
	worker.config.automatic_tasks = false
	worker.completed_count = 5
	worker.cancel_current("reset test fixture")
	worker.manager.cancel_all()
	worker.manager._cooldowns.clear()
	worker.manager.add_test_task(&"farm_1")
	worker.current_task = worker.manager.request_task(worker)
	check(worker.current_task != null, "fixture employee claims task")
	worker.global_position = worker.navigation.get_work_position(&"farm_1")
	worker.state = FactoryWorker.State.WORKING
	worker.remaining_work = 0.75
	exploration.enter_area(&"garden")
	exploration.player_x = 777.0
	exploration._layout()
	scene.get_window().always_on_top = false

func verify_progress() -> void:
	check(GameState.coins == 4321 and GameState.get_item_count(&"dark_chocolate") == 8, "coins and inventory restored without reward duplication")
	check(GameState.total_harvested == 17 and GameState.purchase_counts.get(&"cocoa_seed") == 3, "progression restored")
	check(farm.current_state == FarmPlot.PlotState.GROWING and is_equal_approx(farm.remaining_time, 42.25), "growing crop timer restored")
	check(farm.planted_crop_data != null and machine.current_recipe != null, "resource references restored")
	check(machine.current_state == EssenceExtractor.MachineState.PROCESSING and is_equal_approx(machine.remaining_time, 19.5), "production timer restored")
	check(machine.player_interacted_during_process and not machine.is_player_accelerating, "production bonus restored but held mouse released")
	check(counter.slot_products[0].item_id == &"dark_chocolate" and counter.sale_queue == [0] and is_equal_approx(counter.remaining_sale_time, 31.5), "shelf inventory, queue and sale timer restored")
	check(worker.state == FactoryWorker.State.WORKING and is_equal_approx(worker.remaining_work, 0.75), "employee resumes remaining work")
	check(worker.current_task != null and worker.manager.owns(worker.current_task, worker.worker_id), "task ownership rebound")
	check(exploration.current_area.area_id == &"garden" and is_equal_approx(exploration.player_x, 777), "exploration area and position restored")
	check(GameState.unlock_flags.get(&"exploration/test_door", false), "unlocked door restored")
	check(not scene.get_window().always_on_top and scene.exploration_collapsed, "topmost and collapsed settings restored")

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = TEST_DIR
	var reading := "--read-save" in OS.get_cmdline_user_args()
	if reading:
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "fresh process reads slot from disk")
		if saved.is_empty():
			get_tree().quit(1)
			return
		SaveManager.pending = saved.data
		get_tree().paused = true
	scene = load("res://Scene/main_scene.tscn").instantiate()
	add_child(scene)
	await scene.game_ready
	get_tree().paused = true
	bind_nodes()
	if reading:
		verify_progress()
		check(SaveManager.read_slot(1).data.global.coins == 9876, "second slot independent across restart")
		check(SaveManager.read_slot(2).data.global.coins == 1234, "third slot independent across restart")
		# Resume production and employee logic using real frames.
		worker.remaining_work = 0.001
		var before_machine := machine.remaining_time
		get_tree().paused = false
		await get_tree().create_timer(0.15).timeout
		check(machine.remaining_time < before_machine and worker.completed_count == 6, "loaded logic continues and task completes once")
		get_tree().paused = true
	else:
		seed_progress()
		get_tree().paused = false
		await click(scene.get_node("UILayer/InteractiveFrame/WindowSettings/SettingsButton").get_global_rect().get_center())
		check(menu.visible and get_tree().paused, "gear opens pause menu")
		var time_before := machine.remaining_time
		var sale_before := counter.remaining_sale_time
		var work_before := worker.remaining_work
		await get_tree().create_timer(0.12, true).timeout
		check(machine.remaining_time == time_before and counter.remaining_sale_time == sale_before and worker.remaining_work == work_before, "all simulation timers freeze while menu is open")
		menu.resume_game()
		check(not menu.visible and not get_tree().paused, "return game resumes logic")
		await click(scene.get_node("UILayer/InteractiveFrame/WindowSettings/ExplorationToggle").get_global_rect().get_center())
		check(scene.exploration_collapsed and not exploration.visible and scene.interaction_region.position.y == 632, "collapse hides exploration and docks factory downward")
		await click(scene.get_node("UILayer/InteractiveFrame/WindowSettings/ExplorationToggle").get_global_rect().get_center())
		check(not scene.exploration_collapsed and exploration.visible and scene.interaction_region.position.y == 392, "expand restores original layout")
		get_tree().paused = true
		seed_progress()
		scene.set_exploration_collapsed(true)
		check(SaveManager.save_slot(0, scene), "save first slot to disk: " + SaveManager.last_error)
		GameState.coins = 9876
		check(SaveManager.save_slot(1, scene), "save second slot")
		GameState.coins = 1234
		check(SaveManager.save_slot(2, scene), "save third slot")
		check(SaveManager.read_slot(0).data.global.coins == 4321, "slots do not overwrite each other")
		var saved := SaveManager.read_slot(0)
		GameState.inventory.clear()
		machine.remaining_time = 0
		check(GameSnapshot.restore(saved.data, scene) == "", "restore snapshot succeeds")
		verify_progress()
		var old_dir := SaveManager.save_directory
		SaveManager.save_directory = old_dir.path_join("slot_1.save/impossible")
		check(not SaveManager.save_slot(0, scene) and SaveManager.last_error != "", "write failure reported without quitting")
		SaveManager.save_directory = old_dir
		check(not SaveManager.save_slot(3, scene), "fourth slot rejected")
		if "--capture" in OS.get_cmdline_user_args():
			menu.previous_pause = false
			menu.show()
			menu.show_slots("save")
			await frames(4)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/save-slots-preview.png")
			menu.show_pause_options()
			await frames(4)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/pause-menu-preview.png")
	print("SAVE_TEST_FAILURES=", failures)
	get_tree().quit(failures)

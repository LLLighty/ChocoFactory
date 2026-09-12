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
	var use_saved := "--user-save" in OS.get_cmdline_user_args()
	if use_saved:
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "read existing stuck-worker save without modifying it")
		if not saved.is_empty(): SaveManager.pending = saved.data
	var game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	get_tree().paused = true
	var panel: ExplorationPanel = game.get_node("ExplorationLayer/ExplorationPanel")
	panel.enter_area(&"courtyard")
	var camera_before := panel.camera.global_position
	panel.player_x += 100
	panel._layout()
	check(panel.camera.global_position == camera_before, "camera stays fixed while explorer walks")
	check(not panel.change_page(1), "cannot change page before reaching edge")
	panel.destination = panel.current_area.map_width - 24
	panel._process(100)
	check(panel.player_x == panel.page_bounds().y - 24 and panel.page_index == 0, "movement stops at edge without auto scrolling")
	check(panel.change_page(1) and panel.page_index == 1, "right arrow enters next page")
	var return_x := panel.player_x
	panel.go_home()
	var music := panel.active_map.get_node("HomeMusic") as AudioStreamPlayer
	check(music.stream is AudioStreamOggVorbis and music.stream.loop, "home music loops")
	check(panel.active_map.get_node("BackgroundImage").texture.resource_path == "res://Arts/Background/Home/BasicForTest.png", "home uses provided background")
	var snapshot := panel.get_save_data()
	panel.restore_save_data(snapshot)
	panel.leave_home()
	check(panel.page_index == 1 and panel.player_x == return_x, "home return and save restore preserve page")
	check(panel.change_page(-1) and panel.page_index == 0, "left arrow returns previous page")
	if use_saved:
		var manager: WorkerTaskManager = game.get_node("WorldRoot/ZoneRoot/WorkerSystem/TaskManager")
		var worker := manager.get_workers()[0]
		var maker: EssenceExtractor = manager.navigation.resolve_target(&"chocolate_maker")
		var output: StringName
		for recipe in maker.available_recipes:
			if recipe.recipe_id == manager.production_recipe_id: output = recipe.output_item_id
		var before := GameState.get_item_count(output)
		var nodes := GameSnapshot.descendants(game)
		var counter: SalesCounter = manager.navigation.resolve_target(&"sales_counter")
		counter.set_auto_stock(false)
		worker.config.move_speed = 1200
		for i in range(1600):
			for node in nodes:
				if node is FarmPlot or node is EssenceExtractor: node._process(0.25)
			manager.navigation._process(0.25)
			manager._process(0.25)
			for employee in manager.get_workers(): employee._physics_process(0.25)
			await get_tree().physics_frame
			if GameState.get_item_count(output) > before: break
		check(GameState.get_item_count(output) > before, "actual saved worker recovers and completes selected chocolate")
		print("WORKER_STATE ", worker.state, " FAILURE ", worker.last_failure, " PLAN ", manager.production_status)
	panel.go_home()
	for i in range(5): await get_tree().process_frame
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/home-background-preview.png")
	print("HOME_PAGES_WORKER_FAILURES=", failures)
	get_tree().quit(failures)

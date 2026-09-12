extends Node
var failures := 0
func check(ok: bool, title: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + title)
	if not ok: failures += 1
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("run")
func frames(count: int = 20) -> void:
	for i in range(count): await get_tree().process_frame
func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = "user://startup_resume_tests"
	var reading := "--read-startup" in OS.get_cmdline_user_args()
	if not reading:
		var game = load("res://Scene/main_scene.tscn").instantiate()
		add_child(game)
		await game.game_ready
		get_tree().paused = true
		GameState.coins = 6789
		check(SaveManager.save_slot(0, game, true), "save-and-exit marks slot zero")
		check(SaveManager.save_slot(0, game), "quicksave may update exit slot without forgetting resume preference")
		GameState.coins = 2345
		check(SaveManager.save_slot(1, game), "later quicksave in different slot")
		check(SaveManager.resume_slot() == 0, "exit slot preferred over newer normal save")
		game.queue_free()
		await frames(2)
	else:
		check(SaveManager.resume_slot() == 0, "fresh process remembers exit save")
	get_tree().paused = false
	SaveManager.startup_attempted = false
	# Keep this test runner alive while the real entry scene changes.
	get_tree().current_scene = null
	var menu = load("res://Scene/UI/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await frames()
	var loaded := get_tree().current_scene
	check(loaded != null and loaded.scene_file_path == "res://Scene/main_scene.tscn", "launch automatically enters factory")
	check(GameState.coins == 6789 and SaveManager.current_slot == 0, "launch restores exact exit save")
	if loaded != null and loaded.has_node("PauseLayer/PauseMenu"):
		loaded.get_node("PauseLayer/PauseMenu").return_to_main()
		await frames()
		check(get_tree().current_scene.scene_file_path == "res://Scene/UI/main_menu.tscn", "return-to-menu never auto-loads again")
	if reading:
		var invalid := FileAccess.open(SaveManager.slot_path(0), FileAccess.WRITE)
		invalid.store_var({"version": -1})
		invalid.close()
		check(SaveManager.resume_slot() == 1, "invalid exit save falls back to readable save")
	SaveManager.save_directory = "user://startup_empty_" + str(Time.get_ticks_usec())
	check(SaveManager.resume_slot() == -1, "first launch without saves stays in menu")
	print("STARTUP_FAILURES=", failures)
	get_tree().quit(failures)

extends Node

var failures := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Remain as a root-level observer while the real current scene changes.
	get_tree().current_scene = null
	call_deferred("run")

func frames(count: int = 12) -> void:
	for i in range(count):
		await get_tree().process_frame

func check(value: bool, title: String) -> void:
	if value:
		print("PASS: " + title)
	else:
		failures += 1
		printerr("FAIL: " + title)

func click_text(root: Node, text: String) -> void:
	for node in GameSnapshot.descendants(root):
		if node is Button and node.text == text and node.is_visible_in_tree():
			for pressed in [true, false]:
				var event := InputEventMouseButton.new()
				event.position = node.get_global_rect().get_center()
				event.button_index = MOUSE_BUTTON_LEFT
				event.pressed = pressed
				get_tree().root.push_input(event)
				await frames(2)
			return
	check(false, "button exists: " + text)

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = "C:/Users/hi/Documents/Codex/2026-09-11/wo-x/work/save-fixture"
	get_tree().change_scene_to_file("res://Scene/UI/main_menu.tscn")
	await frames()
	var main_menu: Control = get_tree().current_scene
	check(main_menu.scene_file_path.ends_with("main_menu.tscn"), "startup presents main menu")
	await click_text(main_menu, "读取存档")
	await frames()
	var game: Node = get_tree().current_scene
	check(game.scene_file_path.ends_with("main_scene.tscn") and SaveManager.pending.is_empty(), "main menu loads save into actual game scene")
	check(GameState.coins == 4321 and SaveManager.current_slot == 0, "selected slot and saved coins restored through UI")
	var menu: Control = game.get_node("PauseLayer/PauseMenu")
	menu.open_menu()
	await frames()
	var top: CheckButton
	for node in GameSnapshot.descendants(menu):
		if node is CheckButton:
			top = node
	var old_top := game.get_window().always_on_top
	await click_text(menu, "置顶")
	check(game.get_window().always_on_top != old_top, "topmost toggle works while paused")
	GameState.coins = 6543
	await click_text(menu, "快速保存")
	check(SaveManager.read_slot(0).data.global.coins == 6543, "quick save writes selected slot through UI")
	await click_text(menu, "返回")
	await click_text(menu, "回到主菜单")
	await click_text(menu, "确认")
	await frames()
	check(get_tree().current_scene.scene_file_path.ends_with("main_menu.tscn") and not get_tree().paused, "return to main menu completes and unpauses menu")
	await click_text(get_tree().current_scene, "读取存档")
	await frames()
	game = get_tree().current_scene
	check(GameState.coins == 6543, "returning through main menu keeps saved progress")
	menu = game.get_node("PauseLayer/PauseMenu")
	menu.open_menu()
	await frames()
	await click_text(menu, "保存并退出")
	check(menu.save_action == "quit", "save and quit opens slot selection")
	GameState.coins = 7654
	print("MENU_FLOW_FAILURES=", failures)
	if failures > 0:
		get_tree().quit(failures)
		return
	await click_text(menu, "保存到此栏")
	# Successful saving should terminate the process before this fallback executes.
	await get_tree().create_timer(0.2, true).timeout
	printerr("FAIL: save and quit did not exit")
	get_tree().quit(1)

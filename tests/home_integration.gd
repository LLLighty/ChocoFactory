extends Node

var failures := 0
var game: Node
var panel: ExplorationPanel

func check(value: bool, title: String) -> void:
	if value:
		print("PASS: " + title)
	else:
		failures += 1
		printerr("FAIL: " + title)

func frames(count: int = 3) -> void:
	for i in range(count): await get_tree().process_frame

func click_home() -> void:
	var button: Button = panel.get_node("HomeButton")
	Input.flush_buffered_events()
	var motion := InputEventMouseMotion.new()
	motion.position = button.get_global_rect().get_center()
	get_tree().root.push_input(motion)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_tree().root.push_input(event)
	await frames()

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = "user://home_integration_tests"
	var reading := "--read-home" in OS.get_cmdline_user_args()
	if reading:
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "fresh process reads home save")
		if saved.is_empty():
			get_tree().quit(1)
			return
		SaveManager.pending = saved.data
		get_tree().paused = true
	game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	await get_tree().create_timer(0.15).timeout
	panel = game.get_node("ExplorationLayer/ExplorationPanel")
	panel.set_process(false)
	check(panel.map_container.position == Vector2.ZERO and panel.map_container.size.is_equal_approx(panel.size), "map covers panel including header")
	panel.map_container.offset_top = 32
	panel._layout()
	check(is_equal_approx(panel.map_container.position.y, 32) and panel.map_view.size.y == roundi(panel.map_container.size.y), "editor map offsets survive runtime layout")
	panel.map_container.offset_top = 0
	panel._layout()
	if not reading:
		panel.enter_area(&"courtyard")
		var sign_data := panel._object_by_id("test_sign")
		panel.object_buttons[sign_data].position.x += 40
		panel.player_x = 450
		panel.request_interaction(sign_data)
		panel._layout()
		GameState.set_unlock_flag(&"exploration/test_door", true)
		GameState.inventory[&"dark_chocolate"] = 5
		await click_home()
		check(panel.current_area.area_id == &"home", "house button enters home")
		if panel.current_area.area_id != &"home":
			get_tree().quit(1)
			return
		check(is_equal_approx(float(panel.return_visit.player_x), 450), "source position stored")
		check(panel.return_visit.pending_object == "test_sign", "pending interaction stored")
		var saved_return := panel.return_visit.duplicate(true)
		check(not panel.go_home() and panel.return_visit == saved_return, "repeated go_home cannot overwrite return point")
		GameState.add_item(&"dark_chocolate", 2)
		panel.player_x = 910
		panel._layout()
		check(SaveManager.save_slot(0, game), "save at home includes return point")
	check(panel.current_area.area_id == &"home" and is_equal_approx(panel.player_x, 910), "home location available before return")
	await click_home()
	check(panel.current_area.area_id == &"courtyard" and is_equal_approx(panel.player_x, 450), "return button restores original area and position")
	check(panel.pending_object != null and panel.pending_object.object_id == &"test_sign" and panel.destination > 450, "return restores pending click movement")
	var data := panel._object_by_id("test_sign")
	check(is_equal_approx(panel.object_world_x(data), 724.8), "runtime object transform preserved")
	check(GameState.get_item_count(&"dark_chocolate") == 7 and GameState.unlock_flags.get(&"exploration/test_door", false), "return does not roll back inventory or unlocks")
	panel._process(10)
	check(panel.dialog.visible and panel.active_object == data, "restored movement reaches interaction")
	panel.go_home()
	check(is_equal_approx(panel.player_x, 910), "next home visit keeps home position")
	panel.leave_home()
	check(panel.dialog.visible and panel.active_object.object_id == &"test_sign", "open interaction dialog restored")
	panel.close_dialog()
	panel.enter_area(&"garden")
	panel.player_x = 1200
	panel._layout()
	panel.go_home()
	panel.leave_home()
	check(panel.current_area.area_id == &"garden" and panel.player_x == 1200, "each trip updates the return point")
	check(panel.restore_save_data({"area_id": "courtyard", "player_x": 222}), "legacy exploration save stays compatible")
	check(panel.player_x == 222, "legacy position restored")
	check(panel.restore_save_data({"area_id": "home", "player_x": 910, "player_y": -999}), "legacy home height save loads")
	var home_height: float = panel.active_map.get_node("Spawn").position.y
	check(is_equal_approx(panel.player.position.y, home_height) and is_equal_approx(panel.player_x, 910), "scene spawn height overrides saved height while keeping horizontal position")
	panel.destination = panel.player_x + 10
	panel._process(1.0)
	check(is_equal_approx(panel.player.position.y, home_height), "walking keeps configured height")
	panel.leave_home()
	panel.go_home()
	check(is_equal_approx(panel.player.position.y, home_height), "home revisit keeps configured height")
	if "--capture" in OS.get_cmdline_user_args():
		panel.go_home()
		await frames(4)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/home-preview.png")
	print("HOME_FAILURES=", failures)
	get_tree().quit(failures)

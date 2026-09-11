extends Node

var failures := 0
var panel: ExplorationPanel

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: " + message)
	else:
		print("PASS: " + message)

func click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_tree().root.push_input(event)
		await get_tree().process_frame

func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	var main: Node = load("res://Scene/main_scene.tscn").instantiate()
	add_child(main)
	for i in range(8):
		await get_tree().process_frame
	panel = main.get_node("ExplorationLayer/ExplorationPanel")
	check(panel.current_area.area_id == &"courtyard", "starting area loaded")
	check(panel.active_map.scene_file_path == "res://Scene/Exploration/Maps/courtyard.tscn", "map uses standalone scene")
	check(panel.object_buttons.values()[0].scene_file_path == "res://Scene/Exploration/Objects/test_sign.tscn", "sign uses standalone scene")
	check(panel.player.scene_file_path == "res://Scene/Exploration/explorer.tscn", "explorer uses standalone scene")
	for x in [24.0, 1200.0, 2376.0]:
		panel.player_x = x
		panel._layout()
		var screen_point := panel.map_view.canvas_transform * panel.player.position
		check(screen_point.distance_to(Vector2(panel.map_view.size) / 2) < 0.01, "camera centers player including map edges")
	panel.enter_area(&"courtyard")
	check(panel.get_global_rect().end.y <= 1080, "exploration within viewport")
	check(main.get_node("WorldRoot/ZoneRoot").global_position.y + 328 <= panel.global_position.y, "exploration below factory")
	var sign_data: ExplorationObjectData = panel.object_buttons.keys()[0]
	var door_data: ExplorationObjectData = panel.object_buttons.keys()[1]
	var expected_x := panel.screen_to_world(Vector2(1100, 215)).x
	await click(panel.global_position + Vector2(1100, 215))
	check(panel.destination >= 0, "ground click sets walking target")
	panel._process(2.0)
	check(absf(panel.player_x - expected_x) < 1, "mouse walking reaches destination")
	panel.grab_focus()
	key(KEY_D, true)
	await get_tree().process_frame
	var before := panel.player_x
	panel._process(0.1)
	key(KEY_D, false)
	check(panel.player_x > before, "D moves right")
	key(KEY_A, true)
	await get_tree().process_frame
	before = panel.player_x
	panel._process(0.1)
	key(KEY_A, false)
	check(panel.player_x < before, "A moves left")
	var sign_node: ExplorationInteractable = panel.object_buttons[sign_data]
	sign_node.position.x += 60.0
	panel._layout()
	check(absf(panel.object_world_x(sign_data) - sign_node.position.x) < 0.01, "map instance position controls interaction location")
	await click(panel.object_screen_rect(sign_data).get_center())
	panel._process(10.0)
	check(panel.dialog.visible and panel.dialog_text.text.contains("测试文本"), "click object walks and displays text")
	panel.close_dialog()
	key(KEY_F, true)
	await get_tree().process_frame
	key(KEY_F, false)
	check(panel.dialog.visible, "F interacts with nearby object")
	panel.close_dialog()
	GameState.inventory.clear()
	panel.request_interaction(door_data)
	panel._process(10.0)
	panel.confirm_interaction()
	check(panel.current_area.area_id == &"courtyard" and panel.confirm_button.disabled, "insufficient inventory blocks door")
	GameState.add_item(&"dark_chocolate", 2)
	check(not panel.confirm_button.disabled, "dialog reacts to inventory change")
	check(GameState.get_item_count(&"dark_chocolate") == 2, "opening dialog does not charge")
	panel.close_dialog()
	check(GameState.get_item_count(&"dark_chocolate") == 2, "cancel preserves inventory")
	panel.interact(door_data)
	panel.confirm_interaction()
	check(panel.current_area.area_id == &"garden", "payment enters destination area")
	check((panel.map_view.canvas_transform * panel.player.position).distance_to(Vector2(panel.map_view.size) / 2) < 0.01, "area transition centers camera immediately")
	check(GameState.get_item_count(&"dark_chocolate") == 1, "payment deducted exactly once")
	var return_data: ExplorationObjectData = panel.object_buttons.keys()[0]
	panel.request_interaction(return_data)
	panel._process(10.0)
	panel.confirm_interaction()
	check(panel.current_area.area_id == &"courtyard", "return door works")
	panel.request_interaction(door_data)
	panel._process(10.0)
	panel.confirm_interaction()
	check(GameState.get_item_count(&"dark_chocolate") == 1, "revisiting unlocked door is free")
	panel.enter_area(&"courtyard")
	# Invalid destination must never consume inventory.
	var saved_target := door_data.target_area_id
	door_data.target_area_id = &"missing"
	panel.request_interaction(door_data)
	panel._process(10.0)
	panel.confirm_interaction()
	check(panel.current_area.area_id == &"courtyard" and GameState.get_item_count(&"dark_chocolate") == 1, "invalid destination safely blocked")
	door_data.target_area_id = saved_target
	panel.close_dialog()
	# Use the same configurable object as a paid switch and verify its shared flag.
	var switch_data := sign_data.duplicate() as ExplorationObjectData
	switch_data.object_id = &"test_switch"
	switch_data.kind = ExplorationObjectData.Kind.SWITCH
	switch_data.required_chocolate = door_data.required_chocolate
	switch_data.unlock_flag = &"puzzle_switch"
	var switch_node: ExplorationInteractable = load("res://Scene/Exploration/exploration_interactable.tscn").instantiate()
	switch_node.data = switch_data
	switch_node.position = Vector2(600, 0)
	panel.active_map.get_node("Objects").add_child(switch_node)
	panel.register_map_objects()
	panel.request_interaction(switch_data)
	panel._process(10.0)
	panel.confirm_interaction()
	panel.confirm_interaction()
	check(bool(GameState.unlock_flags.get(&"puzzle_switch", false)) and GameState.get_item_count(&"dark_chocolate") == 0, "paid switch writes flag and charges only once")
	panel.close_dialog()
	panel.enter_area(&"courtyard")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/exploration-preview.png")
	print("EXPLORATION_FAILURES=", failures)
	get_tree().quit(failures)




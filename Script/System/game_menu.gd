extends Control

@export var is_main_menu: bool = false
var game: Node
var card: PanelContainer
var content: VBoxContainer
var message: Label
var confirmation: Callable
var previous_pause: bool = false
var save_action: String = "save"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.035, 0.045, 0.065, 0.94)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	card = PanelContainer.new()
	add_child(card)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("25303e")
	style.set_corner_radius_all(14)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", style)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	card.add_child(content)
	if is_main_menu:
		get_tree().paused = false
		get_window().mouse_passthrough_polygon = PackedVector2Array()
		get_tree().auto_accept_quit = true
		show_main_menu()
		call_deferred("_startup_resume")
	else:
		game = get_parent().get_parent()
		hide()

func _process(_delta: float) -> void:
	if not visible:
		return
	var rect := Rect2(Vector2.ZERO, get_viewport_rect().size)
	if not is_main_menu and is_instance_valid(game):
		rect = game.interaction_region.get_global_rect()
	card.position = Vector2((rect.size.x - card.size.x) / 2, rect.position.y + maxf(8, (rect.size.y - card.size.y) / 2))

func clear_content(title: String, width: float = 430) -> void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	content.custom_minimum_size.x = width
	card.size = Vector2.ZERO
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 25)
	content.add_child(heading)
	message = Label.new()
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(message)

func button(parent: Node, text: String, action: Callable) -> Button:
	var node := Button.new()
	node.text = text
	node.custom_minimum_size.y = 38
	node.pressed.connect(action)
	parent.add_child(node)
	return node

func open_menu() -> void:
	if visible:
		resume_game()
		return
	previous_pause = get_tree().paused
	get_tree().paused = true
	# A release event may occur over the pause menu: never leave machines held down.
	for node in GameSnapshot.descendants(game):
		if node is EssenceExtractor:
			node.is_player_accelerating = false
	show()
	show_pause_options()

func resume_game() -> void:
	hide()
	get_tree().paused = previous_pause
	if not game.exploration_collapsed:
		game.get_node("ExplorationLayer/ExplorationPanel").grab_focus()

func show_pause_options() -> void:
	clear_content("游戏已暂停")
	message.text = "生产、销售、员工和探索均已暂停"
	button(content, "返回游戏", resume_game)
	button(content, "回到主菜单", func(): ask("回到主菜单？未保存的进度将丢失。", return_to_main, show_pause_options))
	button(content, "快速保存", quick_save)
	var top := CheckButton.new()
	top.text = "置顶"
	top.button_pressed = get_window().always_on_top
	top.toggled.connect(func(value: bool): get_window().always_on_top = value)
	content.add_child(top)
	button(content, "保存并退出", func(): show_slots("quit"))

func quick_save() -> void:
	var status := "请选择存档栏"
	if SaveManager.current_slot >= 0:
		if SaveManager.save_slot(SaveManager.current_slot, game):
			status = "已快速保存到存档 %d；也可选择其他栏" % (SaveManager.current_slot + 1)
		else:
			status = SaveManager.last_error
	show_slots("save")
	message.text = status

func show_slots(action: String) -> void:
	save_action = action
	clear_content("保存并退出" if action == "quit" else "三个存档栏", 900)
	message.text = "选择一栏保存；只有保存成功后才会退出" if action == "quit" else "保存到指定栏，重启后可从主菜单继续"
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	content.add_child(columns)
	for slot in range(3):
		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(288, 180)
		columns.add_child(box)
		var info := Label.new()
		info.text = slot_description(slot)
		info.custom_minimum_size.y = 110
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(info)
		button(box, "保存到此栏", select_save.bind(slot))
	button(content, "返回", show_pause_options)

func slot_description(slot: int) -> String:
	var saved := SaveManager.read_slot(slot)
	var title := "存档 %d%s" % [slot + 1, " · 当前" if SaveManager.current_slot == slot else ""]
	if saved.is_empty():
		return title + "\n\n" + ("空存档" if SaveManager.last_error == "" else "无法读取 / 已损坏")
	return title + "\n\n" + str(saved.saved_at) + "\n金币 %d\n区域：%s" % [saved.data.global.coins, saved.data.exploration.area_id]

func select_save(slot: int) -> void:
	if FileAccess.file_exists(SaveManager.slot_path(slot)) and slot != SaveManager.current_slot:
		ask("覆盖存档 %d？" % (slot + 1), perform_save.bind(slot), show_slots.bind(save_action))
	else:
		perform_save(slot)

func perform_save(slot: int) -> void:
	if not SaveManager.save_slot(slot, game, save_action == "quit"):
		show_slots(save_action)
		message.text = "保存失败：" + SaveManager.last_error
		return
	if save_action == "quit":
		get_tree().quit()
		return
	show_slots("save")
	message.text = "已保存到存档 %d" % (slot + 1)

func ask(text: String, yes: Callable, no: Callable) -> void:
	clear_content("确认操作", 650)
	message.text = text
	button(content, "确认", yes)
	button(content, "取消", no)

func return_to_main() -> void:
	SaveManager.startup_attempted = true
	get_tree().paused = false
	get_tree().change_scene_to_file("res://Scene/UI/main_menu.tscn")

func show_main_menu() -> void:
	clear_content("ChocoFactory · 巧克力工厂", 900)
	message.text = SaveManager.last_error if SaveManager.last_error != "" else "选择存档继续，或开启新的工厂"
	var latest := SaveManager.resume_slot()
	var continue_button := button(content, "继续游戏（上次退出 / 最近存档）", load_game.bind(latest))
	continue_button.disabled = latest < 0
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	content.add_child(columns)
	for slot in range(3):
		var box := VBoxContainer.new()
		box.custom_minimum_size.x = 288
		columns.add_child(box)
		var info := Label.new()
		info.text = slot_description(slot)
		info.custom_minimum_size.y = 110
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(info)
		var load_button := button(box, "读取存档", load_game.bind(slot))
		load_button.disabled = SaveManager.read_slot(slot).is_empty()
		button(box, "新游戏", new_game.bind(slot))
	button(content, "退出", func(): get_tree().quit())

func new_game(slot: int) -> void:
	if FileAccess.file_exists(SaveManager.slot_path(slot)):
		ask("在存档 %d 开始新游戏？下一次保存会覆盖此栏。" % (slot + 1), SaveManager.start_new.bind(slot), show_main_menu)
	else:
		SaveManager.start_new(slot)

func load_game(slot: int) -> void:
	if not SaveManager.load_slot(slot):
		message.text = SaveManager.last_error

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_main_menu and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if visible:
			resume_game()
		else:
			open_menu()
		get_viewport().set_input_as_handled()

func _startup_resume() -> void:
	if not SaveManager.try_startup_resume() and SaveManager.last_error != "":
		message.text = SaveManager.last_error

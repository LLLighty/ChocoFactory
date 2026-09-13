class_name ExplorationPanel
extends Control

@export var areas: Array[ExplorationAreaData] = []
@export var starting_area_id: StringName = &"courtyard"
@export var home_area_id: StringName = &"home"
var page_index: int = 0
var left_arrow: Button
var right_arrow: Button
var return_visit: Dictionary = {}
var home_visit: Dictionary = {}

@export var walk_speed: float = 360.0
@export var interaction_distance: float = 90.0

var current_area: ExplorationAreaData
var player_x: float = 100.0
var destination: float = -1.0
var pending_object: ExplorationObjectData
var active_object: ExplorationObjectData
var object_buttons: Dictionary = {}
var heading: Label
var hint: Label
var player: Node2D
var map_view: SubViewport
var map_container: SubViewportContainer
var camera: Camera2D
var active_map: Node2D
var dialog: PanelContainer
var dialog_text: RichTextLabel
var confirm_button: Button
var floor_control: Node2D

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build_ui()
	GameState.inventory_changed.connect(_on_inventory_changed)
	enter_area(starting_area_id)
	resized.connect(_layout)

func _build_ui() -> void:
	$HomeButton.pressed.connect(toggle_home)
	heading = Label.new()
	heading.position = Vector2(154, 8)
	heading.add_theme_font_size_override("font_size", 21)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(heading)
	hint = Label.new()
	hint.position = Vector2(24, 39)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)
	map_container = SubViewportContainer.new()
	map_container.name = "MapView"
	map_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(map_container)
	map_view = SubViewport.new()
	map_view.name = "MapViewport"
	map_view.disable_3d = true
	map_view.transparent_bg = true
	map_view.gui_disable_input = true
	map_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	map_container.add_child(map_view)
	floor_control = Node2D.new()
	floor_control.name = "MapWorld"
	map_view.add_child(floor_control)
	left_arrow = Button.new()
	left_arrow.text = "◀"
	left_arrow.tooltip_text = "到达左边缘后点击，进入上一段"
	left_arrow.focus_mode = Control.FOCUS_NONE
	left_arrow.pressed.connect(change_page.bind(-1))
	add_child(left_arrow)
	right_arrow = Button.new()
	right_arrow.text = "▶"
	right_arrow.tooltip_text = "到达右边缘后点击，进入下一段"
	right_arrow.focus_mode = Control.FOCUS_NONE
	right_arrow.pressed.connect(change_page.bind(1))
	add_child(right_arrow)
	dialog = PanelContainer.new()
	dialog.visible = false
	add_child(dialog)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	dialog.add_child(box)
	dialog_text = RichTextLabel.new()
	dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog_text.custom_minimum_size = Vector2(440, 90)
	box.add_child(dialog_text)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	confirm_button = Button.new()
	confirm_button.text = "交付并打开"
	confirm_button.pressed.connect(confirm_interaction)
	actions.add_child(confirm_button)
	var close_button := Button.new()
	close_button.text = "关闭（Esc）"
	close_button.pressed.connect(close_dialog)
	actions.add_child(close_button)

func area_by_id(area_id: StringName) -> ExplorationAreaData:
	for area in areas:
		if area != null and area.area_id == area_id:
			return area
	return null

func enter_area(area_id: StringName) -> bool:
	var next_area := area_by_id(area_id)
	if next_area == null or next_area.map_scene == null:
		return false
	var next_map := next_area.map_scene.instantiate() as Node2D
	if next_map == null:
		return false
	if not next_map.has_node("Explorer/Camera2D") or not next_map.has_node("Spawn") or not next_map.has_node("Objects"):
		next_map.free()
		push_warning("探索地图需要 Explorer/Camera2D、Spawn 和 Objects 节点")
		return false
	close_dialog()
	destination = -1.0
	pending_object = null
	object_buttons.clear()
	if is_instance_valid(active_map):
		floor_control.remove_child(active_map)
		active_map.queue_free()
	current_area = next_area
	active_map = next_map
	floor_control.add_child(active_map)
	player = active_map.get_node("Explorer")
	camera = player.get_node("Camera2D")
	camera.top_level = true
	player.position = active_map.get_node("Spawn").position
	player_x = player.position.x
	page_index = maxi(0, floori(player_x / maxf(1, size.x)))
	register_map_objects()
	heading.text = "地图探索  /  " + current_area.display_name
	hint.text = "A / D 移动 · F 互动 · 到边缘点击 ◀ / ▶ 换段"
	$HomeButton.text = "返回探索" if current_area.area_id == home_area_id else "回家"
	$HomeButton.tooltip_text = "回到离开前的探索位置与状态" if current_area.area_id == home_area_id else "暂存探索位置与状态，回到居住地"
	_layout()
	return true

func register_map_objects() -> void:
	object_buttons.clear()
	_register_objects(active_map.get_node("Objects"))

func _register_objects(parent: Node) -> void:
	for child in parent.get_children():
		if child is ExplorationInteractable and child.data != null and child.data.object_id != &"":
			object_buttons[child.data] = child
		_register_objects(child)

func object_world_x(data: ExplorationObjectData) -> float:
	var item: ExplorationInteractable = object_buttons[data]
	return active_map.to_local(item.global_position).x

func _layout() -> void:
	if current_area == null or map_view == null:
		return
	map_container.position = Vector2(0, 64)
	map_view.size = Vector2i(maxi(1, roundi(size.x)), maxi(1, roundi(size.y - 64)))
	map_container.size = Vector2(map_view.size)
	page_index = clampi(page_index, 0, maxi(0, ceili(current_area.map_width / page_width()) - 1))
	var bounds := page_bounds()
	map_view.size.x = maxi(1, roundi(bounds.y - bounds.x))
	camera.zoom = Vector2.ONE
	var camera_y := 0.0
	var background := active_map.get_node_or_null("BackgroundImage") as Sprite2D
	if current_area.area_id == home_area_id and background != null and background.texture != null:
		# Fit the room without stretching the image or changing saved world positions.
		var texture_size := background.texture.get_size()
		background.scale = Vector2.ONE * (current_area.map_width / texture_size.x)
		var image_height := texture_size.y * background.scale.y
		var fit := minf(size.x / (bounds.y - bounds.x), map_view.size.y / image_height)
		map_view.size.x = maxi(1, roundi((bounds.y - bounds.x) * fit))
		camera.zoom = Vector2.ONE * (float(map_view.size.x) / (bounds.y - bounds.x))
		camera_y = background.position.y
	map_container.size = Vector2(map_view.size)
	map_container.position.x = (size.x - map_container.size.x) / 2
	player_x = clampf(player_x, bounds.x + 24, bounds.y - 24)
	player.position.x = player_x
	camera.global_position = active_map.to_global(Vector2((bounds.x + bounds.y) / 2, camera_y))
	camera.force_update_scroll()
	left_arrow.position = Vector2(map_container.position.x + 4, 118)
	right_arrow.position = Vector2(map_container.position.x + map_container.size.x - 48, 118)
	left_arrow.size = Vector2(44, 48)
	right_arrow.size = Vector2(44, 48)
	left_arrow.visible = page_index > 0
	right_arrow.visible = bounds.y < current_area.map_width
	left_arrow.disabled = player_x > bounds.x + 27 or dialog.visible
	right_arrow.disabled = player_x < bounds.y - 27 or dialog.visible
	dialog.position = Vector2(maxf(8, (size.x - 480) / 2), 62)
	dialog.size = Vector2(480, 150)
	queue_redraw()

func object_screen_rect(data: ExplorationObjectData) -> Rect2:
	var item: ExplorationInteractable = object_buttons[data]
	var transform := map_view.canvas_transform * item.global_transform
	var rect := transform * item.visual_rect()
	rect.position += global_position + map_container.position
	return rect

func screen_to_world(point: Vector2) -> Vector2:
	return map_view.canvas_transform.affine_inverse() * (point - map_container.position)

func _draw() -> void:
	if current_area == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), current_area.background_color)

func _process(delta: float) -> void:
	if current_area == null or dialog.visible:
		return
	var axis := 0.0
	# 仅探索区获得焦点时接收移动，避免抢占上方系统的输入。
	if has_focus():
		axis = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	if axis != 0:
		destination = -1.0
		pending_object = null
		player_x += axis * walk_speed * delta
	elif destination >= 0:
		var bounds := page_bounds()
		player_x = clampf(move_toward(player_x, destination, walk_speed * delta), bounds.x + 24, bounds.y - 24)
		if absf(player_x - destination) < 1:
			destination = -1.0
			var reached := pending_object
			pending_object = null
			if reached != null:
				interact(reached)
	_layout()
	var nearby := nearest_object()
	hint.text = "A / D 移动 · F 互动 · 到边缘点击 ◀ / ▶ 换段"
	if nearby != null:
		hint.text += "    |    [F] " + nearby.display_name

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not dialog.visible:
		grab_focus()
		pending_object = null
		if not Rect2(map_container.position, map_container.size).has_point(event.position):
			return
		var world_point := screen_to_world(event.position)
		for data: ExplorationObjectData in object_buttons:
			var item: ExplorationInteractable = object_buttons[data]
			if item.visual_rect().has_point(item.to_local(world_point)):
				request_interaction(data)
				accept_event()
				return
		destination = clampf(world_point.x, 24, current_area.map_width - 24)
		accept_event()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE and dialog.visible:
		close_dialog()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.physical_keycode == KEY_F and has_focus() and not dialog.visible:
		var nearby := nearest_object()
		if nearby != null:
			interact(nearby)
		get_viewport().set_input_as_handled()

func nearest_object() -> ExplorationObjectData:
	var result: ExplorationObjectData
	var distance := interaction_distance
	for data: ExplorationObjectData in object_buttons:
		if object_world_x(data) < page_bounds().x or object_world_x(data) > page_bounds().y: continue
		var candidate := absf(player_x - object_world_x(data))
		if candidate <= distance:
			distance = candidate
			result = data
	return result

func request_interaction(data: ExplorationObjectData) -> void:
	if dialog.visible:
		return
	grab_focus()
	pending_object = data
	destination = object_world_x(data)

func interact(data: ExplorationObjectData) -> void:
	if not object_buttons.has(data) or absf(player_x - object_world_x(data)) > interaction_distance:
		return
	destination = -1.0
	pending_object = null
	active_object = data
	dialog.show()
	_refresh_dialog()

func _is_open(data: ExplorationObjectData) -> bool:
	return bool(GameState.unlock_flags.get(data.state_key(), false))

func _refresh_dialog() -> void:
	if active_object == null:
		return
	var data := active_object
	dialog_text.text = data.display_name + "\n" + data.display_text
	confirm_button.visible = data.kind != ExplorationObjectData.Kind.TEXT
	confirm_button.disabled = false
	if not confirm_button.visible:
		return
	if data.kind == ExplorationObjectData.Kind.DOOR and area_by_id(data.target_area_id) == null:
		dialog_text.text += "\n目标区域尚未配置。"
		confirm_button.disabled = true
		return
	if data.prerequisite_flag != &"" and not bool(GameState.unlock_flags.get(data.prerequisite_flag, false)):
		dialog_text.text += "\n需要先开启关联开关。"
		confirm_button.disabled = true
		return
	if _is_open(data):
		confirm_button.text = "进入区域" if data.kind == ExplorationObjectData.Kind.DOOR else "已开启"
		confirm_button.disabled = data.kind == ExplorationObjectData.Kind.SWITCH
		return
	confirm_button.text = "开启" if data.required_chocolate == null else "交付并打开"
	if data.required_chocolate != null:
		var product := data.required_chocolate
		var owned := GameState.get_item_count(product.item_id)
		dialog_text.text += "\n交付 %s × %d（库存 %d）" % [product.get_display_name(), data.required_amount, owned]
		confirm_button.disabled = product.item_id == &"" or data.required_amount <= 0 or owned < data.required_amount
		if confirm_button.disabled:
			dialog_text.text += "\n库存不足或交付配置无效。"

func confirm_interaction() -> void:
	if active_object == null or not dialog.visible:
		return
	_refresh_dialog()
	if not confirm_button.visible or confirm_button.disabled:
		return
	var data := active_object
	if not _is_open(data):
		if data.required_chocolate != null:
			if not GameState.try_remove_item(data.required_chocolate.item_id, data.required_amount):
				_refresh_dialog()
				return
		GameState.set_unlock_flag(data.state_key(), true)
	if data.kind == ExplorationObjectData.Kind.DOOR:
		enter_area(data.target_area_id)
	else:
		_refresh_dialog()

func close_dialog() -> void:
	active_object = null
	if dialog != null:
		dialog.hide()
	grab_focus()

func _on_inventory_changed(_item_id: StringName, _amount: int) -> void:
	if dialog.visible:
		_refresh_dialog()


func _object_by_id(object_id: String) -> ExplorationObjectData:
	for data: ExplorationObjectData in object_buttons:
		if String(data.object_id) == object_id:
			return data
	return null

func _capture_visit() -> Dictionary:
	var objects := {}
	for data: ExplorationObjectData in object_buttons:
		var item: ExplorationInteractable = object_buttons[data]
		objects[String(data.object_id)] = {"transform": item.transform, "visible": item.visible}
	return {"area_id": String(current_area.area_id), "player_x": player_x, "player_y": player.position.y,
		"destination": destination, "page_index": page_index,
		"pending_object": String(pending_object.object_id) if pending_object != null else "",
		"active_object": String(active_object.object_id) if active_object != null and dialog.visible else "",
		"objects": objects}

func _restore_visit(state: Dictionary) -> bool:
	if not enter_area(StringName(state.get("area_id", starting_area_id))):
		return false
	for object_id in state.get("objects", {}):
		var data := _object_by_id(str(object_id))
		if data != null:
			var item: ExplorationInteractable = object_buttons[data]
			var saved: Dictionary = state.objects[object_id]
			item.transform = saved.get("transform", item.transform)
			item.visible = bool(saved.get("visible", true))
	player_x = float(state.get("player_x", player_x))
	page_index = int(state.get("page_index", floori(player_x / page_width())))
	player.position.y = float(state.get("player_y", player.position.y))
	destination = float(state.get("destination", -1.0))
	if destination >= 0:
		destination = clampf(destination, 24, current_area.map_width - 24)
	pending_object = _object_by_id(str(state.get("pending_object", "")))
	if str(state.get("pending_object", "")) != "" and pending_object == null:
		destination = -1.0
	active_object = _object_by_id(str(state.get("active_object", "")))
	if active_object != null:
		dialog.show()
		_refresh_dialog()
	_layout()
	return true

func toggle_home() -> void:
	if current_area.area_id == home_area_id:
		leave_home()
	else:
		go_home()

func go_home() -> bool:
	if current_area == null or current_area.area_id == home_area_id:
		return false
	var previous := _capture_visit()
	var entered := _restore_visit(home_visit) if not home_visit.is_empty() else enter_area(home_area_id)
	if entered:
		return_visit = previous
	return entered

func leave_home() -> bool:
	if current_area == null or current_area.area_id != home_area_id:
		return false
	var previous := _capture_visit()
	var target := return_visit if not return_visit.is_empty() else {"area_id": String(starting_area_id)}
	if not _restore_visit(target):
		hint.text = "原探索区域暂不可用，无法返回。"
		return false
	home_visit = previous
	return_visit = {}
	return true

func get_save_data() -> Dictionary:
	var state := _capture_visit()
	state["return_visit"] = return_visit.duplicate(true)
	state["home_visit"] = home_visit.duplicate(true)
	return state

func restore_save_data(state: Dictionary) -> bool:
	if not _restore_visit(state):
		return false
	return_visit = state.get("return_visit", {}).duplicate(true)
	home_visit = state.get("home_visit", {}).duplicate(true)
	return true

func page_width() -> float:
	return maxf(320, size.x)

func page_bounds() -> Vector2:
	var start := page_index * page_width()
	return Vector2(start, minf(current_area.map_width, start + page_width()))

func change_page(direction: int) -> bool:
	if current_area == null or dialog.visible or direction not in [-1, 1]: return false
	var bounds := page_bounds()
	if direction < 0 and (page_index <= 0 or player_x > bounds.x + 27): return false
	if direction > 0 and (bounds.y >= current_area.map_width or player_x < bounds.y - 27): return false
	page_index += direction
	bounds = page_bounds()
	player_x = bounds.x + 24 if direction > 0 else bounds.y - 24
	destination = -1
	pending_object = null
	_layout()
	grab_focus()
	return true

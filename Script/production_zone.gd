class_name EssenceExtractor
extends Area2D


signal machine_state_changed(
		new_state: int
)

signal processing_started(
		recipe: EssenceRecipeData
)

signal processing_finished(
		recipe: EssenceRecipeData
)

signal output_collected(
		item_id: StringName,
		amount: int
)


enum MachineState {
		IDLE,
		PROCESSING,
		READY
}


const PICKER_GROUP: StringName = (
		&"essence_recipe_picker_ui"
)


@export_group("配方配置")

@export var available_recipes: Array[EssenceRecipeData] = []


@export_group("主动操作")

# 玩家按住机器时的加工速度倍率
@export_range(1.0, 10.0, 0.1)
var active_speed_multiplier: float = 3.0

# 玩家参与加工后，收取时触发额外产出的概率
@export_range(0.0, 1.0, 0.01)
var active_bonus_chance: float = 0.05

# 触发额外产出后的倍率
@export_range(1, 10, 1)
var active_bonus_multiplier: int = 3


var current_state: int = MachineState.IDLE

var current_recipe: EssenceRecipeData = null

var remaining_time: float = 0.0
var pending_output: int = -1

func technology_rate() -> float:
	return Technology.rate("extractor")

# 玩家当前是否按住机器加速
var is_player_accelerating: bool = false

# 本次加工中玩家是否主动操作过
var player_interacted_during_process: bool = false


@onready var machine_panel: PanelContainer = (
		$MachinePanel
)

@onready var title_label: Label = (
		$MachinePanel/MarginContainer/
		MachineContent/TitleLabel
)

@onready var ingredient_icons: HBoxContainer = (
		$MachinePanel/MarginContainer/
		MachineContent/IngredientIcons
)

@onready var state_label: Label = (
		$MachinePanel/MarginContainer/
		MachineContent/StateLabel
)

@onready var progress_bar: ProgressBar = (
		$MachinePanel/MarginContainer/
		MachineContent/ProgressBar
)

@onready var output_icon: TextureRect = (
		$MachinePanel/MarginContainer/
		MachineContent/OutputIcon
)

@onready var work_point: Marker2D = (
		$WorkPoint
)


func sync_click_shape() -> void:
		# 面板会被配方文字和图标撑大，点击范围必须跟随实际布局。
		var click_shape: CollisionShape2D = $CollisionShape2D
		var rectangle := RectangleShape2D.new()
		rectangle.size = machine_panel.size
		click_shape.shape = rectangle
		click_shape.position = machine_panel.position + machine_panel.size * 0.5


func _ready() -> void:
		machine_panel.resized.connect(sync_click_shape)
		sync_click_shape()
		input_pickable = true

		set_control_mouse_filter_ignore(
				machine_panel
		)

		update_visual()


func _process(delta: float) -> void:
		if current_state != MachineState.PROCESSING:
				return

		var current_speed: float = 1.0

		if is_player_accelerating:
				current_speed = active_speed_multiplier

		remaining_time = maxf(
				remaining_time
				- delta * current_speed * technology_rate(),
				0.0
		)

		if remaining_time <= 0.0:
				finish_processing()
				return

		update_processing_display()


func _unhandled_input(
		event: InputEvent
) -> void:
		# 即使鼠标在机器外松开，也要停止加速
		if event is not InputEventMouseButton:
				return

		var mouse_event: InputEventMouseButton = (
				event as InputEventMouseButton
		)

		if (
				mouse_event.button_index
				!= MOUSE_BUTTON_LEFT
		):
				return

		if not mouse_event.pressed:
				is_player_accelerating = false


func _input_event(
		_viewport: Node,
		event: InputEvent,
		_shape_index: int
) -> void:
		if event is not InputEventMouseButton:
				return

		var mouse_event: InputEventMouseButton = (
				event as InputEventMouseButton
		)

		if (
				mouse_event.button_index
				!= MOUSE_BUTTON_LEFT
		):
				return

		if current_state == MachineState.PROCESSING:
				is_player_accelerating = (
						mouse_event.pressed
				)

				if mouse_event.pressed:
						player_interacted_during_process = true

				get_viewport().set_input_as_handled()
				return

		if not mouse_event.pressed:
				return

		handle_machine_click()

		get_viewport().set_input_as_handled()


func handle_machine_click() -> void:
		match current_state:
				MachineState.IDLE:
						open_recipe_picker()

				MachineState.PROCESSING:
						print(
								"正在加工，剩余：",
								format_remaining_time()
						)

				MachineState.READY:
						collect_output()


func open_recipe_picker() -> void:
		var picker: Node = (
				get_tree().get_first_node_in_group(
						PICKER_GROUP
				)
		)

		if picker == null:
				push_error(
                        "没有找到essence_recipe_picker_ui"
				)

				state_label.text = "找不到配方选择界面"
				return

		if not picker.has_method(
                "open_for_machine"
		):
				push_error(
                        "配方选择界面没有open_for_machine方法"
				)

				return

		picker.call(
				"open_for_machine",
				self,
				available_recipes
		)


# 把配方数组转换为库存需求字典
func build_recipe_requirements(
		recipe: EssenceRecipeData
) -> Dictionary:
		var requirements: Dictionary = {}

		if recipe == null:
				return requirements

		for ingredient: EssenceIngredientData in (
				recipe.ingredients
		):
				if ingredient == null:
						continue

				if ingredient.item_id == &"":
						continue

				if ingredient.amount <= 0:
						continue

				var old_amount: int = int(
						requirements.get(
								ingredient.item_id,
								0
						)
				)

				requirements[ingredient.item_id] = (
						old_amount + ingredient.amount
				)

		return requirements


func can_process_recipe(
		recipe: EssenceRecipeData
) -> bool:
		if not RecipeResearch.unlocked(recipe):
				return false

		if current_state != MachineState.IDLE:
				return false

		if recipe == null:
				return false

		if recipe.ingredients.is_empty():
				return false

		if recipe.output_item_id == &"":
				return false

		var requirements: Dictionary = (
				build_recipe_requirements(recipe)
		)

		if requirements.is_empty():
				return false

		return GameState.has_items(
				requirements
		)


func start_processing(
		recipe: EssenceRecipeData
) -> bool:
		if not RecipeResearch.unlocked(recipe):
				return false

		if current_state != MachineState.IDLE:
				return false

		if recipe == null:
				state_label.text = "配方无效"
				return false

		if recipe.ingredients.is_empty():
				push_error(
                        "精粹配方没有配置ingredients"
				)

				state_label.text = "配方没有配置原料"
				return false

		if recipe.output_item_id == &"":
				push_error(
                        "精粹配方没有配置output_item_id"
				)

				state_label.text = "配方没有配置产出"
				return false

		var requirements: Dictionary = (
				build_recipe_requirements(recipe)
		)

		if requirements.is_empty():
				state_label.text = "配方没有有效原料"
				return false

		if not GameState.has_items(requirements):
				state_label.text = (
						get_missing_material_text(recipe)
				)

				return false

		var removed_successfully: bool = (
				GameState.try_remove_items(
						requirements
				)
		)

		if not removed_successfully:
				state_label.text = "扣除原料失败"
				return false

		current_recipe = recipe

		remaining_time = maxf(
				recipe.process_duration,
				0.1
		)

		current_state = MachineState.PROCESSING

		is_player_accelerating = false
		player_interacted_during_process = false

		machine_state_changed.emit(
				current_state
		)

		processing_started.emit(
				current_recipe
		)

		print(
				"开始加工：",
				current_recipe.display_name,
				" 原料：",
				requirements
		)

		update_visual()

		return true


func finish_processing() -> void:
		if current_state != MachineState.PROCESSING:
				return

		remaining_time = 0.0
		is_player_accelerating = false
		current_state = MachineState.READY

		machine_state_changed.emit(
				current_state
		)

		processing_finished.emit(
				current_recipe
		)

		print(
				"加工完成，等待收取：",
				current_recipe.display_name
		)

		update_visual()


func collect_output(capacity: int = 0) -> void:
		if current_state != MachineState.READY:
				return

		if current_recipe == null:
				push_error(
                        "机器READY状态没有current_recipe"
				)

				reset_machine()
				return

		var final_amount: int = (
				current_recipe.output_amount
		)

		var bonus_triggered: bool = false

		if pending_output < 0 and player_interacted_during_process:
				bonus_triggered = (
						randf() <= active_bonus_chance
				)

		if bonus_triggered:
				final_amount *= active_bonus_multiplier
		if pending_output < 0:
				pending_output = final_amount
		final_amount = mini(pending_output, capacity) if capacity > 0 else pending_output
		pending_output -= final_amount
		var output_id := current_recipe.output_item_id
		if pending_output == 0:
				reset_machine()

		GameState.add_item(
				output_id,
				final_amount
		)

		output_collected.emit(
				output_id,
				final_amount
		)

		if bonus_triggered:
				print(
						"主动操作奖励触发，获得：",
						output_id,
						" × ",
						final_amount
				)
		else:
				print(
						"获得：",
						output_id,
						" × ",
						final_amount
				)

		update_visual()


func reset_machine() -> void:
		pending_output = -1
		current_state = MachineState.IDLE
		current_recipe = null
		remaining_time = 0.0

		is_player_accelerating = false
		player_interacted_during_process = false

		machine_state_changed.emit(
				current_state
		)

		update_visual()


func update_visual() -> void:
		title_label.text = "精粹提取机"

		match current_state:
				MachineState.IDLE:
						state_label.text = (
                                "空闲\n点击选择精粹配方"
						)

						progress_bar.visible = false
						progress_bar.value = 0.0

						clear_ingredient_icons()

						output_icon.visible = false
						output_icon.texture = null

				MachineState.PROCESSING:
						if current_recipe == null:
								return

						show_ingredient_icons(
								current_recipe
						)

						output_icon.visible = false
						output_icon.texture = null

						progress_bar.visible = true
						progress_bar.min_value = 0.0
						progress_bar.max_value = maxf(
								current_recipe.process_duration,
								0.1
						)

						update_processing_display()

				MachineState.READY:
						if current_recipe == null:
								return

						clear_ingredient_icons()

						state_label.text = (
                                "%s\n加工完成｜点击收取"
								% current_recipe.display_name
						)
						if pending_output >= 0:
								state_label.text += " · 剩余%d个" % pending_output

						progress_bar.visible = true
						progress_bar.value = (
								progress_bar.max_value
						)

						output_icon.visible = true
						output_icon.texture = (
								current_recipe.output_icon
						)


func update_processing_display() -> void:
		if current_recipe == null:
				return

		var speed_text: String = ""

		if is_player_accelerating:
				speed_text = (
                        "｜加速 × %.1f"
						% active_speed_multiplier
				)

		state_label.text = (
                "%s\n%s\n剩余 %s%s"
				% [
						current_recipe.display_name,
						get_recipe_ingredient_text(
								current_recipe
						),
						format_remaining_time(),
						speed_text
				]
		)

		var total_duration: float = maxf(
				current_recipe.process_duration,
				0.1
		)

		progress_bar.max_value = total_duration

		progress_bar.value = (
				total_duration - remaining_time
		)


func clear_ingredient_icons() -> void:
		for child: Node in (
				ingredient_icons.get_children()
		):
				ingredient_icons.remove_child(child)
				child.queue_free()


func show_ingredient_icons(
		recipe: EssenceRecipeData
) -> void:
		clear_ingredient_icons()

		if recipe == null:
				return

		for ingredient: EssenceIngredientData in (
				recipe.ingredients
		):
				if ingredient == null:
						continue

				if ingredient.icon == null:
						continue

				var icon_rect := TextureRect.new()

				icon_rect.custom_minimum_size = Vector2(
						36.0,
						36.0
				)

				icon_rect.texture = ingredient.icon

				icon_rect.expand_mode = (
						TextureRect.EXPAND_IGNORE_SIZE
				)

				icon_rect.stretch_mode = (
						TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				)

				icon_rect.mouse_filter = (
						Control.MOUSE_FILTER_IGNORE
				)

				icon_rect.tooltip_text = (
                        "%s × %d"
						% [
								ingredient.display_name,
								ingredient.amount
						]
				)

				ingredient_icons.add_child(
						icon_rect
				)


func get_recipe_ingredient_text(
		recipe: EssenceRecipeData
) -> String:
		if recipe == null:
				return ""

		var requirements: Dictionary = (
				build_recipe_requirements(recipe)
		)

		var parts: Array[String] = []

		for item_key: Variant in requirements.keys():
				var item_id: StringName = StringName(
						str(item_key)
				)

				var amount: int = int(
						requirements[item_key]
				)

				parts.append(
                        "%s × %d"
						% [
								get_ingredient_display_name(
										recipe,
										item_id
								),
								amount
						]
				)

		return " + ".join(parts)


func get_missing_material_text(
		recipe: EssenceRecipeData
) -> String:
		if recipe == null:
				return "配方无效"

		var requirements: Dictionary = (
				build_recipe_requirements(recipe)
		)

		var missing_parts: Array[String] = []

		for item_key: Variant in requirements.keys():
				var item_id: StringName = StringName(
						str(item_key)
				)

				var required_amount: int = int(
						requirements[item_key]
				)

				var owned_amount: int = (
						GameState.get_item_count(item_id)
				)

				if owned_amount >= required_amount:
						continue

				missing_parts.append(
                        "%s %d/%d"
						% [
								get_ingredient_display_name(
										recipe,
										item_id
								),
								owned_amount,
								required_amount
						]
				)

		if missing_parts.is_empty():
				return ""

		return "原料不足：" + "，".join(
				missing_parts
		)


func get_ingredient_display_name(
		recipe: EssenceRecipeData,
		item_id: StringName
) -> String:
		if recipe == null:
				return String(item_id)

		for ingredient: EssenceIngredientData in (
				recipe.ingredients
		):
				if ingredient == null:
						continue

				if ingredient.item_id != item_id:
						continue

				if not ingredient.display_name.is_empty():
						return ingredient.display_name

		return String(item_id)


func format_remaining_time() -> String:
		var total_seconds: int = int(
				ceil(
						maxf(
								remaining_time / technology_rate(),
								0.0
						)
				)
		)

		var minutes: int = int(
				total_seconds / 60
		)

		var seconds: int = (
				total_seconds % 60
		)

		return "%02d:%02d" % [
				minutes,
				seconds
		]


func set_control_mouse_filter_ignore(
		root_node: Node
) -> void:
		if root_node is Control:
				var control_node := root_node as Control

				control_node.mouse_filter = (
						Control.MOUSE_FILTER_IGNORE
				)

		for child: Node in root_node.get_children():
				set_control_mouse_filter_ignore(
						child
				)


# 员工系统未来使用
func get_work_position() -> Vector2:
		return work_point.global_position


# 机器是否处于空闲状态
func is_machine_idle() -> bool:
	return (
		current_state
		== MachineState.IDLE
	)

# 机器是否正在加工
# 不要命名为is_processing，因为Node已有同名方法
func is_machine_processing() -> bool:
	return (
		current_state
		== MachineState.PROCESSING
	)


# 机器是否已经完成并等待收取
func is_output_ready() -> bool:
	return (
		current_state
		== MachineState.READY
	)


func get_remaining_time() -> float:
		return remaining_time


func get_current_recipe() -> EssenceRecipeData:
		return current_recipe

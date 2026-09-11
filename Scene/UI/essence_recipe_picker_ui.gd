class_name EssenceRecipePickerUI
extends PanelContainer


const PICKER_GROUP: StringName = (
		&"essence_recipe_picker_ui"
)


var target_machine: EssenceExtractor = null

var current_recipes: Array[EssenceRecipeData] = []


@onready var recipe_grid: GridContainer = (
		$MarginContainer/Content/RecipeGrid
)

@onready var message_label: Label = (
		$MarginContainer/Content/MessageLabel
)

@onready var close_button: Button = (
		$MarginContainer/Content/CloseButton
)


func _enter_tree() -> void:
		add_to_group(
				PICKER_GROUP
		)


func _ready() -> void:
		visible = false

		close_button.pressed.connect(
				close_picker
		)

		if not GameState.inventory_changed.is_connected(
				_on_inventory_changed
		):
				GameState.inventory_changed.connect(
						_on_inventory_changed
				)


func open_for_machine(
		machine: EssenceExtractor,
		recipes: Array[EssenceRecipeData]
) -> void:
		if machine == null:
				return

		target_machine = machine

		current_recipes.clear()

		for recipe: EssenceRecipeData in recipes:
				if recipe == null:
						continue

				current_recipes.append(recipe)

		message_label.text = ""

		rebuild_recipe_buttons()

		visible = true


func close_picker() -> void:
		visible = false
		target_machine = null
		current_recipes.clear()

		clear_recipe_buttons()


func rebuild_recipe_buttons() -> void:
		clear_recipe_buttons()

		if target_machine == null:
				message_label.text = "没有选择提取机"
				return

		if current_recipes.is_empty():
				message_label.text = "这台机器没有配置配方"
				return

		for recipe: EssenceRecipeData in (
				current_recipes
		):
				create_recipe_button(recipe)


func create_recipe_button(
		recipe: EssenceRecipeData
) -> void:
		if recipe == null:
				return

		var recipe_button := Button.new()

		recipe_button.custom_minimum_size = Vector2(
				260.0,
				100.0
		)

		recipe_button.text = (
				build_recipe_button_text(recipe)
		)

		if recipe.output_icon != null:
				recipe_button.icon = recipe.output_icon

		var can_process: bool = (
				target_machine.can_process_recipe(
						recipe
				)
		)

		recipe_button.disabled = not can_process

		if not can_process:
				recipe_button.tooltip_text = (
						target_machine.get_missing_material_text(
								recipe
						)
				)

		recipe_button.pressed.connect(
				_on_recipe_button_pressed.bind(
						recipe
				)
		)

		recipe_grid.add_child(
				recipe_button
		)


func build_recipe_button_text(
		recipe: EssenceRecipeData
) -> String:
		var ingredient_text: String = (
				target_machine.get_recipe_ingredient_text(
						recipe
				)
		)

		var owned_text: String = (
				get_owned_material_text(recipe)
		)

		return (
                "%s\n需要：%s\n库存：%s\n耗时：%s"
				% [
						recipe.display_name,
						ingredient_text,
						owned_text,
						format_duration(
								recipe.process_duration
						)
				]
		)


func get_owned_material_text(
		recipe: EssenceRecipeData
) -> String:
		var requirements: Dictionary = (
				target_machine.build_recipe_requirements(
						recipe
				)
		)

		var parts: Array[String] = []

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

				var item_name: String = (
						target_machine.get_ingredient_display_name(
								recipe,
								item_id
						)
				)

				parts.append(
                        "%s %d/%d"
						% [
								item_name,
								owned_amount,
								required_amount
						]
				)

		return "，".join(parts)


func _on_recipe_button_pressed(
		recipe: EssenceRecipeData
) -> void:
		if target_machine == null:
				return

		var started_successfully: bool = (
				target_machine.start_processing(
						recipe
				)
		)

		if started_successfully:
				close_picker()
				return

		message_label.text = (
				target_machine.get_missing_material_text(
						recipe
				)
		)

		rebuild_recipe_buttons()


func _on_inventory_changed(
		_item_id: StringName,
		_current_amount: int
) -> void:
		if not visible:
				return

		if target_machine == null:
				return

		rebuild_recipe_buttons()


func clear_recipe_buttons() -> void:
		for child: Node in recipe_grid.get_children():
				recipe_grid.remove_child(child)
				child.queue_free()


func format_duration(
		duration: float
) -> String:
		var total_seconds: int = int(
				ceil(
						maxf(
								duration,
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

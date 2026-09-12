extends EssenceRecipePickerUI
func _enter_tree() -> void:
	add_to_group(&"chocolate_recipe_picker_ui")
func _ready() -> void:
	super._ready()
	var box := recipe_grid.get_parent()
	box.remove_child(recipe_grid)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 230)
	box.add_child(scroll)
	box.move_child(scroll, 1)
	scroll.add_child(recipe_grid)
	GameState.progression_changed.connect(func():
		if visible: rebuild_recipe_buttons())
func create_recipe_button(recipe: EssenceRecipeData) -> void:
	if RecipeResearch.unlocked(recipe): super.create_recipe_button(recipe)
func rebuild_recipe_buttons() -> void:
	super.rebuild_recipe_buttons()
	if recipe_grid.get_child_count() == 0:
		message_label.text = "请先通过制造区顶部的配方研发解锁巧克力"

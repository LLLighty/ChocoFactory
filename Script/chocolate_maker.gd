extends EssenceExtractor

func technology_rate() -> float:
	return Technology.rate("maker")

func _ready() -> void:
	available_recipes = RecipeResearch.recipes()
	super._ready()

## 复用原有加工、按住加速、消耗原料与收取逻辑，只替换显示和配方入口。
func update_visual() -> void:
	super.update_visual()
	title_label.text = "巧克力制作机"
	if current_state == MachineState.IDLE:
		state_label.text = "空闲\n点击选择巧克力配方"

func open_recipe_picker() -> void:
	var picker := get_tree().get_first_node_in_group(&"chocolate_recipe_picker_ui")
	if picker == null:
		state_label.text = "找不到巧克力配方界面"
		return
	picker.open_for_machine(self, available_recipes)

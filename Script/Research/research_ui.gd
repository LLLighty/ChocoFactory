extends CanvasLayer
var entry: Button
var panel: PanelContainer
var amounts: Array[SpinBox] = []
var stock_labels: Array[Label] = []
var capacity: Label
var message: Label
var known: Label
var mixer: OptionButton
func _ready() -> void:
	layer = 9
	entry = Button.new()
	entry.text = "配方研发"
	entry.position = Vector2(474, 490)
	entry.size = Vector2(140, 34)
	add_child(entry)
	panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("292329")
	style.border_color = Color("bc9565")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(630, 438)
	panel.custom_minimum_size = Vector2(640, 530)
	add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	var title := Label.new()
	title.text = "巧克力配方研发"
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	mixer = OptionButton.new()
	mixer.add_icon_item(preload("res://Arts/Chocolate/plate.svg"), "普通盘子 · 容量 3 份精粹")
	mixer.add_theme_constant_override("icon_max_width", 48)
	box.add_child(mixer)
	capacity = Label.new()
	box.add_child(capacity)
	for i in range(4):
		var row := HBoxContainer.new()
		box.add_child(row)
		var label := Label.new()
		label.custom_minimum_size.x = 370
		row.add_child(label)
		stock_labels.append(label)
		var amount := SpinBox.new()
		amount.min_value = 0
		amount.max_value = 3
		amount.step = 1
		amount.custom_minimum_size.x = 130
		row.add_child(amount)
		amounts.append(amount)
		amount.value_changed.connect(func(value: float):
			var others := 0
			for other in amounts:
				if other != amount: others += int(other.value)
			amount.set_value_no_signal(mini(int(value), 3 - others))
			refresh())
	var mix_button := Button.new()
	mix_button.text = "混合研发（成功消耗 3 份精粹）"
	mix_button.pressed.connect(research)
	box.add_child(mix_button)
	message = Label.new()
	message.text = "选择精粹组合；未知或已解锁的组合不消耗材料。"
	box.add_child(message)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(590, 150)
	box.add_child(scroll)
	known = Label.new()
	scroll.add_child(known)
	var close := Button.new()
	close.text = "返回游戏"
	close.pressed.connect(panel.hide)
	box.add_child(close)
	entry.pressed.connect(func():
		get_parent().set_exploration_collapsed(false)
		refresh()
		panel.show())
	GameState.progression_changed.connect(refresh)
	refresh()
	panel.hide()
func refresh() -> void:
	if known == null: return
	var names := ["黑巧精粹", "白巧精粹", "草莓精粹", "薄荷精粹"]
	var total := 0
	for i in range(amounts.size()):
		total += int(amounts[i].value)
		stock_labels[i].text = "%s　库存：%d" % [names[i], GameState.get_item_count(RecipeResearch.ESSENCES[i])]
	capacity.text = "已放入 %d / 3　（关闭界面不扣库存）" % total
	var lines: PackedStringArray = []
	for recipe in RecipeResearch.recipes():
		if RecipeResearch.unlocked(recipe):
			var parts: PackedStringArray = []
			for item in recipe.ingredients: parts.append("%s × %d" % [item.display_name, item.amount])
			lines.append(recipe.display_name + "：" + " + ".join(parts))
	known.text = "已解锁 %d / 12\n" % lines.size() + "\n".join(lines)
func research() -> void:
	var parts := {}
	for i in range(amounts.size()): parts[RecipeResearch.ESSENCES[i]] = int(amounts[i].value)
	message.text = RecipeResearch.mix(parts)
	refresh()

func _process(_delta: float) -> void:
	entry.position = get_parent().get_node("WorldRoot/ZoneRoot").global_position + Vector2(474, 30)

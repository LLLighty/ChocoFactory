extends CanvasLayer

const POSITIONS = {
	"root": Vector2(385, 202),
	"grow": Vector2(185, 106), "harvest": Vector2(0, 10),
	"maker": Vector2(585, 106), "extractor": Vector2(770, 10),
	"move": Vector2(185, 298), "carry": Vector2(0, 394),
	"traffic": Vector2(585, 298), "purchase": Vector2(770, 394),
}
const COLORS = {"种植": Color("8cbd8b"), "制造": Color("e6b56e"), "员工": Color("bba1dc"), "售卖": Color("83bdd2")}
var entry: Button
var overlay: Control
var card: PanelContainer
var buttons: Dictionary = {}
var detail: Label
var status: Label
var wallet: Label
var refund_button: Button
var selected: String = ""

func style(color: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = border
	box.set_border_width_all(2)
	box.set_corner_radius_all(12)
	box.set_content_margin_all(12)
	return box

func _ready() -> void:
	entry = Button.new()
	entry.name = "TechnologyButton"
	entry.icon = preload("res://Arts/UI/technology_heart.svg")
	entry.tooltip_text = "科技树"
	entry.custom_minimum_size = Vector2(68, 68)
	entry.focus_mode = Control.FOCUS_NONE
	add_child(entry)
	entry.pressed.connect(open_tree)
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.08, 0.055, 0.05, 0.88)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(shade)
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", style(Color("29232b"), Color("b69168")))
	overlay.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	card.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "巧克力工坊 · 科技树"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	wallet = Label.new()
	header.add_child(wallet)
	var close := Button.new()
	close.text = "返回游戏（Esc）"
	close.pressed.connect(close_tree)
	header.add_child(close)
	var help := Label.new()
	help.text = "单击节点查看详情，再次点击同一节点解锁。每条分支按 1 → 2 → 3 前进。"
	column.add_child(help)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	column.add_child(row)
	var tree := Control.new()
	tree.custom_minimum_size = Vector2(950, 480)
	row.add_child(tree)
	for id in Technology.NODES:
		var line := Line2D.new()
		line.width = 3
		line.default_color = COLORS[Technology.NODES[id].branch].darkened(0.3)
		line.points = PackedVector2Array([POSITIONS[Technology.NODES[id].parent] + Vector2(90, 35), POSITIONS[id] + Vector2(90, 35)])
		tree.add_child(line)
	for id in POSITIONS:
		var button := Button.new()
		button.position = POSITIONS[id]
		button.size = Vector2(180, 70)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(select_node.bind(id))
		tree.add_child(button)
		buttons[id] = button
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 310
	side.add_theme_constant_override("separation", 16)
	row.add_child(side)
	detail = Label.new()
	detail.custom_minimum_size = Vector2(310, 310)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_theme_font_size_override("font_size", 20)
	side.add_child(detail)
	status = Label.new()
	status.custom_minimum_size.x = 310
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(status)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)
	refund_button = Button.new()
	refund_button.pressed.connect(func():
		var amount := Technology.refund()
		selected = ""
		status.text = "已返还%d金币，八个科技节点已归零。" % amount
		refresh())
	footer.add_child(refund_button)
	GameState.progression_changed.connect(refresh)
	overlay.hide()
	refresh()

func open_tree() -> void:
	get_parent().set_exploration_collapsed(false)
	selected = ""
	status.text = ""
	for node in GameSnapshot.descendants(get_parent()):
		if node is EssenceExtractor: node.is_player_accelerating = false
	get_parent().get_node("ExplorationLayer/ExplorationPanel").release_focus()
	refresh()
	overlay.show()

func close_tree() -> void:
	overlay.hide()
	get_parent().get_node("ExplorationLayer/ExplorationPanel").grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if overlay.visible and event.is_action_pressed("ui_cancel"):
		close_tree()
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	entry.position = Vector2(16, get_viewport().get_visible_rect().size.y - 82)
	if overlay.visible:
		var rect: Rect2 = get_parent().interaction_region.get_global_rect()
		card.position = rect.position + (rect.size - card.size) / 2

func select_node(id: String) -> void:
	if selected == id:
		status.text = Technology.unlock(id)
	else:
		selected = id
		status.text = "再次点击该节点尝试解锁。" if id != "root" else ""
	refresh()

func refresh() -> void:
	if detail == null: return
	wallet.text = "金币 %d　|　已解锁 %d / 8　" % [GameState.coins, GameState.technology_spent.size()]
	refund_button.text = "测试：全部归零并返还 %d 金币" % Technology.spent_total()
	for id in buttons:
		var button: Button = buttons[id]
		var owned := Technology.unlocked(id)
		var color: Color = Color("e6c18c") if id == "root" else COLORS[Technology.NODES[id].branch]
		button.add_theme_stylebox_override("normal", style(color.darkened(0.7 if not owned else 0.45), Color.WHITE if selected == id else color))
		button.add_theme_stylebox_override("hover", style(color.darkened(0.5), Color.WHITE))
		button.text = "1 · 工坊之心\n共同起点 · 已开启" if id == "root" else "%s · %s\n%s" % [Technology.NODES[id].branch, "2" if Technology.NODES[id].parent == "root" else "3", Technology.NODES[id].name]
		if id != "root": button.text += " ✓" if owned else ""
	if selected == "":
		detail.text = "从工坊之心出发\n\n种植 · 制造 · 员工 · 售卖\n\n选择一个节点，查看具体参数和前置条件。\n\n每个节点只能解锁一次，进度随游戏存档保存。"
	elif selected == "root":
		detail.text = "工坊之心\n\n四条分支的共同起点。\n无需金币，没有属性加成。"
	else:
		var node: Dictionary = Technology.NODES[selected]
		var parent_name: String = "工坊之心" if node.parent == "root" else Technology.NODES[node.parent].name
		detail.text = "%s\n\n%s\n\n消耗：%d 金币\n前置：%s\n状态：%s" % [node.name, node.effect, node.cost, parent_name, "已解锁" if Technology.unlocked(selected) else ("可解锁" if Technology.unlocked(node.parent) else "前置未解锁")]

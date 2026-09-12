class_name SeedPickerUI
extends PanelContainer


var target_plot: FarmPlot = null


@onready var seed_grid: GridContainer = (
	$MarginContainer/PickerContent/SeedGrid
)

@onready var message_label: Label = (
	$MarginContainer/PickerContent/MessageLabel
)

@onready var cancel_button: Button = (
	$MarginContainer/PickerContent/CancelButton
)


func _ready() -> void:
	visible = false
	GameState.progression_changed.connect(_refresh_inventory)

	if not cancel_button.pressed.is_connected(
		close_picker
	):
		cancel_button.pressed.connect(
			close_picker
		)


func open_for_plot(
	plot: FarmPlot
) -> void:
	target_plot = plot

	rebuild_seed_buttons()

	visible = true


func close_picker() -> void:
	visible = false
	target_plot = null
	message_label.text = ""


func rebuild_seed_buttons() -> void:
	for old_child in seed_grid.get_children():
		seed_grid.remove_child(old_child)
		old_child.queue_free()

	var owned_items: Array[ShopItemData] = (
		GameState.get_owned_seed_items()
	)

	if owned_items.is_empty():
		message_label.text = "库存中没有种苗"
		return

	message_label.text = ""

	for index in range(owned_items.size()):
		var item_data: ShopItemData = (
			owned_items[index]
		)

		var seed_button := Button.new()

		seed_button.custom_minimum_size = Vector2(
			150.0,
			70.0
		)

		seed_button.text = (
			"%s × %d"
			% [
				item_data.display_name,
				GameState.get_item_count(
					item_data.item_id
				)
			]
		)

		seed_button.icon = item_data.icon
		seed_button.expand_icon = true

		seed_button.pressed.connect(
			_on_seed_selected.bind(
				item_data
			)
		)

		seed_grid.add_child(seed_button)


func _on_seed_selected(
	item_data: ShopItemData
) -> void:
	if target_plot == null:
		close_picker()
		return

	if not is_instance_valid(target_plot):
		close_picker()
		return

	var planted_successfully: bool = (
		target_plot.plant_seed(
			item_data
		)
	)

	if planted_successfully:
		close_picker()
	else:
		message_label.text = "种植失败，种苗可能已经用完"
		rebuild_seed_buttons()


func _refresh_inventory() -> void:
	if visible:
		rebuild_seed_buttons()

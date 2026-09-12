extends Node

@onready var root: Window = get_tree().root

var failures: int = 0
var scene: Node
var game_state: Node
var counter: SalesCounter
var sold_ids: Array[StringName] = []

func _ready() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
	else:
		print("PASS: ", message)

func frames(count: int = 4) -> void:
	for i in range(count):
		await get_tree().physics_frame
		await get_tree().process_frame

func click_at(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event)
		await frames()

func clear_counter() -> void:
	counter.set_auto_stock(false)
	for i in range(counter.slot_products.size()):
		counter.slot_products[i] = null
		counter.stock_remaining[i] = 0.0
		counter.stock_totals[i] = 0.0
	counter.sale_queue.clear()
	counter._begin_next_sale()
	game_state.inventory.clear()
	sold_ids.clear()
	counter._refresh()

func run() -> void:
	root.size = Vector2i(1920, 1080)
	scene = load("res://Scene/main_scene.tscn").instantiate()
	root.add_child(scene)
	get_tree().current_scene = scene
	game_state = root.get_node("GameState")
	await frames(8)
	counter = scene.get_node("WorldRoot/ZoneRoot/SalesZone/SalesCounter")
	counter.product_sold.connect(func(item_id: StringName, _price: int): sold_ids.append(item_id))
	check(counter.slot_products.size() == 6, "existing six shelves bound")
	var stock_picker = scene.get_node("UILayer/CounterStockPickerUI")
	for slot in counter.slot_nodes:
		await click_at(slot.get_global_rect().get_center())
		check(stock_picker.visible, "shelf click opens manager: " + slot.name)
		stock_picker.close_picker()
	var seed_picker = scene.get_node("UILayer/SeedPickerUI")
	for child in scene.get_node("WorldRoot/ZoneRoot/ManufactureZone").get_children():
		if child is FarmPlot:
			await click_at(child.global_position + Vector2(32, 32))
			check(seed_picker.visible and seed_picker.target_plot == child, "farm click preserved: " + child.name)
			seed_picker.close_picker()
	var extractor = scene.get_node("WorldRoot/ZoneRoot/EssenceExtractor")
	await click_at(extractor.machine_panel.get_global_rect().get_center())
	check(scene.get_node("UILayer/EssenceRecipePickerUI").visible, "essence picker preserved")
	scene.get_node("UILayer/EssenceRecipePickerUI").close_picker()
	# Full player path: buy seed -> farm -> essence -> chocolate -> stock -> sale.
	var seed = load("res://Script/Data/SeedData/cocoa_seed.tres")
	check(game_state.purchase_shop_item(seed) == 0, "existing seed purchase")
	var plot = scene.get_node("WorldRoot/ZoneRoot/ManufactureZone/FarmPlot")
	check(plot.plant_seed(seed), "plant purchased seed")
	plot._process(seed.growth_duration + 1.0)
	await click_at(plot.global_position + Vector2(32, 32))
	check(game_state.get_item_count(seed.harvest_item_id) > 0, "click harvest adds crop")
	var essence_recipe = extractor.available_recipes[0]
	check(extractor.start_processing(essence_recipe), "crop -> essence starts")
	extractor._process(essence_recipe.process_duration + 1.0)
	await frames()
	await click_at(extractor.machine_panel.get_global_rect().get_center())
	check(game_state.get_item_count(&"dark_essence") > 0, "click collects essence")
	game_state.add_item(&"dark_essence", 6 - game_state.get_item_count(&"dark_essence"))
	check(RecipeResearch.mix({&"dark_essence": 3}).begins_with("研发成功"), "research unlocks chocolate before production")
	var maker = scene.get_node("WorldRoot/ZoneRoot/ChocolateMaker")
	await click_at(maker.machine_panel.get_global_rect().get_center())
	var chocolate_picker = scene.get_node("UILayer/ChocolateRecipePickerUI")
	check(chocolate_picker.visible, "new maker click opens chocolate picker")
	await click_at(chocolate_picker.recipe_grid.get_child(0).get_global_rect().get_center())
	check(maker.is_machine_processing(), "recipe button starts chocolate processing")
	maker._process(21.0)
	await frames()
	await click_at(maker.machine_panel.get_global_rect().get_center())
	check(game_state.get_item_count(&"dark_chocolate") == 1, "click collects chocolate once")
	await click_at(counter.slot_nodes[0].get_global_rect().get_center())
	await click_at(stock_picker.product_grid.get_child(0).get_global_rect().get_center())
	check(game_state.get_item_count(&"dark_chocolate") == 0 and counter.stock_remaining[0] > 0.0, "stock button reserves one item")
	check(counter.sale_queue.is_empty(), "pending stock cannot sell")
	stock_picker.close_picker()
	counter._process(4.0)
	check(counter.sale_queue.size() == 1, "stock completes while manager closed")
	var coins_before: int = game_state.coins
	counter._process(counter.remaining_sale_time + 0.1)
	check(game_state.coins == coins_before + counter.get_product(&"dark_chocolate").sell_price and counter.sale_queue.is_empty(), "sale pays exact price once")
	counter._complete_sale()
	check(game_state.coins == coins_before + counter.get_product(&"dark_chocolate").sell_price, "empty counter cannot pay twice")
	# Capacity, forged products, FIFO when refilling left slot.
	clear_counter()
	counter.set_process(false)
	counter.default_stock_duration = 0.0
	var dark := counter.sellable_products[0]
	var white := counter.get_product(&"white_chocolate")
	game_state.add_item(dark.item_id, 10)
	game_state.add_item(white.item_id, 2)
	check(counter.try_stock_product(dark), "instant stock")
	check(counter.try_stock_product(white), "mixed stock")
	var first_timer := counter.remaining_sale_time
	for i in range(4):
		counter.try_stock_product(dark)
	check(counter.remaining_sale_time == first_timer, "adding items does not reset customer timer")
	var owned_before: int = game_state.get_item_count(dark.item_id)
	check(not counter.try_stock_product(dark) and game_state.get_item_count(dark.item_id) == owned_before, "full counter never deducts inventory")
	counter._process(counter.remaining_sale_time + 0.1)
	counter.try_stock_product(dark)
	counter._process(counter.remaining_sale_time + 0.1)
	check(sold_ids == [&"dark_chocolate", &"white_chocolate"], "FIFO survives refill of leftmost slot")
	clear_counter()
	var forged := ChocolateProductData.new()
	forged.item_id = &"dark_essence"
	game_state.add_item(forged.item_id, 2)
	check(not counter.try_stock_product(forged) and game_state.get_item_count(forged.item_id) == 2, "unlisted essence rejected without loss")
	check(not counter.try_stock_product(dark), "missing inventory rejected")
	# Timed stocking, reservation rollback, customer profiles.
	game_state.add_item(dark.item_id, 2)
	counter.default_stock_duration = 10.0
	counter.try_stock_product(dark)
	check(counter.cancel_stock(0) and game_state.get_item_count(dark.item_id) == 2, "cancel returns reserved product")
	check(not counter.cancel_stock(0) and game_state.get_item_count(dark.item_id) == 2, "cancel cannot duplicate product")
	dark.stock_duration = 0.25
	counter.try_stock_product(dark)
	check(counter.stock_remaining[0] == 0.25, "per-product stocking override")
	counter._process(0.25)
	check(counter.sale_queue.size() == 1, "per-product stock finishes")
	dark.stock_duration = -1.0
	var profile := CustomerProfileData.new()
	profile.interval_mode = CustomerProfileData.IntervalMode.FIXED
	profile.fixed_interval = 12.0
	counter.customer_profiles = [profile]
	counter._begin_next_sale()
	check(counter.total_sale_time == 12.0, "fixed customer interval")
	profile.interval_mode = CustomerProfileData.IntervalMode.RANDOM_RANGE
	profile.interval_min = 9.0
	profile.interval_max = 3.0
	var in_range := true
	for i in range(100):
		counter._begin_next_sale()
		in_range = in_range and counter.total_sale_time >= 3.0 and counter.total_sale_time <= 9.0
	check(in_range, "random interval normalizes reversed limits")
	# Automatic refill / synchronous inventory signal reentrancy.
	clear_counter()
	counter.default_stock_duration = 0.0
	counter.auto_stock_keep_in_inventory = 1
	white.stock_priority = 0
	dark.stock_priority = 5
	game_state.add_item(dark.item_id, 10)
	game_state.add_item(white.item_id, 3)
	counter.set_auto_stock(true)
	counter._process(0.0)
	check(counter.slot_products[0] == white and counter.slot_products[1] == white, "auto refill respects priority")
	check(game_state.get_item_count(white.item_id) == 1 and counter.slot_products.count(null) == 0, "auto refill keeps configured reserve and fills capacity")
	var auto_coins_before: int = game_state.coins
	counter._process(counter.remaining_sale_time + 0.1)
	check(counter.slot_products.count(null) == 0 and game_state.coins == auto_coins_before + white.sell_price, "sale automatically replenishes without recursion")
	# Pause uses real SceneTree processing; hiding UI does not own timers.
	counter.set_auto_stock(false)
	counter.set_process(true)
	get_tree().paused = true
	var paused_time := counter.remaining_sale_time
	await frames(5)
	check(counter.remaining_sale_time == paused_time, "game pause freezes sales")
	get_tree().paused = false
	await frames(5)
	check(counter.remaining_sale_time < paused_time, "sales resume after unpause")
	var snapshot := counter.get_save_data()
	check(snapshot["slot_item_ids"].size() == 6 and snapshot.has("sale_queue"), "save snapshot includes slot order and timers")
	# All configured flavors must connect to real essence outputs.
	var essence_outputs: Array[StringName] = []
	for recipe in extractor.available_recipes:
		check(recipe.output_item_id != &"" and recipe.display_name != "", "essence recipe complete: " + recipe.resource_path.get_file())
		essence_outputs.append(recipe.output_item_id)
	for recipe in maker.available_recipes:
		check(essence_outputs.has(recipe.ingredients[0].item_id), "maker ingredient exists: " + recipe.display_name)
		check(counter.get_product(recipe.output_item_id) != null, "maker output is sellable: " + recipe.display_name)
	# Verify manager remains inside OS mouse interaction area, including cancel row.
	clear_counter()
	counter.default_stock_duration = 30.0
	game_state.add_item(dark.item_id, 1)
	counter.try_stock_product(dark)
	counter.open_stock_picker(0)
	await frames()
	var interaction_rect: Rect2 = scene.get_node("UILayer/WindowBackground").get_global_rect()
	check(interaction_rect.encloses(stock_picker.get_global_rect()), "manager including cancel row fits clickable region")
	await click_at(stock_picker.cancel_button.get_global_rect().get_center())
	check(game_state.get_item_count(dark.item_id) == 1 and counter.slot_products[0] == null, "cancel button returns item through UI")
	await click_at(stock_picker.get_node("Margin/Content/CloseButton").get_global_rect().get_center())
	check(not stock_picker.visible, "manager close button clickable")
	print("SALES_TEST_FAILURES=", failures)
	get_tree().quit(0 if failures == 0 else 1)

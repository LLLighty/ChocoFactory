extends Node

var failures := 0
var game: Node
var ui: CanvasLayer

func check(value: bool, title: String) -> void:
	print("PASS: " + title) if value else printerr("FAIL: " + title)
	if not value: failures += 1

func click(control: Control) -> void:
	Input.flush_buffered_events()
	var point := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	get_tree().root.push_input(motion, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_tree().root.push_input(event, true)
	await get_tree().process_frame
	await get_tree().process_frame

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = "user://technology_integration_tests"
	game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	game.process_mode = Node.PROCESS_MODE_DISABLED
	ui = game.get_node("TechnologyTree")
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	if "--read" in OS.get_cmdline_user_args():
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "new process reads technology save")
		if not saved.is_empty():
			check(GameSnapshot.restore(saved.data, game) == "", "restore technology from disk")
			check(GameState.technology_spent.size() == 8 and Technology.spent_total() == 2400, "all nodes and actual costs survive restart")
			var before := GameState.coins
			check(Technology.refund() == 2400 and GameState.coins == before + 2400, "restart refund exact amount")
		finish()
		return
	GameState.reset_game()
	GameState.coins = 5000
	await get_tree().process_frame
	await click(ui.entry)
	check(ui.overlay.visible, "heart button opens tree in one click")
	await click(ui.buttons.grow)
	check(not Technology.unlocked("grow") and GameState.coins == 5000 and ui.detail.text.contains("20%"), "first click only shows parameters")
	await click(ui.buttons.grow)
	check(Technology.unlocked("grow") and GameState.coins == 4700, "second click unlocks and charges once")
	await click(ui.buttons.grow)
	check(GameState.coins == 4700, "repeat click does not charge again")
	Technology.unlock("carry")
	check(not Technology.unlocked("carry") and GameState.coins == 4700, "prerequisite blocks later node")
	GameState.coins = 299
	Technology.unlock("maker")
	check(not Technology.unlocked("maker") and GameState.coins == 299, "insufficient funds remain unchanged")
	GameState.coins = 4700
	for id in Technology.NODES: Technology.unlock(id)
	check(GameState.coins == 2600 and Technology.spent_total() == 2400, "eight nodes cost exactly 2400")
	var farm: FarmPlot
	var extractor: EssenceExtractor
	var maker: EssenceExtractor
	var worker: FactoryWorker
	var counter: SalesCounter
	for node in GameSnapshot.descendants(game):
		if node is FarmPlot and farm == null: farm = node
		if node is FactoryWorker and worker == null: worker = node
		if node is SalesCounter: counter = node
		if node is EssenceExtractor:
			if node.get_script().resource_path.ends_with("chocolate_maker.gd"): maker = node
			else: extractor = node
	var crop: ShopItemData = load("res://Script/Data/SeedData/cocoa_seed.tres").duplicate()
	crop.harvest_min = 8
	crop.harvest_max = 8
	farm.planted_crop_data = crop
	farm.current_state = FarmPlot.PlotState.GROWING
	farm.remaining_time = 100
	farm._process(10)
	check(is_equal_approx(farm.remaining_time, 88), "growth advances at 1.2 rate")
	for machine in [extractor, maker]:
		machine.current_recipe = machine.available_recipes[0]
		machine.current_state = EssenceExtractor.MachineState.PROCESSING
		machine.remaining_time = 100
		machine._process(10)
		check(is_equal_approx(machine.remaining_time, 88), "machine advances at 1.2 rate: " + machine.name)
	check(is_equal_approx(worker.effective_move_speed(), worker.config.move_speed * 1.2), "worker speed bonus")
	check(worker.effective_carry_capacity() == worker.config.carry_capacity + 1, "worker capacity plus one")
	check(Technology.bonus("harvest", 0.199) and not Technology.bonus("harvest", 0.2), "harvest 20 percent boundary")
	check(Technology.bonus("purchase", 0.199) and not Technology.bonus("purchase", 0.2), "purchase 20 percent boundary")
	farm.current_state = FarmPlot.PlotState.MATURE
	farm.reserve_for_worker(worker.worker_id)
	var harvested := farm.worker_harvest(worker.worker_id, worker.effective_carry_capacity())
	var total: int = harvested.amount + farm.pending_harvest
	check(harvested.amount == worker.effective_carry_capacity() and total in [8, 9], "worker takes capacity and leaves harvest remainder")
	var before_crop := GameState.get_item_count(crop.harvest_item_id)
	farm.harvest_crop()
	check(GameState.get_item_count(crop.harvest_item_id) - before_crop == total - int(harvested.amount), "manual harvest takes remainder without reroll")
	extractor.current_state = EssenceExtractor.MachineState.READY
	extractor.pending_output = 9
	var output_id := extractor.current_recipe.output_item_id
	var before_output := GameState.get_item_count(output_id)
	extractor.collect_output(worker.effective_carry_capacity())
	check(extractor.pending_output == 9 - worker.effective_carry_capacity(), "machine retains excess output")
	extractor.collect_output()
	check(GameState.get_item_count(output_id) == before_output + 9 and extractor.current_state == EssenceExtractor.MachineState.IDLE, "machine output collected exactly once")
	var product: ChocolateProductData = counter.sellable_products[0]
	counter.default_stock_duration = 0
	# Use ready slots directly so product-specific stocking duration cannot alter the test.
	for i in range(2):
		counter.slot_products[i] = product
		counter.stock_remaining[i] = 0
	counter.sale_queue.assign([0, 1])
	counter.remaining_sale_time = 100
	counter._process(10)
	check(is_equal_approx(counter.remaining_sale_time, 88), "traffic advances at 1.2 rate")
	var winning_seed := 0
	for candidate in range(100):
		counter._random.seed = candidate
		if counter._random.randf() < 0.2:
			winning_seed = candidate
			break
	counter._random.seed = winning_seed
	counter.remaining_sale_time = 0
	var before_coins := GameState.coins
	counter._complete_sale()
	check(counter.sale_queue.is_empty() and GameState.coins == before_coins + 2 * product.sell_price, "extra purchase consumes two stocked items and pays for both")
	# Persist partially collected outputs and a real recipe resource.
	farm.planted_crop_data = load("res://Script/Data/SeedData/cocoa_seed.tres")
	farm.current_state = FarmPlot.PlotState.MATURE
	farm.pending_harvest = 2
	extractor.current_recipe = extractor.available_recipes[0]
	extractor.current_state = EssenceExtractor.MachineState.READY
	extractor.pending_output = 2
	check(SaveManager.save_slot(0, game), "save technology and partial output in independent slot")
	var snapshot := GameSnapshot.capture(game)
	before_coins = GameState.coins
	await click(ui.refund_button)
	check(GameState.coins == before_coins + 2400 and GameState.technology_spent.is_empty(), "refund button returns all coins and clears nodes")
	check(Technology.refund() == 0, "repeat refund grants nothing")
	check(worker.effective_carry_capacity() == worker.config.carry_capacity and is_equal_approx(worker.effective_move_speed(), worker.config.move_speed), "refund removes employee effects")
	check(Technology.rate("grow") == 1 and Technology.rate("maker") == 1 and Technology.rate("extractor") == 1 and Technology.rate("traffic") == 1, "refund removes all rate bonuses")
	check(not Technology.bonus("harvest", 0) and not Technology.bonus("purchase", 0), "refund removes chance bonuses")
	check(GameSnapshot.restore(snapshot, game) == "", "restore saved nodes")
	check(farm.pending_harvest == 2 and extractor.pending_output == 2, "partial yields survive restore")
	GameSnapshot.restore(snapshot, game)
	check(is_equal_approx(worker.effective_move_speed(), worker.config.move_speed * 1.2), "repeated loads never stack bonuses")
	snapshot.erase("technology")
	GameSnapshot.restore(snapshot, game)
	check(GameState.technology_spent.is_empty(), "old saves start with no technology")
	ui.open_tree()
	ui.select_node("grow")
	await get_tree().process_frame
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/technology-preview.png")
	ui.close_tree()
	check(not ui.overlay.visible, "closing tree removes input overlay")
	finish()

func finish() -> void:
	print("TECHNOLOGY_FAILURES=", failures)
	get_tree().quit(failures)

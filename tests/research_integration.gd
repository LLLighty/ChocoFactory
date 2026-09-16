extends Node
var failures := 0
func check(ok: bool, title: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + title)
	if not ok: failures += 1
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("run")
func run() -> void:
	get_tree().root.size = Vector2i(1920, 1080)
	SaveManager.save_directory = "user://research_integration_tests"
	var reading := "--read-research" in OS.get_cmdline_user_args()
	if reading:
		var saved := SaveManager.read_slot(0)
		check(not saved.is_empty(), "read research save from previous process")
		if saved.is_empty():
			get_tree().quit(1)
			return
		SaveManager.pending = saved.data
	var game = load("res://Scene/main_scene.tscn").instantiate()
	add_child(game)
	await game.game_ready
	get_tree().paused = true
	var maker: EssenceExtractor = game.get_node("WorldRoot/ZoneRoot/ChocolateMaker")
	var ui = game.get_node("ResearchUI")
	var recipes := RecipeResearch.recipes()
	check(recipes.size() == 12 and maker.available_recipes.size() == 12, "all twelve recipes registered")
	if not reading:
		for id in RecipeResearch.ESSENCES: GameState.add_item(id, 100)
		check(not maker.start_processing(recipes[0]), "locked recipe cannot start despite enough ingredients")
		var before := GameState.inventory.duplicate()
		check(RecipeResearch.mix({&"dark_essence": 4}).contains("3"), "plate rejects more than three essences")
		check(RecipeResearch.mix({&"mint_essence": 3}).contains("未发现"), "unknown mixture rejected")
		check(GameState.inventory == before, "invalid mixtures consume nothing")
		GameState.inventory[&"dark_essence"] = 0
		check(RecipeResearch.mix({&"dark_essence": 3}).contains("不足") and not RecipeResearch.unlocked(recipes[0]), "insufficient stock cannot unlock")
		GameState.inventory = before
		var combinations := [[3,0,0,0],[2,1,0,0],[1,2,0,0],[0,3,0,0],[1,1,1,0],[0,2,1,0],[2,0,1,0],[0,1,1,1],[1,0,1,1],[2,0,0,1],[1,1,0,1],[0,2,0,1]]
		for i in range(12):
			var parts := {}
			for j in range(4): parts[RecipeResearch.ESSENCES[j]] = combinations[i][j]
			var stock := GameState.inventory.duplicate()
			check(RecipeResearch.mix(parts) == "研发成功：" + recipes[i].display_name, "exact formula unlocks " + recipes[i].display_name)
			for id in parts: check(GameState.get_item_count(id) == int(stock.get(id, 0)) - parts[id], "exact research consumption")
			var after := GameState.inventory.duplicate()
			RecipeResearch.mix(parts)
			check(after == GameState.inventory, "duplicate research does not consume stock")
			check(maker.start_processing(recipes[i]), "unlocked fixed recipe starts")
			maker._process(100)
			maker.collect_output()
			check(GameState.get_item_count(recipes[i].output_item_id) == 1, "correct finished chocolate")
		check(SaveManager.save_slot(0, game), "save unlocked recipes")
	check(GameState.unlocked_recipe_count == 12, "unlock count persists")
	for recipe in recipes: check(RecipeResearch.unlocked(recipe), "recipe remains unlocked")
	var picker = game.get_node("UILayer/ChocolateRecipePickerUI")
	picker.open_for_machine(maker, maker.available_recipes)
	check(picker.recipe_grid.get_child_count() == 12, "manual production lists unlocked recipes")
	picker.close_picker()
	ui.panel.show()
	for i in range(5): await get_tree().process_frame
	check(game.interaction_region.get_global_rect().encloses(ui.panel.get_global_rect()), "research panel fits clickable game region")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("C:/Users/hi/Documents/Codex/2026-09-11/wo-x/outputs/research-preview.png")
	print("RESEARCH_FAILURES=", failures)
	get_tree().quit(failures)

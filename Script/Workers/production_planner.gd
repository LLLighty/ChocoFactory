class_name ProductionPlanner
extends RefCounted

var manager: WorkerTaskManager

func _init(owner_manager: WorkerTaskManager) -> void:
	manager = owner_manager

func machines() -> Array[EssenceExtractor]:
	var result: Array[EssenceExtractor] = []
	for data in manager.navigation.targets:
		var target := manager.navigation.resolve_target(data.target_id)
		if target is EssenceExtractor:
			result.append(target)
	return result

func seeds() -> Array[ShopItemData]:
	var result: Array[ShopItemData] = []
	# The catalog is the authoritative shop inventory and remains available even
	# when the shop UI is hidden or the planner is running in a test harness.
	for seed in GameState.shop_item_catalog:
		if seed != null:
			result.append(seed)
	if not result.is_empty():
		return result
	var scene := manager.get_tree().current_scene
	# Use the owning factory rather than current_scene (integration harnesses may wrap it).
	var factory := manager.get_parent().get_parent().get_parent().get_parent()
	var shop := factory.get_node_or_null("UILayer/ShopUI")
	if shop == null and scene != null:
		shop = scene.get_node_or_null("UILayer/ShopUI")
	if shop != null:
		for seed in shop.shop_items:
			if seed != null:
				result.append(seed)
	return result

func definition_for(target: Node) -> WorkerTargetData:
	for definition in manager.navigation.targets:
		if manager.navigation.resolve_target(definition.target_id) == target:
			return definition
	return null

func has_task(target_id: StringName) -> bool:
	for task in manager.tasks:
		if task.target_id == target_id:
			return true
	return false

func enqueue(target: Node, kind: int, resource: Resource = null) -> void:
	var definition := definition_for(target)
	if definition == null or has_task(definition.target_id) or manager.tasks.size() >= manager.max_pending_tasks:
		return
	if float(manager._target_backoffs.get(definition.target_id, 0.0)) > manager._clock:
		return
	var task := manager._new_task(definition.target_id, kind)
	task.priority = manager.plant_priority if kind == WorkerTask.Kind.PLANT else (manager.machine_priority if kind == WorkerTask.Kind.START_MACHINE else manager.harvest_priority)
	task.work_duration = manager.production_work_duration
	task.resource_path = resource.resource_path if resource != null else ""
	task.plan_revision = manager.plan_revision
	manager.tasks.append(task)

func promised(item_id: StringName) -> int:
	var count := GameState.get_item_count(item_id)
	for definition in manager.navigation.targets:
		var target := manager.navigation.resolve_target(definition.target_id)
		if target is FarmPlot and target.planted_crop_data != null and target.current_state != FarmPlot.PlotState.EMPTY:
			if target.planted_crop_data.harvest_item_id == item_id:
				count += target.pending_harvest if target.pending_harvest >= 0 else maxi(1, mini(target.planted_crop_data.harvest_min, target.planted_crop_data.harvest_max))
		elif target is EssenceExtractor and target.current_recipe != null and target.current_state != EssenceExtractor.MachineState.IDLE:
			if target.current_recipe.output_item_id == item_id:
				count += target.pending_output if target.pending_output >= 0 else target.current_recipe.output_amount
	for task in manager.tasks:
		if task.kind == WorkerTask.Kind.PLANT:
			var seed := load(task.resource_path) as ShopItemData
			if seed != null and seed.harvest_item_id == item_id:
				count += maxi(1, mini(seed.harvest_min, seed.harvest_max))
	return count

func ensure_item(item_id: StringName, amount: int, visited: Array[StringName]) -> void:
	if promised(item_id) >= amount:
		return
	if visited.has(item_id):
		manager.production_status = "配方存在循环依赖"
		return
	var chain := visited.duplicate()
	chain.append(item_id)
	for machine in machines():
		for recipe in machine.available_recipes:
			if recipe == null or recipe.output_item_id != item_id or not RecipeResearch.unlocked(recipe):
				continue
			if machine.current_state != EssenceExtractor.MachineState.IDLE or has_task(definition_for(machine).target_id):
				return
			var requirements := machine.build_recipe_requirements(recipe)
			for ingredient in requirements:
				ensure_item(StringName(ingredient), int(requirements[ingredient]), chain)
			if machine.can_process_recipe(recipe):
				enqueue(machine, WorkerTask.Kind.START_MACHINE, recipe)
			return
	for seed in seeds():
		if seed.harvest_item_id != item_id:
			continue
		if GameState.get_item_count(seed.item_id) <= 0:
			if not manager.auto_buy_seeds:
				manager.production_status = "等待种苗：" + seed.display_name
				return
			if not GameState.is_shop_item_unlocked(seed):
				manager.production_status = "种苗尚未解锁：" + seed.display_name
				return
			if not GameState.can_afford(seed.price):
				manager.production_status = "金币不足，等待购买：" + seed.display_name
				return
		for target in ordered_plots():
			var definition := definition_for(target)
			if definition.harvest_enabled and target.is_empty() and not has_task(definition.target_id):
				enqueue(target, WorkerTask.Kind.PLANT, seed)
				if promised(item_id) >= amount:
					return
		return
	manager.production_status = "缺少原料对应的种苗或配方：" + String(item_id)

func scan() -> void:
	manager.production_status = "按优先级执行生产，等待作物或机器完成"
	for machine in machines():
		if machine.is_output_ready():
			enqueue(machine, WorkerTask.Kind.COLLECT_OUTPUT)
	var maker := manager.navigation.resolve_target(&"chocolate_maker") as EssenceExtractor
	if maker == null:
		manager.production_status = "未找到巧克力制作机"
		return
	for recipe in maker.available_recipes:
		if recipe != null and recipe.recipe_id == manager.production_recipe_id:
			if not RecipeResearch.unlocked(recipe):
				manager.production_status = "请先在配方研发中解锁：" + recipe.display_name
				return
			# Continuous production: request one further batch beyond current finished stock.
			ensure_item(recipe.output_item_id, GameState.get_item_count(recipe.output_item_id) + recipe.output_amount, [])
			return
	manager.production_status = "请选择要生产的巧克力"

func valid(task: WorkerTask) -> bool:
	if not manager.automatic_production or task.plan_revision != manager.plan_revision:
		return false
	var target := task.target()
	match task.kind:
		WorkerTask.Kind.PLANT:
			if not target is FarmPlot or not target.is_empty() or not ResourceLoader.exists(task.resource_path):
				return false
			var seed := load(task.resource_path) as ShopItemData
			return seed != null and (GameState.get_item_count(seed.item_id) > 0 or (manager.auto_buy_seeds and GameState.is_shop_item_unlocked(seed) and GameState.can_afford(seed.price)))
		WorkerTask.Kind.START_MACHINE:
			if not target is EssenceExtractor or not ResourceLoader.exists(task.resource_path):
				return false
			return target.can_process_recipe(load(task.resource_path) as EssenceRecipeData)
		WorkerTask.Kind.COLLECT_OUTPUT:
			return target is EssenceExtractor and target.is_output_ready()
	return false

func execute(task: WorkerTask, capacity: int = 0) -> bool:
	if not valid(task):
		return false
	match task.kind:
		WorkerTask.Kind.PLANT:
			var seed := load(task.resource_path) as ShopItemData
			if seed == null:
				return false
			if GameState.get_item_count(seed.item_id) <= 0:
				if not manager.auto_buy_seeds or GameState.purchase_shop_item(seed) != GameState.PurchaseResult.SUCCESS:
					return false
			return task.target().plant_seed(seed)
		WorkerTask.Kind.START_MACHINE:
			var recipe := load(task.resource_path) as EssenceRecipeData
			return task.target().start_processing(recipe)
		WorkerTask.Kind.COLLECT_OUTPUT:
			task.target().collect_output(capacity)
			return true
	return false


func ordered_plots() -> Array[FarmPlot]:
	var result: Array[FarmPlot] = []
	for definition in manager.navigation.targets:
		var target := manager.navigation.resolve_target(definition.target_id)
		if target is FarmPlot:
			result.append(target)
	result.sort_custom(func(a: FarmPlot, b: FarmPlot): return a.plot_index < b.plot_index)
	return result

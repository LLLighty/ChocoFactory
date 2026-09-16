class_name GameSnapshot
extends RefCounted

const GLOBAL_FIELDS = ["coins", "inventory", "total_harvested", "unlocked_recipe_count", "unlock_flags", "purchase_counts"]
const FARM_FIELDS = ["current_state", "remaining_time", "worker_crop_revision", "pending_harvest"]
const MACHINE_FIELDS = ["current_state", "remaining_time", "player_interacted_during_process", "pending_output"]
const COUNTER_FIELDS = ["stock_remaining", "stock_totals", "sale_queue", "remaining_sale_time", "total_sale_time", "next_customer_name", "auto_stock_enabled", "auto_stock_keep_in_inventory", "feedback", "feedback_remaining"]
const WORKER_FIELDS = ["position", "state", "manual_target_id", "remaining_work", "last_failure", "completed_count", "carried_items", "_query_time", "_recovery_time", "_travel_time", "_stuck_time"]
const CONFIG_FIELDS = ["display_name", "enabled", "unlocked", "automatic_tasks", "allowed_task_types", "allowed_target_ids", "carry_capacity", "move_speed", "arrival_distance", "path_refresh_interval", "body_radius", "work_speed_multiplier", "task_check_interval", "stuck_timeout", "progress_distance", "travel_timeout", "recovery_delay", "body_color", "working_color", "show_overhead_labels", "show_path", "label_font_size"]
const MANAGER_FIELDS = ["automatic_production", "production_recipe_id", "auto_buy_seeds", "plant_priority", "machine_priority", "production_work_duration", "custom_worker_count_enabled", "desired_worker_count", "plan_revision", "enabled", "automatic_harvest", "harvest_priority", "harvest_duration", "tie_break", "completed_count", "cancelled_count", "failure_count", "last_event", "_next_id", "_scan_time", "_clock", "_cooldowns", "_target_backoffs"]
const TASK_FIELDS = ["resource_path", "plan_revision", "task_id", "kind", "target_id", "crop_revision", "priority", "work_duration", "claimed_by", "failure_count", "last_failure"]

static func fields(object: Object, names: Array) -> Dictionary:
	var result := {}
	for key in names:
		var value: Variant = object.get(key)
		result[key] = value.duplicate(true) if value is Array or value is Dictionary else value
	return result

static func assign_fields(object: Object, values: Dictionary, names: Array) -> void:
	for key in names:
		if values.has(key):
			object.set(key, values[key])

static func descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in node.get_children():
		result.append(child)
		result.append_array(descendants(child))
	return result

static func capture(scene: Node) -> Dictionary:
	var nodes := {}
	for node in descendants(scene):
		var row := {}
		if node is FarmPlot:
			row = fields(node, FARM_FIELDS)
			row["type"] = "farm"
			row["resource"] = node.planted_crop_data.resource_path if node.planted_crop_data != null else ""
		elif node is EssenceExtractor:
			row = fields(node, MACHINE_FIELDS)
			row["type"] = "machine"
			row["resource"] = node.current_recipe.resource_path if node.current_recipe != null else ""
		elif node is SalesCounter:
			row = fields(node, COUNTER_FIELDS)
			row["type"] = "counter"
			row["products"] = []
			for product in node.slot_products:
				row.products.append(String(product.item_id) if product != null else "")
		elif node is FactoryWorker:
			row = fields(node, WORKER_FIELDS)
			row["type"] = "worker"
			row["config"] = fields(node.config, CONFIG_FIELDS)
			row["task_id"] = node.current_task.task_id if node.current_task != null else -1
		elif node is WorkerTaskManager:
			row = fields(node, MANAGER_FIELDS)
			row["type"] = "manager"
			row["tasks"] = []
			for task in node.tasks:
				row.tasks.append(fields(task, TASK_FIELDS))
		if not row.is_empty():
			nodes[String(scene.get_path_to(node))] = row
	var exploration: ExplorationPanel = scene.get_node("ExplorationLayer/ExplorationPanel")
	return {"global": fields(GameState, GLOBAL_FIELDS), "nodes": nodes,
		"technology": GameState.technology_spent.duplicate(true),
		"exploration": exploration.get_save_data(),
		"settings": {"always_on_top": scene.get_window().always_on_top, "collapsed": scene.exploration_collapsed}}

static func validate(data: Dictionary, scene: Node) -> String:
	for key in ["global", "nodes", "exploration", "settings"]:
		if not data.get(key) is Dictionary:
			return "存档结构不完整"
	for key in GLOBAL_FIELDS:
		if not data.global.has(key):
			return "存档缺少全局进度"
	for path in data.nodes:
		var node := scene.get_node_or_null(NodePath(path))
		if node == null and data.nodes[path] is Dictionary and data.nodes[path].get("type") == "worker":
			var parent := scene.get_node_or_null(NodePath(String(path).get_base_dir()))
			if parent != null and parent.has_node("TaskManager") and String(path).get_file().begins_with("Worker_"):
				continue
		if node == null or not data.nodes[path] is Dictionary:
			return "存档与当前场景不兼容：" + str(path)
		var row: Dictionary = data.nodes[path]
		if row.get("type") in ["farm", "machine"]:
			var resource_path: String = row.get("resource", "")
			if resource_path != "":
				if not resource_path.begins_with("res://") or not ResourceLoader.exists(resource_path):
					return "存档引用的资源不存在：" + resource_path
				var resource := load(resource_path)
				if (row.type == "farm" and not resource is ShopItemData) or (row.type == "machine" and not resource is EssenceRecipeData):
					return "存档资源类型不兼容"
		elif row.get("type") == "counter":
			if not node is SalesCounter or row.products.size() != node.slot_products.size():
				return "柜台容量不兼容"
			for id in row.products:
				if id != "" and node.get_product(StringName(id)) == null:
					return "存档商品不存在：" + str(id)
	var exploration: ExplorationPanel = scene.get_node("ExplorationLayer/ExplorationPanel")
	var area := exploration.area_by_id(StringName(data.exploration.get("area_id", "")))
	if area == null or area.map_scene == null:
		return "存档探索区域不存在"
	return ""

static func restore(data: Dictionary, scene: Node) -> String:
	var error := validate(data, scene)
	if error != "":
		return error
	var manager: WorkerTaskManager = scene.get_node("WorldRoot/ZoneRoot/WorkerSystem/TaskManager")
	var roster_count := 0
	for row: Dictionary in data.nodes.values():
		if row.get("type") == "worker":
			roster_count += 1
	manager.set_worker_count(roster_count)
	# Restore synchronously while the tree is paused: no rewards or deductions fire.
	for node in descendants(scene):
		if node is FactoryWorker:
			node.cancel_current("读取存档")
		elif node is WorkerTaskManager:
			node.cancel_all()
	assign_fields(GameState, data.global, GLOBAL_FIELDS)
	Technology.restore(data.get("technology", {}))
	GameState.selected_seed_id = &""
	GameState.selected_shop_item = null
	for path in data.nodes:
		var node: Node = scene.get_node(NodePath(path))
		var row: Dictionary = data.nodes[path]
		match row.type:
			"farm":
				node.pending_harvest = -1
				assign_fields(node, row, FARM_FIELDS)
				node.planted_crop_data = load(row.resource) if row.resource != "" else null
				node.worker_reserved_by = &""
				node.update_visual()
			"machine":
				node.pending_output = -1
				assign_fields(node, row, MACHINE_FIELDS)
				node.current_recipe = load(row.resource) if row.resource != "" else null
				node.is_player_accelerating = false
				node.update_visual()
			"counter":
				assign_fields(node, row, COUNTER_FIELDS)
				for i in range(row.products.size()):
					node.slot_products[i] = node.get_product(StringName(row.products[i])) if row.products[i] != "" else null
				node._auto_requested = node.auto_stock_enabled
				node._refresh()
			"manager":
				assign_fields(node, row, MANAGER_FIELDS)
				node.tasks.clear()
				for saved_task in row.tasks:
					var task := WorkerTask.new()
					assign_fields(task, saved_task, TASK_FIELDS)
					task.target_ref = weakref(node.navigation.resolve_target(task.target_id))
					node.tasks.append(task)
			"worker":
				assign_fields(node.config, row.config, CONFIG_FIELDS)
				assign_fields(node, row, WORKER_FIELDS)
	# Rebind tasks after both manager tasks and all farm revisions have been restored.
	scene.set_exploration_collapsed(bool(data.settings.get("collapsed", false)))
	for path in data.nodes:
		var row: Dictionary = data.nodes[path]
		if row.type != "worker":
			continue
		var worker: FactoryWorker = scene.get_node(NodePath(path))
		worker.current_task = null
		for task in worker.manager.tasks:
			if task.task_id == row.task_id:
				worker.current_task = task
				task.worker_ref = weakref(worker)
				if task.kind == WorkerTask.Kind.HARVEST:
					task.target().reserve_for_worker(worker.worker_id)
		worker.navigation.rebuild()
		if worker.state == FactoryWorker.State.MOVING:
			worker._begin_movement()
			worker._travel_time = row._travel_time
			worker._stuck_time = row._stuck_time
		worker._progress_position = worker.global_position
		worker._refresh_visuals()
	var exploration: ExplorationPanel = scene.get_node("ExplorationLayer/ExplorationPanel")
	exploration.restore_save_data(data.exploration)
	scene.get_window().always_on_top = bool(data.settings.get("always_on_top", true))
	GameState.coins_changed.emit(GameState.coins)
	GameState.progression_changed.emit()
	return ""

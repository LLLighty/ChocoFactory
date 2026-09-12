class_name WorkerNavigation
extends Node2D

signal rebuilt

@export_group("行走区域（相对 ZoneRoot）")
@export var walkable_rect: Rect2 = Rect2(8, 48, 1904, 280)
@export_range(2, 64, 1) var cell_size: int = 8
## 至少等于最大员工 Body Radius；过大可能堵住窄通道。
@export_range(0.0, 32.0, 0.5) var clearance: float = 4.0
@export var allow_diagonal: bool = true
@export_range(0.0, 100.0, 1.0) var endpoint_snap_distance: float = 12.0
@export_range(0.1, 30.0, 0.1) var obstacle_check_interval: float = 0.5

@export_group("目标与障碍")
@export var targets: Array[WorkerTargetData] = []
## 额外障碍 Control 路径，相对于 ZoneRoot，如六个柜台。
@export var extra_obstacle_paths: Array[NodePath] = []
## 手动绘制墙、装饰等障碍，相对于 ZoneRoot。
@export var extra_obstacle_rects: Array[Rect2] = []
@export var show_debug_grid: bool = false
@export var debug_color: Color = Color(0.3, 0.8, 0.9, 0.2)

var grid := AStarGrid2D.new()
var revision: int = 0
var ready_for_paths: bool = false
var last_error: String = ""
var _obstacles: Array[Rect2] = []
var _check_time: float = 0.0
var _configuration_hash: int = 0

func _ready() -> void:
	call_deferred("rebuild")

func get_zone() -> Node2D:
	return get_parent().get_parent() as Node2D

func get_definition(id: StringName) -> WorkerTargetData:
	for data in targets:
		if data != null and data.target_id == id:
			return data
	return null

func resolve_target(id: StringName) -> Node2D:
	var data := get_definition(id)
	return get_zone().get_node_or_null(data.target_path) as Node2D if data != null else null

func get_work_position(id: StringName) -> Vector2:
	var data := get_definition(id)
	var target := resolve_target(id)
	if data == null or target == null:
		return Vector2.INF
	var visual := target.get_node_or_null(data.visual_path) as Control if not data.visual_path.is_empty() else null
	if data.work_point_mode == WorkerTargetData.WorkPointMode.BELOW_VISUAL and visual != null:
		var rect := visual.get_global_rect()
		return Vector2(rect.get_center().x, rect.end.y) + data.work_offset
	if target.has_method("get_work_position"):
		return target.get_work_position() + data.work_offset
	return target.global_position + data.work_offset

func _collect_obstacles() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for data in targets:
		if data == null or not data.blocks_navigation or data.visual_path.is_empty():
			continue
		var target := resolve_target(data.target_id)
		var visual := target.get_node_or_null(data.visual_path) as Control if target != null else null
		if visual != null and visual.is_visible_in_tree():
			result.append(visual.get_global_rect().grow(clearance))
	for path in extra_obstacle_paths:
		var visual := get_zone().get_node_or_null(path) as Control
		if visual != null and visual.is_visible_in_tree():
			result.append(visual.get_global_rect().grow(clearance))
	for rect in extra_obstacle_rects:
		result.append(Rect2(get_zone().to_global(rect.position), rect.size).grow(clearance))
	return result

func _process(delta: float) -> void:
	_check_time -= delta
	if _check_time > 0.0:
		return
	_check_time = maxf(0.1, obstacle_check_interval)
	var obstacles := _collect_obstacles()
	var config_hash := hash([walkable_rect, cell_size, clearance, allow_diagonal])
	if obstacles != _obstacles or config_hash != _configuration_hash:
		rebuild()

func rebuild() -> void:
	_obstacles = _collect_obstacles()
	_configuration_hash = hash([walkable_rect, cell_size, clearance, allow_diagonal])
	var step := maxi(2, cell_size)
	var dimensions := Vector2i(floori(walkable_rect.size.x / step), floori(walkable_rect.size.y / step))
	ready_for_paths = false
	if dimensions.x <= 0 or dimensions.y <= 0 or dimensions.x * dimensions.y > 250000:
		last_error = "行走区域为空或网格过密，请检查区域和 Cell Size"
		return
	grid.region = Rect2i(Vector2i.ZERO, dimensions)
	grid.cell_size = Vector2(step, step)
	grid.offset = get_zone().to_global(walkable_rect.position) + Vector2.ONE * step * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES if allow_diagonal else AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for y in range(dimensions.y):
		for x in range(dimensions.x):
			var id := Vector2i(x, y)
			var point := grid.get_point_position(id)
			var cell_rect := Rect2(point - Vector2.ONE * step * 0.5, Vector2.ONE * step)
			for rect in _obstacles:
				if rect.intersects(cell_rect):
					grid.set_point_solid(id)
					break
	ready_for_paths = true
	last_error = ""
	revision += 1
	queue_redraw()
	rebuilt.emit()

func _cell(point: Vector2) -> Vector2i:
	var origin := get_zone().to_global(walkable_rect.position)
	return Vector2i(floori((point.x - origin.x) / maxi(2, cell_size)), floori((point.y - origin.y) / maxi(2, cell_size)))

func is_walkable(point: Vector2) -> bool:
	if not ready_for_paths:
		return false
	var id := _cell(point)
	return grid.region.has_point(id) and not grid.is_point_solid(id)

func _nearest_cell(point: Vector2) -> Vector2i:
	var center := _cell(point)
	var result := Vector2i(-1, -1)
	var best := INF
	var radius := ceili(endpoint_snap_distance / maxi(2, cell_size)) + 1
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var id := Vector2i(x, y)
			if not grid.region.has_point(id) or grid.is_point_solid(id):
				continue
			var distance := grid.get_point_position(id).distance_to(point)
			if distance <= endpoint_snap_distance and distance < best:
				best = distance
				result = id
	return result

func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	last_error = ""
	if not ready_for_paths or not to.is_finite():
		last_error = "导航未准备好或目标不存在"
		return PackedVector2Array()
	if not is_walkable(from):
		last_error = "员工当前位置被障碍占用，请调整出生点或移开障碍"
		return PackedVector2Array()
	var start := _nearest_cell(from)
	var end := _nearest_cell(to)
	if start == Vector2i(-1, -1) or end == Vector2i(-1, -1):
		last_error = "出生点或工作点不在可行走区域"
		return PackedVector2Array()
	var path := grid.get_point_path(start, end)
	if path.is_empty():
		last_error = "目标不可达：通道被障碍阻挡"
	return path

func _draw() -> void:
	if not show_debug_grid or not ready_for_paths:
		return
	for y in range(grid.region.size.y):
		for x in range(grid.region.size.x):
			var id := Vector2i(x, y)
			if not grid.is_point_solid(id):
				draw_circle(to_local(grid.get_point_position(id)), 1.2, debug_color)

# A resizing machine panel can cover a worker's previous work point.
# Recover only to a nearby free cell, never jump across the factory.
func recovery_position(point: Vector2, max_distance: float = 96.0) -> Vector2:
	if is_walkable(point): return point
	if not ready_for_paths: return Vector2.INF
	var center := _cell(point)
	var radius := ceili(max_distance / maxi(2, cell_size))
	var best := max_distance
	var result := Vector2.INF
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var id := Vector2i(x, y)
			if not grid.region.has_point(id) or grid.is_point_solid(id): continue
			var candidate := grid.get_point_position(id)
			var distance := point.distance_to(candidate)
			if distance < best:
				best = distance
				result = candidate
	return result

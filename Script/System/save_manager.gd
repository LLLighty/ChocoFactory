extends Node

const VERSION := 1
var save_directory: String = "user://saves"
var current_slot: int = -1
var pending: Dictionary = {}
var last_error: String = ""
var startup_attempted: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func slot_path(slot: int) -> String:
	return save_directory.path_join("slot_%d.save" % (slot + 1))

func read_slot(slot: int) -> Dictionary:
	last_error = ""
	if slot < 0 or slot > 2:
		last_error = "无效存档栏"
		return {}
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "无法读取存档"
		return {}
	var value: Variant = file.get_var(false)
	if not value is Dictionary or value.get("version") != VERSION or not value.get("payload") is PackedByteArray:
		last_error = "存档损坏或版本不兼容"
		return {}
	var payload: PackedByteArray = value.payload
	if payload.hex_encode().sha256_text() != value.get("checksum", ""):
		last_error = "存档校验失败"
		return {}
	var data: Variant = bytes_to_var(payload)
	if not data is Dictionary:
		last_error = "存档内容无效"
		return {}
	return {"data": data, "saved_at": value.get("saved_at", "未知时间"),
		"saved_for_exit": bool(value.get("saved_for_exit", false)),
		"saved_order": float(value.get("saved_order", 0.0)),
		"exit_order": float(value.get("exit_order", value.get("saved_order", 0.0) if value.get("saved_for_exit", false) else 0.0))}

func save_slot(slot: int, scene: Node, for_exit: bool = false) -> bool:
	last_error = ""
	if slot < 0 or slot > 2:
		last_error = "请选择一个存档栏"
		return false
	if FileAccess.file_exists(save_directory) or FileAccess.file_exists(save_directory.get_base_dir()):
		last_error = "存档目录被文件占用"
		return false
	var error := DirAccess.make_dir_recursive_absolute(save_directory)
	if error != OK:
		last_error = "无法创建存档目录：" + error_string(error)
		return false
	var previous := read_slot(slot)
	last_error = ""
	var now := Time.get_unix_time_from_system()
	var exit_order := now if for_exit else float(previous.get("exit_order", 0.0))
	var data := GameSnapshot.capture(scene)
	var payload := var_to_bytes(data)
	var envelope := {"version": VERSION, "saved_at": Time.get_datetime_string_from_system().replace("T", " "),
		"checksum": payload.hex_encode().sha256_text(), "payload": payload,
		"saved_for_exit": exit_order > 0.0, "saved_order": now, "exit_order": exit_order}
	var path := slot_path(slot)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		last_error = "写入失败：" + error_string(FileAccess.get_open_error())
		return false
	file.store_var(envelope, false)
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		last_error = "写入存档失败：" + error_string(error)
		return false
	# Keep the previous complete save if replacement fails.
	var backup := path + ".bak"
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup):
			error = DirAccess.remove_absolute(backup)
			if error != OK:
				last_error = "无法更新备份：" + error_string(error)
				return false
		error = DirAccess.rename_absolute(path, backup)
		if error != OK:
			last_error = "无法备份原存档：" + error_string(error)
			return false
	error = DirAccess.rename_absolute(temp, path)
	if error != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup, path)
		last_error = "无法完成保存：" + error_string(error)
		return false
	current_slot = slot
	return true

func latest_slot() -> int:
	var latest := -1
	var date := ""
	for slot in range(3):
		var saved := read_slot(slot)
		if not saved.is_empty() and str(saved.saved_at) >= date:
			date = str(saved.saved_at)
			latest = slot
	return latest

func start_new(slot: int) -> void:
	startup_attempted = true
	current_slot = slot
	pending.clear()
	GameState.reset_game()
	GameState.coins = 5000
	get_tree().paused = false
	get_tree().change_scene_to_file("res://Scene/main_scene.tscn")

func load_slot(slot: int) -> bool:
	startup_attempted = true
	var saved := read_slot(slot)
	if saved.is_empty():
		if last_error == "": last_error = "此栏没有存档"
		return false
	pending = saved.data
	current_slot = slot
	get_tree().paused = true
	var error := get_tree().change_scene_to_file("res://Scene/main_scene.tscn")
	if error != OK:
		last_error = "无法进入游戏：" + error_string(error)
		pending.clear()
		get_tree().paused = false
		return false
	return true

func finish_loading(scene: Node) -> void:
	if pending.is_empty():
		return
	last_error = GameSnapshot.restore(pending, scene)
	pending.clear()
	if last_error != "":
		get_tree().change_scene_to_file("res://Scene/UI/main_menu.tscn")
	get_tree().paused = false

# Only the initial menu may continue automatically; returning to it remains explicit.
func resume_slot() -> int:
	var selected := -1
	var best_exit := false
	var best_order := -1.0
	var best_date := ""
	for slot in range(3):
		var saved := read_slot(slot)
		if saved.is_empty(): continue
		var exiting: bool = saved.saved_for_exit
		var order: float = saved.exit_order if exiting else saved.saved_order
		var date := str(saved.saved_at)
		if selected < 0 or (exiting and not best_exit) or (exiting == best_exit and (order > best_order or (order == best_order and date > best_date))):
			selected = slot
			best_exit = exiting
			best_order = order
			best_date = date
	return selected

func try_startup_resume() -> bool:
	if startup_attempted: return false
	startup_attempted = true
	var slot := resume_slot()
	return load_slot(slot) if slot >= 0 else false

class_name WorkerTask
extends RefCounted

enum Kind { HARVEST, TEST, PLANT, START_MACHINE, COLLECT_OUTPUT }

var resource_path: String = ""
var plan_revision: int = 0
var task_id: int = 0
var kind: Kind = Kind.HARVEST
var target_id: StringName
var target_ref: WeakRef
var crop_revision: int = -1
var priority: int = 0
var work_duration: float = 2.0
var claimed_by: StringName = &""
var worker_ref: WeakRef
var failure_count: int = 0
var last_failure: String = ""

func target() -> Node2D:
	return target_ref.get_ref() as Node2D if target_ref != null else null

func title() -> String:
	return ["收获农田", "测试工作", "种植作物", "启动加工", "收取产物"][kind]

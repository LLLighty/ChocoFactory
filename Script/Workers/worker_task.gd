class_name WorkerTask
extends RefCounted

enum Kind { HARVEST, TEST }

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
	return "收获农田" if kind == Kind.HARVEST else "测试工作"

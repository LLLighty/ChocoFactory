class_name CustomerProfileData
extends Resource

enum IntervalMode { FIXED, RANDOM_RANGE }

@export_group("顾客类型")
@export var display_name: String = "普通顾客"
@export var enabled: bool = true
## 每轮只抽取一类顾客，全柜台共用一条时间线，不会叠加刷新。
@export_range(0.0, 1000.0, 0.1) var selection_weight: float = 1.0

@export_group("刷新间隔（秒）")
@export var interval_mode: IntervalMode = IntervalMode.RANDOM_RANGE
@export_range(0.1, 3600.0, 0.1) var fixed_interval: float = 120.0
@export_range(0.1, 3600.0, 0.1) var interval_min: float = 60.0
@export_range(0.1, 3600.0, 0.1) var interval_max: float = 180.0

func roll_interval(random: RandomNumberGenerator) -> float:
	if interval_mode == IntervalMode.FIXED:
		return maxf(0.1, fixed_interval)
	var lower := maxf(0.1, minf(interval_min, interval_max))
	var upper := maxf(lower, maxf(interval_min, interval_max))
	return random.randf_range(lower, upper)

class_name Technology
extends RefCounted

# 按分支顺序排列；root 为免费、无效果的共同起点。
const NODES = {
	"grow": {"name": "揠苗助长", "branch": "种植", "parent": "root", "cost": 300, "effect": "生长速度增加20%"},
	"harvest": {"name": "没想好名反正加收货数量", "branch": "种植", "parent": "grow", "cost": 300, "effect": "每次收获有20%概率增加1个收获物"},
	"maker": {"name": "Blender Plus", "branch": "制造", "parent": "root", "cost": 300, "effect": "巧克力制造机生产速率增加20%"},
	"extractor": {"name": "加大马力", "branch": "制造", "parent": "maker", "cost": 300, "effect": "精粹提取机生产速率增加20%"},
	"move": {"name": "资本家", "branch": "员工", "parent": "root", "cost": 300, "effect": "所有员工移动速度增加20%"},
	"carry": {"name": "搬运大师", "branch": "员工", "parent": "move", "cost": 300, "effect": "所有员工每次收取农田或机器产物的数量上限+1；剩余产物保留"},
	"traffic": {"name": "大甩卖", "branch": "售卖", "parent": "root", "cost": 300, "effect": "客流量增加20%（顾客到来速率×1.2）"},
	"purchase": {"name": "买二送零", "branch": "售卖", "parent": "traffic", "cost": 300, "effect": "每位顾客有20%概率再购买1份已上架商品，按该商品售价付款"},
}

static func unlocked(id: String) -> bool:
	return id == "root" or GameState.technology_spent.has(id)

static func rate(id: String) -> float:
	return 1.2 if unlocked(id) else 1.0

static func bonus(id: String, roll: float) -> bool:
	return unlocked(id) and roll < 0.2

static func unlock(id: String) -> String:
	if not NODES.has(id): return "主节点已开启，无额外效果"
	if unlocked(id): return "该节点已解锁"
	var node: Dictionary = NODES[id]
	if not unlocked(node.parent): return "请先解锁前置节点：" + str(NODES[node.parent].name)
	if not GameState.can_afford(node.cost): return "金币不足，需要%d金币" % node.cost
	# 先记录再扣款，避免金币信号监听者重入导致重复解锁。
	GameState.technology_spent[id] = int(node.cost)
	if not GameState.try_spend_coins(node.cost):
		GameState.technology_spent.erase(id)
		return "金币不足"
	return "已解锁：" + str(node.name)

static func spent_total() -> int:
	var total := 0
	for amount in GameState.technology_spent.values(): total += maxi(0, int(amount))
	return total

static func refund() -> int:
	var amount := spent_total()
	GameState.technology_spent.clear()
	GameState.add_coins(amount)
	GameState.progression_changed.emit()
	return amount

static func restore(value: Variant) -> void:
	GameState.technology_spent.clear()
	if not value is Dictionary: return
	for id in NODES:
		if value.has(id) and unlocked(NODES[id].parent):
			GameState.technology_spent[id] = clampi(int(value[id]), 0, int(NODES[id].cost))

class_name RecipeResearch
extends RefCounted
const IDS = ['dark_chocolate', 'raw_chocolate', 'milk_chocolate', 'white_chocolate', 'strawberry_milk_dark_chocolate', 'strawberry_white_chocolate', 'strawberry_chocolate', 'mint_strawberry_white_chocolate', 'mint_strawberry_dark_chocolate', 'mint_chocolate', 'mint_milk_chocolate', 'mint_white_chocolate']
const ESSENCES = [&"dark_essence", &"white_essence", &"strawberry_essence", &"mint_essence"]
static func recipes() -> Array[EssenceRecipeData]:
	var result: Array[EssenceRecipeData] = []
	for id in IDS:
		result.append(load("res://Script/Data/ChocolateRecipeData/" + id + "_recipe.tres"))
	return result
static func unlocked(recipe: EssenceRecipeData) -> bool:
	return recipe != null and (not recipe.requires_research or bool(GameState.unlock_flags.get("recipe/" + String(recipe.recipe_id), false)))
static func mix(parts: Dictionary) -> String:
	var total := 0
	for id in parts:
		if not ESSENCES.has(StringName(id)) or not parts[id] is int or int(parts[id]) < 0:
			return "无效的精粹配置"
		total += int(parts[id])
	if total != 3:
		return "普通盘子需要放入 3 份精粹才能研发"
	for recipe in recipes():
		var matches := true
		var required := {}
		for ingredient in recipe.ingredients:
			required[ingredient.item_id] = ingredient.amount
		for id in ESSENCES:
			if int(parts.get(id, 0)) != int(required.get(id, 0)): matches = false
		if not matches: continue
		if unlocked(recipe): return "已解锁：" + recipe.display_name + "（未消耗材料）"
		if not GameState.try_remove_items(required): return "精粹库存不足"
		GameState.set_unlock_flag(StringName("recipe/" + String(recipe.recipe_id)), true)
		var count := 0
		for known in recipes():
			if unlocked(known): count += 1
		GameState.set_unlocked_recipe_count(count)
		return "研发成功：" + recipe.display_name
	return "未发现配方，材料未消耗"

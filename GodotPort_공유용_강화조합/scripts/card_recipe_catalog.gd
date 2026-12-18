## 외부 CSV에서 카드 조합식을 읽고 필수 열과 중복 ID를 확인합니다.
extends RefCounted
class_name CardRecipeCatalog

const DEFAULT_RECIPE_PATH: String = "res://data/card_recipes.csv"

## 조합식 CSV를 읽어 {ok, recipes} 또는 {ok=false, reason}을 반환합니다.
static func load_csv(path: String = DEFAULT_RECIPE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "RECIPE_FILE_NOT_FOUND", "recipes": {}}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "RECIPE_FILE_OPEN_FAILED", "recipes": {}}
	var recipes: Dictionary = {}
	var row_index := 0
	while not file.eof_reached():
		var row := file.get_csv_line()
		row_index += 1
		if row.size() == 1 and row[0].strip_edges().is_empty():
			continue
		var first_cell := row[0].strip_edges().trim_prefix("\uFEFF") if not row.is_empty() else ""
		if first_cell.to_lower() == "recipe_id":
			continue
		if row.size() < 5:
			return {"ok": false, "reason": "INVALID_RECIPE_ROW_%d" % row_index, "recipes": {}}
		var recipe_id := StringName(row[0].strip_edges())
		var material_ids: Array[StringName] = []
		for material_text in row[1].split("|", false):
			var material_id := StringName(material_text.strip_edges())
			if not material_id.is_empty():
				material_ids.append(material_id)
		var result_card_id := StringName(row[2].strip_edges())
		var consume_text := row[3].strip_edges().to_lower()
		var upgrade_text := row[4].strip_edges()
		if recipe_id.is_empty() or material_ids.is_empty() or result_card_id.is_empty():
			return {"ok": false, "reason": "MISSING_RECIPE_VALUE_ROW_%d" % row_index, "recipes": {}}
		if recipes.has(recipe_id):
			return {"ok": false, "reason": "DUPLICATE_RECIPE_ID_ROW_%d" % row_index, "recipes": {}}
		if consume_text != "true" and consume_text != "false":
			return {"ok": false, "reason": "INVALID_CONSUME_FLAG_ROW_%d" % row_index, "recipes": {}}
		if not upgrade_text.is_valid_int() or upgrade_text.to_int() < 0:
			return {"ok": false, "reason": "INVALID_RESULT_UPGRADE_ROW_%d" % row_index, "recipes": {}}
		recipes[recipe_id] = {
			"recipe_id": recipe_id,
			"material_card_ids": material_ids,
			"result_card_id": result_card_id,
			"consume_materials": consume_text == "true",
			"result_upgrade_level": upgrade_text.to_int()
		}
	if recipes.is_empty():
		return {"ok": false, "reason": "RECIPE_CATALOG_EMPTY", "recipes": {}}
	return {"ok": true, "recipes": recipes}

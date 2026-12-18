## 장비 슬롯과 행동 카드 변환 대응 관계를 외부 CSV에서 읽습니다.
extends RefCounted
class_name EquipmentConversionCatalog

const DEFAULT_PATH: String = "res://data/equipment_conversions.csv"

static func load_csv(path: String = DEFAULT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "CONVERSION_FILE_NOT_FOUND", "mappings": []}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "CONVERSION_FILE_OPEN_FAILED", "mappings": []}
	var mappings: Array[Dictionary] = []
	var seen_pairs: Dictionary = {}
	var seen_targets: Dictionary = {}
	var row_index := 0
	while not file.eof_reached():
		var row := file.get_csv_line()
		row_index += 1
		if row.size() == 1 and row[0].strip_edges().is_empty():
			continue
		var first_cell := row[0].strip_edges().trim_prefix("\uFEFF") if not row.is_empty() else ""
		if first_cell.to_lower() == "equipment_card_id":
			continue
		if row.size() < 4:
			return {"ok": false, "reason": "INVALID_CONVERSION_ROW_%d" % row_index, "mappings": []}
		var equipment_id := StringName(row[0].strip_edges())
		var slot := StringName(row[1].strip_edges().to_lower())
		var source_id := StringName(row[2].strip_edges())
		var target_id := StringName(row[3].strip_edges())
		if equipment_id.is_empty() or source_id.is_empty() or target_id.is_empty() or source_id == target_id or not [&"weapon", &"equipment", &"tool"].has(slot):
			return {"ok": false, "reason": "MISSING_OR_INVALID_CONVERSION_VALUE_ROW_%d" % row_index, "mappings": []}
		var pair_key := str(equipment_id) + "/" + str(slot) + "/" + str(source_id)
		if seen_pairs.has(pair_key):
			return {"ok": false, "reason": "DUPLICATE_CONVERSION_SOURCE_ROW_%d" % row_index, "mappings": []}
		var target_key := str(equipment_id) + "/" + str(slot) + "/" + str(target_id)
		if seen_targets.has(target_key):
			return {"ok": false, "reason": "AMBIGUOUS_CONVERSION_TARGET_ROW_%d" % row_index, "mappings": []}
		seen_pairs[pair_key] = true
		seen_targets[target_key] = true
		mappings.append({
			"equipment_card_id": equipment_id,
			"slot": slot,
			"source_card_id": source_id,
			"target_card_id": target_id
		})
	return {"ok": true, "mappings": mappings}

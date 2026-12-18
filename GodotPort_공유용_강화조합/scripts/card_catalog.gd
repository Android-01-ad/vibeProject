## cards.csv를 CardDefinition 목록으로 읽고 각 행의 필수 형식과 ID 중복을 검증합니다.
## 성공 시 {ok, cards}, 실패 시 {ok=false, reason, cards=[]}를 반환합니다.
extends RefCounted
class_name CardCatalog

## 기본 CSV 경로 또는 지정 경로를 읽고 각 행을 CardDefinition으로 만듭니다.
static func load_csv(path: String = "res://data/cards.csv") -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "CARD_FILE_NOT_FOUND", "cards": []}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "reason": "CARD_FILE_OPEN_FAILED", "cards": []}
	# 중복 ID는 시작 카드 선택과 런 중 ID 검색을 모호하게 하므로 거부합니다.
	var cards: Array[CardDefinition] = []
	var seen_ids: Dictionary = {}
	var row_index := 0
	# CSV를 한 행씩 읽으며 빈 행과 BOM이 포함된 헤더 행을 건너뜁니다.
	while not file.eof_reached():
		var row := file.get_csv_line()
		row_index += 1
		if row.size() == 1 and row[0].strip_edges().is_empty():
			continue
		var first_cell := row[0].strip_edges().trim_prefix("\uFEFF") if not row.is_empty() else ""
		if row.size() > 0 and first_cell.to_lower() == "id":
			continue
		if row.size() < 9:
			return {"ok": false, "reason": "INVALID_CSV_ROW_%d" % row_index, "cards": []}
		# CSV 열 순서: id,name,description,tier,type,cost,target,effect,value,...
		var card := CardDefinition.new()
		card.id = StringName(row[0].strip_edges())
		card.card_name = row[1].strip_edges()
		card.description = row[2].strip_edges()
		var tier_text := row[3].strip_edges().to_lower()
		if tier_text != "lower" and tier_text != "upper":
			return {"ok": false, "reason": "INVALID_TIER_ROW_%d" % row_index, "cards": []}
		card.tier = CardDefinition.Tier.UPPER if tier_text == "upper" else CardDefinition.Tier.LOWER
		var parsed_type := _parse_card_type(row[4].strip_edges())
		if parsed_type < 0:
			return {"ok": false, "reason": "INVALID_TYPE_ROW_%d" % row_index, "cards": []}
		card.card_type = parsed_type
		var cost_text := row[5].strip_edges()
		card.target_type = StringName(row[6].strip_edges().to_lower())
		var effect_type := row[7].strip_edges().to_lower()
		var value_text := row[8].strip_edges()
		if not cost_text.is_valid_int() or not value_text.is_valid_int():
			return {"ok": false, "reason": "INVALID_NUMBER_ROW_%d" % row_index, "cards": []}
		card.cost = cost_text.to_int()
		var value := value_text.to_int()
		if card.id.is_empty() or card.card_name.is_empty() or card.target_type.is_empty() or effect_type.is_empty():
			return {"ok": false, "reason": "MISSING_REQUIRED_VALUE_ROW_%d" % row_index, "cards": []}
		if seen_ids.has(card.id):
			return {"ok": false, "reason": "DUPLICATE_CARD_ID_ROW_%d" % row_index, "cards": []}
		if card.cost < 0 or value < 0 or not ["damage", "defend", "heal", "interact"].has(effect_type):
			return {"ok": false, "reason": "INVALID_EFFECT_OR_COST_ROW_%d" % row_index, "cards": []}
		card.effects.append({"type": effect_type, "value": value})
		# 두 메타데이터 열은 파일에 있을 때만 보관하며, 현재 게임 로직은 해석하지 않습니다.
		if row.size() > 9:
			card.equipment_dependency = StringName(row[9].strip_edges())
		if row.size() > 10:
			card.conversion_group = StringName(row[10].strip_edges())
		if row.size() > 11:
			card.equipment_slot = StringName(row[11].strip_edges().to_lower())
		if not card.equipment_slot.is_empty():
			if card.tier != CardDefinition.Tier.UPPER or not [&"weapon", &"equipment", &"tool"].has(card.equipment_slot):
				return {"ok": false, "reason": "INVALID_EQUIPMENT_SLOT_ROW_%d" % row_index, "cards": []}
		cards.append(card)
		seen_ids[card.id] = true
	if cards.is_empty():
		return {"ok": false, "reason": "CARD_CATALOG_EMPTY", "cards": []}
	return {"ok": true, "cards": cards}

## CSV의 영문 카드 분류명을 프로젝트 enum 값으로 변환합니다.
## 알 수 없는 문자열은 -1을 반환해 잘못된 데이터로 처리합니다.
static func _parse_card_type(value: String) -> int:
	match value.to_lower():
		"combat": return CardDefinition.CardType.COMBAT
		"exploration": return CardDefinition.CardType.EXPLORATION
		"special": return CardDefinition.CardType.SPECIAL
		_: return -1

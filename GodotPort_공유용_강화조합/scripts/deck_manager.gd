## 보유 카드, 전투 중 더미, 장비/도구 영역을 분리해 관리합니다.
## 각 CardInstance는 draw_pile/hand/discard_pile 중 한 곳에만 존재해야 합니다.
extends RefCounted
class_name DeckManager

## UI와 다른 로직 계층에 카드 이동을 알립니다.
signal card_drawn(card: CardInstance)
signal card_discarded(card: CardInstance)

## 런 전체 소유 목록과 전투 중 카드 영역, 장비 슬롯입니다.
var owned_cards: Array[CardInstance] = []
var draw_pile: Array[CardInstance] = []
var hand: Array[CardInstance] = []
var discard_pile: Array[CardInstance] = []
var equipment: Array[CardDefinition] = []
var tools: Array[CardDefinition] = []
## 장착 상태는 행동 카드 영역과 분리해 슬롯별로 보관합니다.
var equipped_items: Dictionary = {&"weapon": null, &"equipment": null, &"tool": null}
var selected_start_bundle: StringName = &""

## 새 런을 위해 카드와 시작 묶음 기록을 전부 비웁니다.
func clear_run() -> void:
	owned_cards.clear()
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	equipment.clear()
	tools.clear()
	equipped_items = {&"weapon": null, &"equipment": null, &"tool": null}
	selected_start_bundle = &""

## 행동 카드만 한 번 추가하는 시작 묶음 선택 API입니다.
func select_starting_bundle(bundle_id: StringName, definitions: Array[CardDefinition]) -> Dictionary:
	if not owned_cards.is_empty() or not selected_start_bundle.is_empty():
		return {"ok": false, "reason": "START_BUNDLE_ALREADY_SELECTED"}
	if bundle_id.is_empty() or definitions.is_empty():
		return {"ok": false, "reason": "INVALID_START_BUNDLE"}
	for definition in definitions:
		if definition == null or not definition.is_playable_action():
			return {"ok": false, "reason": "BUNDLE_CONTAINS_NON_ACTION_CARD"}
	for definition in definitions:
		owned_cards.append(CardInstance.new(definition))
	selected_start_bundle = bundle_id
	_initialize_draw_pile()
	return {"ok": true, "card_count": owned_cards.size()}

## 신규 행동 카드를 소유 목록과 버림 더미에 추가합니다.
func add_card(definition: CardDefinition) -> Dictionary:
	if definition == null:
		return {"ok": false, "reason": "INVALID_CARD"}
	if not definition.is_playable_action():
		return {"ok": false, "reason": "UPPER_CARD_NOT_IN_ACTION_DECK"}
	var instance := CardInstance.new(definition)
	owned_cards.append(instance)
	discard_pile.append(instance)
	return {"ok": true, "instance_id": instance.instance_id}

## 상위 카드를 행동 덱과 분리된 장비 영역에 넣습니다.
func add_equipment(definition: CardDefinition) -> Dictionary:
	if definition == null or definition.tier != CardDefinition.Tier.UPPER:
		return {"ok": false, "reason": "INVALID_EQUIPMENT_CARD"}
	equipment.append(definition)
	return {"ok": true}

## 상위 카드를 행동 덱과 분리된 도구 영역에 넣습니다.
func add_tool(definition: CardDefinition) -> Dictionary:
	if definition == null or definition.tier != CardDefinition.Tier.UPPER:
		return {"ok": false, "reason": "INVALID_TOOL_CARD"}
	tools.append(definition)
	return {"ok": true}

## 소유한 상위 카드를 올바른 슬롯에 장착하고 이전 장비를 반환합니다.
func equip_item(slot: StringName, definition: CardDefinition) -> Dictionary:
	if not [&"weapon", &"equipment", &"tool"].has(slot):
		return {"ok": false, "reason": "INVALID_EQUIPMENT_SLOT"}
	if definition == null or definition.tier != CardDefinition.Tier.UPPER:
		return {"ok": false, "reason": "INVALID_EQUIPMENT_CARD"}
	if definition.equipment_slot != slot:
		return {"ok": false, "reason": "EQUIPMENT_SLOT_MISMATCH"}
	var inventory: Array[CardDefinition] = tools if slot == &"tool" else equipment
	if not inventory.has(definition):
		return {"ok": false, "reason": "EQUIPMENT_NOT_OWNED"}
	var previous: CardDefinition = equipped_items.get(slot)
	equipped_items[slot] = definition
	return {"ok": true, "previous": previous, "current": definition}

## 슬롯 장비를 비우고 이전 장비를 반환합니다.
func unequip_item(slot: StringName) -> Dictionary:
	if not equipped_items.has(slot):
		return {"ok": false, "reason": "INVALID_EQUIPMENT_SLOT"}
	var previous: CardDefinition = equipped_items.get(slot)
	if previous == null:
		return {"ok": false, "reason": "SLOT_ALREADY_EMPTY"}
	equipped_items[slot] = null
	return {"ok": true, "previous": previous, "current": null}

## 드로우 더미에서 카드를 뽑습니다. 비어 있으면 버림 더미를 섞어 사용합니다.
func draw_cards(amount: int, notify: bool = true) -> Array[CardInstance]:
	var drawn: Array[CardInstance] = []
	for _i in range(maxi(0, amount)):
		if draw_pile.is_empty():
			reshuffle_discard_into_draw()
		if draw_pile.is_empty():
			break
		var card: CardInstance = draw_pile.pop_back()
		hand.append(card)
		drawn.append(card)
	if notify:
		notify_cards_drawn(drawn)
	return drawn

## 모든 카드를 손패에 넣은 뒤 UI 알림을 보냅니다.
func notify_cards_drawn(cards: Array[CardInstance]) -> void:
	for card in cards:
		card_drawn.emit(card)

## 손패 전체를 버림 더미로 옮기고 변경 알림은 호출자에게 돌려줍니다.
func discard_hand_silently() -> Array[CardInstance]:
	var discarded: Array[CardInstance] = []
	discarded.assign(hand)
	hand.clear()
	discard_pile.append_array(discarded)
	return discarded

## 버림 더미 이동이 끝난 뒤 카드별 알림을 보냅니다.
func notify_cards_discarded(cards: Array[CardInstance]) -> void:
	for card in cards:
		card_discarded.emit(card)

## 다음 만남 전에 세 카드 영역을 검증하고 전체 카드를 섞어 시작 손패를 줍니다.
func prepare_for_encounter(opening_draw: int, notify: bool = true) -> Dictionary:
	# 활성 카드 영역을 바꾸기 전에 보유 목록과 객체 참조가 일치하는지 검증합니다.
	var owned_by_id: Dictionary = {}
	for card in owned_cards:
		if card == null or card.definition == null or owned_by_id.has(card.instance_id):
			return {"ok": false, "reason": "INVALID_OWNED_CARD_LIST"}
		owned_by_id[card.instance_id] = card
	# 각 영역에 있는 실제 보유 객체를 한 번씩 모아 드로우 더미를 다시 구성합니다.
	var cards: Array[CardInstance] = []
	cards.append_array(draw_pile)
	cards.append_array(hand)
	cards.append_array(discard_pile)
	var seen: Dictionary = {}
	for card in cards:
		if card == null or seen.has(card.instance_id):
			return {"ok": false, "reason": "DUPLICATE_OR_INVALID_CARD_ZONE"}
		if not owned_by_id.has(card.instance_id) or owned_by_id[card.instance_id] != card:
			return {"ok": false, "reason": "FOREIGN_CARD_INSTANCE_IN_ZONE"}
		seen[card.instance_id] = true
	if seen.size() != owned_by_id.size():
		return {"ok": false, "reason": "OWNED_CARD_ZONE_MISMATCH"}
	for card in owned_cards:
		if not seen.has(card.instance_id):
			return {"ok": false, "reason": "OWNED_CARD_MISSING_FROM_ZONES"}
	draw_pile.assign(cards)
	draw_pile.shuffle()
	hand.clear()
	discard_pile.clear()
	var drawn := draw_cards(opening_draw, false)
	if notify:
		notify_cards_drawn(drawn)
	return {"ok": true, "drawn": hand.size(), "drawn_cards": drawn}

## 지정한 손패 인스턴스를 버림 더미로 한 번 이동합니다.
func discard_card(instance_id: int) -> Dictionary:
	var result := discard_card_silently(instance_id)
	if result.ok:
		notify_card_discarded(result.card)
	return {"ok": result.ok, "reason": result.get("reason", "")}

## 손패 인스턴스가 그대로 존재하는지 미리 확인합니다.
func can_discard_card(instance_id: int, expected_card: CardInstance = null) -> bool:
	var index := _find_instance_index(hand, instance_id)
	if index < 0:
		return false
	return expected_card == null or hand[index] == expected_card

## 카드 signal 없이 인스턴스를 손패에서 버림 더미로 이동합니다.
func discard_card_silently(instance_id: int, expected_card: CardInstance = null) -> Dictionary:
	if not can_discard_card(instance_id, expected_card):
		return {"ok": false, "reason": "NOT_IN_HAND"}
	var index := _find_instance_index(hand, instance_id)
	var card: CardInstance = hand.pop_at(index)
	discard_pile.append(card)
	return {"ok": true, "card": card}

## 카드 이동과 나머지 게임 상태가 확정된 뒤 UI 알림을 보냅니다.
func notify_card_discarded(card: CardInstance) -> void:
	if card != null:
		card_discarded.emit(card)

## 턴 종료 시 남은 손패를 모두 버립니다.
func discard_hand() -> void:
	notify_cards_discarded(discard_hand_silently())

## 소유 행동 카드 중 지정 인스턴스 한 장만 강화합니다.
func upgrade_instance(instance_id: int, max_upgrade_level: int = 3) -> Dictionary:
	for card in owned_cards:
		if card != null and card.instance_id == instance_id:
			if card.definition == null or not card.definition.is_playable_action():
				return {"ok": false, "reason": "INVALID_UPGRADE_TARGET"}
			if card.upgrade_level >= maxi(0, max_upgrade_level):
				return {"ok": false, "reason": "MAX_UPGRADE_REACHED"}
			var previous_level := card.upgrade_level
			card.upgrade()
			var effects_after_upgrade: Array[Dictionary] = []
			for effect in card.definition.effects:
				var base_value := int(effect.get("value", 0))
				effects_after_upgrade.append({
					"type": effect.get("type", ""),
					"base_value": base_value,
					"upgraded_value": card.effect_value(base_value)
				})
			return {
				"ok": true,
				"instance_id": card.instance_id,
				"card_id": card.definition.id,
				"previous_upgrade_level": previous_level,
				"upgrade_level": card.upgrade_level,
				"effects": effects_after_upgrade
			}
	return {"ok": false, "reason": "CARD_INSTANCE_NOT_OWNED"}

## 조합 재료를 검증한 뒤 선택적으로 소모하고 결과 인스턴스를 추가합니다.
func combine_instances(
	material_instance_ids: Array[int],
	result_definition: CardDefinition,
	consume_materials: bool = true,
	result_upgrade_level: int = 0
) -> Dictionary:
	if material_instance_ids.is_empty():
		return {"ok": false, "reason": "NO_COMBINATION_MATERIALS"}
	if result_definition == null or not result_definition.is_playable_action():
		return {"ok": false, "reason": "INVALID_COMBINATION_RESULT"}
	if result_upgrade_level < 0:
		return {"ok": false, "reason": "INVALID_RESULT_UPGRADE_LEVEL"}
	var zones_valid := _validate_card_zone_integrity()
	if not zones_valid.ok:
		return zones_valid
	var selected_by_id: Dictionary = {}
	var selected_cards: Array[CardInstance] = []
	for instance_id in material_instance_ids:
		if selected_by_id.has(instance_id):
			return {"ok": false, "reason": "DUPLICATE_COMBINATION_MATERIAL"}
		var card := get_owned_instance(instance_id)
		if card == null or card.definition == null:
			return {"ok": false, "reason": "MATERIAL_CARD_NOT_OWNED"}
		if not card.definition.is_playable_action():
			return {"ok": false, "reason": "INVALID_COMBINATION_MATERIAL"}
		selected_by_id[instance_id] = true
		selected_cards.append(card)
	var result_instance := CardInstance.new(result_definition)
	result_instance.upgrade_level = result_upgrade_level
	var consumed_ids: Array[int] = []
	if consume_materials:
		for card in selected_cards:
			consumed_ids.append(card.instance_id)
			owned_cards.erase(card)
			draw_pile.erase(card)
			hand.erase(card)
			discard_pile.erase(card)
	owned_cards.append(result_instance)
	discard_pile.append(result_instance)
	return {
		"ok": true,
		"consumed_instance_ids": consumed_ids,
		"result_card_id": result_definition.id,
		"result_instance_id": result_instance.instance_id,
		"result_upgrade_level": result_instance.upgrade_level,
		"owned_card_count": owned_cards.size()
	}

## UI가 카드 인스턴스 ID로 손패의 실제 카드를 찾을 때 사용합니다.
func get_card_in_hand(instance_id: int) -> CardInstance:
	for card in hand:
		if card.instance_id == instance_id:
			return card
	return null

## 규칙 계층이 소유 인스턴스를 조회할 때 사용합니다.
func get_owned_instance(instance_id: int) -> CardInstance:
	for card in owned_cards:
		if card != null and card.instance_id == instance_id:
			return card
	return null

## 시작 묶음 선택 직후 소유 카드로 첫 드로우 더미를 구성합니다.
func _initialize_draw_pile() -> void:
	draw_pile.assign(owned_cards)
	draw_pile.shuffle()
	discard_pile.clear()
	hand.clear()

## 드로우 더미가 빌 때 버림 더미의 카드를 섞어 보충합니다.
func reshuffle_discard_into_draw() -> void:
	if discard_pile.is_empty():
		return
	draw_pile.assign(discard_pile)
	discard_pile.clear()
	draw_pile.shuffle()

## 카드 영역에서 인스턴스 ID의 위치를 찾습니다.
func _find_instance_index(cards: Array[CardInstance], instance_id: int) -> int:
	for i in range(cards.size()):
		if cards[i].instance_id == instance_id:
			return i
	return -1

## 세 활성 영역이 보유 목록과 일치하는지 검사해 조합 중 카드 유실을 방지합니다.
func _validate_card_zone_integrity() -> Dictionary:
	var owned_by_id: Dictionary = {}
	for card in owned_cards:
		if card == null or card.definition == null or owned_by_id.has(card.instance_id):
			return {"ok": false, "reason": "INVALID_OWNED_CARD_LIST"}
		owned_by_id[card.instance_id] = card
	var seen: Dictionary = {}
	for zone in [draw_pile, hand, discard_pile]:
		for card in zone:
			if card == null or seen.has(card.instance_id):
				return {"ok": false, "reason": "DUPLICATE_OR_INVALID_CARD_ZONE"}
			if not owned_by_id.has(card.instance_id) or owned_by_id[card.instance_id] != card:
				return {"ok": false, "reason": "FOREIGN_CARD_INSTANCE_IN_ZONE"}
			seen[card.instance_id] = true
	if seen.size() != owned_by_id.size():
		return {"ok": false, "reason": "OWNED_CARD_ZONE_MISMATCH"}
	return {"ok": true}


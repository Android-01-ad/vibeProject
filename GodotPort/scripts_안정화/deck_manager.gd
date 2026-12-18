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
var selected_start_bundle: StringName = &""

## 새 런을 위해 카드와 시작 묶음 기록을 전부 비웁니다.
func clear_run() -> void:
	owned_cards.clear()
	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	equipment.clear()
	tools.clear()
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

## 소유 카드 중 ID가 일치하는 한 장만 강화합니다.
func upgrade_instance(instance_id: int) -> Dictionary:
	for card in owned_cards:
		if card.instance_id == instance_id:
			card.upgrade()
			return {"ok": true, "upgrade_level": card.upgrade_level}
	return {"ok": false, "reason": "CARD_INSTANCE_NOT_OWNED"}

## UI가 카드 인스턴스 ID로 손패의 실제 카드를 찾을 때 사용합니다.
func get_card_in_hand(instance_id: int) -> CardInstance:
	for card in hand:
		if card.instance_id == instance_id:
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

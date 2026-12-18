## 전투 승리 보상 후보와 단일 선택 절차를 관리합니다.
## 후보를 UI에 보여준 뒤 선택된 행동 카드만 덱에 새 인스턴스로 추가합니다.
extends RefCounted
class_name CardRewardSystem

## 보상 선택 화면을 열 때 UI에 표시용 카드 사전을 전달합니다.
signal reward_offered(reward_id: int, cards: Array[Dictionary])
## 보상 카드가 덱에 추가되고 보상 세션이 닫힌 뒤 발생합니다.
signal reward_claimed(reward_id: int, card_id: StringName, instance_id: int)

const DEFAULT_CANDIDATE_COUNT: int = 3

var _next_reward_id: int = 1
var active_reward_id: int = 0
var candidate_cards: Array[CardDefinition] = []
var is_open: bool = false
var is_transitioning: bool = false
var _is_claiming: bool = false

## 카탈로그에서 LOWER 행동 카드만 추려 중복 없는 후보를 최대 세 장 만듭니다.
func offer_reward(catalog: Array[CardDefinition], candidate_count: int = DEFAULT_CANDIDATE_COUNT) -> Dictionary:
	if is_open or _is_claiming:
		return {"ok": false, "reason": "REWARD_ALREADY_ACTIVE"}
	if candidate_count <= 0:
		return {"ok": false, "reason": "INVALID_CANDIDATE_COUNT"}
	var pool: Array[CardDefinition] = []
	var seen_ids: Dictionary = {}
	for definition in catalog:
		if definition != null and definition.is_playable_action() and not seen_ids.has(definition.id):
			pool.append(definition)
			seen_ids[definition.id] = true
	if pool.is_empty():
		return {"ok": true, "available": false, "reason": "NO_REWARD_AVAILABLE", "cards": []}
	pool.shuffle()
	candidate_cards.clear()
	for index in range(mini(maxi(1, candidate_count), pool.size())):
		candidate_cards.append(pool[index])
	active_reward_id = _next_reward_id
	_next_reward_id += 1
	var offered_reward_id := active_reward_id
	is_open = true
	var display_cards := get_candidate_cards()
	is_transitioning = true
	reward_offered.emit(offered_reward_id, display_cards)
	is_transitioning = false
	return {"ok": true, "available": true, "reward_id": offered_reward_id, "cards": display_cards}

## 활성 후보 중 하나를 검증하고 덱 추가에 성공한 경우에만 보상을 완료합니다.
func choose_reward(reward_id: int, card_id: StringName, deck: DeckManager) -> Dictionary:
	if _is_claiming:
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if not is_open:
		return {"ok": false, "reason": "NO_ACTIVE_REWARD"}
	if reward_id != active_reward_id:
		return {"ok": false, "reason": "INVALID_REWARD_ID"}
	if deck == null:
		return {"ok": false, "reason": "MISSING_DECK"}
	var selected: CardDefinition
	for definition in candidate_cards:
		if definition.id == card_id:
			selected = definition
			break
	if selected == null:
		return {"ok": false, "reason": "CARD_NOT_IN_REWARD"}
	if not selected.is_playable_action():
		return {"ok": false, "reason": "INVALID_REWARD_CARD"}
	_is_claiming = true
	is_transitioning = true
	var add_result := deck.add_card(selected)
	if not add_result.ok:
		_is_claiming = false
		is_transitioning = false
		return add_result
	var claimed_reward_id := active_reward_id
	var instance_id: int = add_result.instance_id
	_close_reward()
	reward_claimed.emit(claimed_reward_id, selected.id, instance_id)
	_is_claiming = false
	is_transitioning = false
	return {
		"ok": true,
		"reward_id": claimed_reward_id,
		"card_id": selected.id,
		"card_instance_id": instance_id,
		"owned_card_count": deck.owned_cards.size()
	}

## UI 표시용 사전을 새로 만들어 반환합니다. 카드 정의 원본은 노출하지 않습니다.
func get_candidate_cards() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for definition in candidate_cards:
		var effects: Array[Dictionary] = []
		effects.assign(definition.effects.duplicate(true))
		result.append({
			"card_id": definition.id,
			"name": definition.card_name,
			"description": definition.description,
			"type": definition.card_type,
			"cost": definition.cost,
			"target": definition.target_type,
			"effects": effects
		})
	return result

## 새 런에서 진행 중 보상만 초기화하고 세션 ID 증가값은 유지합니다.
func reset() -> void:
	if _is_claiming or is_transitioning:
		return
	_close_reward()

## 선택 완료 후 후보를 비우고 세션을 닫습니다.
func _close_reward() -> void:
	is_open = false
	active_reward_id = 0
	candidate_cards.clear()

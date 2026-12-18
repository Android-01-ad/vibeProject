## 승리 보상 선택지를 만들고 한 번의 선택만 덱에 반영합니다.
extends RefCounted
class_name CardRewardSystem

signal reward_offered(reward_id: int, options: Array[Dictionary])
signal reward_unavailable(reason: StringName)
signal reward_claimed(reward_id: int, option_id: StringName, result: Dictionary)

const DEFAULT_OPTION_COUNT: int = 3

var _next_reward_id: int = 1
var active_reward_id: int = 0
var active_options: Array[Dictionary] = []
var is_open: bool = false
var is_processing: bool = false

## 행동 카드 후보와 강화 후보를 섞어 최대 세 개의 실제 적용 가능한 보상을 제공합니다.
func offer_reward(
	catalog: Array[CardDefinition],
	owned_cards: Array[CardInstance],
	max_upgrade_level: int,
	option_count: int = DEFAULT_OPTION_COUNT
) -> Dictionary:
	if is_open or is_processing:
		return {"ok": false, "reason": "REWARD_ALREADY_ACTIVE"}
	if option_count <= 0:
		return {"ok": false, "reason": "INVALID_REWARD_OPTION_COUNT"}
	var card_options: Array[Dictionary] = _build_card_options(catalog)
	var upgrade_options: Array[Dictionary] = _build_upgrade_options(owned_cards, max_upgrade_level)
	card_options.shuffle()
	upgrade_options.shuffle()
	active_options.clear()
	var target_count := mini(option_count, card_options.size() + upgrade_options.size())
	# 임시 제안: 행동 카드가 있으면 최소 한 장, 강화 가능한 카드가 있으면 자리가 있는 경우 강화도 한 개 제시합니다.
	if not card_options.is_empty() and not upgrade_options.is_empty() and target_count >= 2:
		active_options.append(upgrade_options.pop_back())
	while active_options.size() < target_count and not card_options.is_empty():
		active_options.append(card_options.pop_back())
	while active_options.size() < target_count and not upgrade_options.is_empty():
		active_options.append(upgrade_options.pop_back())
	if active_options.is_empty():
		reward_unavailable.emit(&"NO_REWARD_AVAILABLE")
		return {"ok": true, "available": false, "reason": "NO_REWARD_AVAILABLE", "options": []}
	active_reward_id = _next_reward_id
	_next_reward_id += 1
	is_open = true
	var offered_id := active_reward_id
	var options := get_active_options()
	is_processing = true
	reward_offered.emit(offered_id, options)
	is_processing = false
	return {"ok": true, "available": true, "reward_id": offered_id, "options": options}

## 현재 제안된 카드 또는 강화 보상 하나만 적용합니다.
func choose_reward(reward_id: int, option_id: StringName, deck: DeckManager, max_upgrade_level: int) -> Dictionary:
	if is_processing:
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if not is_open:
		return {"ok": false, "reason": "NO_ACTIVE_REWARD"}
	if reward_id != active_reward_id:
		return {"ok": false, "reason": "INVALID_REWARD_ID"}
	if deck == null:
		return {"ok": false, "reason": "MISSING_DECK"}
	var selected: Dictionary = {}
	for option in active_options:
		if option.option_id == option_id:
			selected = option
			break
	if selected.is_empty():
		return {"ok": false, "reason": "REWARD_OPTION_NOT_FOUND"}
	is_processing = true
	var result: Dictionary
	if selected.type == &"card":
		var definition: CardDefinition = selected.definition
		result = deck.add_card(definition)
		if result.ok:
			result["reward_type"] = &"card"
			result["card_id"] = definition.id
	else:
		result = deck.upgrade_instance(int(selected.instance_id), max_upgrade_level)
		if result.ok:
			result["reward_type"] = &"upgrade"
			var upgraded_card := deck.get_owned_instance(int(selected.instance_id))
			if upgraded_card != null:
				result["card_id"] = upgraded_card.definition.id
	if not result.get("ok", false):
		is_processing = false
		return result
	var claimed_id := active_reward_id
	var published_result := result.duplicate(true)
	_close_reward()
	reward_claimed.emit(claimed_id, option_id, published_result)
	is_processing = false
	return published_result

## UI 표시용 후보 사전을 깊은 복사로 반환합니다.
func get_active_options() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for option in active_options:
		var view := option.duplicate(true)
		view.erase("definition")
		result.append(view)
	return result

func _build_card_options(catalog: Array[CardDefinition]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen: Dictionary = {}
	for definition in catalog:
		if definition == null or not definition.is_playable_action() or seen.has(definition.id):
			continue
		seen[definition.id] = true
		var effects: Array[Dictionary] = []
		effects.assign(definition.effects.duplicate(true))
		result.append({
			"option_id": StringName("card/" + str(definition.id)),
			"type": &"card",
			"card_id": definition.id,
			"name": definition.card_name,
			"description": definition.description,
			"card_type": definition.card_type,
			"cost": definition.cost,
			"effects": effects,
			"definition": definition
		})
	return result

func _build_upgrade_options(owned_cards: Array[CardInstance], max_upgrade_level: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for card in owned_cards:
		if card == null or card.definition == null or not card.definition.is_playable_action():
			continue
		if card.upgrade_level >= maxi(0, max_upgrade_level):
			continue
		result.append({
			"option_id": StringName("upgrade/" + str(card.instance_id)),
			"type": &"upgrade",
			"instance_id": card.instance_id,
			"card_id": card.definition.id,
			"name": card.definition.card_name,
			"description": card.definition.description,
			"current_upgrade_level": card.upgrade_level,
			"next_upgrade_level": card.upgrade_level + 1
		})
	return result

func _close_reward() -> void:
	is_open = false
	active_reward_id = 0
	active_options.clear()

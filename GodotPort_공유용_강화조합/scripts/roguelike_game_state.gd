## UI와 게임 규칙 계층 사이의 공개 진입점입니다.
## 카드/전투/탐험 로직을 조합하고 상태 변경을 signal과 Dictionary 결과로 알립니다.
extends Node
class_name RoguelikeGameState

## UI가 런, 카드 사용, 턴, 전투·탐험 결과와 상태 변경 이벤트를 구독합니다.
signal run_started(class_id: StringName)
signal card_play_rejected(reason: StringName)
signal battle_finished(result: StringName)
signal progression_card_added(card: CardDefinition)
signal exploration_started(target_ids: Array[StringName])
signal encounter_resolved(kind: StringName, outcome: StringName)
signal encounter_targets_changed(kind: StringName, target_ids: Array[StringName])
signal card_played(card_instance_id: int, card_id: StringName, target_id: StringName)
signal card_effects_applied(card_instance_id: int, card_id: StringName, card_type: int, target_id: StringName, effects: Array[Dictionary])
signal turn_started(side: StringName, turn_number: int)
signal turn_ended(side: StringName, turn_number: int)
signal player_hp_changed(hp: int, max_hp: int)
signal player_defense_changed(defense: int)
signal combat_target_hp_changed(target_id: StringName, hp: int, max_hp: int)
signal combat_target_defense_changed(target_id: StringName, defense: int)
signal enemy_action_started(enemy_id: StringName, action: StringName)
signal enemy_action_finished(enemy_id: StringName, action: StringName, result: Dictionary)
signal energy_changed(current: int, maximum: int)
signal card_drawn(card_instance_id: int, card_id: StringName)
signal card_discarded(card_instance_id: int, card_id: StringName)
signal card_upgraded(instance_id: int, card_id: StringName, previous_level: int, current_level: int)
signal cards_combined(recipe_id: StringName, consumed_instance_ids: Array[int], result_card_id: StringName, result_instance_id: int)
signal equipment_item_added(card_id: StringName, slot: StringName)
signal equipment_changed(slot: StringName, previous_card_id: StringName, current_card_id: StringName)
signal cards_converted(slot: StringName, conversions: Array[Dictionary])
signal card_reward_offered(reward_id: int, options: Array[Dictionary])
signal card_reward_unavailable(reason: StringName)
signal card_reward_claimed(reward_id: int, option_id: StringName, result: Dictionary)

## 현재 런의 규칙 객체와 CSV 카드 정의입니다. UI는 공개 API로 사용합니다.
var player: PlayerCharacter
var enemy: EnemyController
var deck: DeckManager
var turns: TurnManager
var card_play: CardPlaySystem
var card_rewards: CardRewardSystem
var card_catalog: Array[CardDefinition] = []
var card_recipes: Dictionary = {}
var equipment_conversion_mappings: Array[Dictionary] = []
var equipment_conversion_catalog_loaded: bool = false
@export_range(0, 99) var max_card_upgrade_level: int = 3
## 카드 ID 검색을 매번 전체 목록에서 반복하지 않도록 로딩 시 인덱싱합니다.
var card_catalog_by_id: Dictionary = {}
var current_depth: int = 1
var exploration_turn_number: int = 0
var last_encounter_kind: StringName = &""
var last_encounter_outcome: StringName = &""
var _is_setting_up_encounter: bool = false
var _is_progression_transaction: bool = false

## CSV를 로드하고 기본 직업의 새 런을 준비합니다.
func _ready() -> void:
	var loaded := CardCatalog.load_csv()
	if loaded.ok:
		card_catalog.assign(loaded.cards)
		_rebuild_card_index()
	else:
		push_error("카드 데이터 로드 실패: %s" % loaded.reason)
	var recipes_loaded := CardRecipeCatalog.load_csv()
	if recipes_loaded.ok:
		card_recipes = recipes_loaded.recipes
	else:
		push_warning("카드 조합식 로드 실패: %s" % recipes_loaded.reason)
	var conversions_loaded := EquipmentConversionCatalog.load_csv()
	if conversions_loaded.ok:
		equipment_conversion_mappings.assign(conversions_loaded.mappings)
		equipment_conversion_catalog_loaded = true
	else:
		push_warning("장비 변환표 로드 실패: %s" % conversions_loaded.reason)
	card_rewards = CardRewardSystem.new()
	card_rewards.reward_offered.connect(_on_card_reward_offered)
	card_rewards.reward_unavailable.connect(func(reason): card_reward_unavailable.emit(reason))
	card_rewards.reward_claimed.connect(_on_card_reward_claimed)
	start_new_run(&"warrior")

## 새 런의 캐릭터/덱/턴/카드 사용 객체를 초기화합니다. 행동 덱은 비어 있습니다.
func start_new_run(class_id: StringName) -> void:
	if _card_transaction_in_progress():
		push_warning("새 런 시작은 카드/만남 처리 중에는 요청할 수 없습니다.")
		return
	player = PlayerCharacter.new()
	player.set_class(class_id)
	player.hp_changed.connect(func(_id, hp_value, max_value): player_hp_changed.emit(hp_value, max_value))
	player.defense_changed.connect(func(_id, defense_value): player_defense_changed.emit(defense_value))
	player.energy_changed.connect(func(current, maximum): energy_changed.emit(current, maximum))
	enemy = null
	deck = DeckManager.new()
	deck.clear_run() # 새 런의 행동 카드 영역을 비웁니다.
	deck.card_drawn.connect(_on_card_drawn)
	deck.card_discarded.connect(_on_card_discarded)
	turns = TurnManager.new()
	turns.battle_ended.connect(_on_battle_ended)
	turns.turn_started.connect(func(side, number): turn_started.emit(side, number))
	turns.turn_ended.connect(func(side, number): turn_ended.emit(side, number))
	card_play = CardPlaySystem.new(deck, turns)
	card_play.encounter_resolved.connect(_on_encounter_resolved)
	card_play.encounter_targets_changed.connect(func(kind, ids): encounter_targets_changed.emit(kind, ids))
	card_play.card_played.connect(_on_card_played)
	card_play.card_effects_applied.connect(_on_card_effects_applied)
	current_depth = 1
	exploration_turn_number = 0
	last_encounter_kind = &""
	last_encounter_outcome = &""
	run_started.emit(class_id)

## CSV ID 목록을 정의 객체로 찾아 시작 묶음에 전달합니다.
func choose_starting_bundle(bundle_id: StringName, card_ids: Array[StringName]) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	var definitions: Array[CardDefinition] = []
	for card_id in card_ids:
		var definition := _find_card(card_id)
		if definition == null:
			return {"ok": false, "reason": "CARD_NOT_FOUND"}
		definitions.append(definition)
	return deck.select_starting_bundle(bundle_id, definitions)

## 일반 적 한 명을 현재 전투 대상으로 등록하고 전투를 시작합니다.
func start_battle(enemy_unit: EnemyController) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if enemy_unit == null:
		return {"ok": false, "reason": "INVALID_ENEMY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_ALREADY_ACTIVE"}
	if not turns.battle_finished:
		return {"ok": false, "reason": "BATTLE_ACTIVE"}
	if player == null or not player.is_alive:
		return {"ok": false, "reason": "PLAYER_DEFEATED"}
	if deck.selected_start_bundle.is_empty():
		return {"ok": false, "reason": "START_BUNDLE_REQUIRED"}
	_is_setting_up_encounter = true
	var previous_enemy := enemy
	var previous_result_kind := last_encounter_kind
	var previous_result_outcome := last_encounter_outcome
	enemy = enemy_unit
	last_encounter_kind = &""
	last_encounter_outcome = &""
	var encounter_result := card_play.begin_encounter(&"battle", [enemy_unit], false)
	if not encounter_result.ok:
		_is_setting_up_encounter = false
		enemy = previous_enemy
		last_encounter_kind = previous_result_kind
		last_encounter_outcome = previous_result_outcome
		return encounter_result
	var battle_result := turns.start_battle(player, enemy_unit, deck, false)
	if not battle_result.ok:
		_is_setting_up_encounter = false
		card_play.clear_encounter(false)
		enemy = previous_enemy
		last_encounter_kind = previous_result_kind
		last_encounter_outcome = previous_result_outcome
		return battle_result
	_connect_combat_target(enemy_unit)
	if not enemy_unit.action_started.is_connected(_on_enemy_action_started):
		enemy_unit.action_started.connect(_on_enemy_action_started)
	if not enemy_unit.action_finished.is_connected(_on_enemy_action_finished):
		enemy_unit.action_finished.connect(_on_enemy_action_finished)
	exploration_turn_number = 0
	card_play.notify_encounter_targets_changed()
	turns.notify_player_turn_started()
	_is_setting_up_encounter = false
	return battle_result

## 탐험 대상 목록을 등록하고 적 없이 플레이어 턴/초기 손패를 준비합니다.
func start_exploration(targets: Array[CombatTarget]) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_ALREADY_ACTIVE"}
	if not turns.battle_finished:
		return {"ok": false, "reason": "BATTLE_ACTIVE"}
	if player == null or not player.is_alive:
		return {"ok": false, "reason": "PLAYER_DEFEATED"}
	if deck.selected_start_bundle.is_empty():
		return {"ok": false, "reason": "START_BUNDLE_REQUIRED"}
	_is_setting_up_encounter = true
	var encounter_result := card_play.begin_encounter(&"exploration", targets, false)
	if not encounter_result.ok:
		_is_setting_up_encounter = false
		return encounter_result
	var deck_result := deck.prepare_for_encounter(turns.opening_draw, false)
	if not deck_result.ok:
		_is_setting_up_encounter = false
		card_play.clear_encounter(false)
		return deck_result
	enemy = null
	last_encounter_kind = &""
	last_encounter_outcome = &""
	exploration_turn_number = 1
	player.begin_turn()
	for target in targets:
		_connect_combat_target(target)
	var drawn_cards: Array[CardInstance] = deck_result.get("drawn_cards", [])
	deck.notify_cards_drawn(drawn_cards)
	card_play.notify_encounter_targets_changed()
	var ids: Array[StringName] = []
	for target in targets:
		ids.append(target.target_id)
	exploration_started.emit(ids)
	_is_setting_up_encounter = false
	return {"ok": true, "target_count": targets.size()}

## 탐험 턴을 넘기거나 현재 탐험을 끝냅니다.
func end_exploration_turn() -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	var advances_turn := card_play.active_encounter_kind == &"exploration"
	if advances_turn:
		exploration_turn_number += 1
	var result := card_play.end_exploration_turn(player, turns.turn_draw)
	if not result.ok and advances_turn:
		exploration_turn_number -= 1
	return result

func end_exploration(outcome: StringName = &"completed") -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	return card_play.end_exploration(outcome)

## 현재 만남 대상 목록의 복사본을 UI에 제공합니다.
func get_current_encounter_targets() -> Array[CombatTarget]:
	return card_play.get_active_targets()

## CardPlaySystem에 카드 사용을 요청하고 실패 이유를 UI 신호로 전달합니다.
func play_card(instance_id: int, target: CombatTarget = null) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	var result := card_play.play_card(instance_id, player, target)
	if not result.ok:
		card_play_rejected.emit(StringName(result.reason))
	return result

## 전투 턴 종료 API입니다.
func end_player_turn() -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	return turns.end_player_turn()

## CSV 정의를 신규 소유 행동 카드로 추가합니다. 진행 보상 UI 등에서 호출할 수 있습니다.
func add_progression_card(card_id: StringName) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	var card := _find_card(card_id)
	if card == null:
		return {"ok": false, "reason": "CARD_NOT_FOUND"}
	var result := deck.add_card(card)
	if result.ok:
		progression_card_added.emit(card)
	return result

## 소유 장비/도구 영역에 상위 카드를 추가합니다.
func add_equipment_item(card_id: StringName) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if deck == null or card_play == null:
		return {"ok": false, "reason": "GAME_NOT_READY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "PROGRESSION_NOT_ALLOWED_DURING_ENCOUNTER"}
	var definition := _find_card(card_id)
	if definition == null or definition.tier != CardDefinition.Tier.UPPER:
		return {"ok": false, "reason": "INVALID_EQUIPMENT_CARD"}
	if not [&"weapon", &"equipment", &"tool"].has(definition.equipment_slot):
		return {"ok": false, "reason": "INVALID_EQUIPMENT_SLOT"}
	_is_progression_transaction = true
	var result := deck.add_tool(definition) if definition.equipment_slot == &"tool" else deck.add_equipment(definition)
	if result.ok:
		equipment_item_added.emit(definition.id, definition.equipment_slot)
	_is_progression_transaction = false
	return result

## 장비를 교체하고 연결된 행동 카드 정의만 바꿉니다. 인스턴스와 강화는 유지됩니다.
func equip_item(slot: StringName, card_id: StringName) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if deck == null or card_play == null:
		return {"ok": false, "reason": "GAME_NOT_READY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "PROGRESSION_NOT_ALLOWED_DURING_ENCOUNTER"}
	if not equipment_conversion_catalog_loaded:
		return {"ok": false, "reason": "CONVERSION_CATALOG_NOT_READY"}
	var definition := _find_card(card_id)
	if definition == null:
		return {"ok": false, "reason": "EQUIPMENT_NOT_FOUND"}
	if definition.tier != CardDefinition.Tier.UPPER or definition.equipment_slot != slot:
		return {"ok": false, "reason": "EQUIPMENT_SLOT_MISMATCH"}
	var previous: CardDefinition = deck.equipped_items.get(slot)
	if previous == definition:
		return {"ok": false, "reason": "EQUIPMENT_ALREADY_EQUIPPED"}
	var plan := _build_equipment_conversion_plan(slot, previous, definition)
	if not plan.ok:
		return plan
	_is_progression_transaction = true
	var equip_result := deck.equip_item(slot, definition)
	if not equip_result.ok:
		_is_progression_transaction = false
		return equip_result
	var conversions := _apply_equipment_conversion_plan(plan.changes)
	equipment_changed.emit(slot, previous.id if previous != null else &"", definition.id)
	if not conversions.is_empty():
		cards_converted.emit(slot, conversions.duplicate(true))
	_is_progression_transaction = false
	return {
		"ok": true,
		"slot": slot,
		"previous_card_id": previous.id if previous != null else &"",
		"current_card_id": definition.id,
		"conversions": conversions,
		"converted_count": conversions.size()
	}

## 장비를 해제하고 기존 장비 변환 카드를 원래 정의로 되돌립니다.
func unequip_item(slot: StringName) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if deck == null or card_play == null:
		return {"ok": false, "reason": "GAME_NOT_READY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "PROGRESSION_NOT_ALLOWED_DURING_ENCOUNTER"}
	if not equipment_conversion_catalog_loaded:
		return {"ok": false, "reason": "CONVERSION_CATALOG_NOT_READY"}
	var previous: CardDefinition = deck.equipped_items.get(slot)
	if previous == null:
		return {"ok": false, "reason": "SLOT_ALREADY_EMPTY"}
	var plan := _build_equipment_conversion_plan(slot, previous, null)
	if not plan.ok:
		return plan
	_is_progression_transaction = true
	var unequip_result := deck.unequip_item(slot)
	if not unequip_result.ok:
		_is_progression_transaction = false
		return unequip_result
	var conversions := _apply_equipment_conversion_plan(plan.changes)
	equipment_changed.emit(slot, previous.id, &"")
	if not conversions.is_empty():
		cards_converted.emit(slot, conversions.duplicate(true))
	_is_progression_transaction = false
	return {"ok": true, "slot": slot, "previous_card_id": previous.id, "current_card_id": &"", "conversions": conversions}

## 승리 후 열린 보상에서 카드 또는 강화 중 하나를 선택합니다.
func choose_card_reward(reward_id: int, option_id: StringName) -> Dictionary:
	if card_rewards == null:
		return {"ok": false, "reason": "REWARD_SYSTEM_NOT_READY"}
	return card_rewards.choose_reward(reward_id, option_id, deck, max_card_upgrade_level)

## 현재 만남이 없는 안전한 시점에 지정한 소유 카드 한 장을 강화합니다.
func upgrade_card(instance_id: int) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if deck == null or card_play == null:
		return {"ok": false, "reason": "GAME_NOT_READY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "PROGRESSION_NOT_ALLOWED_DURING_ENCOUNTER"}
	_is_progression_transaction = true
	var result := deck.upgrade_instance(instance_id, max_card_upgrade_level)
	if result.ok:
		card_upgraded.emit(
			result.instance_id,
			result.card_id,
			result.previous_upgrade_level,
			result.upgrade_level
		)
	_is_progression_transaction = false
	return result

## 지정한 조합식과 재료 인스턴스를 검증해 결과 카드를 얻습니다.
func combine_cards(recipe_id: StringName, material_instance_ids: Array[int]) -> Dictionary:
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if deck == null or card_play == null:
		return {"ok": false, "reason": "GAME_NOT_READY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "PROGRESSION_NOT_ALLOWED_DURING_ENCOUNTER"}
	var recipe: Dictionary = card_recipes.get(recipe_id, {})
	if recipe.is_empty():
		return {"ok": false, "reason": "RECIPE_NOT_FOUND"}
	var material_cards: Array[CardInstance] = []
	for instance_id in material_instance_ids:
		var material := deck.get_owned_instance(instance_id)
		if material == null or material.definition == null:
			return {"ok": false, "reason": "MATERIAL_CARD_NOT_OWNED"}
		material_cards.append(material)
	if not _recipe_matches_materials(recipe.material_card_ids, material_cards):
		return {"ok": false, "reason": "RECIPE_MATERIALS_MISMATCH"}
	var result_definition := _find_card(recipe.result_card_id)
	if result_definition == null or not result_definition.is_playable_action():
		return {"ok": false, "reason": "INVALID_RECIPE_RESULT"}
	if int(recipe.result_upgrade_level) > max_card_upgrade_level:
		return {"ok": false, "reason": "RECIPE_RESULT_UPGRADE_EXCEEDS_MAX"}
	_is_progression_transaction = true
	var result := deck.combine_instances(
		material_instance_ids,
		result_definition,
		bool(recipe.consume_materials),
		int(recipe.result_upgrade_level)
	)
	if result.ok:
		var consumed_ids: Array[int] = result.consumed_instance_ids
		cards_combined.emit(recipe_id, consumed_ids, result.result_card_id, result.result_instance_id)
		progression_card_added.emit(result_definition)
	_is_progression_transaction = false
	return result

## UI에서 강화/조합 재료로 선택할 수 있도록 보유 카드의 표시용 사전을 반환합니다.
func get_owned_cards() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if deck == null:
		return result
	for card in deck.owned_cards:
		if card == null or card.definition == null:
			continue
		result.append(_card_instance_to_view(card))
	return result

## 등록된 조합식과 현재 보유 카드 기준 제작 가능 여부를 UI용으로 반환합니다.
func get_available_card_recipes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var recipe_ids: Array = card_recipes.keys()
	recipe_ids.sort()
	for recipe_id in recipe_ids:
		var recipe: Dictionary = card_recipes[recipe_id]
		var owned_counts: Dictionary = {}
		if deck != null:
			for card in deck.owned_cards:
				if card != null and card.definition != null:
					owned_counts[card.definition.id] = int(owned_counts.get(card.definition.id, 0)) + 1
		var available := true
		for material_id in recipe.material_card_ids:
			var needed_count := recipe.material_card_ids.count(material_id)
			if int(owned_counts.get(material_id, 0)) < needed_count:
				available = false
				break
		result.append({
			"recipe_id": recipe.recipe_id,
			"material_card_ids": recipe.material_card_ids.duplicate(),
			"result_card_id": recipe.result_card_id,
			"consume_materials": recipe.consume_materials,
			"result_upgrade_level": recipe.result_upgrade_level,
			"available": available
		})
	return result

## 장착 슬롯과 보유 장비/도구를 UI용 사전으로 반환합니다.
func get_equipment_state() -> Dictionary:
	var slots: Dictionary = {}
	var equipment_items: Array[CardDefinition] = []
	var tool_items: Array[CardDefinition] = []
	if deck != null:
		equipment_items.assign(deck.equipment)
		tool_items.assign(deck.tools)
		for slot in [&"weapon", &"equipment", &"tool"]:
			var definition: CardDefinition = deck.equipped_items.get(slot)
			slots[slot] = {
				"card_id": definition.id if definition != null else &"",
				"name": definition.card_name if definition != null else ""
			}
	return {
		"slots": slots,
		"equipment_inventory": _equipment_inventory_view(equipment_items),
		"tool_inventory": _equipment_inventory_view(tool_items)
	}

## UI 표시용 사전 데이터를 새로 만들어 반환합니다. 반환값 수정은 게임 원본에 반영되지 않습니다.
func get_current_state() -> Dictionary:
	var targets: Array[Dictionary] = []
	var encounter_kind: StringName = &""
	var current_turn := 0
	var player_turn := false
	if card_play != null:
		encounter_kind = card_play.active_encounter_kind
		if encounter_kind == &"exploration":
			current_turn = exploration_turn_number
			player_turn = true
		elif encounter_kind == &"battle" and turns != null:
			current_turn = turns.turn_number
			player_turn = turns.is_player_turn
		for target in card_play.active_targets:
			targets.append({
				"id": target.target_id,
				"type": target.target_type,
				"hp": target.hp,
				"max_hp": target.max_hp,
				"defense": target.defense,
				"is_alive": target.is_alive
			})
	var hand_cards: Array[Dictionary] = []
	if deck != null:
		for card in deck.hand:
			if card == null or card.definition == null:
				continue
		hand_cards.append(_card_instance_to_view(card))
	return {
		"class_id": player.selected_class if player != null else &"",
		"hp": player.hp if player != null else 0,
		"max_hp": player.max_hp if player != null else 0,
		"defense": player.defense if player != null else 0,
		"energy": player.energy if player != null else 0,
		"max_energy": player.max_energy if player != null else 0,
		"hand": hand_cards,
		"owned_cards": get_owned_cards(),
		"card_recipes": get_available_card_recipes(),
		"equipment_state": get_equipment_state(),
		"hand_count": deck.hand.size() if deck != null else 0,
		"draw_count": deck.draw_pile.size() if deck != null else 0,
		"discard_count": deck.discard_pile.size() if deck != null else 0,
		"targets": targets,
		"encounter_kind": encounter_kind,
		"turn_number": current_turn,
		"is_player_turn": player_turn,
		"last_encounter_kind": last_encounter_kind,
		"last_encounter_outcome": last_encounter_outcome,
		"last_encounter_result": {"kind": last_encounter_kind, "outcome": last_encounter_outcome},
		"battle_finished": turns.battle_finished if turns != null else true,
		"reward_open": card_rewards.is_open if card_rewards != null else false,
		"reward_id": card_rewards.active_reward_id if card_rewards != null else 0,
		"reward_options": card_rewards.get_active_options() if card_rewards != null else []
	}

func _card_transaction_in_progress() -> bool:
	return _is_setting_up_encounter or _is_progression_transaction or (turns != null and (turns.is_processing_turn or turns.is_processing_battle_result)) or (card_rewards != null and (card_rewards.is_open or card_rewards.is_processing)) or (card_play != null and (card_play.is_processing_card or card_play.is_processing_turn or card_play.is_processing_encounter))

func _card_transaction_rejection() -> Dictionary:
	if _is_setting_up_encounter:
		return {"ok": false, "reason": "ENCOUNTER_SETUP_IN_PROGRESS"}
	if _is_progression_transaction:
		return {"ok": false, "reason": "PROGRESSION_TRANSACTION_IN_PROGRESS"}
	if turns != null and (turns.is_processing_turn or turns.is_processing_battle_result):
		return {"ok": false, "reason": "TURN_TRANSITION_IN_PROGRESS"}
	if card_rewards != null and (card_rewards.is_open or card_rewards.is_processing):
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if card_play != null and card_play.is_processing_turn:
		return {"ok": false, "reason": "TURN_TRANSITION_IN_PROGRESS"}
	if card_play != null and card_play.is_processing_encounter:
		return {"ok": false, "reason": "ENCOUNTER_TRANSITION_IN_PROGRESS"}
	return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}

## 재료 카드 정의 ID의 수량이 조합식과 정확히 일치하는지 검사합니다.
func _recipe_matches_materials(required_ids: Array, material_cards: Array[CardInstance]) -> bool:
	if required_ids.size() != material_cards.size():
		return false
	var required_counts: Dictionary = {}
	var selected_counts: Dictionary = {}
	for card_id in required_ids:
		required_counts[card_id] = int(required_counts.get(card_id, 0)) + 1
	for card in material_cards:
		if card == null or card.definition == null or not card.definition.is_playable_action():
			return false
		var card_id: StringName = card.definition.id
		selected_counts[card_id] = int(selected_counts.get(card_id, 0)) + 1
	return required_counts == selected_counts

## 원본 CardInstance를 노출하지 않고 UI가 사용할 표시 데이터를 만듭니다.
func _card_instance_to_view(card: CardInstance) -> Dictionary:
	var effects: Array[Dictionary] = []
	for effect in card.definition.effects:
		var base_value := int(effect.get("value", 0))
		effects.append({
			"type": effect.get("type", ""),
			"base_value": base_value,
			"value": card.effect_value(base_value)
		})
	return {
		"instance_id": card.instance_id,
		"card_id": card.definition.id,
		"name": card.definition.card_name,
		"description": card.definition.description,
		"tier": card.definition.tier,
		"type": card.definition.card_type,
		"cost": card.definition.cost,
		"upgrade_level": card.upgrade_level,
		"effects": effects
	}

func _equipment_inventory_view(items: Array[CardDefinition]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for definition in items:
		if definition == null:
			continue
		result.append({"card_id": definition.id, "name": definition.card_name, "slot": definition.equipment_slot})
	return result

## 장착 전 관련 변환표와 전체 카드 변경 계획을 검증합니다.
func _build_equipment_conversion_plan(slot: StringName, previous: CardDefinition, next: CardDefinition) -> Dictionary:
	if not [&"weapon", &"equipment", &"tool"].has(slot):
		return {"ok": false, "reason": "INVALID_EQUIPMENT_SLOT"}
	var previous_result := _get_valid_equipment_mappings(slot, previous)
	if not previous_result.ok:
		return previous_result
	var next_result := _get_valid_equipment_mappings(slot, next)
	if not next_result.ok:
		return next_result
	var changes: Array[Dictionary] = []
	for card in deck.owned_cards:
		if card == null or card.definition == null:
			return {"ok": false, "reason": "INVALID_OWNED_CARD_LIST"}
		var next_definition: CardDefinition = card.definition
		var next_conversion_equipment_id: StringName = card.equipment_conversion_equipment_id
		var next_conversion_slot: StringName = card.equipment_conversion_slot
		var had_previous_conversion := false
		for mapping in previous_result.mappings:
			if card.equipment_conversion_equipment_id == mapping.equipment_card_id and card.equipment_conversion_slot == slot and next_definition.id == mapping.target_card_id:
				next_definition = _find_card(mapping.source_card_id)
				next_conversion_equipment_id = &""
				next_conversion_slot = &""
				had_previous_conversion = true
				break
		if previous != null and card.equipment_conversion_equipment_id == previous.id and card.equipment_conversion_slot == slot and not had_previous_conversion:
			return {"ok": false, "reason": "CONVERSION_MAPPING_NOT_FOUND"}
		for mapping in next_result.mappings:
			if next_definition.id == mapping.source_card_id:
				if not next_conversion_equipment_id.is_empty():
					return {"ok": false, "reason": "CARD_ALREADY_CONVERTED_BY_OTHER_EQUIPMENT"}
				next_definition = _find_card(mapping.target_card_id)
				next_conversion_equipment_id = mapping.equipment_card_id
				next_conversion_slot = slot
				break
		if next_definition == null:
			return {"ok": false, "reason": "CONVERSION_MAPPING_NOT_FOUND"}
		if next_definition != card.definition:
			changes.append({
				"card": card,
				"previous": card.definition,
				"current": next_definition,
				"conversion_equipment_id": next_conversion_equipment_id,
				"conversion_slot": next_conversion_slot
			})
	return {"ok": true, "changes": changes}

## 해당 장비의 모든 변환 대응 카드가 카탈로그에 있고 행동 카드인지 검사합니다.
func _get_valid_equipment_mappings(slot: StringName, equipment_definition: CardDefinition) -> Dictionary:
	var mappings: Array[Dictionary] = []
	if equipment_definition == null:
		return {"ok": true, "mappings": mappings}
	if equipment_definition.tier != CardDefinition.Tier.UPPER or equipment_definition.equipment_slot != slot:
		return {"ok": false, "reason": "EQUIPMENT_SLOT_MISMATCH"}
	for mapping in equipment_conversion_mappings:
		if mapping.equipment_card_id != equipment_definition.id or mapping.slot != slot:
			continue
		var source := _find_card(mapping.source_card_id)
		var target := _find_card(mapping.target_card_id)
		if source == null or target == null or not source.is_playable_action() or not target.is_playable_action():
			return {"ok": false, "reason": "CONVERSION_MAPPING_NOT_FOUND"}
		mappings.append(mapping)
	return {"ok": true, "mappings": mappings}

## 검증 완료된 계획은 CardInstance를 유지하고 정의 참조만 일괄 교체합니다.
func _apply_equipment_conversion_plan(changes: Array[Dictionary]) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for change in changes:
		var card: CardInstance = change.card
		var previous: CardDefinition = change.previous
		var current: CardDefinition = change.current
		card.definition = current
		card.equipment_conversion_equipment_id = change.conversion_equipment_id
		card.equipment_conversion_slot = change.conversion_slot
		results.append({
			"instance_id": card.instance_id,
			"previous_card_id": previous.id,
			"current_card_id": current.id,
			"upgrade_level": card.upgrade_level
		})
	return results

## 카드 풀에서 고유 ID에 해당하는 카드 정의를 찾습니다.
func _find_card(card_id: StringName) -> CardDefinition:
	return card_catalog_by_id.get(card_id)

## 카드 카탈로그가 로드되거나 교체된 뒤 ID 인덱스를 한 번 구성합니다.
func _rebuild_card_index() -> void:
	card_catalog_by_id.clear()
	for definition in card_catalog:
		if definition != null and not definition.id.is_empty():
			card_catalog_by_id[definition.id] = definition

## 턴 관리자 결과를 게임 상태의 공개 전투 결과 신호로 전달합니다.
func _on_battle_ended(result: StringName) -> void:
	card_play.clear_encounter()
	last_encounter_kind = &"battle"
	last_encounter_outcome = result
	battle_finished.emit(result)
	encounter_resolved.emit(&"battle", result)
	if result == &"victory" and card_rewards != null:
		var offer_result := card_rewards.offer_reward(card_catalog, deck.owned_cards, max_card_upgrade_level)
		if not offer_result.ok:
			push_warning("보상 후보 생성 실패: %s" % offer_result.reason)

## 보상 후보와 선택 결과 signal을 UI 공개 계층으로 전달합니다.
func _on_card_reward_offered(reward_id: int, options: Array[Dictionary]) -> void:
	card_reward_offered.emit(reward_id, options)

func _on_card_reward_claimed(reward_id: int, option_id: StringName, result: Dictionary) -> void:
	if result.get("reward_type", &"") == &"card":
		var definition := _find_card(result.get("card_id", &""))
		if definition != null:
			progression_card_added.emit(definition)
	elif result.get("reward_type", &"") == &"upgrade":
		card_upgraded.emit(
			int(result.get("instance_id", 0)),
			StringName(result.get("card_id", &"")),
			int(result.get("previous_upgrade_level", 0)),
			int(result.get("upgrade_level", 0))
		)
	card_reward_claimed.emit(reward_id, option_id, result.duplicate(true))

## CardPlaySystem의 탐험 결과를 외부 구독자에게 전달합니다.
func _on_encounter_resolved(kind: StringName, outcome: StringName) -> void:
	last_encounter_kind = kind
	last_encounter_outcome = outcome
	encounter_resolved.emit(kind, outcome)

func _on_card_played(card: CardInstance, target_id: StringName) -> void:
	# 내부 카드 객체 signal을 UI용 인스턴스/정의 ID signal로 전달합니다.
	if card != null and card.definition != null:
		card_played.emit(card.instance_id, card.definition.id, target_id)

## 성공한 카드의 분류와 효과 결과를 UI 연출 신호로 전달합니다.
func _on_card_effects_applied(card: CardInstance, target_id: StringName, effects: Array[Dictionary]) -> void:
	if card == null or card.definition == null:
		return
	card_effects_applied.emit(
		card.instance_id,
		card.definition.id,
		card.definition.card_type,
		target_id,
		effects.duplicate(true)
	)

## 현재 대상의 체력·방어 변경을 UI 공개 signal로 전달하도록 연결합니다.
func _connect_combat_target(target: CombatTarget) -> void:
	if target == null:
		return
	if not target.hp_changed.is_connected(_on_combat_target_hp_changed):
		target.hp_changed.connect(_on_combat_target_hp_changed)
	if not target.defense_changed.is_connected(_on_combat_target_defense_changed):
		target.defense_changed.connect(_on_combat_target_defense_changed)

func _on_combat_target_hp_changed(target_id: StringName, hp: int, max_hp: int) -> void:
	combat_target_hp_changed.emit(target_id, hp, max_hp)

func _on_combat_target_defense_changed(target_id: StringName, defense: int) -> void:
	combat_target_defense_changed.emit(target_id, defense)

func _on_enemy_action_started(enemy_id: StringName, action: StringName) -> void:
	enemy_action_started.emit(enemy_id, action)

func _on_enemy_action_finished(enemy_id: StringName, action: StringName, result: Dictionary) -> void:
	enemy_action_finished.emit(enemy_id, action, result.duplicate(true))

func _on_card_drawn(card: CardInstance) -> void:
	# 덱에서 뽑은 카드의 공개 식별자만 UI로 전달합니다.
	if card != null and card.definition != null:
		card_drawn.emit(card.instance_id, card.definition.id)

func _on_card_discarded(card: CardInstance) -> void:
	# 버림 더미로 이동한 카드의 공개 식별자만 UI로 전달합니다.
	if card != null and card.definition != null:
		card_discarded.emit(card.instance_id, card.definition.id)

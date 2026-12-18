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
signal turn_started(side: StringName, turn_number: int)
signal turn_ended(side: StringName, turn_number: int)
signal player_hp_changed(hp: int, max_hp: int)
signal player_defense_changed(defense: int)
signal energy_changed(current: int, maximum: int)
signal card_drawn(card_instance_id: int, card_id: StringName)
signal card_discarded(card_instance_id: int, card_id: StringName)
signal card_reward_offered(reward_id: int, cards: Array[Dictionary])
signal card_reward_claimed(reward_id: int, card_id: StringName, instance_id: int)

## 현재 런의 규칙 객체와 CSV 카드 정의입니다. UI는 공개 API로 사용합니다.
var player: PlayerCharacter
var enemy: EnemyController
var deck: DeckManager
var turns: TurnManager
var card_play: CardPlaySystem
var card_rewards: CardRewardSystem
var card_catalog: Array[CardDefinition] = []
## 카드 ID 검색을 매번 전체 목록에서 반복하지 않도록 로딩 시 인덱싱합니다.
var card_catalog_by_id: Dictionary = {}
var current_depth: int = 1
var exploration_turn_number: int = 0
var last_encounter_kind: StringName = &""
var last_encounter_outcome: StringName = &""
var _is_setting_up_encounter: bool = false
var _is_finalizing_battle: bool = false

## CSV를 로드하고 기본 직업의 새 런을 준비합니다.
func _ready() -> void:
	var loaded := CardCatalog.load_csv()
	if loaded.ok:
		card_catalog.assign(loaded.cards)
		_rebuild_card_index()
	else:
		push_error("카드 데이터 로드 실패: %s" % loaded.reason)
	start_new_run(&"warrior")

## 새 런의 캐릭터/덱/턴/카드 사용 객체를 초기화합니다. 행동 덱은 비어 있습니다.
func start_new_run(class_id: StringName) -> void:
	if _is_finalizing_battle or _reward_transition_in_progress():
		push_warning("새 런 시작은 전투 결과 또는 보상 처리 중에는 요청할 수 없습니다.")
		return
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
	if card_rewards == null:
		card_rewards = CardRewardSystem.new()
		card_rewards.reward_offered.connect(func(reward_id, cards): card_reward_offered.emit(reward_id, cards))
		card_rewards.reward_claimed.connect(_on_card_reward_claimed)
	else:
		card_rewards.reset()
	current_depth = 1
	exploration_turn_number = 0
	last_encounter_kind = &""
	last_encounter_outcome = &""
	run_started.emit(class_id)

## CSV ID 목록을 정의 객체로 찾아 시작 묶음에 전달합니다.
func choose_starting_bundle(bundle_id: StringName, card_ids: Array[StringName]) -> Dictionary:
	if _reward_transition_in_progress():
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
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
	if _is_finalizing_battle:
		return {"ok": false, "reason": "BATTLE_RESULT_IN_PROGRESS"}
	if _reward_transition_in_progress():
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if enemy_unit == null:
		return {"ok": false, "reason": "INVALID_ENEMY"}
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_ALREADY_ACTIVE"}
	if not turns.battle_finished:
		return {"ok": false, "reason": "BATTLE_ACTIVE"}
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
	exploration_turn_number = 0
	card_play.notify_encounter_targets_changed()
	turns.notify_player_turn_started()
	_is_setting_up_encounter = false
	return battle_result

## 탐험 대상 목록을 등록하고 적 없이 플레이어 턴/초기 손패를 준비합니다.
func start_exploration(targets: Array[CombatTarget]) -> Dictionary:
	if _is_finalizing_battle:
		return {"ok": false, "reason": "BATTLE_RESULT_IN_PROGRESS"}
	if _reward_transition_in_progress():
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	if not card_play.active_encounter_kind.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_ALREADY_ACTIVE"}
	if not turns.battle_finished:
		return {"ok": false, "reason": "BATTLE_ACTIVE"}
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
	if _reward_transition_in_progress():
		return {"ok": false, "reason": "REWARD_SELECTION_IN_PROGRESS"}
	if _card_transaction_in_progress():
		return _card_transaction_rejection()
	var card := _find_card(card_id)
	if card == null:
		return {"ok": false, "reason": "CARD_NOT_FOUND"}
	var result := deck.add_card(card)
	if result.ok:
		progression_card_added.emit(card)
	return result

## 현재 승리 보상 후보 중 한 장을 선택해 덱에 추가합니다.
func choose_card_reward(reward_id: int, card_id: StringName) -> Dictionary:
	if card_rewards == null:
		return {"ok": false, "reason": "REWARD_SYSTEM_NOT_READY"}
	return card_rewards.choose_reward(reward_id, card_id, deck)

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
			hand_cards.append({
				"instance_id": card.instance_id,
				"card_id": card.definition.id,
				"name": card.definition.card_name,
				"description": card.definition.description,
				"cost": card.definition.cost,
				"type": card.definition.card_type,
				"upgrade_level": card.upgrade_level
			})
	return {
		"class_id": player.selected_class if player != null else &"",
		"hp": player.hp if player != null else 0,
		"max_hp": player.max_hp if player != null else 0,
		"defense": player.defense if player != null else 0,
		"energy": player.energy if player != null else 0,
		"max_energy": player.max_energy if player != null else 0,
		"hand": hand_cards,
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
		"reward_cards": card_rewards.get_candidate_cards() if card_rewards != null else []
	}

func _card_transaction_in_progress() -> bool:
	return _is_setting_up_encounter or (card_play != null and (card_play.is_processing_card or card_play.is_processing_turn or card_play.is_processing_encounter))

## 보상 화면 신호 처리 중에도 새 만남이나 덱 변경이 끼어들지 않게 막습니다.
func _reward_transition_in_progress() -> bool:
	return card_rewards != null and (card_rewards.is_open or card_rewards.is_transitioning)

func _card_transaction_rejection() -> Dictionary:
	if _is_setting_up_encounter:
		return {"ok": false, "reason": "ENCOUNTER_SETUP_IN_PROGRESS"}
	if card_play != null and card_play.is_processing_turn:
		return {"ok": false, "reason": "TURN_TRANSITION_IN_PROGRESS"}
	if card_play != null and card_play.is_processing_encounter:
		return {"ok": false, "reason": "ENCOUNTER_TRANSITION_IN_PROGRESS"}
	return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}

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
	_is_finalizing_battle = true
	card_play.clear_encounter()
	last_encounter_kind = &"battle"
	last_encounter_outcome = result
	battle_finished.emit(result)
	encounter_resolved.emit(&"battle", result)
	if result == &"victory" and card_rewards != null:
		var reward_result := card_rewards.offer_reward(card_catalog)
		if not reward_result.ok:
			push_warning("전투 카드 보상 준비 실패: %s" % reward_result.reason)
	_is_finalizing_battle = false

## 보상 카드가 덱에 추가된 뒤 기존 진행 카드 알림과 새 보상 signal을 전달합니다.
func _on_card_reward_claimed(reward_id: int, card_id: StringName, instance_id: int) -> void:
	var definition := _find_card(card_id)
	if definition != null:
		progression_card_added.emit(definition)
	card_reward_claimed.emit(reward_id, card_id, instance_id)

## CardPlaySystem의 탐험 결과를 외부 구독자에게 전달합니다.
func _on_encounter_resolved(kind: StringName, outcome: StringName) -> void:
	last_encounter_kind = kind
	last_encounter_outcome = outcome
	encounter_resolved.emit(kind, outcome)

func _on_card_played(card: CardInstance, target_id: StringName) -> void:
	# 내부 카드 객체 signal을 UI용 인스턴스/정의 ID signal로 전달합니다.
	if card != null and card.definition != null:
		card_played.emit(card.instance_id, card.definition.id, target_id)

func _on_card_drawn(card: CardInstance) -> void:
	# 덱에서 뽑은 카드의 공개 식별자만 UI로 전달합니다.
	if card != null and card.definition != null:
		card_drawn.emit(card.instance_id, card.definition.id)

func _on_card_discarded(card: CardInstance) -> void:
	# 버림 더미로 이동한 카드의 공개 식별자만 UI로 전달합니다.
	if card != null and card.definition != null:
		card_discarded.emit(card.instance_id, card.definition.id)

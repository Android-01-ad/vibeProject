## 전투/탐험의 현재 대상 목록과 플레이어의 카드 사용을 검증합니다.
## UI는 이 API를 호출하며 덱이나 대상 상태를 직접 수정하지 않습니다.
extends RefCounted
class_name CardPlaySystem

## 성공한 카드 사용 및 만남 대상 변경/완료 이벤트입니다.
signal card_played(card: CardInstance, target_id: StringName)
## 카드의 상태 반영 후 효과 결과까지 UI에 전달합니다.
signal card_effects_applied(card: CardInstance, target_id: StringName, effects: Array[Dictionary])
signal encounter_resolved(kind: StringName, outcome: StringName)
signal encounter_targets_changed(kind: StringName, target_ids: Array[StringName])

## 현재 만남의 종류와 실제 대상 객체 참조입니다. 대상 ID/종류가 같아도
## 목록에 등록되지 않은 다른 객체는 카드 대상으로 허용하지 않습니다.
var deck: DeckManager
var turn_manager: TurnManager
var effect_resolver: CardEffectResolver = CardEffectResolver.new()
var active_encounter_kind: StringName = &""
var active_targets: Array[CombatTarget] = []
## 카드 사용 상태 signal을 보내는 동안 중첩 카드 요청을 차단합니다.
var is_processing_card: bool = false
var is_processing_turn: bool = false
var is_processing_encounter: bool = false

## 새 전투/탐험 대상을 검증하고 목록에 등록합니다.
func begin_encounter(kind: StringName, targets: Array[CombatTarget], notify: bool = true) -> Dictionary:
	if is_processing_card or is_processing_turn or is_processing_encounter:
		return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}
	if not active_encounter_kind.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_ALREADY_ACTIVE"}
	if kind != &"battle" and kind != &"exploration":
		return {"ok": false, "reason": "INVALID_ENCOUNTER_KIND"}
	if targets.is_empty():
		return {"ok": false, "reason": "ENCOUNTER_REQUIRES_TARGETS"}
	var unique_targets: Array[CombatTarget] = []
	var target_ids: Array[StringName] = []
	var seen_objects: Dictionary = {}
	var seen_ids: Dictionary = {}
	for target in targets:
		if target == null or not target.is_alive:
			return {"ok": false, "reason": "INVALID_ENCOUNTER_TARGET"}
		var object_id := target.get_instance_id()
		if seen_objects.has(object_id) or seen_ids.has(target.target_id):
			return {"ok": false, "reason": "DUPLICATE_ENCOUNTER_TARGET"}
		seen_objects[object_id] = true
		seen_ids[target.target_id] = true
		unique_targets.append(target)
		target_ids.append(target.target_id)
	active_encounter_kind = kind
	active_targets = unique_targets
	if notify:
		is_processing_encounter = true
		encounter_targets_changed.emit(kind, target_ids)
		is_processing_encounter = false
	return {"ok": true, "target_count": active_targets.size()}

## 등록된 현재 대상 목록을 UI에 처음 알릴 때 씁니다.
func notify_encounter_targets_changed() -> void:
	if not active_encounter_kind.is_empty():
		is_processing_encounter = true
		encounter_targets_changed.emit(active_encounter_kind, _active_target_ids())
		is_processing_encounter = false

## 현재 만남을 해제합니다. 전투/탐험 종료 후 호출합니다.
func clear_encounter(notify: bool = true) -> void:
	var had_encounter := not active_encounter_kind.is_empty() or not active_targets.is_empty()
	if (is_processing_card or is_processing_turn or is_processing_encounter) and had_encounter:
		return
	active_encounter_kind = &""
	active_targets.clear()
	if had_encounter and notify:
		is_processing_encounter = true
		encounter_targets_changed.emit(&"", [])
		is_processing_encounter = false

## UI 표시용으로 현재 대상을 복사해 반환합니다.
func get_active_targets() -> Array[CombatTarget]:
	return active_targets.duplicate()

## 탐험을 정상 완료하거나 중단하고 결과 이벤트를 보냅니다.
func end_exploration(outcome: StringName = &"completed") -> Dictionary:
	if is_processing_card or is_processing_turn or is_processing_encounter:
		return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}
	if active_encounter_kind != &"exploration":
		return {"ok": false, "reason": "NO_ACTIVE_EXPLORATION"}
	is_processing_encounter = true
	active_targets.clear()
	active_encounter_kind = &""
	encounter_targets_changed.emit(&"exploration", [])
	encounter_resolved.emit(&"exploration", outcome)
	is_processing_encounter = false
	return {"ok": true, "outcome": outcome}

## 탐험 턴을 넘기며 손패를 버리고 에너지/손패를 새로 준비합니다.
func end_exploration_turn(user: PlayerCharacter, draw_amount: int) -> Dictionary:
	if is_processing_card or is_processing_turn or is_processing_encounter:
		return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}
	if active_encounter_kind != &"exploration":
		return {"ok": false, "reason": "NO_ACTIVE_EXPLORATION"}
	if deck == null or user == null or not user.is_alive:
		return {"ok": false, "reason": "INVALID_PLAYER"}
	is_processing_turn = true
	var discarded := deck.discard_hand_silently()
	var player_change := user.begin_turn(false)
	var drawn := deck.draw_cards(draw_amount, false)
	deck.notify_cards_discarded(discarded)
	user.notify_begin_turn(player_change)
	deck.notify_cards_drawn(drawn)
	is_processing_turn = false
	return {"ok": true, "hand_count": deck.hand.size()}

## 덱 관리자와 턴 관리자를 연결합니다. 탐험 중에는 턴 관리자를 통하지 않습니다.
func _init(deck_manager: DeckManager = null, turns: TurnManager = null) -> void:
	deck = deck_manager
	turn_manager = turns

## 카드 사용을 검증하고, 전체 효과 계획·비용·카드 이동·결과를 처리합니다.
func play_card(instance_id: int, user: PlayerCharacter, target: CombatTarget = null) -> Dictionary:
	if is_processing_card or is_processing_turn or is_processing_encounter:
		return {"ok": false, "reason": "CARD_PLAY_IN_PROGRESS"}
	var validation := _validate(instance_id, user, target)
	if not validation.ok:
		return validation
	var card: CardInstance = validation.card
	# _validate는 구조적 조건만 검사합니다. 효과 시뮬레이션은 상태 변경 직전에 한 번만 합니다.
	var effect_plan := effect_resolver.prepare(card, user, target)
	if not effect_plan.ok:
		return effect_plan
	if not deck.can_discard_card(instance_id, card):
		return {"ok": false, "reason": "NOT_IN_HAND"}

	# 아래 상태 변경은 signal 없이 끝내고, 모든 상태가 확정된 뒤 알림을 보냅니다.
	is_processing_card = true
	var previous_energy := user.energy
	var previous_user_hp := user.hp
	var previous_user_defense := user.defense
	var previous_target_hp := target.hp if target != null else 0
	var previous_target_defense := target.defense if target != null else 0
	if not user.spend_energy_silently(card.definition.cost):
		is_processing_card = false
		return {"ok": false, "reason": "NOT_ENOUGH_ENERGY"}
	var effect_result := effect_resolver.commit_silently(effect_plan, user, target)
	if not effect_result.ok:
		user.energy = previous_energy
		user.hp = previous_user_hp
		user.defense = previous_user_defense
		if target != null:
			target.hp = previous_target_hp
			target.defense = previous_target_defense
		is_processing_card = false
		return effect_result
	var discard_result := deck.discard_card_silently(instance_id, card)
	if not discard_result.ok:
		user.energy = previous_energy
		user.hp = previous_user_hp
		user.defense = previous_user_defense
		if target != null:
			target.hp = previous_target_hp
			target.defense = previous_target_defense
		is_processing_card = false
		return discard_result

	# 전투/탐험 종료 상태와 대상 목록도 UI signal 전에 확정합니다.
	var changed_target_list := false
	var exploration_completed := false
	var battle_result: StringName = &""
	if active_encounter_kind == &"battle":
		battle_result = turn_manager.resolve_battle_outcome_silently()
		if not battle_result.is_empty():
			active_targets.clear()
			active_encounter_kind = &""
			changed_target_list = true
	elif active_encounter_kind == &"exploration" and target != null and not target.is_alive:
		active_targets.erase(target)
		changed_target_list = true
		if active_targets.is_empty():
			active_encounter_kind = &""
			exploration_completed = true

	# 알림 중 조회되는 값은 에너지/효과/카드 위치/만남 상태까지 이미 최신입니다.
	deck.notify_card_discarded(discard_result.card)
	user.notify_energy_changed()
	effect_resolver.notify_committed(effect_result, user, target)
	card_played.emit(card, target.target_id if target != null else &"")
	card_effects_applied.emit(card, target.target_id if target != null else &"", effect_result.outcomes)
	if changed_target_list:
		var target_kind: StringName = &"battle" if not battle_result.is_empty() else &"exploration"
		encounter_targets_changed.emit(target_kind, _active_target_ids())
	if exploration_completed:
		encounter_resolved.emit(&"exploration", &"completed")
	if not battle_result.is_empty():
		turn_manager.emit_battle_ended(battle_result)
	is_processing_card = false
	return {
		"ok": true,
		"card_id": card.definition.id,
		"card_instance_id": card.instance_id,
		"effects": effect_result.outcomes,
		"energy": user.energy,
		"hand_count": deck.hand.size(),
		"draw_count": deck.draw_pile.size(),
		"discard_count": deck.discard_pile.size(),
		"battle_result": battle_result,
		"exploration_completed": exploration_completed
	}

## 사용 가능 턴, 손패, 비용, 대상 종류/소속 등 구조 조건을 확인합니다.
func _validate(instance_id: int, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	if deck == null or user == null:
		return {"ok": false, "reason": "MISSING_GAME_REFERENCE"}
	if active_encounter_kind.is_empty():
		return {"ok": false, "reason": "NO_ACTIVE_ENCOUNTER"}
	if active_encounter_kind == &"battle":
		if turn_manager == null or turn_manager.battle_finished:
			return {"ok": false, "reason": "BATTLE_ENDED"}
		if not turn_manager.is_player_turn:
			return {"ok": false, "reason": "WRONG_TURN"}
	var card := deck.get_card_in_hand(instance_id)
	if card == null:
		return {"ok": false, "reason": "NOT_IN_HAND"}
	if card.definition == null or not card.definition.is_playable_action():
		return {"ok": false, "reason": "INVALID_CARD"}
	if user.energy < card.definition.cost:
		return {"ok": false, "reason": "NOT_ENOUGH_ENERGY"}
	if card.definition.target_type == &"self":
		if target != null:
			return {"ok": false, "reason": "INVALID_TARGET"}
		return {"ok": true, "card": card}
	if target == null or not target.is_alive:
		return {"ok": false, "reason": "INVALID_TARGET"}
	if not active_targets.has(target):
		return {"ok": false, "reason": "TARGET_NOT_IN_CURRENT_ENCOUNTER"}
	var field_target := target as FieldTarget
	var has_target_effect := false
	var has_interaction_effect := false
	for effect in card.definition.effects:
		var effect_type := StringName(str(effect.get("type", "")))
		if effect_type == &"damage" or effect_type == &"interact":
			has_target_effect = true
		if effect_type == &"interact":
			has_interaction_effect = true
	if field_target != null and has_target_effect:
		if not field_target.accepts_card_type(card.definition.card_type):
			var reason := "CARD_CANNOT_INTERACT_WITH_TARGET" if has_interaction_effect else "CARD_CANNOT_AFFECT_TARGET"
			return {"ok": false, "reason": reason}
		return {"ok": true, "card": card}
	if target.target_type != card.definition.target_type:
		return {"ok": false, "reason": "INVALID_TARGET"}
	return {"ok": true, "card": card}

## 대상 목록이 바뀌었을 때 신호로 보낼 ID 목록을 만듭니다.
func _active_target_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for target in active_targets:
		ids.append(target.target_id)
	return ids

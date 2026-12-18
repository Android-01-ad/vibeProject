## 카드 효과를 먼저 전부 시뮬레이션하고 검증이 끝난 상태만 한 번에 반영합니다.
## 에너지와 카드 이동은 이 클래스가 아닌 CardPlaySystem이 같은 카드 사용 처리에서 관리합니다.
extends RefCounted
class_name CardEffectResolver

## 적에게 적용한 실제 피해를 구독자에게 알립니다.
signal target_damaged(target_id: StringName, amount: int)

var target_interaction: TargetInteractionSystem = TargetInteractionSystem.new()

## UI 없이 카드의 모든 효과가 유효한지 시뮬레이션하고 최종 상태 계획을 만듭니다.
func validate(card: CardInstance, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	var prepared := prepare(card, user, target)
	if not prepared.ok:
		return prepared
	return {"ok": true}

## 현재 플레이어/대상 상태를 복사해 효과를 순서대로 계산합니다.
## 한 효과라도 실패하면 실패 사유만 반환하며 실제 상태는 건드리지 않습니다.
func prepare(card: CardInstance, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	if card == null or card.definition == null or user == null:
		return {"ok": false, "reason": "INVALID_CARD_OR_USER"}
	if not user.is_alive:
		return {"ok": false, "reason": "PLAYER_DEFEATED"}
	if card.definition.effects.is_empty():
		return {"ok": false, "reason": "CARD_HAS_NO_EFFECTS"}

	# 효과 순서가 중요하므로 임시 HP/방어력을 다음 효과 계산에 이어서 사용합니다.
	var simulated_user_hp: int = user.hp
	var simulated_user_defense: int = user.defense
	var simulated_target_hp: int = target.hp if target != null else 0
	var simulated_target_defense: int = target.defense if target != null else 0
	var target_will_change := false
	var planned_effects: Array[Dictionary] = []

	for effect in card.definition.effects:
		var effect_type: StringName = StringName(str(effect.get("type", "")))
		var value := maxi(0, card.effect_value(int(effect.get("value", 0))))
		var outcome: Dictionary
		match effect_type:
			&"damage":
				# 적은 전투 카드를 받고, 필드 대상은 허용 목록에 든 카드 분류만 받습니다.
				if target == null or simulated_target_hp <= 0:
					return {"ok": false, "reason": "INVALID_TARGET"}
				var damage_field_target := target as FieldTarget
				var valid_damage_target := target.target_type == &"enemy"
				if damage_field_target != null:
					valid_damage_target = damage_field_target.accepts_card_type(card.definition.card_type)
				if not valid_damage_target:
					return {"ok": false, "reason": "CARD_CANNOT_AFFECT_TARGET"}
				var blocked: int = mini(simulated_target_defense, value)
				simulated_target_defense -= blocked
				var applied: int = value - blocked
				simulated_target_hp = maxi(0, simulated_target_hp - applied)
				target_will_change = true
				outcome = {"ok": true, "damage": applied, "blocked": blocked, "defeated": simulated_target_hp == 0}
				if damage_field_target != null and simulated_target_hp == 0:
					outcome["interaction_outcome"] = damage_field_target.outcome_on_destroy
			&"heal":
				var healed: int = mini(user.max_hp, simulated_user_hp + value) - simulated_user_hp
				simulated_user_hp += healed
				outcome = {"ok": true, "healed": healed}
			&"defend":
				simulated_user_defense += value
				outcome = {"ok": true, "defense_gained": value}
			&"interact":
				# 필드 상호작용은 대상의 허용 카드 분류와 남은 내구도를 확인합니다.
				var interaction_field_target := target as FieldTarget
				if interaction_field_target == null or simulated_target_hp <= 0:
					return {"ok": false, "reason": "INVALID_TARGET"}
				if not interaction_field_target.accepts_card_type(card.definition.card_type):
					return {"ok": false, "reason": "CARD_CANNOT_INTERACT_WITH_TARGET"}
				var interaction_blocked: int = mini(simulated_target_defense, value)
				simulated_target_defense -= interaction_blocked
				var interaction_damage: int = value - interaction_blocked
				simulated_target_hp = maxi(0, simulated_target_hp - interaction_damage)
				target_will_change = true
				outcome = {"ok": true, "damage": interaction_damage, "blocked": interaction_blocked, "defeated": simulated_target_hp == 0}
				if simulated_target_hp == 0:
					outcome["interaction_outcome"] = interaction_field_target.outcome_on_destroy
			_:
				return {"ok": false, "reason": "UNKNOWN_EFFECT"}
		planned_effects.append({"type": effect_type, "outcome": outcome})

	return {
		"ok": true,
		"user_instance_id": user.get_instance_id(),
		"user_hp_before": user.hp,
		"user_defense_before": user.defense,
		"target_instance_id": target.get_instance_id() if target != null else 0,
		"target_hp_before": target.hp if target != null else 0,
		"target_defense_before": target.defense if target != null else 0,
		"user_hp": simulated_user_hp,
		"user_defense": simulated_user_defense,
		"target_hp": simulated_target_hp,
		"target_defense": simulated_target_defense,
		"target_will_change": target_will_change,
		"effects": planned_effects
	}

## 계획된 값을 signal 없이 적용해 트랜잭션 안에서 모든 상태를 먼저 확정합니다.
func commit_silently(plan: Dictionary, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	if not plan.get("ok", false) or user == null:
		return {"ok": false, "reason": "INVALID_EFFECT_PLAN"}
	if plan.get("user_instance_id", 0) != user.get_instance_id():
		return {"ok": false, "reason": "STALE_EFFECT_PLAN"}
	var current_target_id := target.get_instance_id() if target != null else 0
	if plan.get("target_instance_id", 0) != current_target_id:
		return {"ok": false, "reason": "STALE_EFFECT_PLAN"}
	if user.hp != plan.get("user_hp_before", -1) or user.defense != plan.get("user_defense_before", -1):
		return {"ok": false, "reason": "STALE_EFFECT_PLAN"}
	if target != null and (target.hp != plan.get("target_hp_before", -1) or target.defense != plan.get("target_defense_before", -1)):
		return {"ok": false, "reason": "STALE_EFFECT_PLAN"}
	var user_change := user.apply_transactional_state_silently(plan.user_hp, plan.user_defense)
	var target_change: Dictionary = {}
	if plan.target_will_change and target != null:
		target_change = target.apply_transactional_state_silently(plan.target_hp, plan.target_defense)
	return {
		"ok": true,
		"outcomes": _collect_outcomes(plan.effects),
		"effects": plan.effects,
		"user_change": user_change,
		"target_change": target_change
	}


## 상태가 모두 반영된 뒤 체력/방어/효과 알림을 순서대로 보냅니다.
func notify_committed(result: Dictionary, user: PlayerCharacter, target: CombatTarget) -> void:
	if not result.get("ok", false):
		return
	user.emit_transactional_state_change(result.user_change)
	if target != null and not result.target_change.is_empty():
		target.emit_transactional_state_change(result.target_change)
	for step in result.effects:
		var outcome: Dictionary = step.outcome
		if target == null:
			continue
		if step.type == &"damage" and outcome.ok:
			if target is FieldTarget:
				target_interaction.notify_committed(target, outcome)
			else:
				target_damaged.emit(target.target_id, outcome.damage)
		elif step.type == &"interact" and outcome.ok:
			target_interaction.notify_committed(target, outcome)

func _collect_outcomes(effects: Array[Dictionary]) -> Array[Dictionary]:
	var outcomes: Array[Dictionary] = []
	for step in effects:
		outcomes.append(step.outcome)
	return outcomes

## 기존 단독 호출 API는 상태 적용 후 동일한 알림 순서를 유지합니다.
func commit(plan: Dictionary, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	var result := commit_silently(plan, user, target)
	if result.ok:
		notify_committed(result, user, target)
	return result

## 단독 호출용 편의 메서드입니다. 준비가 성공한 경우에만 커밋합니다.
func resolve(card: CardInstance, user: PlayerCharacter, target: CombatTarget) -> Dictionary:
	var plan := prepare(card, user, target)
	if not plan.ok:
		return plan
	return commit(plan, user, target)

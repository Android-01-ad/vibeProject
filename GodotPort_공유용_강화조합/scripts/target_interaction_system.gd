## 전투 대상과 필드 오브젝트에 대한 공통 상호작용을 검사/실행합니다.
## 대상별 허용 규칙은 해당 대상(FieldTarget 등)이 결정합니다.
extends RefCounted
class_name TargetInteractionSystem

## 대상 피해 및 상호작용 완료 후 UI/게임 상태에 전달하는 이벤트입니다.
signal target_damaged(target_id: StringName, amount: int)
signal target_interacted(target_id: StringName, outcome: StringName)

## 대상 종류와 카드 분류가 상호작용 조건에 맞는지 사전 검사합니다.
func validate(target: CombatTarget, card_type: CardDefinition.CardType) -> Dictionary:
	if target == null:
		return {"ok": false, "reason": "INVALID_TARGET"}
	var field_target := target as FieldTarget
	if field_target == null or not field_target.can_interact(card_type):
		return {"ok": false, "reason": "CARD_CANNOT_INTERACT_WITH_TARGET"}
	return {"ok": true}

## 검증에 성공한 대상에 효과를 적용하고 결과 이벤트를 발생시킵니다.
func interact(target: CombatTarget, card_type: CardDefinition.CardType, power: int) -> Dictionary:
	var validation := validate(target, card_type)
	if not validation.ok:
		return validation
	var result: Dictionary = target.interact(card_type, power)
	if result.ok:
		notify_committed(target, result)
	return result

## CardEffectResolver가 상태를 일괄 커밋한 뒤 지연해서 결과 신호를 보냅니다.
func notify_committed(target: CombatTarget, result: Dictionary) -> void:
	target_damaged.emit(target.target_id, result.get("damage", 0))
	if result.get("defeated", false):
		var outcome: StringName = &"resolved"
		var field_target := target as FieldTarget
		if field_target != null:
			outcome = field_target.outcome_on_destroy
		target_interacted.emit(target.target_id, outcome)

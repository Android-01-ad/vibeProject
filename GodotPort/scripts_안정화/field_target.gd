## 바위나 상자 같은 내구도 기반 필드 대상을 나타내는 공통 클래스입니다.
## 허용할 카드 분류는 accepted_card_types에 명시합니다.
extends CombatTarget
class_name FieldTarget

## 대상이 해결될 때 UI나 탐험 상태에 결과를 전달합니다.
signal target_resolved(target_id: StringName, outcome: StringName)

## 이 대상과 상호작용할 수 있는 카드 분류 목록입니다.
var accepted_card_types: Array[int] = []
var outcome_on_destroy: StringName = &"resolved"

## 필드 오브젝트를 obstacle 종류의 CombatTarget으로 초기화합니다.
func _init(id: StringName = &"field_target", starting_hp: int = 10) -> void:
	super(id, &"obstacle", starting_hp)

## 대상이 살아 있고 카드 분류가 허용 목록에 있는지 확인합니다.
func can_interact(card_type: CardDefinition.CardType) -> bool:
	return is_alive and accepted_card_types.has(card_type)

## 피해/상호작용 효과가 이 필드 대상에 적용될 수 있는 카드 분류인지 확인합니다.
func accepts_card_type(card_type: CardDefinition.CardType) -> bool:
	return can_interact(card_type)

## 허용 여부를 검사한 뒤 카드 효과 수치만큼 내구도를 줄입니다.
func interact(card_type: CardDefinition.CardType, power: int) -> Dictionary:
	if not is_alive:
		return {"ok": false, "reason": "TARGET_ALREADY_RESOLVED"}
	if not can_interact(card_type):
		return {"ok": false, "reason": "CARD_CANNOT_INTERACT_WITH_TARGET"}
	var result := receive_damage(power)
	if result.ok and result.defeated:
		result["interaction_outcome"] = outcome_on_destroy
	return result

## 내구도가 0이 되면 지정된 해결 이벤트를 발생시킵니다.
func _on_defeated() -> void:
	target_resolved.emit(target_id, outcome_on_destroy)

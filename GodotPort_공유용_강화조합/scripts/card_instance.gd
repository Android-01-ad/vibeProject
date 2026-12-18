## 소유자가 가진 카드 한 장의 상태입니다. 같은 CardDefinition을 여러 장 가져도
## 각 인스턴스 ID와 강화 레벨은 별도로 유지됩니다.
extends RefCounted
class_name CardInstance

## 런타임에서 새 카드 인스턴스를 구별하기 위한 증가형 ID입니다.
static var _next_instance_id: int = 1

## 소유 카드 식별자, 원본 정의, 이 카드 한 장의 강화 단계입니다.
var instance_id: int
var definition: CardDefinition
var upgrade_level: int = 0
## 현재 정의가 장비 변환으로 바뀌었다면 원상 복구에 필요한 출처를 기록합니다.
var equipment_conversion_equipment_id: StringName = &""
var equipment_conversion_slot: StringName = &""

## 원본 정의를 연결하고 새 인스턴스 ID를 발급합니다.
func _init(card_definition: CardDefinition = null) -> void:
	instance_id = _next_instance_id
	_next_instance_id += 1
	definition = card_definition

## 카드 효과의 기본 수치에 이 인스턴스의 강화 보너스를 더합니다.
func effect_value(base_value: int) -> int:
	return base_value + upgrade_level

## 이 카드 한 장만 강화합니다.
func upgrade() -> void:
	upgrade_level += 1

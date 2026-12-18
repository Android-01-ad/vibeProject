## 바위 전용 FieldTarget입니다. 기본으로 전투 카드와 탐험 카드를 허용합니다.
## 바위 인스턴스를 만들 때 accepted_card_types를 따로 지정하지 않아도 됩니다.
extends "res://scripts/field_target.gd"
class_name RockTarget

## 내구도를 시작 HP로 사용하고, obstacle 종류와 기본 허용 카드 분류를 설정합니다.
func _init(id: StringName = &"rock", durability: int = 10) -> void:
	super(id, durability)
	target_type = &"obstacle"
	accepted_card_types = [CardDefinition.CardType.COMBAT, CardDefinition.CardType.EXPLORATION]

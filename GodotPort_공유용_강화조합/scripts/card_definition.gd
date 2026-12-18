## CSV 또는 Inspector에서 읽은 카드 원본 규칙을 보관합니다.
## 개별 소유 카드의 강화 단계는 CardInstance가 따로 관리합니다.
extends Resource
class_name CardDefinition

## LOWER는 행동 덱에 들어가고 UPPER는 장비/도구 영역에만 보관됩니다.
enum Tier { LOWER, UPPER }

## 카드를 전투, 탐험, 특수 행동으로 분류합니다.
enum CardType { COMBAT, EXPLORATION, SPECIAL }

## CSV와 다른 데이터에서 카드를 찾을 때 사용하는 고유 키입니다.
@export var id: StringName
## UI에 표시할 이름과 설명입니다.
@export var card_name: String = ""
@export_multiline var description: String = ""
## 행동 카드와 장비/도구 카드의 저장 위치를 구분합니다.
@export var tier: Tier = Tier.LOWER
## 카드의 기획상 분류이며, 실제 행동은 effects가 결정합니다.
@export var card_type: CardType = CardType.COMBAT
## 상위 카드가 장착될 슬롯입니다. weapon/equipment/tool 중 하나를 사용합니다.
@export var equipment_slot: StringName = &""
## 카드를 사용할 때 소모하는 에너지입니다.
@export_range(0, 99) var cost: int = 0
## 허용되는 대상 종류입니다. 예: enemy, obstacle, self.
@export var target_type: StringName = &"enemy"
## 순서대로 적용할 효과 사전 목록입니다. 각 효과는 type과 value를 가집니다.
@export var effects: Array[Dictionary] = []
## 장비 종속/변환 정보를 보관하는 선택 메타데이터입니다. 현재 전투 흐름에서는 사용하지 않습니다.
@export var equipment_dependency: StringName
@export var conversion_group: StringName

## 행동 덱에 포함할 수 있는 하위 카드인지 확인합니다.
func is_playable_action() -> bool:
	return tier == Tier.LOWER

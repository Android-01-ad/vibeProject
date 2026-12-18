## 플레이어, 적, 필드 오브젝트가 공유하는 체력/방어/대상 인터페이스입니다.
## Node나 화면 구성에 의존하지 않아 전투 규칙을 단독으로 테스트할 수 있습니다.
extends RefCounted
class_name CombatTarget

## 상태가 변경되거나 대상이 쓰러졌을 때 외부 UI/게임 상태에 알립니다.
signal hp_changed(target_id: StringName, hp: int, max_hp: int)
signal defense_changed(target_id: StringName, defense: int)
signal defeated(target_id: StringName)

## 대상 식별·종류와 생존 상태입니다. 방어력은 다음 피해에서 먼저 소모됩니다.
var target_id: StringName = &"target"
var target_type: StringName = &"enemy"
var max_hp: int = 10
var hp: int = 10
var defense: int = 0
var is_alive: bool:
	get: return hp > 0

## 초기 ID, 대상 종류, 시작 체력을 설정합니다.
func _init(id: StringName = &"target", kind: StringName = &"enemy", starting_hp: int = 10) -> void:
	target_id = id
	target_type = kind
	max_hp = maxi(1, starting_hp)
	hp = max_hp

## 방어력을 먼저 차감한 뒤 남은 피해를 체력에 적용합니다.
## 실패 사유와 실제 피해량을 Dictionary로 반환합니다.
func receive_damage(amount: int) -> Dictionary:
	if not is_alive:
		return {"ok": false, "reason": "TARGET_DEFEATED", "damage": 0}
	var incoming := maxi(0, amount)
	var blocked: int = mini(defense, incoming)
	var applied: int = incoming - blocked
	apply_transactional_state(maxi(0, hp - applied), defense - blocked)
	return {"ok": true, "damage": applied, "blocked": blocked, "defeated": hp == 0}

## 생존 중인 대상만 최대 체력까지 회복합니다.
func heal(amount: int) -> int:
	if not is_alive:
		return 0
	var before := hp
	apply_transactional_state(mini(max_hp, hp + maxi(0, amount)), defense)
	return hp - before

## 방어력을 늘리고 실제 증가량을 반환합니다.
func add_defense(amount: int) -> int:
	var gained := maxi(0, amount)
	var previous := defense
	apply_transactional_state(hp, defense + gained)
	return defense - previous

## 새 턴 시작 등에서 남은 방어력을 초기화합니다.
func reset_defense() -> void:
	apply_transactional_state(hp, 0)

## 카드 효과를 전부 검증한 후 최종 체력/방어 상태를 한 번에 반영합니다.
## 변경 신호와 사망 처리를 여기서 발생시켜 부분 적용을 피합니다.
func apply_transactional_state(next_hp: int, next_defense: int) -> void:
	var change := apply_transactional_state_silently(next_hp, next_defense)
	emit_transactional_state_change(change)

## 상태 값을 먼저 바꾸고 발생할 UI 알림 정보를 반환합니다. 트랜잭션 동안 signal은 보내지 않습니다.
func apply_transactional_state_silently(next_hp: int, next_defense: int) -> Dictionary:
	var was_alive := is_alive
	var previous_hp := hp
	var previous_defense := defense
	hp = clampi(next_hp, 0, max_hp)
	defense = maxi(0, next_defense)
	return {
		"target_id": target_id,
		"hp": hp,
		"max_hp": max_hp,
		"defense": defense,
		"hp_changed": hp != previous_hp,
		"defense_changed": defense != previous_defense,
		"defeated": was_alive and hp == 0
	}

## 이미 모든 대상 상태가 변경된 뒤 보류한 알림을 발생시킵니다.
func emit_transactional_state_change(change: Dictionary) -> void:
	if change.get("hp_changed", false):
		hp_changed.emit(change.target_id, change.hp, change.max_hp)
	if change.get("defense_changed", false):
		defense_changed.emit(change.target_id, change.defense)
	if change.get("defeated", false):
		defeated.emit(target_id)
		_on_defeated()

## 하위 클래스가 사망 애니메이션 대신 도메인 이벤트를 추가할 때 재정의합니다.
func _on_defeated() -> void:
	pass

## 기본 대상은 필드 상호작용을 지원하지 않습니다. FieldTarget에서 구현합니다.
func interact(_card_type: CardDefinition.CardType, _power: int) -> Dictionary:
	return {"ok": false, "reason": "INTERACTION_NOT_SUPPORTED"}

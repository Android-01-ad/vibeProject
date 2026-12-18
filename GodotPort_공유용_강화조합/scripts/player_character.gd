## 플레이어 체력·방어력에 에너지와 임시 직업 스탯을 더한 게임 로직 객체입니다.
extends CombatTarget
class_name PlayerCharacter

## UI가 에너지 표시를 갱신할 때 사용하는 알림입니다.
signal energy_changed(current: int, maximum: int)

## 최대 에너지와 직업 선택값은 TEMP 밸런스 데이터입니다.
var energy: int = 0
var max_energy: int = 3 # 임시 기획값이며 최종 밸런스 수치가 아닙니다.
var attack_power: int = 1 # 임시 직업 능력치입니다. 실제 카드 행동 수치는 카드 효과가 결정합니다.
var selected_class: StringName = &"warrior"
var grid_position: Vector2i = Vector2i.ZERO

## 플레이어 대상을 기본 ID/종류/체력으로 초기화합니다.
func _init() -> void:
	super(&"player", &"player", 30)

## 직업별 임시 최대 체력을 설정합니다. HP를 회복시키지는 않습니다.
func set_class(class_id: StringName) -> void:
	selected_class = class_id
	# 직업별 최종 능력치가 정해지기 전까지 사용하는 예시값입니다.
	if class_id == &"mage":
		max_hp = 22
	else:
		max_hp = 30
	hp = mini(hp, max_hp)
	hp_changed.emit(target_id, hp, max_hp)

## 턴 시작 때 방어력을 초기화하고 에너지를 보충합니다.
func begin_turn(notify: bool = true) -> Dictionary:
	var defense_was_changed := defense != 0
	defense = 0
	max_energy = maxi(0, max_energy)
	energy = maxi(0, max_energy)
	var change := {"defense_changed": defense_was_changed}
	if notify:
		notify_begin_turn(change)
	return change

## 방어/에너지 값이 모두 준비된 뒤 턴 시작 UI 신호를 보냅니다.
func notify_begin_turn(change: Dictionary) -> void:
	if change.get("defense_changed", false):
		defense_changed.emit(target_id, defense)
	energy_changed.emit(energy, max_energy)

## 비용을 지불할 수 있을 때만 에너지를 차감하고 결과를 반환합니다.
func spend_energy(amount: int) -> bool:
	if not spend_energy_silently(amount):
		return false
	energy_changed.emit(energy, max_energy)
	return true

## 카드 사용 트랜잭션 중 UI signal 없이 에너지를 예약/차감합니다.
func spend_energy_silently(amount: int) -> bool:
	if amount < 0 or energy < amount:
		return false
	energy -= amount
	return true

## 트랜잭션이 모두 끝난 뒤 최신 에너지 값을 알립니다.
func notify_energy_changed() -> void:
	energy_changed.emit(energy, max_energy)

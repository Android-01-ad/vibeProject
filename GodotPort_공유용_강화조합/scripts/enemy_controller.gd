## 일반 적 한 명의 체력·공격력·기본 턴 행동을 처리합니다.
## 강한 적도 별도 보스 규칙 없이 이름과 수치를 다르게 설정해 사용할 수 있습니다.
extends CombatTarget
class_name EnemyController

## 적이 행동을 마쳤음을 게임 상태나 UI에 알립니다.
signal action_taken(enemy_id: StringName, action: StringName)
## 행동 연출의 시작/종료 지점을 UI에 제공하며 종료 signal에는 처리 결과가 포함됩니다.
signal action_started(enemy_id: StringName, action: StringName)
signal action_finished(enemy_id: StringName, action: StringName, result: Dictionary)

## 공격력은 TEMP 예시값이며 이름은 표시용입니다.
var attack_damage: int = 4 # 임시 예시 수치이며 밸런스 확정값이 아닙니다.
var display_name: String = "Enemy"
var _is_taking_turn: bool = false

## 적의 ID, 체력, 공격력을 설정합니다.
func _init(id: StringName = &"enemy_1", starting_hp: int = 18, damage: int = 4) -> void:
	super(id, &"enemy", starting_hp)
	attack_damage = maxi(0, damage)

## 플레이어가 살아 있을 때 기본 공격을 한 번 수행합니다.
func take_turn(player: PlayerCharacter) -> void:
	if _is_taking_turn or not is_alive or player == null or not player.is_alive:
		return
	_is_taking_turn = true
	var action: StringName = &"basic_attack"
	action_started.emit(target_id, action)
	var result := player.receive_damage(attack_damage)
	action_finished.emit(target_id, action, result)
	action_taken.emit(target_id, &"basic_attack")
	_is_taking_turn = false

## 기존 적 객체의 표시 이름과 임시 수치를 다시 설정합니다.
func configure(name: String, starting_hp: int, damage: int) -> void:
	var previous_max_hp := max_hp
	var previous_hp := hp
	var previous_defense := defense
	display_name = name
	max_hp = maxi(1, starting_hp)
	hp = max_hp
	defense = 0
	attack_damage = maxi(0, damage)
	if previous_max_hp != max_hp or previous_hp != hp:
		hp_changed.emit(target_id, hp, max_hp)
	if previous_defense != defense:
		defense_changed.emit(target_id, defense)

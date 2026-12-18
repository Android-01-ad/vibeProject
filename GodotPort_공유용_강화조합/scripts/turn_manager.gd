## 플레이어/적 턴 순서와 전투 승패를 관리합니다.
## 카드 더미 자체는 DeckManager에 맡깁니다.
extends RefCounted
class_name TurnManager

## 턴 시작/종료 및 전투 결과 이벤트입니다.
signal turn_started(side: StringName, turn_number: int)
signal turn_ended(side: StringName, turn_number: int)
signal battle_ended(result: StringName)

## 현재 전투 참조와 임시 손패 수 설정입니다.
var player: PlayerCharacter
var enemy: EnemyController
var is_player_turn: bool = false
var battle_finished: bool = true
var battle_result_emitted: bool = true
## 턴/결과 signal 콜백이 같은 매니저를 재진입하지 못하게 잠급니다.
var is_processing_turn: bool = false
var is_processing_battle_result: bool = false
var turn_number: int = 0
var opening_draw: int = 3 # 임시 시작 손패 수치이며 밸런스 확정값이 아닙니다.
var turn_draw: int = 1 # 임시 턴당 드로우 수치이며 밸런스 확정값이 아닙니다.
var deck: DeckManager

## 새 전투를 열고, 덱 상태를 정리한 뒤 첫 플레이어 턴을 시작합니다.
func start_battle(player_unit: PlayerCharacter, enemy_unit: EnemyController, deck_manager: DeckManager, notify_turn: bool = true) -> Dictionary:
	if is_processing_turn or is_processing_battle_result:
		return {"ok": false, "reason": "TURN_TRANSITION_IN_PROGRESS"}
	if player_unit == null or enemy_unit == null or deck_manager == null:
		return {"ok": false, "reason": "MISSING_BATTLE_REFERENCE"}
	if not battle_finished:
		return {"ok": false, "reason": "BATTLE_ALREADY_ACTIVE"}
	if not player_unit.is_alive or not enemy_unit.is_alive:
		return {"ok": false, "reason": "UNIT_ALREADY_DEFEATED"}
	var deck_result := deck_manager.prepare_for_encounter(opening_draw, false)
	if not deck_result.ok:
		return deck_result
	# 덱 검증/준비가 성공한 뒤에만 전투 상태를 열어 실패 시 참조가 남지 않게 합니다.
	is_processing_turn = true
	player = player_unit
	enemy = enemy_unit
	deck = deck_manager
	battle_finished = false
	battle_result_emitted = false
	turn_number = 1
	is_player_turn = true
	var player_change := player.begin_turn(false)
	var drawn_cards: Array[CardInstance] = deck_result.get("drawn_cards", [])
	player.notify_begin_turn(player_change)
	deck_manager.notify_cards_drawn(drawn_cards)
	if notify_turn:
		notify_player_turn_started()
	is_processing_turn = false
	return {"ok": true}

## 플레이어 턴 상태와 시작 손패가 모두 준비된 뒤 UI에 턴 시작을 알립니다.
func notify_player_turn_started() -> void:
	turn_started.emit(&"player", turn_number)

## 플레이어 턴을 닫고 적 행동을 실행한 뒤 승패 또는 다음 턴을 처리합니다.
func end_player_turn() -> Dictionary:
	if is_processing_turn or is_processing_battle_result:
		return {"ok": false, "reason": "TURN_TRANSITION_IN_PROGRESS"}
	if battle_finished:
		return {"ok": false, "reason": "BATTLE_ENDED"}
	if not is_player_turn:
		return {"ok": false, "reason": "WRONG_TURN"}
	is_processing_turn = true
	is_player_turn = false
	turn_ended.emit(&"player", turn_number)
	deck.discard_hand()
	if enemy.is_alive:
		enemy.take_turn(player)
	if not player.is_alive:
		_finish_battle(&"defeat")
	elif not enemy.is_alive:
		_finish_battle(&"victory")
	else:
		_begin_player_turn(turn_draw)
	is_processing_turn = false
	return {"ok": true}

## 카드 효과로 적/플레이어 HP가 바뀐 직후 승패를 확인합니다.
func check_battle_outcome() -> void:
	var result := resolve_battle_outcome_silently()
	if not result.is_empty():
		emit_battle_ended(result)

## 승패 상태를 signal 없이 확정합니다. 카드 트랜잭션 알림 전에 결과 상태를 안정화할 때 씁니다.
func resolve_battle_outcome_silently() -> StringName:
	if battle_finished or player == null or enemy == null:
		return &""
	var result: StringName = &""
	if not player.is_alive:
		result = &"defeat"
	elif not enemy.is_alive:
		result = &"victory"
	if result.is_empty():
		return result
	battle_finished = true
	is_player_turn = false
	return result

## 이미 상태에 반영된 전투 결과를 외부 구독자에게 전달합니다.
func emit_battle_ended(result: StringName) -> void:
	if not result.is_empty() and not battle_result_emitted:
		battle_result_emitted = true
		is_processing_battle_result = true
		battle_ended.emit(result)
		is_processing_battle_result = false

## 새 플레이어 턴의 에너지와 카드 드로우를 준비합니다.
func _begin_player_turn(draw_amount: int) -> void:
	turn_number += 1
	is_player_turn = true
	var player_change := player.begin_turn(false)
	var drawn := deck.draw_cards(draw_amount, false)
	player.notify_begin_turn(player_change)
	deck.notify_cards_drawn(drawn)
	turn_started.emit(&"player", turn_number)

## 전투 상태를 종료하고 최종 결과 신호를 한 번 보냅니다.
func _finish_battle(result: StringName) -> void:
	if battle_finished:
		return
	battle_finished = true
	is_player_turn = false
	emit_battle_ended(result)

extends SceneTree

# SceneTree 기반 headless 테스트 진입점입니다. 실패한 assert는 테스트 실행을 중단합니다.
func _initialize() -> void:
	call_deferred("_run")

# 핵심 P0 흐름을 묶어 실행합니다: 빈 덱, 시작 카드, 사용 검증, 전투/탐험 대상,
# 효과 원자성, 더미 재셔플, 연속 전투, 승리와 패배를 확인합니다.
func _run() -> void:
	# 테스트용 카드 정의를 만들고 상위 카드가 행동 덱에 섞이지 않는지 검사합니다.
	var attack := _card(&"TEST_ATTACK", "damage", 6, &"enemy", CardDefinition.CardType.COMBAT)
	var defend := _card(&"TEST_DEFEND", "defend", 5, &"self", CardDefinition.CardType.COMBAT)
	var explore := _card(&"TEST_EXPLORE", "interact", 5, &"obstacle", CardDefinition.CardType.EXPLORATION)
	var upper := _card(&"TEST_TOOL", "interact", 1, &"none", CardDefinition.CardType.SPECIAL)
	upper.tier = CardDefinition.Tier.UPPER

	# 새 런은 비어 있고, 시작 묶음은 한 번만 적용되며 중복 카드는 고유 ID를 가집니다.
	var deck := DeckManager.new()
	assert(deck.owned_cards.is_empty(), "new run deck must start empty")
	assert(deck.add_card(upper).reason == "UPPER_CARD_NOT_IN_ACTION_DECK")
	assert(deck.add_tool(upper).ok and deck.tools.size() == 1, "upper cards stay outside the action deck")
	assert(deck.select_starting_bundle(&"TEMP_BUNDLE", [attack, attack, defend]).ok)
	assert(not deck.select_starting_bundle(&"TEMP_BUNDLE", [attack]).ok, "bundle must not be applied twice")
	assert(deck.owned_cards[0].instance_id != deck.owned_cards[1].instance_id, "duplicate cards need separate instances")

	# 전투 첫 손패에서 공격 카드 사용, 잘못된 대상/비용 실패의 무변경을 검사합니다.
	var player := PlayerCharacter.new()
	var enemy := EnemyController.new(&"enemy", 12, 3)
	var turns := TurnManager.new()
	assert(turns.start_battle(player, enemy, deck).ok)
	var play := CardPlaySystem.new(deck, turns)
	assert(play.begin_encounter(&"battle", [enemy]).ok)
	var attack_instances: Array[CardInstance] = []
	for card in deck.hand:
		if card.definition.id == &"TEST_ATTACK":
			attack_instances.append(card)
	assert(attack_instances.size() == 2, "opening draw should contain the two attack instances")

	var bad_target := FieldTarget.new()
	var energy_before := player.energy
	assert(play.play_card(attack_instances[0].instance_id, player, bad_target).reason == "INVALID_TARGET")
	assert(player.energy == energy_before, "failed target validation must not spend energy")
	var stale_enemy := EnemyController.new(&"stale_enemy", 12, 3)
	assert(play.play_card(attack_instances[0].instance_id, player, stale_enemy).reason == "TARGET_NOT_IN_CURRENT_ENCOUNTER")
	assert(player.energy == energy_before and stale_enemy.hp == 12, "non-encounter target must remain unchanged")
	player.energy = 0
	assert(play.play_card(attack_instances[0].instance_id, player, enemy).reason == "NOT_ENOUGH_ENERGY")
	assert(enemy.hp == 12, "failed energy validation must not change target HP")
	player.energy = player.max_energy

	# 유효한 공격은 적 체력을 줄이고 카드를 버림 더미로 이동시킵니다.
	assert(play.play_card(attack_instances[0].instance_id, player, enemy).ok)
	assert(enemy.hp == 6, "attack card should damage the selected enemy")
	assert(deck.discard_pile.has(attack_instances[0]), "played card should move to discard")
	assert(play.play_card(attack_instances[1].instance_id, player, enemy).ok)
	assert(enemy.hp == 0 and turns.battle_finished, "defeating the enemy should end battle")
	assert(play.play_card(attack_instances[1].instance_id, player, enemy).reason == "BATTLE_ENDED")

	# 전투 대상과 분리된 탐험 흐름에서 바위 카드 허용 규칙을 확인합니다.
	_test_exploration_target_registry(explore)

	_test_turn_cycle_and_reshuffle(defend)
	_test_defeat_result(defend)
	_test_multi_effect_failure_is_atomic()
	_test_consecutive_battles_preserve_instances(attack, defend)
	print("PASS: empty deck, one-time bundle, unique instances, validation, transactional effects, discard/reshuffle, targets, consecutive battles, victory/defeat")
	quit(0)

# 한 장 덱에서 턴 종료 후 버림 더미가 다시 드로우되는 흐름을 확인합니다.
func _test_turn_cycle_and_reshuffle(defend: CardDefinition) -> void:
	var deck := DeckManager.new()
	assert(deck.select_starting_bundle(&"ONE_CARD_TEMP", [defend]).ok)
	var instance_id: int = deck.owned_cards[0].instance_id
	var player := PlayerCharacter.new()
	var enemy := EnemyController.new(&"cycle_enemy", 20, 3)
	var turns := TurnManager.new()
	assert(turns.start_battle(player, enemy, deck).ok)
	assert(turns.end_player_turn().ok)
	assert(player.hp == 27, "enemy should act once after player turn")
	assert(deck.hand.size() == 1 and deck.hand[0].instance_id == instance_id, "discard pile should reshuffle into draw pile")
	assert(deck.discard_pile.is_empty(), "reshuffled cards should leave discard pile")

# 바위는 RockTarget으로 생성하며, 설정된 전투/탐험 카드 분류를 모두 허용해야 합니다.
func _test_exploration_target_registry(explore: CardDefinition) -> void:
	var combat_interact := _card(&"TEST_COMBAT_ROCK", "interact", 5, &"obstacle", CardDefinition.CardType.COMBAT)
	var deck := DeckManager.new()
	assert(deck.select_starting_bundle(&"EXPLORE_TEMP", [explore, combat_interact]).ok)
	var player := PlayerCharacter.new()
	assert(deck.prepare_for_encounter(2).ok)
	player.begin_turn()
	var target := RockTarget.new(&"rock", 10)
	var play := CardPlaySystem.new(deck, TurnManager.new())
	assert(play.begin_encounter(&"exploration", [target]).ok)
	var explore_instance: CardInstance
	var combat_instance: CardInstance
	for card in deck.hand:
		if card.definition.id == explore.id:
			explore_instance = card
		elif card.definition.id == combat_interact.id:
			combat_instance = card
	assert(explore_instance != null and combat_instance != null)
	var stale_target := RockTarget.new(&"other_rock", 5)
	var energy_before := player.energy
	assert(play.play_card(explore_instance.instance_id, player, stale_target).reason == "TARGET_NOT_IN_CURRENT_ENCOUNTER")
	assert(player.energy == energy_before and stale_target.hp == 5 and target.hp == 10, "rejected exploration target must remain unchanged")
	assert(play.play_card(combat_instance.instance_id, player, target).ok)
	assert(target.hp == 5, "combat cards accepted by the rock should affect it")
	assert(play.play_card(explore_instance.instance_id, player, target).ok)
	assert(not target.is_alive and play.active_encounter_kind.is_empty(), "resolving the current target should end exploration")

# 적의 행동으로 플레이어 HP가 0이 되면 defeat 결과가 한 번 발생하는지 확인합니다.
func _test_defeat_result(defend: CardDefinition) -> void:
	var deck := DeckManager.new()
	assert(deck.select_starting_bundle(&"DEFEAT_TEMP", [defend]).ok)
	var player := PlayerCharacter.new()
	var enemy := EnemyController.new(&"fatal_enemy", 20, 40)
	var turns := TurnManager.new()
	var results: Array[StringName] = []
	turns.battle_ended.connect(func(result: StringName): results.append(result))
	assert(turns.start_battle(player, enemy, deck).ok)
	assert(turns.end_player_turn().ok)
	assert(not player.is_alive and results == [&"defeat"], "player defeat should be reported")

# 첫 피해가 적을 쓰러뜨리고 두 번째 효과가 실패하는 조합에서 어떤 상태도 변하지 않는지 검사합니다.
func _test_multi_effect_failure_is_atomic() -> void:
	var multi := _card(&"TEST_MULTI", "damage", 12, &"enemy", CardDefinition.CardType.COMBAT)
	multi.effects = [
		{"type": "damage", "value": 12},
		{"type": "damage", "value": 1}
	]
	var deck := DeckManager.new()
	assert(deck.select_starting_bundle(&"MULTI_TEMP", [multi]).ok)
	var player := PlayerCharacter.new()
	var enemy := EnemyController.new(&"atomic_enemy", 12, 3)
	var turns := TurnManager.new()
	turns.opening_draw = 1
	assert(turns.start_battle(player, enemy, deck).ok)
	var play := CardPlaySystem.new(deck, turns)
	assert(play.begin_encounter(&"battle", [enemy]).ok)
	var card: CardInstance = deck.hand[0]
	var energy_before := player.energy
	var player_hp_before := player.hp
	var result := play.play_card(card.instance_id, player, enemy)
	assert(not result.ok and result.reason == "INVALID_TARGET", "later effect should fail during preflight")
	assert(player.energy == energy_before and player.hp == player_hp_before, "failed plan must not change player state")
	assert(enemy.hp == 12 and enemy.defense == 0, "failed plan must not apply its earlier damage")
	assert(deck.hand.has(card) and deck.discard_pile.is_empty(), "failed plan must not move the card")

# 일부 카드를 사용하고 보상 카드를 더한 뒤 다음 전투를 시작해 ID 수와 더미 배치를 확인합니다.
func _test_consecutive_battles_preserve_instances(attack: CardDefinition, defend: CardDefinition) -> void:
	var deck := DeckManager.new()
	assert(deck.select_starting_bundle(&"REPEAT_TEMP", [attack, attack, defend]).ok)
	var player := PlayerCharacter.new()
	var turns := TurnManager.new()
	turns.opening_draw = 2
	var first_enemy := EnemyController.new(&"first_enemy", 20, 1)
	assert(turns.start_battle(player, first_enemy, deck).ok)
	var first_play := CardPlaySystem.new(deck, turns)
	assert(first_play.begin_encounter(&"battle", [first_enemy]).ok)
	var played: CardInstance
	for card in deck.hand:
		if card.definition.id == attack.id:
			played = card
			break
	assert(played != null and first_play.play_card(played.instance_id, player, first_enemy).ok)
	first_enemy.receive_damage(100)
	turns.check_battle_outcome()
	assert(turns.battle_finished)

	var reward := _card(&"TEMP_REWARD", "heal", 2, &"self", CardDefinition.CardType.SPECIAL)
	assert(deck.add_card(reward).ok)
	_assert_zone_integrity(deck)

	var second_enemy := EnemyController.new(&"second_enemy", 20, 1)
	assert(turns.start_battle(player, second_enemy, deck).ok)
	_assert_zone_integrity(deck)
	assert(deck.owned_cards.size() == 4, "reward card should remain owned after encounter reset")
	assert(deck.hand.size() == 2, "next battle should draw a fresh opening hand")

# 모든 보유 카드가 draw/hand/discard 중 정확히 한 영역에 있는지 검사합니다.
func _assert_zone_integrity(deck: DeckManager) -> void:
	var seen: Dictionary = {}
	for zone in [deck.draw_pile, deck.hand, deck.discard_pile]:
		for card in zone:
			assert(not seen.has(card.instance_id), "instance must appear in only one active zone")
			seen[card.instance_id] = true
	assert(seen.size() == deck.owned_cards.size(), "every owned card should be in one active zone")
	for card in deck.owned_cards:
		assert(seen.has(card.instance_id), "no owned card instance should be lost")

# 테스트에 필요한 임시 카드를 코드로 구성합니다. 값은 게임 밸런스가 아닌 검사 데이터입니다.
func _card(id: StringName, effect: String, value: int, target: StringName, kind: CardDefinition.CardType) -> CardDefinition:
	var card := CardDefinition.new()
	card.id = id
	card.card_name = str(id)
	card.tier = CardDefinition.Tier.LOWER
	card.card_type = kind
	card.cost = 1
	card.target_type = target
	card.effects = [{"type": effect, "value": value}]
	return card

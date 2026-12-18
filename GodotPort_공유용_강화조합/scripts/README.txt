덱빌딩 히어로 게임 로직
Godot 4.7 · GDScript

프로젝트 개요
-------------
이 프로젝트는 UI와 씬을 포함하지 않는 게임 로직 포트입니다. Unity 원본 프로젝트의 씬, 프리팹, 이미지 파일은 이 폴더에 포함하지 않습니다. 현재 진입점은 scripts/roguelike_game_state.gd의 RoguelikeGameState입니다.

현재 동작
- 새 런은 행동 카드가 없는 빈 덱으로 시작합니다. CSV에 정의된 카드 ID로 시작 묶음을 선택해야 전투나 탐험에 입장할 수 있습니다.
- 행동 카드는 CardInstance로 관리합니다. 같은 카드 정의를 여러 장 보유해도 인스턴스 ID와 강화 단계는 각각 유지됩니다.
- 드로우 더미, 손패, 버림 더미는 카드 인스턴스를 나누어 보관합니다. 상위 카드(upper)는 행동 덱에 들어가지 않습니다.
- 전투는 EnemyController 한 명을 대상으로 처리합니다. 별도 보스 행동은 없으며 boss_controller.gd는 이전 경로 호환용 별칭입니다.
- 바위는 전투 카드와 탐험 카드를 받습니다. 일반 필드 대상은 허용 카드 분류와 파괴 결과를 직접 지정합니다.
- 전투 승리 보상은 행동 카드 획득 또는 소유 카드 1장 강화 중 최대 3개 선택지를 제시합니다.
- 무기·장비·도구는 행동 덱과 분리된 슬롯/인벤토리에서 관리하며 CSV 대응표로 행동 카드 정의를 변환합니다.
- 피해, 방어, 회복, 상호작용 수치는 예시값입니다. 밸런스 확정값이 아닙니다.

프로젝트 연결
-------------
1. 이 폴더를 Godot 4.7 프로젝트로 엽니다.
2. 게임 씬에 Node를 추가하고 RoguelikeGameState 스크립트를 연결합니다.
3. Node가 준비되면 data/cards.csv를 읽고 기본 직업 warrior의 새 런을 준비합니다.
4. UI는 시작 묶음, 전투/탐험 시작, 카드 사용, 턴 종료 요청을 RoguelikeGameState 공개 함수에 전달합니다.
5. 상태 변경 signal을 연결하고, 표시할 상세 상태는 get_current_state()로 조회합니다.

파일 안내
---------
- scripts/roguelike_game_state.gd: UI 공개 API, 현재 상태 스냅샷, 상위 로직 연결
- scripts/card_catalog.gd: CSV 카드 데이터 로딩과 형식 검사
- scripts/card_definition.gd: 카드 원본 정의, 분류, 비용, 대상, 효과
- scripts/card_instance.gd: 카드 한 장의 고유 ID와 강화 단계
- scripts/card_recipe_catalog.gd: 외부 CSV 조합식 로딩과 형식 검사
- scripts/card_reward_system.gd: 승리 보상 후보, 중복 선택 방지, 카드 추가/강화
- scripts/equipment_conversion_catalog.gd: 장비 슬롯별 행동 카드 변환표 로딩
- scripts/deck_manager.gd: 보유 카드, 드로우 더미, 손패, 버림 더미, 장비/도구 영역
- scripts/card_play_system.gd: 현재 만남 대상 확인, 카드 사용 검증과 처리
- scripts/card_effect_resolver.gd: 효과 전체 사전 계산, 무신호 적용, 후속 알림
- scripts/combat_target.gd: HP·방어력·생존 상태를 가진 공통 대상
- scripts/player_character.gd: 플레이어 직업, HP, 방어력, 에너지
- scripts/enemy_controller.gd: 일반 적의 기본 공격과 임시 능력치
- scripts/turn_manager.gd: 플레이어/적 턴, 전투 승패 결과
- scripts/field_target.gd: 카드 분류별로 상호작용을 허용하는 필드 대상
- scripts/rock_target.gd: 전투 카드와 탐험 카드를 허용하는 바위
- scripts/target_interaction_system.gd: 필드 상호작용 결과 signal
- scripts/boss_controller.gd: 일반 적을 상속하는 호환 별칭
- data/cards.csv: 카드 정의 원본
- data/card_recipes.csv: 임시 카드 조합식 원본
- data/equipment_conversions.csv: 임시 장비/행동 카드 대응표
- tests/test_game_logic.gd: headless 로직 검사 스크립트

카드 CSV
--------
cards.csv의 열 순서는 다음과 같습니다.

    id,name,description,tier,type,cost,target,effect,value,equipment_dependency,conversion_group,equipment_slot

- tier는 lower(행동 카드) 또는 upper(장비/도구 카드)입니다.
- type은 combat, exploration, special 중 하나입니다.
- target은 enemy, obstacle, self 등 대상 종류입니다.
- effect는 damage, defend, heal, interact 중 하나입니다.
- cost는 필요한 에너지, value는 효과 수치입니다.
- equipment_dependency와 conversion_group은 카드의 선택 메타데이터입니다. 실제 장비 변환은 별도 대응 CSV가 결정합니다.
- equipment_slot은 상위 카드의 장착 슬롯(weapon, equipment, tool)입니다.
- CSV 한 행은 효과 하나를 표현합니다. 복수 효과 카드가 필요하면 CardDefinition.effects를 코드나 Resource에서 구성해야 합니다.
- UTF-8 CSV와 BOM 헤더를 지원합니다. 필수 값 누락, 잘못된 숫자/분류, 중복 ID, 빈 카탈로그는 로딩 실패로 반환됩니다. 행별 오류 사유에는 해당 CSV 행 번호가 포함됩니다.

장비 변환 CSV
-------------
equipment_conversions.csv는 다음 열을 사용합니다.

    equipment_card_id,slot,source_card_id,target_card_id

- 같은 장비/슬롯에 source가 중복되거나 target이 모호하게 중복되면 파일 로딩을 거부합니다.
- 장착·교체 때 기존 장비의 target 카드를 source로 되돌린 후 새 장비의 source 카드를 target으로 바꿉니다.
- TEMP 예시는 TEMP_WEAPON을 weapon 슬롯에 장착하면 TEMP_STRIKE가 TEMP_BLADE_STRIKE로 바뀌는 한 가지 대응입니다.
- 대응표를 바꿔도 카드 인스턴스 ID, 강화 단계, 드로우/손패/버림 위치는 유지됩니다.

조합식 CSV
----------
card_recipes.csv의 열 순서는 다음과 같습니다.

    recipe_id,material_card_ids,result_card_id,consume_materials,result_upgrade_level

- material_card_ids는 여러 카드 ID를 | 문자로 구분합니다. 같은 ID를 반복해 같은 카드 정의 여러 장을 요구할 수 있습니다.
- consume_materials가 true이면 재료 인스턴스를 덱에서 제거합니다. false이면 재료는 유지하고 결과 카드만 추가합니다.
- result_upgrade_level은 결과 카드가 받을 강화 단계입니다.
- 기본 예시 TEMP_STRIKE_GUARD는 TEMP_STRIKE와 TEMP_GUARD를 TEMP_HEAL로 바꿉니다.
- 재료 소비와 강화 단계 0 시작은 임시 규칙입니다. CSV 값을 바꿔 조합식별로 수정할 수 있습니다.

UI 공개 API
-----------
모든 요청은 scripts/roguelike_game_state.gd의 RoguelikeGameState에 연결합니다.

- choose_starting_bundle(bundle_id, card_ids): 카드 ID 배열을 시작 묶음으로 등록합니다.
- start_battle(enemy): 일반 적 한 명과 전투를 시작합니다.
- start_exploration(targets): CombatTarget 배열로 탐험 대상을 등록합니다.
- play_card(instance_id, target = null): 손패 카드 한 장을 사용합니다. self 대상 카드는 target을 생략합니다.
- end_player_turn(): 플레이어 전투 턴을 종료합니다.
- end_exploration_turn(): 탐험 턴을 넘기고 손패/에너지/드로우를 갱신합니다.
- end_exploration(outcome = completed): 탐험을 조기 종료합니다.
- get_current_state(): UI 표시용 상태 스냅샷을 반환합니다.
- get_current_encounter_targets(): 현재 만남에 등록된 대상 객체의 복사 배열을 반환합니다.
- add_progression_card(card_id): 행동 카드 정의를 런 덱에 추가합니다.
- upgrade_card(instance_id): 소유 카드 중 지정한 한 장의 강화 단계를 올립니다.
- combine_cards(recipe_id, material_instance_ids): 조합식에 맞는 카드 인스턴스를 결과 카드로 교체합니다.
- get_owned_cards(): 강화·조합 UI에서 사용할 보유 카드 표시 데이터를 반환합니다.
- get_available_card_recipes(): 조합식과 현재 재료 보유 여부를 반환합니다.
- choose_card_reward(reward_id, option_id): 현재 승리 보상에서 카드 획득 또는 카드 강화를 선택합니다.
- add_equipment_item(card_id): 소유 장비/도구 영역에 상위 카드를 추가합니다.
- equip_item(slot, card_id), unequip_item(slot): 장비 교체·해제와 행동 카드 변환을 적용합니다.
- get_equipment_state(): 슬롯과 장비/도구 보유 목록을 조회합니다.

카드 사용 예시:

    var state: Dictionary = game_state.get_current_state()
    if state.hand.is_empty():
        return
    var card: Dictionary = state.hand[0]
    var targets: Array[CombatTarget] = game_state.get_current_encounter_targets()
    var target: CombatTarget = targets[0]
    var result: Dictionary = game_state.play_card(card.instance_id, target)
    if not result.ok:
        print("카드 사용 실패: ", result.reason)
    else:
        print("효과 결과: ", result.effects)
        print("현재 상태: ", game_state.get_current_state())

get_current_state() 반환값
--------------------------
반환되는 Dictionary는 UI 표시용 복사 데이터입니다. 손패 항목과 대상 항목을 수정해도 원본 인스턴스나 대상 객체는 수정되지 않습니다.

- class_id, hp, max_hp, defense, energy, max_energy
- hand: instance_id, card_id, name, description, cost, type, upgrade_level을 가진 카드 사전 배열
- hand_count, draw_count, discard_count
- targets: id, type, hp, max_hp, defense, is_alive를 가진 대상 사전 배열
- encounter_kind, turn_number, is_player_turn, battle_finished
- last_encounter_kind, last_encounter_outcome, last_encounter_result
- owned_cards: 인스턴스 ID, 카드 정의 ID, 강화 단계, 강화 반영 효과를 포함한 보유 카드 목록
- card_recipes: 조합 재료, 결과, 임시 규칙, 현재 제작 가능 여부
- reward_open, reward_id, reward_options: 보상 선택 상태 및 UI 표시 후보
- equipment_state: 무기·장비·도구 슬롯과 각각의 보유 목록

실제 대상 객체가 필요한 카드 사용에는 스냅샷의 targets 사전이 아니라 get_current_encounter_targets()에서 받은 객체를 넘깁니다.

실패와 성공 반환값
-----------------
성공한 카드 사용은 ok=true와 함께 card_id, card_instance_id, effects, energy, hand_count, draw_count, discard_count, battle_result, exploration_completed를 반환합니다.

실패는 다음 형식입니다.

    { "ok": false, "reason": "실패 코드" }

자주 확인할 카드 사용 실패 사유:
- WRONG_TURN, BATTLE_ENDED, NOT_IN_HAND, NOT_ENOUGH_ENERGY
- INVALID_TARGET, TARGET_NOT_IN_CURRENT_ENCOUNTER
- CARD_CANNOT_AFFECT_TARGET, CARD_CANNOT_INTERACT_WITH_TARGET
- CARD_HAS_NO_EFFECTS, UNKNOWN_EFFECT, STALE_EFFECT_PLAN
- CARD_PLAY_IN_PROGRESS, TURN_TRANSITION_IN_PROGRESS, ENCOUNTER_SETUP_IN_PROGRESS, ENCOUNTER_TRANSITION_IN_PROGRESS

카드 사용 실패 시 에너지, HP·방어력, 카드 영역, 만남 대상과 결과 상태는 바뀌지 않습니다. 재진입 요청은 실패 Dictionary로 반환되며 card_play_rejected를 다시 발생시키지 않습니다.

Signal과 발생 시점
------------------
RoguelikeGameState가 UI로 전달하는 주요 signal:

- run_started(class_id): 새 런 객체와 빈 덱을 준비한 뒤 발생합니다.
- exploration_started(target_ids): 탐험 대상, 턴 상태, 시작 손패 준비 후 발생합니다.
- turn_started(side, turn_number): 턴 상태와 손패/에너지가 준비된 뒤 발생합니다.
- turn_ended(side, turn_number): 플레이어 단계가 닫혔음을 알립니다. 전투에서는 이후 적 행동이 처리됩니다.
- card_drawn(card_instance_id, card_id): 해당 드로우 묶음이 손패에 모두 반영된 뒤 카드별로 발생합니다.
- card_discarded(card_instance_id, card_id): 카드가 버림 더미로 이동한 뒤 발생합니다.
- energy_changed(current, maximum), player_hp_changed(hp, max_hp), player_defense_changed(defense): 최신 수치가 적용된 뒤 발생합니다.
- card_played(card_instance_id, card_id, target_id): 카드 사용의 모든 상태 변경과 위 상태 알림 뒤 발생합니다. self 대상의 target_id는 빈 StringName입니다.
- card_play_rejected(reason): 일반 카드 요청이 실패했을 때 발생합니다.
- encounter_targets_changed(kind, target_ids): 현재 대상 목록이 변경된 뒤 갱신된 목록을 보냅니다.
- battle_finished(result): 전투 승리 또는 패배 상태가 확정된 뒤 한 번 발생합니다.
- encounter_resolved(kind, outcome): 탐험 종료 또는 전투 종료 후 한 번 발생합니다.
- progression_card_added(card): 신규 행동 카드가 덱에 추가된 뒤 발생합니다.
- card_upgraded(instance_id, card_id, previous_level, current_level): 지정 인스턴스의 강화가 적용된 뒤 발생합니다.
- cards_combined(recipe_id, consumed_instance_ids, result_card_id, result_instance_id): 재료 제거와 결과 카드 추가가 모두 끝난 뒤 발생합니다.
- card_reward_offered(reward_id, options): 승리 결과 처리가 끝난 뒤 보상 선택지를 전달합니다.
- card_reward_unavailable(reason): 유효한 행동 카드/강화 선택지가 없을 때 발생합니다.
- card_reward_claimed(reward_id, option_id, result): 선택한 카드 추가 또는 강화가 적용된 뒤 발생합니다.
- card_effects_applied(instance_id, card_id, card_type, target_id, effects): 성공 카드의 상태 적용과 기존 카드 signal 이후, 대상/전투 결과 signal 전에 발생합니다.
- combat_target_hp_changed(target_id, hp, max_hp), combat_target_defense_changed(target_id, defense): 현재 만남 대상 수치 변경 뒤 발생합니다.
- enemy_action_started(enemy_id, action), enemy_action_finished(enemy_id, action, result): 적 행동 직전과 피해 적용 후 발생합니다.
- equipment_item_added(card_id, slot), equipment_changed(slot, previous_card_id, current_card_id), cards_converted(slot, conversions): 장비·카드 변경이 모두 적용된 뒤 발생합니다.

보상 선택
---------
승리 후 행동 카드 후보와 강화 가능한 소유 카드 후보에서 최대 3개의 실제 적용 가능한 선택지를 만듭니다. TEMP 정책으로 행동 카드가 있으면 카드 획득 선택지를 우선 포함하고, 강화 가능한 카드가 있으며 선택지 자리가 있으면 강화 선택지도 하나 포함합니다. 후보가 3개보다 적으면 있는 수만 표시합니다. 패배·탐험 종료에서는 보상을 생성하지 않습니다.

UI는 card_reward_offered의 reward_id와 options를 보여주고 선택한 option_id로 choose_card_reward(reward_id, option_id)를 호출합니다. 카드 옵션은 새 CardInstance로 추가되고, 강화 옵션은 해당 instance_id 한 장의 강화 단계만 올립니다. 옵션은 현재 세션에서 한 번만 적용되며, 보상 선택 중에는 새 만남·새 런·기타 덱 변경 요청이 거부됩니다. reward_offered callback 안에서 즉시 고르는 재진입은 잠금에 걸리므로 UI 입력 이벤트에서 선택 API를 호출합니다.

카드 강화와 조합
----------------
강화는 upgrade_card(instance_id)로 요청합니다. 보유 목록에서 해당 인스턴스 한 장만 강화하며, 기본 최대 단계는 3입니다. 이 값은 RoguelikeGameState의 max_card_upgrade_level Inspector 설정으로 변경할 수 있습니다. 현재 효과 수치는 기본 value에 강화 단계만큼 더합니다. 최대 강화 단계에 도달한 카드, 행동 카드가 아닌 카드, 소유하지 않은 인스턴스는 거부됩니다.

조합은 combine_cards(recipe_id, material_instance_ids)로 요청합니다. recipe_id는 data/card_recipes.csv에서 읽고, 재료는 카드 정의 ID가 아니라 실제 보유 인스턴스 ID로 지정합니다. 같은 카드 정의를 여러 장 소유해도 인스턴스별로 소모 대상을 고를 수 있습니다. 조합 전에 보유 목록과 draw_pile, hand, discard_pile의 일관성, 재료 수량과 종류, 결과 카드 정의를 검증합니다. 실패하면 카드 영역과 강화 단계는 바뀌지 않습니다.

강화와 조합은 전투·탐험 만남 중에는 허용하지 않습니다. 상태 변경을 모두 마친 뒤 signal을 보내고, signal 처리 도중 중복 요청이 들어오면 PROGRESSION_TRANSACTION_IN_PROGRESS로 거부합니다. 주요 실패 사유에는 CARD_INSTANCE_NOT_OWNED, MAX_UPGRADE_REACHED, RECIPE_NOT_FOUND, RECIPE_MATERIALS_MISMATCH, MATERIAL_CARD_NOT_OWNED, INVALID_RECIPE_RESULT, OWNED_CARD_ZONE_MISMATCH가 있습니다.

    var owned: Array[Dictionary] = game_state.get_owned_cards()
    if not owned.is_empty():
        var upgrade_result: Dictionary = game_state.upgrade_card(owned[0].instance_id)
    if owned.size() >= 2:
        var materials: Array[int] = [owned[0].instance_id, owned[1].instance_id]
        var combine_result: Dictionary = game_state.combine_cards(
            &"TEMP_STRIKE_GUARD",
            materials
        )

조합 요청에는 해당 조합식의 재료와 일치하는 실제 인스턴스 ID를 넣어야 합니다. 위 예시의 owned 인덱스는 UI에서 선택한 카드에 맞게 전달해야 합니다.

카드 한 장 사용의 signal 순서:
1. 에너지, 효과, 카드 영역, 만남 상태를 signal 없이 모두 반영합니다.
2. card_discarded를 보냅니다.
3. 에너지·플레이어·대상 상태 변경 signal을 보냅니다.
4. card_played와 card_effects_applied를 보냅니다.
5. 대상 목록 변경 및 만남 결과 signal을 보냅니다.

전투 턴 전환 중에는 turn_ended부터 카드 버림, 적 행동, 다음 turn_started 또는 전투 결과 통지가 끝날 때까지 재진입 잠금을 유지합니다. 이 구간에 새 런·만남·카드 요청이 오면 TURN_TRANSITION_IN_PROGRESS를 반환합니다. 패배한 플레이어는 새 탐험을 시작할 수 없습니다.

장비 슬롯과 카드 변환
--------------------
상위 카드는 add_equipment_item(card_id)로 보유 장비/도구 영역에 넣고, equip_item(slot, card_id) 또는 unequip_item(slot)으로 장착·해제합니다. 슬롯은 weapon, equipment, tool입니다. 장비를 교체할 때 대응 CSV와 카드 정의가 유효한지, 보유 카드 상태가 일관적인지 먼저 검사합니다. 누락·모호한 대응이 있으면 장비와 행동 카드를 변경하지 않습니다.

변환은 CardInstance를 새로 만들지 않고 definition 참조만 바꿉니다. 따라서 카드 수, 인스턴스 ID, 강화 단계와 현재 덱 영역을 보존합니다. 기존 장비의 변환 카드는 source로 되돌린 다음 새 장비 변환을 적용합니다. 매핑되지 않은 공용 카드는 그대로 둡니다. TEMP 예시는 TEMP_WEAPON 장착 시 TEMP_STRIKE를 TEMP_BLADE_STRIKE로 바꾸는 한 가지 규칙입니다. 총괄이 확정 규칙으로 바꾸기 전까지 임시 데이터입니다.

UI는 equipment_changed와 cards_converted 신호를 구독하고 get_current_state().equipment_state로 최신 장착 상태를 조회합니다. cards_converted 항목에는 instance_id, previous_card_id, current_card_id, upgrade_level이 포함됩니다. 전직 판정은 직업·장비 조합 규칙 데이터가 제공되지 않아 구현하지 않았습니다.

따라서 위 signal을 받은 UI는 이미 반영된 전체 상태를 get_current_state()로 읽을 수 있습니다. 카드 사용 signal 처리 중 다시 카드 사용이나 턴/만남 변경을 요청하면 재진입 실패를 반환합니다.

탐험 대상 규칙
--------------
FieldTarget의 accepted_card_types에 허용 카드 분류를 설정합니다. outcome_on_destroy는 대상이 해결될 때 전달할 결과 StringName입니다. 대상이 파괴되면 FieldTarget의 target_resolved(target_id, outcome)가 발생합니다. CardPlaySystem을 통한 카드 상호작용에서는 TargetInteractionSystem의 target_interacted(target_id, outcome)도 발생합니다.

RockTarget의 기본 허용 분류는 COMBAT과 EXPLORATION입니다.
- COMBAT 카드의 damage 효과는 허용된 바위 내구도에 피해를 줍니다.
- 허용된 카드의 interact 효과도 내구도를 줄입니다.
- 일반 적에게 적용되는 damage 효과는 enemy 대상에만 적용됩니다.
- 효과 수치와 내구도는 임시 설정값입니다.

덱과 만남 초기화
----------------
각 CardInstance는 draw_pile, hand, discard_pile 중 한 곳에만 있어야 합니다. prepare_for_encounter()는 보유 인스턴스와 영역을 검증하고 같은 카드 객체를 다시 섞어 시작 손패를 구성합니다. 새 CardInstance를 만들지 않으므로 카드 수, 인스턴스 ID, 강화 단계가 보존됩니다. 장비와 도구 배열은 행동 카드 더미와 별도입니다.

테스트와 검증 상태
-----------------
Godot 4.7에서 프로젝트 루트 기준으로 다음 명령을 실행합니다.

    godot --headless --path . --script tests/test_game_logic.gd

검사 스크립트는 빈 덱/시작 묶음, 대상 등록, 바위의 전투/탐험 카드 허용, 효과 실패 시 상태 보존, 버림 더미 재셔플, 연속 전투 카드 보존, 승리/패배 흐름을 확인합니다. 턴 재진입, 카드 보상, 장비 변환, 강화·조합 자동 검사는 아직 포함되지 않았습니다. 이 환경에서는 Godot 실행·검증을 하지 않았습니다. 총괄이 프로젝트에서 실행하고 확인해야 합니다.

기존 UI 연동 참고
-----------------
이 프로젝트에는 game_state.gd 파일이 없습니다. 현재는 RoguelikeGameState 클래스에 UI API를 모아둔 roguelike_game_state.gd를 씬의 Node에 연결합니다. 기존 화면이 다른 경로나 변수명을 참조한다면 해당 연결부에서 이 클래스로 호출을 전달해야 합니다. get_current_state().hand, owned_cards, reward_options, equipment_state는 원본 규칙 객체를 직접 노출하지 않는 표시용 데이터입니다.

구현하지 않은 범위
-----------------
- 장비·직업 조합에 따른 전직 판정과 전직 효과
- 탐험/전투 UI, 씬, 입력 처리, 애니메이션
- 다수 적이 동시에 행동하는 전투
- 보스 전용 행동 로직
- BGM·효과음 리소스 연결 자체(공개 signal에 씬에서 연결 가능)

보스는 별도 행동 없이 EnemyController와 동일한 일반 적 처리 흐름을 사용합니다.

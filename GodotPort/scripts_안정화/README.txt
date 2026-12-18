덱빌딩 히어로 게임 로직
Godot 4.7 · GDScript

프로젝트 개요
-------------
이 프로젝트는 UI와 씬을 포함하지 않는 게임 로직 포트입니다. Unity 원본 프로젝트의 씬, 프리팹, 이미지 파일은 이 폴더에 포함하지 않습니다. 현재 진입점은 scripts_안정화/roguelike_game_state.gd의 RoguelikeGameState입니다.

현재 동작
- 새 런은 행동 카드가 없는 빈 덱으로 시작합니다. CSV에 정의된 카드 ID로 시작 묶음을 선택해야 전투나 탐험에 입장할 수 있습니다.
- 행동 카드는 CardInstance로 관리합니다. 같은 카드 정의를 여러 장 보유해도 인스턴스 ID와 강화 단계는 각각 유지됩니다.
- 드로우 더미, 손패, 버림 더미는 카드 인스턴스를 나누어 보관합니다. 상위 카드(upper)는 행동 덱에 들어가지 않습니다.
- 전투는 EnemyController 한 명을 대상으로 처리합니다. 별도 보스 행동은 없으며 boss_controller.gd는 이전 경로 호환용 별칭입니다.
- 바위는 전투 카드와 탐험 카드를 받습니다. 일반 필드 대상은 허용 카드 분류와 파괴 결과를 직접 지정합니다.
- 피해, 방어, 회복, 상호작용 수치는 예시값입니다. 밸런스 확정값이 아닙니다.
- 전투 승리 후 행동 카드 보상을 최대 3장 제시하며, 후보 중 한 장을 선택하면 덱에 추가됩니다.
- 보상 선택 중에는 다음 전투·탐험 시작과 일반 카드 추가가 차단됩니다.

프로젝트 연결
-------------
1. 이 폴더를 Godot 4.7 프로젝트로 엽니다.
2. 게임 씬에 Node를 추가하고 RoguelikeGameState 스크립트를 연결합니다.
3. Node가 준비되면 data/cards.csv를 읽고 기본 직업 warrior의 새 런을 준비합니다. 보상 후보는 이 카탈로그에서 만듭니다.
4. UI는 시작 묶음, 전투/탐험 시작, 카드 사용, 턴 종료 요청을 RoguelikeGameState 공개 함수에 전달합니다.
5. 상태 변경 signal을 연결하고, 표시할 상세 상태는 get_current_state()로 조회합니다.

파일 안내
---------
- scripts_안정화/roguelike_game_state.gd: UI 공개 API, 현재 상태 스냅샷, 상위 로직 연결
- scripts_안정화/card_reward_system.gd: 승리 보상 후보 생성, 선택 검증, 카드 지급
- scripts_안정화/card_catalog.gd: CSV 카드 데이터 로딩과 형식 검사
- scripts_안정화/card_definition.gd: 카드 원본 정의, 분류, 비용, 대상, 효과
- scripts_안정화/card_instance.gd: 카드 한 장의 고유 ID와 강화 단계
- scripts_안정화/deck_manager.gd: 보유 카드, 드로우 더미, 손패, 버림 더미, 장비/도구 영역
- scripts_안정화/card_play_system.gd: 현재 만남 대상 확인, 카드 사용 검증과 처리
- scripts_안정화/card_effect_resolver.gd: 효과 전체 사전 계산, 무신호 적용, 후속 알림
- scripts_안정화/combat_target.gd: HP·방어력·생존 상태를 가진 공통 대상
- scripts_안정화/player_character.gd: 플레이어 직업, HP, 방어력, 에너지
- scripts_안정화/enemy_controller.gd: 일반 적의 기본 공격과 임시 능력치
- scripts_안정화/turn_manager.gd: 플레이어/적 턴, 전투 승패 결과
- scripts_안정화/field_target.gd: 카드 분류별로 상호작용을 허용하는 필드 대상
- scripts_안정화/rock_target.gd: 전투 카드와 탐험 카드를 허용하는 바위
- scripts_안정화/target_interaction_system.gd: 필드 상호작용 결과 signal
- scripts_안정화/boss_controller.gd: 일반 적을 상속하는 호환 별칭
- data/cards.csv: 카드 정의 원본
- tests/test_game_logic.gd: headless 로직 검사 스크립트

카드 CSV
--------
cards.csv의 열 순서는 다음과 같습니다.

    id,name,description,tier,type,cost,target,effect,value,equipment_dependency,conversion_group

- tier는 lower(행동 카드) 또는 upper(장비/도구 카드)입니다.
- type은 combat, exploration, special 중 하나입니다.
- target은 enemy, obstacle, self 등 대상 종류입니다.
- effect는 damage, defend, heal, interact 중 하나입니다.
- cost는 필요한 에너지, value는 효과 수치입니다.
- equipment_dependency와 conversion_group은 선택 메타데이터입니다. 현재 카드 실행 흐름은 이 필드에 따른 장비 변환을 처리하지 않습니다.
- CSV 한 행은 효과 하나를 표현합니다. 복수 효과 카드가 필요하면 CardDefinition.effects를 코드나 Resource에서 구성해야 합니다.
- UTF-8 CSV와 BOM 헤더를 지원합니다. 필수 값 누락, 잘못된 숫자/분류, 중복 ID, 빈 카탈로그는 로딩 실패로 반환됩니다. 행별 오류 사유에는 해당 CSV 행 번호가 포함됩니다.

UI 공개 API
-----------
모든 요청은 scripts_안정화/roguelike_game_state.gd의 RoguelikeGameState에 연결합니다.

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
- choose_card_reward(reward_id, card_id): 현재 보상 후보 중 한 장을 선택해 덱에 추가합니다.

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
- reward_open, reward_id, reward_cards: 보상 선택 화면 표시 여부, 세션 ID, 후보 표시 데이터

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
- card_reward_offered(reward_id, cards): 전투 결과 signal 처리 후 보상 후보가 확정되어 선택 화면을 열 수 있을 때 발생합니다.
- card_reward_claimed(reward_id, card_id, instance_id): 선택 카드가 새 인스턴스로 덱에 추가된 뒤 발생합니다.

보상 선택 흐름
--------------
전투 승리 시 CardCatalog에서 LOWER 행동 카드만 후보 풀로 사용해 중복 없는 카드를 최대 3장 고릅니다. 카드 풀이 3장보다 작으면 있는 수만큼 제시하며, 후보가 없으면 보상 화면을 열지 않습니다. 패배와 탐험 종료에는 카드 보상을 만들지 않습니다.

UI는 card_reward_offered의 reward_id와 cards를 받아 카드를 표시하고, 선택 시 game_state.choose_card_reward(reward_id, card_id)를 호출합니다. 활성 후보가 아닌 카드 ID, 오래된 reward_id, 이미 완료된 보상은 거부됩니다. 성공하면 선택 카드가 새 CardInstance로 버림 더미에 들어가고 기본 강화 단계로 시작합니다. 결과에는 card_instance_id가 포함됩니다.

반환 실패 사유는 NO_ACTIVE_REWARD, INVALID_REWARD_ID, CARD_NOT_IN_REWARD, INVALID_REWARD_CARD, MISSING_DECK, REWARD_SELECTION_IN_PROGRESS입니다. 선택 중복 및 signal 재진입은 차단되며 보상 완료 signal은 덱 반영 뒤 발생합니다. 보상 선택 중에는 새 전투·탐험 시작과 add_progression_card 호출이 거부됩니다.

카드 한 장 사용의 signal 순서:
1. 에너지, 효과, 카드 영역, 만남 상태를 signal 없이 모두 반영합니다.
2. card_discarded를 보냅니다.
3. energy_changed와 플레이어/대상 HP·방어·효과 signal을 보냅니다.
4. card_played를 보냅니다.
5. 대상 목록이 바뀌었다면 encounter_targets_changed를 보냅니다.
6. 최종 탐험 결과 또는 전투 결과가 있으면 encounter_resolved와 battle_finished를 보냅니다.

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

검사 스크립트는 빈 덱/시작 묶음, 대상 등록, 바위의 전투/탐험 카드 허용, 효과 실패 시 상태 보존, 버림 더미 재셔플, 연속 전투 카드 보존, 승리/패배 흐름을 확인합니다. 카드 보상 로직의 자동 검사는 아직 추가되지 않았습니다. 현재 Codex 작업 환경에는 Godot 실행 파일이 없어 컴파일과 스크립트 실행은 검증하지 않았습니다.

기존 UI 연동 참고
-----------------
이 프로젝트에는 game_state.gd 파일이 없습니다. 현재는 RoguelikeGameState 클래스에 UI API를 모아둔 roguelike_game_state.gd를 씬의 Node에 연결합니다. 기존 화면이 다른 경로 또는 변수명을 참조한다면 해당 연결부에서 이 클래스로 호출을 전달해야 합니다. get_current_state().hand와 reward_cards는 원본 객체가 아닌 표시용 사전 배열입니다.

구현하지 않은 범위
-----------------
- 보상 3선 1택 UI 화면, 카드 조합, 장비 슬롯과 장비 교체 변환, 데이터 기반 전직
- 탐험/전투 UI, 씬, 입력 처리, 애니메이션
- 다수 적이 동시에 행동하는 전투
- 보스 전용 행동 로직

보스는 별도 행동 없이 EnemyController와 동일한 일반 적 처리 흐름을 사용합니다.

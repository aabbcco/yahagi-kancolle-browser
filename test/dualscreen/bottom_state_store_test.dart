import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_models.dart';
import 'package:yahagi_kancolle_browser/src/battle/fcd_map_geometry.dart';
import 'package:yahagi_kancolle_browser/src/battle/sortie_map_progress.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/notification/notification_timer_anchor_store.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/morale_lookup_page.dart';

class _NoOpMessageTransport implements DualScreenMessageTransport {
  @override
  Future<Uint8List?> send(Uint8List payload) async => null;

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {}
}

void main() {
  group('BottomStateStore & DisplayOnlyGameStateController', () {
    test(
      'masterVersion is decoupled from AccountSession generation reloads',
      () {
        var requestMasterCalls = 0;
        final store = BottomStateStore(
          stateTransport: _NoOpMessageTransport(),
          onRequestMaster: () => requestMasterCalls++,
        );
        addTearDown(store.dispose);

        const master = MasterProjection(
          masterShips: <int, MasterShip>{
            1: MasterShip(id: 1, name: '睦月', shipTypeId: 2),
          },
          masterShipTypes: <int, MasterShipType>{},
          masterSlotItems: <int, MasterSlotItem>{},
          masterSlotItemTypes: <int, String>{},
          masterMissions: <int, MasterMission>{},
          masterMapInfos: <int, MasterMapInfo>{},
          masterMapAreas: <int, String>{},
        );

        store.applyEnvelope(
          DualScreenEnvelope(
            seq: 1,
            kind: DualScreenMessageKind.master,
            masterVersion: 3,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: 1,
            payload: master.toJson(),
          ),
        );
        expect(store.hasMasterData, isTrue);
        expect(store.loadedMasterVersion, 3);

        // Simulate game reload: api_start2 bumps generation with memberId = 0.
        // Master data MUST NOT be cleared and must still carry masterShips!
        store.applyEnvelope(
          DualScreenEnvelope(
            seq: 2,
            kind: DualScreenMessageKind.account,
            masterVersion: 3,
            scope: const DualScreenScope(memberId: 0, generation: 2),
            sentAtMs: 2,
            payload: AccountProjection.fromSources(
              state: GameState.empty,
              questCatalog: null,
              anchorageRepairStartedAt: null,
              nosakiSparkleStartedAt: null,
              moraleRecoveryAnchors: const {},
              senka: null,
              rank: null,
            ).toJson(),
          ),
        );
        expect(store.hasMasterData, isTrue);
        expect(store.gameStateController.state.hasMasterData, isTrue);
        expect(store.gameStateController.state.masterShips[1]?.name, '睦月');
        expect(store.accountSession.current.isKnown, isFalse);
        expect(requestMasterCalls, 0);

        // Newer masterVersion triggers automatic sync.requestMaster.
        store.applyEnvelope(
          DualScreenEnvelope(
            seq: 3,
            kind: DualScreenMessageKind.account,
            masterVersion: 4,
            scope: const DualScreenScope(memberId: 200, generation: 3),
            sentAtMs: 3,
            payload: AccountProjection.fromSources(
              state: const GameState(memberId: 200, hasPortData: true),
              questCatalog: null,
              anchorageRepairStartedAt: null,
              nosakiSparkleStartedAt: null,
              moraleRecoveryAnchors: const {},
              senka: null,
              rank: null,
            ).toJson(),
          ),
        );
        expect(store.accountSession.current.memberId, 200);
        expect(requestMasterCalls, 1);
      },
    );

    test(
      'DisplayOnlyGameStateController overrides both state and fleetDisplayState plus timer anchors',
      () {
        final anchor1 = DateTime.utc(2026, 6, 1, 12, 0);
        final anchor2 = DateTime.utc(2026, 6, 1, 12, 5);
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        const accountState = GameState(
          memberId: 99,
          hasPortData: true,
          fleets: <Fleet>[
            Fleet(id: 1, name: '主力', shipIds: <int>[10]),
          ],
          ships: <int, OwnedShip>{
            10: OwnedShip(id: 10, masterId: 1, level: 80),
          },
        );

        store.applyEnvelope(
          DualScreenEnvelope(
            seq: 1,
            kind: DualScreenMessageKind.account,
            masterVersion: 0,
            scope: const DualScreenScope(memberId: 99, generation: 1),
            sentAtMs: 100,
            payload: AccountProjection.fromSources(
              state: accountState,
              questCatalog: QuestCatalog(const <QuestCatalogEntry>[]),
              anchorageRepairStartedAt: anchor1,
              nosakiSparkleStartedAt: anchor2,
              moraleRecoveryAnchors: <int, MoraleNotificationTimerAnchor>{
                1: MoraleNotificationTimerAnchor(
                  fleetSignature: '10',
                  observedAt: anchor1,
                  observedCondition: 40,
                  targetAt: anchor1.add(const Duration(minutes: 9)),
                ),
              },
              senka: 55.5,
              rank: 12,
            ).toJson(),
          ),
        );

        expect(
          identical(
            store.gameStateController.state,
            store.gameStateController.fleetDisplayState,
          ),
          isTrue,
        );
        expect(
          store.gameStateController.fleetDisplayState.fleets.single.name,
          '主力',
        );
        expect(store.gameStateController.anchorageRepairStartedAt, anchor1);
        expect(store.gameStateController.nosakiSparkleStartedAt, anchor2);
        expect(
          store.moraleRecoveryTimerController.targetForFleet(1),
          anchor1.add(const Duration(minutes: 9)),
        );
      },
    );

    test(
      'ignores out-of-order seq and retains valid state on corrupt packets',
      () {
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        final validEnv = DualScreenEnvelope(
          seq: 10,
          kind: DualScreenMessageKind.account,
          masterVersion: 0,
          scope: const DualScreenScope(memberId: 5, generation: 1),
          sentAtMs: 100,
          payload: AccountProjection.fromSources(
            state: const GameState(memberId: 5, hasPortData: true),
            questCatalog: null,
            anchorageRepairStartedAt: null,
            nosakiSparkleStartedAt: null,
            moraleRecoveryAnchors: const {},
            senka: 88,
            rank: 3,
          ).toJson(),
        );
        expect(store.applyWireBytes(validEnv.encodeBytes()), isTrue);
        expect(store.senka, 88);

        // Out-of-order stale seq is dropped.
        final staleEnv = DualScreenEnvelope(
          seq: 9,
          kind: DualScreenMessageKind.account,
          masterVersion: 0,
          scope: const DualScreenScope(memberId: 5, generation: 1),
          sentAtMs: 90,
          payload: AccountProjection.fromSources(
            state: const GameState(memberId: 5, hasPortData: true),
            questCatalog: null,
            anchorageRepairStartedAt: null,
            nosakiSparkleStartedAt: null,
            moraleRecoveryAnchors: const {},
            senka: 12,
            rank: 99,
          ).toJson(),
        );
        expect(store.applyWireBytes(staleEnv.encodeBytes()), isFalse);
        expect(store.senka, 88);

        // Corrupt packet records error and preserves valid state.
        expect(
          store.applyWireBytes(Uint8List.fromList('{bad json'.codeUnits)),
          isFalse,
        );
        expect(store.lastDecodeError, isNotNull);
        expect(store.senka, 88);
      },
    );

    test('applies sortieExperience packets and resets when member changes', () {
      final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
      addTearDown(store.dispose);

      final expEnv = DualScreenEnvelope(
        seq: 2,
        kind: DualScreenMessageKind.sortieExperience,
        masterVersion: 0,
        scope: const DualScreenScope(memberId: 5, generation: 1),
        sentAtMs: 100,
        payload: const SortieExperienceProjection(
          isActive: true,
          isReady: true,
          totalSorties: 2,
          totalExperience: 3600,
        ).toJson(),
      );
      expect(store.applyWireBytes(expEnv.encodeBytes()), isTrue);
      expect(store.sortieExperience.totalExperience, 3600);

      final switchMemberEnv = DualScreenEnvelope(
        seq: 3,
        kind: DualScreenMessageKind.account,
        masterVersion: 0,
        scope: const DualScreenScope(memberId: 9, generation: 1),
        sentAtMs: 200,
        payload: AccountProjection.fromSources(
          state: const GameState(memberId: 9, hasPortData: true),
          questCatalog: null,
          anchorageRepairStartedAt: null,
          nosakiSparkleStartedAt: null,
          moraleRecoveryAnchors: const {},
          senka: 10,
          rank: 1,
        ).toJson(),
      );
      expect(store.applyWireBytes(switchMemberEnv.encodeBytes()), isTrue);
      expect(store.sortieExperience.totalExperience, 0);
    });

    test(
      'drops stale-generation battle/sortieExperience packets and accepts seq == 1 full resync',
      () {
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 20,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 100, generation: 5),
              sentAtMs: 100,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 100, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: 100,
                rank: 10,
              ).toJson(),
            ),
          ),
          isTrue,
        );

        // Stale generation (4 < 5) must be ignored even with higher seq.
        expect(
          store.applyEnvelope(
            const DualScreenEnvelope(
              seq: 21,
              kind: DualScreenMessageKind.battle,
              masterVersion: 0,
              scope: DualScreenScope(memberId: 100, generation: 4),
              sentAtMs: 110,
              payload: <String, Object?>{'hasBattle': true},
            ),
          ),
          isFalse,
        );
        expect(store.battle.hasBattle, isFalse);

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 22,
              kind: DualScreenMessageKind.sortieExperience,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 100, generation: 4),
              sentAtMs: 120,
              payload: const SortieExperienceProjection(
                isActive: true,
                totalExperience: 999,
              ).toJson(),
            ),
          ),
          isFalse,
        );
        expect(store.sortieExperience.totalExperience, 0);

        // Explicit full resync (seq == 1) overrides higher _lastSeq = 20.
        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 1,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 100, generation: 5),
              sentAtMs: 200,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 100, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: 222,
                rank: 5,
              ).toJson(),
            ),
          ),
          isTrue,
        );
        expect(store.senka, 222);
      },
    );

    test(
      'initializeBundledCatalogs loads assets and merges account quest entries without dropping bundled entries',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        await store.initializeBundledCatalogs();

        final bundled = store.questCatalogController.catalog.entries;
        expect(bundled, isNotEmpty);
        expect(store.enemyCatalogController, isNotNull);
        expect(store.improvementPlannerController, isNotNull);

        final first = bundled.first;
        store.applyEnvelope(
          DualScreenEnvelope(
            seq: 2,
            kind: DualScreenMessageKind.account,
            masterVersion: 0,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: 100,
            payload: AccountProjection.fromSources(
              state: GameState(
                memberId: 100,
                hasPortData: true,
                hasQuestData: true,
                quests: <int, GameQuest>{
                  first.gameId: GameQuest(
                    id: first.gameId,
                    title: first.name,
                    detail: 'desc',
                    category: 1,
                    type: 1,
                    state: 2,
                    progressFlag: 0,
                  ),
                },
              ),
              questCatalog: QuestCatalog(<QuestCatalogEntry>[
                QuestCatalogEntry(
                  gameId: first.gameId,
                  code: 'CUSTOM-${first.code}',
                  name: 'Custom Override',
                  description: 'override desc',
                ),
              ]),
              anchorageRepairStartedAt: null,
              nosakiSparkleStartedAt: null,
              moraleRecoveryAnchors: const {},
              senka: null,
              rank: null,
            ).toJson(),
          ),
        );

        final merged = store.questCatalogController.catalog;
        expect(
          merged.entries.firstWhere((e) => e.gameId == first.gameId).code,
          'CUSTOM-${first.code}',
        );
        if (bundled.length > 1) {
          final second = bundled[1];
          expect(
            merged.entries.firstWhere((e) => e.gameId == second.gameId).code,
            second.code,
          );
        }
      },
    );

    test(
      'applies moraleLookup packets, drops stale generation, and resets on member switch',
      () {
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 1,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 10, generation: 2),
              sentAtMs: 100,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 10, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson(),
            ),
          ),
          isTrue,
        );

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 2,
              kind: DualScreenMessageKind.moraleLookup,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 10, generation: 2),
              sentAtMs: 110,
              payload: const MoraleLookupProjection(
                presetsLoaded: true,
                teams: <ProjectedMoraleLookupTeam>[
                  ProjectedMoraleLookupTeam(
                    id: 'fleet:1',
                    name: '第一舰队',
                    isPreset: false,
                    tracked: true,
                    threshold: 49,
                    activity: MoraleLookupActivity.idle,
                  ),
                ],
              ).toJson(),
            ),
          ),
          isTrue,
        );
        expect(store.moraleLookup.presetsLoaded, isTrue);
        expect(store.moraleLookup.teams.single.name, '第一舰队');

        // Stale generation dropped.
        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 3,
              kind: DualScreenMessageKind.moraleLookup,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 120,
              payload: const MoraleLookupProjection(
                presetsLoaded: false,
              ).toJson(),
            ),
          ),
          isFalse,
        );
        expect(store.moraleLookup.teams.single.name, '第一舰队');

        // Member switch clears previous moraleLookup state.
        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 4,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 20, generation: 3),
              sentAtMs: 130,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 20, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson(),
            ),
          ),
          isTrue,
        );
        expect(store.moraleLookup.teams, isEmpty);
      },
    );

    test(
      'updates battleController with LiveBattle, sortieMapProgress, and sortieMapGeometry and resets on member switch',
      () {
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 1,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 100,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 10, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson(),
            ),
          ),
          isTrue,
        );

        const battle = LiveBattle(
          context: BattleContext(
            mapAreaId: 5,
            mapInfoNo: 3,
            node: 7,
            nodeDisplayLabel: 'K',
          ),
          friendMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1,
              name: '矢矧改二乙',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 0,
              initialHp: 56,
              maxHp: 56,
              currentHp: 50,
            ),
          ],
        );
        final progress = SortieMapProgress(
          mapAreaId: 5,
          mapInfoNo: 3,
          routeIds: const <int>[7],
        );
        final geometry = FcdMapGeometry(
          routes: const <int, FcdMapRoute>{7: FcdMapRoute(from: 'A', to: 'K')},
          spots: const <String, FcdMapSpot>{
            'A': FcdMapSpot(x: 10, y: 10),
            'K': FcdMapSpot(x: 60, y: 40),
          },
        );

        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 2,
              kind: DualScreenMessageKind.battle,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 120,
              payload: BattleProjection.fromLiveBattle(
                battle: battle,
                isPredictionConfirmed: false,
                sortieMapProgress: progress,
                sortieMapGeometry: geometry,
              ).toJson(),
            ),
          ),
          isTrue,
        );

        expect(store.battleController.current?.context.forecastNodeLabel, 'K');
        expect(store.battleController.sortieMapProgress?.mapKey, '5-3');
        expect(store.battleController.sortieMapGeometry?.routes[7]?.to, 'K');
        expect(store.battleController.isPredictionConfirmed, isFalse);

        // Switching member clears battleController.
        expect(
          store.applyEnvelope(
            DualScreenEnvelope(
              seq: 3,
              kind: DualScreenMessageKind.account,
              masterVersion: 0,
              scope: const DualScreenScope(memberId: 20, generation: 2),
              sentAtMs: 130,
              payload: AccountProjection.fromSources(
                state: const GameState(memberId: 20, hasPortData: true),
                questCatalog: null,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson(),
            ),
          ),
          isTrue,
        );
        expect(store.battleController.current, isNull);
        expect(store.battleController.sortieMapProgress, isNull);
        expect(store.battleController.sortieMapGeometry, isNull);
        expect(store.battleController.isPredictionConfirmed, isTrue);
      },
    );

    test(
      'sets lastDecodeError and retains previous valid master and battle state on strict FormatException failures',
      () {
        final store = BottomStateStore(stateTransport: _NoOpMessageTransport());
        addTearDown(store.dispose);

        const validMaster = MasterProjection(
          masterShips: <int, MasterShip>{
            1: MasterShip(id: 1, name: '矢矧改二乙', shipTypeId: 3),
          },
          masterShipTypes: <int, MasterShipType>{},
          masterSlotItems: <int, MasterSlotItem>{},
          masterSlotItemTypes: <int, String>{},
          masterMissions: <int, MasterMission>{},
          masterMapInfos: <int, MasterMapInfo>{},
          masterMapAreas: <int, String>{},
        );
        expect(
          store.applyWireBytes(
            DualScreenEnvelope(
              seq: 1,
              kind: DualScreenMessageKind.master,
              masterVersion: 1,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 100,
              payload: validMaster.toJson(),
            ).encodeBytes(),
          ),
          isTrue,
        );
        expect(store.lastDecodeError, isNull);

        const validBattle = LiveBattle(
          context: BattleContext(
            mapAreaId: 5,
            mapInfoNo: 3,
            node: 7,
            deckId: 1,
            nodeDisplayLabel: 'K',
          ),
          displayStage: BattleDisplayStage.battle,
          status: LiveBattleStatus.forecast,
          friendMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1,
              name: '矢矧改二乙',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 56,
              maxHp: 56,
              currentHp: 50,
            ),
          ],
        );
        expect(
          store.applyWireBytes(
            DualScreenEnvelope(
              seq: 2,
              kind: DualScreenMessageKind.battle,
              masterVersion: 1,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 110,
              payload: BattleProjection.fromLiveBattle(
                battle: validBattle,
                isPredictionConfirmed: true,
              ).toJson(),
            ).encodeBytes(),
          ),
          isTrue,
        );

        // Wrong-typed nested MasterProjection field fails strictly without overwriting valid master data.
        expect(
          store.applyWireBytes(
            DualScreenEnvelope(
              seq: 3,
              kind: DualScreenMessageKind.master,
              masterVersion: 2,
              scope: const DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 120,
              payload: <String, Object?>{
                ...validMaster.toJson(),
                'expansionSlotSpecialRules': 'corrupted',
              },
            ).encodeBytes(),
          ),
          isFalse,
        );
        expect(store.lastDecodeError, isA<FormatException>());
        expect(store.gameStateController.state.masterShips[1]?.name, '矢矧改二乙');

        // Malformed battle payload (hasBattle: true without liveBattle) fails strictly and keeps valid battle.
        expect(
          store.applyWireBytes(
            const DualScreenEnvelope(
              seq: 4,
              kind: DualScreenMessageKind.battle,
              masterVersion: 1,
              scope: DualScreenScope(memberId: 10, generation: 1),
              sentAtMs: 130,
              payload: <String, Object?>{'hasBattle': true},
            ).encodeBytes(),
          ),
          isFalse,
        );
        expect(store.lastDecodeError, isA<FormatException>());
        expect(store.battleController.current?.context.forecastNodeLabel, 'K');
      },
    );
  });
}

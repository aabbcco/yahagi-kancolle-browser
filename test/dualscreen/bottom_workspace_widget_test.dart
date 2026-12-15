import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_models.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_ship_details.dart';
import 'package:yahagi_kancolle_browser/src/battle/detailed_battle_panel.dart';
import 'package:yahagi_kancolle_browser/src/battle/fcd_map_geometry.dart';
import 'package:yahagi_kancolle_browser/src/battle/land_base_raid_panel.dart';
import 'package:yahagi_kancolle_browser/src/battle/live_battle_card.dart';
import 'package:yahagi_kancolle_browser/src/battle/official_enemy_preview.dart';
import 'package:yahagi_kancolle_browser/src/battle/sortie_map_progress.dart';
import 'package:yahagi_kancolle_browser/src/battle/sortie_map_section.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_battle_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_dispatcher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_sortie_experience_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/fleet/pre_sortie_check_summary.dart';
import 'package:yahagi_kancolle_browser/src/fleet/ship_portrait.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/localization/game_name_localizations.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_prediction_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/header_resource_settings.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_palette.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_theme.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/morale_lookup_page.dart';

class _NoOpStateTransport implements DualScreenMessageTransport {
  @override
  Future<Uint8List?> send(Uint8List payload) async => null;

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {}
}

class _LoopbackCommandTransport implements DualScreenMessageTransport {
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async => _handler?.call(payload);

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

void _sendWire(BottomStateStore store, DualScreenEnvelope env) {
  expect(store.applyWireBytes(env.encodeBytes()), isTrue);
  expect(store.lastDecodeError, isNull);
}

BottomStateStore _seededStore() {
  final store = BottomStateStore(stateTransport: _NoOpStateTransport());

  const master = MasterProjection(
    masterShips: <int, MasterShip>{
      1: MasterShip(id: 1, name: '矢矧改二乙', shipTypeId: 3),
    },
    masterShipTypes: <int, MasterShipType>{
      3: MasterShipType(id: 3, name: '軽巡洋艦'),
    },
    masterSlotItems: <int, MasterSlotItem>{
      1: MasterSlotItem(id: 1, name: '15.2cm連装砲改', type: <int>[1, 1, 2, 2, 0]),
    },
    masterSlotItemTypes: <int, String>{},
    masterMissions: <int, MasterMission>{},
    masterMapInfos: <int, MasterMapInfo>{},
    masterMapAreas: <int, String>{},
  );
  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 1,
      kind: DualScreenMessageKind.master,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 1,
      payload: master.toJson(),
    ),
  );

  const accountState = GameState(
    memberId: 100,
    hasPortData: true,
    maxShipCount: 200,
    maxEquipmentCount: 900,
    resources: <GameResourceType, int>{
      GameResourceType.fuel: 40000,
      GameResourceType.ammunition: 35000,
      GameResourceType.steel: 50000,
      GameResourceType.bauxite: 25000,
    },
    fleets: <Fleet>[
      Fleet(id: 1, name: '二水戦', shipIds: <int>[10]),
    ],
    ships: <int, OwnedShip>{
      10: OwnedShip(
        id: 10,
        masterId: 1,
        level: 99,
        currentHp: 50,
        maxHp: 56,
        condition: 49,
        slotIds: <int>[100],
      ),
    },
    slotItems: <int, OwnedSlotItem>{
      100: OwnedSlotItem(instanceId: 100, masterSlotItemId: 1),
    },
    landBases: <LandBaseState>[
      LandBaseState(areaId: 6, baseId: 1, name: '第1航空隊'),
    ],
    quests: <int, GameQuest>{
      216: GameQuest(
        id: 216,
        title: '主力戦艦を撃破せよ',
        detail: 'desc',
        category: 2,
        type: 1,
        state: 2,
        progressFlag: 1,
      ),
    },
    hasQuestData: true,
    activeQuestCount: 1,
    memberMapInfos: <int, MemberMapInfo>{
      54: MemberMapInfo(
        id: 54,
        mapAreaId: 5,
        mapNo: 4,
        name: 'サーモン海域',
        cleared: true,
        defeatCount: 2,
        requiredDefeatCount: 5,
      ),
    },
  );
  final catalog = QuestCatalog(const <QuestCatalogEntry>[
    QuestCatalogEntry(
      gameId: 216,
      code: 'Bd2',
      name: '主力戦艦を撃破せよ',
      description: 'desc',
    ),
  ]);

  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 2,
      kind: DualScreenMessageKind.account,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 2,
      payload: AccountProjection.fromSources(
        state: accountState,
        questCatalog: catalog,
        anchorageRepairStartedAt: null,
        nosakiSparkleStartedAt: null,
        moraleRecoveryAnchors: const {},
        senka: 250,
        rank: 5,
      ).toJson(),
    ),
  );

  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 3,
      kind: DualScreenMessageKind.battle,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 3,
      payload: BattleProjection.fromLiveBattle(
        battle: LiveBattle(
          context: const BattleContext(
            mapAreaId: 5,
            mapInfoNo: 3,
            node: 7,
            bossNode: 12,
            deckId: 1,
            nodeDisplayLabel: 'K',
            eventId: 4,
            eventKind: 1,
          ),
          displayStage: BattleDisplayStage.battle,
          status: LiveBattleStatus.forecast,
          rank: BattleRank.s,
          friendFormation: 1,
          enemyFormation: 1,
          engagement: 1,
          enemyFleetName: '南方棲戦姫艦隊',
          airSuperiority: '优势',
          mvpPositions: const <int>[0],
          friendMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1,
              ownedShipId: 10,
              name: '矢矧改二乙',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 56,
              maxHp: 56,
              currentHp: 50,
              damageReceived: 6,
              details: BattleShipDetails(
                level: 99,
                firepower: 88,
                torpedo: 96,
                antiAir: 80,
                armor: 75,
                equipment: const <BattleEquipmentDetails>[],
              ),
            ),
          ],
          enemyMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1501,
              name: '南方棲戦姫',
              side: BattleSide.enemy,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 300,
              maxHp: 300,
              currentHp: 10,
              damageReceived: 290,
            ),
          ],
        ),
        isPredictionConfirmed: true,
        sortieMapProgress: SortieMapProgress(
          mapAreaId: 5,
          mapInfoNo: 3,
          routeIds: const <int>[1, 7],
          bossRouteId: 12,
        ),
        sortieMapGeometry: FcdMapGeometry(
          routes: const <int, FcdMapRoute>{
            1: FcdMapRoute(from: 'Start', to: 'A'),
            7: FcdMapRoute(from: 'A', to: 'K'),
            12: FcdMapRoute(from: 'K', to: 'Q'),
          },
          spots: const <String, FcdMapSpot>{
            'Start': FcdMapSpot(x: 20, y: 30, type: 'start'),
            'A': FcdMapSpot(x: 90, y: 50),
            'K': FcdMapSpot(x: 170, y: 80),
            'Q': FcdMapSpot(x: 250, y: 110, type: 'boss'),
          },
        ),
      ).toJson(),
    ),
  );

  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 4,
      kind: DualScreenMessageKind.settings,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 4,
      payload: SettingsProjection(
        visibleHeaderResourceIds: <String>[
          'material-1',
          headerFrameRefreshId,
          headerGameRefreshId,
          headerShipCapacityId,
        ],
        headerResourceOrder: <String>[
          'material-1',
          headerFrameRefreshId,
          headerGameRefreshId,
          headerShipCapacityId,
        ],
      ).toJson(),
    ),
  );

  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 5,
      kind: DualScreenMessageKind.sortieExperience,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 5,
      payload: const SortieExperienceProjection(
        isActive: true,
        trackingEnabled: true,
        isReady: true,
        totalSorties: 2,
        totalExperience: 2880,
        currentSortie: ProjectedSortieSnapshot(
          mapAreaId: 5,
          mapInfoNo: 4,
          deckId: 1,
          battles: 2,
          incomplete: false,
          isPractice: false,
          ships: <ProjectedSortieShip>[
            ProjectedSortieShip(
              ownedShipId: 10,
              masterShipId: 1,
              name: '矢矧改二乙',
              fleetId: 1,
              position: 0,
              experience: 1440,
              mvpCount: 1,
              level: 99,
              nextExperience: 0,
              totalSharePercent: 50.0,
              spending: ProjectedResourceAmounts(
                fuel: 30,
                ammo: 45,
                buckets: 1,
              ),
            ),
          ],
        ),
        totals: <ProjectedSortieShip>[
          ProjectedSortieShip(
            ownedShipId: 10,
            masterShipId: 1,
            name: '矢矧改二乙',
            fleetId: 1,
            position: 0,
            experience: 2880,
            level: 99,
            totalSharePercent: 50.0,
          ),
        ],
        totalResourceSpending: ProjectedResourceAmounts(
          fuel: 120,
          ammo: 180,
          steel: 60,
          bauxite: 20,
          buckets: 2,
        ),
        hasResourceSpendingData: true,
      ).toJson(),
    ),
  );

  _sendWire(
    store,
    DualScreenEnvelope(
      seq: 6,
      kind: DualScreenMessageKind.moraleLookup,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 6,
      payload: const MoraleLookupProjection(
        presetsLoaded: true,
        teams: <ProjectedMoraleLookupTeam>[
          ProjectedMoraleLookupTeam(
            id: 'fleet:1',
            name: '二水戦',
            isPreset: false,
            tracked: true,
            threshold: 49,
            minimumMorale: 49,
            activity: MoraleLookupActivity.idle,
            ships: <ProjectedMoraleLookupShip>[
              ProjectedMoraleLookupShip(
                id: 10,
                masterId: 1,
                level: 99,
                morale: 49,
                activity: MoraleLookupActivity.idle,
              ),
            ],
          ),
        ],
      ).toJson(),
    ),
  );

  return store;
}

Widget _wrapApp(Widget child, Size size, {bool boldText = true}) {
  return MediaQuery(
    data: MediaQueryData(size: size, boldText: boldText),
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      theme: createAppTheme(mode: AppThemeMode.dark),
      home: GameNameLocalizationScope(
        child: SecondTickScope(
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('BottomWorkspace & BottomBattleCard widget tests', () {
    testWidgets(
      'compact 488x366 layout switches tabs without overflow, hides portraits/gear, filters headerGameRefreshId, and injects quest catalog',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(488, 366));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final store = _seededStore();
        final cmdTransport = _LoopbackCommandTransport();
        var reloaded = false;
        final dispatcher = BottomCommandDispatcher(
          transport: cmdTransport,
          onReloadGameFrame: () => reloaded = true,
        );
        final client = BottomCommandClient(transport: cmdTransport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
          store.dispose();
        });

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: client),
            const Size(488, 366),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-compact-layout')), findsOneWidget);
        // headerGameRefreshId must be filtered out on bottom bar; frame refresh remains.
        expect(
          find.byKey(const Key('header-resource-$headerGameRefreshId')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('header-resource-$headerFrameRefreshId')),
          findsOneWidget,
        );
        // Settings gear must not be rendered on bottom cards.
        expect(
          find.byKey(const Key('fleet-display-settings-button')),
          findsNothing,
        );

        // Frame refresh triggers reload command.
        await tester.tap(find.byKey(const Key('bottom-action-reload')));
        await tester.pumpAndSettle();
        expect(reloaded, isTrue);

        // Battle tab renders BottomBattleCard with LiveBattleCard and SortieMapSection.
        await tester.tap(find.byKey(const Key('bottom-tab-battle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomBattleCard), findsOneWidget);
        expect(find.byType(LiveBattleCard), findsOneWidget);
        expect(find.byType(DetailedBattlePanel), findsOneWidget);
        expect(find.byType(SortieMapSection), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);
        expect(find.text('K'), findsOneWidget);
        expect(find.textContaining('南方棲戦姫'), findsWidgets);

        // Base/Quests tab injects quest code 'Bd2' (not '#216').
        await tester.tap(find.byKey(const Key('bottom-tab-baseQuests')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Bd2'), findsOneWidget);
        expect(find.textContaining('#216'), findsNothing);
        expect(
          find.byKey(const Key('land_base-display-settings-button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Retroid Duo 640x480 v2.0 layout renders left rail, resource bar, PreSortieCheckSummary, BottomSortieExperienceCard, and switches all 5 workspaces & sub-tabs cleanly',
      (tester) async {
        final store = _seededStore();
        final commandTransport = _LoopbackCommandTransport();
        var slept = false;
        final openedPages = <String>[];
        final dispatcher = BottomCommandDispatcher(
          transport: commandTransport,
          onOpenPage: (page) {
            openedPages.add(page);
            return page == 'senka' || page == 'logbook';
          },
          onSleepScreen: () => slept = true,
        );
        final commandClient = BottomCommandClient(transport: commandTransport);
        addTearDown(() {
          commandClient.dispose();
          dispatcher.dispose();
          store.dispose();
        });

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: commandClient),
            const Size(640, 480),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-left-rail')), findsOneWidget);
        expect(find.byKey(const Key('bottom-resource-bar')), findsOneWidget);
        expect(find.byKey(const Key('bottom-wide-layout')), findsOneWidget);
        expect(find.byType(PreSortieCheckSummary), findsOneWidget);
        expect(find.byType(BottomBattleCard), findsOneWidget);

        // Open experience tab and verify SortieExperience modes without overflow.
        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-experience')),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSortieExperienceCard), findsOneWidget);
        expect(find.textContaining('1,440'), findsAtLeastNWidgets(2));

        await tester.tap(find.byKey(const Key('bottom-sortie-exp-mode-total')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('2,880'), findsAtLeastNWidgets(2));

        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-spending')),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('120'), findsWidgets);
        expect(find.textContaining('180'), findsWidgets);
        expect(find.textContaining('2'), findsWidgets);

        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-sortie')),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Switch remaining dashboard right-column tabs cleanly.
        for (final tabKey in const <String>[
          'bottom-dashboard-tab-expedition',
          'bottom-dashboard-tab-docks',
          'bottom-dashboard-tab-base-quests',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        // Switch to port workspace and exercise all sub-tabs.
        await tester.tap(find.byKey(const Key('bottom-rail-port')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);

        for (final portSubKey in const <String>[
          'bottom-port-tab-expedition',
          'bottom-port-exp-mode-check',
          'bottom-port-tab-repair',
          'bottom-port-tab-construction',
          'bottom-port-con-dev',
          'bottom-port-con-imp',
        ]) {
          await tester.tap(find.byKey(Key(portSubKey)));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        // Switch to quests workspace.
        await tester.tap(find.byKey(const Key('bottom-rail-quests')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('bottom-workspace-quests')),
          findsOneWidget,
        );

        // Switch to toolbox workspace & its tabs without pumpAndSettle.
        await tester.tap(find.byKey(const Key('bottom-rail-toolbox')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('bottom-workspace-toolbox')),
          findsOneWidget,
        );

        for (final toolboxTabKey in const <String>[
          'bottom-toolbox-tab-expcalc',
          'bottom-toolbox-tab-export',
          'bottom-toolbox-tab-morale',
        ]) {
          await tester.tap(find.byKey(Key(toolboxTabKey)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        expect(find.byType(MoraleLookupPage), findsOneWidget);

        // Switch to records workspace, toggle inventory & dispatch top-screen page opens.
        await tester.tap(find.byKey(const Key('bottom-rail-records')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('bottom-workspace-records')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('bottom-records-tab-equipment')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('bottom-records-open-senka')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-records-open-logbook')));
        await tester.pump();
        expect(openedPages, <String>['senka', 'logbook']);

        // Return to dashboard and trigger bottom screen sleep action.
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-wide-layout')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bottom-action-sleep')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(slept, isTrue);
      },
    );

    testWidgets(
      'renders WaitingSyncView when store has neither master nor account data',
      (tester) async {
        final store = BottomStateStore(stateTransport: _NoOpStateTransport());
        final client = BottomCommandClient(
          transport: _LoopbackCommandTransport(),
        );
        addTearDown(() {
          client.dispose();
          store.dispose();
        });

        await tester.binding.setSurfaceSize(const Size(640, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: client),
            const Size(640, 480),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-waiting-sync')), findsOneWidget);
      },
    );

    testWidgets(
      'BottomBattleCard toggles detailed/compact mode, persists mode & minimap state across navigation, and respects visibility/order settings',
      (tester) async {
        final store = _seededStore();
        final commandTransport = _LoopbackCommandTransport();
        final dispatcher = BottomCommandDispatcher(transport: commandTransport);
        final client = BottomCommandClient(transport: commandTransport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
          store.dispose();
        });

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: client),
            const Size(640, 480),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Default is detailed mode with sortie minimap expanded.
        expect(find.byKey(const Key('detailed-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('compact-battle-panel')), findsNothing);
        expect(find.byKey(const Key('sortie-map-section')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);
        // Bottom card never exposes display settings gear.
        expect(
          find.byKey(const Key('battle-display-settings-button')),
          findsNothing,
        );

        // Switch to compact mode and collapse the minimap.
        await tester.tap(find.byKey(const Key('battle-mode-compact')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('compact-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('detailed-battle-panel')), findsNothing);
        expect(find.byKey(const Key('compact-fleet-grid')), findsOneWidget);

        await tester.tap(find.byKey(const Key('sortie-map-toggle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('sortie-map-body')), findsNothing);

        // Switch away to Port workspace and back to Dashboard: compact mode and
        // collapsed minimap state persist via PageStorageKey.
        await tester.tap(find.byKey(const Key('bottom-rail-port')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('compact-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-body')), findsNothing);

        // Re-expand minimap & switch back to detailed mode.
        await tester.tap(find.byKey(const Key('sortie-map-toggle')));
        await tester.pump();
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);
        await tester.tap(find.byKey(const Key('battle-mode-detailed')));
        await tester.pump();
        expect(find.byKey(const Key('detailed-battle-panel')), findsOneWidget);

        // Hiding sortieMap via moduleDisplayFields['battle'] hides the minimap.
        _sendWire(
          store,
          DualScreenEnvelope(
            seq: 7,
            kind: DualScreenMessageKind.settings,
            masterVersion: 1,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: 7,
            payload: const SettingsProjection(
              moduleDisplayFields: <String, Set<String>>{
                'battle': <String>{'enemyPreview', 'predictionResult'},
              },
              battleSectionOrder: <BattlePredictionSection>[
                BattlePredictionSection.predictionResult,
                BattlePredictionSection.sortieMap,
                BattlePredictionSection.enemyPreview,
              ],
            ).toJson(),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('sortie-map-section')), findsNothing);
      },
    );

    testWidgets(
      'BottomBattleCard renders navigation stage (enemy preview without portraits, land base raid, last formation hint, custom section order) and flat minimal style cleanly at 640x480 and 488x366',
      (tester) async {
        final store = _seededStore();
        final commandTransport = _LoopbackCommandTransport();
        final dispatcher = BottomCommandDispatcher(transport: commandTransport);
        final client = BottomCommandClient(transport: commandTransport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
          store.dispose();
        });

        _sendWire(
          store,
          DualScreenEnvelope(
            seq: 7,
            kind: DualScreenMessageKind.battle,
            masterVersion: 1,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: 7,
            payload: BattleProjection.fromLiveBattle(
              battle: const LiveBattle(
                context: BattleContext(
                  mapAreaId: 5,
                  mapInfoNo: 3,
                  node: 7,
                  deckId: 1,
                  nodeDisplayLabel: 'K',
                  eventId: 4,
                  eventKind: 1,
                ),
                displayStage: BattleDisplayStage.navigation,
                status: LiveBattleStatus.forecast,
                lastFormation: 1,
                friendMain: <BattleShipSnapshot>[
                  BattleShipSnapshot(
                    masterId: 1,
                    name: '矢矧改二乙',
                    side: BattleSide.friend,
                    fleetRole: BattleFleetRole.main,
                    position: 1,
                    initialHp: 56,
                    maxHp: 56,
                    currentHp: 56,
                  ),
                ],
                enemyPreviewShips: <EnemyPreviewShip>[
                  EnemyPreviewShip(
                    masterId: 1501,
                    name: '南方棲戦姫',
                    fleetRole: BattleFleetRole.main,
                  ),
                ],
                landBaseRaid: LandBaseRaidResult(
                  areaId: 6,
                  airSuperiority: '优势',
                  bases: <LandBaseRaidSnapshot>[
                    LandBaseRaidSnapshot(
                      baseId: 1,
                      name: '第1基地航空隊',
                      currentHp: 160,
                      maxHp: 200,
                      damage: 40,
                    ),
                  ],
                ),
              ),
              isPredictionConfirmed: false,
              sortieMapProgress: SortieMapProgress(
                mapAreaId: 5,
                mapInfoNo: 3,
                routeIds: const <int>[1, 7],
              ),
              sortieMapGeometry: FcdMapGeometry(
                routes: const <int, FcdMapRoute>{
                  1: FcdMapRoute(from: 'Start', to: 'A'),
                  7: FcdMapRoute(from: 'A', to: 'K'),
                },
                spots: const <String, FcdMapSpot>{
                  'Start': FcdMapSpot(x: 20, y: 30, type: 'start'),
                  'A': FcdMapSpot(x: 90, y: 50),
                  'K': FcdMapSpot(x: 170, y: 80),
                },
              ),
            ).toJson(),
          ),
        );

        // Wide 640x480 with boldText: true.
        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: client),
            const Size(640, 480),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(OfficialEnemyPreview), findsOneWidget);
        // Portraits and display settings gear must stay disabled on bottom screen.
        expect(find.byType(ShipPortrait), findsNothing);
        expect(
          find.byKey(const Key('battle-display-settings-button')),
          findsNothing,
        );
        expect(find.byType(LandBaseRaidPanel), findsOneWidget);
        expect(
          find.byKey(const Key('battle-last-formation-pill')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('battle-unconfirmed-warning')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);

        // Apply custom sectionOrder, hide last formation hint, and switch to flat minimal at 488x366.
        _sendWire(
          store,
          DualScreenEnvelope(
            seq: 8,
            kind: DualScreenMessageKind.settings,
            masterVersion: 1,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: 8,
            payload: const SettingsProjection(
              uiDisplaySize: UiDisplaySize.minimal,
              battleShowLastFormationHint: false,
              battleSectionOrder: <BattlePredictionSection>[
                BattlePredictionSection.predictionResult,
                BattlePredictionSection.enemyPreview,
                BattlePredictionSection.sortieMap,
              ],
            ).toJson(),
          ),
        );
        await tester.binding.setSurfaceSize(const Size(488, 366));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapApp(
            BottomWorkspace(store: store, commandClient: client),
            const Size(488, 366),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-tab-battle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('detailed-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-section')), findsOneWidget);
        expect(
          find.byKey(const Key('battle-last-formation-pill')),
          findsNothing,
        );

        final predictionDy = tester
            .getTopLeft(
              find.byKey(
                const ValueKey('battle-prediction-section-predictionResult'),
              ),
            )
            .dy;
        final enemyDy = tester
            .getTopLeft(
              find.byKey(
                const ValueKey('battle-prediction-section-enemyPreview'),
              ),
            )
            .dy;
        final mapDy = tester
            .getTopLeft(
              find.byKey(const ValueKey('battle-prediction-section-sortieMap')),
            )
            .dy;
        expect(predictionDy, lessThan(enemyDy));
        expect(enemyDy, lessThan(mapDy));

        await tester.tap(find.byKey(const Key('battle-mode-compact')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('compact-battle-panel')), findsOneWidget);
      },
    );
  });
}

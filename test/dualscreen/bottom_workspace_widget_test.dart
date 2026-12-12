import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_models.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_battle_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_dispatcher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_sortie_experience_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/fleet/pre_sortie_check_summary.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/localization/game_name_localizations.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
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
  store.applyEnvelope(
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

  store.applyEnvelope(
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

  store.applyEnvelope(
    DualScreenEnvelope(
      seq: 3,
      kind: DualScreenMessageKind.battle,
      masterVersion: 1,
      scope: const DualScreenScope(memberId: 100, generation: 1),
      sentAtMs: 3,
      payload: const BattleProjection(
        hasBattle: true,
        forecastNodeLabel: 'K',
        nodeDisplayString: '5-3 K点',
        rankDisplayString: 'S',
        displayStage: BattleDisplayStage.battle,
        friendMain: <BattleShipProjection>[
          BattleShipProjection(
            id: 10,
            position: 1,
            displayLabel: '矢矧改二乙',
            hp: 50,
            maxHp: 56,
            isEscaped: false,
          ),
        ],
        enemyMain: <BattleShipProjection>[
          BattleShipProjection(
            id: 1501,
            position: 1,
            displayLabel: '南方棲戦姫',
            hp: 10,
            maxHp: 300,
            isEscaped: false,
          ),
        ],
        friendFormationLabel: '单纵阵',
        engagementLabel: '同航战',
        airPowerKnown: true,
        airPowerValue: 180,
        airSuperiorityLabel: '优势',
      ).toJson(),
    ),
  );

  store.applyEnvelope(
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

  store.applyEnvelope(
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

  store.applyEnvelope(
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

Widget _wrapApp(Widget child, Size size) {
  return MediaQuery(
    data: MediaQueryData(size: size),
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

        // Battle tab renders BottomBattleCard.
        await tester.tap(find.byKey(const Key('bottom-tab-battle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomBattleCard), findsOneWidget);
        expect(find.textContaining('5-3 K点'), findsOneWidget);

        // Base/Quests tab injects quest code 'Bd2' (not '#216').
        await tester.tap(find.byKey(const Key('bottom-tab-baseQuests')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Bd2'), findsOneWidget);
        expect(find.textContaining('#216'), findsNothing);
        expect(
          find.byKey(const Key('landBase-display-settings-button')),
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
  });
}

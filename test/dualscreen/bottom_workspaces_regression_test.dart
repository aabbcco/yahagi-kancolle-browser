import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/morale_lookup_page.dart';

import 'helpers/bottom_component_regression_harness.dart';

GameState _buildWorkspacesState({
  bool hasEquipmentInventory = true,
  Set<int> pendingExportShipIds = const <int>{},
}) {
  return GameState(
    memberId: 100,
    hasMasterData: true,
    hasPortData: true,
    hasEquipmentInventory: hasEquipmentInventory,
    pendingExportShipIds: pendingExportShipIds,
    hasQuestData: true,
    hasCompleteQuestData: true,
    activeQuestCount: 1,
    hasEquipmentCompatibilityData: true,
    expansionSlotEquipmentTypeIds: const <int>{23},
    expansionSlotSpecialRules: const <int, ExpansionSlotSpecialRule>{
      145: ExpansionSlotSpecialRule(
        equipmentMasterId: 145,
        shipMasterIds: <int>{1},
      ),
    },
    expansionSlotLimitsByShipId: const <int, Set<int>>{},
    masterShipTypes: const <int, MasterShipType>{
      2: MasterShipType(id: 2, name: '駆逐艦', equipTypeIds: <int>{1, 2, 14}),
      3: MasterShipType(id: 3, name: '軽巡洋艦', equipTypeIds: <int>{1, 2, 14}),
    },
    masterShips: const <int, MasterShip>{
      1: MasterShip(
        id: 1,
        name: '矢矧改二乙',
        shipTypeId: 3,
        sortNo: 468,
        equipTypeIds: <int>{1, 2, 14},
      ),
      2: MasterShip(
        id: 2,
        name: '雪風改二',
        shipTypeId: 2,
        sortNo: 456,
        equipTypeIds: <int>{1, 2, 14},
      ),
      3: MasterShip(
        id: 3,
        name: '吹雪',
        shipTypeId: 2,
        sortNo: 105,
        equipTypeIds: <int>{1, 2, 14},
      ),
    },
    masterSlotItems: const <int, MasterSlotItem>{
      1: MasterSlotItem(
        id: 1,
        name: '15.2cm連装砲改',
        sortNo: 139,
        type: <int>[1, 1, 2, 2, 0],
      ),
      2: MasterSlotItem(
        id: 2,
        name: '12.7cm連装砲A型',
        sortNo: 294,
        type: <int>[1, 1, 1, 1, 0],
      ),
    },
    masterSlotItemTypes: const <int, String>{1: '小口径主砲', 2: '中口径主砲'},
    slotItems: const <int, OwnedSlotItem>{
      501: OwnedSlotItem(instanceId: 501, masterSlotItemId: 1, level: 6),
    },
    ships: const <int, OwnedShip>{
      10: OwnedShip(
        id: 10,
        masterId: 1,
        level: 99,
        currentHp: 56,
        maxHp: 56,
        condition: 49,
        slotIds: <int>[501],
      ),
    },
    fleets: const <Fleet>[
      Fleet(id: 1, name: '二水戦', shipIds: <int>[10]),
    ],
    quests: const <int, GameQuest>{
      216: GameQuest(
        id: 216,
        title: '主力戦艦を撃破せよ',
        detail: 'active desc',
        category: 2,
        type: 1,
        state: 2,
        progressFlag: 1,
      ),
    },
    availableQuests: const <int, GameQuest>{
      303: GameQuest(
        id: 303,
        title: '演習で3回勝利せよ',
        detail: 'available desc',
        category: 3,
        type: 1,
        state: 1,
        progressFlag: 0,
      ),
    },
  );
}

final _questCatalog = QuestCatalog(const <QuestCatalogEntry>[
  QuestCatalogEntry(
    gameId: 216,
    code: 'Bd2',
    name: '主力戦艦を撃破せよ',
    description: 'active desc',
    translatedName: '击败主力战舰',
  ),
  QuestCatalogEntry(
    gameId: 303,
    code: 'C2',
    name: '演習で3回勝利せよ',
    description: 'available desc',
    translatedName: '演习取得3次胜利',
  ),
]);

void main() {
  group('Bottom Quests, Toolbox, and Records workspaces wire-fidelity regression', () {
    testWidgets(
      'Quests workspace shows active & available quests, catalog translation toggle, and detail inspection over wire',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);
        harness.syncMasterAndAccount(
          _buildWorkspacesState(),
          questCatalog: _questCatalog,
        );

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(640, 480),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('bottom-rail-quests')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('quest-card-216')), findsOneWidget);
        expect(find.byKey(const Key('quest-card-code-216')), findsOneWidget);

        // Select quest 216 to verify detail panel renders.
        await tester.tap(find.byKey(const Key('quest-card-216')));
        await tester.pump();
        expect(find.byKey(const Key('quest-detail-code-216')), findsOneWidget);

        // Toggle translation switch and verify translated name appears.
        await tester.tap(find.byKey(const Key('quest-translation-toggle')));
        await tester.pump();
        expect(find.textContaining('击败主力战舰'), findsWidgets);

        // Verify projected availableQuests (303) & hasCompleteQuestData preserved on store.
        expect(
          harness.store.gameStateController.state.availableQuests.keys,
          <int>{303},
        );
        expect(
          harness.store.gameStateController.state.hasCompleteQuestData,
          isTrue,
        );
      },
    );

    testWidgets(
      'Toolbox workspace covers SortieMapQuery, ExpCalc, FleetExport (canExportFleet gate & JSON), and MoraleLookup command dispatch',
      (tester) async {
        var fakeNow = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        // Start with hasEquipmentInventory: false to verify FleetExport guard over wire!
        harness.syncMasterAndAccount(
          _buildWorkspacesState(hasEquipmentInventory: false),
        );
        harness.syncMoraleLookup(
          MoraleLookupProjection(
            presetsLoaded: true,
            capturedAtMs: fakeNow.millisecondsSinceEpoch,
            teams: const <ProjectedMoraleLookupTeam>[
              ProjectedMoraleLookupTeam(
                id: 'fleet:1',
                name: '二水戦',
                isPreset: false,
                tracked: false,
                threshold: 49,
                minimumMorale: 32,
                remainingSeconds: 600,
                activity: MoraleLookupActivity.idle,
                ships: <ProjectedMoraleLookupShip>[
                  ProjectedMoraleLookupShip(
                    id: 10,
                    masterId: 1,
                    level: 99,
                    morale: 32,
                    remainingSeconds: 600,
                  ),
                ],
              ),
            ],
          ),
        );

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(640, 480),
            now: () => fakeNow,
          ),
        );
        await tester.pump();

        // Enter Toolbox -> Map Query loads asset catalog cleanly.
        await tester.tap(find.byKey(const Key('bottom-rail-toolbox')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('sortie-map-selector')), findsOneWidget);

        // Toolbox -> ExpCalc renders projected ship Lv.99 & target controls.
        await tester.tap(find.byKey(const Key('bottom-toolbox-tab-expcalc')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('exp-calc-current-level')), findsOneWidget);

        // Toolbox -> FleetExport must stay disabled while hasEquipmentInventory == false!
        await tester.tap(find.byKey(const Key('bottom-toolbox-tab-export')));
        await tester.pump();
        expect(
          tester
              .widget<ButtonStyleButton>(
                find.byKey(const Key('refresh-fleet-export')),
              )
              .enabled,
          isFalse,
        );

        // Now sync full equipment inventory -> FleetExport becomes enabled & emits valid JSON!
        harness.syncAccount(_buildWorkspacesState(hasEquipmentInventory: true));
        await tester.pump();
        expect(
          tester
              .widget<ButtonStyleButton>(
                find.byKey(const Key('refresh-fleet-export')),
              )
              .enabled,
          isTrue,
        );
        final exportJsonText = tester
            .widget<SelectableText>(find.byKey(const Key('fleet-export-text')))
            .data!;
        final decodedDeck = jsonDecode(exportJsonText) as Map<String, dynamic>;
        expect(decodedDeck['version'], 4);
        expect(decodedDeck['f1'], isNotNull);

        // Also confirm pendingExportShipIds non-empty disables export again!
        harness.syncAccount(
          _buildWorkspacesState(
            hasEquipmentInventory: true,
            pendingExportShipIds: const <int>{10},
          ),
        );
        await tester.pump();
        expect(
          tester
              .widget<ButtonStyleButton>(
                find.byKey(const Key('refresh-fleet-export')),
              )
              .enabled,
          isFalse,
        );

        // Toolbox -> MoraleLookup renders countdown, ticks via SecondTickScope, and dispatches commands!
        await tester.tap(find.byKey(const Key('bottom-toolbox-tab-morale')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('morale-team-fleet:1')), findsOneWidget);
        expect(find.text('10:00'), findsWidgets);

        fakeNow = fakeNow.add(const Duration(seconds: 15));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('09:45'), findsWidgets);

        await tester.tap(find.byKey(const Key('morale-track-switch')));
        await tester.pump();
        expect(harness.moraleTrackedCalls.single, (
          teamId: 'fleet:1',
          tracked: true,
        ));
      },
    );

    testWidgets(
      'Records workspace renders owned ships/equipment, unowned ships via sortNo, equipment compatibility rules, and top-screen navigation commands',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);
        harness.syncMasterAndAccount(_buildWorkspacesState());

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(640, 480),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('bottom-rail-records')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('owned-ship-name-row-10')), findsOneWidget);

        // Switch to unowned view: unowned master ships sort ascending by projected sortNo (105 < 456).
        await tester.tap(find.byKey(const Key('bottom-records-tab-unowned')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('unowned-ship-2')), findsOneWidget);
        expect(find.byKey(const Key('unowned-ship-3')), findsOneWidget);
        final pos3 = tester.getTopLeft(find.byKey(const Key('unowned-ship-3')));
        final pos2 = tester.getTopLeft(find.byKey(const Key('unowned-ship-2')));
        expect(
          pos3.dy < pos2.dy || (pos3.dy == pos2.dy && pos3.dx < pos2.dx),
          isTrue,
        );

        // Open ship equipment compatibility drawer from owned ship row.
        await tester.tap(find.byKey(const Key('bottom-records-tab-owned')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('owned-ship-name-row-10')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(
          find.byKey(const Key('ship-equipment-compatibility-drawer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ship-equipment-compatibility-equipment-1')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('ship-equipment-compatibility-close')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        // Switch to owned equipment, open equipment compatibility drawer, and verify projected compatibility data.
        await tester.tap(find.byKey(const Key('bottom-records-tab-equipment')));
        await tester.pump();
        expect(find.byKey(const Key('equipment-name-row-1')), findsOneWidget);
        await tester.tap(find.byKey(const Key('equipment-name-row-1')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(
          find.byKey(const Key('equipment-compatibility-drawer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('equipment-compatibility-ship-1')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('equipment-compatibility-close')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        // Verify senka & logbook buttons dispatch real commands.
        await tester.tap(find.byKey(const Key('bottom-records-open-senka')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-records-open-logbook')));
        await tester.pump();
        expect(harness.openedPages, <String>['senka', 'logbook']);

        // Compact 488x366 with boldText: true across Quests, Toolbox, and Records without overflow.
        await tester.binding.setSurfaceSize(const Size(488, 366));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(488, 366),
          ),
        );
        await tester.pump();
        for (final railKey in const <String>[
          'bottom-rail-quests',
          'bottom-rail-toolbox',
          'bottom-rail-records',
        ]) {
          await tester.tap(find.byKey(Key(railKey)));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

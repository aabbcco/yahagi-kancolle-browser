import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/fleet/construction_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/expedition_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/land_base_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/repair_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/ship_portrait.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/quest/pinned_quests_summary.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_status_effect_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/ui_display_size.dart';

import 'helpers/bottom_component_regression_harness.dart';

GameState _buildOperationsState(DateTime now) {
  return GameState(
    memberId: 100,
    hasMasterData: true,
    hasPortData: true,
    hasQuestData: true,
    activeQuestCount: 1,
    masterShipTypes: const <int, MasterShipType>{
      2: MasterShipType(id: 2, name: '駆逐艦'),
      19: MasterShipType(id: 19, name: '工作艦'),
    },
    masterShips: const <int, MasterShip>{
      1: MasterShip(id: 1, name: '吹雪', shipTypeId: 2, buildTimeMinutes: 20),
      2: MasterShip(id: 2, name: '雪風', shipTypeId: 2, buildTimeMinutes: 24),
      182: MasterShip(id: 182, name: '明石改', shipTypeId: 19, slotCount: 4),
    },
    masterSlotItems: const <int, MasterSlotItem>{
      21: MasterSlotItem(
        id: 21,
        name: '零式艦戦52型',
        type: <int>[3, 5, 6, 6, 0],
        antiAir: 6,
        distance: 6,
      ),
      22: MasterSlotItem(
        id: 22,
        name: '九六式陸攻',
        type: <int>[21, 38, 47, 47, 0],
        antiAir: 1,
        distance: 8,
      ),
    },
    masterMissions: const <int, MasterMission>{
      5: MasterMission(
        id: 5,
        name: '海上護衛任務',
        duration: Duration(minutes: 90),
        displayNumber: '05',
        mapAreaId: 1,
      ),
    },
    slotItems: const <int, OwnedSlotItem>{
      601: OwnedSlotItem(instanceId: 601, masterSlotItemId: 21, proficiency: 7),
      602: OwnedSlotItem(instanceId: 602, masterSlotItemId: 22, proficiency: 5),
    },
    ships: const <int, OwnedShip>{
      10: OwnedShip(
        id: 10,
        masterId: 1,
        level: 40,
        currentHp: 10,
        maxHp: 30,
        condition: 49,
      ),
      11: OwnedShip(
        id: 11,
        masterId: 2,
        level: 50,
        currentHp: 30,
        maxHp: 30,
        condition: 49,
      ),
      12: OwnedShip(
        id: 12,
        masterId: 182,
        level: 60,
        currentHp: 45,
        maxHp: 45,
        condition: 49,
      ),
    },
    fleets: <Fleet>[
      const Fleet(id: 1, name: '第一艦隊', shipIds: <int>[12, 10]),
      Fleet(
        id: 2,
        name: '遠征艦隊',
        shipIds: const <int>[11],
        mission: FleetMission(
          state: 1,
          missionId: 5,
          completionTime: now.add(const Duration(seconds: 90)),
        ),
      ),
    ],
    repairDocks: <RepairDock>[
      RepairDock(
        id: 1,
        state: 1,
        shipId: 10,
        completionTime: now.add(const Duration(seconds: 45)),
      ),
      const RepairDock(id: 2, state: 0, shipId: 0),
    ],
    constructionDocks: <ConstructionDock>[
      ConstructionDock(
        id: 1,
        state: 2,
        createdShipMasterId: 2,
        // Intentionally omit startedAt so buildTimeMinutes projection is exercised!
        completionTime: now.add(const Duration(minutes: 12)),
      ),
      const ConstructionDock(id: 2, state: 0, createdShipMasterId: 0),
    ],
    landBases: const <LandBaseState>[
      LandBaseState(
        areaId: 6,
        baseId: 1,
        name: '第一航空隊',
        actionKind: 1,
        distanceBase: 6,
        distanceBonus: 1,
        maxHp: 200,
        currentHp: 50,
        squadrons: <LandBaseSquadronState>[
          LandBaseSquadronState(
            squadronId: 1,
            state: 1,
            slotItemId: 601,
            currentCount: 18,
            maxCount: 18,
            condition: 1,
          ),
          LandBaseSquadronState(
            squadronId: 2,
            state: 2,
            slotItemId: 602,
            currentCount: 18,
            maxCount: 18,
            condition: 2,
          ),
        ],
      ),
      LandBaseState(areaId: 7, baseId: 1, name: '西方航空隊', actionKind: 4),
    ],
    quests: const <int, GameQuest>{
      216: GameQuest(
        id: 216,
        title: '主力戦艦を撃破せよ',
        detail: 'desc',
        category: 2,
        type: 1,
        state: 2,
        progressFlag: 1,
        progressCurrent: 2,
        progressRequired: 5,
      ),
    },
  );
}

final _questCatalog = QuestCatalog(const <QuestCatalogEntry>[
  QuestCatalogEntry(
    gameId: 216,
    code: 'Bd2',
    name: '主力戦艦を撃破せよ',
    description: 'desc',
  ),
]);

void main() {
  group('Bottom operations summary cards wire-fidelity regression', () {
    testWidgets(
      'Expedition, Repair (dock/anchorage/nosaki), Construction (buildTimeMinutes & countdown completion) work over wire and deep-link to Port',
      (tester) async {
        var fakeNow = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(
          _buildOperationsState(fakeNow),
          questCatalog: _questCatalog,
          anchorageRepairStartedAt: fakeNow.subtract(
            const Duration(minutes: 5),
          ),
          nosakiSparkleStartedAt: fakeNow.subtract(const Duration(minutes: 2)),
        );
        harness.syncSettings(
          const SettingsProjection(
            moduleDisplayFields: <String, Set<String>>{
              'repair': <String>{'portrait', 'empty'},
              'construction': <String>{'portrait', 'empty'},
              'expedition': <String>{'fleet', 'number', 'name', 'time'},
            },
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
        expect(tester.takeException(), isNull);

        // 1. Expedition card: shows 00:01:30 countdown and no settings gear.
        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-expedition')),
        );
        await tester.pump();
        expect(find.byType(ExpeditionSummaryCard), findsOneWidget);
        expect(
          find.byKey(const Key('expedition-display-settings-button')),
          findsNothing,
        );
        expect(find.byType(ShipPortrait), findsNothing);
        expect(find.textContaining('00:01:30'), findsWidgets);

        // Advance time past 90s -> expedition reaches completed state ('已返母港').
        fakeNow = fakeNow.add(const Duration(seconds: 95));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('已返母港'), findsWidgets);

        // Tap expedition row -> opens Port Expedition.
        await tester.tap(find.byKey(const Key('expedition-summary-row-2')));
        await tester.pump();
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);
        expect(
          find.byKey(const Key('bottom-port-exp-mode-summary')),
          findsOneWidget,
        );

        // Return to Dashboard -> Docks tab (Repair + Construction).
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-dashboard-tab-docks')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.byType(RepairSummaryCard), findsOneWidget);
        expect(find.byType(ConstructionSummaryCard), findsOneWidget);
        expect(
          find.byKey(const Key('repair-display-settings-button')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('construction-display-settings-button')),
          findsNothing,
        );
        expect(find.byType(ShipPortrait), findsNothing);

        // Repair summary dock slot 2 empty visible; slot 1 completed (since fakeNow advanced 95s > 45s).
        expect(
          find.byKey(const Key('repair-summary-dock-slot-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('repair-summary-dock-slot-2')),
          findsOneWidget,
        );
        // Switch RepairSummaryCard internally to Anchorage & Nosaki modes.
        await tester.tap(
          find.byKey(const Key('repair-summary-mode-anchorage')),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('repair-summary-anchorage-slot-1')),
          findsOneWidget,
        );
        // Clicking anchorage slot navigates to Port Repair in Anchorage mode!
        await tester.tap(
          find.byKey(const Key('repair-summary-anchorage-slot-1')),
        );
        await tester.pump();
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);
        expect(find.byKey(const Key('anchorage-repair-table')), findsOneWidget);

        // Back to Dashboard -> Docks -> check Construction card (using projected buildTimeMinutes!).
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        final constructionCard = find.byType(ConstructionSummaryCard);
        expect(
          find.descendant(of: constructionCard, matching: find.text('雪風')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: constructionCard,
            matching: find.textContaining('00:10:25'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: constructionCard, matching: find.text('闲置')),
          findsWidgets,
        );

        // Tapping construction slot navigates to Port Construction.
        await tester.tap(
          find.descendant(of: constructionCard, matching: find.text('雪風')),
        );
        await tester.pump();
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);
        expect(find.byKey(const Key('bottom-port-con-dock')), findsOneWidget);
      },
    );

    testWidgets(
      'LandBaseSummaryCard & PinnedQuestsSummary respect land_base/quests settings keys, BattleEffectSurface.fleet pulse filter, and flat style',
      (tester) async {
        final fakeNow = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(
          _buildOperationsState(fakeNow),
          questCatalog: _questCatalog,
        );
        harness.syncSettings(
          const SettingsProjection(
            moduleDisplayFields: <String, Set<String>>{
              'land_base': <String>{'portrait', 'bars', 'airPower', 'range'},
              'quests': <String>{'number', 'name', 'progress'},
            },
            moduleShowLogo: <String, bool>{'land_base': false},
            moduleShowName: <String, bool>{'land_base': true},
            battleStatusEffects: BattleStatusEffectSettings(
              displayScope: BattleEffectDisplayScope.predictionOnly,
              damagePulseFilter: DamagePulseFilter.all,
            ),
          ),
        );

        await tester.binding.setSurfaceSize(const Size(640, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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

        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-base-quests')),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        expect(find.byType(LandBaseSummaryCard), findsOneWidget);
        expect(find.byType(PinnedQuestsSummary), findsOneWidget);
        expect(
          find.byKey(const Key('land_base-display-settings-button')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('quests-display-settings-button')),
          findsNothing,
        );
        expect(find.byType(ShipPortrait), findsNothing);

        final landBaseCard = tester.widget<LandBaseSummaryCard>(
          find.byType(LandBaseSummaryCard),
        );
        expect(landBaseCard.showLogo, isFalse);
        expect(landBaseCard.showTitle, isTrue);
        expect(landBaseCard.visible, <String>{'bars', 'airPower', 'range'});
        // predictionOnly scope suppresses damage pulse on LandBaseSummaryCard!
        expect(landBaseCard.damagePulseMode, DamagePulseFilter.off);

        // Air power & range chips + relocating slot 2 rendered for Area 6 base 1.
        expect(
          find.byKey(const Key('land-base-air-power-chip-6-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('land-base-range-chip-6-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('land-base-slot-relocating-6-1-2')),
          findsOneWidget,
        );

        // Switch LandBaseSummaryCard to Area 7.
        await tester.tap(find.byKey(const Key('land-base-area-selector-7')));
        await tester.pump();
        expect(find.byKey(const Key('land-base-name-7-1')), findsOneWidget);

        // PinnedQuestsSummary shows projected Bd2 + exact progress 2/5.
        expect(find.textContaining('Bd2'), findsOneWidget);
        expect(find.textContaining('2/5'), findsOneWidget);

        // Clicking quest item navigates directly to Quests workspace targeting 216!
        await tester.tap(find.byKey(const Key('quest-summary-item-216')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('bottom-workspace-quests')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('quest-detail-code-216')), findsOneWidget);

        // Switch to flat minimal style & 488x366 and confirm no overflow.
        harness.syncSettings(
          const SettingsProjection(uiDisplaySize: UiDisplaySize.minimal),
        );
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        await tester.binding.setSurfaceSize(const Size(488, 366));
        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(488, 366),
            now: () => fakeNow,
          ),
        );
        await tester.pump();
        for (final tabKey in const <String>[
          'bottom-tab-expedition',
          'bottom-tab-docks',
          'bottom-tab-baseQuests',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pump();
          expect(tester.takeException(), isNull);
          if (tabKey == 'bottom-tab-docks') {
            expect(
              find.byKey(const Key('construction-summary-slot-1')),
              findsOneWidget,
            );
          }
        }
      },
    );
  });
}

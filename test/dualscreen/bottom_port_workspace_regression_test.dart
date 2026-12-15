import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/settings/fleet_display_options.dart';
import 'package:yahagi_kancolle_browser/src/settings/module_display_settings.dart';

import 'helpers/bottom_component_regression_harness.dart';

GameState _buildPortState(DateTime now) {
  return GameState(
    memberId: 100,
    hasMasterData: true,
    hasPortData: true,
    masterShipTypes: const <int, MasterShipType>{
      2: MasterShipType(id: 2, name: '駆逐艦', equipTypeIds: <int>{1, 14, 43}),
      19: MasterShipType(id: 19, name: '工作艦', equipTypeIds: <int>{31}),
      21: MasterShipType(id: 21, name: '練習巡洋艦', equipTypeIds: <int>{1, 14}),
    },
    masterShips: const <int, MasterShip>{
      99: MasterShip(
        id: 99,
        name: '雪風改',
        shipTypeId: 2,
        sortNo: 20,
        speed: 10,
        maxFuel: 15,
        maxAmmo: 20,
        slotCount: 3,
        equipTypeIds: <int>{1, 14, 43},
        baseAntiSub: 65,
        afterShipId: 656,
        afterLv: 88,
        buildTimeMinutes: 24,
      ),
      656: MasterShip(
        id: 656,
        name: '雪風改二',
        shipTypeId: 2,
        sortNo: 456,
        speed: 10,
        equipTypeIds: <int>{1, 14, 43},
        baseAntiSub: 72,
      ),
      182: MasterShip(
        id: 182,
        name: '明石改',
        shipTypeId: 19,
        sortNo: 187,
        speed: 5,
        slotCount: 4,
        equipTypeIds: <int>{31},
      ),
      900: MasterShip(
        id: 900,
        name: '野埼改',
        shipTypeId: 21,
        sortNo: 499,
        speed: 5,
        slotCount: 3,
        equipTypeIds: <int>{1},
      ),
    },
    masterSlotItems: const <int, MasterSlotItem>{
      1: MasterSlotItem(
        id: 1,
        name: '12.7cm連装砲A型改二',
        sortNo: 294,
        firepower: 2,
        antiAir: 1,
        type: <int>[1, 1, 1, 1, 0],
      ),
      43: MasterSlotItem(
        id: 43,
        name: '応急修理女神',
        sortNo: 43,
        type: <int>[18, 23, 23, 23, 0],
      ),
      86: MasterSlotItem(
        id: 86,
        name: '艦艇修理施設',
        sortNo: 86,
        type: <int>[20, 31, 31, 31, 0],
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
      501: OwnedSlotItem(instanceId: 501, masterSlotItemId: 1, level: 4),
      502: OwnedSlotItem(instanceId: 502, masterSlotItemId: 43),
      503: OwnedSlotItem(instanceId: 503, masterSlotItemId: 86),
    },
    ships: const <int, OwnedShip>{
      10: OwnedShip(
        id: 10,
        masterId: 99,
        level: 75,
        currentHp: 18,
        maxHp: 32,
        condition: 49,
        currentFuel: 15,
        currentAmmo: 20,
        firepower: 50,
        torpedo: 80,
        antiAir: 50,
        armor: 45,
        luck: 60,
        antiSub: 65,
        lineOfSight: 40,
        evasion: 80,
        slotIds: <int>[501, -1, -1],
        extraSlotId: 502,
        repairDurationMilliseconds: 1800000,
      ),
      20: OwnedShip(
        id: 20,
        masterId: 182,
        level: 65,
        currentHp: 45,
        maxHp: 45,
        condition: 49,
        slotIds: <int>[503, 503, -1, -1],
      ),
      30: OwnedShip(
        id: 30,
        masterId: 900,
        level: 60,
        currentHp: 35,
        maxHp: 35,
        condition: 49,
      ),
    },
    fleets: <Fleet>[
      const Fleet(id: 1, name: '水雷戦隊', shipIds: <int>[10]),
      Fleet(
        id: 2,
        name: '工作・遠征隊',
        shipIds: const <int>[20, 10],
        mission: FleetMission(
          state: 1,
          missionId: 5,
          completionTime: now.add(const Duration(minutes: 45)),
        ),
      ),
      const Fleet(id: 3, name: '給糧艦隊', shipIds: <int>[30, 10]),
    ],
    repairDocks: <RepairDock>[
      RepairDock(
        id: 1,
        state: 1,
        shipId: 10,
        completionTime: now.add(const Duration(minutes: 15)),
        fuelCost: 30,
        steelCost: 60,
      ),
    ],
    constructionDocks: <ConstructionDock>[
      ConstructionDock(
        id: 1,
        state: 2,
        createdShipMasterId: 99,
        completionTime: now.add(const Duration(minutes: 12)),
        fuel: 30,
        ammunition: 30,
        steel: 30,
        bauxite: 30,
      ),
    ],
  );
}

void main() {
  group('Bottom Port Workspace (FleetInformationCenter) regression', () {
    testWidgets(
      'exercises Port Fleet (remodel, expansion slot, live sync), Expedition check, Repair (dock/anchorage/nosaki), and Construction/Development/Improvement',
      (tester) async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final fakeNow = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        await tester.runAsync(() => harness.store.initializeBundledCatalogs());
        harness.syncMasterAndAccount(
          _buildPortState(fakeNow),
          anchorageRepairStartedAt: fakeNow.subtract(
            const Duration(minutes: 8),
          ),
          nosakiSparkleStartedAt: fakeNow.subtract(const Duration(minutes: 3)),
        );
        harness.syncSettings(
          const SettingsProjection(
            repairFleetSelectorLabelMode: FleetSelectorLabelMode.number,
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

        // Enter Port workspace.
        await tester.tap(find.byKey(const Key('bottom-rail-port')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('fleet-roster-panel')), findsOneWidget);
        expect(find.byKey(const Key('fleet-focus-panel')), findsOneWidget);
        expect(find.byKey(const Key('fleet-detail-panel')), findsOneWidget);

        // Focus panel shows remodel target (雪風改二 Lv.88) via projected afterShipId/afterLv.
        expect(find.textContaining('雪風改二'), findsWidgets);
        // Equipment list renders both normal slot and expansion slot gear.
        expect(
          find.byKey(const Key('fleet-equipment-row-10-0')),
          findsOneWidget,
        );
        expect(find.textContaining('12.7cm連装砲A型改二'), findsWidgets);
        expect(find.textContaining('応急修理女神'), findsWidgets);

        // Dynamic fleet switching in Port -> Fleet across fleets 2 and 3, then back to 1.
        await tester.tap(find.byKey(const Key('bottom-port-fleet-2')));
        await tester.pump();
        expect(find.textContaining('明石改'), findsWidgets);
        await tester.tap(find.byKey(const Key('bottom-port-fleet-3')));
        await tester.pump();
        expect(find.textContaining('野埼改'), findsWidgets);
        await tester.tap(find.byKey(const Key('bottom-port-fleet-1')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Live wire account update refreshes focus ship level immediately.
        final baseState = _buildPortState(fakeNow);
        harness.syncAccount(
          baseState.copyWith(
            ships: <int, OwnedShip>{
              ...baseState.ships,
              10: const OwnedShip(
                id: 10,
                masterId: 99,
                level: 88,
                currentHp: 18,
                maxHp: 32,
                condition: 49,
                currentFuel: 15,
                currentAmmo: 20,
                firepower: 50,
                torpedo: 80,
                antiAir: 50,
                armor: 45,
                luck: 60,
                antiSub: 65,
                lineOfSight: 40,
                evasion: 80,
                slotIds: <int>[501, -1, -1],
                extraSlotId: 502,
                repairDurationMilliseconds: 1800000,
              ),
            },
          ),
        );
        await tester.pump();
        expect(find.textContaining('Lv. 88'), findsWidgets);

        // Port -> Expedition: Summary & Check modes.
        await tester.tap(find.byKey(const Key('bottom-port-tab-expedition')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('海上護衛任務'), findsWidgets);

        await tester.tap(find.byKey(const Key('bottom-port-exp-mode-check')));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Port -> Repair: Dock, Anchorage (with elapsed timer & rows), and Nosaki (with elapsed timer & rows).
        expect(
          repairFleetSelectorLabelModeSetting,
          FleetSelectorLabelMode.number,
        );
        await tester.tap(find.byKey(const Key('bottom-port-tab-repair')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('bottom-port-repair-dock')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('repair-dock-row-1')), findsOneWidget);
        expect(find.byKey(const Key('repair-progress-1')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bottom-port-repair-anchorage')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('anchorage-repair-table')), findsOneWidget);
        expect(
          find.byKey(const Key('anchorage-summary-elapsed')),
          findsOneWidget,
        );
        // Fleet 2 has Akashi flagship + 雪風改 (damaged), so anchorage rows mount!
        await tester.tap(find.byKey(const Key('fleet-button-2')));
        await tester.pump();
        expect(find.byKey(const Key('anchorage-repair-row-1')), findsOneWidget);
        expect(find.byKey(const Key('anchorage-repair-row-2')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bottom-port-repair-nosaki')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('nosaki-sparkle-table')), findsOneWidget);
        expect(find.byKey(const Key('nosaki-summary-elapsed')), findsOneWidget);
        await tester.tap(find.byKey(const Key('fleet-button-3')));
        await tester.pump();
        expect(find.byKey(const Key('nosaki-sparkle-row-1')), findsOneWidget);
        expect(find.byKey(const Key('nosaki-sparkle-row-2')), findsOneWidget);
        expect(find.text('给粮舰'), findsWidgets);

        // Port -> Construction / Development (calculator & formula) / Improvement.
        await tester.tap(find.byKey(const Key('bottom-port-tab-construction')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('construction-dock-row-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('construction-progress-1')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('bottom-port-con-dev')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('development-command-card')),
          findsOneWidget,
        );
        final l10n = lookupAppLocalizations(const Locale('zh'));
        await tester.tap(find.text(l10n.developmentFormula));
        await tester.pump();
        expect(
          find.byKey(const Key('development-formula-body')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('bottom-port-con-imp')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(harness.store.improvementPlannerController, isNotNull);
        expect(
          find.byKey(const Key('improvement-planner-table')),
          findsOneWidget,
        );
        final favStars = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'improvement-favorite-',
              ),
        );
        expect(favStars, findsWidgets);
        await tester.tap(favStars.first);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Narrow 488x366 with boldText: true must switch Port tabs without overflow.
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
        await tester.tap(find.byKey(const Key('bottom-rail-port')));
        await tester.pump();
        for (final keyName in const <String>[
          'bottom-port-tab-expedition',
          'bottom-port-tab-repair',
          'bottom-port-repair-anchorage',
          'bottom-port-repair-nosaki',
          'bottom-port-tab-construction',
        ]) {
          await tester.tap(find.byKey(Key(keyName)));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

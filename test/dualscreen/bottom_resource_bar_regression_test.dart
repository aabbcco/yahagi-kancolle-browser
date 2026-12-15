import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/fleet/resource_grid.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/settings/header_resource_settings.dart';

import 'helpers/bottom_component_regression_harness.dart';

void main() {
  group('Bottom CompactResourceBar wire-fidelity regression', () {
    testWidgets(
      'displays 8 core resources, ship/equipment capacity overrides, senka, furniture coin/box toggles, and live timers over wire',
      (tester) async {
        var fakeNow = DateTime.utc(2026, 5, 1, 10, 5, 30);
        final anchorStart = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final nosakiStart = DateTime.utc(2026, 5, 1, 9, 50, 0);

        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        const state = GameState(
          memberId: 100,
          hasPortData: true,
          hasUseItemData: true,
          hasFurnitureCoinData: true,
          furnitureCoins: 183854,
          useItems: <int, int>{10: 12, 11: 7, 12: 3},
          maxShipCount: 200,
          maxEquipmentCount: 900,
          ships: <int, OwnedShip>{
            1: OwnedShip(
              id: 1,
              masterId: 182,
              level: 99,
              currentHp: 45,
              maxHp: 45,
            ),
            2: OwnedShip(
              id: 2,
              masterId: 1,
              level: 80,
              currentHp: 20,
              maxHp: 40,
            ),
          },
          slotItems: <int, OwnedSlotItem>{
            10: OwnedSlotItem(instanceId: 10, masterSlotItemId: 1),
            11: OwnedSlotItem(instanceId: 11, masterSlotItemId: 42),
          },
          resources: <GameResourceType, int>{
            GameResourceType.fuel: 31111,
            GameResourceType.ammunition: 32222,
            GameResourceType.steel: 33333,
            GameResourceType.bauxite: 34444,
            GameResourceType.instantBuild: 121,
            GameResourceType.instantRepair: 232,
            GameResourceType.developmentMaterial: 343,
            GameResourceType.improvementMaterial: 45,
          },
          fleets: <Fleet>[
            Fleet(id: 1, name: '一水戦', shipIds: <int>[1, 2]),
          ],
          masterShips: <int, MasterShip>{
            1: MasterShip(id: 1, name: '矢矧改二乙', shipTypeId: 3),
            182: MasterShip(id: 182, name: '明石改', shipTypeId: 19, slotCount: 4),
          },
          masterShipTypes: <int, MasterShipType>{
            3: MasterShipType(id: 3, name: '軽巡洋艦'),
            19: MasterShipType(id: 19, name: '工作艦'),
          },
        );

        harness.syncMasterAndAccount(
          state,
          anchorageRepairStartedAt: anchorStart,
          nosakiSparkleStartedAt: nosakiStart,
          senka: 412.5,
          rank: 12,
        );
        harness.syncSettings(
          const SettingsProjection(
            visibleHeaderResourceIds: <String>[
              'material-1',
              'material-2',
              'material-3',
              'material-4',
              'material-5',
              'material-6',
              'material-7',
              'material-8',
              headerFurnitureCoinId,
              'useitem-10',
              headerSenkaId,
              headerAnchorageTimerId,
              headerNosakiTimerId,
              headerShipCapacityId,
              headerEquipmentCapacityId,
              headerFrameRefreshId,
              headerGameRefreshId,
            ],
            headerResourceOrder: <String>[
              'material-1',
              'material-2',
              'material-3',
              'material-4',
              'material-5',
              'material-6',
              'material-7',
              'material-8',
              headerFurnitureCoinId,
              'useitem-10',
              headerSenkaId,
              headerAnchorageTimerId,
              headerNosakiTimerId,
              headerShipCapacityId,
              headerEquipmentCapacityId,
              headerFrameRefreshId,
              headerGameRefreshId,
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

        expect(tester.takeException(), isNull);
        final bar = find.byKey(const Key('bottom-resource-bar'));
        expect(bar, findsOneWidget);

        // headerGameRefreshId is stripped on the bottom screen; frame refresh stays.
        expect(
          find.byKey(const Key('header-resource-$headerGameRefreshId')),
          findsNothing,
        );

        // Scroll horizontally through the resource strip to inspect all items.
        final list = find.descendant(
          of: bar,
          matching: find.byKey(const Key('header-resource-list')),
        );
        expect(find.text('31111'), findsOneWidget);
        expect(find.text('32222'), findsOneWidget);

        await tester.drag(list, const Offset(-450, 0));
        await tester.pumpAndSettle();
        expect(find.text('183854'), findsOneWidget);

        // Furniture coin toggles theoretical box sum (183854 + 12*200 + 7*400 + 3*700 = 191154).
        await tester.tap(
          find.byKey(const Key('header-resource-$headerFurnitureCoinId')),
        );
        await tester.pump();
        expect(find.text('≈191154'), findsOneWidget);

        // Furniture box toggles coin equivalent (12 * 200 = 2400币).
        await tester.tap(find.byKey(const Key('header-resource-useitem-10')));
        await tester.pump();
        expect(find.text('2400币'), findsOneWidget);

        await tester.drag(list, const Offset(-350, 0));
        await tester.pumpAndSettle();

        // Anchorage timer (00:05:30) and Nosaki timer (00:15:30), plus capacity (2 / 200, 1 / 900).
        expect(find.textContaining('00:05:30'), findsOneWidget);
        expect(find.textContaining('00:15:30'), findsOneWidget);

        await tester.drag(list, const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(find.textContaining('2 / 200'), findsOneWidget);
        expect(find.textContaining('1 / 900'), findsOneWidget);

        // Advance clock by 5 seconds and confirm SecondTickScope updates elapsed timers upward.
        fakeNow = fakeNow.add(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 1));
        await tester.drag(list, const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(find.textContaining('00:05:35'), findsOneWidget);
        expect(find.textContaining('00:15:35'), findsOneWidget);

        // Reveal ship capacity to verify long-press edit guard, then frame refresh.
        await tester.drag(list, const Offset(-300, 0));
        await tester.pumpAndSettle();
        await tester.longPress(
          find.byKey(const Key('header-resource-$headerShipCapacityId')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('header-resource-edit-mode')),
          findsNothing,
        );

        // Reveal and tap headerFrameRefresh to dispatch reloadGameFrame command.
        await tester.drag(list, const Offset(-250, 0));
        await tester.pumpAndSettle();
        final frameRefresh = find.byKey(
          const Key('header-resource-$headerFrameRefreshId'),
        );
        expect(frameRefresh, findsOneWidget);
        await tester.tap(frameRefresh);
        await tester.pumpAndSettle();
        expect(harness.reloadedCount, 1);
      },
    );

    testWidgets(
      'handles uncaptured furniture coin dash, idle timers, custom ordering, minimal flat style, and 488x366 compact layout',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        const uncapturedState = GameState(
          memberId: 100,
          hasPortData: true,
          hasFurnitureCoinData: false,
          hasUseItemData: false,
          maxShipCount: 100,
          maxEquipmentCount: 500,
          fleets: <Fleet>[Fleet(id: 1, name: '一水戦')],
          masterShips: <int, MasterShip>{
            1: MasterShip(id: 1, name: '矢矧', shipTypeId: 3),
          },
        );
        harness.syncMasterAndAccount(uncapturedState);
        harness.syncSettings(
          const SettingsProjection(
            uiDisplaySize: UiDisplaySize.minimal,
            visibleHeaderResourceIds: <String>[
              headerSenkaId,
              headerFurnitureCoinId,
              headerAnchorageTimerId,
              headerNosakiTimerId,
              'material-1',
            ],
            headerResourceOrder: <String>[
              headerSenkaId,
              headerFurnitureCoinId,
              headerAnchorageTimerId,
              headerNosakiTimerId,
              'material-1',
            ],
          ),
        );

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
        expect(tester.takeException(), isNull);

        final coin = find.byKey(
          const Key('header-resource-$headerFurnitureCoinId'),
        );
        final anchorage = find.byKey(
          const Key('header-resource-$headerAnchorageTimerId'),
        );
        final nosaki = find.byKey(
          const Key('header-resource-$headerNosakiTimerId'),
        );
        final senka = find.byKey(const Key('header-resource-$headerSenkaId'));

        expect(coin, findsOneWidget);
        expect(
          find.descendant(of: coin, matching: find.text('—')),
          findsOneWidget,
        );
        expect(anchorage, findsOneWidget);
        expect(
          find.descendant(
            of: anchorage,
            matching: find.textContaining('--:--:--'),
          ),
          findsOneWidget,
        );
        expect(nosaki, findsOneWidget);
        expect(
          find.descendant(
            of: nosaki,
            matching: find.textContaining('--:--:--'),
          ),
          findsOneWidget,
        );
        // Custom order puts senka before furniture coin.
        expect(
          tester.getTopLeft(senka).dx,
          lessThan(tester.getTopLeft(coin).dx),
        );

        // Verify CompactResourceBar invariant props from workspace.
        final widgetBar = tester.widget<CompactResourceBar>(
          find.byKey(const Key('bottom-resource-bar')),
        );
        expect(widgetBar.allowEdit, isFalse);
        expect(widgetBar.flatStyle, isTrue);
        expect(widgetBar.settingsController, isNull);
      },
    );
  });
}

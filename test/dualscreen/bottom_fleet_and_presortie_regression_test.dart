import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/fleet/fleet_ship_status_capsule.dart';
import 'package:yahagi_kancolle_browser/src/fleet/fleet_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/pre_sortie_check_summary.dart';
import 'package:yahagi_kancolle_browser/src/fleet/ship_portrait.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_status_effect_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/fleet_display_options.dart';
import 'package:yahagi_kancolle_browser/src/settings/ui_display_size.dart';

import 'helpers/bottom_component_regression_harness.dart';

GameState _buildFleetAndWarningState({
  bool heavyDamage = true,
  bool lowSupply = true,
  bool lowMorale = true,
  bool missingEquip = true,
}) {
  return GameState(
    memberId: 100,
    hasMasterData: true,
    hasPortData: true,
    masterShipTypes: const <int, MasterShipType>{
      2: MasterShipType(id: 2, name: '駆逐艦'),
      3: MasterShipType(id: 3, name: '軽巡洋艦'),
    },
    masterShips: const <int, MasterShip>{
      1: MasterShip(
        id: 1,
        name: '夕張改二特',
        shipTypeId: 3,
        maxFuel: 30,
        maxAmmo: 40,
        slotCount: 3,
      ),
      2: MasterShip(
        id: 2,
        name: '雪風改二',
        shipTypeId: 2,
        maxFuel: 15,
        maxAmmo: 20,
        slotCount: 2,
        portraitFileName: '0020_card.png',
        portraitVersion: '1',
      ),
    },
    masterSlotItems: const <int, MasterSlotItem>{
      1: MasterSlotItem(id: 1, name: '15.2cm連装砲改', type: <int>[1, 1, 2, 2, 0]),
    },
    slotItems: const <int, OwnedSlotItem>{
      501: OwnedSlotItem(instanceId: 501, masterSlotItemId: 1),
    },
    ships: <int, OwnedShip>{
      10: OwnedShip(
        id: 10,
        masterId: 1,
        level: 99,
        currentHp: heavyDamage ? 6 : 40,
        maxHp: 40,
        condition: lowMorale ? 25 : 49,
        currentFuel: lowSupply ? 10 : 30,
        currentAmmo: lowSupply ? 15 : 40,
        slotIds: missingEquip
            ? const <int>[501, -1, -1]
            : const <int>[501, 501, 501],
        extraSlotId: 0,
      ),
      20: OwnedShip(
        id: 20,
        masterId: 2,
        level: 88,
        currentHp: 32,
        maxHp: 32,
        condition: 53,
        currentFuel: 15,
        currentAmmo: 20,
        slotIds: const <int>[501, 501],
        extraSlotId: missingEquip ? -1 : 501,
      ),
    },
    fleets: const <Fleet>[
      Fleet(id: 1, name: '第一艦隊', shipIds: <int>[10]),
      Fleet(id: 2, name: '第二艦隊', shipIds: <int>[20]),
    ],
    memberMapInfos: const <int, MemberMapInfo>{
      55: MemberMapInfo(
        id: 55,
        mapAreaId: 5,
        mapNo: 5,
        name: 'サーモン海域北方',
        cleared: false,
        defeatCount: 2,
        requiredDefeatCount: 5,
      ),
    },
  );
}

void main() {
  group('Bottom FleetSummaryCard & PreSortieCheckSummary regression', () {
    testWidgets(
      'switches fleets, syncs FleetDisplayFields & ShipTypeLabelMode & moduleShowLogo/Title, strips portraits, and scopes battle status effects',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(_buildFleetAndWarningState());
        harness.syncSettings(
          const SettingsProjection(
            fleetDisplayFields: <String>{
              'portrait', // Must be stripped by SettingsProjection & BottomWorkspace
              'level',
              'type',
              'hp',
              'morale',
              'fuel',
              'ammo',
            },
            fleetShipTypeLabelMode: FleetShipTypeLabelMode.abbreviation,
            moduleShowLogo: <String, bool>{'fleet': false},
            moduleShowName: <String, bool>{'fleet': true},
            battleStatusEffects: BattleStatusEffectSettings(
              displayScope: BattleEffectDisplayScope.predictionOnly,
              damagePulseFilter: DamagePulseFilter.all,
              moraleSparkleMode: MoraleSparkleMode.blinking,
            ),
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
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(FleetSummaryCard), findsOneWidget);
        // Portraits and display settings gear are always disabled on bottom screen.
        expect(find.byType(ShipPortrait), findsNothing);
        expect(
          find.byKey(const Key('fleet-display-settings-button')),
          findsNothing,
        );

        final fleetCard = tester.widget<FleetSummaryCard>(
          find.byType(FleetSummaryCard),
        );
        expect(fleetCard.showLogo, isFalse);
        expect(fleetCard.showTitle, isTrue);
        expect(
          fleetCard.shipTypeLabelMode,
          FleetShipTypeLabelMode.abbreviation,
        );
        expect(fleetCard.visible.contains('portrait'), isFalse);
        // predictionOnly scope suppresses damage pulse & morale sparkle on FleetSummaryCard.
        expect(fleetCard.damagePulseFilter, DamagePulseFilter.off);
        expect(fleetCard.moraleSparkleMode, MoraleSparkleMode.off);

        expect(find.text('夕張改二特'), findsOneWidget);
        expect(find.text('CL'), findsOneWidget);

        // Switch to Fleet 2 and confirm ship updates to DD 雪風改二.
        await tester.tap(find.byKey(const Key('fleet-summary-selector-2')));
        await tester.pump();
        expect(find.text('雪風改二'), findsOneWidget);
        expect(find.text('DD'), findsOneWidget);

        // Re-enable scope=all and verify localized ship type name + effects active.
        harness.syncSettings(
          const SettingsProjection(
            fleetDisplayFields: <String>{'level', 'hp', 'morale'},
            fleetShipTypeLabelMode: FleetShipTypeLabelMode.localizedName,
            moduleShowLogo: <String, bool>{'fleet': true},
            battleStatusEffects: BattleStatusEffectSettings(
              displayScope: BattleEffectDisplayScope.all,
              damagePulseFilter: DamagePulseFilter.heavyOnly,
              moraleSparkleMode: MoraleSparkleMode.steady,
            ),
          ),
        );
        await tester.pump();

        final updatedCard = tester.widget<FleetSummaryCard>(
          find.byType(FleetSummaryCard),
        );
        expect(updatedCard.showLogo, isTrue);
        expect(updatedCard.damagePulseFilter, DamagePulseFilter.heavyOnly);
        expect(updatedCard.moraleSparkleMode, MoraleSparkleMode.steady);

        // Clicking a ship opens the Port workspace with that fleet selected.
        await tester.tap(find.byType(FleetShipStatusCapsule).first);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);
        expect(find.textContaining('雪風改二'), findsWidgets);
      },
    );

    testWidgets(
      'PreSortieCheckSummary shows damage, supply, fatigue, equipment, and map gauges over wire and navigates to Port',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(_buildFleetAndWarningState());

        await tester.binding.setSurfaceSize(const Size(640, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('pre_sortie-display-settings-button')),
          findsNothing,
        );

        // All warning pills appear for fleet 1 and fleet 2 extra slot.
        expect(
          find.byKey(const Key('pre-sortie-warning-1-critical')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pre-sortie-warning-1-supply')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pre-sortie-warning-1-fatigue')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pre-sortie-warning-1-main-equipment')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pre-sortie-warning-2-extra-equipment')),
          findsOneWidget,
        );

        // Switch PreSortieCheckSummary to map gauge mode and verify projected 5-5 EO gauge.
        await tester.tap(find.byKey(const Key('sortie-check-mode-maps')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('map-gauge-row-5-5')), findsOneWidget);

        // Switch back to ship check mode and tap critical warning -> opens Port fleet 1.
        await tester.tap(find.byKey(const Key('sortie-check-mode-ships')));
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('pre-sortie-warning-1-critical')),
        );
        await tester.pump();
        expect(find.byKey(const Key('bottom-workspace-port')), findsOneWidget);
        expect(find.textContaining('夕張改二特'), findsWidgets);

        // Return to dashboard and verify clearing all issues removes warning pills.
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        harness.syncAccount(
          _buildFleetAndWarningState(
            heavyDamage: false,
            lowSupply: false,
            lowMorale: false,
            missingEquip: false,
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('pre-sortie-warning-1-critical')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'flat minimal style at 488x366 renders fleet and pre-sortie cards cleanly without overflow',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(_buildFleetAndWarningState());
        harness.syncSettings(
          const SettingsProjection(uiDisplaySize: UiDisplaySize.minimal),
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
        expect(find.byType(FleetSummaryCard), findsOneWidget);
        expect(find.byType(PreSortieCheckSummary), findsOneWidget);
        expect(find.byType(ShipPortrait), findsNothing);
      },
    );
  });
}

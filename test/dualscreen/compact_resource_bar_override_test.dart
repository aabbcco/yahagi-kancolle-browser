import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/fleet/resource_grid.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/settings/header_resource_settings.dart';

void main() {
  testWidgets(
    'CompactResourceBar respects capacity/visible/order overrides and disables long-press editing when allowEdit is false',
    (tester) async {
      const partialState = GameState(
        hasPortData: true,
        maxShipCount: 200,
        maxEquipmentCount: 900,
        ships: <int, OwnedShip>{1: OwnedShip(id: 1, masterId: 1, level: 1)},
        slotItems: <int, OwnedSlotItem>{},
        resources: <GameResourceType, int>{
          GameResourceType.fuel: 12345,
          GameResourceType.ammunition: 6789,
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: SecondTickScope(
            child: Scaffold(
              body: CompactResourceBar(
                state: partialState,
                settingsController: null,
                allowEdit: false,
                shipCountOverride: 155,
                equipmentCapacityUsedOverride: 712,
                visibleItemIds: const <String>[
                  'material-1',
                  headerShipCapacityId,
                  headerEquipmentCapacityId,
                ],
                itemOrder: const <String>[
                  'material-1',
                  headerShipCapacityId,
                  headerEquipmentCapacityId,
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('155 / 200'), findsOneWidget);
      expect(find.textContaining('712 / 900'), findsOneWidget);
      expect(
        find.byKey(Key('header-resource-$headerShipCapacityId')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('header-resource-material-2')), findsNothing);

      // Long press must NOT enter edit mode when allowEdit is false.
      await tester.longPress(
        find.byKey(const Key('header-resource-material-1')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('header-resource-edit-mode')), findsNothing);
    },
  );
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_controller.dart';
import 'package:yahagi_kancolle_browser/src/battle/fcd_map_dataset.dart';
import 'package:yahagi_kancolle_browser/src/battle/formation_memory.dart';
import 'package:yahagi_kancolle_browser/src/battle/live_battle_card.dart';
import 'package:yahagi_kancolle_browser/src/battle/official_enemy_preview.dart';
import 'package:yahagi_kancolle_browser/src/battle/prediction/battle_prediction_engine.dart';
import 'package:yahagi_kancolle_browser/src/battle/prediction/battle_prediction_executor.dart';
import 'package:yahagi_kancolle_browser/src/battle/sortie_map_section.dart';
import 'package:yahagi_kancolle_browser/src/bridge/captured_api_event.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_battle_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_publisher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/fleet/ship_portrait.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state_controller.dart';
import 'package:yahagi_kancolle_browser/src/localization/game_name_localizations.dart';
import 'package:yahagi_kancolle_browser/src/performance/frame_notification_coalescer.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_prediction_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/ui_display_size.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_palette.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_theme.dart';

import '../fixtures/kcsapi_fixtures.dart';

class _LoopbackDualScreenTransport implements DualScreenMessageTransport {
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async {
    final handler = _handler;
    if (handler != null) {
      return handler(payload);
    }
    return null;
  }

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

class _InlinePredictionExecutor implements BattlePredictionExecutor {
  const _InlinePredictionExecutor();

  @override
  Future<BattlePredictionAppendResult> append({
    required BattlePredictionEngine engine,
    required String path,
    required Map<String, Object?> data,
  }) async =>
      (engine: engine, prediction: engine.append(path: path, data: data));
}

CapturedApiEvent _navigation25(
  int routeId,
  int sequence, {
  bool start = false,
  bool preview = false,
}) => kcsapiEvent(
  '/kcsapi/api_req_map/${start ? 'start' : 'next'}',
  <String, Object?>{
    'api_maparea_id': 2,
    'api_mapinfo_no': 5,
    'api_no': routeId,
    if (start) 'api_from_no': 0,
    'api_bosscell_no': 15,
    'api_event_id': routeId == 9 ? 1 : 4,
    'api_event_kind': 1,
    if (preview)
      'api_e_deck_info': <Object?>[
        <String, Object?>{
          'api_ship_ids': <int>[101, 102],
          'api_deck_type': 0,
        },
      ],
  },
  sequence: sequence,
  requestParams: start
      ? <String, Object?>{
          'api_maparea_id': '2',
          'api_mapinfo_no': '5',
          'api_deck_id': '1',
        }
      : const <String, Object?>{},
);

Widget _wrapWorkspace(Widget child, Size size) {
  return MediaQuery(
    data: MediaQueryData(size: size, boldText: true),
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
  TestWidgetsFlutterBinding.ensureInitialized();
  late FcdMapDataset dataset;

  setUpAll(() async {
    dataset = FcdMapDataset.parse(
      await rootBundle.loadString('assets/data/fcd/map.json'),
    );
  });

  group('BottomBattle end-to-end publisher -> BottomWorkspace regressions', () {
    testWidgets(
      'full sortie lifecycle propagates live from BottomStatePublisher to BottomWorkspace at 640x480 and 488x366',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final battlePredictionSettings =
            await BattlePredictionSettingsController.load(
              MemoryBattlePredictionSettingsStore(),
            );
        final formationMemory = await FormationMemoryController.load(
          MemoryFormationMemoryStore(<String, int>{'2-5-3': 5}),
        );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final gameStateController = GameStateController(
          captureNotifications: FrameNotificationCoalescer(
            scheduleFrame: scheduleMicrotask,
          ),
        );
        final battleController = BattleController(
          gameState: () => gameStateController.state,
          nodeLabelResolver: dataset,
          formationMemory: formationMemory,
          predictionExecutor: const _InlinePredictionExecutor(),
          captureNotifications: FrameNotificationCoalescer(
            scheduleFrame: scheduleMicrotask,
          ),
        );
        final stateTransport = _LoopbackDualScreenTransport();
        final cmdTransport = _LoopbackDualScreenTransport();
        final store = BottomStateStore(stateTransport: stateTransport);
        final client = BottomCommandClient(transport: cmdTransport);
        final publisher = BottomStatePublisher(
          transport: stateTransport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          battlePredictionSettingsController: battlePredictionSettings,
          battleController: battleController,
          alwaysSendInTests: true,
          useBackgroundIsolateForMaster: false,
          throttleDuration: const Duration(milliseconds: 20),
          now: () => tester.binding.clock.now(),
          isPredictionConfirmed: () => battleController.isPredictionConfirmed,
        );
        addTearDown(() {
          publisher.dispose();
          client.dispose();
          store.dispose();
          battleController.dispose();
          gameStateController.dispose();
          dualScreenController.dispose();
          formationMemory.dispose();
          battlePredictionSettings.dispose();
          safetySettings.dispose();
          layoutSettings.dispose();
        });

        Future<void> dispatch(CapturedApiEvent event) async {
          gameStateController.accept(event);
          await gameStateController.idle;
          battleController.accept(event);
          await battleController.idle;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump();
        }

        publisher.notifySettingsChanged();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWorkspace(
            BottomWorkspace(store: store, commandClient: client),
            const Size(640, 480),
          ),
        );
        await tester.pump();

        await dispatch(start2Event);
        await dispatch(portEvent);
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomBattleCard), findsOneWidget);
        expect(find.byType(LiveBattleCard), findsOneWidget);
        expect(find.byKey(const Key('battle-idle-content')), findsOneWidget);
        expect(find.byType(SortieMapSection), findsNothing);

        // 1. Sortie start -> navigation stage with minimap, preview (no portraits), last formation.
        await dispatch(_navigation25(3, 100, start: true, preview: true));
        expect(tester.takeException(), isNull);
        expect(find.byType(SortieMapSection), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);
        expect(find.byType(OfficialEnemyPreview), findsOneWidget);
        expect(find.byType(ShipPortrait), findsNothing);
        expect(
          find.byKey(const Key('battle-last-formation-pill')),
          findsOneWidget,
        );
        expect(find.text('上次：单横阵'), findsOneWidget);
        expect(
          find.byKey(const Key('navigation-friendly-fleets')),
          findsOneWidget,
        );

        // 2. Next nodes -> minimap updates live to node I; fold minimap & switch compact.
        await dispatch(_navigation25(5, 101));
        await dispatch(_navigation25(9, 102));
        expect(
          find.descendant(
            of: find.byKey(const Key('sortie-map-section')),
            matching: find.textContaining('I'),
          ),
          findsWidgets,
        );

        Future<void> tapVisible(Finder finder) async {
          await tester.pump(const Duration(milliseconds: 200));
          await Scrollable.ensureVisible(
            tester.element(finder),
            alignment: 0.5,
          );
          await tester.pump();
          await tester.tap(finder);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }

        await tapVisible(find.byKey(const Key('battle-mode-compact')));
        await tapVisible(find.byKey(const Key('sortie-map-toggle')));
        expect(find.byKey(const Key('compact-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-body')), findsNothing);

        // Switch away to Port and back -> compact mode and folded minimap persist.
        await tester.tap(find.byKey(const Key('bottom-rail-port')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-rail-dashboard')));
        await tester.pump();
        expect(find.byKey(const Key('compact-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-body')), findsNothing);

        // Re-expand minimap & switch back to detailed mode.
        await tapVisible(find.byKey(const Key('sortie-map-toggle')));
        await tapVisible(find.byKey(const Key('battle-mode-detailed')));

        // 3. Battle forecast -> open ship details popover on bottom screen.
        await dispatch(dayBattleEvent);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('battle-rank-badge')), findsOneWidget);
        expect(find.text('A'), findsOneWidget);
        await tapVisible(
          find
              .ancestor(
                of: find.byKey(const Key('battle-ship-friend-0')),
                matching: find.byType(InkWell),
              )
              .first,
        );
        expect(
          find.byKey(const Key('battle-ship-details-popover')),
          findsOneWidget,
        );
        await tapVisible(find.byKey(const Key('battle-ship-details-close')));
        expect(
          find.byKey(const Key('battle-ship-details-popover')),
          findsNothing,
        );

        // 4. Battle result -> confirmed state, drop & reward pills.
        await dispatch(battleResultEvent);
        expect(tester.takeException(), isNull);
        expect(find.text('已确认'), findsOneWidget);
        expect(find.text('掉落：吹雪'), findsOneWidget);
        expect(find.text('家具コイン ×1'), findsOneWidget);

        // Switch to 488x366 compact bottom workspace and verify Battle tab.
        await tester.binding.setSurfaceSize(const Size(488, 366));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _wrapWorkspace(
            BottomWorkspace(store: store, commandClient: client),
            const Size(488, 366),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-tab-battle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('detailed-battle-panel')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);

        // 5. Return to port -> idle state, minimap removed.
        final portData =
            (jsonDecode(portEvent.responseBody) as Map)['api_data'];
        await dispatch(
          kcsapiEvent('/kcsapi/api_port/port', portData, sequence: 200),
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('battle-idle-content')), findsOneWidget);
        expect(find.byType(SortieMapSection), findsNothing);
      },
    );

    testWidgets(
      'live settings synchronization and mid-sortie GameState fallback propagate to BottomWorkspace',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final battlePredictionSettings =
            await BattlePredictionSettingsController.load(
              MemoryBattlePredictionSettingsStore(),
            );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final gameStateController = GameStateController(
          captureNotifications: FrameNotificationCoalescer(
            scheduleFrame: scheduleMicrotask,
          ),
        );
        final battleController = BattleController(
          gameState: () => gameStateController.state,
          nodeLabelResolver: dataset,
          predictionExecutor: const _InlinePredictionExecutor(),
          captureNotifications: FrameNotificationCoalescer(
            scheduleFrame: scheduleMicrotask,
          ),
        );
        final stateTransport = _LoopbackDualScreenTransport();
        final cmdTransport = _LoopbackDualScreenTransport();
        final store = BottomStateStore(stateTransport: stateTransport);
        final client = BottomCommandClient(transport: cmdTransport);
        final publisher = BottomStatePublisher(
          transport: stateTransport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          battlePredictionSettingsController: battlePredictionSettings,
          battleController: battleController,
          alwaysSendInTests: true,
          useBackgroundIsolateForMaster: false,
          throttleDuration: const Duration(milliseconds: 20),
          now: () => tester.binding.clock.now(),
        );
        addTearDown(() {
          publisher.dispose();
          client.dispose();
          store.dispose();
          battleController.dispose();
          gameStateController.dispose();
          dualScreenController.dispose();
          battlePredictionSettings.dispose();
          safetySettings.dispose();
          layoutSettings.dispose();
        });

        publisher.notifySettingsChanged();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        gameStateController.accept(start2Event);
        gameStateController.accept(portEvent);
        await gameStateController.idle;

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWorkspace(
            BottomWorkspace(store: store, commandClient: client),
            const Size(640, 480),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        // Simulate mid-sortie attachment: ONLY GameStateController receives the
        // map start event while BattleController.current remains null.
        gameStateController.accept(_navigation25(3, 100, start: true));
        await gameStateController.idle;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('battle-idle-content')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-section')), findsOneWidget);
        expect(find.byKey(const Key('sortie-map-canvas')), findsOneWidget);

        // Hide sortieMap live via LayoutSettingsController.
        await layoutSettings.setModuleDisplayFields('battle', const <String>{
          'enemyPreview',
          'predictionResult',
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.byKey(const Key('sortie-map-section')), findsNothing);

        // Re-enable sortieMap and switch to minimal flat style live.
        await layoutSettings.setModuleDisplayFields('battle', const <String>{
          'sortieMap',
          'enemyPreview',
          'predictionResult',
        });
        await layoutSettings.setUiDisplaySize(UiDisplaySize.minimal);
        await battlePredictionSettings
            .setSectionOrder(const <BattlePredictionSection>[
              BattlePredictionSection.predictionResult,
              BattlePredictionSection.enemyPreview,
              BattlePredictionSection.sortieMap,
            ]);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('sortie-map-section')), findsOneWidget);
        expect(store.settings.uiDisplaySize, UiDisplaySize.minimal);
        expect(
          store.settings.battleSectionOrder,
          const <BattlePredictionSection>[
            BattlePredictionSection.predictionResult,
            BattlePredictionSection.enemyPreview,
            BattlePredictionSection.sortieMap,
          ],
        );
      },
    );
  });
}

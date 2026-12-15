import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yahagi_kancolle_browser/src/account/account_session.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_controller.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_node_label_resolver.dart';
import 'package:yahagi_kancolle_browser/src/battle/fcd_map_geometry.dart';
import 'package:yahagi_kancolle_browser/src/battle/prediction/battle_prediction_executor.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_publisher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state_controller.dart';
import 'package:yahagi_kancolle_browser/src/performance/frame_notification_coalescer.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_prediction_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/sortie_experience/sortie_experience_controller.dart';

import '../fixtures/kcsapi_fixtures.dart';

class _TestMapResolver
    implements BattleNodeLabelResolver, BattleMapGeometryResolver {
  @override
  String? resolve({
    required int mapAreaId,
    required int mapInfoNo,
    required int internalNodeId,
  }) => internalNodeId == 1 ? 'A' : null;

  @override
  FcdMapGeometry? geometryFor({
    required int mapAreaId,
    required int mapInfoNo,
  }) => mapAreaId == 2 && mapInfoNo == 5
      ? FcdMapGeometry(
          routes: const <int, FcdMapRoute>{
            1: FcdMapRoute(from: 'Start', to: 'A'),
          },
          spots: const <String, FcdMapSpot>{
            'Start': FcdMapSpot(x: 10, y: 10, type: 'start'),
            'A': FcdMapSpot(x: 50, y: 30),
          },
        )
      : null;
}

class _RecordingTransport implements DualScreenMessageTransport {
  final List<DualScreenEnvelope> sent = <DualScreenEnvelope>[];

  @override
  Future<Uint8List?> send(Uint8List payload) async {
    sent.add(DualScreenEnvelope.decodeBytes(payload));
    return null;
  }

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BottomStatePublisher listeners and throttling', () {
    test(
      'catches non-workspaceChanges LayoutSettingsController setters and coalesces bursts at 200ms',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final gameStateController = GameStateController();

        addTearDown(() {
          layoutSettings.dispose();
          safetySettings.dispose();
          dualScreenController.dispose();
          gameStateController.dispose();
        });

        fakeAsync((async) {
          final transport = _RecordingTransport();
          final publisher = BottomStatePublisher(
            transport: transport,
            dualScreenController: dualScreenController,
            gameStateController: gameStateController,
            layoutSettingsController: layoutSettings,
            safetySettingsController: safetySettings,
            alwaysSendInTests: true,
            useBackgroundIsolateForMaster: false,
            now: async.getClock(DateTime.utc(2026, 1, 1)).now,
          );

          // setFleetDisplayFields notifies LayoutSettingsController directly,
          // NOT layoutSettings.workspaceChanges! Publisher must receive it.
          layoutSettings.setFleetDisplayFields(const {'hp', 'morale'});
          async.flushMicrotasks();
          expect(
            transport.sent
                .where((e) => e.kind == DualScreenMessageKind.settings)
                .length,
            1,
          );

          // Rapid burst within 200ms coalesces trailing edge cleanly.
          layoutSettings.setHeaderResourceOrder(const <String>[
            'material-2',
            'material-1',
          ]);
          layoutSettings.setFleetDisplayFields(const {'hp'});
          async.elapse(const Duration(milliseconds: 50));
          expect(
            transport.sent
                .where((e) => e.kind == DualScreenMessageKind.settings)
                .length,
            1,
          );

          async.elapse(const Duration(milliseconds: 160));
          async.flushMicrotasks();
          final settingsPackets = transport.sent
              .where((e) => e.kind == DualScreenMessageKind.settings)
              .toList();
          expect(settingsPackets.length, 2);
          final latest = SettingsProjection.fromJson(
            settingsPackets.last.payload,
          );
          expect(latest.fleetDisplayFields, const {'hp'});
          expect(
            latest.headerResourceOrder.indexOf('material-2'),
            lessThan(latest.headerResourceOrder.indexOf('material-1')),
          );

          publisher.dispose();
        });
      },
    );

    test(
      'publishFullSync sends settings, account, and battle packets even without master data',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final gameStateController = GameStateController();
        final transport = _RecordingTransport();
        final publisher = BottomStatePublisher(
          transport: transport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          alwaysSendInTests: true,
          useBackgroundIsolateForMaster: false,
        );

        addTearDown(() {
          publisher.dispose();
          layoutSettings.dispose();
          safetySettings.dispose();
          dualScreenController.dispose();
          gameStateController.dispose();
        });

        await publisher.publishFullSync();
        expect(
          transport.sent.map((e) => e.kind).toSet(),
          containsAll(<DualScreenMessageKind>[
            DualScreenMessageKind.settings,
            DualScreenMessageKind.account,
            DualScreenMessageKind.battle,
          ]),
        );
      },
    );

    test(
      'integrates SortieExperienceController in publishFullSync and throttled updates',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final accountSession = AccountSession(initialMemberId: 100);
        final gameStateController = GameStateController();
        final sortieExperienceController = SortieExperienceController(
          accountSession: accountSession,
          gameState: () => gameStateController.state,
        );
        final transport = _RecordingTransport();
        final publisher = BottomStatePublisher(
          transport: transport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          accountSession: accountSession,
          sortieExperienceController: sortieExperienceController,
          alwaysSendInTests: true,
          useBackgroundIsolateForMaster: false,
          throttleDuration: const Duration(milliseconds: 20),
        );

        addTearDown(() {
          publisher.dispose();
          sortieExperienceController.dispose();
          accountSession.dispose();
          layoutSettings.dispose();
          safetySettings.dispose();
          dualScreenController.dispose();
          gameStateController.dispose();
        });

        await publisher.publishFullSync();
        expect(
          transport.sent.map((e) => e.kind),
          contains(DualScreenMessageKind.sortieExperience),
        );

        await Future<void>.delayed(const Duration(milliseconds: 30));
        transport.sent.clear();
        await sortieExperienceController.setTrackingEnabled(true);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final sortiePackets = transport.sent
            .where((e) => e.kind == DualScreenMessageKind.sortieExperience)
            .toList();
        expect(sortiePackets, isNotEmpty);
        final latest = SortieExperienceProjection.fromJson(
          sortiePackets.last.payload,
        );
        expect(latest.trackingEnabled, isTrue);
      },
    );

    test(
      'suppresses publishFullSync when presentation is detached and publishes master via publishMasterOnly',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final layoutSettings = await LayoutSettingsController.load(
          SharedPreferencesLayoutSettingsStore(),
        );
        final safetySettings = await SafetySettingsController.load(
          SharedPreferencesSafetySettingsStore(),
        );
        final dualScreenController = await DualScreenController.load(
          store: InMemoryDualScreenSettingsStore(),
          port: const NoOpDualScreenPort(),
        );
        final gameStateController = GameStateController(
          initialState: const GameState(
            hasMasterData: true,
            masterShips: <int, MasterShip>{
              1: MasterShip(id: 1, name: '矢矧', shipTypeId: 3),
            },
          ),
        );
        final transport = _RecordingTransport();
        final publisher = BottomStatePublisher(
          transport: transport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          alwaysSendInTests: false,
          useBackgroundIsolateForMaster: false,
        );

        addTearDown(() {
          publisher.dispose();
          layoutSettings.dispose();
          safetySettings.dispose();
          dualScreenController.dispose();
          gameStateController.dispose();
        });

        await publisher.publishFullSync();
        expect(transport.sent, isEmpty);

        await publisher.publishMasterOnly();
        final masterPackets = transport.sent
            .where((e) => e.kind == DualScreenMessageKind.master)
            .toList();
        expect(masterPackets, hasLength(1));
        expect(masterPackets.single.masterVersion, greaterThanOrEqualTo(1));
        expect(
          MasterProjection.fromJson(
            masterPackets.single.payload,
          ).masterShips[1]?.name,
          '矢矧',
        );
      },
    );

    test(
      'publishes liveBattle, sortieMapProgress, sortieMapGeometry, and reacts to BattlePredictionSettingsController',
      () async {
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
        final gameStateController = GameStateController();
        gameStateController.accept(start2Event);
        gameStateController.accept(portEvent);
        await gameStateController.idle;

        final battleController = BattleController(
          gameState: () => gameStateController.state,
          nodeLabelResolver: _TestMapResolver(),
          predictionExecutor: const ImmediateBattlePredictionExecutor(),
          captureNotifications: FrameNotificationCoalescer(
            scheduleFrame: scheduleMicrotask,
          ),
        );

        final transport = _RecordingTransport();
        final publisher = BottomStatePublisher(
          transport: transport,
          dualScreenController: dualScreenController,
          gameStateController: gameStateController,
          layoutSettingsController: layoutSettings,
          safetySettingsController: safetySettings,
          battlePredictionSettingsController: battlePredictionSettings,
          battleController: battleController,
          alwaysSendInTests: true,
          useBackgroundIsolateForMaster: false,
          throttleDuration: const Duration(milliseconds: 20),
        );

        addTearDown(() {
          publisher.dispose();
          battleController.dispose();
          battlePredictionSettings.dispose();
          layoutSettings.dispose();
          safetySettings.dispose();
          dualScreenController.dispose();
          gameStateController.dispose();
        });

        battleController.accept(
          kcsapiEvent(
            '/kcsapi/api_req_map/start',
            const <String, Object?>{
              'api_maparea_id': 2,
              'api_mapinfo_no': 5,
              'api_no': 1,
              'api_from_no': 0,
              'api_bosscell_no': 15,
              'api_event_id': 4,
              'api_event_kind': 1,
            },
            sequence: 10,
            requestParams: const <String, Object?>{
              'api_maparea_id': '2',
              'api_mapinfo_no': '5',
              'api_deck_id': '1',
            },
          ),
        );
        await battleController.idle;
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final battlePackets = transport.sent
            .where((e) => e.kind == DualScreenMessageKind.battle)
            .toList();
        expect(battlePackets, isNotEmpty);
        final battleProj = BattleProjection.fromJson(
          battlePackets.last.payload,
        );
        expect(battleProj.hasBattle, isTrue);
        expect(battleProj.liveBattle?.context.forecastNodeLabel, 'A');
        expect(battleProj.sortieMapProgress?.mapKey, '2-5');
        expect(battleProj.sortieMapProgress?.routeIds, <int>[0, 1]);
        expect(battleProj.sortieMapGeometry?.routes[1]?.to, 'A');

        transport.sent.clear();
        await battlePredictionSettings.setLastFormationHintEnabled(false);
        await battlePredictionSettings
            .setSectionOrder(const <BattlePredictionSection>[
              BattlePredictionSection.predictionResult,
              BattlePredictionSection.sortieMap,
              BattlePredictionSection.enemyPreview,
            ]);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final settingsPackets = transport.sent
            .where((e) => e.kind == DualScreenMessageKind.settings)
            .toList();
        expect(settingsPackets, isNotEmpty);
        final latestSettings = SettingsProjection.fromJson(
          settingsPackets.last.payload,
        );
        expect(latestSettings.battleShowLastFormationHint, isFalse);
        expect(
          latestSettings.battleSectionOrder,
          const <BattlePredictionSection>[
            BattlePredictionSection.predictionResult,
            BattlePredictionSection.sortieMap,
            BattlePredictionSection.enemyPreview,
          ],
        );
        expect(latestSettings.moduleShowLogo['fleet'], isTrue);
        expect(latestSettings.moduleShowName['fleet'], isTrue);
        expect(
          latestSettings.moduleDisplayFields.containsKey('land_base'),
          isTrue,
        );
      },
    );
  });
}

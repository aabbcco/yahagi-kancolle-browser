import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/account/account_session.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_controller.dart';
import 'package:yahagi_kancolle_browser/src/battle/prediction/battle_prediction_executor.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_dispatcher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_sortie_experience_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_publisher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/fleet/fleet_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/land_base_summary_card.dart';
import 'package:yahagi_kancolle_browser/src/fleet/ship_portrait.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state_controller.dart';
import 'package:yahagi_kancolle_browser/src/localization/game_name_localizations.dart';
import 'package:yahagi_kancolle_browser/src/performance/frame_notification_coalescer.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_prediction_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_status_effect_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/ui_display_size.dart';
import 'package:yahagi_kancolle_browser/src/sortie_experience/sortie_experience_controller.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_palette.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_theme.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/morale_lookup_controller.dart';

import '../fixtures/kcsapi_fixtures.dart';

class _InMemorySortieExperienceStore implements SortieExperienceStore {
  final Map<int, String> _values = <int, String>{};

  @override
  Future<String?> load(AccountScope account) async => _values[account.memberId];

  @override
  Future<void> save(AccountScope account, String value) async {
    _values[account.memberId] = value;
  }
}

class _LoopbackDualScreenTransport implements DualScreenMessageTransport {
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async => _handler?.call(payload);

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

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

final class _FullE2eHarness {
  _FullE2eHarness._({
    required this.layoutSettings,
    required this.safetySettings,
    required this.battlePredictionSettings,
    required this.dualScreenController,
    required this.accountSession,
    required this.gameStateController,
    required this.battleController,
    required this.sortieExperienceController,
    required this.moraleLookupController,
    required this.publisher,
    required this.store,
    required this.dispatcher,
    required this.commandClient,
  });

  final LayoutSettingsController layoutSettings;
  final SafetySettingsController safetySettings;
  final BattlePredictionSettingsController battlePredictionSettings;
  final DualScreenController dualScreenController;
  final AccountSession accountSession;
  final GameStateController gameStateController;
  final BattleController battleController;
  final SortieExperienceController sortieExperienceController;
  final MoraleLookupController moraleLookupController;
  final BottomStatePublisher publisher;
  final BottomStateStore store;
  final BottomCommandDispatcher dispatcher;
  final BottomCommandClient commandClient;

  DateTime fakeNow = DateTime.utc(2026, 5, 1, 10, 0, 0);
  int reloaded = 0;
  int slept = 0;
  final List<String> openedPages = <String>[];
  final List<({String teamId, bool tracked})> moraleTracked =
      <({String teamId, bool tracked})>[];

  static Future<_FullE2eHarness> create({
    bool seedLandBase = false,
    bool enableSortieTracking = false,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();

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
    final accountSession = AccountSession(initialMemberId: 100);
    final gameStateController = GameStateController();
    final battleController = BattleController(
      gameState: () => gameStateController.state,
      predictionExecutor: const ImmediateBattlePredictionExecutor(),
      captureNotifications: FrameNotificationCoalescer(
        scheduleFrame: scheduleMicrotask,
      ),
    );
    final sortieExperienceController = SortieExperienceController(
      accountSession: accountSession,
      gameState: () => gameStateController.state,
      store: _InMemorySortieExperienceStore(),
    );
    final moraleLookupController = MoraleLookupController(
      accountSession: accountSession,
      stateProvider: () => gameStateController.state,
      waitForGameState: () => gameStateController.idle,
      onRecovery: (_) {},
      onClearTeam: (_) {},
      preferences: prefs,
    );

    final stateTransport = _LoopbackDualScreenTransport();
    final commandTransport = _LoopbackDualScreenTransport();
    late _FullE2eHarness harness;
    final publisher = BottomStatePublisher(
      transport: stateTransport,
      dualScreenController: dualScreenController,
      gameStateController: gameStateController,
      layoutSettingsController: layoutSettings,
      safetySettingsController: safetySettings,
      battlePredictionSettingsController: battlePredictionSettings,
      accountSession: accountSession,
      battleController: battleController,
      sortieExperienceController: sortieExperienceController,
      moraleLookupController: moraleLookupController,
      alwaysSendInTests: true,
      useBackgroundIsolateForMaster: false,
      throttleDuration: const Duration(milliseconds: 20),
      now: () => harness.fakeNow,
    );
    final store = BottomStateStore(stateTransport: stateTransport);

    final dispatcher = BottomCommandDispatcher(
      transport: commandTransport,
      onReloadGameFrame: () => harness.reloaded++,
      onOpenPage: (page) {
        harness.openedPages.add(page);
        return true;
      },
      onSleepScreen: () => harness.slept++,
      onSetMoraleTracked: (teamId, tracked) =>
          harness.moraleTracked.add((teamId: teamId, tracked: tracked)),
    );
    final commandClient = BottomCommandClient(transport: commandTransport);

    harness = _FullE2eHarness._(
      layoutSettings: layoutSettings,
      safetySettings: safetySettings,
      battlePredictionSettings: battlePredictionSettings,
      dualScreenController: dualScreenController,
      accountSession: accountSession,
      gameStateController: gameStateController,
      battleController: battleController,
      sortieExperienceController: sortieExperienceController,
      moraleLookupController: moraleLookupController,
      publisher: publisher,
      store: store,
      dispatcher: dispatcher,
      commandClient: commandClient,
    );

    // Seed master, port, and optional land base via controller events
    // (never calling publishFullSync() inside fakeAsync).
    final portDataWithMember = <String, Object?>{
      ...(jsonDecode(portEvent.responseBody)['api_data']
          as Map<String, Object?>),
      'api_basic': <String, Object?>{'api_member_id': 100, 'api_level': 120},
    };
    final portForMember100 = kcsapiEvent(
      '/kcsapi/api_port/port',
      portDataWithMember,
      sequence: 10,
      capturedAt: portEvent.capturedAt,
    );
    gameStateController
      ..accept(start2Event)
      ..accept(portForMember100);
    if (seedLandBase) {
      gameStateController.accept(
        kcsapiEvent('/kcsapi/api_get_member/base_air_corps', <Object?>[
          <String, Object?>{
            'api_area_id': 6,
            'api_rid': 1,
            'api_name': '第1航空隊',
            'api_action_kind': 1,
            'api_distance': <String, Object?>{'api_base': 5, 'api_bonus': 1},
            'api_plane_info': const <Object?>[],
          },
        ], sequence: 50),
      );
    }
    await gameStateController.idle;
    moraleLookupController
      ..accept(start2Event)
      ..accept(portForMember100);
    await moraleLookupController.idle;

    harness.fakeNow = harness.fakeNow.add(const Duration(milliseconds: 50));
    await sortieExperienceController.idle;
    if (enableSortieTracking) {
      await sortieExperienceController.setTrackingEnabled(true);
    }
    await publisher.flushPending(force: true);
    expect(store.lastDecodeError, isNull);
    return harness;
  }

  Future<void> pumpWorkspace(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _wrapWorkspace(
        BottomWorkspace(store: store, commandClient: commandClient),
        size,
      ),
    );
    fakeNow = fakeNow.add(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> flushSettings(WidgetTester tester) async {
    fakeNow = fakeNow.add(const Duration(milliseconds: 50));
    publisher.notifySettingsChanged();
    await publisher.flushPending();
    await tester.pump(const Duration(milliseconds: 50));
  }

  void dispose() {
    commandClient.dispose();
    dispatcher.dispose();
    store.dispose();
    publisher.dispose();
    moraleLookupController.dispose();
    sortieExperienceController.dispose();
    battleController.dispose();
    gameStateController.dispose();
    accountSession.dispose();
    dualScreenController.dispose();
    battlePredictionSettings.dispose();
    safetySettings.dispose();
    layoutSettings.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BottomWorkspace full E2E loopback', () {
    testWidgets(
      'propagates live settings, fleet logo, land_base fields, battle effects, and sortie experience without portraits',
      (tester) async {
        final h = await _FullE2eHarness.create(
          seedLandBase: true,
          enableSortieTracking: true,
        );
        addTearDown(h.dispose);

        await h.pumpWorkspace(tester, const Size(640, 480));
        expect(tester.takeException(), isNull);
        expect(h.store.hasMasterData, isTrue);
        expect(h.store.hasAccountData, isTrue);
        expect(find.byType(FleetSummaryCard), findsOneWidget);
        expect(find.byType(ShipPortrait), findsNothing);

        await h.layoutSettings.setModuleShowLogo('fleet', false);
        await h.layoutSettings.setModuleDisplayFields(
          'land_base',
          const <String>{'bars'},
        );
        await h.safetySettings.setBattleStatusEffects(
          const BattleStatusEffectSettings(
            displayScope: BattleEffectDisplayScope.predictionOnly,
            damagePulseFilter: DamagePulseFilter.all,
          ),
        );
        await h.flushSettings(tester);

        final fleetCard = tester.widget<FleetSummaryCard>(
          find.byType(FleetSummaryCard),
        );
        expect(fleetCard.showLogo, isFalse);
        expect(fleetCard.damagePulseFilter, DamagePulseFilter.off);

        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-base-quests')),
        );
        await tester.pump();
        final landBaseCard = tester.widget<LandBaseSummaryCard>(
          find.byType(LandBaseSummaryCard),
        );
        expect(landBaseCard.visible, <String>{'bars'});
        expect(landBaseCard.damagePulseMode, DamagePulseFilter.off);
        expect(
          find.byKey(const Key('land-base-air-power-chip-6-1')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-experience')),
        );
        await tester.pump();
        expect(find.byType(BottomSortieExperienceCard), findsOneWidget);
        expect(h.store.sortieExperience.trackingEnabled, isTrue);
      },
    );

    testWidgets(
      'dispatches MoraleLookup tracking, Records openPage, and Reload/Sleep commands',
      (tester) async {
        final h = await _FullE2eHarness.create();
        addTearDown(h.dispose);

        await h.pumpWorkspace(tester, const Size(640, 480));
        expect(h.moraleLookupController.teams, isNotEmpty);

        await tester.tap(find.byKey(const Key('bottom-rail-toolbox')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-toolbox-tab-morale')));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('morale-track-switch')), findsOneWidget);
        await tester.tap(find.byKey(const Key('morale-track-switch')));
        await tester.pump();
        expect(h.moraleTracked.last.tracked, isTrue);

        await tester.tap(find.byKey(const Key('bottom-rail-records')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-records-open-senka')));
        await tester.pump();
        expect(h.openedPages, contains('senka'));

        await tester.tap(find.byKey(const Key('bottom-action-reload')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-action-sleep')));
        await tester.pump();
        expect(h.reloaded, 1);
        expect(h.slept, 1);
      },
    );

    testWidgets(
      'adapts live to minimal flat style and 488x366 compact layout with boldText',
      (tester) async {
        final h = await _FullE2eHarness.create();
        addTearDown(h.dispose);

        await h.pumpWorkspace(tester, const Size(640, 480));
        await h.layoutSettings.setUiDisplaySize(UiDisplaySize.minimal);
        await h.flushSettings(tester);

        await h.pumpWorkspace(tester, const Size(488, 366));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('bottom-compact-layout')), findsOneWidget);
        expect(h.store.settings.uiDisplaySize, UiDisplaySize.minimal);
      },
    );

    testWidgets('switching account resets member-scoped projections cleanly', (
      tester,
    ) async {
      final h = await _FullE2eHarness.create();
      addTearDown(h.dispose);

      await h.pumpWorkspace(tester, const Size(640, 480));
      expect(h.store.accountSession.current.memberId, 100);

      h.accountSession.selectMember(200);
      h.gameStateController.accept(
        kcsapiEvent('/kcsapi/api_get_member/basic', const <String, Object?>{
          'api_member_id': '200',
          'api_nickname': 'NewAdmiral',
          'api_level': 80,
          'api_max_chara': 150,
          'api_max_slotitem': 700,
        }, sequence: 90),
      );
      await h.gameStateController.idle;
      await h.publisher.flushPending();
      await tester.pump(const Duration(milliseconds: 50));
      h.fakeNow = h.fakeNow.add(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
      expect(h.store.accountSession.current.memberId, 200);
    });
  });
}

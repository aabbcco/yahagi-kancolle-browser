import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yahagi_kancolle_browser/src/account/account_session.dart';
import 'package:yahagi_kancolle_browser/src/development/development_workbench_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_aux_stores.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_layout.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/in_memory_expedition_selection_store.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/exp_calc/exp_calc_models.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/sortie_map_query/sortie_map_selection_store.dart';

class _FakeDualScreenPort implements DualScreenPort {
  final StreamController<DualScreenStatus> _changes =
      StreamController<DualScreenStatus>.broadcast();

  DualScreenStatus currentStatus = const DualScreenStatus();
  final List<({bool enabled, bool allowExternal})> setEnabledCalls =
      <({bool enabled, bool allowExternal})>[];
  final List<double?> setBrightnessCalls = <double?>[];
  final List<bool> setScreenOffCalls = <bool>[];
  bool disposed = false;

  void emitDisplayChange(DualScreenStatus status) {
    currentStatus = status;
    _changes.add(status);
  }

  @override
  Stream<DualScreenStatus> get displayChanges => _changes.stream;

  @override
  Future<DualScreenStatus> getStatus() async => currentStatus;

  @override
  Future<DualScreenStatus> setEnabled({
    required bool enabled,
    required bool allowExternal,
  }) async {
    setEnabledCalls.add((enabled: enabled, allowExternal: allowExternal));
    currentStatus = DualScreenStatus(
      supported: true,
      reason: DualScreenReason.supported,
      displayId: 2,
      widthPx: 1280,
      heightPx: 960,
      runtimeState: enabled
          ? DualScreenRuntimeState.active
          : DualScreenRuntimeState.disabled,
      screenOff: false,
      brightness: currentStatus.brightness,
    );
    return currentStatus;
  }

  @override
  Future<void> setBrightness(double? value) async {
    setBrightnessCalls.add(value);
  }

  @override
  Future<void> setScreenOff(bool off) async {
    setScreenOffCalls.add(off);
    currentStatus = DualScreenStatus(
      supported: currentStatus.supported,
      reason: currentStatus.reason,
      displayId: currentStatus.displayId,
      widthPx: currentStatus.widthPx,
      heightPx: currentStatus.heightPx,
      runtimeState: off
          ? DualScreenRuntimeState.screenOff
          : DualScreenRuntimeState.active,
      screenOff: off,
      brightness: currentStatus.brightness,
    );
  }

  @override
  void dispose() {
    disposed = true;
    unawaited(_changes.close());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DualScreenSettings & SharedPreferencesDualScreenSettingsStore', () {
    test('clamps bounds, clears brightness, and round-trips JSON', () {
      const base = DualScreenSettings();
      final clamped = base.copyWith(brightness: 0.01, lastTabIndex: 99);
      expect(clamped.brightness, 0.05);
      expect(clamped.lastTabIndex, 10);

      final upper = clamped.copyWith(brightness: 2.5, lastTabIndex: -3);
      expect(upper.brightness, 1.0);
      expect(upper.lastTabIndex, 0);

      final cleared = upper.copyWith(clearBrightness: true);
      expect(cleared.brightness, isNull);

      final decoded = DualScreenSettings.fromJson(<String, Object?>{
        'mode': 'off',
        'allowExternalDisplay': true,
        'autoFullscreenGame': false,
        'bottomLayoutMode': 'compact',
        'brightness': 0.72,
        'lastTabIndex': 3,
      });
      expect(decoded.mode, DualScreenMode.off);
      expect(decoded.allowExternalDisplay, isTrue);
      expect(decoded.autoFullscreenGame, isFalse);
      expect(decoded.bottomLayoutMode, BottomLayoutMode.compact);
      expect(decoded.brightness, 0.72);
      expect(decoded.lastTabIndex, 3);
      expect(DualScreenSettings.fromJson(decoded.toJson()), decoded);
    });

    test(
      'persists and restores settings via SharedPreferences store',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        const store = SharedPreferencesDualScreenSettingsStore();
        const expected = DualScreenSettings(
          mode: DualScreenMode.on,
          allowExternalDisplay: true,
          autoFullscreenGame: false,
          bottomLayoutMode: BottomLayoutMode.wide,
          brightness: 0.45,
          lastTabIndex: 4,
        );

        await store.save(expected);
        expect(await store.load(), expected);

        await store.save(expected.copyWith(clearBrightness: true));
        final withoutBrightness = await store.load();
        expect(withoutBrightness.brightness, isNull);
      },
    );
  });

  group('DualScreenController', () {
    test(
      'initializes from store, drives port commands, and reacts to displayChanges stream',
      () async {
        final store = InMemoryDualScreenSettingsStore(
          const DualScreenSettings(mode: DualScreenMode.auto, brightness: 0.6),
        );
        final port = _FakeDualScreenPort();
        final controller = await DualScreenController.load(
          store: store,
          port: port,
        );
        addTearDown(controller.dispose);

        expect(port.setBrightnessCalls, <double?>[0.6]);
        expect(port.setEnabledCalls.single, (
          enabled: true,
          allowExternal: false,
        ));
        expect(controller.isActive, isTrue);
        expect(controller.isPresentationAttached, isTrue);

        await controller.setMode(DualScreenMode.off);
        expect(controller.shouldBeEnabled, isFalse);
        expect(controller.isActive, isFalse);
        expect(port.setEnabledCalls.last, (
          enabled: false,
          allowExternal: false,
        ));

        await controller.setMode(DualScreenMode.on);
        expect(controller.shouldBeEnabled, isTrue);
        expect(port.setEnabledCalls.last, (
          enabled: true,
          allowExternal: false,
        ));

        await controller.setAllowExternalDisplay(true);
        expect(port.setEnabledCalls.last, (enabled: true, allowExternal: true));

        await controller.setBrightness(0.35);
        await controller.setBrightness(null);
        expect(port.setBrightnessCalls, <double?>[0.6, 0.35, null]);
        expect((await store.load()).brightness, isNull);

        await controller.setScreenOff(true);
        expect(port.setScreenOffCalls, <bool>[true]);
        expect(controller.screenOff, isTrue);
        expect(controller.isActive, isFalse);
        expect(controller.isPresentationAttached, isTrue);

        port.emitDisplayChange(
          const DualScreenStatus(
            supported: true,
            reason: DualScreenReason.supported,
            displayId: 2,
            runtimeState: DualScreenRuntimeState.active,
            screenOff: false,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.isActive, isTrue);
        expect(controller.hasSecondaryDisplay, isTrue);
      },
    );
  });

  group('classifyBottomWorkspace', () {
    test(
      'uses 540x360 threshold in auto mode and honors explicit overrides',
      () {
        expect(
          classifyBottomWorkspace(const Size(586, 480), BottomLayoutMode.auto),
          BottomWorkspaceClass.wide,
        );
        expect(
          classifyBottomWorkspace(const Size(539, 480), BottomLayoutMode.auto),
          BottomWorkspaceClass.compact,
        );
        expect(
          classifyBottomWorkspace(const Size(640, 359), BottomLayoutMode.auto),
          BottomWorkspaceClass.compact,
        );
        expect(
          classifyBottomWorkspace(
            const Size(800, 600),
            BottomLayoutMode.compact,
          ),
          BottomWorkspaceClass.compact,
        );
        expect(
          classifyBottomWorkspace(const Size(320, 240), BottomLayoutMode.wide),
          BottomWorkspaceClass.wide,
        );
      },
    );
  });

  group('Secondary engine in-memory stores & bundled loader fallbacks', () {
    test(
      'scopes expedition and exp tracker items by active memberId',
      () async {
        final session = AccountSession();
        addTearDown(session.dispose);

        final expStore = InMemoryExpeditionSelectionStore(
          accountSession: session,
        );
        final trackerStore = InMemoryExpTrackerStore(accountSession: session);

        const sampleTrack = ExpCalcTrackItem(
          id: 't1',
          shipInstanceId: 10,
          shipMasterId: 1,
          shipName: '矢矧',
          targetLevel: 99,
          targetExp: 1000000,
          map: '5-4',
          rank: BattleRank.s,
          isFlagship: true,
          isMvp: true,
          baseExp: 420,
          mapExp: 1260,
          recordedLevel: 90,
          recordedExp: 545000,
        );

        // Unknown member ignores writes and returns empty.
        await expStore.saveMissionId(2, 21);
        expect(await expStore.loadMissionId(2), isNull);
        expect(await trackerStore.saveTrackItems(100, [sampleTrack]), isFalse);
        expect(await trackerStore.loadTrackItems(100), isEmpty);

        // Member 100 data stays isolated from member 200 and reset().
        session.selectMember(100);
        await expStore.saveMissionId(2, 21);
        expect(await expStore.loadMissionId(2), 21);
        expect(await trackerStore.saveTrackItems(100, [sampleTrack]), isTrue);
        expect((await trackerStore.loadTrackItems(100)).single.id, 't1');

        session.selectMember(200);
        expect(await expStore.loadMissionId(2), isNull);
        expect(await trackerStore.loadTrackItems(100), isEmpty);

        session.reset();
        expect(await expStore.loadMissionId(2), isNull);

        final mapStore = InMemorySortieMapSelectionStore();
        await mapStore.save(
          const SortieMapSelection(mapId: '5-4', nodePoint: 'O'),
        );
        expect((await mapStore.load())?.nodePoint, 'O');

        final devStore = InMemoryDevelopmentWorkbenchStateStore();
        const devState = DevelopmentWorkbenchState(
          mode: DevelopmentWorkbenchMode.formula,
          followsCurrentFlagship: false,
        );
        await devStore.save(devState);
        expect((await devStore.load())?.followsCurrentFlagship, isFalse);

        final favStore = InMemoryImprovementFavoritesStore();
        await favStore.save({12, 34});
        expect(await favStore.load(), {12, 34});
      },
    );

    test(
      'bundled loader helpers return null cleanly when asset loader throws',
      () async {
        final session = AccountSession();
        addTearDown(session.dispose);

        final enemy = await loadBundledEnemyCatalogController(
          loader: () => Future.error(StateError('missing')),
        );
        final planner = await loadBundledImprovementPlannerController(
          session,
          loader: () => Future.error(StateError('missing')),
        );
        expect(enemy, isNull);
        expect(planner, isNull);
      },
    );
  });
}

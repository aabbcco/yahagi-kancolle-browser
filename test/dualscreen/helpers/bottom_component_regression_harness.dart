import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_dispatcher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/localization/game_name_localizations.dart';
import 'package:yahagi_kancolle_browser/src/notification/notification_timer_anchor_store.dart';
import 'package:yahagi_kancolle_browser/src/performance/second_tick_scope.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_palette.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_theme.dart';

class _NoOpStateTransport implements DualScreenMessageTransport {
  @override
  Future<Uint8List?> send(Uint8List payload) async => null;

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {}
}

class _LoopbackCommandTransport implements DualScreenMessageTransport {
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async => _handler?.call(payload);

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

/// Bridges projected sources through real [DualScreenEnvelope] JSON wire
/// serialization into [BottomStateStore], plus loopback command round-tripping.
final class BottomComponentWireHarness {
  BottomComponentWireHarness({
    this.memberId = 100,
    this.generation = 1,
    this.masterVersion = 1,
    Future<String> Function(String path)? readFileString,
    Future<String> Function()? readBundledKc3,
  }) : _cmdTransport = _LoopbackCommandTransport() {
    store = BottomStateStore(
      stateTransport: _NoOpStateTransport(),
      readFileString: readFileString,
      readBundledKc3: readBundledKc3,
    );
    dispatcher = BottomCommandDispatcher(
      transport: _cmdTransport,
      onReloadGameFrame: () => reloadedCount++,
      onOpenPage: (page) {
        openedPages.add(page);
        return true;
      },
      onToggleFullscreen: () {
        fullscreenToggledCount++;
        return true;
      },
      onSleepScreen: () => sleptCount++,
      onSetMoraleTracked: (teamId, tracked) =>
          moraleTrackedCalls.add((teamId: teamId, tracked: tracked)),
      onSetMoraleThreshold: (teamId, threshold) =>
          moraleThresholdCalls.add((teamId: teamId, threshold: threshold)),
    );
    commandClient = BottomCommandClient(transport: _cmdTransport);
  }

  final _LoopbackCommandTransport _cmdTransport;
  late final BottomStateStore store;
  late final BottomCommandDispatcher dispatcher;
  late final BottomCommandClient commandClient;

  int memberId;
  int generation;
  int masterVersion;
  int _seq = 0;

  int reloadedCount = 0;
  int sleptCount = 0;
  int fullscreenToggledCount = 0;
  final List<String> openedPages = <String>[];
  final List<({String teamId, bool tracked})> moraleTrackedCalls =
      <({String teamId, bool tracked})>[];
  final List<({String teamId, int threshold})> moraleThresholdCalls =
      <({String teamId, int threshold})>[];

  DualScreenScope get _scope =>
      DualScreenScope(memberId: memberId, generation: generation);

  void _send(DualScreenMessageKind kind, Map<String, Object?> payload) {
    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: kind,
      masterVersion: masterVersion,
      scope: _scope,
      sentAtMs: _seq * 1000,
      payload: payload,
    );
    final applied = store.applyWireBytes(env.encodeBytes());
    expect(applied, isTrue, reason: 'Failed to apply $kind wire envelope');
    expect(store.lastDecodeError, isNull);
  }

  void syncMaster(GameState state, {int? version}) {
    if (version != null) masterVersion = version;
    _send(
      DualScreenMessageKind.master,
      MasterProjection.fromGameState(state).toJson(),
    );
  }

  void syncAccount(
    GameState state, {
    QuestCatalog? questCatalog,
    DateTime? anchorageRepairStartedAt,
    DateTime? nosakiSparkleStartedAt,
    Map<int, MoraleNotificationTimerAnchor> moraleRecoveryAnchors = const {},
    double? senka,
    int? rank,
  }) {
    _send(
      DualScreenMessageKind.account,
      AccountProjection.fromSources(
        state: state,
        questCatalog: questCatalog,
        anchorageRepairStartedAt: anchorageRepairStartedAt,
        nosakiSparkleStartedAt: nosakiSparkleStartedAt,
        moraleRecoveryAnchors: moraleRecoveryAnchors,
        senka: senka,
        rank: rank,
      ).toJson(),
    );
  }

  void syncMasterAndAccount(
    GameState state, {
    QuestCatalog? questCatalog,
    DateTime? anchorageRepairStartedAt,
    DateTime? nosakiSparkleStartedAt,
    Map<int, MoraleNotificationTimerAnchor> moraleRecoveryAnchors = const {},
    double? senka,
    int? rank,
  }) {
    syncMaster(state);
    syncAccount(
      state,
      questCatalog: questCatalog,
      anchorageRepairStartedAt: anchorageRepairStartedAt,
      nosakiSparkleStartedAt: nosakiSparkleStartedAt,
      moraleRecoveryAnchors: moraleRecoveryAnchors,
      senka: senka,
      rank: rank,
    );
  }

  void syncSettings(SettingsProjection settings) {
    _send(DualScreenMessageKind.settings, settings.toJson());
  }

  void syncSortieExperience(SortieExperienceProjection projection) {
    _send(DualScreenMessageKind.sortieExperience, projection.toJson());
  }

  void syncMoraleLookup(MoraleLookupProjection projection) {
    _send(DualScreenMessageKind.moraleLookup, projection.toJson());
  }

  void dispose() {
    commandClient.dispose();
    dispatcher.dispose();
    store.dispose();
  }
}

Widget wrapBottomTestApp(
  Widget child,
  Size size, {
  Locale locale = const Locale('zh'),
  bool boldText = true,
  AppThemeMode themeMode = AppThemeMode.dark,
  DateTime Function()? now,
}) {
  return MediaQuery(
    data: MediaQueryData(size: size, boldText: boldText),
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      theme: createAppTheme(mode: themeMode),
      home: GameNameLocalizationScope(
        child: SecondTickScope(
          now: now,
          child: SizedBox.fromSize(size: size, child: child),
        ),
      ),
    ),
  );
}

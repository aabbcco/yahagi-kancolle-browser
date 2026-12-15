// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../account/account_session.dart';
import '../audio/game_audio_controller.dart';
import '../battle/battle_controller.dart';
import '../battle/battle_models.dart';
import '../fleet/morale_recovery_timer_controller.dart';
import '../game_state/game_state.dart';
import '../game_state/game_state_controller.dart';
import '../quest/quest_catalog_controller.dart';
import '../senka/senka_controller.dart';
import '../settings/battle_prediction_settings.dart';
import '../settings/layout_settings_controller.dart';
import '../settings/module_display_settings.dart';
import '../settings/safety_settings_controller.dart';
import '../sortie_experience/sortie_experience_controller.dart';
import '../subtitles/ship_subtitle_catalog_controller.dart';
import '../toolbox/morale_lookup_controller.dart';
import 'bottom_state_projection.dart';
import 'dual_screen_controller.dart';
import 'dual_screen_port.dart';

final class BottomStatePublisher {
  BottomStatePublisher({
    required DualScreenMessageTransport transport,
    required this.dualScreenController,
    required this.gameStateController,
    required this.layoutSettingsController,
    required this.safetySettingsController,
    this.battlePredictionSettingsController,
    this.accountSession,
    this.senkaController,
    this.moraleRecoveryTimerController,
    this.questCatalogController,
    this.battleController,
    this.sortieExperienceController,
    this.moraleLookupController,
    this.subtitleCatalogController,
    this.audioController,
    this.isPredictionConfirmed,
    this.isGameFullscreen,
    this.alwaysSendInTests = false,
    this.useBackgroundIsolateForMaster = true,
    this.throttleDuration = const Duration(milliseconds: 200),
    this.kc3BundleFileOverride,
    DateTime Function()? now,
  }) : _transport = transport,
       _now = now ?? DateTime.now {
    dualScreenController.addListener(_onDualScreenChanged);
    // Directly listen to LayoutSettingsController (NOT workspaceChanges, which
    // intentionally skips 7 setters per v1.3 §5.3).
    layoutSettingsController.addListener(_onSettingsChanged);
    safetySettingsController.addListener(_onSettingsChanged);
    battlePredictionSettingsController?.addListener(_onSettingsChanged);
    subtitleCatalogController?.addListener(_onSubtitleCatalogChanged);
    audioController?.addListener(_onSettingsChanged);

    gameStateController.addListener(_onGameStateChanged);
    accountSession?.addListener(_onAccountChanged);
    senkaController?.addListener(_onAccountChanged);
    moraleRecoveryTimerController?.addListener(_onAccountChanged);
    questCatalogController?.addListener(_onAccountChanged);
    battleController?.addListener(_onBattleChanged);
    sortieExperienceController?.addListener(_onSortieExperienceChanged);
    moraleLookupController?.addListener(_onMoraleLookupChanged);
  }

  final DualScreenMessageTransport _transport;
  final DualScreenController dualScreenController;
  final GameStateController gameStateController;
  final LayoutSettingsController layoutSettingsController;
  final SafetySettingsController safetySettingsController;
  final BattlePredictionSettingsController? battlePredictionSettingsController;
  final AccountSession? accountSession;
  final SenkaController? senkaController;
  final MoraleRecoveryTimerController? moraleRecoveryTimerController;
  final QuestCatalogController? questCatalogController;
  final BattleController? battleController;
  final SortieExperienceController? sortieExperienceController;
  final MoraleLookupController? moraleLookupController;
  final ShipSubtitleCatalogController? subtitleCatalogController;
  final GameAudioController? audioController;
  final bool Function()? isPredictionConfirmed;
  bool Function()? isGameFullscreen;
  final bool alwaysSendInTests;
  final bool useBackgroundIsolateForMaster;
  final Duration throttleDuration;
  final File? kc3BundleFileOverride;
  final DateTime Function() _now;

  int _seq = 0;
  int _masterVersion = 0;
  Object? _lastMasterShipsRef;
  Object? _lastMasterSlotItemsRef;
  Object? _lastMasterMissionsRef;
  int _lastMasterSignature = 0;

  String? _lastMasterHash;
  String? _lastAccountHash;
  String? _lastBattleHash;
  String? _lastSettingsHash;
  String? _lastSortieExperienceHash;
  String? _lastMoraleLookupHash;

  String? _cachedKc3BundlePath;
  int? _cachedKc3BundleMtimeMs;

  bool _accountDirty = false;
  bool _battleDirty = false;
  bool _settingsDirty = false;
  bool _masterDirty = false;
  bool _sortieExperienceDirty = false;
  bool _moraleLookupDirty = false;
  bool _wasActive = false;

  Timer? _throttleTimer;
  DateTime? _lastSendAt;
  bool _disposed = false;
  Future<void> _sendChain = Future<void>.value();

  int get masterVersion => _masterVersion;
  bool get _canTransmit =>
      !_disposed && (alwaysSendInTests || dualScreenController.isActive);

  void _onDualScreenChanged() {
    if (_disposed) return;
    final active = dualScreenController.isActive;
    _onSettingsChanged();
    if (active && !_wasActive) {
      _wasActive = true;
      unawaited(publishFullSync());
    } else if (!active) {
      _wasActive = false;
    }
  }

  void _onSubtitleCatalogChanged() {
    unawaited(_refreshKc3Metadata().then((_) => _onSettingsChanged()));
  }

  void _onGameStateChanged() {
    if (_disposed) return;
    if (_detectMasterMutation(gameStateController.state)) {
      _masterVersion++;
      _masterDirty = true;
    }
    _accountDirty = true;
    if (battleController != null) {
      _battleDirty = true;
    }
    _scheduleFlush();
  }

  void _onAccountChanged() {
    if (_disposed) return;
    _accountDirty = true;
    if (battleController != null) {
      _battleDirty = true;
    }
    _scheduleFlush();
  }

  void _onBattleChanged() {
    if (_disposed) return;
    _battleDirty = true;
    _scheduleFlush();
  }

  void _onSortieExperienceChanged() {
    if (_disposed) return;
    _sortieExperienceDirty = true;
    _scheduleFlush();
  }

  void _onMoraleLookupChanged() {
    if (_disposed) return;
    _moraleLookupDirty = true;
    _scheduleFlush();
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    _settingsDirty = true;
    _scheduleFlush();
  }

  void notifySettingsChanged() => _onSettingsChanged();

  bool _detectMasterMutation(GameState state) {
    if (!state.hasMasterData && state.masterShips.isEmpty) return false;
    final sig = Object.hash(
      state.masterShips.length,
      state.masterShipTypes.length,
      state.masterSlotItems.length,
      state.masterMissions.length,
      state.masterMapInfos.length,
      state.masterMapAreas.length,
    );
    final changed =
        !identical(state.masterShips, _lastMasterShipsRef) ||
        !identical(state.masterSlotItems, _lastMasterSlotItemsRef) ||
        !identical(state.masterMissions, _lastMasterMissionsRef) ||
        sig != _lastMasterSignature;
    if (changed) {
      _lastMasterShipsRef = state.masterShips;
      _lastMasterSlotItemsRef = state.masterSlotItems;
      _lastMasterMissionsRef = state.masterMissions;
      _lastMasterSignature = sig;
    }
    return changed;
  }

  void _scheduleFlush() {
    if (!_canTransmit) return;
    final now = _now();
    final elapsed = _lastSendAt == null
        ? throttleDuration
        : now.difference(_lastSendAt!);
    if (elapsed >= throttleDuration && _throttleTimer == null) {
      unawaited(flushPending());
      return;
    }
    _throttleTimer ??= Timer(throttleDuration - elapsed, () {
      _throttleTimer = null;
      if (_canTransmit) {
        unawaited(flushPending());
      }
    });
  }

  Future<void> flushPending({bool force = false}) {
    final completer = Completer<void>();
    _sendChain = _sendChain.then((_) async {
      try {
        if (_disposed || (!force && !_canTransmit)) return;
        _lastSendAt = _now();

        if (_settingsDirty || force) {
          _settingsDirty = false;
          await _sendSettings(force: force);
        }
        if (_masterDirty || force) {
          _masterDirty = false;
          await _sendMaster(force: force);
        }
        if (_accountDirty || force) {
          _accountDirty = false;
          await _sendAccount(force: force);
        }
        if (_battleDirty || force) {
          _battleDirty = false;
          await _sendBattle(force: force);
        }
        if (_sortieExperienceDirty || force) {
          _sortieExperienceDirty = false;
          await _sendSortieExperience(force: force);
        }
        if (_moraleLookupDirty || force) {
          _moraleLookupDirty = false;
          await _sendMoraleLookup(force: force);
        }
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    });
    return completer.future;
  }

  Future<void> publishFullSync() async {
    if (_disposed) return;
    if (!alwaysSendInTests && !dualScreenController.isPresentationAttached) {
      return;
    }
    await _refreshKc3Metadata();
    final state = gameStateController.state;
    if (_detectMasterMutation(state) ||
        (_masterVersion == 0 && state.hasMasterData)) {
      if (_masterVersion == 0) _masterVersion = 1;
    }
    _settingsDirty = true;
    _masterDirty = state.hasMasterData || state.masterShips.isNotEmpty;
    _accountDirty = true;
    _battleDirty = true;
    _sortieExperienceDirty = sortieExperienceController != null;
    _moraleLookupDirty = moraleLookupController != null;
    await flushPending(force: true);
  }

  Future<void> publishMasterOnly() async {
    if (_disposed) return;
    final state = gameStateController.state;
    if (_masterVersion == 0 &&
        (state.hasMasterData || state.masterShips.isNotEmpty)) {
      _masterVersion = 1;
    }
    _masterDirty = true;
    await flushPending(force: true);
  }

  DualScreenScope _currentScope() {
    final scope = accountSession?.current;
    return DualScreenScope(
      memberId: scope?.memberId ?? gameStateController.state.memberId,
      generation: scope?.generation ?? 0,
    );
  }

  Future<void> _refreshKc3Metadata() async {
    try {
      final file =
          kc3BundleFileOverride ??
          File(
            path.join(
              (await getApplicationSupportDirectory()).path,
              'ship-subtitles-kc3-bundle.json',
            ),
          );
      if (await file.exists()) {
        final stat = await file.stat();
        _cachedKc3BundlePath = file.path;
        _cachedKc3BundleMtimeMs = stat.modified.millisecondsSinceEpoch;
      } else {
        _cachedKc3BundlePath = null;
        _cachedKc3BundleMtimeMs = null;
      }
    } catch (_) {
      // Fallback to rootBundle on secondary engine if app support dir unavailable.
    }
  }

  Future<void> _sendSettings({required bool force}) async {
    final customFont =
        layoutSettingsController.customFontController?.selectedFont;
    int? fontMtimeMs;
    if (customFont != null) {
      try {
        final stat = await File(customFont.path).stat();
        if (stat.type != FileSystemEntityType.notFound) {
          fontMtimeMs = stat.modified.millisecondsSinceEpoch;
        }
      } catch (_) {}
    }

    final payload = SettingsProjection(
      themeMode: layoutSettingsController.appThemeMode,
      fontFamily: layoutSettingsController.fontFamily,
      fontFamilyFallback: layoutSettingsController.fontFamilyFallback,
      uiDisplaySize: layoutSettingsController.uiDisplaySize,
      uiFontSize: layoutSettingsController.uiFontSize,
      localeTag: layoutSettingsController.effectiveLocaleCode,
      dualScreenSettings: dualScreenController.settings,
      visibleHeaderResourceIds:
          layoutSettingsController.visibleHeaderResourceIds,
      headerResourceOrder: layoutSettingsController.headerResourceOrder,
      fleetDisplayFields: layoutSettingsController.fleetDisplayFields,
      fleetShipTypeLabelMode: layoutSettingsController.fleetShipTypeLabelMode,
      battleStatusEffects: safetySettingsController.battleStatusEffects,
      battleShowLastFormationHint:
          battlePredictionSettingsController?.lastFormationHintEnabled ?? true,
      battleSectionOrder:
          battlePredictionSettingsController?.sectionOrder ??
          defaultBattlePredictionSectionOrder,
      moduleDisplayFields: <String, Set<String>>{
        for (final key in moduleDisplayOptions.keys)
          key: layoutSettingsController.moduleDisplayFields(key),
      },
      moduleShowLogo: <String, bool>{
        'fleet': layoutSettingsController.moduleShowLogo('fleet'),
        for (final key in moduleDisplayOptions.keys)
          key: layoutSettingsController.moduleShowLogo(key),
      },
      moduleShowName: <String, bool>{
        'fleet': layoutSettingsController.moduleShowName('fleet'),
        for (final key in moduleDisplayOptions.keys)
          key: layoutSettingsController.moduleShowName(key),
      },
      fleetSelectorLabelMode: layoutSettingsController.fleetSelectorLabelMode,
      repairFleetSelectorLabelMode:
          layoutSettingsController.repairFleetSelectorLabelMode,
      customFonts: [
        if (customFont != null)
          ProjectedCustomFont(descriptor: customFont, mtimeMs: fontMtimeMs),
      ],
      kc3BundlePath: _cachedKc3BundlePath,
      kc3BundleMtimeMs: _cachedKc3BundleMtimeMs,
      audioMuted: audioController?.isMuted ?? false,
      audioCanToggle: audioController?.canToggle ?? false,
      gameFullscreen: isGameFullscreen?.call() ?? false,
    ).toJson();

    final fingerprint = jsonEncode(payload);
    if (!force && fingerprint == _lastSettingsHash) return;
    _lastSettingsHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.settings,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: payload,
    );
    await _transport.send(env.encodeBytes());
  }

  Future<void> _sendMaster({required bool force}) async {
    final state = gameStateController.state;
    if (!state.hasMasterData && state.masterShips.isEmpty) return;
    if (_masterVersion == 0) _masterVersion = 1;
    final payload = MasterProjection.fromGameState(state).toJson();
    final fingerprint =
        'mv:$_masterVersion:${state.masterShips.length}:${state.masterSlotItems.length}:${state.masterMissions.length}:compat:${state.hasEquipmentCompatibilityData}';
    if (!force && fingerprint == _lastMasterHash) return;
    _lastMasterHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.master,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: payload,
    );
    final Uint8List bytes = useBackgroundIsolateForMaster
        ? await DualScreenEnvelope.encodeBytesInBackground(env)
        : env.encodeBytes();
    await _transport.send(bytes);
  }

  Future<void> _sendAccount({required bool force}) async {
    final state = gameStateController.state;
    final senkaRow = senkaController?.state.playerRankingRow;
    final payload = AccountProjection.fromSources(
      state: state,
      questCatalog: questCatalogController?.catalog,
      anchorageRepairStartedAt: gameStateController.anchorageRepairStartedAt,
      nosakiSparkleStartedAt: gameStateController.nosakiSparkleStartedAt,
      moraleRecoveryAnchors: moraleRecoveryTimerController?.anchors ?? const {},
      senka: senkaRow?.senka ?? senkaController?.monthBaseSenka,
      rank: senkaRow?.rank,
    ).toJson();

    final fingerprint = jsonEncode(payload);
    if (!force && fingerprint == _lastAccountHash) return;
    _lastAccountHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.account,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: payload,
    );
    final Uint8List bytes =
        useBackgroundIsolateForMaster && state.ships.length > 64
        ? await DualScreenEnvelope.encodeBytesInBackground(env)
        : env.encodeBytes();
    await _transport.send(bytes);
  }

  Future<void> _sendBattle({required bool force}) async {
    final battle = battleController?.current;
    final confirmed =
        isPredictionConfirmed?.call() ??
        (battle == null ||
            battle.displayStage == BattleDisplayStage.result ||
            battle.status == LiveBattleStatus.confirmed);
    final payload = BattleProjection.fromLiveBattle(
      battle: battle,
      isPredictionConfirmed: confirmed,
      sortieMapProgress: battleController?.sortieMapProgress,
      sortieMapGeometry: battleController?.sortieMapGeometry,
    ).toJson();

    final fingerprint = jsonEncode(payload);
    if (!force && fingerprint == _lastBattleHash) return;
    _lastBattleHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.battle,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: payload,
    );
    await _transport.send(env.encodeBytes());
  }

  Future<void> _sendSortieExperience({required bool force}) async {
    final controller = sortieExperienceController;
    if (controller == null) return;
    final payload = SortieExperienceProjection.fromController(
      controller,
    ).toJson();
    final fingerprint = jsonEncode(payload);
    if (!force && fingerprint == _lastSortieExperienceHash) return;
    _lastSortieExperienceHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.sortieExperience,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: payload,
    );
    await _transport.send(env.encodeBytes());
  }

  Future<void> _sendMoraleLookup({required bool force}) async {
    final controller = moraleLookupController;
    if (controller == null) return;
    final projection = MoraleLookupProjection.fromController(
      controller,
      now: _now(),
    );
    final fingerprint = jsonEncode(<String, Object?>{
      'presetsLoaded': projection.presetsLoaded,
      'teams': <Object?>[for (final t in projection.teams) t.toJson()],
    });
    if (!force && fingerprint == _lastMoraleLookupHash) return;
    _lastMoraleLookupHash = fingerprint;

    final env = DualScreenEnvelope(
      seq: ++_seq,
      kind: DualScreenMessageKind.moraleLookup,
      masterVersion: _masterVersion,
      scope: _currentScope(),
      sentAtMs: _now().toUtc().millisecondsSinceEpoch,
      payload: projection.toJson(),
    );
    await _transport.send(env.encodeBytes());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _throttleTimer?.cancel();
    dualScreenController.removeListener(_onDualScreenChanged);
    layoutSettingsController.removeListener(_onSettingsChanged);
    safetySettingsController.removeListener(_onSettingsChanged);
    battlePredictionSettingsController?.removeListener(_onSettingsChanged);
    subtitleCatalogController?.removeListener(_onSubtitleCatalogChanged);
    audioController?.removeListener(_onSettingsChanged);
    gameStateController.removeListener(_onGameStateChanged);
    accountSession?.removeListener(_onAccountChanged);
    senkaController?.removeListener(_onAccountChanged);
    moraleRecoveryTimerController?.removeListener(_onAccountChanged);
    questCatalogController?.removeListener(_onAccountChanged);
    battleController?.removeListener(_onBattleChanged);
    sortieExperienceController?.removeListener(_onSortieExperienceChanged);
    moraleLookupController?.removeListener(_onMoraleLookupChanged);
  }
}

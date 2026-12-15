// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../account/account_session.dart';
import '../development/development_repository.dart';
import '../fleet/morale_recovery_timer_controller.dart';
import '../game_state/game_state.dart';
import '../improvement/improvement_planner_controller.dart';
import '../quest/quest_catalog.dart';
import '../quest/quest_catalog_controller.dart';
import '../quest/quest_catalog_store.dart';
import '../settings/fleet_display_options.dart';
import '../settings/module_display_settings.dart';
import '../subtitles/ship_subtitle_kc3_bundle.dart';
import '../theme/custom_font_descriptor.dart';
import '../theme/custom_font_file_loader.dart';
import '../toolbox/sortie_map_query/enemy_catalog_controller.dart';
import 'bottom_aux_stores.dart';
import 'bottom_quest_catalog.dart';
import 'bottom_state_projection.dart';
import 'display_only_battle_controller.dart';
import 'display_only_game_state_controller.dart';
import 'dual_screen_port.dart';
import 'in_memory_expedition_selection_store.dart';

final class BottomStateStore extends ChangeNotifier {
  BottomStateStore({
    required DualScreenMessageTransport stateTransport,
    this.onRequestMaster,
    Future<void> Function(CustomFontDescriptor font)? customFontLoader,
    Future<String> Function(String path)? readFileString,
    Future<String> Function()? readBundledKc3,
  }) : _stateTransport = stateTransport,
       _customFontLoader = customFontLoader ?? CustomFontFileLoader().load,
       _readFileString =
           readFileString ?? ((path) => File(path).readAsString()),
       _readBundledKc3 =
           readBundledKc3 ??
           (() => rootBundle.loadString(
             ShipSubtitleKc3Bundle.bundledAsset,
             cache: false,
           )) {
    accountSession = AccountSession();
    gameStateController = DisplayOnlyGameStateController(
      accountSession: accountSession,
    );
    battleController = DisplayOnlyBattleController(
      gameState: () => gameStateController.state,
    );
    moraleRecoveryTimerController = MoraleRecoveryTimerController();
    questCatalogController = createReadOnlyQuestCatalogController();
    expeditionSelectionStore = InMemoryExpeditionSelectionStore(
      accountSession: accountSession,
    );
    sortieMapSelectionStore = InMemorySortieMapSelectionStore();
    expTrackerStore = InMemoryExpTrackerStore(accountSession: accountSession);
    developmentRepository = DevelopmentRepository();
    developmentStateStore = InMemoryDevelopmentWorkbenchStateStore();
    _stateTransport.setHandler(_onRawMessage);
  }

  final DualScreenMessageTransport _stateTransport;
  final VoidCallback? onRequestMaster;
  final Future<void> Function(CustomFontDescriptor font) _customFontLoader;
  final Future<String> Function(String path) _readFileString;
  final Future<String> Function() _readBundledKc3;

  late final AccountSession accountSession;
  late final DisplayOnlyGameStateController gameStateController;
  late final DisplayOnlyBattleController battleController;
  late final MoraleRecoveryTimerController moraleRecoveryTimerController;
  late final QuestCatalogController questCatalogController;
  late final InMemoryExpeditionSelectionStore expeditionSelectionStore;
  late final InMemorySortieMapSelectionStore sortieMapSelectionStore;
  late final InMemoryExpTrackerStore expTrackerStore;
  late final DevelopmentRepository developmentRepository;
  late final InMemoryDevelopmentWorkbenchStateStore developmentStateStore;

  MasterProjection? _master;
  AccountProjection? _account;
  BattleProjection _battle = BattleProjection.empty;
  SortieExperienceProjection _sortieExperience =
      SortieExperienceProjection.empty;
  MoraleLookupProjection _moraleLookup = MoraleLookupProjection.empty;
  SettingsProjection _settings = const SettingsProjection();
  List<QuestCatalogEntry> _bundledQuestEntries = const <QuestCatalogEntry>[];
  EnemyCatalogController? _enemyCatalogController;
  ImprovementPlannerController? _improvementPlannerController;
  ShipSubtitleKc3Bundle? _kc3Bundle;
  String? _loadedKc3Key;
  final Map<String, int?> _loadedFontMtimes = <String, int?>{};

  int _lastSeq = 0;
  int _loadedMasterVersion = 0;
  int _currentGeneration = 0;
  Object? _lastDecodeError;
  bool _disposed = false;

  bool get hasMasterData => _master != null;
  int get loadedMasterVersion => _loadedMasterVersion;
  bool get hasAccountData => _account != null;
  AccountProjection? get account => _account;
  BattleProjection get battle => _battle;
  SortieExperienceProjection get sortieExperience => _sortieExperience;
  MoraleLookupProjection get moraleLookup => _moraleLookup;
  SettingsProjection get settings => _settings;
  EnemyCatalogController? get enemyCatalogController => _enemyCatalogController;
  ImprovementPlannerController? get improvementPlannerController =>
      _improvementPlannerController;
  ShipSubtitleKc3Bundle? get kc3Bundle => _kc3Bundle;
  Object? get lastDecodeError => _lastDecodeError;

  int get shipCount => _account?.shipCount ?? 0;
  int get equipmentCapacityUsed => _account?.equipmentCapacityUsed ?? 0;
  double? get senka => _account?.senka;
  int? get rank => _account?.rank;

  Future<void> initializeSubtitlesFallback() async {
    if (_kc3Bundle != null || _disposed) return;
    await _loadKc3Bundle(path: null, mtimeMs: null);
  }

  Future<void> initializeBundledCatalogs() async {
    if (_disposed) return;
    try {
      final loadedQuest = await const QuestCatalogStore(
        BundledOnlyQuestCatalogStorage(),
      ).loadBestAvailable();
      if (_disposed) return;
      _bundledQuestEntries = loadedQuest.dataset.catalog.entries;
      _refreshMergedQuestCatalog();
    } catch (_) {
      // Tolerated in headless unit tests without asset bundle.
    }

    final results = await Future.wait<Object?>([
      loadBundledEnemyCatalogController(),
      loadBundledImprovementPlannerController(accountSession),
    ]);
    if (_disposed) {
      (results[0] as EnemyCatalogController?)?.dispose();
      (results[1] as ImprovementPlannerController?)?.dispose();
      return;
    }
    _enemyCatalogController ??= results[0] as EnemyCatalogController?;
    _improvementPlannerController ??=
        results[1] as ImprovementPlannerController?;
    notifyListeners();
  }

  void _refreshMergedQuestCatalog() {
    final accountEntries =
        _account?.questCatalogEntries ?? const <QuestCatalogEntry>[];
    if (_bundledQuestEntries.isEmpty) {
      questCatalogController.replaceDataset(
        buildProjectedQuestCatalogDataset(accountEntries),
      );
      return;
    }
    final mergedById = <int, QuestCatalogEntry>{
      for (final entry in _bundledQuestEntries) entry.gameId: entry,
      for (final entry in accountEntries) entry.gameId: entry,
    };
    questCatalogController.replaceDataset(
      buildProjectedQuestCatalogDataset(mergedById.values.toList()),
    );
  }

  Future<Uint8List?> _onRawMessage(Uint8List bytes) async {
    applyWireBytes(bytes);
    return null;
  }

  /// Strictly decodes an incoming projection packet. Any malformed packet sets
  /// [lastDecodeError] and preserves the previous valid state.
  bool applyWireBytes(Uint8List bytes) {
    if (_disposed) return false;
    try {
      final envelope = DualScreenEnvelope.decodeBytes(bytes);
      return applyEnvelope(envelope);
    } on Object catch (error) {
      _lastDecodeError = error;
      notifyListeners();
      return false;
    }
  }

  bool applyEnvelope(DualScreenEnvelope envelope) {
    if (_disposed) return false;

    // Drop out-of-order packets while permitting explicit full resync (seq <= 1).
    if (envelope.seq != 1 && envelope.seq <= _lastSeq) {
      return false;
    }

    try {
      switch (envelope.kind) {
        case DualScreenMessageKind.master:
          final master = MasterProjection.fromJson(envelope.payload);
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _master = master;
          _loadedMasterVersion = envelope.masterVersion;
          _reapplyCombinedState();
          notifyListeners();
          return true;

        case DualScreenMessageKind.account:
          final account = AccountProjection.fromJson(envelope.payload);
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _syncScope(envelope.scope);
          _account = account;
          _reapplyCombinedState();
          moraleRecoveryTimerController.replaceAnchors(
            account.moraleRecoveryAnchors,
          );
          _refreshMergedQuestCatalog();
          if (envelope.masterVersion > 0 &&
              envelope.masterVersion != _loadedMasterVersion) {
            onRequestMaster?.call();
          }
          notifyListeners();
          return true;

        case DualScreenMessageKind.battle:
          if (envelope.scope.generation > 0 &&
              _currentGeneration > 0 &&
              envelope.scope.generation < _currentGeneration) {
            return false;
          }
          final battle = BattleProjection.fromJson(envelope.payload);
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _battle = battle;
          battleController.replaceProjection(battle);
          notifyListeners();
          return true;

        case DualScreenMessageKind.settings:
          final settings = SettingsProjection.fromJson(envelope.payload);
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _settings = settings;
          setFleetSelectorLabelModeSetting(settings.fleetSelectorLabelMode);
          setRepairFleetSelectorLabelModeSetting(
            settings.repairFleetSelectorLabelMode,
          );
          unawaited(_syncAssets(settings));
          notifyListeners();
          return true;

        case DualScreenMessageKind.sortieExperience:
          if (envelope.scope.generation > 0 &&
              _currentGeneration > 0 &&
              envelope.scope.generation < _currentGeneration) {
            return false;
          }
          final sortieExp = SortieExperienceProjection.fromJson(
            envelope.payload,
          );
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _sortieExperience = sortieExp;
          notifyListeners();
          return true;

        case DualScreenMessageKind.moraleLookup:
          if (envelope.scope.generation > 0 &&
              _currentGeneration > 0 &&
              envelope.scope.generation < _currentGeneration) {
            return false;
          }
          final morale = MoraleLookupProjection.fromJson(envelope.payload);
          _lastSeq = envelope.seq;
          _lastDecodeError = null;
          _moraleLookup = morale;
          notifyListeners();
          return true;
      }
    } on Object catch (error) {
      _lastDecodeError = error;
      notifyListeners();
      return false;
    }
  }

  void _syncScope(DualScreenScope scope) {
    final prevMember = accountSession.current.memberId;
    if (scope.memberId <= 0) {
      if (accountSession.current.isKnown ||
          scope.generation != _currentGeneration) {
        accountSession.reset();
        _battle = BattleProjection.empty;
        battleController.replaceProjection(_battle);
        _sortieExperience = SortieExperienceProjection.empty;
        _moraleLookup = MoraleLookupProjection.empty;
      }
    } else if (prevMember != scope.memberId) {
      accountSession.selectMember(scope.memberId);
      _battle = BattleProjection.empty;
      battleController.replaceProjection(_battle);
      _sortieExperience = SortieExperienceProjection.empty;
      _moraleLookup = MoraleLookupProjection.empty;
    }
    _currentGeneration = scope.generation;
  }

  void _reapplyCombinedState() {
    final account = _account;
    final master = _master;
    if (account == null && master == null) {
      gameStateController.replaceProjectedState(GameState.empty);
      battleController.notifyGameStateChanged();
      return;
    }
    final nextState = account != null
        ? account.toGameState(
            master ??
                const MasterProjection(
                  masterShips: {},
                  masterShipTypes: {},
                  masterSlotItems: {},
                  masterSlotItemTypes: {},
                  masterMissions: {},
                  masterMapInfos: {},
                  masterMapAreas: {},
                ),
          )
        : GameState(
            masterShips: master!.masterShips,
            masterShipTypes: master.masterShipTypes,
            masterSlotItems: master.masterSlotItems,
            masterSlotItemTypes: master.masterSlotItemTypes,
            expansionSlotEquipmentTypeIds: master.expansionSlotEquipmentTypeIds,
            expansionSlotSpecialRules: master.expansionSlotSpecialRules,
            expansionSlotLimitsByShipId: master.expansionSlotLimitsByShipId,
            hasEquipmentCompatibilityData: master.hasEquipmentCompatibilityData,
            masterMissions: master.masterMissions,
            masterMapInfos: master.masterMapInfos,
            masterMapAreas: master.masterMapAreas,
            hasMasterData: master.masterShips.isNotEmpty,
          );
    gameStateController.replaceProjectedState(
      nextState,
      anchorageRepairStartedAt: account?.anchorageRepairStartedAt,
      nosakiSparkleStartedAt: account?.nosakiSparkleStartedAt,
    );
    battleController.notifyGameStateChanged();
  }

  Future<void> _syncAssets(SettingsProjection settings) async {
    for (final projected in settings.customFonts) {
      final key = projected.descriptor.id;
      if (!_loadedFontMtimes.containsKey(key) ||
          _loadedFontMtimes[key] != projected.mtimeMs) {
        try {
          await _customFontLoader(projected.descriptor);
          _loadedFontMtimes[key] = projected.mtimeMs;
        } catch (_) {
          // Font failure falls back cleanly to system/regional font.
        }
      }
    }
    await _loadKc3Bundle(
      path: settings.kc3BundlePath,
      mtimeMs: settings.kc3BundleMtimeMs,
    );
  }

  Future<void> _loadKc3Bundle({
    required String? path,
    required int? mtimeMs,
  }) async {
    final key = '${path ?? "bundled"}:${mtimeMs ?? 0}';
    if (_loadedKc3Key == key && _kc3Bundle != null) return;
    _loadedKc3Key = key;
    if (path != null && path.isNotEmpty) {
      try {
        final raw = await _readFileString(path);
        final parsed = ShipSubtitleKc3Bundle.fromJsonString(raw);
        if (!_disposed) {
          _kc3Bundle = parsed;
          notifyListeners();
        }
        return;
      } catch (_) {
        // Fall through to bundled asset fallback per v1.3 §5.3.
      }
    }
    try {
      final bundledRaw = await _readBundledKc3();
      final parsed = ShipSubtitleKc3Bundle.fromJsonString(bundledRaw);
      if (!_disposed) {
        _kc3Bundle = parsed;
        notifyListeners();
      }
    } catch (_) {
      // Missing asset in headless unit tests is tolerated.
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stateTransport.setHandler(null);
    _enemyCatalogController?.dispose();
    _improvementPlannerController?.dispose();
    battleController.dispose();
    gameStateController.dispose();
    questCatalogController.dispose();
    super.dispose();
  }
}

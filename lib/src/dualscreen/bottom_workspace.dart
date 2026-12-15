import 'dart:async';

import 'package:flutter/material.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../development/development_workbench_state_store.dart';
import '../expedition/expedition_strings.dart';
import '../fleet/anchorage_repair_view.dart';
import '../fleet/construction_summary_card.dart';
import '../fleet/expedition_summary_card.dart';
import '../fleet/fleet_information_center.dart';
import '../fleet/fleet_summary_card.dart';
import '../fleet/fleet_ui_strings.dart';
import '../fleet/land_base_summary_card.dart';
import '../fleet/pre_sortie_check_summary.dart';
import '../fleet/repair_summary_card.dart';
import '../fleet/resource_grid.dart';
import '../improvement/improvement_planner_controller.dart';
import '../inventory/owned_inventory_page.dart';
import '../layout/panel_style.dart';
import '../layout/ui_scale.dart';
import '../performance/second_tick_scope.dart';
import '../quest/pinned_quests_summary.dart';
import '../quest/quest_center_page.dart';
import '../settings/battle_prediction_settings.dart';
import '../settings/battle_status_effect_settings.dart';
import '../settings/display_mode_store.dart';
import '../settings/header_resource_settings.dart';
import '../theme/app_palette.dart';
import '../toolbox/exp_calc/exp_calc_page.dart';
import '../toolbox/fleet_export_page.dart';
import '../toolbox/morale_lookup_page.dart';
import '../toolbox/morale_lookup_strings.dart';
import '../toolbox/sortie_map_query/sortie_map_catalog.dart';
import '../toolbox/sortie_map_query/sortie_map_query_page.dart';
import '../toolbox/sortie_map_query/sortie_map_query_strings.dart';
import '../widgets/lazy_indexed_stack.dart';
import 'bottom_battle_card.dart';
import 'bottom_command_client.dart';
import 'bottom_layout.dart';
import 'bottom_sortie_experience_card.dart';
import 'bottom_state_store.dart';

class BottomWorkspace extends StatefulWidget {
  const BottomWorkspace({
    super.key,
    required this.store,
    required this.commandClient,
  });

  final BottomStateStore store;
  final BottomCommandClient commandClient;

  @override
  State<BottomWorkspace> createState() => _BottomWorkspaceState();
}

class _BottomWorkspaceState extends State<BottomWorkspace> {
  BottomPrimarySection _section = BottomPrimarySection.dashboard;
  BottomWorkspaceTab _tab = BottomWorkspaceTab.fleet;
  int _wideRightTab =
      0; // 0: Experience, 1: Expedition, 2: Docks, 3: Base/Quests

  // Port hub state (local to bottom screen; never touches top screen WebView).
  FleetInformationPage _portPage = FleetInformationPage.fleet;
  int _portFleetId = 1;
  ExpeditionSummaryMode _portExpeditionMode = ExpeditionSummaryMode.summary;
  RepairCenterMode _portRepairMode = RepairCenterMode.dock;
  ConstructionCenterMode _portConstructionMode =
      ConstructionCenterMode.construction;
  DevelopmentWorkbenchMode _portDevelopmentMode =
      DevelopmentWorkbenchMode.calculator;

  // Quests hub state.
  QuestCenterMode _questMode = QuestCenterMode.active;
  bool _questTranslationEnabled = false;
  final QuestFilterController _questFilters = QuestFilterController();
  int? _questInitialId;
  int _questOpenRequest = 0;

  // Toolbox hub state.
  int _toolboxTab = 0; // 0: Map query, 1: Exp calc, 2: Fleet export

  // Records & inventory state.
  bool _inventoryShowShips = true;
  bool _inventoryShowOwned = true;

  final Set<String> _collapsedCards = <String>{};
  String? _feedbackText;
  bool _feedbackIsError = false;
  Timer? _feedbackTimer;

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _questFilters.dispose();
    super.dispose();
  }

  void _toggleCard(String id) {
    setState(() {
      if (!_collapsedCards.remove(id)) {
        _collapsedCards.add(id);
      }
    });
  }

  void _openPortPage(
    FleetInformationPage page, {
    int? fleetId,
    ExpeditionSummaryMode? expeditionMode,
    RepairCenterMode? repairMode,
    ConstructionCenterMode? constructionMode,
  }) {
    setState(() {
      _section = BottomPrimarySection.port;
      _portPage = page;
      if (fleetId != null) _portFleetId = fleetId;
      if (expeditionMode != null) _portExpeditionMode = expeditionMode;
      if (repairMode != null) _portRepairMode = repairMode;
      if (constructionMode != null) _portConstructionMode = constructionMode;
    });
  }

  void _openQuestCenter(int questId) {
    setState(() {
      _section = BottomPrimarySection.quests;
      _questInitialId = questId;
      _questOpenRequest++;
    });
  }

  void _showFeedback(String text, {bool isError = false}) {
    _feedbackTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _feedbackText = text;
      _feedbackIsError = isError;
    });
    _feedbackTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _feedbackText = null);
    });
  }

  Future<void> _sendReloadFrame(AppLocalizations l10n) async {
    final res = await widget.commandClient.reloadGameFrame();
    if (!mounted) return;
    if (res.ok) {
      _showFeedback(l10n.dualScreenReloadPending);
    } else {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  Future<void> _sendToggleFullscreen(AppLocalizations l10n) async {
    final res = await widget.commandClient.toggleFullscreen();
    if (!mounted) return;
    if (!res.ok) {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  Future<void> _sendToggleMute(AppLocalizations l10n) async {
    final targetMuted = !widget.store.settings.audioMuted;
    final res = await widget.commandClient.setMuted(targetMuted);
    if (!mounted) return;
    if (res.ok) {
      final muted = res.data['muted'] == true;
      _showFeedback(
        muted ? l10n.dualScreenAudioMuted : l10n.dualScreenAudioUnmuted,
      );
    } else {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  Future<void> _sendScreenshot(AppLocalizations l10n) async {
    _showFeedback(l10n.screenshotSaving);
    final res = await widget.commandClient.captureScreenshot();
    if (!mounted) return;
    if (res.ok) {
      final path = (res.data['path'] as String?) ?? '';
      _showFeedback(
        path.isNotEmpty
            ? l10n.screenshotSaved(path)
            : l10n.dualScreenActionDone,
      );
    } else {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  Future<void> _sendSleepScreen(AppLocalizations l10n) async {
    final res = await widget.commandClient.sleepBottomScreen();
    if (!mounted) return;
    if (!res.ok) {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  Future<void> _sendOpenTopPage(String pageKey, AppLocalizations l10n) async {
    final res = await widget.commandClient.openPage(pageKey);
    if (!mounted) return;
    if (!res.ok) {
      _showFeedback(_errorLabel(l10n, res.error), isError: true);
    }
  }

  String _errorLabel(AppLocalizations l10n, String? code) => switch (code) {
    'webview_not_found' => l10n.dualScreenNeedGamePage,
    'audio_unavailable' => l10n.dualScreenAudioUnavailable,
    'timeout' => l10n.dualScreenCommandTimeout,
    _ => l10n.dualScreenCommandFailed,
  };

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));

    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, widget.commandClient]),
      builder: (context, _) {
        final store = widget.store;
        final settings = store.settings;
        final visibleItems = settings.visibleHeaderResourceIds
            .where((id) => id != headerGameRefreshId)
            .toList(growable: false);
        final orderedItems = settings.headerResourceOrder
            .where((id) => id != headerGameRefreshId)
            .toList(growable: false);
        final isFlat = settings.uiDisplaySize.isMinimal;

        return PanelStyleScope(
          style: isFlat ? PanelStyle.flat : PanelStyle.card,
          // Deliberately fix bottom UiScale to 1.0 (v1.3 §5.5).
          child: UiScale(
            scale: 1.0,
            child: Scaffold(
              backgroundColor: appColor(context, const Color(0xff0a1823)),
              body: SafeArea(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _LeftNavigationRail(
                      current: _section,
                      audioMuted: settings.audioMuted,
                      audioEnabled: settings.audioCanToggle,
                      gameFullscreen: settings.gameFullscreen,
                      l10n: l10n,
                      onSelectSection: (section) =>
                          setState(() => _section = section),
                      onToggleMute: () => unawaited(_sendToggleMute(l10n)),
                      onScreenshot: () => unawaited(_sendScreenshot(l10n)),
                      onToggleFullscreen: () =>
                          unawaited(_sendToggleFullscreen(l10n)),
                      onReloadFrame: () => unawaited(_sendReloadFrame(l10n)),
                      onSleepScreen: () => unawaited(_sendSleepScreen(l10n)),
                      onOpenSettings: () =>
                          unawaited(_sendOpenTopPage('settings', l10n)),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, contentConstraints) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                              child: CompactResourceBar(
                                key: const Key('bottom-resource-bar'),
                                state: store.gameStateController.state,
                                senka: store.senka,
                                rank: store.rank,
                                anchorageRepairStartedAt: store
                                    .gameStateController
                                    .anchorageRepairStartedAt,
                                nosakiSparkleStartedAt: store
                                    .gameStateController
                                    .nosakiSparkleStartedAt,
                                settingsController: null,
                                shipCountOverride: store.shipCount,
                                equipmentCapacityUsedOverride:
                                    store.equipmentCapacityUsed,
                                visibleItemIds: visibleItems,
                                itemOrder: orderedItems,
                                allowEdit: false,
                                uiSize: settings.uiDisplaySize,
                                flatStyle: isFlat,
                                onFrameRefreshTap: () =>
                                    unawaited(_sendReloadFrame(l10n)),
                              ),
                            ),
                            if (store.lastDecodeError != null)
                              _NoticeBanner(
                                key: const Key('bottom-decode-error-banner'),
                                text: l10n.dualScreenSyncError,
                                isError: true,
                              ),
                            if (_feedbackText case final notice?)
                              _NoticeBanner(
                                key: const Key('bottom-status-banner'),
                                text: notice,
                                isError: _feedbackIsError,
                              ),
                            Expanded(
                              child:
                                  !store.hasMasterData &&
                                      !store.hasAccountData &&
                                      _section == BottomPrimarySection.dashboard
                                  ? _WaitingSyncView(l10n: l10n)
                                  : _buildSectionBody(
                                      context,
                                      l10n,
                                      contentConstraints.biggest,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionBody(
    BuildContext context,
    AppLocalizations l10n,
    Size contentSize,
  ) {
    return switch (_section) {
      BottomPrimarySection.dashboard =>
        classifyBottomWorkspace(
                  contentSize,
                  widget.store.settings.dualScreenSettings.bottomLayoutMode,
                ) ==
                BottomWorkspaceClass.wide
            ? _buildWideDashboard(context, l10n)
            : _buildCompactDashboard(context, l10n),
      BottomPrimarySection.port => _buildPortWorkspace(context, l10n),
      BottomPrimarySection.quests => _buildQuestsWorkspace(context, l10n),
      BottomPrimarySection.toolbox => _buildToolboxWorkspace(context, l10n),
      BottomPrimarySection.records => _buildRecordsWorkspace(context, l10n),
    };
  }

  Widget _buildCompactDashboard(BuildContext context, AppLocalizations l10n) {
    return Column(
      key: const Key('bottom-compact-layout'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: _buildCompactTabContent(context, _tab),
          ),
        ),
        _CompactTabBar(
          current: _tab,
          l10n: l10n,
          onSelect: (tab) => setState(() => _tab = tab),
        ),
      ],
    );
  }

  Widget _buildWideDashboard(BuildContext context, AppLocalizations l10n) {
    return Row(
      key: const Key('bottom-wide-layout'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 55,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildFleetCard(),
                const SizedBox(height: 8),
                _buildPreSortieCard(),
                const SizedBox(height: 8),
                _buildBattleCard(),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 45,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _SubTabChip(
                      key: const Key('bottom-dashboard-tab-experience'),
                      label: l10n.dualScreenTabExperience,
                      selected: _wideRightTab == 0,
                      onTap: () => setState(() => _wideRightTab = 0),
                    ),
                    _SubTabChip(
                      key: const Key('bottom-dashboard-tab-expedition'),
                      label: l10n.briefingTabExpedition,
                      selected: _wideRightTab == 1,
                      onTap: () => setState(() => _wideRightTab = 1),
                    ),
                    _SubTabChip(
                      key: const Key('bottom-dashboard-tab-docks'),
                      label: l10n.briefingTabRepair,
                      selected: _wideRightTab == 2,
                      onTap: () => setState(() => _wideRightTab = 2),
                    ),
                    _SubTabChip(
                      key: const Key('bottom-dashboard-tab-base-quests'),
                      label: l10n.briefingTabQuests,
                      selected: _wideRightTab == 3,
                      onTap: () => setState(() => _wideRightTab = 3),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 0, 8, 8),
                  child: switch (_wideRightTab) {
                    0 => _buildSortieExperienceCard(),
                    1 => _buildExpeditionCard(),
                    2 => _buildDocksSection(),
                    _ => _buildBaseQuestsSection(),
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactTabContent(BuildContext context, BottomWorkspaceTab tab) {
    return switch (tab) {
      BottomWorkspaceTab.fleet => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFleetCard(),
          const SizedBox(height: 8),
          _buildPreSortieCard(),
        ],
      ),
      BottomWorkspaceTab.battle => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildBattleCard(),
          const SizedBox(height: 8),
          _buildSortieExperienceCard(),
        ],
      ),
      BottomWorkspaceTab.expedition => _buildExpeditionCard(),
      BottomWorkspaceTab.docks => _buildDocksSection(),
      BottomWorkspaceTab.baseQuests => _buildBaseQuestsSection(),
    };
  }

  Widget _buildPortWorkspace(BuildContext context, AppLocalizations l10n) {
    final s = widget.store.settings;
    final expStrings = ExpeditionStrings.of(context);
    return Column(
      key: const Key('bottom-workspace-port'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _SubTabChip(
                  key: const Key('bottom-port-tab-fleet'),
                  label: l10n.fleet,
                  selected: _portPage == FleetInformationPage.fleet,
                  onTap: () =>
                      setState(() => _portPage = FleetInformationPage.fleet),
                ),
                const SizedBox(width: 6),
                _SubTabChip(
                  key: const Key('bottom-port-tab-expedition'),
                  label: l10n.expedition,
                  selected: _portPage == FleetInformationPage.expedition,
                  onTap: () => setState(
                    () => _portPage = FleetInformationPage.expedition,
                  ),
                ),
                const SizedBox(width: 6),
                _SubTabChip(
                  key: const Key('bottom-port-tab-repair'),
                  label: l10n.repair,
                  selected: _portPage == FleetInformationPage.repair,
                  onTap: () =>
                      setState(() => _portPage = FleetInformationPage.repair),
                ),
                const SizedBox(width: 6),
                _SubTabChip(
                  key: const Key('bottom-port-tab-construction'),
                  label: l10n.construction,
                  selected: _portPage == FleetInformationPage.construction,
                  onTap: () => setState(
                    () => _portPage = FleetInformationPage.construction,
                  ),
                ),
                if (_portPage == FleetInformationPage.fleet) ...[
                  for (final fleet
                      in widget.store.gameStateController.state.fleets) ...[
                    const SizedBox(width: 6),
                    _SubTabChip(
                      key: Key('bottom-port-fleet-${fleet.id}'),
                      label: fleet.name.isEmpty ? '#${fleet.id}' : fleet.name,
                      selected: _portFleetId == fleet.id,
                      onTap: () => setState(() => _portFleetId = fleet.id),
                    ),
                  ],
                ],
                if (_portPage == FleetInformationPage.expedition) ...[
                  const SizedBox(width: 10),
                  _SubTabChip(
                    key: const Key('bottom-port-exp-mode-summary'),
                    label: expStrings.modeProgress,
                    selected:
                        _portExpeditionMode == ExpeditionSummaryMode.summary,
                    onTap: () => setState(
                      () => _portExpeditionMode = ExpeditionSummaryMode.summary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    key: const Key('bottom-port-exp-mode-check'),
                    label: expStrings.modeCheck,
                    selected:
                        _portExpeditionMode == ExpeditionSummaryMode.check,
                    onTap: () => setState(
                      () => _portExpeditionMode = ExpeditionSummaryMode.check,
                    ),
                  ),
                ],
                if (_portPage == FleetInformationPage.repair) ...[
                  const SizedBox(width: 10),
                  _SubTabChip(
                    key: const Key('bottom-port-repair-dock'),
                    label: fleetText(context, FleetUiKeys.dockShort),
                    selected: _portRepairMode == RepairCenterMode.dock,
                    onTap: () =>
                        setState(() => _portRepairMode = RepairCenterMode.dock),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    key: const Key('bottom-port-repair-anchorage'),
                    label: fleetText(context, FleetUiKeys.anchorageShort),
                    selected: _portRepairMode == RepairCenterMode.anchorage,
                    onTap: () => setState(
                      () => _portRepairMode = RepairCenterMode.anchorage,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    key: const Key('bottom-port-repair-nosaki'),
                    label: fleetText(context, FleetUiKeys.nosakiShort),
                    selected: _portRepairMode == RepairCenterMode.nosaki,
                    onTap: () => setState(
                      () => _portRepairMode = RepairCenterMode.nosaki,
                    ),
                  ),
                ],
                if (_portPage == FleetInformationPage.construction) ...[
                  const SizedBox(width: 10),
                  _SubTabChip(
                    key: const Key('bottom-port-con-dock'),
                    label: l10n.construction,
                    selected:
                        _portConstructionMode ==
                        ConstructionCenterMode.construction,
                    onTap: () => setState(
                      () => _portConstructionMode =
                          ConstructionCenterMode.construction,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    key: const Key('bottom-port-con-dev'),
                    label: l10n.development,
                    selected:
                        _portConstructionMode ==
                        ConstructionCenterMode.development,
                    onTap: () => setState(
                      () => _portConstructionMode =
                          ConstructionCenterMode.development,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    key: const Key('bottom-port-con-imp'),
                    label: l10n.improvement,
                    selected:
                        _portConstructionMode ==
                        ConstructionCenterMode.improvement,
                    onTap: () => setState(
                      () => _portConstructionMode =
                          ConstructionCenterMode.improvement,
                    ),
                  ),
                ],
                if (_portPage == FleetInformationPage.construction &&
                    _portConstructionMode ==
                        ConstructionCenterMode.development) ...[
                  const SizedBox(width: 8),
                  _SubTabChip(
                    label: l10n.developmentCalculator,
                    selected:
                        _portDevelopmentMode ==
                        DevelopmentWorkbenchMode.calculator,
                    onTap: () => setState(
                      () => _portDevelopmentMode =
                          DevelopmentWorkbenchMode.calculator,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _SubTabChip(
                    label: l10n.developmentFormula,
                    selected:
                        _portDevelopmentMode ==
                        DevelopmentWorkbenchMode.formula,
                    onTap: () => setState(
                      () => _portDevelopmentMode =
                          DevelopmentWorkbenchMode.formula,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: FleetInformationCenter(
            controller: widget.store.gameStateController,
            page: _portPage,
            initialFleetId: _portFleetId,
            onFleetSelected: (fleetId) =>
                setState(() => _portFleetId = fleetId),
            showContextHeader: false,
            expeditionMode: _portExpeditionMode,
            onExpeditionModeChanged: (mode) =>
                setState(() => _portExpeditionMode = mode),
            repairMode: _portRepairMode,
            onRepairModeChanged: (mode) =>
                setState(() => _portRepairMode = mode),
            showRepairModeTabs: false,
            damagePulseMode: s.battleStatusEffects.pulseFilterFor(
              BattleEffectSurface.fleet,
            ),
            moraleSparkleMode: s.battleStatusEffects.sparkleModeFor(
              BattleEffectSurface.fleet,
            ),
            constructionMode: _portConstructionMode,
            developmentRepository: widget.store.developmentRepository,
            developmentStateStore: widget.store.developmentStateStore,
            developmentMode: _portDevelopmentMode,
            onDevelopmentModeChanged: (mode) =>
                setState(() => _portDevelopmentMode = mode),
            improvementController: widget.store.improvementPlannerController,
            moraleRecoveryTimerController:
                widget.store.moraleRecoveryTimerController,
            expeditionSelectionStore: widget.store.expeditionSelectionStore,
            accountSession: widget.store.accountSession,
          ),
        ),
      ],
    );
  }

  Widget _buildQuestsWorkspace(BuildContext context, AppLocalizations l10n) {
    return Column(
      key: const Key('bottom-workspace-quests'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          child: Align(
            alignment: Alignment.centerRight,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: QuestHeaderControls(
                mode: _questMode,
                filters: _questFilters,
                onModeChanged: (mode) => setState(() => _questMode = mode),
                translationEnabled: _questTranslationEnabled,
                onTranslationChanged: (enabled) =>
                    setState(() => _questTranslationEnabled = enabled),
                compactTranslation: true,
              ),
            ),
          ),
        ),
        Expanded(
          child: QuestCenterPage(
            controller: widget.store.gameStateController,
            catalogController: widget.store.questCatalogController,
            initialQuestId: _questInitialId,
            questOpenRequest: _questOpenRequest,
            showTitle: false,
            displayMode: DisplayMode.auto,
            mode: _questMode,
            filterController: _questFilters,
            translationEnabled: _questTranslationEnabled,
            onTranslationChanged: (enabled) =>
                setState(() => _questTranslationEnabled = enabled),
            onModeChanged: (mode) => setState(() => _questMode = mode),
          ),
        ),
      ],
    );
  }

  Widget _buildToolboxWorkspace(BuildContext context, AppLocalizations l10n) {
    final mapTitle = SortieMapQueryStrings.of(context).title;
    final state = widget.store.gameStateController.state;
    return Column(
      key: const Key('bottom-workspace-toolbox'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _SubTabChip(
                key: const Key('bottom-toolbox-tab-map'),
                label: mapTitle,
                selected: _toolboxTab == 0,
                onTap: () => setState(() => _toolboxTab = 0),
              ),
              _SubTabChip(
                key: const Key('bottom-toolbox-tab-expcalc'),
                label: l10n.expCalculator,
                selected: _toolboxTab == 1,
                onTap: () => setState(() => _toolboxTab = 1),
              ),
              _SubTabChip(
                key: const Key('bottom-toolbox-tab-export'),
                label: l10n.fleetExport,
                selected: _toolboxTab == 2,
                onTap: () => setState(() => _toolboxTab = 2),
              ),
              _SubTabChip(
                key: const Key('bottom-toolbox-tab-morale'),
                label: MoraleLookupStrings.of(context).title,
                selected: _toolboxTab == 3,
                onTap: () => setState(() => _toolboxTab = 3),
              ),
            ],
          ),
        ),
        Expanded(
          child: LazyIndexedStack(
            index: _toolboxTab,
            children: [
              SortieMapQueryPage(
                state: state,
                visible:
                    _section == BottomPrimarySection.toolbox &&
                    _toolboxTab == 0,
                catalogLoader: SortieMapCatalog.loadAsset,
                enemyCatalogController: widget.store.enemyCatalogController,
                selectionStore: widget.store.sortieMapSelectionStore,
              ),
              ExpCalcPage(
                state: state,
                store: widget.store.expTrackerStore,
                catalogLoader: SortieMapCatalog.loadAsset,
              ),
              FleetExportPage(state: state),
              SecondTickBuilder(
                enabled:
                    _section == BottomPrimarySection.toolbox &&
                    _toolboxTab == 3,
                builder: (context, now, _) {
                  final morale = widget.store.moraleLookup;
                  return MoraleLookupPage(
                    key: ValueKey(state.memberId),
                    state: state,
                    teams: morale.toTeamViews(state.masterShips, now: now),
                    presetsLoaded: morale.presetsLoaded,
                    onTrackChanged: (teamId, tracked) => unawaited(
                      widget.commandClient.setMoraleTracked(teamId, tracked),
                    ),
                    onThresholdChanged: (teamId, threshold) => unawaited(
                      widget.commandClient.setMoraleThreshold(
                        teamId,
                        threshold,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRecordsWorkspace(BuildContext context, AppLocalizations l10n) {
    return Column(
      key: const Key('bottom-workspace-records'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SubTabChip(
                key: const Key('bottom-records-tab-ships'),
                label: l10n.dualScreenInventoryShips,
                selected: _inventoryShowShips,
                onTap: () => setState(() => _inventoryShowShips = true),
              ),
              _SubTabChip(
                key: const Key('bottom-records-tab-equipment'),
                label: l10n.dualScreenInventoryEquipment,
                selected: !_inventoryShowShips,
                onTap: () => setState(() => _inventoryShowShips = false),
              ),
              _SubTabChip(
                key: const Key('bottom-records-tab-owned'),
                label: l10n.inventoryOwned,
                selected: _inventoryShowOwned,
                onTap: () => setState(() => _inventoryShowOwned = true),
              ),
              _SubTabChip(
                key: const Key('bottom-records-tab-unowned'),
                label: l10n.inventoryUnowned,
                selected: !_inventoryShowOwned,
                onTap: () => setState(() => _inventoryShowOwned = false),
              ),
              _SubTabChip(
                key: const Key('bottom-records-open-senka'),
                label: l10n.dualScreenRecordsOpenSenka,
                selected: false,
                onTap: () => unawaited(_sendOpenTopPage('senka', l10n)),
              ),
              _SubTabChip(
                key: const Key('bottom-records-open-logbook'),
                label: l10n.dualScreenRecordsOpenLogbook,
                selected: false,
                onTap: () => unawaited(_sendOpenTopPage('logbook', l10n)),
              ),
            ],
          ),
        ),
        Expanded(
          child: OwnedInventoryPage(
            controller: widget.store.gameStateController,
            accountSession: widget.store.accountSession,
            showOwned: _inventoryShowOwned,
            onOwnershipChanged: (value) =>
                setState(() => _inventoryShowOwned = value),
            showShips: _inventoryShowShips,
            onSectionChanged: (value) =>
                setState(() => _inventoryShowShips = value),
            showSectionControl: false,
          ),
        ),
      ],
    );
  }

  Widget _buildFleetCard() {
    final s = widget.store.settings;
    return FleetSummaryCard(
      controller: widget.store.gameStateController,
      collapsed: _collapsedCards.contains('fleet'),
      onToggleCollapse: () => _toggleCard('fleet'),
      onOpenFleet: (fleetId) =>
          _openPortPage(FleetInformationPage.fleet, fleetId: fleetId),
      damagePulseFilter: s.battleStatusEffects.pulseFilterFor(
        BattleEffectSurface.fleet,
      ),
      moraleSparkleMode: s.battleStatusEffects.sparkleModeFor(
        BattleEffectSurface.fleet,
      ),
      moraleRecoveryTimerController: widget.store.moraleRecoveryTimerController,
      visible: s.fleetDisplayFields.difference(const {'portrait'}),
      shipTypeLabelMode: s.fleetShipTypeLabelMode,
      showLogo: s.moduleShowLogo['fleet'] ?? true,
      showTitle: s.moduleShowName['fleet'] ?? true,
      onOpenDisplaySettings: null,
    );
  }

  Widget _buildPreSortieCard() {
    final s = widget.store.settings;
    return PreSortieCheckSummary(
      controller: widget.store.gameStateController,
      settingsController: null,
      collapsed: _collapsedCards.contains('pre_sortie'),
      onToggleCollapse: () => _toggleCard('pre_sortie'),
      onOpenFleet: (fleetId) =>
          _openPortPage(FleetInformationPage.fleet, fleetId: fleetId),
      showLogo: s.moduleShowLogo['pre_sortie'] ?? true,
      showTitle: s.moduleShowName['pre_sortie'] ?? true,
      onOpenDisplaySettings: null,
    );
  }

  Widget _buildBattleCard() {
    final s = widget.store.settings;
    final battleFields =
        s.moduleDisplayFields['battle'] ??
        const <String>{'sortieMap', 'enemyPreview', 'predictionResult'};
    return BottomBattleCard(
      controller: widget.store.battleController,
      collapsed: _collapsedCards.contains('battle'),
      onToggleCollapse: () => _toggleCard('battle'),
      damagePulseMode: s.battleStatusEffects.pulseFilterFor(
        BattleEffectSurface.prediction,
      ),
      showLastFormationHint: s.battleShowLastFormationHint,
      sectionOrder: s.battleSectionOrder,
      visibleSections: [
        for (final section in BattlePredictionSection.values)
          if (battleFields.contains(section.name)) section,
      ],
      showLogo: s.moduleShowLogo['battle'] ?? true,
      showTitle: s.moduleShowName['battle'] ?? true,
    );
  }

  Widget _buildSortieExperienceCard() {
    final s = widget.store.settings;
    return BottomSortieExperienceCard(
      projection: widget.store.sortieExperience,
      gameState: widget.store.gameStateController.state,
      collapsed: _collapsedCards.contains('sortie_experience'),
      onToggleCollapse: () => _toggleCard('sortie_experience'),
      showLogo: s.moduleShowLogo['sortie_experience'] ?? true,
      showTitle: s.moduleShowName['sortie_experience'] ?? true,
    );
  }

  Widget _buildExpeditionCard() {
    final s = widget.store.settings;
    return ExpeditionSummaryCard(
      controller: widget.store.gameStateController,
      collapsed: _collapsedCards.contains('expedition'),
      onToggleCollapse: () => _toggleCard('expedition'),
      onOpenExpedition: () => _openPortPage(
        FleetInformationPage.expedition,
        expeditionMode: ExpeditionSummaryMode.summary,
      ),
      onOpenExpeditionCheck: (fleetId) => _openPortPage(
        FleetInformationPage.expedition,
        fleetId: fleetId,
        expeditionMode: ExpeditionSummaryMode.check,
      ),
      visible:
          (s.moduleDisplayFields['expedition'] ??
                  const {'fleet', 'number', 'name', 'time'})
              .difference(const {'portrait'}),
      showLogo: s.moduleShowLogo['expedition'] ?? true,
      showTitle: s.moduleShowName['expedition'] ?? true,
      onOpenDisplaySettings: null,
      selectionStore: widget.store.expeditionSelectionStore,
      accountSession: widget.store.accountSession,
    );
  }

  Widget _buildDocksSection() {
    final s = widget.store.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepairSummaryCard(
          controller: widget.store.gameStateController,
          collapsed: _collapsedCards.contains('repair'),
          onToggleCollapse: () => _toggleCard('repair'),
          onOpenRepair: (destination) => _openPortPage(
            FleetInformationPage.repair,
            fleetId: destination.fleetId,
            repairMode: destination.mode,
          ),
          visible: (s.moduleDisplayFields['repair'] ?? const {'empty'})
              .difference(const {'portrait'}),
          showLogo: s.moduleShowLogo['repair'] ?? true,
          showTitle: s.moduleShowName['repair'] ?? true,
          onOpenDisplaySettings: null,
        ),
        const SizedBox(height: 8),
        ConstructionSummaryCard(
          controller: widget.store.gameStateController,
          collapsed: _collapsedCards.contains('construction'),
          onToggleCollapse: () => _toggleCard('construction'),
          onOpenConstruction: () => _openPortPage(
            FleetInformationPage.construction,
            constructionMode: ConstructionCenterMode.construction,
          ),
          visible: (s.moduleDisplayFields['construction'] ?? const {'empty'})
              .difference(const {'portrait'}),
          showLogo: s.moduleShowLogo['construction'] ?? true,
          showTitle: s.moduleShowName['construction'] ?? true,
          onOpenDisplaySettings: null,
        ),
      ],
    );
  }

  Widget _buildBaseQuestsSection() {
    final s = widget.store.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LandBaseSummaryCard(
          controller: widget.store.gameStateController,
          collapsed: _collapsedCards.contains('land_base'),
          onToggleCollapse: () => _toggleCard('land_base'),
          damagePulseMode: s.battleStatusEffects.pulseFilterFor(
            BattleEffectSurface.fleet,
          ),
          visible:
              (s.moduleDisplayFields['land_base'] ??
                      const {'bars', 'airPower', 'range'})
                  .difference(const {'portrait'}),
          showLogo: s.moduleShowLogo['land_base'] ?? true,
          showTitle: s.moduleShowName['land_base'] ?? true,
          onOpenDisplaySettings: null,
        ),
        const SizedBox(height: 8),
        PinnedQuestsSummary(
          controller: widget.store.gameStateController,
          catalogController: widget.store.questCatalogController,
          collapsed: _collapsedCards.contains('quests'),
          onToggleCollapse: () => _toggleCard('quests'),
          onOpenQuest: _openQuestCenter,
          visible:
              s.moduleDisplayFields['quests'] ??
              const {'type', 'number', 'name', 'progress'},
          showLogo: s.moduleShowLogo['quests'] ?? true,
          showTitle: s.moduleShowName['quests'] ?? true,
          onOpenDisplaySettings: null,
        ),
      ],
    );
  }
}

class _LeftNavigationRail extends StatelessWidget {
  const _LeftNavigationRail({
    required this.current,
    required this.audioMuted,
    required this.audioEnabled,
    required this.gameFullscreen,
    required this.l10n,
    required this.onSelectSection,
    required this.onToggleMute,
    required this.onScreenshot,
    required this.onToggleFullscreen,
    required this.onReloadFrame,
    required this.onSleepScreen,
    required this.onOpenSettings,
  });

  final BottomPrimarySection current;
  final bool audioMuted;
  final bool audioEnabled;
  final bool gameFullscreen;
  final AppLocalizations l10n;
  final ValueChanged<BottomPrimarySection> onSelectSection;
  final VoidCallback onToggleMute;
  final VoidCallback onScreenshot;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onReloadFrame;
  final VoidCallback onSleepScreen;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final items = <(BottomPrimarySection, IconData, String)>[
      (
        BottomPrimarySection.dashboard,
        Icons.dashboard_outlined,
        l10n.dualScreenNavDashboard,
      ),
      (
        BottomPrimarySection.port,
        Icons.directions_boat_outlined,
        l10n.dualScreenNavPort,
      ),
      (
        BottomPrimarySection.quests,
        Icons.assignment_outlined,
        l10n.dualScreenNavQuests,
      ),
      (
        BottomPrimarySection.toolbox,
        Icons.explore_outlined,
        l10n.dualScreenNavToolbox,
      ),
      (
        BottomPrimarySection.records,
        Icons.inventory_2_outlined,
        l10n.dualScreenNavRecords,
      ),
    ];

    return Container(
      key: const Key('bottom-left-rail'),
      width: 54,
      decoration: BoxDecoration(
        color: appColor(context, const Color(0xff07121b)),
        border: Border(
          right: BorderSide(color: appColor(context, const Color(0xff1e3a4f))),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (section, icon, label) in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              key: Key('bottom-rail-${section.name}'),
                              onTap: () => onSelectSection(section),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: appColor(
                                    context,
                                    section == current
                                        ? const Color(0x336fc3bd)
                                        : Colors.transparent,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: appColor(
                                      context,
                                      section == current
                                          ? const Color(0xff6fc3bd)
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      icon,
                                      size: 18,
                                      color: appColor(
                                        context,
                                        section == current
                                            ? const Color(0xff6fc3bd)
                                            : const Color(0xff90aab8),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: section == current
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: appColor(
                                          context,
                                          section == current
                                              ? const Color(0xffecf3f5)
                                              : const Color(0xff90aab8),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Divider(
                          height: 10,
                          color: appColor(context, const Color(0xff1e3a4f)),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _RailIconButton(
                              key: const Key('bottom-action-mute'),
                              icon: audioMuted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              tooltip: l10n.dualScreenActionMute,
                              onPressed: audioEnabled ? onToggleMute : null,
                            ),
                            _RailIconButton(
                              key: const Key('bottom-action-screenshot'),
                              icon: Icons.camera_alt_outlined,
                              tooltip: l10n.dualScreenActionScreenshot,
                              onPressed: onScreenshot,
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _RailIconButton(
                              key: const Key('bottom-action-fullscreen'),
                              icon: gameFullscreen
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              tooltip: l10n.dualScreenActionFullscreen,
                              onPressed: onToggleFullscreen,
                            ),
                            _RailIconButton(
                              key: const Key('bottom-action-reload'),
                              icon: Icons.refresh_rounded,
                              tooltip: l10n.frameRefreshShortcutLabel,
                              onPressed: onReloadFrame,
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _RailIconButton(
                              key: const Key('bottom-action-sleep'),
                              icon: Icons.nights_stay_outlined,
                              tooltip: l10n.dualScreenActionSleep,
                              onPressed: onSleepScreen,
                            ),
                            _RailIconButton(
                              key: const Key('bottom-action-settings'),
                              icon: Icons.settings_outlined,
                              tooltip: l10n.dualScreenActionOpenSettings,
                              onPressed: onOpenSettings,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailIconButton extends StatelessWidget {
  const _RailIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 22,
          height: 28,
          child: Center(
            child: Icon(
              icon,
              size: 15,
              color: enabled
                  ? appColor(context, const Color(0xffcfe0e8))
                  : appColor(context, const Color(0xff526b78)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SubTabChip extends StatelessWidget {
  const _SubTabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: appColor(
            context,
            selected ? const Color(0x336fc3bd) : const Color(0xff0d1f2d),
          ),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: appColor(
              context,
              selected ? const Color(0xff6fc3bd) : const Color(0xff25465f),
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: appColor(
              context,
              selected ? const Color(0xffecf3f5) : const Color(0xffa4bcc8),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactTabBar extends StatelessWidget {
  const _CompactTabBar({
    required this.current,
    required this.l10n,
    required this.onSelect,
  });

  final BottomWorkspaceTab current;
  final AppLocalizations l10n;
  final ValueChanged<BottomWorkspaceTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final tabs = <(BottomWorkspaceTab, String, IconData)>[
      (
        BottomWorkspaceTab.fleet,
        l10n.briefingTabFleet,
        Icons.directions_boat_outlined,
      ),
      (
        BottomWorkspaceTab.battle,
        l10n.briefingTabForecast,
        Icons.radar_rounded,
      ),
      (
        BottomWorkspaceTab.expedition,
        l10n.briefingTabExpedition,
        Icons.explore_outlined,
      ),
      (
        BottomWorkspaceTab.docks,
        '${l10n.briefingTabRepair}/${l10n.briefingTabConstruction}',
        Icons.build_outlined,
      ),
      (
        BottomWorkspaceTab.baseQuests,
        '${l10n.briefingTabLandBase}/${l10n.briefingTabQuests}',
        Icons.assignment_outlined,
      ),
    ];

    return Container(
      key: const Key('bottom-compact-tab-bar'),
      decoration: BoxDecoration(
        color: appColor(context, const Color(0xff0f202d)),
        border: Border(
          top: BorderSide(color: appColor(context, const Color(0xff264154))),
        ),
      ),
      child: Row(
        children: [
          for (final (tab, label, icon) in tabs)
            Expanded(
              child: InkWell(
                key: Key('bottom-tab-${tab.name}'),
                onTap: () => onSelect(tab),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: appColor(
                          context,
                          tab == current
                              ? const Color(0xff67c3f0)
                              : const Color(0xff849daa),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: tab == current
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: appColor(
                            context,
                            tab == current
                                ? const Color(0xffeaf4fa)
                                : const Color(0xff849daa),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({super.key, required this.text, required this.isError});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: appColor(
          context,
          isError ? const Color(0xff3e1f22) : const Color(0xff153243),
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          color: appColor(
            context,
            isError ? const Color(0xffffb4ab) : const Color(0xffcde8f6),
          ),
        ),
      ),
    );
  }
}

class _WaitingSyncView extends StatelessWidget {
  const _WaitingSyncView({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      key: const Key('bottom-waiting-sync'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(height: 12),
            Text(
              l10n.dualScreenWaitingSync,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: appColor(context, const Color(0xff9bb1bf)),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

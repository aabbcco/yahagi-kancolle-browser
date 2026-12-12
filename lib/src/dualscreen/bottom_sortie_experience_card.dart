import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../fleet/dashboard_card.dart';
import '../game_state/game_state.dart';
import '../localization/game_name_localizations.dart';
import '../sortie_experience/sortie_experience_strings.dart';
import '../theme/app_palette.dart';
import 'bottom_state_projection.dart';

class BottomSortieExperienceCard extends StatefulWidget {
  const BottomSortieExperienceCard({
    super.key,
    required this.projection,
    required this.gameState,
    required this.collapsed,
    required this.onToggleCollapse,
    this.showLogo = true,
    this.showTitle = true,
  });

  final SortieExperienceProjection projection;
  final GameState gameState;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final bool showLogo;
  final bool showTitle;

  @override
  State<BottomSortieExperienceCard> createState() =>
      _BottomSortieExperienceCardState();
}

enum _SortieExpViewMode { sortie, total, spending }

class _BottomSortieExperienceCardState
    extends State<BottomSortieExperienceCard> {
  _SortieExpViewMode _mode = _SortieExpViewMode.sortie;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final locale = Localizations.maybeLocaleOf(context) ?? const Locale('zh');
    final strings = SortieExperienceStrings(locale);
    final fmt = NumberFormat.decimalPattern(locale.toString());
    final proj = widget.projection;
    final snapshot = proj.currentSortie;

    return DashboardCard(
      key: const Key('bottom-sortie-experience-card'),
      title: l10n.sortieExperience,
      icon: const Icon(Icons.trending_up),
      collapsed: widget.collapsed,
      onToggleCollapse: widget.onToggleCollapse,
      showLogo: widget.showLogo,
      showTitle: widget.showTitle,
      collapsedSummary: widget.collapsed
          ? _collapsedSummary(strings, fmt, proj, snapshot)
          : null,
      child: widget.collapsed
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _modeChip(
                      key: const Key('bottom-sortie-exp-mode-sortie'),
                      label: strings.lastSortie,
                      selected: _mode == _SortieExpViewMode.sortie,
                      onTap: () =>
                          setState(() => _mode = _SortieExpViewMode.sortie),
                    ),
                    _modeChip(
                      key: const Key('bottom-sortie-exp-mode-total'),
                      label: strings.total,
                      selected: _mode == _SortieExpViewMode.total,
                      onTap: () =>
                          setState(() => _mode = _SortieExpViewMode.total),
                    ),
                    _modeChip(
                      key: const Key('bottom-sortie-exp-mode-spending'),
                      label: strings.consumptionTab,
                      selected: _mode == _SortieExpViewMode.spending,
                      onTap: () =>
                          setState(() => _mode = _SortieExpViewMode.spending),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                switch (_mode) {
                  _SortieExpViewMode.sortie => _buildSortieView(
                    context,
                    strings,
                    l10n,
                    fmt,
                    proj,
                    snapshot,
                  ),
                  _SortieExpViewMode.total => _buildTotalView(
                    context,
                    strings,
                    l10n,
                    fmt,
                    proj,
                  ),
                  _SortieExpViewMode.spending => _buildSpendingView(
                    context,
                    strings,
                    l10n,
                    fmt,
                    proj,
                  ),
                },
              ],
            ),
    );
  }

  String _collapsedSummary(
    SortieExperienceStrings strings,
    NumberFormat fmt,
    SortieExperienceProjection proj,
    ProjectedSortieSnapshot? snapshot,
  ) {
    if (snapshot == null) {
      return '${strings.totalCount(fmt.format(proj.totalSorties))} · ${strings.totalExperience(fmt.format(proj.totalExperience))}';
    }
    final totalGain = snapshot.ships.fold<int>(
      0,
      (sum, s) => sum + s.experience,
    );
    final area = snapshot.isPractice
        ? strings.practiceSettled
        : '${snapshot.mapAreaId}-${snapshot.mapInfoNo}';
    return '$area · +${fmt.format(totalGain)} EXP';
  }

  Widget _modeChip({
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: appColor(
            context,
            selected ? const Color(0x336fc3bd) : const Color(0xff0d1f2d),
          ),
          borderRadius: BorderRadius.circular(6),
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
            color: appColor(
              context,
              selected ? const Color(0xffecf3f5) : const Color(0xff9bb5c4),
            ),
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _buildSortieView(
    BuildContext context,
    SortieExperienceStrings strings,
    AppLocalizations l10n,
    NumberFormat fmt,
    SortieExperienceProjection proj,
    ProjectedSortieSnapshot? snapshot,
  ) {
    if (snapshot == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          strings.waiting,
          style: TextStyle(
            color: appColor(context, const Color(0xff92acb9)),
            fontSize: 12,
          ),
        ),
      );
    }

    final statusLabel = snapshot.isPractice
        ? (proj.isActive ? strings.practiceActive : strings.practiceSettled)
        : (proj.isActive ? strings.active : strings.returned);
    final areaText = snapshot.isPractice
        ? statusLabel
        : '${strings.sortieArea} ${snapshot.mapAreaId}-${snapshot.mapInfoNo}';
    final fleetTotalExp = snapshot.ships.fold<int>(
      0,
      (sum, ship) => sum + ship.experience,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _pill(context, areaText, highlight: proj.isActive),
            _pill(context, strings.fleet(snapshot.deckId)),
            if (!snapshot.isPractice)
              _pill(
                context,
                strings.battles(
                  fmt.format(snapshot.battles),
                  singular: snapshot.battles == 1,
                ),
              ),
            Text(
              '${strings.sortieFleetExperience(active: proj.isActive)}: +${fmt.format(fleetTotalExp)}',
              style: TextStyle(
                color: appColor(context, const Color(0xff6fc3bd)),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (snapshot.incomplete || snapshot.ships.any((s) => s.unverified))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              strings.incomplete,
              style: TextStyle(
                color: appColor(context, const Color(0xfff0d088)),
                fontSize: 11,
              ),
            ),
          ),
        const SizedBox(height: 6),
        for (final ship in snapshot.ships)
          _shipRow(context, strings, fmt, ship, showShare: false),
      ],
    );
  }

  Widget _buildTotalView(
    BuildContext context,
    SortieExperienceStrings strings,
    AppLocalizations l10n,
    NumberFormat fmt,
    SortieExperienceProjection proj,
  ) {
    if (!proj.isReady) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          strings.trackingHint,
          style: TextStyle(
            color: appColor(context, const Color(0xff92acb9)),
            fontSize: 12,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _pill(
              context,
              '${strings.totalCount(fmt.format(proj.totalSorties))} ${strings.totalUnit(singular: proj.totalSorties == 1)}',
            ),
            _pill(
              context,
              strings.totalExperience(fmt.format(proj.totalExperience)),
              highlight: true,
            ),
            _pill(
              context,
              '${strings.tracking}: ${proj.trackingEnabled ? strings.on : strings.off}',
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (proj.totals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              proj.trackingEnabled ? strings.waiting : strings.offHint,
              style: TextStyle(
                color: appColor(context, const Color(0xff92acb9)),
                fontSize: 12,
              ),
            ),
          )
        else
          for (final ship in proj.totals)
            _shipRow(context, strings, fmt, ship, showShare: true),
      ],
    );
  }

  Widget _buildSpendingView(
    BuildContext context,
    SortieExperienceStrings strings,
    AppLocalizations l10n,
    NumberFormat fmt,
    SortieExperienceProjection proj,
  ) {
    if (!proj.hasResourceSpendingData) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          strings.resourceUnrecorded,
          style: TextStyle(
            color: appColor(context, const Color(0xff92acb9)),
            fontSize: 12,
          ),
        ),
      );
    }

    final total = proj.totalResourceSpending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.periodSpending,
          style: TextStyle(
            color: appColor(context, const Color(0xffe7f0f4)),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        _resourceAmountsWrap(context, l10n, fmt, total),
        if (!proj.unallocatedResourceSpending.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            strings.unallocatedSpending,
            style: TextStyle(
              color: appColor(context, const Color(0xfff0d088)),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          _resourceAmountsWrap(
            context,
            l10n,
            fmt,
            proj.unallocatedResourceSpending,
          ),
        ],
        if (proj.resourceSpendingIncomplete)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              strings.resourceIncomplete,
              style: TextStyle(
                color: appColor(context, const Color(0xfff0d088)),
                fontSize: 11,
              ),
            ),
          ),
      ],
    );
  }

  Widget _resourceAmountsWrap(
    BuildContext context,
    AppLocalizations l10n,
    NumberFormat fmt,
    ProjectedResourceAmounts amounts,
  ) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        _pill(context, '${l10n.fuel}: ${fmt.format(amounts.fuel)}'),
        _pill(context, '${l10n.ammo}: ${fmt.format(amounts.ammo)}'),
        _pill(context, '${l10n.steel}: ${fmt.format(amounts.steel)}'),
        _pill(context, '${l10n.bauxite}: ${fmt.format(amounts.bauxite)}'),
        _pill(
          context,
          '${l10n.resourceTrendRepairMaterial}: ${fmt.format(amounts.buckets)}',
        ),
      ],
    );
  }

  Widget _shipRow(
    BuildContext context,
    SortieExperienceStrings strings,
    NumberFormat fmt,
    ProjectedSortieShip ship, {
    required bool showShare,
  }) {
    final masterName = widget.gameState.masterShips[ship.masterShipId]?.name;
    final rawName = (masterName != null && masterName.isNotEmpty)
        ? masterName
        : ship.name;
    final displayName = gameNames(
      context,
    ).shipName(rawName, shipId: ship.masterShipId);
    final expLabel = ship.unverified
        ? strings.uncaptured
        : '+${fmt.format(ship.experience)}';
    final levelText = ship.level != null ? 'Lv.${ship.level}' : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: appColor(context, const Color(0xff0d1f2d)),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: appColor(context, const Color(0xff1e3a4f))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName.isEmpty ? strings.unknownShip : displayName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: appColor(context, const Color(0xffecf3f5)),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (levelText.isNotEmpty || ship.retreated)
                  Text(
                    [
                      if (levelText.isNotEmpty) levelText,
                      if (ship.retreated) strings.retreated,
                      if (ship.mvpCount != null && ship.mvpCount! > 0)
                        'MVP×${ship.mvpCount}',
                    ].join(' · '),
                    style: TextStyle(
                      color: appColor(
                        context,
                        ship.retreated
                            ? const Color(0xffff8a7a)
                            : const Color(0xff9bb5c4),
                      ),
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                expLabel,
                style: TextStyle(
                  color: appColor(
                    context,
                    ship.unverified
                        ? const Color(0xff92acb9)
                        : const Color(0xff6fc3bd),
                  ),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (showShare)
                Text(
                  '${ship.totalSharePercent.toStringAsFixed(1)}%',
                  style: TextStyle(
                    color: appColor(context, const Color(0xff9bb5c4)),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(BuildContext context, String text, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: appColor(
          context,
          highlight ? const Color(0x286fc3bd) : const Color(0xff0d1f2d),
        ),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: appColor(
            context,
            highlight ? const Color(0xff6fc3bd) : const Color(0xff25465f),
          ),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: appColor(
            context,
            highlight ? const Color(0xffecf3f5) : const Color(0xffc9dbe4),
          ),
          fontSize: 11,
          fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

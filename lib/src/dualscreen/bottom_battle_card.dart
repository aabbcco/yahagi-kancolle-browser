import 'package:flutter/material.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../battle/battle_detail_strings.dart';
import '../battle/battle_models.dart';
import '../battle/prophet_hp_bar.dart';
import '../fleet/dashboard_card.dart';
import '../theme/app_palette.dart';
import 'bottom_state_projection.dart';

class BottomBattleCard extends StatelessWidget {
  const BottomBattleCard({
    super.key,
    required this.battle,
    required this.collapsed,
    required this.onToggleCollapse,
    this.showLogo = true,
    this.showTitle = true,
  });

  final BattleProjection battle;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final bool showLogo;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final idle =
        !battle.hasBattle ||
        (battle.friendMain.isEmpty &&
            battle.friendEscort.isEmpty &&
            battle.enemyMain.isEmpty &&
            battle.enemyEscort.isEmpty &&
            battle.displayStage == BattleDisplayStage.navigation &&
            battle.nodeDisplayString.isEmpty);

    return DashboardCard(
      key: const Key('bottom-battle-card'),
      title: l10n.forecast,
      icon: const Icon(Icons.remove_red_eye_outlined),
      collapsed: collapsed,
      onToggleCollapse: onToggleCollapse,
      showLogo: showLogo,
      showTitle: showTitle,
      collapsedSummary: collapsed ? _collapsedSummary(l10n) : null,
      child: idle
          ? Padding(
              key: const Key('bottom-battle-idle'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.dualScreenBattleIdle,
                style: TextStyle(
                  color: appColor(context, const Color(0xff92acb9)),
                  fontSize: 12,
                ),
              ),
            )
          : Column(
              key: const Key('bottom-battle-content'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!battle.isPredictionConfirmed)
                  Padding(
                    key: const Key('bottom-battle-unconfirmed'),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      l10n.battlePredictionUnconfirmed,
                      style: TextStyle(
                        color: appColor(context, const Color(0xffffc95c)),
                        fontSize: 11,
                      ),
                    ),
                  ),
                _buildHeader(context, l10n),
                const SizedBox(height: 6),
                _buildTags(context, l10n),
                if (battle.phaseDisplayStrings.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final phase in battle.phaseDisplayStrings)
                        _BadgePill(
                          label: phase,
                          foreground: const Color(0xffd7eef8),
                          background: const Color(0xff183142),
                        ),
                    ],
                  ),
                ],
                if (battle.damageControlConsumed.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    key: const Key('bottom-battle-damage-control'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: appColor(context, const Color(0xff3b2316)),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: appColor(context, const Color(0xffdf8d4d)),
                      ),
                    ),
                    child: Text(
                      battle.damageControlConsumed
                          .map((e) => '${e.shipLabel}: ${e.kindLabel}')
                          .join(' · '),
                      style: TextStyle(
                        color: appColor(context, const Color(0xffffd6a8)),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (battle.friendMain.isNotEmpty ||
                    battle.enemyMain.isNotEmpty ||
                    battle.friendEscort.isNotEmpty ||
                    battle.enemyEscort.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final sideBySide = constraints.maxWidth >= 340;
                      final friendCol = _buildSideSection(
                        context,
                        l10n,
                        isEnemy: false,
                        mainLabel: _sideTitle(
                          l10n.dualScreenBattleFriendMain,
                          battle.friendFormationLabel,
                        ),
                        mainShips: battle.friendMain,
                        escortLabel: l10n.dualScreenBattleFriendEscort,
                        escortShips: battle.friendEscort,
                        mvpPositions: battle.mvpPositions,
                      );
                      final enemyCol = _buildSideSection(
                        context,
                        l10n,
                        isEnemy: true,
                        mainLabel: _sideTitle(
                          l10n.dualScreenBattleEnemyMain,
                          battle.enemyFormationLabel,
                        ),
                        mainShips: battle.enemyMain,
                        escortLabel: l10n.dualScreenBattleEnemyEscort,
                        escortShips: battle.enemyEscort,
                        mvpPositions: const <int>[],
                      );
                      if (!sideBySide) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            friendCol,
                            const SizedBox(height: 8),
                            enemyCol,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: friendCol),
                          const SizedBox(width: 8),
                          Expanded(child: enemyCol),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
    );
  }

  String _sideTitle(String base, String formation) =>
      formation.isEmpty ? base : '$base ($formation)';

  String _collapsedSummary(AppLocalizations l10n) {
    if (!battle.hasBattle) return l10n.dualScreenBattleIdle;
    final parts = <String>[
      if (battle.nodeDisplayString.isNotEmpty) battle.nodeDisplayString,
      if (battle.rankDisplayString.isNotEmpty &&
          battle.rankDisplayString != '—')
        battle.rankDisplayString,
      if (battle.enemyFleetName.isNotEmpty) battle.enemyFleetName,
    ];
    return parts.isEmpty ? l10n.dualScreenBattleIdle : parts.join(' · ');
  }

  Widget _buildHeader(BuildContext context, AppLocalizations l10n) {
    final stageLabel = switch (battle.displayStage) {
      BattleDisplayStage.navigation => l10n.dualScreenStageNavigation,
      BattleDisplayStage.battle => l10n.dualScreenStageBattle,
      BattleDisplayStage.result => l10n.dualScreenStageResult,
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            <String>[
              if (battle.nodeDisplayString.isNotEmpty) battle.nodeDisplayString,
              if (battle.enemyFleetName.isNotEmpty) battle.enemyFleetName,
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: appColor(context, const Color(0xffffd65c)),
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 6),
        _BadgePill(
          label: stageLabel,
          foreground: const Color(0xffcfe7f5),
          background: const Color(0xff173041),
        ),
        if (battle.rankDisplayString.isNotEmpty &&
            battle.rankDisplayString != '—') ...[
          const SizedBox(width: 4),
          _BadgePill(
            key: const Key('bottom-battle-rank'),
            label: battle.rankDisplayString,
            foreground: const Color(0xffffe28a),
            background: const Color(0xff3c2e14),
          ),
        ],
      ],
    );
  }

  Widget _buildTags(BuildContext context, AppLocalizations l10n) {
    final chips = <Widget>[
      for (final tag in battle.nodeTypeLabels)
        _BadgePill(
          label: tag,
          foreground: const Color(0xffbfd6e4),
          background: const Color(0xff122432),
        ),
      if (battle.engagementLabel.isNotEmpty)
        _BadgePill(
          label: battle.engagementLabel,
          foreground: const Color(0xffc9eaf5),
          background: const Color(0xff173345),
        ),
      if (battle.airSuperiorityLabel.isNotEmpty)
        _BadgePill(
          label: battle.airSuperiorityLabel,
          foreground: const Color(0xff89e4d3),
          background: const Color(0xff143433),
        ),
      if (battle.airPowerKnown)
        _BadgePill(
          label: '${l10n.dualScreenAirPower}: ${battle.airPowerValue}',
          foreground: const Color(0xffbfe3f2),
          background: const Color(0xff142a3a),
        ),
      if (battle.lineOfSightKnown)
        _BadgePill(
          label:
              '${l10n.dualScreenLineOfSight}: ${battle.lineOfSightValue.toStringAsFixed(1)}',
          foreground: const Color(0xffbfe3f2),
          background: const Color(0xff142a3a),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 5, runSpacing: 4, children: chips);
  }

  Widget _buildSideSection(
    BuildContext context,
    AppLocalizations l10n, {
    required bool isEnemy,
    required String mainLabel,
    required List<BattleShipProjection> mainShips,
    required String escortLabel,
    required List<BattleShipProjection> escortShips,
    required List<int> mvpPositions,
  }) {
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: appColor(context, const Color(0xff10212e)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mainShips.isNotEmpty) ...[
            Text(
              mainLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: appColor(
                  context,
                  isEnemy ? const Color(0xffffa494) : const Color(0xff88d7f2),
                ),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            for (final ship in mainShips)
              _ShipHpRow(
                ship: ship,
                isMvp: mvpPositions.contains(ship.position),
              ),
          ],
          if (escortShips.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              escortLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: appColor(
                  context,
                  isEnemy ? const Color(0xffffb8aa) : const Color(0xff9ee0d1),
                ),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            for (final ship in escortShips)
              _ShipHpRow(
                ship: ship,
                isMvp: mvpPositions.contains(ship.position),
              ),
          ],
        ],
      ),
    );
  }
}

class _ShipHpRow extends StatelessWidget {
  const _ShipHpRow({required this.ship, required this.isMvp});

  final BattleShipProjection ship;
  final bool isMvp;

  @override
  Widget build(BuildContext context) {
    final ratio = ship.hpUnknown || ship.maxHp <= 0
        ? 0.0
        : (ship.hp / ship.maxHp).clamp(0.0, 1.0);
    final Color barColor;
    if (ship.isEscaped) {
      barColor = const Color(0xff7d95a6);
    } else if (ship.isSunk) {
      barColor = const Color(0xff6b7280);
    } else if (ship.isHeavilyDamaged) {
      barColor = const Color(0xfff05b5b);
    } else if (ratio <= 0.5) {
      barColor = const Color(0xfff59e42);
    } else if (ratio <= 0.75) {
      barColor = const Color(0xffead256);
    } else {
      barColor = const Color(0xff4ac38a);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ship.displayLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: appColor(
                      context,
                      ship.isEscaped
                          ? const Color(0xff8fa3b1)
                          : ship.isHeavilyDamaged
                          ? const Color(0xffff9090)
                          : const Color(0xffeaf4fa),
                    ),
                    fontWeight: ship.isHeavilyDamaged
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
              if (isMvp)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    'MVP',
                    style: TextStyle(
                      color: appColor(context, const Color(0xffffd65c)),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              if (ship.isEscaped)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    BattleDetailStrings.of(context).escaped,
                    style: TextStyle(
                      color: appColor(context, const Color(0xff9bb1bf)),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Text(
                ship.hpUnknown ? '?/?' : '${ship.hp}/${ship.maxHp}',
                style: TextStyle(
                  fontSize: 10,
                  color: appColor(context, const Color(0xffb4c8d4)),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          ProphetHpBar(
            value: ratio,
            color: barColor,
            backgroundColor: const Color(0xff1b3242),
            height: 5,
          ),
        ],
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: appColor(context, background),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: appColor(context, foreground),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

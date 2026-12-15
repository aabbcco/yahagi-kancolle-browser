import 'package:flutter/material.dart';

import '../battle/battle_controller.dart';
import '../battle/live_battle_card.dart';
import '../settings/battle_prediction_settings.dart';
import '../settings/battle_status_effect_settings.dart';

/// Sub-screen prophet card delegating directly to [LiveBattleCard] so compact/
/// detailed mode switching, sortie minimap, ship details popover, and
/// configurable prediction sections match the sidebar.
class BottomBattleCard extends StatelessWidget {
  const BottomBattleCard({
    super.key,
    required this.controller,
    required this.collapsed,
    required this.onToggleCollapse,
    this.damagePulseMode = DamagePulseFilter.all,
    this.showLastFormationHint = true,
    this.sectionOrder,
    this.visibleSections = BattlePredictionSection.values,
    this.showLogo = true,
    this.showTitle = true,
  });

  final BattleDisplaySource controller;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final DamagePulseFilter damagePulseMode;
  final bool showLastFormationHint;
  final List<BattlePredictionSection>? sectionOrder;
  final Iterable<BattlePredictionSection> visibleSections;
  final bool showLogo;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: const Key('bottom-battle-card'),
      child: LiveBattleCard(
        key: const PageStorageKey('bottom-live-battle'),
        controller: controller,
        collapsed: collapsed,
        onToggleCollapse: onToggleCollapse,
        damagePulseMode: damagePulseMode,
        // Secondary engine does not register ship_portrait_network.
        showEnemyPortraits: false,
        showLastFormationHint: showLastFormationHint,
        sectionOrder: sectionOrder,
        visibleSections: visibleSections,
        showLogo: showLogo,
        showTitle: showTitle,
        onOpenDisplaySettings: null,
      ),
    );
  }
}

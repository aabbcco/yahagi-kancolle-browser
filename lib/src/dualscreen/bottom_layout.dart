import 'dart:ui';

import 'dual_screen_settings.dart';

enum BottomWorkspaceClass { compact, wide }

enum BottomPrimarySection { dashboard, port, quests, toolbox, records }

enum BottomWorkspaceTab { fleet, battle, expedition, docks, baseQuests }

/// Classifies the bottom workspace after subtracting the fixed left navigation
/// rail (~54 dp). Retroid Pocket Duo (`640×480 dp`, ~586 dp content width) uses
/// the two-column dashboard by default, falling back to single-column when
/// narrower than 540 dp.
BottomWorkspaceClass classifyBottomWorkspace(Size size, BottomLayoutMode mode) {
  return switch (mode) {
    BottomLayoutMode.compact => BottomWorkspaceClass.compact,
    BottomLayoutMode.wide => BottomWorkspaceClass.wide,
    BottomLayoutMode.auto =>
      size.width < 540 || size.height < 360
          ? BottomWorkspaceClass.compact
          : BottomWorkspaceClass.wide,
  };
}

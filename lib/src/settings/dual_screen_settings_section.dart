import 'package:flutter/material.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../dualscreen/dual_screen_controller.dart';
import '../dualscreen/dual_screen_port.dart';
import '../dualscreen/dual_screen_settings.dart';
import '../theme/app_palette.dart';
import 'settings_ui_helpers.dart';

class DualScreenSettingsSection extends StatelessWidget with SettingsUIHelpers {
  const DualScreenSettingsSection({super.key, required this.controller});

  final DualScreenController controller;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final settings = controller.settings;
        final status = controller.status;
        final followSystem = settings.brightness == null;
        final brightnessValue = settings.brightness ?? 0.7;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildSectionTitle(l10n.dualScreenSectionTitle),
            buildCard(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.dualScreenStatusTitle,
                                style: appTextStyle(
                                  context,
                                  SettingsTileTypography.title,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _statusSubtitle(l10n, status),
                                key: const Key('dual-screen-status-subtitle'),
                                style: appTextStyle(
                                  context,
                                  SettingsTileTypography.description,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _divider(context),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: SettingsControlRow(
                      label: Text(
                        l10n.dualScreenModeTitle,
                        style: appTextStyle(
                          context,
                          SettingsTileTypography.title,
                        ),
                      ),
                      controlBuilder: (stacked) =>
                          DropdownButton<DualScreenMode>(
                            key: const Key('dual-screen-mode-dropdown'),
                            barrierDismissible: false,
                            isExpanded: stacked,
                            itemHeight: null,
                            underline: const SizedBox(),
                            alignment: AlignmentDirectional.centerEnd,
                            value: settings.mode,
                            items: [
                              DropdownMenuItem(
                                value: DualScreenMode.auto,
                                child: Text(l10n.dualScreenModeAuto),
                              ),
                              DropdownMenuItem(
                                value: DualScreenMode.on,
                                child: Text(l10n.dualScreenModeOn),
                              ),
                              DropdownMenuItem(
                                value: DualScreenMode.off,
                                child: Text(l10n.dualScreenModeOff),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) controller.setMode(value);
                            },
                          ),
                    ),
                  ),
                  _divider(context),
                  buildSwitchTile(
                    title: l10n.dualScreenAutoFullscreenTitle,
                    titleKey: const Key('dual-screen-auto-fullscreen-switch'),
                    subtitle: l10n.dualScreenAutoFullscreenDesc,
                    value: settings.autoFullscreenGame,
                    onChanged: controller.setAutoFullscreenGame,
                  ),
                  _divider(context),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: SettingsControlRow(
                      label: Text(
                        l10n.dualScreenBottomLayoutTitle,
                        style: appTextStyle(
                          context,
                          SettingsTileTypography.title,
                        ),
                      ),
                      controlBuilder: (stacked) =>
                          DropdownButton<BottomLayoutMode>(
                            key: const Key('dual-screen-layout-dropdown'),
                            barrierDismissible: false,
                            isExpanded: stacked,
                            itemHeight: null,
                            underline: const SizedBox(),
                            alignment: AlignmentDirectional.centerEnd,
                            value: settings.bottomLayoutMode,
                            items: [
                              DropdownMenuItem(
                                value: BottomLayoutMode.auto,
                                child: Text(l10n.dualScreenModeAuto),
                              ),
                              DropdownMenuItem(
                                value: BottomLayoutMode.compact,
                                child: Text(l10n.dualScreenLayoutCompact),
                              ),
                              DropdownMenuItem(
                                value: BottomLayoutMode.wide,
                                child: Text(l10n.dualScreenLayoutWide),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                controller.setBottomLayoutMode(value);
                              }
                            },
                          ),
                    ),
                  ),
                  _divider(context),
                  buildSwitchTile(
                    title: l10n.dualScreenAllowExternalTitle,
                    titleKey: const Key('dual-screen-allow-external-switch'),
                    subtitle: l10n.dualScreenAllowExternalDesc,
                    value: settings.allowExternalDisplay,
                    onChanged: controller.setAllowExternalDisplay,
                  ),
                  _divider(context),
                  buildSwitchTile(
                    title: l10n.dualScreenBrightnessSystemTitle,
                    subtitle: l10n.dualScreenBrightnessSystemDesc,
                    value: followSystem,
                    onChanged: (useSystem) {
                      controller.setBrightness(useSystem ? null : 0.7);
                    },
                  ),
                  if (!followSystem)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          Text(
                            '${(brightnessValue * 100).round()}%',
                            style: appTextStyle(
                              context,
                              SettingsTileTypography.description,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              key: const Key('dual-screen-brightness-slider'),
                              min: 0.05,
                              max: 1.0,
                              value: brightnessValue,
                              onChanged: (v) => controller.setBrightness(v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (controller.isPresentationAttached) ...[
                    _divider(context),
                    buildActionTile(
                      title: l10n.dualScreenScreenOffTitle,
                      subtitle: l10n.dualScreenScreenOffDesc,
                      trailing: OutlinedButton(
                        key: const Key('dual-screen-screen-off-button'),
                        onPressed: () =>
                            controller.setScreenOff(!controller.screenOff),
                        child: Text(
                          controller.screenOff
                              ? l10n.dualScreenWakeButton
                              : l10n.dualScreenSleepButton,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _divider(BuildContext context) =>
      Divider(color: appColor(context, const Color(0xff294052)), height: 1);

  String _statusSubtitle(AppLocalizations l10n, DualScreenStatus status) {
    if (status.supported && status.widthPx > 0 && status.heightPx > 0) {
      final stateStr = switch (status.runtimeState) {
        DualScreenRuntimeState.active => l10n.settingsStatusEnabled,
        DualScreenRuntimeState.screenOff => l10n.dualScreenSleepButton,
        DualScreenRuntimeState.paused => l10n.settingsStatusDisabled,
        DualScreenRuntimeState.disabled => l10n.settingsStatusDisabled,
        DualScreenRuntimeState.unsupported => l10n.settingsStatusDisabled,
      };
      return '${status.widthPx}×${status.heightPx} · ${status.densityDpi}dpi · $stateStr';
    }
    return switch (status.reason) {
      DualScreenReason.noSecondaryDisplay => l10n.dualScreenReasonNone,
      DualScreenReason.notPresentation => l10n.dualScreenReasonNotPresentation,
      DualScreenReason.notInternal => l10n.dualScreenReasonNotInternal,
      DualScreenReason.noTouchDigitizer => l10n.dualScreenReasonNoTouch,
      DualScreenReason.aspectNot4By3 => l10n.dualScreenReasonAspect,
      DualScreenReason.supported => l10n.dualScreenReasonNone,
      DualScreenReason.unavailable => l10n.dualScreenReasonNone,
    };
  }
}

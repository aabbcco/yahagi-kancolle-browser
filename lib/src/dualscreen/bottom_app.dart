import 'package:flutter/material.dart';
import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../localization/game_name_localizations.dart';
import '../localization/ui_locale.dart';
import '../performance/second_tick_scope.dart';
import '../theme/app_palette.dart';
import 'bottom_command_client.dart';
import 'bottom_state_store.dart';
import 'bottom_workspace.dart';

class BottomApp extends StatelessWidget {
  const BottomApp({
    super.key,
    required this.store,
    required this.commandClient,
  });

  final BottomStateStore store;
  final BottomCommandClient commandClient;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final s = store.settings;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'ヤハギ Sub',
          locale: uiLocaleFromStorageCode(s.localeTag),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          localeResolutionCallback: resolveUiLocale,
          theme: createAppTheme(
            mode: s.themeMode,
            fontFamily: s.fontFamily.isEmpty ? null : s.fontFamily,
            fontFamilyFallback: s.fontFamilyFallback,
          ),
          builder: (context, child) => GameNameLocalizationScope(
            bundle: store.kc3Bundle,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                boldText: true,
                textScaler: s.uiFontSize.resolveTextScaler(
                  MediaQuery.textScalerOf(context),
                ),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: SecondTickScope(
            child: BottomWorkspace(store: store, commandClient: commandClient),
          ),
        );
      },
    );
  }
}

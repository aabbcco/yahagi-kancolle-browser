import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum DualScreenMode { auto, on, off }

enum BottomLayoutMode { auto, compact, wide }

class DualScreenSettings {
  const DualScreenSettings({
    this.mode = DualScreenMode.auto,
    this.allowExternalDisplay = false,
    this.autoFullscreenGame = true,
    this.bottomLayoutMode = BottomLayoutMode.auto,
    this.brightness,
    this.lastTabIndex = 0,
  });

  final DualScreenMode mode;
  final bool allowExternalDisplay;
  final bool autoFullscreenGame;
  final BottomLayoutMode bottomLayoutMode;

  /// Null means follow system; otherwise clamped to [0.05, 1.0].
  final double? brightness;
  final int lastTabIndex;

  DualScreenSettings copyWith({
    DualScreenMode? mode,
    bool? allowExternalDisplay,
    bool? autoFullscreenGame,
    BottomLayoutMode? bottomLayoutMode,
    double? brightness,
    bool clearBrightness = false,
    int? lastTabIndex,
  }) {
    final nextBrightness = clearBrightness
        ? null
        : (brightness ?? this.brightness)?.clamp(0.05, 1.0).toDouble();
    return DualScreenSettings(
      mode: mode ?? this.mode,
      allowExternalDisplay: allowExternalDisplay ?? this.allowExternalDisplay,
      autoFullscreenGame: autoFullscreenGame ?? this.autoFullscreenGame,
      bottomLayoutMode: bottomLayoutMode ?? this.bottomLayoutMode,
      brightness: nextBrightness,
      lastTabIndex: (lastTabIndex ?? this.lastTabIndex).clamp(0, 10),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'mode': mode.name,
    'allowExternalDisplay': allowExternalDisplay,
    'autoFullscreenGame': autoFullscreenGame,
    'bottomLayoutMode': bottomLayoutMode.name,
    'brightness': brightness,
    'lastTabIndex': lastTabIndex,
  };

  factory DualScreenSettings.fromJson(Object? value) {
    if (value is! Map) return const DualScreenSettings();
    final mode = DualScreenMode.values.firstWhere(
      (item) => item.name == value['mode'],
      orElse: () => DualScreenMode.auto,
    );
    final layoutMode = BottomLayoutMode.values.firstWhere(
      (item) => item.name == value['bottomLayoutMode'],
      orElse: () => BottomLayoutMode.auto,
    );
    final rawBrightness = value['brightness'];
    final brightness = rawBrightness is num && rawBrightness.isFinite
        ? rawBrightness.toDouble().clamp(0.05, 1.0).toDouble()
        : null;
    final rawTab = value['lastTabIndex'];
    final tab = rawTab is num ? rawTab.toInt().clamp(0, 10) : 0;
    return DualScreenSettings(
      mode: mode,
      allowExternalDisplay: value['allowExternalDisplay'] == true,
      autoFullscreenGame: value['autoFullscreenGame'] != false,
      bottomLayoutMode: layoutMode,
      brightness: brightness,
      lastTabIndex: tab,
    );
  }

  String toWireJson() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is DualScreenSettings &&
      other.mode == mode &&
      other.allowExternalDisplay == allowExternalDisplay &&
      other.autoFullscreenGame == autoFullscreenGame &&
      other.bottomLayoutMode == bottomLayoutMode &&
      other.brightness == brightness &&
      other.lastTabIndex == lastTabIndex;

  @override
  int get hashCode => Object.hash(
    mode,
    allowExternalDisplay,
    autoFullscreenGame,
    bottomLayoutMode,
    brightness,
    lastTabIndex,
  );
}

abstract interface class DualScreenSettingsStore {
  Future<DualScreenSettings> load();
  Future<void> save(DualScreenSettings settings);
}

final class SharedPreferencesDualScreenSettingsStore
    implements DualScreenSettingsStore {
  const SharedPreferencesDualScreenSettingsStore();

  static const _keyMode = 'dualscreen.mode';
  static const _keyAllowExternal = 'dualscreen.allow_external_display';
  static const _keyAutoFullscreen = 'dualscreen.auto_fullscreen_game';
  static const _keyBottomLayout = 'dualscreen.bottom_layout';
  static const _keyBrightness = 'dualscreen.brightness';
  static const _keyLastTab = 'dualscreen.last_tab_index';

  @override
  Future<DualScreenSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final modeName = prefs.getString(_keyMode);
    final layoutName = prefs.getString(_keyBottomLayout);
    final brightness = prefs.containsKey(_keyBrightness)
        ? prefs.getDouble(_keyBrightness)?.clamp(0.05, 1.0).toDouble()
        : null;
    return DualScreenSettings(
      mode: DualScreenMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => DualScreenMode.auto,
      ),
      allowExternalDisplay: prefs.getBool(_keyAllowExternal) ?? false,
      autoFullscreenGame: prefs.getBool(_keyAutoFullscreen) ?? true,
      bottomLayoutMode: BottomLayoutMode.values.firstWhere(
        (m) => m.name == layoutName,
        orElse: () => BottomLayoutMode.auto,
      ),
      brightness: brightness,
      lastTabIndex: (prefs.getInt(_keyLastTab) ?? 0).clamp(0, 10),
    );
  }

  @override
  Future<void> save(DualScreenSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyMode, settings.mode.name);
    await prefs.setBool(_keyAllowExternal, settings.allowExternalDisplay);
    await prefs.setBool(_keyAutoFullscreen, settings.autoFullscreenGame);
    await prefs.setString(_keyBottomLayout, settings.bottomLayoutMode.name);
    if (settings.brightness == null) {
      await prefs.remove(_keyBrightness);
    } else {
      await prefs.setDouble(_keyBrightness, settings.brightness!);
    }
    await prefs.setInt(_keyLastTab, settings.lastTabIndex);
  }
}

final class InMemoryDualScreenSettingsStore implements DualScreenSettingsStore {
  InMemoryDualScreenSettingsStore([
    this._settings = const DualScreenSettings(),
  ]);

  DualScreenSettings _settings;

  @override
  Future<DualScreenSettings> load() async => _settings;

  @override
  Future<void> save(DualScreenSettings settings) async {
    _settings = settings;
  }
}

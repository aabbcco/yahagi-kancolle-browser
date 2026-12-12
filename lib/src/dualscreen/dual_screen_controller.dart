import 'dart:async';

import 'package:flutter/foundation.dart';

import 'dual_screen_port.dart';
import 'dual_screen_settings.dart';

final class DualScreenController extends ChangeNotifier {
  DualScreenController._(this._store, this._port);

  static Future<DualScreenController> load({
    required DualScreenSettingsStore store,
    required DualScreenPort port,
  }) async {
    final controller = DualScreenController._(store, port);
    await controller.initialize();
    return controller;
  }

  final DualScreenSettingsStore _store;
  final DualScreenPort _port;
  StreamSubscription<DualScreenStatus>? _subscription;

  DualScreenSettings _settings = const DualScreenSettings();
  DualScreenStatus _status = const DualScreenStatus();
  bool _disposed = false;

  DualScreenSettings get settings => _settings;
  DualScreenStatus get status => _status;

  bool get supported => _status.supported || _settings.allowExternalDisplay;
  bool get isActive => _status.isActive;
  bool get isPresentationAttached => _status.isPresentationAttached;
  bool get hasSecondaryDisplay => _status.supported;
  bool get screenOff => _status.screenOff;

  bool get shouldBeEnabled => switch (_settings.mode) {
    DualScreenMode.off => false,
    DualScreenMode.on => true,
    DualScreenMode.auto => true,
  };

  Future<void> initialize() async {
    if (_disposed) return;
    _settings = await _store.load();
    _subscription ??= _port.displayChanges.listen(_onNativeStatus);
    if (_settings.brightness != null) {
      await _port.setBrightness(_settings.brightness);
    }
    _status = await _port.setEnabled(
      enabled: shouldBeEnabled,
      allowExternal: _settings.allowExternalDisplay,
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> refreshStatus() async {
    if (_disposed) return;
    final next = await _port.getStatus();
    if (_disposed || next == _status) return;
    _status = next;
    notifyListeners();
  }

  Future<void> setMode(DualScreenMode mode) async {
    if (_disposed || _settings.mode == mode) return;
    await _updateSettings(_settings.copyWith(mode: mode));
    _status = await _port.setEnabled(
      enabled: shouldBeEnabled,
      allowExternal: _settings.allowExternalDisplay,
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> setAllowExternalDisplay(bool allow) async {
    if (_disposed || _settings.allowExternalDisplay == allow) return;
    await _updateSettings(_settings.copyWith(allowExternalDisplay: allow));
    _status = await _port.setEnabled(
      enabled: shouldBeEnabled,
      allowExternal: _settings.allowExternalDisplay,
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> setAutoFullscreenGame(bool enabled) async {
    if (_disposed || _settings.autoFullscreenGame == enabled) return;
    await _updateSettings(_settings.copyWith(autoFullscreenGame: enabled));
  }

  Future<void> setBottomLayoutMode(BottomLayoutMode mode) async {
    if (_disposed || _settings.bottomLayoutMode == mode) return;
    await _updateSettings(_settings.copyWith(bottomLayoutMode: mode));
  }

  Future<void> setBrightness(double? brightness) async {
    if (_disposed) return;
    final next = brightness == null
        ? _settings.copyWith(clearBrightness: true)
        : _settings.copyWith(brightness: brightness);
    await _updateSettings(next);
    await _port.setBrightness(_settings.brightness);
  }

  Future<void> setScreenOff(bool off) async {
    if (_disposed) return;
    await _port.setScreenOff(off);
    await refreshStatus();
  }

  Future<void> setLastTabIndex(int index) async {
    if (_disposed || _settings.lastTabIndex == index) return;
    await _updateSettings(_settings.copyWith(lastTabIndex: index));
  }

  Future<void> _updateSettings(DualScreenSettings next) async {
    _settings = next;
    notifyListeners();
    await _store.save(next);
  }

  void _onNativeStatus(DualScreenStatus status) {
    if (_disposed || status == _status) return;
    _status = status;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _port.dispose();
    super.dispose();
  }
}

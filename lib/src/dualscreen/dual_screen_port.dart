// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/services.dart';

const String dualScreenControlChannelName =
    'app.yahagi.kancollebrowser/dualscreen';
const String dualScreenStateChannelName =
    'app.yahagi.kancollebrowser/dualscreen_state';
const String dualScreenCommandChannelName =
    'app.yahagi.kancollebrowser/dualscreen_command';

enum DualScreenReason {
  supported('supported'),
  noSecondaryDisplay('no_secondary_display'),
  notPresentation('not_presentation'),
  notInternal('not_internal'),
  noTouchDigitizer('no_touch_digitizer'),
  aspectNot4By3('aspect_not_4_3'),
  unavailable('unavailable');

  const DualScreenReason(this.wireName);

  final String wireName;

  static DualScreenReason parse(Object? raw) {
    for (final reason in values) {
      if (reason.wireName == raw) return reason;
    }
    return DualScreenReason.unavailable;
  }
}

enum DualScreenRuntimeState {
  unsupported('unsupported'),
  disabled('disabled'),
  active('active'),
  paused('paused'),
  screenOff('screen_off');

  const DualScreenRuntimeState(this.wireName);

  final String wireName;

  static DualScreenRuntimeState parse(Object? raw) {
    for (final state in values) {
      if (state.wireName == raw) return state;
    }
    return DualScreenRuntimeState.unsupported;
  }
}

class DualScreenStatus {
  const DualScreenStatus({
    this.supported = false,
    this.reason = DualScreenReason.noSecondaryDisplay,
    this.displayId,
    this.widthPx = 0,
    this.heightPx = 0,
    this.densityDpi = 0,
    this.rotation = 0,
    this.hasTouch = false,
    this.runtimeState = DualScreenRuntimeState.unsupported,
    this.brightness,
    this.screenOff = false,
  });

  final bool supported;
  final DualScreenReason reason;
  final int? displayId;
  final int widthPx;
  final int heightPx;
  final int densityDpi;
  final int rotation;
  final bool hasTouch;
  final DualScreenRuntimeState runtimeState;
  final double? brightness;
  final bool screenOff;

  bool get isActive =>
      runtimeState == DualScreenRuntimeState.active && !screenOff;

  bool get isPresentationAttached =>
      runtimeState == DualScreenRuntimeState.active ||
      runtimeState == DualScreenRuntimeState.paused ||
      runtimeState == DualScreenRuntimeState.screenOff;

  factory DualScreenStatus.fromMap(Object? raw) {
    if (raw is! Map) return const DualScreenStatus();
    return DualScreenStatus(
      supported: raw['supported'] == true,
      reason: DualScreenReason.parse(raw['reason']),
      displayId: (raw['displayId'] as num?)?.toInt(),
      widthPx: (raw['widthPx'] as num?)?.toInt() ?? 0,
      heightPx: (raw['heightPx'] as num?)?.toInt() ?? 0,
      densityDpi: (raw['densityDpi'] as num?)?.toInt() ?? 0,
      rotation: (raw['rotation'] as num?)?.toInt() ?? 0,
      hasTouch: raw['hasTouch'] == true,
      runtimeState: DualScreenRuntimeState.parse(raw['state']),
      brightness: (raw['brightness'] as num?)?.toDouble(),
      screenOff: raw['screenOff'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DualScreenStatus &&
      other.supported == supported &&
      other.reason == reason &&
      other.displayId == displayId &&
      other.widthPx == widthPx &&
      other.heightPx == heightPx &&
      other.densityDpi == densityDpi &&
      other.rotation == rotation &&
      other.hasTouch == hasTouch &&
      other.runtimeState == runtimeState &&
      other.brightness == brightness &&
      other.screenOff == screenOff;

  @override
  int get hashCode => Object.hash(
    supported,
    reason,
    displayId,
    widthPx,
    heightPx,
    densityDpi,
    rotation,
    hasTouch,
    runtimeState,
    brightness,
    screenOff,
  );
}

abstract interface class DualScreenPort {
  Future<DualScreenStatus> getStatus();
  Future<DualScreenStatus> setEnabled({
    required bool enabled,
    required bool allowExternal,
  });
  Future<void> setBrightness(double? value);
  Future<void> setScreenOff(bool off);
  Stream<DualScreenStatus> get displayChanges;
  void dispose();
}

final class MethodChannelDualScreenPort implements DualScreenPort {
  MethodChannelDualScreenPort({
    MethodChannel channel = const MethodChannel(dualScreenControlChannelName),
  }) : _channel = channel {
    _channel.setMethodCallHandler(_handleCall);
  }

  final MethodChannel _channel;
  final StreamController<DualScreenStatus> _changes =
      StreamController<DualScreenStatus>.broadcast();
  bool _disposed = false;

  Future<Object?> _handleCall(MethodCall call) async {
    if (_disposed) return null;
    if (call.method == 'onDisplayChanged') {
      _changes.add(DualScreenStatus.fromMap(call.arguments));
    }
    return null;
  }

  @override
  Stream<DualScreenStatus> get displayChanges => _changes.stream;

  @override
  Future<DualScreenStatus> getStatus() async {
    try {
      final result = await _channel.invokeMethod<Object?>('getStatus');
      return DualScreenStatus.fromMap(result);
    } on MissingPluginException {
      return const DualScreenStatus();
    } on PlatformException {
      return const DualScreenStatus();
    }
  }

  @override
  Future<DualScreenStatus> setEnabled({
    required bool enabled,
    required bool allowExternal,
  }) async {
    try {
      final result = await _channel.invokeMethod<Object?>(
        'setEnabled',
        <String, Object?>{'enabled': enabled, 'allowExternal': allowExternal},
      );
      return DualScreenStatus.fromMap(result);
    } on MissingPluginException {
      return const DualScreenStatus();
    } on PlatformException {
      return const DualScreenStatus();
    }
  }

  @override
  Future<void> setBrightness(double? value) async {
    try {
      await _channel.invokeMethod<Object?>('setBrightness', <String, Object?>{
        'value': value,
      });
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  @override
  Future<void> setScreenOff(bool off) async {
    try {
      await _channel.invokeMethod<Object?>('setScreenOff', <String, Object?>{
        'off': off,
      });
    } on MissingPluginException {
      // No-op on unsupported platforms.
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    unawaited(_changes.close());
  }
}

final class NoOpDualScreenPort implements DualScreenPort {
  const NoOpDualScreenPort();

  @override
  Stream<DualScreenStatus> get displayChanges =>
      const Stream<DualScreenStatus>.empty();

  @override
  Future<DualScreenStatus> getStatus() async => const DualScreenStatus();

  @override
  Future<DualScreenStatus> setEnabled({
    required bool enabled,
    required bool allowExternal,
  }) async => const DualScreenStatus();

  @override
  Future<void> setBrightness(double? value) async {}

  @override
  Future<void> setScreenOff(bool off) async {}

  @override
  void dispose() {}
}

abstract interface class DualScreenMessageTransport {
  Future<Uint8List?> send(Uint8List payload);
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler);
}

final class BinaryMessengerTransport implements DualScreenMessageTransport {
  BinaryMessengerTransport({
    required this.channelName,
    BinaryMessenger? binaryMessenger,
  }) : _binaryMessenger = binaryMessenger;

  final String channelName;
  final BinaryMessenger? _binaryMessenger;

  BinaryMessenger get _messenger =>
      _binaryMessenger ?? ServicesBinding.instance.defaultBinaryMessenger;

  @override
  Future<Uint8List?> send(Uint8List payload) async {
    final byteData = ByteData.sublistView(payload);
    final reply = await _messenger.send(channelName, byteData);
    if (reply == null) return null;
    return reply.buffer.asUint8List(reply.offsetInBytes, reply.lengthInBytes);
  }

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    if (handler == null) {
      _messenger.setMessageHandler(channelName, null);
      return;
    }
    _messenger.setMessageHandler(channelName, (ByteData? message) async {
      if (message == null) return null;
      final bytes = message.buffer.asUint8List(
        message.offsetInBytes,
        message.lengthInBytes,
      );
      final response = await handler(bytes);
      if (response == null) return null;
      return ByteData.sublistView(response);
    });
  }
}

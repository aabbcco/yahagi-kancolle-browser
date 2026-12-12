// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'bottom_command_protocol.dart';
import 'dual_screen_port.dart';

final class BottomCommandClient extends ChangeNotifier {
  BottomCommandClient({
    required DualScreenMessageTransport transport,
    Duration commandTimeout = const Duration(seconds: 5),
  }) : _transport = transport,
       _commandTimeout = commandTimeout;

  final DualScreenMessageTransport _transport;
  final Duration _commandTimeout;

  int _sequence = 0;
  bool _bridgeReady = false;
  bool _disposed = false;
  bool _pendingMasterRequest = false;
  Completer<bool>? _readyCompleter;
  String? _statusMessage;
  bool _statusIsError = false;

  bool get bridgeReady => _bridgeReady;
  String? get statusMessage => _statusMessage;
  bool get statusIsError => _statusIsError;

  void clearStatus() {
    if (_statusMessage == null) return;
    _statusMessage = null;
    _statusIsError = false;
    notifyListeners();
  }

  /// Sends `bridge.ready` with bounded exponential backoff until primary
  /// acknowledges it, guarding startup attach timing races (v1.3 §5.3).
  Future<bool> ensureBridgeReady({
    Duration initialDelay = const Duration(milliseconds: 100),
    int maxAttempts = 8,
  }) async {
    if (_bridgeReady) return true;
    final active = _readyCompleter;
    if (active != null) return active.future;

    final completer = Completer<bool>();
    _readyCompleter = completer;

    try {
      var delay = initialDelay;
      for (var attempt = 0; attempt < maxAttempts && !_disposed; attempt++) {
        final response = await _sendRaw(DualScreenCommands.bridgeReady);
        if (response != null && response.ok) {
          _bridgeReady = true;
          if (!_disposed) notifyListeners();
          completer.complete(true);
          return true;
        }
        if (attempt + 1 < maxAttempts) {
          await Future<void>.delayed(delay);
          delay *= 2;
        }
      }
      if (!completer.isCompleted) completer.complete(false);
      return false;
    } finally {
      if (identical(_readyCompleter, completer)) {
        _readyCompleter = null;
      }
    }
  }

  Future<bool> requestMasterSync() async {
    if (_disposed || _pendingMasterRequest) return false;
    _pendingMasterRequest = true;
    try {
      final response = await _sendRaw(DualScreenCommands.requestMaster);
      return response?.ok ?? false;
    } finally {
      _pendingMasterRequest = false;
    }
  }

  Future<BottomCommandResponse> reloadGameFrame() =>
      sendCommand(DualScreenCommands.reloadFrame);

  Future<BottomCommandResponse> toggleFullscreen() =>
      sendCommand(DualScreenCommands.toggleFullscreen);

  Future<BottomCommandResponse> setMuted(bool muted) => sendCommand(
    DualScreenCommands.setMuted,
    <String, Object?>{'muted': muted},
  );

  Future<BottomCommandResponse> captureScreenshot() =>
      sendCommand(DualScreenCommands.screenshot);

  Future<BottomCommandResponse> openPage(String pageKey) => sendCommand(
    DualScreenCommands.openPage,
    <String, Object?>{'page': pageKey},
  );

  Future<BottomCommandResponse> sleepBottomScreen() =>
      sendCommand(DualScreenCommands.sleepScreen);

  Future<BottomCommandResponse> setMoraleTracked(String teamId, bool tracked) =>
      sendCommand(DualScreenCommands.moraleSetTracked, <String, Object?>{
        'teamId': teamId,
        'tracked': tracked,
      });

  Future<BottomCommandResponse> setMoraleThreshold(
    String teamId,
    int threshold,
  ) => sendCommand(DualScreenCommands.moraleSetThreshold, <String, Object?>{
    'teamId': teamId,
    'threshold': threshold,
  });

  Future<BottomCommandResponse> sendCommand(
    String command, [
    Map<String, Object?> args = const <String, Object?>{},
  ]) async {
    if (_disposed) {
      return const BottomCommandResponse(
        id: '',
        ok: false,
        error: 'client_disposed',
      );
    }
    final id = 'c-${++_sequence}';
    final request = BottomCommandRequest(id: id, command: command, args: args);
    try {
      final replyBytes = await _transport
          .send(request.encodeBytes())
          .timeout(_commandTimeout);
      final response = BottomCommandResponse.decodeBytes(replyBytes);
      if (response == null) {
        return BottomCommandResponse(id: id, ok: false, error: 'no_response');
      }
      return response;
    } on TimeoutException {
      return BottomCommandResponse(id: id, ok: false, error: 'timeout');
    }
  }

  Future<BottomCommandResponse?> _sendRaw(String command) async {
    if (_disposed) return null;
    final id = 'c-${++_sequence}';
    final request = BottomCommandRequest(id: id, command: command);
    try {
      final replyBytes = await _transport
          .send(request.encodeBytes())
          .timeout(_commandTimeout);
      return BottomCommandResponse.decodeBytes(replyBytes);
    } on TimeoutException {
      return null;
    }
  }

  void setStatusNotice(String message, {bool isError = false}) {
    if (_disposed) return;
    _statusMessage = message;
    _statusIsError = isError;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

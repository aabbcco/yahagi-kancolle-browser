import 'dart:convert';
import 'dart:typed_data';

abstract final class DualScreenCommands {
  static const String reloadFrame = 'game.reloadFrame';
  static const String toggleFullscreen = 'game.toggleFullscreen';
  static const String setMuted = 'audio.setMuted';
  static const String screenshot = 'capture.screenshot';
  static const String openPage = 'nav.openPage';
  static const String sleepScreen = 'dualscreen.sleep';
  static const String moraleSetTracked = 'morale.setTracked';
  static const String moraleSetThreshold = 'morale.setThreshold';

  // Internal bridge lifecycle / retransmission commands (not user-visible).
  static const String bridgeReady = 'bridge.ready';
  static const String requestMaster = 'sync.requestMaster';

  static const Set<String> whitelist = <String>{
    reloadFrame,
    toggleFullscreen,
    setMuted,
    screenshot,
    openPage,
    sleepScreen,
    moraleSetTracked,
    moraleSetThreshold,
    bridgeReady,
    requestMaster,
  };
}

class BottomCommandRequest {
  const BottomCommandRequest({
    required this.id,
    required this.command,
    this.args = const <String, Object?>{},
  });

  final String id;
  final String command;
  final Map<String, Object?> args;

  Uint8List encodeBytes() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object?>{
        'v': 1,
        'id': id,
        'command': command,
        'args': args,
      }),
    ),
  );

  static BottomCommandRequest? decodeBytes(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      if (decoded['v'] != 1) return null;
      final id = decoded['id'];
      final command = decoded['command'];
      if (id is! String ||
          id.isEmpty ||
          command is! String ||
          command.isEmpty) {
        return null;
      }
      final rawArgs = decoded['args'];
      final args = rawArgs is Map
          ? <String, Object?>{
              for (final entry in rawArgs.entries)
                if (entry.key is String) entry.key as String: entry.value,
            }
          : const <String, Object?>{};
      return BottomCommandRequest(id: id, command: command, args: args);
    } catch (_) {
      return null;
    }
  }
}

class BottomCommandResponse {
  const BottomCommandResponse({
    required this.id,
    required this.ok,
    this.status,
    this.error,
    this.data = const <String, Object?>{},
  });

  final String id;
  final bool ok;
  final String? status;
  final String? error;
  final Map<String, Object?> data;

  Uint8List encodeBytes() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object?>{
        'v': 1,
        'id': id,
        'ok': ok,
        if (status != null) 'status': status,
        if (error != null) 'error': error,
        if (data.isNotEmpty) 'data': data,
      }),
    ),
  );

  static BottomCommandResponse? decodeBytes(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      final id = decoded['id']?.toString() ?? '';
      final rawData = decoded['data'];
      final data = rawData is Map
          ? <String, Object?>{
              for (final entry in rawData.entries)
                if (entry.key is String) entry.key as String: entry.value,
            }
          : const <String, Object?>{};
      return BottomCommandResponse(
        id: id,
        ok: decoded['ok'] == true,
        status: decoded['status'] as String?,
        error: decoded['error'] as String?,
        data: data,
      );
    } catch (_) {
      return null;
    }
  }
}

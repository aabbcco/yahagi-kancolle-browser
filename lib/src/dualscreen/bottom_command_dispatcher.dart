// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import '../audio/game_audio_controller.dart';
import '../browser/game_screenshot_controller.dart';
import 'bottom_command_protocol.dart';
import 'dual_screen_port.dart';

final class BottomCommandDispatcher {
  BottomCommandDispatcher({
    required DualScreenMessageTransport transport,
    this.audioController,
    this.screenshotController,
    this.onBridgeReady,
    this.onRequestMaster,
    this.onReloadGameFrame,
    this.onToggleFullscreen,
    this.onOpenPage,
    this.onSleepScreen,
    this.onSetMoraleTracked,
    this.onSetMoraleThreshold,
    this.isInGameWorkspace,
  }) : _transport = transport {
    _transport.setHandler(_handleBytes);
  }

  final DualScreenMessageTransport _transport;
  final GameAudioController? audioController;
  final GameScreenshotController? screenshotController;

  VoidCallback? onBridgeReady;
  VoidCallback? onRequestMaster;
  VoidCallback? onReloadGameFrame;
  bool Function()? onToggleFullscreen;
  bool Function(String pageKey)? onOpenPage;
  VoidCallback? onSleepScreen;
  void Function(String teamId, bool tracked)? onSetMoraleTracked;
  void Function(String teamId, int threshold)? onSetMoraleThreshold;
  bool Function()? isInGameWorkspace;

  bool _disposed = false;

  Future<Uint8List?> _handleBytes(Uint8List bytes) async {
    if (_disposed) return null;
    final request = BottomCommandRequest.decodeBytes(bytes);
    if (request == null) {
      return const BottomCommandResponse(
        id: '',
        ok: false,
        error: 'invalid_request',
      ).encodeBytes();
    }
    final response = await dispatch(request);
    return response.encodeBytes();
  }

  Future<BottomCommandResponse> dispatch(BottomCommandRequest request) async {
    if (!DualScreenCommands.whitelist.contains(request.command)) {
      return BottomCommandResponse(
        id: request.id,
        ok: false,
        error: 'unknown_command',
      );
    }

    switch (request.command) {
      case DualScreenCommands.bridgeReady:
        onBridgeReady?.call();
        return BottomCommandResponse(id: request.id, ok: true, status: 'ready');

      case DualScreenCommands.requestMaster:
        onRequestMaster?.call();
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          status: 'accepted',
        );

      case DualScreenCommands.reloadFrame:
        final reload = onReloadGameFrame;
        if (reload == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unavailable',
          );
        }
        // Schedule asynchronously after returning accepted receipt so dialog
        // interaction on the primary screen never blocks the reply.
        scheduleMicrotask(reload);
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          status: 'accepted',
        );

      case DualScreenCommands.toggleFullscreen:
        final toggle = onToggleFullscreen;
        if (toggle == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unavailable',
          );
        }
        final fullscreen = toggle();
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          data: <String, Object?>{'fullscreen': fullscreen},
        );

      case DualScreenCommands.setMuted:
        final audio = audioController;
        if (audio == null || !audio.canToggle) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'audio_unavailable',
          );
        }
        final mutedArg = request.args['muted'];
        final targetMuted = mutedArg is bool ? mutedArg : !audio.isMuted;
        await audio.setMuted(targetMuted);
        if (audio.errorMessage != null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'audio_toggle_failed',
            data: <String, Object?>{'muted': audio.isMuted},
          );
        }
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          data: <String, Object?>{'muted': audio.isMuted},
        );

      case DualScreenCommands.screenshot:
        if (isInGameWorkspace != null && !isInGameWorkspace!()) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'webview_not_found',
          );
        }
        final capture = screenshotController;
        if (capture == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unavailable',
          );
        }
        final result = await capture.capture();
        final path = result.path;
        if (path != null && path.isNotEmpty) {
          return BottomCommandResponse(
            id: request.id,
            ok: true,
            data: <String, Object?>{'path': path},
          );
        }
        return BottomCommandResponse(
          id: request.id,
          ok: false,
          error: result.errorMessage ?? 'screenshot_failed',
        );

      case DualScreenCommands.openPage:
        final open = onOpenPage;
        final page = request.args['page'];
        if (open == null || page is! String || page.isEmpty) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'invalid_page',
          );
        }
        final accepted = open(page);
        if (!accepted) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unknown_page',
          );
        }
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          data: <String, Object?>{'page': page},
        );

      case DualScreenCommands.sleepScreen:
        final sleep = onSleepScreen;
        if (sleep == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unavailable',
          );
        }
        scheduleMicrotask(sleep);
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          status: 'accepted',
        );

      case DualScreenCommands.moraleSetTracked:
        final teamId = request.args['teamId'];
        final tracked = request.args['tracked'];
        if (teamId is! String || teamId.isEmpty || tracked is! bool) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'invalid_args',
          );
        }
        final handler = onSetMoraleTracked;
        if (handler == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unsupported',
          );
        }
        handler(teamId, tracked);
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          data: <String, Object?>{'teamId': teamId, 'tracked': tracked},
        );

      case DualScreenCommands.moraleSetThreshold:
        final teamId = request.args['teamId'];
        final rawThreshold = request.args['threshold'];
        if (teamId is! String || teamId.isEmpty || rawThreshold is! num) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'invalid_args',
          );
        }
        final threshold = rawThreshold.toInt();
        if (threshold < 0 || threshold > 49) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'invalid_args',
          );
        }
        final handler = onSetMoraleThreshold;
        if (handler == null) {
          return BottomCommandResponse(
            id: request.id,
            ok: false,
            error: 'unsupported',
          );
        }
        handler(teamId, threshold);
        return BottomCommandResponse(
          id: request.id,
          ok: true,
          data: <String, Object?>{'teamId': teamId, 'threshold': threshold},
        );
    }

    return BottomCommandResponse(
      id: request.id,
      ok: false,
      error: 'unknown_command',
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _transport.setHandler(null);
  }
}

typedef VoidCallback = void Function();

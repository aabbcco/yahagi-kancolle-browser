import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/audio/game_audio_controller.dart';
import 'package:yahagi_kancolle_browser/src/audio/game_audio_port.dart';
import 'package:yahagi_kancolle_browser/src/audio/game_audio_store.dart';
import 'package:yahagi_kancolle_browser/src/browser/game_screenshot_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_client.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_command_dispatcher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';

class _FakeAudioStore implements GameAudioStore {
  bool? muted = false;
  bool? bg = false;

  @override
  Future<bool?> readMuted() async => muted;

  @override
  Future<void> writeMuted(bool value) async {
    muted = value;
  }

  @override
  Future<bool?> readBackgroundPlaybackEnabled() async => bg;

  @override
  Future<void> writeBackgroundPlaybackEnabled(bool value) async {
    bg = value;
  }
}

class _FakeAudioPort implements GameAudioPort {
  bool supported = true;
  int setMutedCalls = 0;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<void> setMuted(bool muted) async {
    setMutedCalls++;
  }
}

class _FakeScreenshotPort implements GameScreenshotPort {
  String resultPath = '/tmp/snap.png';
  Object? error;

  @override
  Future<String> captureWebView() async {
    if (error != null) throw error!;
    return resultPath;
  }
}

class _InMemoryLoopbackTransport implements DualScreenMessageTransport {
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async {
    final handler = _handler;
    if (handler == null) return null;
    return handler(payload);
  }

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

void main() {
  group('BottomCommandDispatcher & BottomCommandClient', () {
    test(
      'enforces whitelist and supports reloadFrame / toggleFullscreen / openPage',
      () async {
        final transport = _InMemoryLoopbackTransport();
        var reloaded = false;
        var fullscreen = false;
        String? openedPage;

        final dispatcher = BottomCommandDispatcher(
          transport: transport,
          onReloadGameFrame: () => reloaded = true,
          onToggleFullscreen: () {
            fullscreen = !fullscreen;
            return fullscreen;
          },
          onOpenPage: (page) {
            if (page == 'fleet') {
              openedPage = page;
              return true;
            }
            return false;
          },
        );
        final client = BottomCommandClient(transport: transport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
        });

        final unknown = await client.sendCommand('kcsapi.directAttack');
        expect(unknown.ok, isFalse);
        expect(unknown.error, 'unknown_command');

        final reloadRes = await client.reloadGameFrame();
        expect(reloadRes.ok, isTrue);
        expect(reloadRes.status, 'accepted');
        await Future<void>.delayed(Duration.zero);
        expect(reloaded, isTrue);

        final fsRes = await client.toggleFullscreen();
        expect(fsRes.ok, isTrue);
        expect(fsRes.data['fullscreen'], isTrue);

        final badPage = await client.openPage('unknown');
        expect(badPage.ok, isFalse);

        final okPage = await client.openPage('fleet');
        expect(okPage.ok, isTrue);
        expect(openedPage, 'fleet');
      },
    );

    test('audio.setMuted is idempotent and checks canToggle', () async {
      final audioPort = _FakeAudioPort();
      final audio = await GameAudioController.load(_FakeAudioStore());
      final transport = _InMemoryLoopbackTransport();
      final dispatcher = BottomCommandDispatcher(
        transport: transport,
        audioController: audio,
      );
      final client = BottomCommandClient(transport: transport);
      addTearDown(() {
        client.dispose();
        dispatcher.dispose();
        audio.dispose();
      });

      // Before port attaches, audio_unavailable is returned.
      final denied = await client.setMuted(true);
      expect(denied.ok, isFalse);
      expect(denied.error, 'audio_unavailable');

      await audio.attachPort(audioPort);
      // Already unmuted -> setting muted=false should be an idempotent no-op.
      final noop = await client.setMuted(false);
      expect(noop.ok, isTrue);
      expect(noop.data['muted'], isFalse);
      expect(audioPort.setMutedCalls, 1); // only initial attach reconcile

      final muted = await client.setMuted(true);
      expect(muted.ok, isTrue);
      expect(muted.data['muted'], isTrue);
      expect(audio.isMuted, isTrue);
    });

    test(
      'capture.screenshot requires game workspace and non-empty path',
      () async {
        final screenshotPort = _FakeScreenshotPort();
        final screenshot = GameScreenshotController(screenshotPort);
        final transport = _InMemoryLoopbackTransport();
        var inGame = false;
        final dispatcher = BottomCommandDispatcher(
          transport: transport,
          screenshotController: screenshot,
          isInGameWorkspace: () => inGame,
        );
        final client = BottomCommandClient(transport: transport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
        });

        final notInGame = await client.captureScreenshot();
        expect(notInGame.ok, isFalse);
        expect(notInGame.error, 'webview_not_found');

        inGame = true;
        screenshotPort.resultPath = '/sdcard/Pictures/Yahagi/shot.png';
        final ok = await client.captureScreenshot();
        expect(ok.ok, isTrue);
        expect(ok.data['path'], '/sdcard/Pictures/Yahagi/shot.png');

        screenshotPort.error = StateError('capture failed');
        final failed = await client.captureScreenshot();
        expect(failed.ok, isFalse);
      },
    );

    test(
      'ensureBridgeReady retries with backoff until primary attaches handler',
      () async {
        final transport = _InMemoryLoopbackTransport();
        final client = BottomCommandClient(transport: transport);
        addTearDown(client.dispose);

        // Attach primary dispatcher after 120ms so first attempt fails and retry succeeds.
        BottomCommandDispatcher? dispatcher;
        var readyCalled = false;
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          dispatcher = BottomCommandDispatcher(
            transport: transport,
            onBridgeReady: () => readyCalled = true,
          );
        });

        final acked = await client.ensureBridgeReady(
          initialDelay: const Duration(milliseconds: 50),
          maxAttempts: 5,
        );
        expect(acked, isTrue);
        expect(readyCalled, isTrue);
        dispatcher?.dispose();
      },
    );

    test(
      'sleepBottomScreen invokes onSleepScreen on host dispatcher',
      () async {
        final transport = _InMemoryLoopbackTransport();
        var slept = false;

        final dispatcher = BottomCommandDispatcher(
          transport: transport,
          onSleepScreen: () => slept = true,
        );
        final client = BottomCommandClient(transport: transport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
        });

        final response = await client.sleepBottomScreen();
        await Future<void>.delayed(Duration.zero);

        expect(response.ok, isTrue);
        expect(slept, isTrue);
      },
    );

    test(
      'setMoraleTracked and setMoraleThreshold validate args and forward to callbacks',
      () async {
        final transport = _InMemoryLoopbackTransport();
        final trackedEvents = <(String, bool)>[];
        final thresholdEvents = <(String, int)>[];

        final dispatcher = BottomCommandDispatcher(
          transport: transport,
          onSetMoraleTracked: (teamId, tracked) =>
              trackedEvents.add((teamId, tracked)),
          onSetMoraleThreshold: (teamId, threshold) =>
              thresholdEvents.add((teamId, threshold)),
        );
        final client = BottomCommandClient(transport: transport);
        addTearDown(() {
          client.dispose();
          dispatcher.dispose();
        });

        final trackedRes = await client.setMoraleTracked('fleet:1', true);
        expect(trackedRes.ok, isTrue);
        expect(trackedEvents, <(String, bool)>[('fleet:1', true)]);

        final thresholdRes = await client.setMoraleThreshold('preset:2', 45);
        expect(thresholdRes.ok, isTrue);
        expect(thresholdEvents, <(String, int)>[('preset:2', 45)]);

        final emptyTeam = await client.setMoraleTracked('', true);
        expect(emptyTeam.ok, isFalse);
        expect(emptyTeam.error, 'invalid_args');

        final lowThreshold = await client.setMoraleThreshold('fleet:1', -1);
        expect(lowThreshold.ok, isFalse);
        expect(lowThreshold.error, 'invalid_args');

        final highThreshold = await client.setMoraleThreshold('fleet:1', 50);
        expect(highThreshold.ok, isFalse);
        expect(highThreshold.error, 'invalid_args');
      },
    );
  });
}

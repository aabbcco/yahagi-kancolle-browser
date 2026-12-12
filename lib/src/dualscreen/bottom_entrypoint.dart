import 'dart:async';

import 'package:flutter/widgets.dart';

import 'bottom_app.dart';
import 'bottom_command_client.dart';
import 'bottom_state_store.dart';
import 'dual_screen_port.dart';

@pragma('vm:entry-point')
void bottomMain() {
  WidgetsFlutterBinding.ensureInitialized();

  final stateTransport = BinaryMessengerTransport(
    channelName: dualScreenStateChannelName,
  );
  final commandTransport = BinaryMessengerTransport(
    channelName: dualScreenCommandChannelName,
  );

  final commandClient = BottomCommandClient(transport: commandTransport);
  final store = BottomStateStore(
    stateTransport: stateTransport,
    onRequestMaster: () => unawaited(commandClient.requestMasterSync()),
  );

  runApp(BottomApp(store: store, commandClient: commandClient));

  unawaited(store.initializeSubtitlesFallback());
  unawaited(store.initializeBundledCatalogs());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(commandClient.ensureBridgeReady());
  });
}

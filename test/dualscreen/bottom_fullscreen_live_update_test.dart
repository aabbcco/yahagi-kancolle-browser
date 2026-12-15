import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_publisher.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_store.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_controller.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_port.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/layout_settings_store.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_controller.dart';
import 'package:yahagi_kancolle_browser/src/settings/safety_settings_store.dart';

import '../fixtures/kcsapi_fixtures.dart';

class _LoopbackDualScreenTransport implements DualScreenMessageTransport {
  final List<DualScreenEnvelope> sent = <DualScreenEnvelope>[];
  Future<Uint8List?> Function(Uint8List payload)? _handler;

  @override
  Future<Uint8List?> send(Uint8List payload) async {
    sent.add(DualScreenEnvelope.decodeBytes(payload));
    final handler = _handler;
    if (handler != null) {
      return handler(payload);
    }
    return null;
  }

  @override
  void setHandler(Future<Uint8List?> Function(Uint8List payload)? handler) {
    _handler = handler;
  }
}

Map<String, Object?> _portEvent({
  required int dockState,
  int? completeTimeMs,
}) => <String, Object?>{
  'api_basic': <String, Object?>{'api_member_id': 12345, 'api_level': 100},
  'api_ship': <Object?>[
    <String, Object?>{
      'api_id': 1001,
      'api_ship_id': 101,
      'api_lv': 10,
      'api_nowhp': 4,
      'api_maxhp': 39,
      'api_ndock_time': 60000,
    },
  ],
  'api_ndock': <Object?>[
    <String, Object?>{
      'api_id': 1,
      'api_state': dockState,
      'api_ship_id': dockState == 0 ? 0 : 1001,
      'api_complete_time': dockState == 0 ? 0 : (completeTimeMs ?? 0),
    },
    <String, Object?>{'api_id': 2, 'api_state': 0},
  ],
};

Map<String, Object?> _questListEvent({required int state}) => <String, Object?>{
  'api_exec_count': state == 1 ? 0 : 1,
  'api_list': <Object?>[
    <String, Object?>{
      'api_no': 201,
      'api_category': 2,
      'api_type': 2,
      'api_state': state,
      'api_progress_flag': state == 3 ? 2 : 0,
      'api_title': '敵艦隊を撃破せよ！',
      'api_detail': '敵艦隊を捕捉、これを撃破せよ！',
      'api_get_material': <int>[50, 50, 0, 0],
    },
  ],
};

List<Object?> _kdockEvent({required int completeTimeMs}) => <Object?>[
  <String, Object?>{
    'api_id': 1,
    'api_state': 2,
    'api_created_ship_id': 102,
    'api_complete_time': completeTimeMs,
    'api_item1': 30,
    'api_item2': 30,
    'api_item3': 30,
    'api_item4': 30,
    'api_item5': 1,
  },
  <String, Object?>{'api_id': 2, 'api_state': 0},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('上屏全屏时，接任务、建造与入渠的实时更新均同步到下屏 Store', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final layoutSettings = await LayoutSettingsController.load(
      SharedPreferencesLayoutSettingsStore(),
    );
    final safetySettings = await SafetySettingsController.load(
      SharedPreferencesSafetySettingsStore(),
    );
    final dualScreenController = await DualScreenController.load(
      store: InMemoryDualScreenSettingsStore(),
      port: const NoOpDualScreenPort(),
    );
    final controller = GameStateController();
    final transport = _LoopbackDualScreenTransport();
    final store = BottomStateStore(stateTransport: transport);
    final publisher = BottomStatePublisher(
      transport: transport,
      dualScreenController: dualScreenController,
      gameStateController: controller,
      layoutSettingsController: layoutSettings,
      safetySettingsController: safetySettings,
      alwaysSendInTests: true,
      useBackgroundIsolateForMaster: false,
      // 模拟上屏处于游戏全屏。
      isGameFullscreen: () => true,
    );
    addTearDown(() {
      publisher.dispose();
      store.dispose();
      layoutSettings.dispose();
      safetySettings.dispose();
      dualScreenController.dispose();
      controller.dispose();
    });

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }

    // 先下发一次设置包（含全屏标记），对应真实链路中副屏握手后的同步。
    publisher.notifySettingsChanged();
    await settle();
    expect(transport.sent, isNotEmpty);
    expect(store.settings.gameFullscreen, isTrue);
    expect(store.lastDecodeError, isNull);

    // 初始主数据与母港数据同步。
    controller.accept(start2Event);
    controller.accept(
      kcsapiEvent('/kcsapi/api_port/port', _portEvent(dockState: 0)),
    );
    await controller.idle;
    await settle();
    expect(store.hasMasterData, isTrue);
    expect(store.hasAccountData, isTrue);

    // 1. 接任务：先出现未接取任务，再经 api_req_quest/start 接取，再推进到完成态。
    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_get_member/questlist',
        _questListEvent(state: 1),
      ),
    );
    await controller.idle;
    await settle();
    expect(controller.state.availableQuests[201]?.state, 1);
    expect(store.gameStateController.state.hasQuestData, isTrue);
    expect(store.gameStateController.state.quests[201], isNull);

    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_req_quest/start',
        null,
        includeApiData: false,
        requestParams: const <String, Object?>{'api_quest_id': '201'},
      ),
    );
    await controller.idle;
    await settle();
    expect(store.gameStateController.state.quests[201]?.isAccepted, isTrue);
    expect(store.gameStateController.state.quests[201]?.state, 2);

    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_get_member/questlist',
        _questListEvent(state: 3),
      ),
    );
    await controller.idle;
    await settle();
    expect(store.gameStateController.state.quests[201]?.state, 3);

    // 2. 建造：createship + kdock 响应后下屏建造槽应立即更新。
    final buildCompleteMs = DateTime.utc(
      2026,
      7,
      30,
      11,
      0,
    ).millisecondsSinceEpoch;
    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_req_kousyou/createship',
        null,
        includeApiData: false,
        requestParams: const <String, Object?>{'api_kdock_id': '1'},
      ),
    );
    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_get_member/kdock',
        _kdockEvent(completeTimeMs: buildCompleteMs),
      ),
    );
    await controller.idle;
    await settle();
    final buildDock = store.gameStateController.state.constructionDocks
        .firstWhere((d) => d.id == 1);
    expect(buildDock.isBuilding, isTrue);
    expect(buildDock.createdShipMasterId, 102);

    // 3. 入渠：nyukyo/start 开始入渠 -> ndock 补充完成时间 -> port 结束入渠。
    controller.accept(
      kcsapiEvent(
        '/kcsapi/api_req_nyukyo/start',
        null,
        includeApiData: false,
        requestParams: const <String, Object?>{
          'api_ndock_id': '1',
          'api_ship_id': '1001',
          'api_highspeed': '0',
        },
      ),
    );
    await controller.idle;
    await settle();
    var repairDock = store.gameStateController.state.repairDocks.firstWhere(
      (d) => d.id == 1,
    );
    expect(repairDock.isRepairing, isTrue);
    expect(repairDock.shipId, 1001);

    final repairCompleteMs = DateTime.utc(
      2026,
      7,
      30,
      10,
      30,
    ).millisecondsSinceEpoch;
    controller.accept(
      kcsapiEvent('/kcsapi/api_get_member/ndock', <Object?>[
        <String, Object?>{
          'api_id': 1,
          'api_state': 1,
          'api_ship_id': 1001,
          'api_complete_time': repairCompleteMs,
        },
        <String, Object?>{'api_id': 2, 'api_state': 0},
      ]),
    );
    await controller.idle;
    await settle();
    repairDock = store.gameStateController.state.repairDocks.firstWhere(
      (d) => d.id == 1,
    );
    expect(repairDock.completionTime?.millisecondsSinceEpoch, repairCompleteMs);

    controller.accept(
      kcsapiEvent('/kcsapi/api_port/port', _portEvent(dockState: 0)),
    );
    await controller.idle;
    await settle();
    repairDock = store.gameStateController.state.repairDocks.firstWhere(
      (d) => d.id == 1,
    );
    expect(repairDock.isRepairing, isFalse);

    expect(store.lastDecodeError, isNull);
    expect(store.settings.gameFullscreen, isTrue);
    final settingsPackets = transport.sent
        .where((e) => e.kind == DualScreenMessageKind.settings)
        .map((e) => SettingsProjection.fromJson(e.payload))
        .toList();
    expect(settingsPackets, isNotEmpty);
    expect(settingsPackets.every((s) => s.gameFullscreen), isTrue);
  });

  testWidgets('上屏切换全屏时，状态标记同步到下屏 Store', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final layoutSettings = await LayoutSettingsController.load(
      SharedPreferencesLayoutSettingsStore(),
    );
    final safetySettings = await SafetySettingsController.load(
      SharedPreferencesSafetySettingsStore(),
    );
    final dualScreenController = await DualScreenController.load(
      store: InMemoryDualScreenSettingsStore(),
      port: const NoOpDualScreenPort(),
    );
    final controller = GameStateController();
    var fullscreen = false;
    final transport = _LoopbackDualScreenTransport();
    final store = BottomStateStore(stateTransport: transport);
    final publisher = BottomStatePublisher(
      transport: transport,
      dualScreenController: dualScreenController,
      gameStateController: controller,
      layoutSettingsController: layoutSettings,
      safetySettingsController: safetySettings,
      alwaysSendInTests: true,
      useBackgroundIsolateForMaster: false,
      isGameFullscreen: () => fullscreen,
    );
    addTearDown(() {
      publisher.dispose();
      store.dispose();
      layoutSettings.dispose();
      safetySettings.dispose();
      dualScreenController.dispose();
      controller.dispose();
    });

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }

    publisher.notifySettingsChanged();
    await settle();
    expect(store.settings.gameFullscreen, isFalse);

    fullscreen = true;
    publisher.notifySettingsChanged();
    await settle();
    expect(store.settings.gameFullscreen, isTrue);

    fullscreen = false;
    publisher.notifySettingsChanged();
    await settle();
    expect(store.settings.gameFullscreen, isFalse);
  });
}

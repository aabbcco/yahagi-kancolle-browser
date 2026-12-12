import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:yahagi_kancolle_browser/l10n/app_localizations.dart';

import '../battle/battle_detail_strings.dart';
import '../battle/battle_models.dart';
import '../battle/battle_pills.dart' as battle_pills;
import '../game_state/combat_state.dart';
import '../game_state/fleet_metrics.dart';
import '../game_state/game_state.dart';
import '../notification/notification_timer_anchor_store.dart';
import '../quest/quest_catalog.dart';
import '../settings/battle_status_effect_settings.dart';
import '../settings/fleet_display_options.dart';
import '../settings/header_resource_settings.dart';
import '../settings/ui_font_size.dart';
import '../sortie_experience/sortie_experience_controller.dart';
import '../theme/app_theme.dart';
import '../theme/custom_font_descriptor.dart';
import '../toolbox/morale_lookup_controller.dart';
import '../toolbox/morale_lookup_page.dart';
import 'dual_screen_settings.dart';

const int dualScreenProtocolVersion = 1;

enum DualScreenMessageKind {
  master,
  account,
  battle,
  settings,
  sortieExperience,
  moraleLookup,
}

class DualScreenScope {
  const DualScreenScope({this.memberId = 0, this.generation = 0});

  final int memberId;
  final int generation;

  Map<String, Object?> toJson() => <String, Object?>{
    'memberId': memberId,
    'generation': generation,
  };

  factory DualScreenScope.fromJson(Object? value) {
    if (value is! Map) return const DualScreenScope();
    return DualScreenScope(
      memberId: (value['memberId'] as num?)?.toInt() ?? 0,
      generation: (value['generation'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DualScreenScope &&
      other.memberId == memberId &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(memberId, generation);
}

class DualScreenEnvelope {
  const DualScreenEnvelope({
    required this.seq,
    required this.kind,
    required this.masterVersion,
    required this.scope,
    required this.sentAtMs,
    required this.payload,
  });

  final int seq;
  final DualScreenMessageKind kind;
  final int masterVersion;
  final DualScreenScope scope;
  final int sentAtMs;
  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => <String, Object?>{
    'v': dualScreenProtocolVersion,
    'seq': seq,
    'kind': kind.name,
    'masterVersion': masterVersion,
    'scope': scope.toJson(),
    'sentAt': sentAtMs,
    'payload': payload,
  };

  Uint8List encodeBytes() =>
      Uint8List.fromList(utf8.encode(jsonEncode(toJson())));

  static Future<Uint8List> encodeBytesInBackground(DualScreenEnvelope env) {
    final map = env.toJson();
    return Isolate.run(() => Uint8List.fromList(utf8.encode(jsonEncode(map))));
  }

  static DualScreenEnvelope decodeBytes(Uint8List bytes) {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) {
      throw const FormatException('Envelope root must be a JSON object');
    }
    if (decoded['v'] != dualScreenProtocolVersion) {
      throw FormatException('Unsupported protocol version: ${decoded['v']}');
    }
    final seqRaw = decoded['seq'];
    final kindRaw = decoded['kind'];
    final masterVerRaw = decoded['masterVersion'];
    final sentAtRaw = decoded['sentAt'];
    final payloadRaw = decoded['payload'];
    if (seqRaw is! num ||
        kindRaw is! String ||
        masterVerRaw is! num ||
        sentAtRaw is! num ||
        payloadRaw is! Map) {
      throw const FormatException('Missing required envelope fields');
    }
    final kind = DualScreenMessageKind.values.firstWhere(
      (value) => value.name == kindRaw,
      orElse: () => throw FormatException('Unknown message kind: $kindRaw'),
    );
    return DualScreenEnvelope(
      seq: seqRaw.toInt(),
      kind: kind,
      masterVersion: masterVerRaw.toInt(),
      scope: DualScreenScope.fromJson(decoded['scope']),
      sentAtMs: sentAtRaw.toInt(),
      payload: _stringKeyedMap(payloadRaw),
    );
  }
}

class MasterProjection {
  const MasterProjection({
    required this.masterShips,
    required this.masterShipTypes,
    required this.masterSlotItems,
    required this.masterSlotItemTypes,
    required this.masterMissions,
    required this.masterMapInfos,
    required this.masterMapAreas,
  });

  final Map<int, MasterShip> masterShips;
  final Map<int, MasterShipType> masterShipTypes;
  final Map<int, MasterSlotItem> masterSlotItems;
  final Map<int, String> masterSlotItemTypes;
  final Map<int, MasterMission> masterMissions;
  final Map<int, MasterMapInfo> masterMapInfos;
  final Map<int, String> masterMapAreas;

  factory MasterProjection.fromGameState(GameState state) => MasterProjection(
    masterShips: state.masterShips,
    masterShipTypes: state.masterShipTypes,
    masterSlotItems: state.masterSlotItems,
    masterSlotItemTypes: state.masterSlotItemTypes,
    masterMissions: state.masterMissions,
    masterMapInfos: state.masterMapInfos,
    masterMapAreas: state.masterMapAreas,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'masterShips': <String, Object?>{
      // Exact 11-field closed set from v1.3 §5.3: includes equipTypeIds and
      // baseAntiSub required by ExpeditionEvaluator & FleetMetrics.
      for (final ship in masterShips.values)
        '${ship.id}': <String, Object?>{
          'id': ship.id,
          'name': ship.name,
          'shipTypeId': ship.shipTypeId,
          'classTypeId': ship.classTypeId,
          'speed': ship.speed,
          'maxFuel': ship.maxFuel,
          'maxAmmo': ship.maxAmmo,
          'slotCount': ship.slotCount,
          'slotCapacities': ship.slotCapacities,
          'equipTypeIds': ship.equipTypeIds.toList(),
          'baseAntiSub': ship.baseAntiSub,
        },
    },
    'masterShipTypes': <String, Object?>{
      for (final type in masterShipTypes.values)
        '${type.id}': <String, Object?>{
          'id': type.id,
          'name': type.name,
          'equipTypeIds': type.equipTypeIds.toList(),
        },
    },
    'masterSlotItems': <String, Object?>{
      for (final item in masterSlotItems.values)
        '${item.id}': <String, Object?>{
          'id': item.id,
          'name': item.name,
          'sortNo': item.sortNo,
          'firepower': item.firepower,
          'torpedo': item.torpedo,
          'bombing': item.bombing,
          'antiAir': item.antiAir,
          'antiSub': item.antiSub,
          'lineOfSight': item.lineOfSight,
          'accuracy': item.accuracy,
          'evasion': item.evasion,
          'armor': item.armor,
          'range': item.range,
          'type': item.type,
          'interception': item.interception,
          'antiBomber': item.antiBomber,
          'distance': item.distance,
        },
    },
    'masterSlotItemTypes': <String, String>{
      for (final entry in masterSlotItemTypes.entries)
        '${entry.key}': entry.value,
    },
    'masterMissions': <String, Object?>{
      for (final mission in masterMissions.values)
        '${mission.id}': <String, Object?>{
          'id': mission.id,
          'name': mission.name,
          'durationMs': mission.duration.inMilliseconds,
          'displayNumber': mission.displayNumber,
          'mapAreaId': mission.mapAreaId,
          'winItem1': mission.winItem1,
          'winItem2': mission.winItem2,
        },
    },
    'masterMapInfos': <String, Object?>{
      for (final mapInfo in masterMapInfos.values)
        '${mapInfo.id}': <String, Object?>{
          'id': mapInfo.id,
          'mapAreaId': mapInfo.mapAreaId,
          'mapNo': mapInfo.mapNo,
          'name': mapInfo.name,
          'operationText': mapInfo.operationText,
        },
    },
    'masterMapAreas': <String, String>{
      for (final entry in masterMapAreas.entries) '${entry.key}': entry.value,
    },
  };

  factory MasterProjection.fromJson(Map<String, Object?> json) {
    final rawShips = _requireMap(json, 'masterShips');
    final ships = <int, MasterShip>{};
    for (final entry in rawShips.entries) {
      final id = int.parse(entry.key);
      final map = _asMap(entry.value, 'masterShip');
      ships[id] = MasterShip(
        id: (map['id'] as num?)?.toInt() ?? id,
        name: _requireString(map, 'name'),
        shipTypeId: _requireInt(map, 'shipTypeId'),
        classTypeId: _optInt(map, 'classTypeId'),
        speed: _optInt(map, 'speed'),
        maxFuel: _optInt(map, 'maxFuel'),
        maxAmmo: _optInt(map, 'maxAmmo'),
        slotCount: _optInt(map, 'slotCount'),
        slotCapacities: _intList(map['slotCapacities']),
        equipTypeIds: _intList(map['equipTypeIds']).toSet(),
        baseAntiSub: _optInt(map, 'baseAntiSub'),
      );
    }

    final rawShipTypes = _requireMap(json, 'masterShipTypes');
    final shipTypes = <int, MasterShipType>{};
    for (final entry in rawShipTypes.entries) {
      final id = int.parse(entry.key);
      final map = _asMap(entry.value, 'masterShipType');
      shipTypes[id] = MasterShipType(
        id: (map['id'] as num?)?.toInt() ?? id,
        name: _requireString(map, 'name'),
        equipTypeIds: _intList(map['equipTypeIds']).toSet(),
      );
    }

    final rawSlotItems = _requireMap(json, 'masterSlotItems');
    final slotItems = <int, MasterSlotItem>{};
    for (final entry in rawSlotItems.entries) {
      final id = int.parse(entry.key);
      final map = _asMap(entry.value, 'masterSlotItem');
      slotItems[id] = MasterSlotItem(
        id: (map['id'] as num?)?.toInt() ?? id,
        name: _requireString(map, 'name'),
        sortNo: _optInt(map, 'sortNo'),
        firepower: _optInt(map, 'firepower'),
        torpedo: _optInt(map, 'torpedo'),
        bombing: _optInt(map, 'bombing'),
        antiAir: _optInt(map, 'antiAir'),
        antiSub: _optInt(map, 'antiSub'),
        lineOfSight: _optInt(map, 'lineOfSight'),
        accuracy: _optInt(map, 'accuracy'),
        evasion: _optInt(map, 'evasion'),
        armor: _optInt(map, 'armor'),
        range: _optInt(map, 'range'),
        type: _intList(map['type']),
        interception: _optInt(map, 'interception'),
        antiBomber: _optInt(map, 'antiBomber'),
        distance: _optInt(map, 'distance'),
      );
    }

    final rawSlotItemTypes = _requireMap(json, 'masterSlotItemTypes');
    final slotItemTypes = <int, String>{
      for (final entry in rawSlotItemTypes.entries)
        int.parse(entry.key): entry.value.toString(),
    };

    final rawMissions = _requireMap(json, 'masterMissions');
    final missions = <int, MasterMission>{};
    for (final entry in rawMissions.entries) {
      final id = int.parse(entry.key);
      final map = _asMap(entry.value, 'masterMission');
      missions[id] = MasterMission(
        id: (map['id'] as num?)?.toInt() ?? id,
        name: _requireString(map, 'name'),
        duration: Duration(milliseconds: _requireInt(map, 'durationMs')),
        displayNumber: (map['displayNumber'] as String?) ?? '',
        mapAreaId: _optInt(map, 'mapAreaId'),
        winItem1: _intList(map['winItem1']),
        winItem2: _intList(map['winItem2']),
      );
    }

    final rawMapInfos = _requireMap(json, 'masterMapInfos');
    final mapInfos = <int, MasterMapInfo>{};
    for (final entry in rawMapInfos.entries) {
      final id = int.parse(entry.key);
      final map = _asMap(entry.value, 'masterMapInfo');
      mapInfos[id] = MasterMapInfo(
        id: (map['id'] as num?)?.toInt() ?? id,
        mapAreaId: _optInt(map, 'mapAreaId'),
        mapNo: _optInt(map, 'mapNo'),
        name: _requireString(map, 'name'),
        operationText: (map['operationText'] as String?) ?? '',
      );
    }

    final rawMapAreas = _requireMap(json, 'masterMapAreas');
    final mapAreas = <int, String>{
      for (final entry in rawMapAreas.entries)
        int.parse(entry.key): entry.value.toString(),
    };

    return MasterProjection(
      masterShips: ships,
      masterShipTypes: shipTypes,
      masterSlotItems: slotItems,
      masterSlotItemTypes: slotItemTypes,
      masterMissions: missions,
      masterMapInfos: mapInfos,
      masterMapAreas: mapAreas,
    );
  }
}

class AccountProjection {
  const AccountProjection({
    required this.memberId,
    required this.admiralLevel,
    required this.hasPortData,
    required this.hasUseItemData,
    required this.hasFurnitureCoinData,
    required this.updatedAt,
    required this.resources,
    required this.furnitureCoins,
    required this.useItems,
    required this.combinedFleetType,
    required this.serverOrigin,
    required this.combatState,
    required this.pendingExpeditionSupplyShipIds,
    required this.fleets,
    required this.ships,
    required this.slotItems,
    required this.repairDocks,
    required this.constructionDocks,
    required this.landBases,
    required this.quests,
    required this.hasQuestData,
    required this.activeQuestCount,
    required this.questCapacity,
    required this.questCatalogEntries,
    required this.anchorageRepairStartedAt,
    required this.nosakiSparkleStartedAt,
    required this.moraleRecoveryAnchors,
    required this.maxShipCount,
    required this.maxEquipmentCount,
    required this.shipCount,
    required this.equipmentCapacityUsed,
    required this.senka,
    required this.rank,
    this.memberMapInfos = const <int, MemberMapInfo>{},
  });

  final int memberId;
  final int admiralLevel;
  final bool hasPortData;
  final bool hasUseItemData;
  final bool hasFurnitureCoinData;
  final DateTime? updatedAt;
  final Map<GameResourceType, int> resources;
  final int furnitureCoins;
  final Map<int, int> useItems;
  final CombinedFleetType combinedFleetType;
  final String serverOrigin;
  final CombatState combatState;
  final Map<int, Set<int>> pendingExpeditionSupplyShipIds;
  final List<Fleet> fleets;
  final Map<int, OwnedShip> ships;
  final Map<int, OwnedSlotItem> slotItems;
  final List<RepairDock> repairDocks;
  final List<ConstructionDock> constructionDocks;
  final List<LandBaseState> landBases;
  final Map<int, GameQuest> quests;
  final bool hasQuestData;
  final int activeQuestCount;
  final int questCapacity;
  final List<QuestCatalogEntry> questCatalogEntries;
  final DateTime? anchorageRepairStartedAt;
  final DateTime? nosakiSparkleStartedAt;
  final Map<int, MoraleNotificationTimerAnchor> moraleRecoveryAnchors;
  final int? maxShipCount;
  final int? maxEquipmentCount;
  final int shipCount;
  final int equipmentCapacityUsed;
  final double? senka;
  final int? rank;
  final Map<int, MemberMapInfo> memberMapInfos;

  factory AccountProjection.fromSources({
    required GameState state,
    required QuestCatalog? questCatalog,
    required DateTime? anchorageRepairStartedAt,
    required DateTime? nosakiSparkleStartedAt,
    required Map<int, MoraleNotificationTimerAnchor> moraleRecoveryAnchors,
    required double? senka,
    required int? rank,
  }) {
    final catalogEntries = <QuestCatalogEntry>[
      if (questCatalog != null)
        for (final quest in state.quests.values)
          ?questCatalog.byGameId(quest.id),
    ];

    return AccountProjection(
      memberId: state.memberId,
      admiralLevel: state.admiralLevel,
      hasPortData: state.hasPortData,
      hasUseItemData: state.hasUseItemData,
      hasFurnitureCoinData: state.hasFurnitureCoinData,
      updatedAt: state.updatedAt,
      resources: state.resources,
      furnitureCoins: state.furnitureCoins,
      useItems: state.useItems,
      combinedFleetType: state.combinedFleetType,
      serverOrigin: state.serverOrigin,
      combatState: state.combatState,
      pendingExpeditionSupplyShipIds: state.pendingExpeditionSupplyShipIds,
      fleets: state.fleets,
      ships: Map<int, OwnedShip>.of(state.ships),
      slotItems: Map<int, OwnedSlotItem>.of(state.slotItems),
      repairDocks: state.repairDocks,
      constructionDocks: state.constructionDocks,
      landBases: state.landBases,
      quests: state.quests,
      hasQuestData: state.hasQuestData,
      activeQuestCount: state.activeQuestCount,
      questCapacity: state.questCapacity,
      questCatalogEntries: catalogEntries,
      anchorageRepairStartedAt: anchorageRepairStartedAt,
      nosakiSparkleStartedAt: nosakiSparkleStartedAt,
      moraleRecoveryAnchors: moraleRecoveryAnchors,
      maxShipCount: state.maxShipCount,
      maxEquipmentCount: state.maxEquipmentCount,
      shipCount: state.ships.length,
      equipmentCapacityUsed: state.equipmentCapacityUsed,
      senka: senka,
      rank: rank,
      memberMapInfos: Map<int, MemberMapInfo>.of(state.memberMapInfos),
    );
  }

  GameState toGameState(MasterProjection master) {
    return GameState(
      memberId: memberId,
      admiralLevel: admiralLevel,
      maxShipCount: maxShipCount,
      maxEquipmentCount: maxEquipmentCount,
      resources: resources,
      useItems: useItems,
      hasUseItemData: hasUseItemData,
      furnitureCoins: furnitureCoins,
      hasFurnitureCoinData: hasFurnitureCoinData,
      masterShips: master.masterShips,
      masterShipTypes: master.masterShipTypes,
      masterSlotItems: master.masterSlotItems,
      masterSlotItemTypes: master.masterSlotItemTypes,
      masterMissions: master.masterMissions,
      masterMapInfos: master.masterMapInfos,
      masterMapAreas: master.masterMapAreas,
      memberMapInfos: memberMapInfos,
      ships: ships,
      slotItems: slotItems,
      fleets: fleets,
      pendingExpeditionSupplyShipIds: pendingExpeditionSupplyShipIds,
      repairDocks: repairDocks,
      constructionDocks: constructionDocks,
      landBases: landBases,
      quests: quests,
      hasQuestData: hasQuestData,
      activeQuestCount: activeQuestCount,
      questCapacity: questCapacity,
      combinedFleetType: combinedFleetType,
      serverOrigin: serverOrigin,
      hasMasterData: master.masterShips.isNotEmpty,
      hasPortData: hasPortData,
      hasEquipmentInventory: true,
      combatState: combatState,
      updatedAt: updatedAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'memberId': memberId,
    'admiralLevel': admiralLevel,
    'hasPortData': hasPortData,
    'hasUseItemData': hasUseItemData,
    'hasFurnitureCoinData': hasFurnitureCoinData,
    'updatedAtMs': updatedAt?.toUtc().millisecondsSinceEpoch,
    'resources': <String, int>{
      for (final entry in resources.entries) '${entry.key.apiId}': entry.value,
    },
    'furnitureCoins': furnitureCoins,
    'useItems': <String, int>{
      for (final entry in useItems.entries) '${entry.key}': entry.value,
    },
    'combinedFleetType': combinedFleetType.apiValue,
    'serverOrigin': serverOrigin,
    'combatState': <String, Object?>{
      'sortieFleetId': combatState.sortieFleetId,
      'mapArea': combatState.mapArea,
      'mapInfo': combatState.mapInfo,
      'currentNode': combatState.currentNode,
      'enemyFleetName': combatState.enemyFleetName,
      'airSuperiority': combatState.airSuperiority,
      'dropShipMasterId': combatState.dropShipMasterId,
      'isActive': combatState.isActive,
      'escapedShipIds': combatState.escapedShipIds.toList(),
      'pendingEscapeShipIds': combatState.pendingEscapeShipIds,
    },
    'pendingExpeditionSupplyShipIds': <String, List<int>>{
      for (final entry in pendingExpeditionSupplyShipIds.entries)
        '${entry.key}': entry.value.toList(),
    },
    'fleets': <Map<String, Object?>>[
      for (final fleet in fleets)
        <String, Object?>{
          'id': fleet.id,
          'name': fleet.name,
          'shipIds': fleet.shipIds,
          'slotCount': fleet.slotCount,
          'mission': <String, Object?>{
            'state': fleet.mission.state,
            'missionId': fleet.mission.missionId,
            'completionTimeMs': fleet.mission.completionTime
                ?.toUtc()
                .millisecondsSinceEpoch,
          },
        },
    ],
    'ships': <Map<String, Object?>>[
      for (final ship in ships.values)
        <String, Object?>{
          'id': ship.id,
          'masterId': ship.masterId,
          'level': ship.level,
          'currentHp': ship.currentHp,
          'maxHp': ship.maxHp,
          'condition': ship.condition,
          'currentFuel': ship.currentFuel,
          'currentAmmo': ship.currentAmmo,
          'experience': ship.experience,
          'nextExperience': ship.nextExperience,
          'firepower': ship.firepower,
          'firepowerMax': ship.firepowerMax,
          'torpedo': ship.torpedo,
          'torpedoMax': ship.torpedoMax,
          'antiAir': ship.antiAir,
          'antiAirMax': ship.antiAirMax,
          'antiSub': ship.antiSub,
          'lineOfSight': ship.lineOfSight,
          'armor': ship.armor,
          'armorMax': ship.armorMax,
          'evasion': ship.evasion,
          'luck': ship.luck,
          'luckMax': ship.luckMax,
          'modernization': ship.modernization,
          'sallyArea': ship.sallyArea,
          'specialEffectKinds': ship.specialEffectKinds,
          'maxSlotCounts': ship.maxSlotCounts,
          'speed': ship.speed,
          'range': ship.range,
          'slotIds': ship.slotIds,
          'onSlot': ship.onSlot,
          'extraSlotId': ship.extraSlotId,
          'repairDurationMilliseconds': ship.repairDurationMilliseconds,
          'repairFuelCost': ship.repairFuelCost,
          'repairSteelCost': ship.repairSteelCost,
          'locked': ship.locked,
        },
    ],
    'slotItems': <Map<String, Object?>>[
      for (final item in slotItems.values)
        <String, Object?>{
          'instanceId': item.instanceId,
          'masterSlotItemId': item.masterSlotItemId,
          'level': item.level,
          'proficiency': item.proficiency,
          'locked': item.locked,
        },
    ],
    'repairDocks': <Map<String, Object?>>[
      for (final dock in repairDocks)
        <String, Object?>{
          'id': dock.id,
          'state': dock.state,
          'shipId': dock.shipId,
          'completionTimeMs': dock.completionTime
              ?.toUtc()
              .millisecondsSinceEpoch,
          'fuelCost': dock.fuelCost,
          'steelCost': dock.steelCost,
        },
    ],
    'constructionDocks': <Map<String, Object?>>[
      for (final dock in constructionDocks)
        <String, Object?>{
          'id': dock.id,
          'state': dock.state,
          'createdShipMasterId': dock.createdShipMasterId,
          'completionTimeMs': dock.completionTime
              ?.toUtc()
              .millisecondsSinceEpoch,
          'startedAtMs': dock.startedAt?.toUtc().millisecondsSinceEpoch,
          'fuel': dock.fuel,
          'ammunition': dock.ammunition,
          'steel': dock.steel,
          'bauxite': dock.bauxite,
          'developmentMaterial': dock.developmentMaterial,
        },
    ],
    'landBases': <Map<String, Object?>>[
      for (final base in landBases)
        <String, Object?>{
          'areaId': base.areaId,
          'baseId': base.baseId,
          'name': base.name,
          'actionKind': base.actionKind,
          'distanceBase': base.distanceBase,
          'distanceBonus': base.distanceBonus,
          'maxHp': base.maxHp,
          'currentHp': base.currentHp,
          'lastRaidDamage': base.lastRaidDamage,
          'squadrons': <Map<String, Object?>>[
            for (final sq in base.squadrons)
              <String, Object?>{
                'squadronId': sq.squadronId,
                'state': sq.state,
                'slotItemId': sq.slotItemId,
                'currentCount': sq.currentCount,
                'maxCount': sq.maxCount,
                'condition': sq.condition,
              },
          ],
        },
    ],
    'quests': <Map<String, Object?>>[
      for (final q in quests.values)
        <String, Object?>{
          'id': q.id,
          'title': q.title,
          'detail': q.detail,
          'category': q.category,
          'type': q.type,
          'state': q.state,
          'progressFlag': q.progressFlag,
          'materials': q.materials,
          'progressCurrent': q.progressCurrent,
          'progressRequired': q.progressRequired,
          'localCompletionVerified': q.localCompletionVerified,
          'updatedAtMs': q.updatedAt?.toUtc().millisecondsSinceEpoch,
        },
    ],
    'hasQuestData': hasQuestData,
    'activeQuestCount': activeQuestCount,
    'questCapacity': questCapacity,
    'questCatalogEntries': <Map<String, Object?>>[
      for (final e in questCatalogEntries)
        <String, Object?>{
          'gameId': e.gameId,
          'code': e.code,
          'name': e.name,
          'description': e.description,
          'translatedName': e.translatedName,
          'translatedDescription': e.translatedDescription,
          'materials': e.materials,
          'rewards': e.rewards,
          'memo': e.memo,
          'prerequisites': e.prerequisites,
        },
    ],
    'anchorageRepairStartedAtMs': anchorageRepairStartedAt
        ?.toUtc()
        .millisecondsSinceEpoch,
    'nosakiSparkleStartedAtMs': nosakiSparkleStartedAt
        ?.toUtc()
        .millisecondsSinceEpoch,
    'moraleRecoveryAnchors': <String, Object?>{
      for (final entry in moraleRecoveryAnchors.entries)
        '${entry.key}': entry.value.toJson(),
    },
    'maxShipCount': maxShipCount,
    'maxEquipmentCount': maxEquipmentCount,
    'shipCount': shipCount,
    'equipmentCapacityUsed': equipmentCapacityUsed,
    'senka': senka,
    'rank': rank,
    'memberMapInfos': <Map<String, Object?>>[
      for (final info in memberMapInfos.values)
        <String, Object?>{
          'id': info.id,
          'mapAreaId': info.mapAreaId,
          'mapNo': info.mapNo,
          'name': info.name,
          'operationText': info.operationText,
          'cleared': info.cleared,
          'defeatCount': info.defeatCount,
          'requiredDefeatCount': info.requiredDefeatCount,
          'currentHp': info.currentHp,
          'maxHp': info.maxHp,
          'gaugeType': info.gaugeType,
          'gaugeNum': info.gaugeNum,
          'gaugeMaxNum': info.gaugeMaxNum,
          'selectedRank': info.selectedRank,
          'isEvent': info.isEvent,
        },
    ],
  };

  factory AccountProjection.fromJson(Map<String, Object?> json) {
    final resources = <GameResourceType, int>{};
    for (final entry in _requireMap(json, 'resources').entries) {
      final type = GameResourceType.fromApiId(int.parse(entry.key));
      if (type != null && entry.value is num) {
        resources[type] = (entry.value as num).toInt();
      }
    }

    final useItems = <int, int>{
      for (final entry in _requireMap(json, 'useItems').entries)
        if (entry.value is num)
          int.parse(entry.key): (entry.value as num).toInt(),
    };

    final rawCombat = _requireMap(json, 'combatState');
    final combatState = CombatState(
      sortieFleetId: _optInt(rawCombat, 'sortieFleetId'),
      mapArea: _optInt(rawCombat, 'mapArea'),
      mapInfo: _optInt(rawCombat, 'mapInfo'),
      currentNode: _optInt(rawCombat, 'currentNode'),
      enemyFleetName: rawCombat['enemyFleetName'] as String?,
      airSuperiority: rawCombat['airSuperiority'] as String?,
      dropShipMasterId: (rawCombat['dropShipMasterId'] as num?)?.toInt(),
      isActive: rawCombat['isActive'] == true,
      escapedShipIds: _intList(rawCombat['escapedShipIds']).toSet(),
      pendingEscapeShipIds: _intList(rawCombat['pendingEscapeShipIds']),
    );

    final pendingSupply = <int, Set<int>>{
      for (final entry in _requireMap(
        json,
        'pendingExpeditionSupplyShipIds',
      ).entries)
        int.parse(entry.key): _intList(entry.value).toSet(),
    };

    final fleets = <Fleet>[];
    for (final rawFleet in _requireList(json, 'fleets')) {
      final map = _asMap(rawFleet, 'fleet');
      final missionMap = _requireMap(map, 'mission');
      fleets.add(
        Fleet(
          id: _requireInt(map, 'id'),
          name: _requireString(map, 'name'),
          shipIds: _intList(map['shipIds']),
          slotCount: _optInt(map, 'slotCount', fallback: 6),
          mission: FleetMission(
            state: _optInt(missionMap, 'state'),
            missionId: _optInt(missionMap, 'missionId'),
            completionTime: _optUtcTime(missionMap['completionTimeMs']),
          ),
        ),
      );
    }

    final ships = <int, OwnedShip>{};
    for (final rawShip in _requireList(json, 'ships')) {
      final map = _asMap(rawShip, 'ship');
      final ship = OwnedShip(
        id: _requireInt(map, 'id'),
        masterId: _requireInt(map, 'masterId'),
        level: _requireInt(map, 'level'),
        currentHp: _optInt(map, 'currentHp'),
        maxHp: _optInt(map, 'maxHp'),
        condition: _optInt(map, 'condition', fallback: 49),
        currentFuel: _optInt(map, 'currentFuel'),
        currentAmmo: _optInt(map, 'currentAmmo'),
        experience: _optInt(map, 'experience'),
        nextExperience: _optInt(map, 'nextExperience'),
        firepower: _optInt(map, 'firepower'),
        firepowerMax: _optInt(map, 'firepowerMax'),
        torpedo: _optInt(map, 'torpedo'),
        torpedoMax: _optInt(map, 'torpedoMax'),
        antiAir: _optInt(map, 'antiAir'),
        antiAirMax: _optInt(map, 'antiAirMax'),
        antiSub: _optInt(map, 'antiSub'),
        lineOfSight: _optInt(map, 'lineOfSight'),
        armor: _optInt(map, 'armor'),
        armorMax: _optInt(map, 'armorMax'),
        evasion: _optInt(map, 'evasion'),
        luck: _optInt(map, 'luck'),
        luckMax: _optInt(map, 'luckMax'),
        modernization: _intList(map['modernization']),
        sallyArea: _optInt(map, 'sallyArea'),
        specialEffectKinds: _intList(map['specialEffectKinds']),
        maxSlotCounts: _intList(map['maxSlotCounts']),
        speed: _optInt(map, 'speed'),
        range: _optInt(map, 'range'),
        slotIds: _intList(map['slotIds']),
        onSlot: _intList(map['onSlot']),
        extraSlotId: _optInt(map, 'extraSlotId', fallback: -1),
        repairDurationMilliseconds: _optInt(map, 'repairDurationMilliseconds'),
        repairFuelCost: _optInt(map, 'repairFuelCost'),
        repairSteelCost: _optInt(map, 'repairSteelCost'),
        locked: map['locked'] == true,
      );
      ships[ship.id] = ship;
    }

    final slotItems = <int, OwnedSlotItem>{};
    for (final rawItem in _requireList(json, 'slotItems')) {
      final map = _asMap(rawItem, 'slotItem');
      final item = OwnedSlotItem(
        instanceId: _requireInt(map, 'instanceId'),
        masterSlotItemId: _requireInt(map, 'masterSlotItemId'),
        level: _optInt(map, 'level'),
        proficiency: _optInt(map, 'proficiency'),
        locked: map['locked'] == true,
      );
      slotItems[item.instanceId] = item;
    }

    final repairDocks = <RepairDock>[];
    for (final rawDock in _requireList(json, 'repairDocks')) {
      final map = _asMap(rawDock, 'repairDock');
      repairDocks.add(
        RepairDock(
          id: _requireInt(map, 'id'),
          state: _optInt(map, 'state'),
          shipId: _optInt(map, 'shipId'),
          completionTime: _optUtcTime(map['completionTimeMs']),
          fuelCost: _optInt(map, 'fuelCost'),
          steelCost: _optInt(map, 'steelCost'),
        ),
      );
    }

    final constructionDocks = <ConstructionDock>[];
    for (final rawDock in _requireList(json, 'constructionDocks')) {
      final map = _asMap(rawDock, 'constructionDock');
      constructionDocks.add(
        ConstructionDock(
          id: _requireInt(map, 'id'),
          state: _optInt(map, 'state'),
          createdShipMasterId: _optInt(map, 'createdShipMasterId'),
          completionTime: _optUtcTime(map['completionTimeMs']),
          startedAt: _optUtcTime(map['startedAtMs']),
          fuel: _optInt(map, 'fuel'),
          ammunition: _optInt(map, 'ammunition'),
          steel: _optInt(map, 'steel'),
          bauxite: _optInt(map, 'bauxite'),
          developmentMaterial: _optInt(map, 'developmentMaterial'),
        ),
      );
    }

    final landBases = <LandBaseState>[];
    for (final rawBase in _requireList(json, 'landBases')) {
      final map = _asMap(rawBase, 'landBase');
      final squadrons = <LandBaseSquadronState>[];
      for (final rawSq in _requireList(map, 'squadrons')) {
        final sq = _asMap(rawSq, 'squadron');
        squadrons.add(
          LandBaseSquadronState(
            squadronId: _requireInt(sq, 'squadronId'),
            state: _optInt(sq, 'state'),
            slotItemId: _optInt(sq, 'slotItemId'),
            currentCount: _optInt(sq, 'currentCount'),
            maxCount: _optInt(sq, 'maxCount'),
            condition: _optInt(sq, 'condition', fallback: 1),
          ),
        );
      }
      landBases.add(
        LandBaseState(
          areaId: _requireInt(map, 'areaId'),
          baseId: _requireInt(map, 'baseId'),
          name: _requireString(map, 'name'),
          actionKind: _optInt(map, 'actionKind'),
          distanceBase: _optInt(map, 'distanceBase'),
          distanceBonus: _optInt(map, 'distanceBonus'),
          maxHp: (map['maxHp'] as num?)?.toInt(),
          currentHp: (map['currentHp'] as num?)?.toInt(),
          lastRaidDamage: _optInt(map, 'lastRaidDamage'),
          squadrons: squadrons,
        ),
      );
    }

    final quests = <int, GameQuest>{};
    for (final rawQuest in _requireList(json, 'quests')) {
      final map = _asMap(rawQuest, 'quest');
      final quest = GameQuest(
        id: _requireInt(map, 'id'),
        title: _requireString(map, 'title'),
        detail: (map['detail'] as String?) ?? '',
        category: _optInt(map, 'category'),
        type: _optInt(map, 'type'),
        state: _optInt(map, 'state'),
        progressFlag: _optInt(map, 'progressFlag'),
        materials: _intList(map['materials']),
        progressCurrent: (map['progressCurrent'] as num?)?.toInt(),
        progressRequired: (map['progressRequired'] as num?)?.toInt(),
        localCompletionVerified: map['localCompletionVerified'] as bool?,
        updatedAt: _optUtcTime(map['updatedAtMs']),
      );
      quests[quest.id] = quest;
    }

    final catalogEntries = <QuestCatalogEntry>[];
    for (final rawEntry in _requireList(json, 'questCatalogEntries')) {
      final map = _asMap(rawEntry, 'questCatalogEntry');
      catalogEntries.add(
        QuestCatalogEntry(
          gameId: _requireInt(map, 'gameId'),
          code: _requireString(map, 'code'),
          name: _requireString(map, 'name'),
          description: (map['description'] as String?) ?? '',
          translatedName: map['translatedName'] as String?,
          translatedDescription: map['translatedDescription'] as String?,
          materials: _intList(map['materials']),
          rewards: (map['rewards'] as String?) ?? '',
          memo: (map['memo'] as String?) ?? '',
          prerequisites: ((map['prerequisites'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
        ),
      );
    }

    final anchors = <int, MoraleNotificationTimerAnchor>{};
    for (final entry in _requireMap(json, 'moraleRecoveryAnchors').entries) {
      final parsed = MoraleNotificationTimerAnchor.fromJson(entry.value);
      if (parsed != null) {
        anchors[int.parse(entry.key)] = parsed;
      }
    }

    final memberMapInfos = <int, MemberMapInfo>{};
    for (final rawInfo
        in ((json['memberMapInfos'] as List?) ?? const <Object?>[])) {
      final map = _asMap(rawInfo, 'memberMapInfo');
      final info = MemberMapInfo(
        id: _requireInt(map, 'id'),
        mapAreaId: _optInt(map, 'mapAreaId'),
        mapNo: _optInt(map, 'mapNo'),
        name: (map['name'] as String?) ?? '',
        operationText: (map['operationText'] as String?) ?? '',
        cleared: map['cleared'] == true,
        defeatCount: (map['defeatCount'] as num?)?.toInt(),
        requiredDefeatCount: (map['requiredDefeatCount'] as num?)?.toInt(),
        currentHp: (map['currentHp'] as num?)?.toInt(),
        maxHp: (map['maxHp'] as num?)?.toInt(),
        gaugeType: (map['gaugeType'] as num?)?.toInt(),
        gaugeNum: (map['gaugeNum'] as num?)?.toInt(),
        gaugeMaxNum: (map['gaugeMaxNum'] as num?)?.toInt(),
        selectedRank: (map['selectedRank'] as num?)?.toInt(),
        isEvent: map['isEvent'] == true,
      );
      memberMapInfos[info.id] = info;
    }

    return AccountProjection(
      memberId: _requireInt(json, 'memberId'),
      admiralLevel: _optInt(json, 'admiralLevel'),
      hasPortData: json['hasPortData'] == true,
      hasUseItemData: json['hasUseItemData'] == true,
      hasFurnitureCoinData: json['hasFurnitureCoinData'] == true,
      updatedAt: _optUtcTime(json['updatedAtMs']),
      resources: resources,
      furnitureCoins: _optInt(json, 'furnitureCoins'),
      useItems: useItems,
      combinedFleetType: CombinedFleetType.fromApiValue(
        _optInt(json, 'combinedFleetType'),
      ),
      serverOrigin: (json['serverOrigin'] as String?) ?? '',
      combatState: combatState,
      pendingExpeditionSupplyShipIds: pendingSupply,
      fleets: fleets,
      ships: ships,
      slotItems: slotItems,
      repairDocks: repairDocks,
      constructionDocks: constructionDocks,
      landBases: landBases,
      quests: quests,
      hasQuestData: json['hasQuestData'] == true,
      activeQuestCount: _optInt(json, 'activeQuestCount'),
      questCapacity: _optInt(json, 'questCapacity', fallback: 5),
      questCatalogEntries: catalogEntries,
      anchorageRepairStartedAt: _optUtcTime(json['anchorageRepairStartedAtMs']),
      nosakiSparkleStartedAt: _optUtcTime(json['nosakiSparkleStartedAtMs']),
      moraleRecoveryAnchors: anchors,
      maxShipCount: (json['maxShipCount'] as num?)?.toInt(),
      maxEquipmentCount: (json['maxEquipmentCount'] as num?)?.toInt(),
      shipCount: _optInt(json, 'shipCount'),
      equipmentCapacityUsed: _optInt(json, 'equipmentCapacityUsed'),
      senka: (json['senka'] as num?)?.toDouble(),
      rank: (json['rank'] as num?)?.toInt(),
      memberMapInfos: memberMapInfos,
    );
  }
}

class ProjectedResourceAmounts {
  const ProjectedResourceAmounts({
    this.fuel = 0,
    this.ammo = 0,
    this.steel = 0,
    this.bauxite = 0,
    this.buckets = 0,
  });

  final int fuel;
  final int ammo;
  final int steel;
  final int bauxite;
  final int buckets;

  bool get isEmpty =>
      fuel == 0 && ammo == 0 && steel == 0 && bauxite == 0 && buckets == 0;

  Map<String, Object?> toJson() => <String, Object?>{
    'fuel': fuel,
    'ammo': ammo,
    'steel': steel,
    'bauxite': bauxite,
    'buckets': buckets,
  };

  factory ProjectedResourceAmounts.fromJson(Object? raw) {
    if (raw is! Map) return const ProjectedResourceAmounts();
    final map = _stringKeyedMap(raw);
    return ProjectedResourceAmounts(
      fuel: _optInt(map, 'fuel'),
      ammo: _optInt(map, 'ammo'),
      steel: _optInt(map, 'steel'),
      bauxite: _optInt(map, 'bauxite'),
      buckets: _optInt(map, 'buckets'),
    );
  }
}

class ProjectedSortieShip {
  const ProjectedSortieShip({
    required this.ownedShipId,
    required this.masterShipId,
    required this.name,
    required this.fleetId,
    required this.position,
    required this.experience,
    this.mvpCount,
    this.retreated = false,
    this.unverified = false,
    this.level,
    this.nextExperience,
    this.totalSharePercent = 0,
    this.spending = const ProjectedResourceAmounts(),
  });

  final int ownedShipId;
  final int masterShipId;
  final String name;
  final int fleetId;
  final int position;
  final int experience;
  final int? mvpCount;
  final bool retreated;
  final bool unverified;
  final int? level;
  final int? nextExperience;
  final double totalSharePercent;
  final ProjectedResourceAmounts spending;

  Map<String, Object?> toJson() => <String, Object?>{
    'ownedShipId': ownedShipId,
    'masterShipId': masterShipId,
    'name': name,
    'fleetId': fleetId,
    'position': position,
    'experience': experience,
    if (mvpCount != null) 'mvpCount': mvpCount,
    'retreated': retreated,
    'unverified': unverified,
    if (level != null) 'level': level,
    if (nextExperience != null) 'nextExperience': nextExperience,
    'totalSharePercent': totalSharePercent,
    'spending': spending.toJson(),
  };

  factory ProjectedSortieShip.fromJson(Object? raw) {
    final map = _asMap(raw, 'projectedSortieShip');
    return ProjectedSortieShip(
      ownedShipId: _requireInt(map, 'ownedShipId'),
      masterShipId: _optInt(map, 'masterShipId'),
      name: _requireString(map, 'name'),
      fleetId: _optInt(map, 'fleetId', fallback: 1),
      position: _optInt(map, 'position'),
      experience: _optInt(map, 'experience'),
      mvpCount: (map['mvpCount'] as num?)?.toInt(),
      retreated: map['retreated'] == true,
      unverified: map['unverified'] == true,
      level: (map['level'] as num?)?.toInt(),
      nextExperience: (map['nextExperience'] as num?)?.toInt(),
      totalSharePercent: (map['totalSharePercent'] as num?)?.toDouble() ?? 0,
      spending: ProjectedResourceAmounts.fromJson(map['spending']),
    );
  }
}

class ProjectedSortieSnapshot {
  const ProjectedSortieSnapshot({
    required this.mapAreaId,
    required this.mapInfoNo,
    required this.deckId,
    required this.battles,
    required this.incomplete,
    required this.isPractice,
    required this.ships,
  });

  final int mapAreaId;
  final int mapInfoNo;
  final int deckId;
  final int battles;
  final bool incomplete;
  final bool isPractice;
  final List<ProjectedSortieShip> ships;

  Map<String, Object?> toJson() => <String, Object?>{
    'mapAreaId': mapAreaId,
    'mapInfoNo': mapInfoNo,
    'deckId': deckId,
    'battles': battles,
    'incomplete': incomplete,
    'isPractice': isPractice,
    'ships': <Map<String, Object?>>[for (final ship in ships) ship.toJson()],
  };

  factory ProjectedSortieSnapshot.fromJson(Object? raw) {
    final map = _asMap(raw, 'projectedSortieSnapshot');
    return ProjectedSortieSnapshot(
      mapAreaId: _optInt(map, 'mapAreaId'),
      mapInfoNo: _optInt(map, 'mapInfoNo'),
      deckId: _optInt(map, 'deckId'),
      battles: _optInt(map, 'battles'),
      incomplete: map['incomplete'] == true,
      isPractice: map['isPractice'] == true,
      ships: <ProjectedSortieShip>[
        for (final entry in _requireList(map, 'ships'))
          ProjectedSortieShip.fromJson(entry),
      ],
    );
  }
}

class SortieExperienceProjection {
  const SortieExperienceProjection({
    this.isActive = false,
    this.trackingEnabled = false,
    this.isReady = false,
    this.totalSorties = 0,
    this.totalExperience = 0,
    this.currentSortie,
    this.totals = const <ProjectedSortieShip>[],
    this.totalResourceSpending = const ProjectedResourceAmounts(),
    this.unallocatedResourceSpending = const ProjectedResourceAmounts(),
    this.hasResourceSpendingData = false,
    this.resourceSpendingIncomplete = false,
  });

  static const SortieExperienceProjection empty = SortieExperienceProjection();

  final bool isActive;
  final bool trackingEnabled;
  final bool isReady;
  final int totalSorties;
  final int totalExperience;
  final ProjectedSortieSnapshot? currentSortie;
  final List<ProjectedSortieShip> totals;
  final ProjectedResourceAmounts totalResourceSpending;
  final ProjectedResourceAmounts unallocatedResourceSpending;
  final bool hasResourceSpendingData;
  final bool resourceSpendingIncomplete;

  factory SortieExperienceProjection.fromController(
    SortieExperienceController? controller,
  ) {
    if (controller == null) return empty;
    final current = controller.sortie;
    ProjectedSortieSnapshot? projectedCurrent;
    if (current != null) {
      projectedCurrent = ProjectedSortieSnapshot(
        mapAreaId: current.mapAreaId,
        mapInfoNo: current.mapInfoNo,
        deckId: current.deckId,
        battles: current.battles,
        incomplete: current.incomplete,
        isPractice: current.isPractice,
        ships: <ProjectedSortieShip>[
          for (final ship in current.ships)
            () {
              final progress = controller.progressFor(ship.ownedShipId);
              return ProjectedSortieShip(
                ownedShipId: ship.ownedShipId,
                masterShipId: ship.masterShipId,
                name: ship.name,
                fleetId: ship.fleetId,
                position: ship.position,
                experience: ship.experience,
                mvpCount: ship.mvpCount,
                retreated: ship.retreated,
                unverified: current.unverifiedShipIds.contains(
                  ship.ownedShipId,
                ),
                level: progress.level,
                nextExperience: progress.nextExperience,
              );
            }(),
        ],
      );
    }

    final totals = <ProjectedSortieShip>[
      for (final ship in controller.totals)
        () {
          final progress = controller.progressFor(ship.ownedShipId);
          final spending = controller
              .resourceSpendingFor(ship.ownedShipId)
              ?.total;
          return ProjectedSortieShip(
            ownedShipId: ship.ownedShipId,
            masterShipId: ship.masterShipId,
            name: ship.name,
            fleetId: ship.fleetId,
            position: ship.position,
            experience: ship.experience,
            mvpCount: ship.mvpCount,
            retreated: ship.retreated,
            level: progress.level,
            nextExperience: progress.nextExperience,
            totalSharePercent: controller.totalExperiencePercentage(
              ship.ownedShipId,
            ),
            spending: spending == null
                ? const ProjectedResourceAmounts()
                : ProjectedResourceAmounts(
                    fuel: spending.fuel,
                    ammo: spending.ammo,
                    steel: spending.steel,
                    bauxite: spending.bauxite,
                    buckets: spending.buckets,
                  ),
          );
        }(),
    ];

    final totalRes = controller.totalResourceSpending;
    final unalloc = controller.unallocatedResourceSpending;
    return SortieExperienceProjection(
      isActive: controller.isActive,
      trackingEnabled: controller.trackingEnabled,
      isReady: controller.isReady && !controller.storageUnavailable,
      totalSorties: controller.totalSorties,
      totalExperience: controller.totalExperience,
      currentSortie: projectedCurrent,
      totals: totals,
      totalResourceSpending: ProjectedResourceAmounts(
        fuel: totalRes.fuel,
        ammo: totalRes.ammo,
        steel: totalRes.steel,
        bauxite: totalRes.bauxite,
        buckets: totalRes.buckets,
      ),
      unallocatedResourceSpending: ProjectedResourceAmounts(
        fuel: unalloc.fuel,
        ammo: unalloc.ammo,
        steel: unalloc.steel,
        bauxite: unalloc.bauxite,
        buckets: unalloc.buckets,
      ),
      hasResourceSpendingData: controller.hasResourceSpendingData,
      resourceSpendingIncomplete: controller.resourceSpendingIncomplete,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'isActive': isActive,
    'trackingEnabled': trackingEnabled,
    'isReady': isReady,
    'totalSorties': totalSorties,
    'totalExperience': totalExperience,
    if (currentSortie != null) 'currentSortie': currentSortie!.toJson(),
    'totals': <Map<String, Object?>>[for (final ship in totals) ship.toJson()],
    'totalResourceSpending': totalResourceSpending.toJson(),
    'unallocatedResourceSpending': unallocatedResourceSpending.toJson(),
    'hasResourceSpendingData': hasResourceSpendingData,
    'resourceSpendingIncomplete': resourceSpendingIncomplete,
  };

  factory SortieExperienceProjection.fromJson(Map<String, Object?> json) {
    final rawCurrent = json['currentSortie'];
    return SortieExperienceProjection(
      isActive: json['isActive'] == true,
      trackingEnabled: json['trackingEnabled'] == true,
      isReady: json['isReady'] == true,
      totalSorties: _optInt(json, 'totalSorties'),
      totalExperience: _optInt(json, 'totalExperience'),
      currentSortie: rawCurrent == null
          ? null
          : ProjectedSortieSnapshot.fromJson(rawCurrent),
      totals: <ProjectedSortieShip>[
        for (final entry in _requireList(json, 'totals'))
          ProjectedSortieShip.fromJson(entry),
      ],
      totalResourceSpending: ProjectedResourceAmounts.fromJson(
        json['totalResourceSpending'],
      ),
      unallocatedResourceSpending: ProjectedResourceAmounts.fromJson(
        json['unallocatedResourceSpending'],
      ),
      hasResourceSpendingData: json['hasResourceSpendingData'] == true,
      resourceSpendingIncomplete: json['resourceSpendingIncomplete'] == true,
    );
  }
}

class BattleShipProjection {
  const BattleShipProjection({
    required this.id,
    required this.position,
    required this.displayLabel,
    required this.hp,
    required this.maxHp,
    required this.isEscaped,
    this.hpUnknown = false,
  });

  final int id;
  final int position;
  final String displayLabel;
  final int hp;
  final int maxHp;
  final bool isEscaped;
  final bool hpUnknown;

  bool get isSunk => !hpUnknown && hp <= 0;
  bool get isHeavilyDamaged =>
      !hpUnknown && !isSunk && maxHp > 0 && hp * 4 <= maxHp;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'position': position,
    'displayLabel': displayLabel,
    'hp': hp,
    'maxHp': maxHp,
    'isEscaped': isEscaped,
    'hpUnknown': hpUnknown,
  };

  factory BattleShipProjection.fromJson(Object? value) {
    final map = _asMap(value, 'battleShip');
    return BattleShipProjection(
      id: _optInt(map, 'id'),
      position: _requireInt(map, 'position'),
      displayLabel: _requireString(map, 'displayLabel'),
      hp: _optInt(map, 'hp'),
      maxHp: _optInt(map, 'maxHp'),
      isEscaped: map['isEscaped'] == true,
      hpUnknown: map['hpUnknown'] == true,
    );
  }
}

class BattleDamageControlEntry {
  const BattleDamageControlEntry({
    required this.position,
    required this.shipLabel,
    required this.kindLabel,
  });

  final int position;
  final String shipLabel;
  final String kindLabel;

  Map<String, Object?> toJson() => <String, Object?>{
    'position': position,
    'shipLabel': shipLabel,
    'kindLabel': kindLabel,
  };

  factory BattleDamageControlEntry.fromJson(Object? value) {
    final map = _asMap(value, 'damageControl');
    return BattleDamageControlEntry(
      position: _requireInt(map, 'position'),
      shipLabel: _requireString(map, 'shipLabel'),
      kindLabel: _requireString(map, 'kindLabel'),
    );
  }
}

/// Complete v1 battle projection strictly matching v1.3 §5.5 display spec table.
class BattleProjection {
  const BattleProjection({
    this.hasBattle = false,
    this.forecastNodeLabel = '',
    this.nodeDisplayString = '',
    this.rankDisplayString = '',
    this.displayStage = BattleDisplayStage.navigation,
    this.isPractice = false,
    this.isPredictionConfirmed = true,
    this.nodeTypeLabels = const <String>[],
    this.enemyFleetName = '',
    this.friendMain = const <BattleShipProjection>[],
    this.friendEscort = const <BattleShipProjection>[],
    this.enemyMain = const <BattleShipProjection>[],
    this.enemyEscort = const <BattleShipProjection>[],
    this.mvpPositions = const <int>[],
    this.friendFormationLabel = '',
    this.enemyFormationLabel = '',
    this.engagementLabel = '',
    this.airPowerKnown = false,
    this.airPowerValue = 0,
    this.airSuperiorityLabel = '',
    this.lineOfSightKnown = false,
    this.lineOfSightValue = 0,
    this.phaseDisplayStrings = const <String>[],
    this.damageControlConsumed = const <BattleDamageControlEntry>[],
  });

  static const BattleProjection empty = BattleProjection();

  final bool hasBattle;
  final String forecastNodeLabel;
  final String nodeDisplayString;
  final String rankDisplayString;
  final BattleDisplayStage displayStage;
  final bool isPractice;
  final bool isPredictionConfirmed;
  final List<String> nodeTypeLabels;
  final String enemyFleetName;
  final List<BattleShipProjection> friendMain;
  final List<BattleShipProjection> friendEscort;
  final List<BattleShipProjection> enemyMain;
  final List<BattleShipProjection> enemyEscort;
  final List<int> mvpPositions;
  final String friendFormationLabel;
  final String enemyFormationLabel;
  final String engagementLabel;
  final bool airPowerKnown;
  final int airPowerValue;
  final String airSuperiorityLabel;
  final bool lineOfSightKnown;
  final double lineOfSightValue;
  final List<String> phaseDisplayStrings;
  final List<BattleDamageControlEntry> damageControlConsumed;

  factory BattleProjection.fromLiveBattle({
    required LiveBattle? battle,
    required GameState gameState,
    required bool isPredictionConfirmed,
    required Locale locale,
  }) {
    if (battle == null ||
        (battle.friendShips.isEmpty &&
            battle.displayStage == BattleDisplayStage.navigation &&
            battle.context.mapAreaId <= 0 &&
            !battle.context.practice)) {
      return empty;
    }

    final strings = BattleDetailStrings.forLocale(locale);
    final l10n = lookupAppLocalizations(locale);
    final localizedNode = strings.localize(battle.context.forecastNodeLabel);
    final mapLabel = strings.localize(battle.context.mapLabel);
    final nodeDisplay = battle.context.practice
        ? mapLabel
        : '$mapLabel $localizedNode'.trim();

    int? fleetAirPower;
    double? fleetLos;
    if (battle.context.deckId > 0) {
      final fleet = gameState.fleets
          .where((f) => f.id == battle.context.deckId)
          .firstOrNull;
      if (fleet != null) {
        final metrics = FleetMetrics.fromState(gameState, fleet);
        fleetAirPower = metrics.airPower;
        if (metrics.formula33.isNotEmpty) {
          fleetLos = metrics.formula33.first.total;
        }
      }
    }

    List<BattleShipProjection> convertShips(List<BattleShipSnapshot> list) => [
      for (final ship in list)
        BattleShipProjection(
          id: ship.ownedShipId ?? ship.masterId,
          position: ship.position,
          displayLabel: ship.name,
          hp: ship.currentHp,
          maxHp: ship.maxHp,
          isEscaped: ship.isEscaped,
          hpUnknown: ship.hpUnknown,
        ),
    ];

    final damageControls = <BattleDamageControlEntry>[];
    for (final ship in battle.friendShips) {
      for (final itemId in ship.damageControlUsedThisBattle) {
        final kind = itemId == 43
            ? l10n.advanceWarningGoddess
            : itemId == 42
            ? l10n.advanceWarningPersonnel
            : strings.damageControl;
        damageControls.add(
          BattleDamageControlEntry(
            position: ship.position,
            shipLabel: ship.name,
            kindLabel: kind,
          ),
        );
      }
    }

    final phases = <String>[
      if (battle.phaseLabel.trim().isNotEmpty)
        strings.localize(battle.phaseLabel.trim()),
    ];

    return BattleProjection(
      hasBattle: true,
      forecastNodeLabel: battle.context.forecastNodeLabel,
      nodeDisplayString: nodeDisplay,
      rankDisplayString: battle.rank.label,
      displayStage: battle.displayStage,
      isPractice: battle.context.practice,
      isPredictionConfirmed: isPredictionConfirmed,
      nodeTypeLabels: [
        for (final label in battle.context.nodeTypeLabels)
          strings.localize(label),
      ],
      enemyFleetName: battleEnemyFleetDisplayName(battle.enemyFleetName),
      friendMain: convertShips(battle.friendMain),
      friendEscort: convertShips(battle.friendEscort),
      enemyMain: convertShips(battle.enemyMain),
      enemyEscort: convertShips(battle.enemyEscort),
      mvpPositions: List<int>.unmodifiable(battle.mvpPositions),
      friendFormationLabel: battle.friendFormation > 0
          ? strings.localize(
              battle_pills.formationLabel(battle.friendFormation),
            )
          : '',
      enemyFormationLabel: battle.enemyFormation > 0
          ? strings.localize(battle_pills.formationLabel(battle.enemyFormation))
          : '',
      engagementLabel: battle.engagement > 0
          ? strings.localize(battle_pills.engagementLabel(battle.engagement))
          : '',
      airPowerKnown: fleetAirPower != null,
      airPowerValue: fleetAirPower ?? 0,
      airSuperiorityLabel: battle.airSuperiority != null
          ? strings.localize(battle.airSuperiority!)
          : '',
      lineOfSightKnown: fleetLos != null,
      lineOfSightValue: fleetLos ?? 0,
      phaseDisplayStrings: phases,
      damageControlConsumed: damageControls,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'hasBattle': hasBattle,
    'forecastNodeLabel': forecastNodeLabel,
    'nodeDisplayString': nodeDisplayString,
    'rankDisplayString': rankDisplayString,
    'displayStage': displayStage.name,
    'isPractice': isPractice,
    'isPredictionConfirmed': isPredictionConfirmed,
    'nodeTypeLabels': nodeTypeLabels,
    'enemyFleetName': enemyFleetName,
    'friendMain': [for (final s in friendMain) s.toJson()],
    'friendEscort': [for (final s in friendEscort) s.toJson()],
    'enemyMain': [for (final s in enemyMain) s.toJson()],
    'enemyEscort': [for (final s in enemyEscort) s.toJson()],
    'mvpPositions': mvpPositions,
    'friendFormationLabel': friendFormationLabel,
    'enemyFormationLabel': enemyFormationLabel,
    'engagementLabel': engagementLabel,
    'airPowerKnown': airPowerKnown,
    'airPowerValue': airPowerValue,
    'airSuperiorityLabel': airSuperiorityLabel,
    'lineOfSightKnown': lineOfSightKnown,
    'lineOfSightValue': lineOfSightValue,
    'phaseDisplayStrings': phaseDisplayStrings,
    'damageControlConsumed': [
      for (final item in damageControlConsumed) item.toJson(),
    ],
  };

  factory BattleProjection.fromJson(Map<String, Object?> json) {
    final hasBattle = json['hasBattle'] == true;
    if (!hasBattle) return empty;
    final stageName = json['displayStage'] as String? ?? 'navigation';
    final stage = BattleDisplayStage.values.firstWhere(
      (s) => s.name == stageName,
      orElse: () => BattleDisplayStage.navigation,
    );
    return BattleProjection(
      hasBattle: true,
      forecastNodeLabel: (json['forecastNodeLabel'] as String?) ?? '',
      nodeDisplayString: (json['nodeDisplayString'] as String?) ?? '',
      rankDisplayString: (json['rankDisplayString'] as String?) ?? '—',
      displayStage: stage,
      isPractice: json['isPractice'] == true,
      isPredictionConfirmed: json['isPredictionConfirmed'] != false,
      nodeTypeLabels: ((json['nodeTypeLabels'] as List?) ?? const <Object?>[])
          .whereType<String>()
          .toList(growable: false),
      enemyFleetName: (json['enemyFleetName'] as String?) ?? '',
      friendMain: [
        for (final s in _requireList(json, 'friendMain'))
          BattleShipProjection.fromJson(s),
      ],
      friendEscort: [
        for (final s in _requireList(json, 'friendEscort'))
          BattleShipProjection.fromJson(s),
      ],
      enemyMain: [
        for (final s in _requireList(json, 'enemyMain'))
          BattleShipProjection.fromJson(s),
      ],
      enemyEscort: [
        for (final s in _requireList(json, 'enemyEscort'))
          BattleShipProjection.fromJson(s),
      ],
      mvpPositions: _intList(json['mvpPositions']),
      friendFormationLabel: (json['friendFormationLabel'] as String?) ?? '',
      enemyFormationLabel: (json['enemyFormationLabel'] as String?) ?? '',
      engagementLabel: (json['engagementLabel'] as String?) ?? '',
      airPowerKnown: json['airPowerKnown'] == true,
      airPowerValue: _optInt(json, 'airPowerValue'),
      airSuperiorityLabel: (json['airSuperiorityLabel'] as String?) ?? '',
      lineOfSightKnown: json['lineOfSightKnown'] == true,
      lineOfSightValue: (json['lineOfSightValue'] as num?)?.toDouble() ?? 0,
      phaseDisplayStrings:
          ((json['phaseDisplayStrings'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
      damageControlConsumed: [
        for (final d in _requireList(json, 'damageControlConsumed'))
          BattleDamageControlEntry.fromJson(d),
      ],
    );
  }
}

class ProjectedCustomFont {
  const ProjectedCustomFont({required this.descriptor, this.mtimeMs});

  final CustomFontDescriptor descriptor;
  final int? mtimeMs;

  Map<String, Object?> toJson() => <String, Object?>{
    ...descriptor.toMap(),
    'mtimeMs': mtimeMs,
  };

  factory ProjectedCustomFont.fromJson(Object? value) {
    final map = _asMap(value, 'customFont');
    return ProjectedCustomFont(
      descriptor: CustomFontDescriptor.fromMap(map),
      mtimeMs: (map['mtimeMs'] as num?)?.toInt(),
    );
  }
}

class SettingsProjection {
  const SettingsProjection({
    this.themeMode = AppThemeMode.dark,
    this.fontFamily = '',
    this.fontFamilyFallback = const <String>[],
    this.uiDisplaySize = UiDisplaySize.normal,
    this.uiFontSize = UiFontSize.system,
    this.localeTag = 'zh',
    this.dualScreenSettings = const DualScreenSettings(),
    this.visibleHeaderResourceIds = defaultVisibleHeaderResourceIds,
    this.headerResourceOrder = allHeaderResourceIds,
    this.fleetDisplayFields = defaultFields,
    this.fleetShipTypeLabelMode = FleetShipTypeLabelMode.localizedName,
    this.battleStatusEffects = const BattleStatusEffectSettings(),
    this.moduleDisplayFields = const <String, Set<String>>{},
    this.moduleShowLogo = const <String, bool>{},
    this.moduleShowName = const <String, bool>{},
    this.fleetSelectorLabelMode = FleetSelectorLabelMode.customName,
    this.repairFleetSelectorLabelMode = FleetSelectorLabelMode.customName,
    this.customFonts = const <ProjectedCustomFont>[],
    this.kc3BundlePath,
    this.kc3BundleMtimeMs,
    this.audioMuted = false,
    this.audioCanToggle = false,
    this.gameFullscreen = false,
  });

  final AppThemeMode themeMode;
  final String fontFamily;
  final List<String> fontFamilyFallback;
  final UiDisplaySize uiDisplaySize;
  final UiFontSize uiFontSize;
  final String localeTag;
  final DualScreenSettings dualScreenSettings;
  final List<String> visibleHeaderResourceIds;
  final List<String> headerResourceOrder;
  final Set<String> fleetDisplayFields;
  final FleetShipTypeLabelMode fleetShipTypeLabelMode;
  final BattleStatusEffectSettings battleStatusEffects;
  final Map<String, Set<String>> moduleDisplayFields;
  final Map<String, bool> moduleShowLogo;
  final Map<String, bool> moduleShowName;
  final FleetSelectorLabelMode fleetSelectorLabelMode;
  final FleetSelectorLabelMode repairFleetSelectorLabelMode;
  final List<ProjectedCustomFont> customFonts;
  final String? kc3BundlePath;
  final int? kc3BundleMtimeMs;
  final bool audioMuted;
  final bool audioCanToggle;
  final bool gameFullscreen;

  Map<String, Object?> toJson() => <String, Object?>{
    'themeMode': themeMode.name,
    'fontFamily': fontFamily,
    'fontFamilyFallback': fontFamilyFallback,
    'uiDisplaySize': uiDisplaySize.name,
    'uiFontSize': uiFontSize.name,
    'localeTag': localeTag,
    'dualScreenSettings': dualScreenSettings.toJson(),
    'visibleHeaderResourceIds': visibleHeaderResourceIds,
    'headerResourceOrder': headerResourceOrder,
    'fleetDisplayFields': fleetDisplayFields
        .where((f) => f != 'portrait')
        .toList(),
    'fleetShipTypeLabelMode': fleetShipTypeLabelMode.name,
    'battleStatusEffects': <String, Object?>{
      'enabled': battleStatusEffects.enabled,
      'displayScope': battleStatusEffects.displayScope.name,
      'damagePulseFilter': battleStatusEffects.damagePulseFilter.name,
      'damageVibrationFilter': battleStatusEffects.damageVibrationFilter.name,
      'moraleSparkleMode': battleStatusEffects.moraleSparkleMode.name,
    },
    'moduleDisplayFields': <String, List<String>>{
      for (final entry in moduleDisplayFields.entries)
        entry.key: entry.value.where((f) => f != 'portrait').toList(),
    },
    'moduleShowLogo': moduleShowLogo,
    'moduleShowName': moduleShowName,
    'fleetSelectorLabelMode': fleetSelectorLabelMode.name,
    'repairFleetSelectorLabelMode': repairFleetSelectorLabelMode.name,
    'customFonts': [for (final f in customFonts) f.toJson()],
    'kc3BundlePath': kc3BundlePath,
    'kc3BundleMtimeMs': kc3BundleMtimeMs,
    'audioMuted': audioMuted,
    'audioCanToggle': audioCanToggle,
    'gameFullscreen': gameFullscreen,
  };

  factory SettingsProjection.fromJson(Map<String, Object?> json) {
    final themeMode = AppThemeMode.values.firstWhere(
      (m) => m.name == json['themeMode'],
      orElse: () => AppThemeMode.dark,
    );
    final uiDisplaySize = UiDisplaySize.values.firstWhere(
      (m) => m.name == json['uiDisplaySize'],
      orElse: () => UiDisplaySize.normal,
    );
    final uiFontSize = UiFontSize.values.firstWhere(
      (m) => m.name == json['uiFontSize'],
      orElse: () => UiFontSize.system,
    );
    final shipTypeMode = FleetShipTypeLabelMode.values.firstWhere(
      (m) => m.name == json['fleetShipTypeLabelMode'],
      orElse: () => FleetShipTypeLabelMode.localizedName,
    );
    final rawEffects = _requireMap(json, 'battleStatusEffects');
    final effects = BattleStatusEffectSettings(
      enabled: rawEffects['enabled'] != false,
      displayScope: BattleEffectDisplayScope.values.firstWhere(
        (m) => m.name == rawEffects['displayScope'],
        orElse: () => BattleEffectDisplayScope.all,
      ),
      damagePulseFilter: DamagePulseFilter.values.firstWhere(
        (m) => m.name == rawEffects['damagePulseFilter'],
        orElse: () => DamagePulseFilter.all,
      ),
      damageVibrationFilter: DamageVibrationFilter.values.firstWhere(
        (m) => m.name == rawEffects['damageVibrationFilter'],
        orElse: () => DamageVibrationFilter.all,
      ),
      moraleSparkleMode: MoraleSparkleMode.values.firstWhere(
        (m) => m.name == rawEffects['moraleSparkleMode'],
        orElse: () => MoraleSparkleMode.blinking,
      ),
    );
    final moduleDisplayFields = <String, Set<String>>{};
    for (final entry in _requireMap(json, 'moduleDisplayFields').entries) {
      if (entry.value is List) {
        moduleDisplayFields[entry.key] = (entry.value as List)
            .whereType<String>()
            .where((f) => f != 'portrait')
            .toSet();
      }
    }
    final moduleShowLogo = <String, bool>{
      for (final entry in _requireMap(json, 'moduleShowLogo').entries)
        entry.key: entry.value != false,
    };
    final moduleShowName = <String, bool>{
      for (final entry in _requireMap(json, 'moduleShowName').entries)
        entry.key: entry.value != false,
    };
    final fleetSel = FleetSelectorLabelMode.values.firstWhere(
      (m) => m.name == json['fleetSelectorLabelMode'],
      orElse: () => FleetSelectorLabelMode.customName,
    );
    final repairSel = FleetSelectorLabelMode.values.firstWhere(
      (m) => m.name == json['repairFleetSelectorLabelMode'],
      orElse: () => FleetSelectorLabelMode.customName,
    );
    final customFonts = <ProjectedCustomFont>[];
    for (final raw in ((json['customFonts'] as List?) ?? const <Object?>[])) {
      customFonts.add(ProjectedCustomFont.fromJson(raw));
    }

    return SettingsProjection(
      themeMode: themeMode,
      fontFamily: (json['fontFamily'] as String?) ?? '',
      fontFamilyFallback:
          ((json['fontFamilyFallback'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
      uiDisplaySize: uiDisplaySize,
      uiFontSize: uiFontSize,
      localeTag: (json['localeTag'] as String?) ?? 'zh',
      dualScreenSettings: DualScreenSettings.fromJson(
        json['dualScreenSettings'],
      ),
      visibleHeaderResourceIds:
          ((json['visibleHeaderResourceIds'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
      headerResourceOrder:
          ((json['headerResourceOrder'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
      fleetDisplayFields:
          ((json['fleetDisplayFields'] as List?) ?? const <Object?>[])
              .whereType<String>()
              .where((f) => f != 'portrait')
              .toSet(),
      fleetShipTypeLabelMode: shipTypeMode,
      battleStatusEffects: effects,
      moduleDisplayFields: moduleDisplayFields,
      moduleShowLogo: moduleShowLogo,
      moduleShowName: moduleShowName,
      fleetSelectorLabelMode: fleetSel,
      repairFleetSelectorLabelMode: repairSel,
      customFonts: customFonts,
      kc3BundlePath: json['kc3BundlePath'] as String?,
      kc3BundleMtimeMs: (json['kc3BundleMtimeMs'] as num?)?.toInt(),
      audioMuted: json['audioMuted'] == true,
      audioCanToggle: json['audioCanToggle'] == true,
      gameFullscreen: json['gameFullscreen'] == true,
    );
  }
}

Map<String, Object?> _stringKeyedMap(Map raw) => <String, Object?>{
  for (final entry in raw.entries)
    if (entry.key is String) entry.key as String: entry.value,
};

Map<String, Object?> _asMap(Object? raw, String label) {
  if (raw is! Map) throw FormatException('Expected object for $label');
  return _stringKeyedMap(raw);
}

Map<String, Object?> _requireMap(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! Map) throw FormatException('Missing object "$key"');
  return _stringKeyedMap(value);
}

List<Object?> _requireList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! List) throw FormatException('Missing list "$key"');
  return value;
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('Missing string "$key"');
  return value;
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! num) throw FormatException('Missing int "$key"');
  return value.toInt();
}

int _optInt(Map<String, Object?> json, String key, {int fallback = 0}) {
  final value = json[key];
  return value is num ? value.toInt() : fallback;
}

List<int> _intList(Object? value) {
  if (value is! List) return const <int>[];
  return <int>[
    for (final v in value)
      if (v is num) v.toInt(),
  ];
}

DateTime? _optUtcTime(Object? ms) => ms is num
    ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true)
    : null;

Duration? _adjustedRemainingDuration(int? remainingSeconds, Duration elapsed) {
  if (remainingSeconds == null) return null;
  if (remainingSeconds <= 0) return Duration.zero;
  final adjusted = Duration(seconds: remainingSeconds) - elapsed;
  return adjusted <= Duration.zero ? Duration.zero : adjusted;
}

MoraleLookupActivity _parseMoraleActivity(Object? raw) {
  for (final value in MoraleLookupActivity.values) {
    if (value.name == raw) return value;
  }
  return MoraleLookupActivity.idle;
}

class ProjectedMoraleLookupShip {
  const ProjectedMoraleLookupShip({
    required this.id,
    this.masterId,
    this.level,
    this.morale,
    this.remainingSeconds,
    this.activity = MoraleLookupActivity.idle,
  });

  final int id;
  final int? masterId;
  final int? level;
  final int? morale;
  final int? remainingSeconds;
  final MoraleLookupActivity activity;

  factory ProjectedMoraleLookupShip.fromShipView(MoraleLookupShipView view) =>
      ProjectedMoraleLookupShip(
        id: view.id,
        masterId: view.master?.id,
        level: view.level,
        morale: view.morale,
        remainingSeconds: view.remaining?.inSeconds,
        activity: view.activity,
      );

  MoraleLookupShipView toShipView(
    Map<int, MasterShip> masterShips, {
    Duration elapsed = Duration.zero,
  }) => MoraleLookupShipView(
    id: id,
    master: masterId == null ? null : masterShips[masterId!],
    level: level,
    morale: morale,
    remaining: _adjustedRemainingDuration(remainingSeconds, elapsed),
    activity: activity,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    if (masterId != null) 'masterId': masterId,
    if (level != null) 'level': level,
    if (morale != null) 'morale': morale,
    if (remainingSeconds != null) 'remainingSeconds': remainingSeconds,
    if (activity != MoraleLookupActivity.idle) 'activity': activity.name,
  };

  factory ProjectedMoraleLookupShip.fromJson(Object? raw) {
    final json = _asMap(raw, 'moraleLookupShip');
    return ProjectedMoraleLookupShip(
      id: _requireInt(json, 'id'),
      masterId: (json['masterId'] as num?)?.toInt(),
      level: (json['level'] as num?)?.toInt(),
      morale: (json['morale'] as num?)?.toInt(),
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt(),
      activity: _parseMoraleActivity(json['activity']),
    );
  }
}

class ProjectedMoraleLookupTeam {
  const ProjectedMoraleLookupTeam({
    required this.id,
    required this.name,
    required this.isPreset,
    required this.tracked,
    required this.threshold,
    this.minimumMorale,
    this.remainingSeconds,
    this.activity = MoraleLookupActivity.idle,
    this.ships = const <ProjectedMoraleLookupShip>[],
  });

  final String id;
  final String name;
  final bool isPreset;
  final bool tracked;
  final int threshold;
  final int? minimumMorale;
  final int? remainingSeconds;
  final MoraleLookupActivity activity;
  final List<ProjectedMoraleLookupShip> ships;

  factory ProjectedMoraleLookupTeam.fromTeamView(MoraleLookupTeamView view) =>
      ProjectedMoraleLookupTeam(
        id: view.id,
        name: view.name,
        isPreset: view.isPreset,
        tracked: view.tracked,
        threshold: view.threshold,
        minimumMorale: view.minimumMorale,
        remainingSeconds: view.remaining?.inSeconds,
        activity: view.activity,
        ships: <ProjectedMoraleLookupShip>[
          for (final ship in view.ships)
            ProjectedMoraleLookupShip.fromShipView(ship),
        ],
      );

  MoraleLookupTeamView toTeamView(
    Map<int, MasterShip> masterShips, {
    Duration elapsed = Duration.zero,
  }) => MoraleLookupTeamView(
    id: id,
    name: name,
    isPreset: isPreset,
    tracked: tracked,
    threshold: threshold,
    minimumMorale: minimumMorale,
    remaining: _adjustedRemainingDuration(remainingSeconds, elapsed),
    activity: activity,
    ships: <MoraleLookupShipView>[
      for (final ship in ships) ship.toShipView(masterShips, elapsed: elapsed),
    ],
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'isPreset': isPreset,
    'tracked': tracked,
    'threshold': threshold,
    if (minimumMorale != null) 'minimumMorale': minimumMorale,
    if (remainingSeconds != null) 'remainingSeconds': remainingSeconds,
    if (activity != MoraleLookupActivity.idle) 'activity': activity.name,
    'ships': <Object?>[for (final ship in ships) ship.toJson()],
  };

  factory ProjectedMoraleLookupTeam.fromJson(Object? raw) {
    final json = _asMap(raw, 'moraleLookupTeam');
    return ProjectedMoraleLookupTeam(
      id: _requireString(json, 'id'),
      name: (json['name'] as String?) ?? '',
      isPreset: json['isPreset'] == true,
      tracked: json['tracked'] == true,
      threshold: _optInt(json, 'threshold', fallback: 49).clamp(0, 49),
      minimumMorale: (json['minimumMorale'] as num?)?.toInt(),
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt(),
      activity: _parseMoraleActivity(json['activity']),
      ships: <ProjectedMoraleLookupShip>[
        for (final item in ((json['ships'] as List?) ?? const <Object?>[]))
          ProjectedMoraleLookupShip.fromJson(item),
      ],
    );
  }
}

class MoraleLookupProjection {
  const MoraleLookupProjection({
    this.presetsLoaded = false,
    this.capturedAtMs = 0,
    this.teams = const <ProjectedMoraleLookupTeam>[],
  });

  static const MoraleLookupProjection empty = MoraleLookupProjection();

  final bool presetsLoaded;
  final int capturedAtMs;
  final List<ProjectedMoraleLookupTeam> teams;

  factory MoraleLookupProjection.fromController(
    MoraleLookupController controller, {
    DateTime? now,
  }) {
    final capturedAt = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    return MoraleLookupProjection(
      presetsLoaded: controller.presetsLoaded,
      capturedAtMs: capturedAt,
      teams: <ProjectedMoraleLookupTeam>[
        for (final team in controller.teams)
          ProjectedMoraleLookupTeam.fromTeamView(team),
      ],
    );
  }

  List<MoraleLookupTeamView> toTeamViews(
    Map<int, MasterShip> masterShips, {
    DateTime? now,
  }) {
    final Duration elapsed;
    if (capturedAtMs > 0) {
      final current = (now ?? DateTime.now()).toUtc();
      final capturedAt = DateTime.fromMillisecondsSinceEpoch(
        capturedAtMs,
        isUtc: true,
      );
      final delta = current.difference(capturedAt);
      elapsed = delta > Duration.zero ? delta : Duration.zero;
    } else {
      elapsed = Duration.zero;
    }
    return <MoraleLookupTeamView>[
      for (final team in teams) team.toTeamView(masterShips, elapsed: elapsed),
    ];
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'presetsLoaded': presetsLoaded,
    'capturedAtMs': capturedAtMs,
    'teams': <Object?>[for (final team in teams) team.toJson()],
  };

  factory MoraleLookupProjection.fromJson(Map<String, Object?> json) {
    return MoraleLookupProjection(
      presetsLoaded: json['presetsLoaded'] == true,
      capturedAtMs: _optInt(json, 'capturedAtMs'),
      teams: <ProjectedMoraleLookupTeam>[
        for (final item in ((json['teams'] as List?) ?? const <Object?>[]))
          ProjectedMoraleLookupTeam.fromJson(item),
      ],
    );
  }
}

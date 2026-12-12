import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_models.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/game_state/combat_state.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/notification/notification_timer_anchor_store.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_status_effect_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/fleet_display_options.dart';
import 'package:yahagi_kancolle_browser/src/settings/header_resource_settings.dart';
import 'package:yahagi_kancolle_browser/src/settings/ui_font_size.dart';
import 'package:yahagi_kancolle_browser/src/theme/app_theme.dart';
import 'package:yahagi_kancolle_browser/src/theme/custom_font_descriptor.dart';
import 'package:yahagi_kancolle_browser/src/toolbox/morale_lookup_page.dart';

void main() {
  group('BottomStateProjection round-trip fidelity', () {
    test(
      'MasterProjection preserves all closed-set fields including equipTypeIds and baseAntiSub',
      () {
        const source = GameState(
          hasMasterData: true,
          masterShips: <int, MasterShip>{
            79: MasterShip(
              id: 79,
              name: '大鷹改二',
              shipTypeId: 7,
              classTypeId: 12,
              speed: 5,
              maxFuel: 45,
              maxAmmo: 40,
              slotCount: 4,
              slotCapacities: <int>[18, 12, 6, 3],
              equipTypeIds: <int>{6, 7, 8, 25},
              baseAntiSub: 68,
            ),
          },
          masterShipTypes: <int, MasterShipType>{
            7: MasterShipType(id: 7, name: '軽空母', equipTypeIds: <int>{6, 7, 8}),
          },
          masterSlotItems: <int, MasterSlotItem>{
            68: MasterSlotItem(
              id: 68,
              name: '大発動艇',
              sortNo: 68,
              type: <int>[10, 14, 24, 20, 0],
              antiSub: 2,
              firepower: 1,
              distance: 3,
            ),
          },
          masterSlotItemTypes: <int, String>{24: '上陸用舟艇'},
          masterMissions: <int, MasterMission>{
            21: MasterMission(
              id: 21,
              name: '北方鼠輸送作戦',
              duration: Duration(minutes: 140),
              displayNumber: '21',
              mapAreaId: 3,
              winItem1: <int>[1, 1],
              winItem2: <int>[10, 2],
            ),
          },
          masterMapInfos: <int, MasterMapInfo>{
            31: MasterMapInfo(
              id: 31,
              mapAreaId: 3,
              mapNo: 1,
              name: 'モーレイ海',
              operationText: 'モーレイ海哨戒',
            ),
          },
          masterMapAreas: <int, String>{3: '北方海域'},
        );

        final env = DualScreenEnvelope(
          seq: 1,
          kind: DualScreenMessageKind.master,
          masterVersion: 4,
          scope: const DualScreenScope(memberId: 0, generation: 1),
          sentAtMs: 1700000000000,
          payload: MasterProjection.fromGameState(source).toJson(),
        );
        final decoded = DualScreenEnvelope.decodeBytes(env.encodeBytes());
        final master = MasterProjection.fromJson(decoded.payload);

        final ship = master.masterShips[79]!;
        expect(ship.name, '大鷹改二');
        expect(ship.shipTypeId, 7);
        expect(ship.classTypeId, 12);
        expect(ship.speed, 5);
        expect(ship.maxFuel, 45);
        expect(ship.maxAmmo, 40);
        expect(ship.slotCount, 4);
        expect(ship.slotCapacities, <int>[18, 12, 6, 3]);
        expect(ship.equipTypeIds, <int>{6, 7, 8, 25});
        expect(ship.baseAntiSub, 68);

        final slot = master.masterSlotItems[68]!;
        expect(slot.type, <int>[10, 14, 24, 20, 0]);
        expect(slot.antiSub, 2);
        expect(slot.sortNo, 68);

        final mission = master.masterMissions[21]!;
        expect(mission.displayNumber, '21');
        expect(mission.mapAreaId, 3);
        expect(mission.winItem1, <int>[1, 1]);
        expect(mission.winItem2, <int>[10, 2]);
        expect(mission.duration, const Duration(minutes: 140));
      },
    );

    test(
      'AccountProjection preserves full ships, slotItems, memberMapInfos, scalars, and anchors',
      () {
        final anchorTime = DateTime.utc(2026, 5, 1, 10, 0, 0);
        final source = GameState(
          memberId: 4242,
          admiralLevel: 120,
          maxShipCount: 250,
          maxEquipmentCount: 1000,
          hasPortData: true,
          hasUseItemData: true,
          hasFurnitureCoinData: true,
          furnitureCoins: 88000,
          useItems: const <int, int>{68: 5},
          updatedAt: anchorTime,
          resources: const <GameResourceType, int>{
            GameResourceType.fuel: 50000,
            GameResourceType.steel: 60000,
          },
          combinedFleetType: CombinedFleetType.surfaceTaskForce,
          combatState: const CombatState(
            sortieFleetId: 1,
            mapArea: 5,
            mapInfo: 3,
            currentNode: 11,
            isActive: true,
            escapedShipIds: <int>{101},
          ),
          fleets: const <Fleet>[
            Fleet(id: 1, name: '第一', shipIds: <int>[101]),
          ],
          repairDocks: const <RepairDock>[
            RepairDock(id: 1, state: 1, shipId: 202),
          ],
          ships: const <int, OwnedShip>{
            // In fleet 1 with regular slot + extraSlotId.
            101: OwnedShip(
              id: 101,
              masterId: 79,
              level: 99,
              currentHp: 30,
              maxHp: 45,
              condition: 38,
              slotIds: <int>[501],
              extraSlotId: 502,
            ),
            // Only in repair dock (NOT in any fleet!).
            202: OwnedShip(
              id: 202,
              masterId: 80,
              level: 50,
              currentHp: 12,
              maxHp: 30,
              slotIds: <int>[503],
            ),
            // Idle ship in home port (included in full v2.0 ship projection).
            303: OwnedShip(id: 303, masterId: 81, level: 1),
          },
          slotItems: const <int, OwnedSlotItem>{
            501: OwnedSlotItem(instanceId: 501, masterSlotItemId: 19),
            502: OwnedSlotItem(
              instanceId: 502,
              masterSlotItemId: 43,
            ), // reinforcement expansion
            503: OwnedSlotItem(
              instanceId: 503,
              masterSlotItemId: 14,
            ), // repair dock ship's gear
            504: OwnedSlotItem(
              instanceId: 504,
              masterSlotItemId: 21,
            ), // land base gear
            505: OwnedSlotItem(
              instanceId: 505,
              masterSlotItemId: 68,
            ), // spare daihatsu
            506: OwnedSlotItem(
              instanceId: 506,
              masterSlotItemId: 193,
            ), // spare toku daihatsu
            507: OwnedSlotItem(
              instanceId: 507,
              masterSlotItemId: 1,
            ), // ordinary unequipped gear (retained in full slotItems inventory)
          },
          landBases: const <LandBaseState>[
            LandBaseState(
              areaId: 6,
              baseId: 1,
              name: '第1航空隊',
              squadrons: <LandBaseSquadronState>[
                LandBaseSquadronState(squadronId: 1, state: 1, slotItemId: 504),
              ],
            ),
          ],
          quests: const <int, GameQuest>{
            216: GameQuest(
              id: 216,
              title: '主力戦艦',
              detail: 'detail',
              category: 2,
              type: 1,
              state: 2,
              progressFlag: 1,
            ),
          },
          hasQuestData: true,
          activeQuestCount: 1,
          memberMapInfos: const <int, MemberMapInfo>{
            54: MemberMapInfo(
              id: 54,
              mapAreaId: 5,
              mapNo: 4,
              name: 'サーモン海域',
              cleared: false,
              defeatCount: 2,
              requiredDefeatCount: 5,
              isEvent: false,
            ),
          },
        );

        final catalog = QuestCatalog(const <QuestCatalogEntry>[
          QuestCatalogEntry(
            gameId: 216,
            code: 'Bd2',
            name: '主力戦艦',
            description: 'desc',
          ),
        ]);
        final anchors = <int, MoraleNotificationTimerAnchor>{
          1: MoraleNotificationTimerAnchor(
            fleetSignature: '101',
            observedAt: anchorTime,
            observedCondition: 38,
            targetAt: anchorTime.add(const Duration(minutes: 12)),
          ),
        };

        final projection = AccountProjection.fromSources(
          state: source,
          questCatalog: catalog,
          anchorageRepairStartedAt: anchorTime,
          nosakiSparkleStartedAt: anchorTime.add(const Duration(minutes: 1)),
          moraleRecoveryAnchors: anchors,
          senka: 1234.5,
          rank: 42,
        );

        final decodedEnv = DualScreenEnvelope.decodeBytes(
          DualScreenEnvelope(
            seq: 2,
            kind: DualScreenMessageKind.account,
            masterVersion: 1,
            scope: const DualScreenScope(memberId: 4242, generation: 2),
            sentAtMs: anchorTime.millisecondsSinceEpoch,
            payload: projection.toJson(),
          ).encodeBytes(),
        );
        final roundTrip = AccountProjection.fromJson(decodedEnv.payload);

        expect(roundTrip.admiralLevel, 120);
        expect(roundTrip.hasUseItemData, isTrue);
        expect(roundTrip.hasFurnitureCoinData, isTrue);
        expect(roundTrip.combatState.isActive, isTrue);
        expect(roundTrip.combatState.escapedShipIds, <int>{101});
        expect(roundTrip.ships.containsKey(101), isTrue);
        expect(roundTrip.ships.containsKey(202), isTrue);
        expect(roundTrip.ships.containsKey(303), isTrue);
        expect(roundTrip.shipCount, 3);
        // Item 502 (masterId 43: repair goddess) is excluded from capacity usage,
        // while full slotItems inventory is preserved for v2.0 inventory/export.
        expect(roundTrip.equipmentCapacityUsed, 6);
        expect(roundTrip.slotItems.keys, <int>{
          501,
          502,
          503,
          504,
          505,
          506,
          507,
        });
        expect(roundTrip.memberMapInfos[54]?.code, '5-4');
        expect(roundTrip.memberMapInfos[54]?.defeatCount, 2);
        expect(roundTrip.slotItems[502]!.masterSlotItemId, 43);
        expect(roundTrip.questCatalogEntries.single.code, 'Bd2');
        expect(roundTrip.moraleRecoveryAnchors[1], anchors[1]);
        expect(roundTrip.senka, 1234.5);
        expect(roundTrip.rank, 42);
        expect(roundTrip.anchorageRepairStartedAt, anchorTime);
      },
    );

    test(
      'BattleProjection round-trips combined fleets, formations, rank, and damage control',
      () {
        const battle = LiveBattle(
          context: BattleContext(
            mapAreaId: 5,
            mapInfoNo: 3,
            node: 7,
            nodeDisplayLabel: 'K',
            deckId: 1,
          ),
          friendMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1,
              name: '矢矧改二',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 56,
              maxHp: 56,
              currentHp: 14,
              damageControlUsedThisBattle: <int>[42],
            ),
          ],
          friendEscort: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 2,
              name: '雪風改二',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.escort,
              position: 7,
              initialHp: 38,
              maxHp: 38,
              currentHp: 38,
              isEscaped: true,
            ),
          ],
          enemyMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1501,
              name: '重巡リ級',
              side: BattleSide.enemy,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 58,
              maxHp: 58,
              currentHp: 0,
            ),
          ],
          rank: BattleRank.s,
          displayStage: BattleDisplayStage.result,
          friendFormation: 14,
          enemyFormation: 1,
          engagement: 3,
          enemyFleetName: '敌 水雷戦隊',
          mvpPositions: <int>[1],
          airSuperiority: '确保',
        );

        final proj = BattleProjection.fromLiveBattle(
          battle: battle,
          gameState: GameState.empty,
          isPredictionConfirmed: false,
          locale: const Locale('zh'),
        );
        final roundTrip = BattleProjection.fromJson(
          DualScreenEnvelope.decodeBytes(
            DualScreenEnvelope(
              seq: 3,
              kind: DualScreenMessageKind.battle,
              masterVersion: 1,
              scope: const DualScreenScope(memberId: 1, generation: 1),
              sentAtMs: 1700000000000,
              payload: proj.toJson(),
            ).encodeBytes(),
          ).payload,
        );

        expect(roundTrip.hasBattle, isTrue);
        expect(roundTrip.forecastNodeLabel, 'K');
        expect(roundTrip.rankDisplayString, 'S');
        expect(roundTrip.displayStage, BattleDisplayStage.result);
        expect(roundTrip.isPredictionConfirmed, isFalse);
        expect(roundTrip.friendEscort.single.isEscaped, isTrue);
        expect(roundTrip.friendEscort.single.position, 7);
        expect(roundTrip.enemyMain.single.isSunk, isTrue);
        expect(roundTrip.damageControlConsumed.length, 1);
        expect(roundTrip.mvpPositions, <int>[1]);
        expect(roundTrip.airSuperiorityLabel, isNotEmpty);
        expect(roundTrip.friendFormationLabel, isNotEmpty);
        expect(roundTrip.engagementLabel, isNotEmpty);
      },
    );

    test(
      'SettingsProjection strips portrait fields and preserves audio/font/KC3 metadata',
      () {
        final original = SettingsProjection(
          themeMode: AppThemeMode.seaSalt,
          fontFamily: 'UserFont_${'a' * 64}',
          uiDisplaySize: UiDisplaySize.compact,
          uiFontSize: UiFontSize.medium,
          localeTag: 'ja',
          dualScreenSettings: DualScreenSettings(
            mode: DualScreenMode.on,
            bottomLayoutMode: BottomLayoutMode.compact,
          ),
          fleetDisplayFields: <String>{'portrait', 'hp', 'level'},
          moduleDisplayFields: <String, Set<String>>{
            'landBase': <String>{'portrait', 'bars'},
          },
          battleStatusEffects: BattleStatusEffectSettings(
            displayScope: BattleEffectDisplayScope.all,
            damagePulseFilter: DamagePulseFilter.heavyOnly,
          ),
          fleetSelectorLabelMode: FleetSelectorLabelMode.number,
          repairFleetSelectorLabelMode: FleetSelectorLabelMode.number,
          customFonts: <ProjectedCustomFont>[
            ProjectedCustomFont(
              descriptor: CustomFontDescriptor(
                id: 'a' * 64,
                name: 'TestFont',
                path: '/tmp/test.ttf',
              ),
              mtimeMs: 12345,
            ),
          ],
          kc3BundlePath: '/tmp/kc3.json',
          kc3BundleMtimeMs: 999,
          audioMuted: true,
          audioCanToggle: true,
          gameFullscreen: true,
        );

        final roundTrip = SettingsProjection.fromJson(original.toJson());
        expect(roundTrip.themeMode, AppThemeMode.seaSalt);
        expect(roundTrip.fleetDisplayFields, <String>{'hp', 'level'});
        expect(roundTrip.moduleDisplayFields['landBase'], <String>{'bars'});
        expect(roundTrip.customFonts.single.descriptor.name, 'TestFont');
        expect(roundTrip.customFonts.single.mtimeMs, 12345);
        expect(roundTrip.kc3BundlePath, '/tmp/kc3.json');
        expect(roundTrip.audioMuted, isTrue);
        expect(roundTrip.gameFullscreen, isTrue);
      },
    );

    test('SortieExperienceProjection round-trips sortie and totals', () {
      const projection = SortieExperienceProjection(
        isActive: true,
        trackingEnabled: true,
        isReady: true,
        totalSorties: 4,
        totalExperience: 12000,
        currentSortie: ProjectedSortieSnapshot(
          mapAreaId: 5,
          mapInfoNo: 4,
          deckId: 1,
          battles: 3,
          incomplete: false,
          isPractice: false,
          ships: [
            ProjectedSortieShip(
              ownedShipId: 101,
              masterShipId: 184,
              name: '夕立改二',
              fleetId: 1,
              position: 0,
              experience: 1440,
              mvpCount: 2,
              level: 99,
              nextExperience: 0,
              totalSharePercent: 45.5,
              spending: ProjectedResourceAmounts(
                fuel: 40,
                ammo: 55,
                buckets: 1,
              ),
            ),
          ],
        ),
        totals: [
          ProjectedSortieShip(
            ownedShipId: 101,
            masterShipId: 184,
            name: '夕立改二',
            fleetId: 1,
            position: 0,
            experience: 5460,
            level: 99,
            totalSharePercent: 45.5,
          ),
        ],
        totalResourceSpending: ProjectedResourceAmounts(
          fuel: 300,
          ammo: 420,
          steel: 180,
          bauxite: 60,
          buckets: 3,
        ),
        hasResourceSpendingData: true,
      );

      final decoded = DualScreenEnvelope.decodeBytes(
        DualScreenEnvelope(
          seq: 5,
          kind: DualScreenMessageKind.sortieExperience,
          masterVersion: 1,
          scope: const DualScreenScope(memberId: 1, generation: 1),
          sentAtMs: 1000,
          payload: projection.toJson(),
        ).encodeBytes(),
      );
      final roundTrip = SortieExperienceProjection.fromJson(decoded.payload);
      expect(roundTrip.isActive, isTrue);
      expect(roundTrip.totalSorties, 4);
      expect(roundTrip.totalExperience, 12000);
      expect(roundTrip.currentSortie?.mapAreaId, 5);
      expect(roundTrip.currentSortie?.ships.single.mvpCount, 2);
      expect(roundTrip.totals.single.totalSharePercent, 45.5);
      expect(roundTrip.totalResourceSpending.buckets, 3);
    });

    test(
      'MoraleLookupProjection round-trips and ticks remaining durations down cleanly',
      () {
        final capturedAt = DateTime.utc(2026, 12, 12, 3, 0, 0);
        final projection = MoraleLookupProjection(
          presetsLoaded: true,
          capturedAtMs: capturedAt.millisecondsSinceEpoch,
          teams: const <ProjectedMoraleLookupTeam>[
            ProjectedMoraleLookupTeam(
              id: 'fleet:1',
              name: '第一舰队',
              isPreset: false,
              tracked: true,
              threshold: 49,
              minimumMorale: 38,
              remainingSeconds: 180,
              activity: MoraleLookupActivity.idle,
              ships: <ProjectedMoraleLookupShip>[
                ProjectedMoraleLookupShip(
                  id: 101,
                  masterId: 79,
                  level: 99,
                  morale: 38,
                  remainingSeconds: 180,
                  activity: MoraleLookupActivity.idle,
                ),
                ProjectedMoraleLookupShip(
                  id: 102,
                  masterId: 80,
                  level: 85,
                  morale: 47,
                  remainingSeconds: 45,
                  activity: MoraleLookupActivity.expedition,
                ),
              ],
            ),
          ],
        );

        final decoded = DualScreenEnvelope.decodeBytes(
          DualScreenEnvelope(
            seq: 6,
            kind: DualScreenMessageKind.moraleLookup,
            masterVersion: 1,
            scope: const DualScreenScope(memberId: 100, generation: 1),
            sentAtMs: capturedAt.millisecondsSinceEpoch,
            payload: projection.toJson(),
          ).encodeBytes(),
        );
        final roundTrip = MoraleLookupProjection.fromJson(decoded.payload);
        expect(roundTrip.presetsLoaded, isTrue);
        expect(roundTrip.teams.single.id, 'fleet:1');

        final masters = <int, MasterShip>{
          79: const MasterShip(id: 79, name: '大鷹改二', shipTypeId: 7),
        };
        final ticked = roundTrip.toTeamViews(
          masters,
          now: capturedAt.add(const Duration(seconds: 60)),
        );
        expect(ticked.single.remaining, const Duration(seconds: 120));
        expect(ticked.single.ships.first.master?.name, '大鷹改二');
        expect(
          ticked.single.ships.first.remaining,
          const Duration(seconds: 120),
        );
        // Second ship started at 45s; after 60s it clamps to Duration.zero.
        expect(ticked.single.ships[1].remaining, Duration.zero);
        expect(
          ticked.single.ships[1].activity,
          MoraleLookupActivity.expedition,
        );
      },
    );
  });
}

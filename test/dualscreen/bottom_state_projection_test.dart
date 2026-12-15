import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_models.dart';
import 'package:yahagi_kancolle_browser/src/battle/battle_ship_details.dart';
import 'package:yahagi_kancolle_browser/src/battle/fcd_map_geometry.dart';
import 'package:yahagi_kancolle_browser/src/battle/sortie_map_progress.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/dual_screen_settings.dart';
import 'package:yahagi_kancolle_browser/src/game_state/combat_state.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/notification/notification_timer_anchor_store.dart';
import 'package:yahagi_kancolle_browser/src/quest/quest_catalog.dart';
import 'package:yahagi_kancolle_browser/src/settings/battle_prediction_settings.dart';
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
              afterShipId: 529,
              afterLv: 85,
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
        expect(ship.afterShipId, 529);
        expect(ship.afterLv, 85);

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
          isPredictionConfirmed: false,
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
        final rtBattle = roundTrip.liveBattle!;
        expect(rtBattle.context.forecastNodeLabel, 'K');
        expect(rtBattle.rank, BattleRank.s);
        expect(rtBattle.displayStage, BattleDisplayStage.result);
        expect(roundTrip.isPredictionConfirmed, isFalse);
        expect(rtBattle.friendEscort.single.isEscaped, isTrue);
        expect(rtBattle.friendEscort.single.position, 7);
        expect(rtBattle.enemyMain.single.currentHp, 0);
        expect(rtBattle.friendMain.single.damageControlUsedThisBattle, <int>[
          42,
        ]);
        expect(rtBattle.mvpPositions, <int>[1]);
        expect(rtBattle.airSuperiority, '确保');
        expect(rtBattle.friendFormation, 14);
        expect(rtBattle.engagement, 3);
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
            'land_base': <String>{'portrait', 'bars'},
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
        expect(roundTrip.moduleDisplayFields['land_base'], <String>{'bars'});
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

    test(
      'BattleProjection round-trips full LiveBattle details, SortieMapProgress, FcdMapGeometry, and non-finite guards',
      () {
        final battle = LiveBattle(
          context: const BattleContext(
            mapAreaId: 5,
            mapInfoNo: 3,
            node: 7,
            bossNode: 12,
            deckId: 1,
            combinedFleetType: CombinedFleetType.surfaceTaskForce,
            eventId: 4,
            eventKind: 2,
            nodeDisplayLabel: 'K',
            nodeTypeOverride: '夜战',
          ),
          friendMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1,
              ownedShipId: 10,
              name: '矢矧改二乙',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 56,
              maxHp: 56,
              currentHp: 42,
              damageDealt: 120,
              damageReceived: 14,
              condition: 55,
              equipmentMasterIds: const <int>[1, 2],
              usedDamageControlItemIds: const <int>[42],
              damageControlUsedThisBattle: const <int>[42],
              details: BattleShipDetails(
                level: 99,
                nextExperience: 0,
                remodelShipId: 0,
                remodelLevel: 0,
                fuelPercent: 80,
                ammoPercent: 75,
                firepower: 90,
                torpedo: 95,
                antiAir: 88,
                armor: 76,
                equipment: const <BattleEquipmentDetails>[
                  BattleEquipmentDetails(
                    masterId: 1,
                    name: '15.2cm連装砲改',
                    iconId: 2,
                    improvement: 10,
                    proficiency: 0,
                    extra: false,
                  ),
                ],
              ),
            ),
            BattleShipSnapshot(
              masterId: 2,
              ownedShipId: 11,
              name: '雪風改二',
              side: BattleSide.friend,
              fleetRole: BattleFleetRole.main,
              position: 2,
              initialHp: 38,
              maxHp: 38,
              currentHp: 38,
              details: BattleShipDetails(
                level: 99,
                equipment: const <BattleEquipmentDetails>[],
              ),
            ),
          ],
          enemyMain: <BattleShipSnapshot>[
            BattleShipSnapshot(
              masterId: 1501,
              name: '南方棲戦姫',
              side: BattleSide.enemy,
              fleetRole: BattleFleetRole.main,
              position: 1,
              initialHp: 300,
              maxHp: 300,
              currentHp: 20,
              details: BattleShipDetails(
                level: 1,
                enemyVariant: 'Flagship',
                equipment: null,
              ),
            ),
          ],
          rank: BattleRank.a,
          status: LiveBattleStatus.forecast,
          displayStage: BattleDisplayStage.navigation,
          phaseLabel: '航向',
          friendFormation: 14,
          enemyFormation: 1,
          engagement: 3,
          enemyFleetName: '南方棲戦姫艦隊',
          mvpPositions: const <int>[0],
          dropShipMasterId: 184,
          dropShipMasterIds: const <int>[184, 185],
          dropItemId: 68,
          dropItemName: '大発動艇',
          rewardItems: const <BattleRewardItem>[
            BattleRewardItem(
              kind: BattleRewardKind.equipment,
              id: 68,
              count: 1,
              name: '大発動艇',
            ),
          ],
          resourceChanges: const <BattleResourceChange>[
            BattleResourceChange(
              type: GameResourceType.fuel,
              amount: 50,
              radarReduced: true,
            ),
          ],
          airSuperiority: '优势',
          landBaseRaid: const LandBaseRaidResult(
            areaId: 6,
            airSuperiority: '优势',
            bases: <LandBaseRaidSnapshot>[
              LandBaseRaidSnapshot(
                baseId: 1,
                name: '第1基地航空隊',
                currentHp: 150,
                maxHp: 200,
                damage: 50,
              ),
            ],
          ),
          enemyPreviewShips: const <EnemyPreviewShip>[
            EnemyPreviewShip(
              masterId: 1501,
              name: '南方棲戦姫',
              fleetRole: BattleFleetRole.main,
            ),
          ],
          enemyPreviewCombined: true,
          lastFormation: 14,
        );
        final progress = SortieMapProgress(
          mapAreaId: 5,
          mapInfoNo: 3,
          routeIds: const <int>[1, 7],
          bossRouteId: 12,
          isPartial: true,
        );
        final geometry = FcdMapGeometry(
          routes: const <int, FcdMapRoute>{
            1: FcdMapRoute(from: 'Start', to: 'A'),
            7: FcdMapRoute(from: 'A', to: 'K'),
            12: FcdMapRoute(from: 'K', to: 'Q'),
          },
          spots: const <String, FcdMapSpot>{
            'Start': FcdMapSpot(x: 10, y: 20, type: 'start'),
            'A': FcdMapSpot(x: 50, y: 40),
            'K': FcdMapSpot(x: 90, y: 60),
            'Q': FcdMapSpot(x: 140, y: 80, type: 'boss'),
          },
        );

        final proj = BattleProjection.fromLiveBattle(
          battle: battle,
          isPredictionConfirmed: false,
          sortieMapProgress: progress,
          sortieMapGeometry: geometry,
        );
        final decoded = BattleProjection.fromJson(
          DualScreenEnvelope.decodeBytes(
            DualScreenEnvelope(
              seq: 4,
              kind: DualScreenMessageKind.battle,
              masterVersion: 1,
              scope: const DualScreenScope(memberId: 1, generation: 1),
              sentAtMs: 1700000000000,
              payload: proj.toJson(),
            ).encodeBytes(),
          ).payload,
        );

        final rtBattle = decoded.liveBattle!;
        expect(
          rtBattle.context.combinedFleetType,
          CombinedFleetType.surfaceTaskForce,
        );
        expect(
          rtBattle.friendMain[0].details?.equipment?.single.improvement,
          10,
        );
        // Empty [] equipment vs null equipment must both preserve distinction.
        expect(rtBattle.friendMain[1].details?.equipment, isEmpty);
        expect(rtBattle.enemyMain[0].details?.equipment, isNull);
        expect(rtBattle.enemyMain[0].details?.enemyVariant, 'Flagship');
        expect(rtBattle.landBaseRaid?.bases.single.damage, 50);
        expect(rtBattle.enemyPreviewShips?.single.masterId, 1501);
        expect(rtBattle.enemyPreviewCombined, isTrue);
        expect(rtBattle.lastFormation, 14);
        expect(rtBattle.rewardItems.single.name, '大発動艇');
        expect(rtBattle.resourceChanges.single.radarReduced, isTrue);
        expect(rtBattle.dropShipMasterIds, <int>[184, 185]);
        expect(decoded.sortieMapProgress?.routeIds, <int>[1, 7]);
        expect(decoded.sortieMapProgress?.bossRouteId, 12);
        expect(decoded.sortieMapProgress?.isPartial, isTrue);
        expect(decoded.sortieMapGeometry?.spots['K']?.x, 90);
        expect(decoded.sortieMapGeometry?.routes[7]?.to, 'K');

        // Non-finite geometry coordinates must not crash jsonEncode.
        final badGeometryProj = BattleProjection.fromLiveBattle(
          battle: battle,
          isPredictionConfirmed: true,
          sortieMapProgress: progress,
          sortieMapGeometry: FcdMapGeometry(
            routes: const <int, FcdMapRoute>{},
            spots: const <String, FcdMapSpot>{
              'A': FcdMapSpot(x: double.nan, y: 10),
            },
          ),
        );
        final badDecoded = BattleProjection.fromJson(
          DualScreenEnvelope.decodeBytes(
            DualScreenEnvelope(
              seq: 5,
              kind: DualScreenMessageKind.battle,
              masterVersion: 1,
              scope: const DualScreenScope(memberId: 1, generation: 1),
              sentAtMs: 1700000000000,
              payload: badGeometryProj.toJson(),
            ).encodeBytes(),
          ).payload,
        );
        expect(badDecoded.sortieMapGeometry, isNull);
      },
    );

    test(
      'Idle BattleProjection retains sortieMapProgress and !isPredictionConfirmed, and rejects malformed liveBattle pairing',
      () {
        final idleWithMap = BattleProjection.fromLiveBattle(
          battle: null,
          isPredictionConfirmed: false,
          sortieMapProgress: SortieMapProgress(
            mapAreaId: 2,
            mapInfoNo: 4,
            routeIds: const <int>[3],
          ),
          sortieMapGeometry: FcdMapGeometry(
            routes: const <int, FcdMapRoute>{
              3: FcdMapRoute(from: 'Start', to: 'B'),
            },
            spots: const <String, FcdMapSpot>{
              'Start': FcdMapSpot(x: 10, y: 10, type: 'start'),
              'B': FcdMapSpot(x: 40, y: 20),
            },
          ),
        );
        final idleDecoded = BattleProjection.fromJson(idleWithMap.toJson());
        expect(idleDecoded.hasBattle, isFalse);
        expect(idleDecoded.isPredictionConfirmed, isFalse);
        expect(idleDecoded.sortieMapProgress?.mapKey, '2-4');
        expect(idleDecoded.sortieMapGeometry?.routes[3]?.to, 'B');
        expect(idleDecoded.liveBattle, isNull);

        expect(
          () => BattleProjection.fromJson(const <String, Object?>{
            'hasBattle': true,
          }),
          throwsFormatException,
        );
        expect(
          () => BattleProjection.fromJson(<String, Object?>{
            'hasBattle': false,
            'liveBattle': const <String, Object?>{
              'context': <String, Object?>{},
            },
          }),
          throwsFormatException,
        );
      },
    );

    test(
      'SettingsProjection round-trips battle prediction presentation settings and applies defaults when omitted',
      () {
        const settings = SettingsProjection(
          battleShowLastFormationHint: false,
          battleSectionOrder: <BattlePredictionSection>[
            BattlePredictionSection.predictionResult,
            BattlePredictionSection.sortieMap,
            BattlePredictionSection.enemyPreview,
          ],
        );
        final roundTrip = SettingsProjection.fromJson(settings.toJson());
        expect(roundTrip.battleShowLastFormationHint, isFalse);
        expect(roundTrip.battleSectionOrder, const <BattlePredictionSection>[
          BattlePredictionSection.predictionResult,
          BattlePredictionSection.sortieMap,
          BattlePredictionSection.enemyPreview,
        ]);

        // Missing keys use defaults.
        final legacyJson = settings.toJson()
          ..remove('battleShowLastFormationHint')
          ..remove('battleSectionOrder');
        final legacySettings = SettingsProjection.fromJson(legacyJson);
        expect(legacySettings.battleShowLastFormationHint, isTrue);
        expect(
          legacySettings.battleSectionOrder,
          defaultBattlePredictionSectionOrder,
        );
      },
    );

    test(
      'MasterProjection & AccountProjection round-trip new inventory, quest, export, and buildTime fields with omitted defaults',
      () {
        const masterState = GameState(
          hasMasterData: true,
          expansionSlotEquipmentTypeIds: <int>{23, 36},
          expansionSlotSpecialRules: <int, ExpansionSlotSpecialRule>{
            145: ExpansionSlotSpecialRule(
              equipmentMasterId: 145,
              shipMasterIds: <int>{529},
              classTypeIds: <int>{12},
              shipTypeIds: <int>{7},
              minimumImprovement: 6,
            ),
          },
          expansionSlotLimitsByShipId: <int, Set<int>>{
            529: <int>{36},
          },
          hasEquipmentCompatibilityData: true,
          masterShips: <int, MasterShip>{
            529: MasterShip(
              id: 529,
              name: '大鷹改二',
              reading: 'たいようかいに',
              shipTypeId: 7,
              sortNo: 329,
              range: 1,
              buildTimeMinutes: 180,
              limitedEquipmentIdsByType: <int, Set<int>>{
                7: <int>{19},
              },
            ),
          },
        );
        final roundTripMaster = MasterProjection.fromJson(
          DualScreenEnvelope.decodeBytes(
            DualScreenEnvelope(
              seq: 1,
              kind: DualScreenMessageKind.master,
              masterVersion: 2,
              scope: const DualScreenScope(memberId: 1, generation: 1),
              sentAtMs: 1,
              payload: MasterProjection.fromGameState(masterState).toJson(),
            ).encodeBytes(),
          ).payload,
        );
        final rtShip = roundTripMaster.masterShips[529]!;
        expect(rtShip.sortNo, 329);
        expect(rtShip.buildTimeMinutes, 180);
        expect(rtShip.range, 1);
        expect(rtShip.limitedEquipmentIdsByType, <int, Set<int>>{
          7: <int>{19},
        });
        expect(roundTripMaster.hasEquipmentCompatibilityData, isTrue);
        expect(roundTripMaster.expansionSlotEquipmentTypeIds, <int>{23, 36});
        expect(
          roundTripMaster.expansionSlotSpecialRules[145]?.minimumImprovement,
          6,
        );
        expect(roundTripMaster.expansionSlotLimitsByShipId[529], <int>{36});

        // MasterProjection missing new compatibility fields.
        final legacyMasterJson =
            MasterProjection.fromGameState(masterState).toJson()
              ..remove('expansionSlotEquipmentTypeIds')
              ..remove('expansionSlotSpecialRules')
              ..remove('expansionSlotLimitsByShipId')
              ..remove('hasEquipmentCompatibilityData');
        final legacyMaster = MasterProjection.fromJson(legacyMasterJson);
        expect(legacyMaster.hasEquipmentCompatibilityData, isFalse);
        expect(legacyMaster.expansionSlotSpecialRules, isEmpty);

        const accountState = GameState(
          memberId: 100,
          hasPortData: true,
          hasEquipmentInventory: false,
          pendingExportShipIds: <int>{10, 20},
          hasQuestData: true,
          hasCompleteQuestData: true,
          quests: <int, GameQuest>{
            216: GameQuest(
              id: 216,
              title: '主力戦艦',
              detail: 'd1',
              category: 2,
              type: 1,
              state: 2,
              progressFlag: 1,
            ),
          },
          availableQuests: <int, GameQuest>{
            303: GameQuest(
              id: 303,
              title: '演習勝利',
              detail: 'd2',
              category: 3,
              type: 1,
              state: 1,
              progressFlag: 0,
            ),
          },
        );
        final catalog = QuestCatalog(const <QuestCatalogEntry>[
          QuestCatalogEntry(
            gameId: 216,
            code: 'Bd2',
            name: '主力戦艦',
            description: 'd1',
          ),
          QuestCatalogEntry(
            gameId: 303,
            code: 'C2',
            name: '演習勝利',
            description: 'd2',
          ),
        ]);
        final roundTripAccount = AccountProjection.fromJson(
          DualScreenEnvelope.decodeBytes(
            DualScreenEnvelope(
              seq: 2,
              kind: DualScreenMessageKind.account,
              masterVersion: 2,
              scope: const DualScreenScope(memberId: 100, generation: 1),
              sentAtMs: 2,
              payload: AccountProjection.fromSources(
                state: accountState,
                questCatalog: catalog,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson(),
            ).encodeBytes(),
          ).payload,
        );
        final rtGameState = roundTripAccount.toGameState(roundTripMaster);
        expect(rtGameState.hasEquipmentInventory, isFalse);
        expect(rtGameState.pendingExportShipIds, <int>{10, 20});
        expect(rtGameState.canExportFleet, isFalse);
        expect(rtGameState.hasCompleteQuestData, isTrue);
        expect(rtGameState.availableQuests.keys, <int>{303});
        expect(
          roundTripAccount.questCatalogEntries.map((e) => e.code).toSet(),
          <String>{'Bd2', 'C2'},
        );

        // AccountProjection missing new quest/export fields keeps safe defaults.
        final legacyAccountJson =
            AccountProjection.fromSources(
                state: accountState,
                questCatalog: catalog,
                anchorageRepairStartedAt: null,
                nosakiSparkleStartedAt: null,
                moraleRecoveryAnchors: const {},
                senka: null,
                rank: null,
              ).toJson()
              ..remove('availableQuests')
              ..remove('hasCompleteQuestData')
              ..remove('hasEquipmentInventory')
              ..remove('pendingExportShipIds');
        final legacyAccount = AccountProjection.fromJson(legacyAccountJson);
        expect(legacyAccount.hasEquipmentInventory, isTrue);
        expect(legacyAccount.availableQuests, isEmpty);
        expect(legacyAccount.hasCompleteQuestData, isFalse);
      },
    );

    test(
      'throws FormatException on wrong-typed nested projection fields instead of silently falling back',
      () {
        const masterState = GameState(
          hasMasterData: true,
          masterShips: <int, MasterShip>{
            529: MasterShip(id: 529, name: '大鷹改二', shipTypeId: 7),
          },
        );
        final baseMaster = MasterProjection.fromGameState(masterState).toJson();
        expect(
          () => MasterProjection.fromJson(<String, Object?>{
            ...baseMaster,
            'expansionSlotSpecialRules': 'bad',
          }),
          throwsFormatException,
        );
        expect(
          () => MasterProjection.fromJson(<String, Object?>{
            ...baseMaster,
            'expansionSlotSpecialRules': <String, Object?>{'145': 'bad'},
          }),
          throwsFormatException,
        );
        expect(
          () => MasterProjection.fromJson(<String, Object?>{
            ...baseMaster,
            'expansionSlotLimitsByShipId': const <Object?>[],
          }),
          throwsFormatException,
        );
        expect(
          () => MasterProjection.fromJson(<String, Object?>{
            ...baseMaster,
            'expansionSlotEquipmentTypeIds': 'bad',
          }),
          throwsFormatException,
        );
        final badShipJson = MasterProjection.fromGameState(
          masterState,
        ).toJson();
        final masterShipsMap = Map<String, Object?>.of(
          badShipJson['masterShips']! as Map<String, Object?>,
        );
        masterShipsMap['529'] = <String, Object?>{
          ...(masterShipsMap['529']! as Map<String, Object?>),
          'limitedEquipmentIdsByType': const <Object?>[],
        };
        badShipJson['masterShips'] = masterShipsMap;
        expect(
          () => MasterProjection.fromJson(badShipJson),
          throwsFormatException,
        );

        final baseAccount = AccountProjection.fromSources(
          state: const GameState(memberId: 100, hasPortData: true),
          questCatalog: null,
          anchorageRepairStartedAt: null,
          nosakiSparkleStartedAt: null,
          moraleRecoveryAnchors: const {},
          senka: null,
          rank: null,
        ).toJson();
        expect(
          () => AccountProjection.fromJson(<String, Object?>{
            ...baseAccount,
            'availableQuests': 'bad',
          }),
          throwsFormatException,
        );
        expect(
          () => AccountProjection.fromJson(<String, Object?>{
            ...baseAccount,
            'memberMapInfos': const <String, Object?>{},
          }),
          throwsFormatException,
        );
        expect(
          () => AccountProjection.fromJson(<String, Object?>{
            ...baseAccount,
            'pendingExportShipIds': 'bad',
          }),
          throwsFormatException,
        );

        final baseSettings = const SettingsProjection().toJson();
        expect(
          () => SettingsProjection.fromJson(<String, Object?>{
            ...baseSettings,
            'battleSectionOrder': 'bad',
          }),
          throwsFormatException,
        );
      },
    );
  });
}

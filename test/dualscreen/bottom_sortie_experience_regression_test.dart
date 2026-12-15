import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_sortie_experience_card.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_state_projection.dart';
import 'package:yahagi_kancolle_browser/src/dualscreen/bottom_workspace.dart';
import 'package:yahagi_kancolle_browser/src/fleet/dashboard_card.dart';
import 'package:yahagi_kancolle_browser/src/game_state/game_state.dart';
import 'package:yahagi_kancolle_browser/src/sortie_experience/sortie_experience_strings.dart';

import 'helpers/bottom_component_regression_harness.dart';

GameState _sortieExpGameState({int memberId = 100}) => GameState(
  memberId: memberId,
  hasMasterData: true,
  hasPortData: true,
  masterShips: const <int, MasterShip>{
    1: MasterShip(id: 1, name: '矢矧改二乙', shipTypeId: 3),
    2: MasterShip(id: 2, name: '雪風改二', shipTypeId: 2),
  },
  fleets: const <Fleet>[
    Fleet(id: 1, name: '第一艦隊', shipIds: <int>[10, 20]),
  ],
  ships: const <int, OwnedShip>{
    10: OwnedShip(id: 10, masterId: 1, level: 99),
    20: OwnedShip(id: 20, masterId: 2, level: 98),
  },
);

void main() {
  group('BottomSortieExperienceCard wire-fidelity regression', () {
    testWidgets(
      'renders empty/unready/tracking-off states, active vs returned sorties, practice, incomplete/unverified rows, totals, and unallocated spending',
      (tester) async {
        final strings = SortieExperienceStrings(const Locale('zh'));
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);

        harness.syncMasterAndAccount(_sortieExpGameState());

        tester.view.physicalSize = const Size(640, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(640, 480),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.byKey(const Key('bottom-dashboard-tab-experience')),
        );
        await tester.pump();

        // 1. Waiting / unready state.
        expect(find.byType(BottomSortieExperienceCard), findsOneWidget);
        expect(find.text(strings.waiting), findsOneWidget);

        await tester.tap(find.byKey(const Key('bottom-sortie-exp-mode-total')));
        await tester.pump();
        expect(find.text(strings.trackingHint), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-spending')),
        );
        await tester.pump();
        expect(find.text(strings.resourceUnrecorded), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-sortie')),
        );
        await tester.pump();

        // 2. Active sortie with incomplete flag & unverified + retreated ship + unallocated spending.
        harness.syncSortieExperience(
          const SortieExperienceProjection(
            isActive: true,
            trackingEnabled: false,
            isReady: true,
            totalSorties: 3,
            totalExperience: 5400,
            currentSortie: ProjectedSortieSnapshot(
              mapAreaId: 5,
              mapInfoNo: 4,
              deckId: 1,
              battles: 1,
              incomplete: true,
              isPractice: false,
              ships: <ProjectedSortieShip>[
                ProjectedSortieShip(
                  ownedShipId: 10,
                  masterShipId: 1,
                  name: 'fallback-name',
                  fleetId: 1,
                  position: 0,
                  experience: 1200,
                  mvpCount: 1,
                  level: 99,
                  totalSharePercent: 60.0,
                ),
                ProjectedSortieShip(
                  ownedShipId: 20,
                  masterShipId: 2,
                  name: '雪風改二',
                  fleetId: 1,
                  position: 1,
                  experience: 0,
                  unverified: true,
                  retreated: true,
                  level: 98,
                  totalSharePercent: 40.0,
                ),
              ],
            ),
            totals: <ProjectedSortieShip>[],
            totalResourceSpending: ProjectedResourceAmounts(
              fuel: 200,
              ammo: 300,
              steel: 90,
              bauxite: 40,
              buckets: 4,
            ),
            unallocatedResourceSpending: ProjectedResourceAmounts(
              fuel: 25,
              ammo: 15,
            ),
            hasResourceSpendingData: true,
            resourceSpendingIncomplete: true,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('5-4'), findsWidgets);
        // Uses MasterShip name ('矢矧改二乙') over snapshot fallback.
        final expCard = find.byKey(const Key('bottom-sortie-experience-card'));
        expect(
          find.descendant(of: expCard, matching: find.text('矢矧改二乙')),
          findsOneWidget,
        );
        expect(find.text(strings.incomplete), findsOneWidget);
        expect(find.text(strings.uncaptured), findsOneWidget);
        expect(find.textContaining(strings.retreated), findsOneWidget);
        expect(find.textContaining('MVP×1'), findsOneWidget);

        // Total view with trackingEnabled: false -> offHint.
        await tester.tap(find.byKey(const Key('bottom-sortie-exp-mode-total')));
        await tester.pump();
        expect(find.text(strings.offHint), findsOneWidget);
        expect(find.textContaining(strings.off), findsOneWidget);

        // Spending view -> unallocated & incomplete notices + totals.
        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-spending')),
        );
        await tester.pump();
        expect(find.text(strings.unallocatedSpending), findsOneWidget);
        expect(find.text(strings.resourceIncomplete), findsOneWidget);
        expect(find.textContaining('200'), findsWidgets);
        expect(find.textContaining('25'), findsWidgets);

        // 3. Switch to settled practice & test collapsed summary + showLogo/Title false.
        harness.syncSortieExperience(
          const SortieExperienceProjection(
            isActive: false,
            trackingEnabled: true,
            isReady: true,
            totalSorties: 4,
            totalExperience: 6400,
            currentSortie: ProjectedSortieSnapshot(
              mapAreaId: 0,
              mapInfoNo: 0,
              deckId: 1,
              battles: 1,
              incomplete: false,
              isPractice: true,
              ships: <ProjectedSortieShip>[
                ProjectedSortieShip(
                  ownedShipId: 10,
                  masterShipId: 1,
                  name: '矢矧改二乙',
                  fleetId: 1,
                  position: 0,
                  experience: 800,
                  level: 99,
                  totalSharePercent: 100.0,
                ),
              ],
            ),
            totals: <ProjectedSortieShip>[
              ProjectedSortieShip(
                ownedShipId: 10,
                masterShipId: 1,
                name: '矢矧改二乙',
                fleetId: 1,
                position: 0,
                experience: 6400,
                level: 99,
                totalSharePercent: 100.0,
              ),
            ],
            hasResourceSpendingData: false,
          ),
        );
        await tester.tap(
          find.byKey(const Key('bottom-sortie-exp-mode-sortie')),
        );
        await tester.pump();
        expect(find.text(strings.practiceSettled), findsOneWidget);

        await tester.tap(find.byKey(const Key('bottom-sortie-exp-mode-total')));
        await tester.pump();
        expect(find.text('100.0%'), findsOneWidget);

        // Collapse BottomSortieExperienceCard by tapping its DashboardCard collapse icon.
        final cardFinder = find.byKey(
          const Key('bottom-sortie-experience-card'),
        );
        await tester.tap(
          find.descendant(
            of: cardFinder,
            matching: find.byIcon(Icons.keyboard_arrow_up_rounded),
          ),
        );
        await tester.pump();
        expect(find.text(strings.practiceSettled), findsNothing);
        expect(find.text('100.0%'), findsNothing);
        expect(
          tester
              .widget<BottomSortieExperienceCard>(
                find.byType(BottomSortieExperienceCard),
              )
              .collapsed,
          isTrue,
        );
        expect(
          tester.widget<DashboardCard>(cardFinder).collapsedSummary,
          contains('${strings.practiceSettled} · +800 EXP'),
        );

        // 4. Member change resets sortieExperience projection to empty.
        harness.memberId = 200;
        harness.syncAccount(_sortieExpGameState(memberId: 200));
        await tester.pump();
        expect(harness.store.sortieExperience.isReady, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '488x366 compact battle tab renders BottomSortieExperienceCard without overflow',
      (tester) async {
        final harness = BottomComponentWireHarness();
        addTearDown(harness.dispose);
        harness.syncMasterAndAccount(_sortieExpGameState());
        harness.syncSortieExperience(
          const SortieExperienceProjection(
            isActive: true,
            trackingEnabled: true,
            isReady: true,
            totalSorties: 2,
            totalExperience: 3000,
            currentSortie: ProjectedSortieSnapshot(
              mapAreaId: 3,
              mapInfoNo: 2,
              deckId: 1,
              battles: 2,
              incomplete: false,
              isPractice: false,
              ships: <ProjectedSortieShip>[
                ProjectedSortieShip(
                  ownedShipId: 10,
                  masterShipId: 1,
                  name: '矢矧改二乙',
                  fleetId: 1,
                  position: 0,
                  experience: 1500,
                  level: 99,
                  totalSharePercent: 50.0,
                ),
              ],
            ),
            totals: <ProjectedSortieShip>[
              ProjectedSortieShip(
                ownedShipId: 10,
                masterShipId: 1,
                name: '矢矧改二乙',
                fleetId: 1,
                position: 0,
                experience: 3000,
                level: 99,
                totalSharePercent: 50.0,
              ),
            ],
            totalResourceSpending: ProjectedResourceAmounts(fuel: 99, ammo: 88),
            hasResourceSpendingData: true,
          ),
        );

        await tester.binding.setSurfaceSize(const Size(488, 366));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          wrapBottomTestApp(
            BottomWorkspace(
              store: harness.store,
              commandClient: harness.commandClient,
            ),
            const Size(488, 366),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('bottom-tab-battle')));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSortieExperienceCard), findsOneWidget);
        expect(find.textContaining('3-2'), findsWidgets);
      },
    );
  });
}

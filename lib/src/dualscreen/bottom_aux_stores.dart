import '../account/account_session.dart';
import '../development/development_workbench_state_store.dart';
import '../improvement/improvement_dataset.dart';
import '../improvement/improvement_dataset_store.dart';
import '../improvement/improvement_dataset_update_service.dart';
import '../improvement/improvement_favorites_store.dart';
import '../improvement/improvement_planner_controller.dart';
import '../toolbox/exp_calc/exp_calc_models.dart';
import '../toolbox/exp_calc/exp_tracker_store.dart';
import '../toolbox/sortie_map_query/enemy_catalog.dart';
import '../toolbox/sortie_map_query/enemy_catalog_controller.dart';
import '../toolbox/sortie_map_query/enemy_catalog_update_service.dart';
import '../toolbox/sortie_map_query/sortie_map_selection_store.dart';

/// In-memory [SortieMapSelectionStore] for the secondary engine so map browsing
/// never touches SharedPreferences across isolates.
final class InMemorySortieMapSelectionStore implements SortieMapSelectionStore {
  SortieMapSelection? _selection;

  @override
  Future<SortieMapSelection?> load() async => _selection;

  @override
  Future<void> save(SortieMapSelection selection) async {
    _selection = selection;
  }
}

/// Account-scoped in-memory [ExpTrackerStore] for the secondary engine.
final class InMemoryExpTrackerStore implements ExpTrackerStore {
  InMemoryExpTrackerStore({required this.accountSession});

  final AccountSession accountSession;
  final Map<int, List<ExpCalcTrackItem>> _byMember =
      <int, List<ExpCalcTrackItem>>{};

  @override
  Future<List<ExpCalcTrackItem>> loadTrackItems(int memberId) async {
    final scope = accountSession.current;
    if (!scope.isKnown || scope.memberId != memberId) {
      return <ExpCalcTrackItem>[];
    }
    return List<ExpCalcTrackItem>.of(_byMember[memberId] ?? const []);
  }

  @override
  Future<bool> saveTrackItems(
    int memberId,
    List<ExpCalcTrackItem> items,
  ) async {
    final scope = accountSession.current;
    if (!scope.isKnown || scope.memberId != memberId) {
      return false;
    }
    _byMember[memberId] = List<ExpCalcTrackItem>.of(items);
    return true;
  }
}

/// In-memory [DevelopmentWorkbenchStateStore] for the secondary engine.
final class InMemoryDevelopmentWorkbenchStateStore
    implements DevelopmentWorkbenchStateStore {
  DevelopmentWorkbenchState? _state;

  @override
  Future<DevelopmentWorkbenchState?> load() async => _state;

  @override
  Future<void> save(DevelopmentWorkbenchState state) async {
    _state = state;
  }
}

/// In-memory [ImprovementFavoritesStore] for the secondary engine.
final class InMemoryImprovementFavoritesStore
    implements ImprovementFavoritesStore {
  Set<int> _favorites = <int>{};

  @override
  Future<Set<int>> load() async => Set<int>.of(_favorites);

  @override
  Future<void> save(Set<int> equipmentIds) async {
    _favorites = Set<int>.of(equipmentIds);
  }
}

final class _NoOpEnemyCatalogUpdateClient implements EnemyCatalogUpdateClient {
  const _NoOpEnemyCatalogUpdateClient();

  @override
  Future<EnemyCatalogUpdateResult> checkAndUpdate({
    required EnemyCatalogData current,
  }) async {
    return EnemyCatalogUpToDate(current, sourceHost: '');
  }
}

final class _NoOpImprovementUpdateClient implements ImprovementUpdateClient {
  const _NoOpImprovementUpdateClient();

  @override
  Future<ImprovementUpdateResult> checkAndUpdate(
    ImprovementDataset current,
  ) async {
    return const ImprovementUpToDate();
  }
}

Future<EnemyCatalogController?> loadBundledEnemyCatalogController({
  Future<EnemyCatalogData> Function()? loader,
}) async {
  try {
    final data = await (loader ?? EnemyCatalogData.loadAsset)();
    return EnemyCatalogController(
      data: data,
      updater: const _NoOpEnemyCatalogUpdateClient(),
    );
  } catch (_) {
    return null;
  }
}

Future<ImprovementPlannerController?> loadBundledImprovementPlannerController(
  AccountSession accountSession, {
  Future<ImprovementDataset> Function()? loader,
}) async {
  try {
    final dataset =
        await (loader ??
            () => const ImprovementDatasetStore(
              BundledOnlyImprovementDatasetStorage(),
            ).loadBestAvailable())();
    return ImprovementPlannerController(
      dataset: dataset,
      favoritesStore: InMemoryImprovementFavoritesStore(),
      updater: const _NoOpImprovementUpdateClient(),
      accountSession: accountSession,
    );
  } catch (_) {
    return null;
  }
}

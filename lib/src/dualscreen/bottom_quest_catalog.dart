import '../quest/quest_catalog.dart';
import '../quest/quest_catalog_controller.dart';
import '../quest/quest_catalog_dataset.dart';
import '../quest/quest_catalog_update_service.dart';

final class _NoOpQuestCatalogUpdateClient implements QuestCatalogUpdateClient {
  const _NoOpQuestCatalogUpdateClient();

  @override
  Future<QuestCatalogUpdateResult> checkAndUpdate({
    required QuestCatalogDataset current,
  }) async {
    return QuestCatalogUpToDate(current.version, sourceHost: '');
  }
}

final QuestCatalogVersion _emptyQuestCatalogVersion = QuestCatalogVersion(
  committedAt: DateTime.utc(2026, 1, 1),
  commitSha: '0' * 40,
  sha256: '0' * 64,
);

QuestCatalogDataset buildProjectedQuestCatalogDataset(
  List<QuestCatalogEntry> entries,
) {
  return QuestCatalogDataset(
    catalog: QuestCatalog(entries),
    version: _emptyQuestCatalogVersion,
    rawJson: '',
  );
}

QuestCatalogController createReadOnlyQuestCatalogController([
  List<QuestCatalogEntry> initialEntries = const <QuestCatalogEntry>[],
]) {
  return QuestCatalogController(
    dataset: buildProjectedQuestCatalogDataset(initialEntries),
    updater: const _NoOpQuestCatalogUpdateClient(),
  );
}

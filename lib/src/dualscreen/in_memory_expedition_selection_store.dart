// ignore_for_file: prefer_initializing_formals

import '../account/account_session.dart';
import '../expedition/expedition_selection_store.dart';

/// In-memory [ExpeditionSelectionStore] scoped by [AccountSession] so the
/// secondary engine never calls `SharedPreferences`.
final class InMemoryExpeditionSelectionStore
    implements ExpeditionSelectionStore {
  InMemoryExpeditionSelectionStore({AccountSession? accountSession})
    : _accountSession = accountSession;

  final AccountSession? _accountSession;
  final Map<String, int> _selections = <String, int>{};

  String? _key(int fleetId) {
    final session = _accountSession;
    if (session != null) {
      final scope = session.current;
      if (!scope.isKnown) return null;
      return scope.key('expedition.selected_mission.fleet_$fleetId');
    }
    return 'default.fleet_$fleetId';
  }

  @override
  Future<int?> loadMissionId(int fleetId) async {
    final key = _key(fleetId);
    if (key == null) return null;
    return _selections[key];
  }

  @override
  Future<void> saveMissionId(int fleetId, int missionId) async {
    final key = _key(fleetId);
    if (key == null) return;
    _selections[key] = missionId;
  }

  void clear() {
    _selections.clear();
  }
}

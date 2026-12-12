import '../account/account_session.dart';
import '../bridge/captured_api_event.dart';
import '../fleet/timer_mechanics_service.dart';
import '../game_state/game_state.dart';
import '../game_state/game_state_controller.dart';
import '../game_state/game_state_store.dart';

final class _NoOpGameStateStore extends GameStateStore {
  _NoOpGameStateStore();

  @override
  Future<GameState> load() async => GameState.empty;

  @override
  Future<GameState> loadForAccount(int memberId) async => GameState.empty;

  @override
  void save(GameState state) {}

  @override
  Future<void> flush() async {}
}

/// Secondary-engine read-only [GameStateController] holding only projected state.
///
/// Overrides both [state] and [fleetDisplayState] (read by `FleetSummaryCard`),
/// as well as timer anchor getters, while preventing any disk persistence.
final class DisplayOnlyGameStateController extends GameStateController {
  DisplayOnlyGameStateController({
    AccountSession? accountSession,
    GameState initialState = GameState.empty,
  }) : _projectedState = initialState,
       super(
         gameStateStore: _NoOpGameStateStore(),
         accountSession: accountSession ?? AccountSession(),
         timerService: TimerMechanicsService(),
       );

  GameState _projectedState;
  DateTime? _anchorageRepairStartedAt;
  DateTime? _nosakiSparkleStartedAt;
  bool _displayDisposed = false;

  @override
  GameState get state => _projectedState;

  @override
  GameState get fleetDisplayState => _projectedState;

  @override
  DateTime? get anchorageRepairStartedAt => _anchorageRepairStartedAt;

  @override
  DateTime? get nosakiSparkleStartedAt => _nosakiSparkleStartedAt;

  void replaceProjectedState(
    GameState state, {
    DateTime? anchorageRepairStartedAt,
    DateTime? nosakiSparkleStartedAt,
  }) {
    if (_displayDisposed) return;
    _projectedState = state;
    _anchorageRepairStartedAt = anchorageRepairStartedAt;
    _nosakiSparkleStartedAt = nosakiSparkleStartedAt;
    notifyListeners();
  }

  @override
  void accept(CapturedApiEvent event) {
    // Secondary engine never processes raw captured API traffic.
  }

  @override
  void dispose() {
    _displayDisposed = true;
    super.dispose();
  }
}

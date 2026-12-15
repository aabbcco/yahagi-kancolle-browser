// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../battle/battle_controller.dart';
import '../battle/battle_models.dart';
import '../battle/fcd_map_geometry.dart';
import '../battle/sortie_map_progress.dart';
import '../game_state/game_state.dart';
import 'bottom_state_projection.dart';

/// Secondary-engine read-only [BattleDisplaySource] backed by projected state.
final class DisplayOnlyBattleController extends ChangeNotifier
    implements BattleDisplaySource {
  DisplayOnlyBattleController({required GameState Function() gameState})
    : _gameState = gameState;

  final GameState Function() _gameState;

  LiveBattle? _current;
  SortieMapProgress? _sortieMapProgress;
  FcdMapGeometry? _sortieMapGeometry;
  bool _isPredictionConfirmed = true;
  bool _disposed = false;

  @override
  LiveBattle? get current => _current;

  @override
  GameState get gameStateSnapshot => _gameState();

  @override
  SortieMapProgress? get sortieMapProgress => _sortieMapProgress;

  @override
  FcdMapGeometry? get sortieMapGeometry => _sortieMapGeometry;

  @override
  bool get isPredictionConfirmed => _isPredictionConfirmed;

  void replaceProjection(BattleProjection projection) {
    if (_disposed) return;
    _current = projection.liveBattle;
    _sortieMapProgress = projection.sortieMapProgress;
    _sortieMapGeometry = projection.sortieMapGeometry;
    _isPredictionConfirmed = projection.isPredictionConfirmed;
    notifyListeners();
  }

  void notifyGameStateChanged() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

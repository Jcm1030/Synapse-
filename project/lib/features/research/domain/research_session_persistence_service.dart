import '../data/research_checkpoint_repository.dart';
import '../../../shared/models/research_checkpoint_record.dart';

/// Coordinates durable checkpoint saves and safe recovery selection.
///
/// This service does not deserialize Python session internals. It returns the
/// validated checkpoint envelope for the Python runtime to restore later.
class ResearchSessionPersistenceService {
  ResearchSessionPersistenceService({
    ResearchCheckpointRepository? repository,
  }) : _repository = repository ?? ResearchCheckpointRepository();

  final ResearchCheckpointRepository _repository;

  /// Persist a checkpoint emitted by the Python runtime.
  Future<ResearchCheckpointRecord> saveCheckpoint(String checkpointJson) {
    return _repository.save(checkpointJson);
  }

  Future<ResearchCheckpointRecord?> getCheckpoint(String checkpointId) {
    return _repository.getById(checkpointId);
  }

  Future<List<ResearchCheckpointRecord>> listCheckpoints(
    String requestId, {
    int limit = 20,
  }) {
    return _repository.getByRequestId(requestId, limit: limit);
  }

  /// Select the newest checkpoint for recovery.
  ///
  /// When [maxAge] is supplied, stale or future-dated checkpoints are rejected.
  /// The returned JSON must still be passed to Python's from_checkpoint(),
  /// which performs deeper state and phase validation. The caller must then
  /// explicitly resume the restored session.
  Future<ResearchCheckpointRecord?> loadLatestForRecovery(
    String requestId, {
    DateTime? now,
    Duration? maxAge,
  }) async {
    if ((now == null) != (maxAge == null)) {
      throw ArgumentError('Provide both now and maxAge, or neither.');
    }
    if (maxAge != null && maxAge.isNegative) {
      throw ArgumentError.value(maxAge, 'maxAge', 'maxAge cannot be negative.');
    }

    final checkpoints = await _repository.getByRequestId(
      requestId,
      limit: 100,
    );
    if (checkpoints.isEmpty) return null;

    final latest = checkpoints.first;
    if (now != null && maxAge != null) {
      final current = now.toUtc();
      final updated = latest.updatedAt.toUtc();
      if (updated.isAfter(current)) {
        throw StateError('Checkpoint timestamp is in the future.');
      }
      if (current.difference(updated) > maxAge) {
        throw StateError('Latest research checkpoint is stale.');
      }
    }
    return latest;
  }

  Future<bool> deleteCheckpoint(String checkpointId) {
    return _repository.delete(checkpointId);
  }
}
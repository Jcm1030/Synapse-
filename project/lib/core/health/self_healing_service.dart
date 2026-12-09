import 'dart:async';
import 'dart:math';

import 'system_health_repository.dart';

typedef SystemHealthProbe = Future<void> Function();
typedef SafeRecoveryAction = Future<void> Function();

/// Result of inspecting one registered SYNAPSE component.
class ComponentHealthResult {
  const ComponentHealthResult({
    required this.componentId,
    required this.healthy,
    this.message,
    this.incidentId,
    this.recoveryStatus,
  });

  final String componentId;
  final bool healthy;
  final String? message;
  final String? incidentId;
  final String? recoveryStatus;
}

/// Coordinates health checks and explicitly approved, bounded recovery actions.
///
/// It never edits application code, deletes user data, or performs an
/// unregistered repair. Components must opt in to a safe recovery callback.
class SelfHealingService {
  SelfHealingService({SystemHealthRepository? repository})
    : _repository = repository ?? SystemHealthRepository();

  static final SelfHealingService instance = SelfHealingService();

  final SystemHealthRepository _repository;
  final Map<String, _MonitoredComponent> _components = {};
  Timer? _monitorTimer;
  bool _inspectionInProgress = false;
  String? _lastMonitoringError;

  String? get lastMonitoringError => _lastMonitoringError;
  bool get isMonitoring => _monitorTimer?.isActive ?? false;

  /// Starts periodic checks. Intervals shorter than 15 seconds are rejected.
  void startMonitoring({Duration interval = const Duration(minutes: 1)}) {
    if (interval < const Duration(seconds: 15)) {
      throw ArgumentError.value(
        interval,
        'interval',
        'Health monitoring interval must be at least 15 seconds.',
      );
    }
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(interval, (_) => _runScheduledInspection());
  }

  void stopMonitoring() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
  }

  Future<void> _runScheduledInspection() async {
    if (_inspectionInProgress) return;
    _inspectionInProgress = true;
    try {
      await inspectAll();
      _lastMonitoringError = null;
    } catch (error) {
      _lastMonitoringError = error.toString();
    } finally {
      _inspectionInProgress = false;
    }
  }

  final Map<String, DateTime> _lastRecoveryAttempt = {};

  static const Duration _recoveryCooldown = Duration(minutes: 2);

  void registerComponent({
    required String componentId,
    required SystemHealthProbe probe,
    SafeRecoveryAction? safeRecovery,
  }) {
    final id = componentId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(componentId, 'componentId', 'Cannot be empty.');
    }
    _components[id] = _MonitoredComponent(
      probe: probe,
      safeRecovery: safeRecovery,
    );
  }

  void unregisterComponent(String componentId) {
    _components.remove(componentId);
    _lastRecoveryAttempt.remove(componentId);
  }

  List<String> get monitoredComponentIds => List.unmodifiable(_components.keys);

  Future<List<ComponentHealthResult>> inspectAll() async {
    final results = <ComponentHealthResult>[];
    for (final entry in _components.entries) {
      results.add(await _inspect(entry.key, entry.value));
    }
    return List.unmodifiable(results);
  }

  Future<ComponentHealthResult> _inspect(
    String componentId,
    _MonitoredComponent component,
  ) async {
    try {
      await component.probe();
      return ComponentHealthResult(
        componentId: componentId,
        healthy: true,
        recoveryStatus: 'not_required',
      );
    } catch (error) {
      final incidentId = _newIncidentId();
      final message = error.toString();
      var incidentStored = false;
      String? persistenceError;
      try {
        await _repository.recordIncident(
          id: incidentId,
          componentId: componentId,
          severity: 'error',
          code: 'HEALTH_PROBE_FAILED',
          message: message,
        );
        incidentStored = true;
      } catch (error) {
        // A failed database probe must not prevent a safe reconnect attempt.
        persistenceError = error.toString();
      }

      final recovery = component.safeRecovery;
      if (recovery == null) {
        return ComponentHealthResult(
          componentId: componentId,
          healthy: false,
          message: persistenceError == null
              ? message
              : '$message; incident persistence failed: $persistenceError',
          incidentId: incidentStored ? incidentId : null,
          recoveryStatus: 'manual_intervention_required',
        );
      }

      final now = DateTime.now().toUtc();
      final lastAttempt = _lastRecoveryAttempt[componentId];
      if (lastAttempt != null &&
          now.difference(lastAttempt) < _recoveryCooldown) {
        return ComponentHealthResult(
          componentId: componentId,
          healthy: false,
          message: message,
          incidentId: incidentStored ? incidentId : null,
          recoveryStatus: 'cooldown',
        );
      }

      _lastRecoveryAttempt[componentId] = now;
      try {
        await recovery();
        await component.probe();
      } catch (recoveryError) {
        if (incidentStored) {
          await _repository.updateRecovery(
            id: incidentId,
            attempts: 1,
            status: 'recovery_failed: $recoveryError',
          );
        }
        return ComponentHealthResult(
          componentId: componentId,
          healthy: false,
          message: '$message; recovery failed: $recoveryError',
          incidentId: incidentStored ? incidentId : null,
          recoveryStatus: 'recovery_failed',
        );
      }

      if (!incidentStored) {
        try {
          await _repository.recordIncident(
            id: incidentId,
            componentId: componentId,
            severity: 'error',
            code: 'HEALTH_PROBE_FAILED',
            message: message,
            details: {'initial_persistence_error': persistenceError},
          );
          incidentStored = true;
        } catch (error) {
          persistenceError = error.toString();
        }
      }
      if (incidentStored) {
        await _repository.updateRecovery(
          id: incidentId,
          attempts: 1,
          status: 'recovered',
          resolved: true,
        );
      }
      return ComponentHealthResult(
        componentId: componentId,
        healthy: true,
        message: persistenceError == null
            ? message
            : '$message; incident persistence still unavailable: $persistenceError',
        incidentId: incidentStored ? incidentId : null,
        recoveryStatus: 'recovered',
      );
    }
  }

  Future<List<Map<String, Object?>>> recentIncidents({int limit = 100}) =>
      _repository.recentIncidents(limit: limit);

  String _newIncidentId() {
    final now = DateTime.now().toUtc();
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    return 'incident_${now.microsecondsSinceEpoch}_$suffix';
  }
}

class _MonitoredComponent {
  const _MonitoredComponent({required this.probe, required this.safeRecovery});

  final SystemHealthProbe probe;
  final SafeRecoveryAction? safeRecovery;
}

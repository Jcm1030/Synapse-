import 'runtime_gateway.dart';
import 'runtime_status.dart';

/// Owns the available runtime gateways without assuming any engine is installed.
class RuntimeRegistry {
  final Map<String, RuntimeGateway> _gateways = {};

  List<String> get runtimeIds => List.unmodifiable(_gateways.keys);

  Map<String, RuntimeStatus> get statuses => Map.unmodifiable({
        for (final entry in _gateways.entries)
          entry.key: entry.value.status,
      });

  RuntimeGateway? get(String runtimeId) => _gateways[runtimeId];

  void register(RuntimeGateway gateway) {
    final id = gateway.runtimeId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(gateway.runtimeId, 'runtimeId', 'Must not be empty.');
    }
    if (_gateways.containsKey(id)) {
      throw StateError('A runtime with id "$id" is already registered.');
    }
    _gateways[id] = gateway;
  }

  RuntimeGateway? unregister(String runtimeId) => _gateways.remove(runtimeId);

  Future<Map<String, String?>> initializeAll() async {
    final failures = <String, String?>{};
    for (final entry in _gateways.entries) {
      try {
        await entry.value.initialize();
        failures[entry.key] = null;
      } catch (error) {
        failures[entry.key] = error.toString();
      }
    }
    return Map.unmodifiable(failures);
  }

  Future<Map<String, String?>> shutdownAll() async {
    final failures = <String, String?>{};
    for (final entry in _gateways.entries) {
      try {
        await entry.value.shutdown();
        failures[entry.key] = null;
      } catch (error) {
        failures[entry.key] = error.toString();
      }
    }
    return Map.unmodifiable(failures);
  }
}

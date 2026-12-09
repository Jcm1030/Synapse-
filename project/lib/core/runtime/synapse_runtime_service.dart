import 'package:flutter/foundation.dart';

import 'cpp_compute_runtime.dart';
import 'cpp_compute_service.dart';
import 'method_channel_python_runtime_transport.dart';
import 'python_runtime_registration.dart';
import 'runtime_gateway.dart';
import 'runtime_orchestrator.dart';
import 'runtime_registry.dart';
import 'runtime_status.dart';
import 'transported_python_runtime.dart';

/// App-scoped owner of SYNAPSE's registered Python and C++ runtimes.
class SynapseRuntimeService extends ChangeNotifier {
  SynapseRuntimeService._();

  static final SynapseRuntimeService instance = SynapseRuntimeService._();

  final RuntimeRegistry registry = RuntimeRegistry();
  final CppComputeService cppCompute = CppComputeService.instance;

  RuntimeGateway? _cppGateway;

  /// Probes the packaged native C++ library and registers its runtime gateway.
  ///
  /// Availability remains false unless `libsynapse_compute.so` loads cleanly.
  Future<void> initializeCppCompute() async {
    var gateway = registry.get('cpp_compute');
    if (gateway == null) {
      gateway = RuntimeGateway(
        runtime: CppComputeRuntime(service: cppCompute),
      );
      registry.register(gateway);
    }
    _cppGateway = gateway;
    try {
      await gateway.initialize();
    } catch (_) {
      // CppComputeService preserves unavailability reason on failure.
    }
    notifyListeners();
  }

  late final RuntimeOrchestrator orchestrator = RuntimeOrchestrator(
    registry: registry,
    taskRoutes: const {
      'research': 'python_research',
      'research_cycle': 'python_research',
      'cpp_compute': 'cpp_compute',
    },
  );

  RuntimeGateway? _pythonGateway;
  String? _connectionError;
  String _statusMessage = 'Python runtime not connected';
  String _activePythonTransportKind = 'none';
  bool _connecting = false;

  RuntimeGateway? get pythonGateway => _pythonGateway;
  RuntimeGateway? get cppGateway => _cppGateway;
  RuntimeStatus get pythonStatus =>
      _pythonGateway?.status ?? RuntimeStatus.unavailable;
  RuntimeStatus get cppStatus =>
      _cppGateway?.status ?? RuntimeStatus.unavailable;
  String get statusMessage => _statusMessage;
  String? get connectionError => _connectionError;
  String get activePythonTransportKind => _activePythonTransportKind;
  bool get isConnecting => _connecting;
  bool get isReady => pythonStatus == RuntimeStatus.ready;

  /// Probes and initializes the embedded Android MethodChannel Python runtime.
  ///
  /// Fails closed when the native layer reports Python is not packaged.
  Future<bool> initializeEmbeddedPython({
    Duration gatewayTimeout = const Duration(seconds: 35),
  }) async {
    if (_connecting) {
      throw StateError('A runtime connection is already in progress.');
    }
    if (isReady) return true;

    _connecting = true;
    _connectionError = null;
    _statusMessage = 'Probing embedded Python runtime…';
    notifyListeners();

    RuntimeGateway? gateway;
    try {
      if (registry.get('python_research') != null) {
        registry.unregister('python_research');
      }
      final runtime = TransportedPythonRuntime(
        transport: MethodChannelPythonRuntimeTransport(),
      );
      gateway = RuntimeGateway(
        runtime: runtime,
        timeout: gatewayTimeout,
      );
      registry.register(gateway);
      await gateway.initialize();
      _pythonGateway = gateway;
      _activePythonTransportKind = 'method_channel';
      _statusMessage = 'Embedded Python research runtime ready';
      return true;
    } catch (error) {
      if (gateway != null) {
        try {
          await gateway.shutdown();
        } catch (_) {
          // Keep the original initialization error.
        }
        registry.unregister(gateway.runtimeId);
      }
      _pythonGateway = null;
      _activePythonTransportKind = 'none';
      _connectionError = error.toString();
      _statusMessage = 'Python runtime unavailable';
      return false;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> connect({required String token, int port = 8765}) async {
    if (_connecting) {
      throw StateError('A runtime connection is already in progress.');
    }
    if (isReady) return;

    _connecting = true;
    _connectionError = null;
    _statusMessage = 'Connecting to 127.0.0.1:$port…';
    notifyListeners();

    RuntimeGateway? gateway;
    try {
      if (registry.get('python_research') != null) {
        registry.unregister('python_research');
      }
      gateway = registerLoopbackPythonRuntime(
        registry: registry,
        token: token,
        port: port,
      );
      await gateway.initialize();
      _pythonGateway = gateway;
      _activePythonTransportKind = 'loopback_socket';
      _statusMessage = 'Python research runtime ready';
    } catch (error) {
      if (gateway != null) {
        try {
          await gateway.shutdown();
        } catch (_) {
          // Keep the original initialization error.
        }
        registry.unregister(gateway.runtimeId);
      }
      _activePythonTransportKind = 'none';
      _connectionError = error.toString();
      _statusMessage = 'Python runtime unavailable';
      rethrow;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    if (_connecting) throw StateError('Runtime connection is changing state.');
    final gateway = _pythonGateway;
    if (gateway == null) return;

    _connecting = true;
    _statusMessage = 'Disconnecting Python runtime…';
    notifyListeners();
    try {
      await gateway.shutdown();
      registry.unregister(gateway.runtimeId);
      _pythonGateway = null;
      _activePythonTransportKind = 'none';
      _statusMessage = 'Python runtime disconnected';
      _connectionError = null;
    } catch (error) {
      _connectionError = error.toString();
      _statusMessage = 'Python runtime disconnect failed';
      rethrow;
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }
}

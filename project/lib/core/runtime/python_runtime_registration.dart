import 'runtime_gateway.dart';
import 'runtime_registry.dart';
import 'socket_python_runtime_transport.dart';
import 'transported_python_runtime.dart';

/// Registers the optional same-device Python runtime.
///
/// The Python host must already be running in a separate process. This helper
/// only configures the Dart connection; it does not launch or persist secrets.
RuntimeGateway registerLoopbackPythonRuntime({
  required RuntimeRegistry registry,
  required String token,
  int port = 8765,
  Duration gatewayTimeout = const Duration(seconds: 35),
}) {
  final runtime = TransportedPythonRuntime(
    transport: SocketPythonRuntimeTransport(
      token: token,
      port: port,
    ),
  );
  final gateway = RuntimeGateway(
    runtime: runtime,
    timeout: gatewayTimeout,
  );
  registry.register(gateway);
  return gateway;
}

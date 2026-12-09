import 'runtime_message.dart';
import 'runtime_status.dart';

/// Common contract implemented by local Python and native compute runtimes.
abstract interface class SynapseRuntime {
  String get runtimeId;
  RuntimeStatus get status;

  Future<void> initialize();

  /// Executes one bounded operation and returns a protocol response.
  Future<RuntimeResponse> execute(RuntimeRequest request);

  Future<void> shutdown();
}

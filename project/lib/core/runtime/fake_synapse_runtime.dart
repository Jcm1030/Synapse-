import 'runtime_message.dart';
import 'runtime_status.dart';
import 'synapse_runtime.dart';

/// In-process stand-in used to develop orchestration before native runtimes
/// are packaged. It performs deterministic demo operations only.
class FakeSynapseRuntime implements SynapseRuntime {
  FakeSynapseRuntime({this.id = 'fake_runtime'});

  final String id;

  @override
  String get runtimeId => id;

  RuntimeStatus _status = RuntimeStatus.unavailable;

  @override
  RuntimeStatus get status => _status;

  @override
  Future<void> initialize() async {
    _status = RuntimeStatus.starting;
    _status = RuntimeStatus.ready;
  }

  @override
  Future<RuntimeResponse> execute(RuntimeRequest request) async {
    if (_status != RuntimeStatus.ready) {
      return _failure(
        request.requestId,
        'RUNTIME_NOT_READY',
        'The fake runtime is not ready.',
        retryable: true,
      );
    }

    if (request.protocolVersion != synapseRuntimeProtocolVersion) {
      return _failure(
        request.requestId,
        'UNSUPPORTED_PROTOCOL',
        'The request protocol version is not supported.',
      );
    }

    switch (request.operation) {
      case 'health.check':
        return RuntimeResponse(
          requestId: request.requestId,
          success: true,
          result: {
            'runtime_id': runtimeId,
            'status': status.name,
            'implementation': 'fake',
          },
        );

      case 'echo':
        return RuntimeResponse(
          requestId: request.requestId,
          success: true,
          result: {'echo': request.payload},
        );

      case 'math.add':
        final left = request.payload['left'];
        final right = request.payload['right'];
        if (left is! num || right is! num) {
          return _failure(
            request.requestId,
            'INVALID_ARGUMENT',
            'math.add requires numeric left and right values.',
          );
        }
        return RuntimeResponse(
          requestId: request.requestId,
          success: true,
          result: {'value': left + right},
        );

      default:
        return _failure(
          request.requestId,
          'UNKNOWN_OPERATION',
          'The fake runtime does not implement operation: ${request.operation}',
        );
    }
  }

  @override
  Future<void> shutdown() async {
    _status = RuntimeStatus.unavailable;
  }

  RuntimeResponse _failure(
    String requestId,
    String code,
    String message, {
    bool retryable = false,
  }) {
    return RuntimeResponse(
      requestId: requestId,
      success: false,
      error: RuntimeError(
        code: code,
        message: message,
        retryable: retryable,
      ),
    );
  }
}

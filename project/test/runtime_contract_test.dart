import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/core/runtime/fake_synapse_runtime.dart';
import 'package:synapse/core/runtime/runtime_gateway.dart';
import 'package:synapse/core/runtime/runtime_message.dart';
import 'package:synapse/core/runtime/runtime_payload_validator.dart';
import 'package:synapse/core/runtime/runtime_status.dart';
import 'package:synapse/core/runtime/synapse_runtime.dart';

void main() {
  group('RuntimePayloadValidator', () {
    const validator = RuntimePayloadValidator();

    test('accepts a valid versioned request', () {
      final request = RuntimeRequest(
        requestId: 'request-1',
        operation: 'math.add',
        payload: {'left': 2, 'right': 3},
      );

      expect(validator.validateRequest(request), isNull);
    });

    test('rejects unsupported protocol versions', () {
      final request = RuntimeRequest(
        protocolVersion: 99,
        requestId: 'request-2',
        operation: 'health.check',
        payload: const {},
      );

      expect(
        validator.validateRequest(request),
        'Unsupported protocol version.',
      );
    });

    test('rejects cyclic payloads without throwing', () {
      final cyclic = <String, Object?>{};
      cyclic['self'] = cyclic;
      final request = RuntimeRequest(
        requestId: 'request-3',
        operation: 'echo',
        payload: cyclic,
      );

      expect(
        validator.validateRequest(request),
        'Payload contains a cyclic object.',
      );
    });

    test('rejects non-finite numeric values', () {
      final request = RuntimeRequest(
        requestId: 'request-4',
        operation: 'echo',
        payload: {'value': double.infinity},
      );

      expect(
        validator.validateRequest(request),
        'Payload contains a non-finite number.',
      );
    });

    test('rejects responses with inconsistent success and error fields', () {
      final response = RuntimeResponse(
        requestId: 'request-5',
        success: true,
        error: const RuntimeError(code: 'BAD', message: 'Inconsistent'),
      );

      expect(
        validator.validateResponse(response),
        'Response success and error fields are inconsistent.',
      );
    });
  });

  group('RuntimeGateway', () {
    test('refuses execution before the runtime is ready', () async {
      final gateway = RuntimeGateway(runtime: FakeSynapseRuntime());

      final response = await gateway.execute(
        const RuntimeRequest(
          requestId: 'gateway-1',
          operation: 'health.check',
          payload: {},
        ),
      );

      expect(response.success, isFalse);
      expect(response.error?.code, 'RUNTIME_NOT_READY');
      expect(response.error?.retryable, isTrue);
    });

    test('returns a validated response from a ready fake runtime', () async {
      final runtime = FakeSynapseRuntime();
      final gateway = RuntimeGateway(runtime: runtime);
      await gateway.initialize();

      final response = await gateway.execute(
        const RuntimeRequest(
          requestId: 'gateway-2',
          operation: 'math.add',
          payload: {'left': 12, 'right': 30},
        ),
      );

      expect(response.success, isTrue);
      expect(response.requestId, 'gateway-2');
      expect(response.result['value'], 42);
      await gateway.shutdown();
    });

    test('converts runtime timeouts into retryable failures', () async {
      final gateway = RuntimeGateway(
        runtime: _DelayedRuntime(),
        timeout: const Duration(milliseconds: 1),
      );
      await gateway.initialize();

      final response = await gateway.execute(
        const RuntimeRequest(
          requestId: 'gateway-3',
          operation: 'slow.operation',
          payload: {},
        ),
      );

      expect(response.success, isFalse);
      expect(response.error?.code, 'RUNTIME_TIMEOUT');
      expect(response.error?.retryable, isTrue);
    });
  });
}

class _DelayedRuntime implements SynapseRuntime {
  RuntimeStatus _status = RuntimeStatus.unavailable;

  @override
  String get runtimeId => 'delayed_test_runtime';

  @override
  RuntimeStatus get status => _status;

  @override
  Future<void> initialize() async {
    _status = RuntimeStatus.ready;
  }

  @override
  Future<RuntimeResponse> execute(RuntimeRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return RuntimeResponse(
      requestId: request.requestId,
      success: true,
      result: const {'completed': true},
    );
  }

  @override
  Future<void> shutdown() async {
    _status = RuntimeStatus.unavailable;
  }
}

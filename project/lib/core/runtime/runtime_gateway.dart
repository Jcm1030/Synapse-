import 'dart:async';

import 'runtime_message.dart';
import 'runtime_payload_validator.dart';
import 'runtime_status.dart';
import 'synapse_runtime.dart';

/// Validates runtime calls and converts failures into structured responses.
class RuntimeGateway {
  RuntimeGateway({
    required SynapseRuntime runtime,
    this.timeout = const Duration(seconds: 10),
  }) : _runtime = runtime;

  final SynapseRuntime _runtime;
  final Duration timeout;
  final RuntimePayloadValidator _validator =
      const RuntimePayloadValidator();

  RuntimeStatus get status => _runtime.status;
  String get runtimeId => _runtime.runtimeId;

  Future<void> initialize() => _runtime.initialize();

  Future<RuntimeResponse> execute(RuntimeRequest request) async {
    final requestIssue = _validator.validateRequest(request);
    if (requestIssue != null) {
      return _failure(
        request.requestId,
        'INVALID_REQUEST',
        requestIssue,
      );
    }

    if (_runtime.status != RuntimeStatus.ready) {
      return _failure(
        request.requestId,
        'RUNTIME_NOT_READY',
        'Runtime $runtimeId is not ready.',
        retryable: true,
      );
    }

    try {
      final response = await _runtime.execute(request).timeout(timeout);

      if (response.requestId != request.requestId) {
        return _failure(
          request.requestId,
          'REQUEST_ID_MISMATCH',
          'Runtime response did not match the originating request.',
        );
      }

      if (response.protocolVersion != request.protocolVersion) {
        return _failure(
          request.requestId,
          'PROTOCOL_MISMATCH',
          'Runtime response protocol version did not match the request.',
        );
      }

      final responseIssue = _validator.validateResponse(response);
      if (responseIssue != null) {
        return _failure(
          request.requestId,
          'INVALID_RUNTIME_RESPONSE',
          responseIssue,
        );
      }

      return response;
    } on TimeoutException {
      return _failure(
        request.requestId,
        'RUNTIME_TIMEOUT',
        'Runtime $runtimeId exceeded the configured timeout.',
        retryable: true,
      );
    } catch (error) {
      return _failure(
        request.requestId,
        'RUNTIME_EXECUTION_FAILED',
        'Runtime $runtimeId failed: $error',
        retryable: true,
      );
    }
  }

  Future<void> shutdown() => _runtime.shutdown();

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

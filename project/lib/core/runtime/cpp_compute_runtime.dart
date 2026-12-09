import 'cpp_compute_service.dart';
import 'runtime_message.dart';
import 'runtime_status.dart';
import 'synapse_runtime.dart';

/// Adapts [CppComputeService] (Dart FFI) to the common [SynapseRuntime] contract.
///
/// The runtime remains [RuntimeStatus.unavailable] unless the packaged native
/// library (`libsynapse_compute.so`) loads and passes its ABI check.
class CppComputeRuntime implements SynapseRuntime {
  CppComputeRuntime({
    CppComputeService? service,
    this.id = 'cpp_compute',
  }) : _service = service ?? CppComputeService.instance;

  final CppComputeService _service;
  final String id;

  RuntimeStatus _status = RuntimeStatus.unavailable;

  @override
  String get runtimeId => id;

  @override
  RuntimeStatus get status {
    if (_status == RuntimeStatus.ready && !_service.isAvailable) {
      return RuntimeStatus.unavailable;
    }
    return _status;
  }

  @override
  Future<void> initialize() async {
    if (status == RuntimeStatus.ready) return;
    _status = RuntimeStatus.starting;
    await _service.initialize();
    if (!_service.isAvailable) {
      _status = RuntimeStatus.unavailable;
      throw StateError(
        _service.unavailableReason ?? 'C++ computational engine is unavailable.',
      );
    }
    _status = RuntimeStatus.ready;
  }

  @override
  Future<RuntimeResponse> execute(RuntimeRequest request) async {
    if (status != RuntimeStatus.ready) {
      return _failure(
        request.requestId,
        'RUNTIME_NOT_READY',
        _service.unavailableReason ?? 'C++ computational engine is not ready.',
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

    _status = RuntimeStatus.busy;
    try {
      switch (request.operation) {
        case 'health.check':
          return RuntimeResponse(
            requestId: request.requestId,
            success: true,
            result: {
              'runtime_id': runtimeId,
              'status': RuntimeStatus.ready.name,
              'abi_version': _service.abiVersion,
              'implementation': 'cpp_ffi',
            },
          );

        case 'compute.scalar.add':
          {
            final left = _requiredNumber(request.payload, 'left');
            final right = _requiredNumber(request.payload, 'right');
            return RuntimeResponse(
              requestId: request.requestId,
              success: true,
              result: {'value': _service.add(left, right)},
            );
          }

        case 'compute.scalar.multiply':
          {
            final left = _requiredNumber(request.payload, 'left');
            final right = _requiredNumber(request.payload, 'right');
            return RuntimeResponse(
              requestId: request.requestId,
              success: true,
              result: {'value': _service.multiply(left, right)},
            );
          }

        case 'compute.scalar.hypotenuse':
          {
            final x = _requiredNumber(request.payload, 'x');
            final y = _requiredNumber(request.payload, 'y');
            return RuntimeResponse(
              requestId: request.requestId,
              success: true,
              result: {'value': _service.hypotenuse(x, y)},
            );
          }

        case 'compute.vector.stats':
          {
            final values = _requiredDoubleList(request.payload, 'values');
            final stats = _service.vectorStatistics(values);
            return RuntimeResponse(
              requestId: request.requestId,
              success: true,
              result: {
                'count': stats.count,
                'minimum': stats.minimum,
                'maximum': stats.maximum,
                'mean': stats.mean,
                'population_variance': stats.populationVariance,
              },
            );
          }

        case 'compute.vector.dot_product':
          {
            final left = _requiredDoubleList(request.payload, 'left');
            final right = _requiredDoubleList(request.payload, 'right');
            return RuntimeResponse(
              requestId: request.requestId,
              success: true,
              result: {'value': _service.dotProduct(left, right)},
            );
          }

        default:
          return _failure(
            request.requestId,
            'UNKNOWN_OPERATION',
            'C++ runtime does not implement operation: ${request.operation}',
          );
      }
    } on ArgumentError catch (error) {
      return _failure(
        request.requestId,
        'INVALID_ARGUMENT',
        error.message?.toString() ?? error.toString(),
      );
    } on FormatException catch (error) {
      return _failure(
        request.requestId,
        'COMPUTE_VALIDATION_FAILED',
        error.message,
      );
    } on StateError catch (error) {
      return _failure(
        request.requestId,
        'COMPUTE_EXECUTION_FAILED',
        error.message,
        retryable: true,
      );
    } finally {
      _status = _service.isAvailable
          ? RuntimeStatus.ready
          : RuntimeStatus.unavailable;
    }
  }

  @override
  Future<void> shutdown() async {
    _status = RuntimeStatus.unavailable;
  }

  double _requiredNumber(Map<String, Object?> payload, String key) {
    final value = payload[key];
    if (value is! num || !value.isFinite) {
      throw ArgumentError.value(value, key, '$key must be a finite number.');
    }
    return value.toDouble();
  }

  List<double> _requiredDoubleList(Map<String, Object?> payload, String key) {
    final raw = payload[key];
    if (raw is! List) {
      throw ArgumentError.value(raw, key, '$key must be a list of numbers.');
    }
    final result = <double>[];
    for (final item in raw) {
      if (item is! num || !item.isFinite) {
        throw ArgumentError.value(
          item,
          key,
          '$key must contain only finite numbers.',
        );
      }
      result.add(item.toDouble());
    }
    return result;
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

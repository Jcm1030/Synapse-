import 'dart:ffi';
import 'dart:io';

/// Mirrors the C ABI's SynapseVectorStats structure.
final class _SynapseVectorStats extends Struct {
  @UintPtr()
  external int count;

  @Double()
  external double minimum;

  @Double()
  external double maximum;

  @Double()
  external double mean;

  @Double()
  external double populationVariance;
}

/// Immutable result returned by the native vector-statistics operation.
final class CppVectorStatistics {
  const CppVectorStatistics({
    required this.count,
    required this.minimum,
    required this.maximum,
    required this.mean,
    required this.populationVariance,
  });

  final int count;
  final double minimum;
  final double maximum;
  final double mean;
  final double populationVariance;
}

/// Status of the optional native C++ computational engine.
enum CppEngineStatus {
  notInitialized,
  initializing,
  available,
  unavailable,
}

/// Dart FFI adapter for SYNAPSE's packaged C++ computational library.
///
/// This class does not compile or package the native library. Android must
/// include libsynapse_compute.so for the current device ABI before initialize
/// can report the engine as available.
class CppComputeService {
  CppComputeService._();

  static final CppComputeService instance = CppComputeService._();

  static const int expectedAbiVersion = 1;
  static const String androidLibraryName = 'libsynapse_compute.so';
  static const int maximumVectorLength = 1000000;

  CppEngineStatus _status = CppEngineStatus.notInitialized;
  String? _unavailableReason;
  int? _abiVersion;
  Future<void>? _initializationFuture;

  // Keep library handles alive for the full lifetime of the resolved FFI
  // functions. They are assigned only after every required symbol is found.
  DynamicLibrary? _computeLibrary;
  DynamicLibrary? _libcLibrary;

  late final double Function(double, double) _add;
  late final double Function(double, double) _multiply;
  late final double Function(double, double) _hypotenuse;
  late final int Function(Pointer<Double>, int, Pointer<_SynapseVectorStats>)
      _vectorStats;
  late final int Function(
    Pointer<Double>,
    Pointer<Double>,
    int,
    Pointer<Double>,
  )
  _dotProduct;
  late final Pointer<Void> Function(int) _malloc;
  late final void Function(Pointer<Void>) _free;

  CppEngineStatus get status => _status;
  bool get isAvailable => _status == CppEngineStatus.available;
  String? get unavailableReason => _unavailableReason;
  int? get abiVersion => _abiVersion;

  Future<void> initialize() {
    if (_status == CppEngineStatus.available) {
      return Future<void>.value();
    }

    // Multiple callers share one load attempt instead of racing through
    // DynamicLibrary.open and the late-final FFI bindings.
    final pending = _initializationFuture;
    if (pending != null) return pending;

    _status = CppEngineStatus.initializing;
    _unavailableReason = null;
    final attempt = _initializeOnce();
    _initializationFuture = attempt;
    return attempt.whenComplete(() {
      if (identical(_initializationFuture, attempt)) {
        _initializationFuture = null;
      }
    });
  }

  Future<void> _initializeOnce() async {
    if (!Platform.isAndroid) {
      _markUnavailable('The native C++ library is currently Android-only.');
      return;
    }

    try {
      final library = DynamicLibrary.open(androidLibraryName);
      final getAbiVersion = library
          .lookupFunction<Int32 Function(), int Function()>(
            'synapse_compute_abi_version',
          );
      final version = getAbiVersion();
      if (version != expectedAbiVersion) {
        _markUnavailable(
          'C++ ABI mismatch: expected $expectedAbiVersion, received $version.',
        );
        return;
      }

      // Resolve every symbol into local variables first. If any lookup fails,
      // a later initialize() call can retry without partially initialized
      // late-final fields.
      final libc = DynamicLibrary.open('libc.so');
      final mallocFunction = libc.lookupFunction<
        Pointer<Void> Function(UintPtr),
        Pointer<Void> Function(int)
      >('malloc');
      final freeFunction = libc.lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('free');
      final addFunction = library.lookupFunction<
        Double Function(Double, Double),
        double Function(double, double)
      >('synapse_add');
      final multiplyFunction = library.lookupFunction<
        Double Function(Double, Double),
        double Function(double, double)
      >('synapse_multiply');
      final hypotenuseFunction = library.lookupFunction<
        Double Function(Double, Double),
        double Function(double, double)
      >('synapse_hypotenuse');
      final vectorStatsFunction = library.lookupFunction<
        Int32 Function(
          Pointer<Double>,
          UintPtr,
          Pointer<_SynapseVectorStats>,
        ),
        int Function(Pointer<Double>, int, Pointer<_SynapseVectorStats>)
      >('synapse_vector_stats');
      final dotProductFunction = library.lookupFunction<
        Int32 Function(
          Pointer<Double>,
          Pointer<Double>,
          UintPtr,
          Pointer<Double>,
        ),
        int Function(Pointer<Double>, Pointer<Double>, int, Pointer<Double>)
      >('synapse_dot_product');

      _malloc = mallocFunction;
      _free = freeFunction;
      _add = addFunction;
      _multiply = multiplyFunction;
      _hypotenuse = hypotenuseFunction;
      _vectorStats = vectorStatsFunction;
      _dotProduct = dotProductFunction;
      _computeLibrary = library;
      _libcLibrary = libc;
      _abiVersion = version;
      _unavailableReason = null;
      _status = CppEngineStatus.available;
    } catch (error) {
      _markUnavailable('Native C++ library could not be loaded: $error');
    }
  }

  double add(double left, double right) => _execute(() => _add(left, right));

  double multiply(double left, double right) =>
      _execute(() => _multiply(left, right));

  double hypotenuse(double x, double y) => _execute(() => _hypotenuse(x, y));

  CppVectorStatistics vectorStatistics(List<double> values) {
    _requireAvailable();
    _validateVector(values, 'values');
    Pointer<Double>? input;
    Pointer<_SynapseVectorStats>? output;
    try {
      input = _allocateDoubles(values.length);
      output = _allocateStruct<_SynapseVectorStats>();
      input.asTypedList(values.length).setAll(0, values);
      final status = _vectorStats(input, values.length, output);
      _checkNativeStatus(status, 'vector statistics');
      final result = output.ref;
      if (result.count != values.length ||
          !result.minimum.isFinite ||
          !result.maximum.isFinite ||
          !result.mean.isFinite ||
          !result.populationVariance.isFinite ||
          result.populationVariance < 0 ||
          result.minimum > result.maximum) {
        throw const FormatException(
          'C++ engine returned invalid vector-statistics output.',
        );
      }
      return CppVectorStatistics(
        count: result.count,
        minimum: result.minimum,
        maximum: result.maximum,
        mean: result.mean,
        populationVariance: result.populationVariance,
      );
    } finally {
      if (input != null) _free(input.cast<Void>());
      if (output != null) _free(output.cast<Void>());
    }
  }

  double dotProduct(List<double> left, List<double> right) {
    _requireAvailable();
    _validateVector(left, 'left');
    _validateVector(right, 'right');
    if (left.length != right.length) {
      throw ArgumentError('left and right vectors must have equal lengths.');
    }

    Pointer<Double>? leftPointer;
    Pointer<Double>? rightPointer;
    Pointer<Double>? output;
    try {
      leftPointer = _allocateDoubles(left.length);
      rightPointer = _allocateDoubles(right.length);
      output = _allocateDoubles(1);
      leftPointer.asTypedList(left.length).setAll(0, left);
      rightPointer.asTypedList(right.length).setAll(0, right);
      final status = _dotProduct(
        leftPointer,
        rightPointer,
        left.length,
        output,
      );
      _checkNativeStatus(status, 'dot product');
      final result = output.value;
      if (!result.isFinite) {
        throw const FormatException(
          'C++ engine returned a non-finite dot-product result.',
        );
      }
      return result;
    } finally {
      if (leftPointer != null) _free(leftPointer.cast<Void>());
      if (rightPointer != null) _free(rightPointer.cast<Void>());
      if (output != null) _free(output.cast<Void>());
    }
  }

  double _execute(double Function() operation) {
    _requireAvailable();
    final result = operation();
    if (!result.isFinite) {
      throw const FormatException(
        'C++ engine rejected non-finite input or detected numeric overflow.',
      );
    }
    return result;
  }

  void _requireAvailable() {
    if (!isAvailable ||
        _computeLibrary == null ||
        _libcLibrary == null) {
      throw StateError(
        'C++ engine is unavailable: '
        '${_unavailableReason ?? 'not initialized or library handles missing'}',
      );
    }
  }

  void _validateVector(List<double> values, String name) {
    if (values.isEmpty) {
      throw ArgumentError('$name must not be empty.');
    }
    if (values.length > maximumVectorLength) {
      throw ArgumentError(
        '$name exceeds the maximum length of $maximumVectorLength.',
      );
    }
    if (values.any((value) => !value.isFinite)) {
      throw ArgumentError('$name must contain only finite numbers.');
    }
  }

  Pointer<Double> _allocateDoubles(int count) {
    if (count <= 0 || count > maximumVectorLength) {
      throw ArgumentError.value(count, 'count', 'Native buffer size is invalid.');
    }
    final byteLength = sizeOf<Double>() * count;
    final pointer = _malloc(byteLength).cast<Double>();
    if (pointer.address == 0) {
      throw StateError(
        'Unable to allocate native numerical buffer ($byteLength bytes).',
      );
    }
    return pointer;
  }

  Pointer<T> _allocateStruct<T extends Struct>() {
    final byteLength = sizeOf<T>();
    final pointer = _malloc(byteLength).cast<T>();
    if (pointer.address == 0) {
      throw StateError(
        'Unable to allocate native result structure ($byteLength bytes).',
      );
    }
    return pointer;
  }

  void _checkNativeStatus(int status, String operation) {
    if (status == 0) return;
    final description = switch (status) {
      1 => 'invalid native argument',
      2 => 'non-finite input',
      3 => 'numeric overflow',
      _ => 'unknown native status $status',
    };
    throw FormatException('C++ $operation failed: $description.');
  }

  void _markUnavailable(String reason) {
    _status = CppEngineStatus.unavailable;
    _unavailableReason = reason;
    _abiVersion = null;
    _computeLibrary = null;
    _libcLibrary = null;
  }
}

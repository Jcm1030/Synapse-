enum PythonObjectMethodResolution {
  resolvedMethod,
  unresolvedMethod,
  unknownReceiver,
}

class PythonObjectBinding {
  const PythonObjectBinding({
    required this.variableName,
    required this.classQualifiedName,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.confidence,
  });

  final String variableName;
  final String classQualifiedName;
  final String moduleName;
  final String path;
  final int line;
  final double confidence;
}

class PythonObjectMethodCall {
  const PythonObjectMethodCall({
    required this.receiver,
    required this.methodName,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.resolution,
    this.classQualifiedName,
    this.targetQualifiedName,
    this.confidence = 0.0,
  });

  final String receiver;
  final String methodName;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final PythonObjectMethodResolution resolution;
  final String? classQualifiedName;
  final String? targetQualifiedName;
  final double confidence;
}

class PythonObjectFlowAnalysis {
  PythonObjectFlowAnalysis({
    required this.bindings,
    required this.methodCalls,
  });

  final List<PythonObjectBinding> bindings;
  final List<PythonObjectMethodCall> methodCalls;

  int get resolvedMethodCallCount => methodCalls
      .where((call) =>
          call.resolution == PythonObjectMethodResolution.resolvedMethod)
      .length;

  int get unresolvedMethodCallCount => methodCalls
      .where((call) =>
          call.resolution == PythonObjectMethodResolution.unresolvedMethod)
      .length;

  int get unknownReceiverCallCount => methodCalls
      .where((call) =>
          call.resolution == PythonObjectMethodResolution.unknownReceiver)
      .length;
}

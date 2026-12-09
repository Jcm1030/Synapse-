/// A persistent unit of work managed by the SYNAPSE cognitive system.
class ResearchTask {
  const ResearchTask({
    required this.id,
    required this.title,
    required this.description,
    required this.taskType,
    required this.status,
    required this.priority,
    required this.parentTaskId,
    required this.createdAt,
    required this.updatedAt,
    this.scheduledAt,
    this.startedAt,
    this.completedAt,
    this.failureReason,
    this.resultJson,
    required this.attemptCount,
    required this.maxAttempts,
  });

  static const String statusQueued = 'queued';
  static const String statusRunning = 'running';
  static const String statusCompleted = 'completed';
  static const String statusFailed = 'failed';
  static const String statusCancelled = 'cancelled';

  final String id;
  final String title;
  final String description;
  final String taskType;
  final String status;
  final int priority;
  final String? parentTaskId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? scheduledAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? failureReason;
  final String? resultJson;
  final int attemptCount;
  final int maxAttempts;

  factory ResearchTask.fromMap(Map<String, Object?> map) {
    DateTime? parseDate(Object? value) =>
        value == null ? null : DateTime.parse(value as String);

    return ResearchTask(
      id: map['id'] as String,
      title: map['title'] as String,
      description: map['description'] as String,
      taskType: map['task_type'] as String,
      status: map['status'] as String,
      priority: map['priority'] as int,
      parentTaskId: map['parent_task_id'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      scheduledAt: parseDate(map['scheduled_at']),
      startedAt: parseDate(map['started_at']),
      completedAt: parseDate(map['completed_at']),
      failureReason: map['failure_reason'] as String?,
      resultJson: map['result_json'] as String?,
      attemptCount: map['attempt_count'] as int,
      maxAttempts: map['max_attempts'] as int,
    );
  }

  Map<String, Object?> toMap() {
    String? encodeDate(DateTime? value) => value?.toIso8601String();

    return {
      'id': id,
      'title': title,
      'description': description,
      'task_type': taskType,
      'status': status,
      'priority': priority,
      'parent_task_id': parentTaskId,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'scheduled_at': encodeDate(scheduledAt),
      'started_at': encodeDate(startedAt),
      'completed_at': encodeDate(completedAt),
      'failure_reason': failureReason,
      'result_json': resultJson,
      'attempt_count': attemptCount,
      'max_attempts': maxAttempts,
    };
  }
}

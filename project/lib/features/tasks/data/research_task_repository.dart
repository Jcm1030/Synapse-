import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/research_task.dart';

/// Persistent task lifecycle operations for the SYNAPSE cognitive system.
class ResearchTaskRepository {
  ResearchTaskRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  /// Creates a queued task. Lower priority numbers run first (1 is highest).
  Future<ResearchTask> create({
    required String title,
    String description = '',
    String taskType = 'research',
    int priority = 3,
    String? parentTaskId,
    DateTime? scheduledAt,
    int maxAttempts = 3,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Title cannot be empty.');
    }
    if (priority < 1 || priority > 5) {
      throw ArgumentError.value(priority, 'priority', 'Priority must be 1–5.');
    }
    if (maxAttempts < 1) {
      throw ArgumentError.value(
        maxAttempts,
        'maxAttempts',
        'Maximum attempts must be at least 1.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = 'task_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final task = ResearchTask(
      id: id,
      title: cleanTitle,
      description: description.trim(),
      taskType: taskType.trim().isEmpty ? 'research' : taskType.trim(),
      status: ResearchTask.statusQueued,
      priority: priority,
      parentTaskId: parentTaskId,
      createdAt: now,
      updatedAt: now,
      scheduledAt: scheduledAt?.toUtc(),
      attemptCount: 0,
      maxAttempts: maxAttempts,
    );

    final db = await _database.database;
    if (parentTaskId != null) {
      final parent = await db.query(
        'research_tasks',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [parentTaskId],
        limit: 1,
      );
      if (parent.isEmpty) {
        throw ArgumentError.value(
          parentTaskId,
          'parentTaskId',
          'Parent task does not exist.',
        );
      }
    }
    await db.insert('research_tasks', task.toMap());
    return task;
  }

  Future<ResearchTask?> getById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'research_tasks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ResearchTask.fromMap(rows.first);
  }

  Future<List<ResearchTask>> getAll({
    String? status,
    int limit = 100,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'research_tasks',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status],
      orderBy: 'priority ASC, created_at ASC',
      limit: limit < 1 ? 1 : limit,
    );
    return rows.map(ResearchTask.fromMap).toList();
  }

  /// Atomically claims the highest-priority ready task for an optional
  /// set of supported task types.
  Future<ResearchTask?> claimNext({List<String>? taskTypes}) async {
    if (taskTypes != null && taskTypes.isEmpty) return null;

    final db = await _database.database;
    return db.transaction((txn) async {
      final now = DateTime.now().toUtc();
      final where = StringBuffer(
        "status = ? AND (scheduled_at IS NULL OR scheduled_at <= ?)",
      );
      final whereArgs = <Object?>[
        ResearchTask.statusQueued,
        now.toIso8601String(),
      ];
      if (taskTypes != null) {
        where.write(' AND task_type IN (${List.filled(taskTypes.length, '?').join(', ')})');
        whereArgs.addAll(taskTypes);
      }
      final rows = await txn.query(
        'research_tasks',
        where: where.toString(),
        whereArgs: whereArgs,
        orderBy: 'priority ASC, created_at ASC',
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final task = ResearchTask.fromMap(rows.first);
      final updated = ResearchTask(
        id: task.id,
        title: task.title,
        description: task.description,
        taskType: task.taskType,
        status: ResearchTask.statusRunning,
        priority: task.priority,
        parentTaskId: task.parentTaskId,
        createdAt: task.createdAt,
        updatedAt: now,
        scheduledAt: task.scheduledAt,
        startedAt: task.startedAt ?? now,
        completedAt: null,
        failureReason: null,
        resultJson: null,
        attemptCount: task.attemptCount + 1,
        maxAttempts: task.maxAttempts,
      );
      await txn.update(
        'research_tasks',
        updated.toMap(),
        where: 'id = ? AND status = ?',
        whereArgs: [task.id, ResearchTask.statusQueued],
      );
      return updated;
    });
  }

  Future<void> storeResult(String id, String resultJson) async {
    final db = await _database.database;
    final changed = await db.update(
      'research_tasks',
      {
        'result_json': resultJson,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, ResearchTask.statusRunning],
    );
    if (changed == 0) {
      throw StateError('Only a running task can store a result: $id');
    }
  }

  Future<void> complete(String id) async {
    await _transition(
      id,
      fromStatus: ResearchTask.statusRunning,
      toStatus: ResearchTask.statusCompleted,
      completedAt: DateTime.now().toUtc(),
      failureReason: null,
    );
  }

  /// Records a failure and requeues while attempts remain.
  Future<ResearchTask> recordFailure(String id, String reason) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'Failure reason is required.');
    }

    final db = await _database.database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'research_tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Research task not found: $id');
      }
      final task = ResearchTask.fromMap(rows.first);
      if (task.status != ResearchTask.statusRunning) {
        throw StateError('Only running tasks can record a failure.');
      }
      final now = DateTime.now().toUtc();
      final canRetry = task.attemptCount < task.maxAttempts;
      final updated = ResearchTask(
        id: task.id,
        title: task.title,
        description: task.description,
        taskType: task.taskType,
        status: canRetry ? ResearchTask.statusQueued : ResearchTask.statusFailed,
        priority: task.priority,
        parentTaskId: task.parentTaskId,
        createdAt: task.createdAt,
        updatedAt: now,
        scheduledAt: null,
        startedAt: task.startedAt,
        completedAt: canRetry ? null : now,
        failureReason: cleanReason,
        resultJson: null,
        attemptCount: task.attemptCount,
        maxAttempts: task.maxAttempts,
      );
      await txn.update(
        'research_tasks',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      return updated;
    });
  }

  Future<void> cancel(String id) async {
    final db = await _database.database;
    final changed = await db.update(
      'research_tasks',
      {
        'status': ResearchTask.statusCancelled,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND status IN (?, ?)',
      whereArgs: [
        id,
        ResearchTask.statusQueued,
        ResearchTask.statusRunning,
      ],
    );
    if (changed == 0) {
      throw StateError('Task not found or cannot be cancelled: $id');
    }
  }

  Future<void> _transition(
    String id, {
    required String fromStatus,
    required String toStatus,
    DateTime? completedAt,
    String? failureReason,
  }) async {
    final now = DateTime.now().toUtc();
    final db = await _database.database;
    final changed = await db.update(
      'research_tasks',
      {
        'status': toStatus,
        'updated_at': now.toIso8601String(),
        'completed_at': completedAt?.toIso8601String(),
        'failure_reason': failureReason,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [id, fromStatus],
    );
    if (changed == 0) {
      throw StateError('Task not found or invalid task state: $id');
    }
  }

  /// Transitions tasks left in `running` after an interrupted run back to
  /// `queued` (when attempts remain) or `failed`. Returns recovered count.
  Future<int> recoverInterruptedTasks() async {
    final db = await _database.database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'research_tasks',
        where: 'status = ?',
        whereArgs: [ResearchTask.statusRunning],
      );
      if (rows.isEmpty) return 0;

      final now = DateTime.now().toUtc();
      var recovered = 0;
      for (final row in rows) {
        final task = ResearchTask.fromMap(row);
        final canRetry = task.attemptCount < task.maxAttempts;
        final updated = ResearchTask(
          id: task.id,
          title: task.title,
          description: task.description,
          taskType: task.taskType,
          status: canRetry ? ResearchTask.statusQueued : ResearchTask.statusFailed,
          priority: task.priority,
          parentTaskId: task.parentTaskId,
          createdAt: task.createdAt,
          updatedAt: now,
          scheduledAt: null,
          startedAt: task.startedAt,
          completedAt: canRetry ? null : now,
          failureReason: canRetry
              ? 'Interrupted before completion; requeued for recovery.'
              : 'Interrupted at maximum attempt count.',
          resultJson: null,
          attemptCount: task.attemptCount,
          maxAttempts: task.maxAttempts,
        );
        final changed = await txn.update(
          'research_tasks',
          updated.toMap(),
          where: 'id = ? AND status = ?',
          whereArgs: [task.id, ResearchTask.statusRunning],
        );
        if (changed > 0) recovered++;
      }
      return recovered;
    });
  }

  Future<int> count({String? status}) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      status == null
          ? 'SELECT COUNT(*) AS total FROM research_tasks'
          : 'SELECT COUNT(*) AS total FROM research_tasks WHERE status = ?',
      status == null ? null : [status],
    );
    return (rows.first['total'] as int?) ?? 0;
  }
}

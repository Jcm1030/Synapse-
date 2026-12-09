import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/memory_record.dart';

/// Persistence boundary for general/episodic memory records.
class MemoryRepository {
  MemoryRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int maximumRecordsPerQuery = 500;
  final SynapseDatabase _database;

  Future<MemoryRecord> create({
    String category = 'general',
    required String content,
    String source = 'local',
  }) async {
    final cleanCategory = category.trim().toLowerCase();
    final cleanContent = content.trim();
    final cleanSource = source.trim();
    if (cleanCategory.isEmpty || cleanCategory.length > 64) {
      throw ArgumentError.value(
        category,
        'category',
        'Category must be 1–64 characters.',
      );
    }
    if (cleanContent.isEmpty || cleanContent.length > 16000) {
      throw ArgumentError.value(
        content,
        'content',
        'Content must be 1–16000 characters.',
      );
    }
    if (cleanSource.isEmpty || cleanSource.length > 256) {
      throw ArgumentError.value(
        source,
        'source',
        'Source must be 1–256 characters.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = 'mem_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final record = MemoryRecord(
      id: id,
      category: cleanCategory,
      content: cleanContent,
      source: cleanSource,
      createdAt: now,
    );

    final db = await _database.database;
    await db.insert('memory_records', record.toMap());
    return record;
  }

  Future<MemoryRecord?> getById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'memory_records',
      where: 'id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : MemoryRecord.fromMap(rows.first);
  }

  Future<List<MemoryRecord>> getAll({
    String? category,
    int limit = 100,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'memory_records',
      where: category == null ? null : 'category = ?',
      whereArgs: category == null ? null : [category.trim().toLowerCase()],
      orderBy: 'created_at DESC, id ASC',
      limit: limit.clamp(1, maximumRecordsPerQuery).toInt(),
    );
    return rows.map(MemoryRecord.fromMap).toList(growable: false);
  }

  Future<List<MemoryRecord>> search(String query, {int limit = 100}) async {
    final clean = query.trim();
    if (clean.isEmpty) return getAll(limit: limit);
    final db = await _database.database;
    final rows = await db.query(
      'memory_records',
      where: 'content LIKE ? OR category LIKE ?',
      whereArgs: ['%$clean%', '%$clean%'],
      orderBy: 'created_at DESC, id ASC',
      limit: limit.clamp(1, maximumRecordsPerQuery).toInt(),
    );
    return rows.map(MemoryRecord.fromMap).toList(growable: false);
  }

  Future<void> delete(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return;
    final db = await _database.database;
    await db.delete('memory_records', where: 'id = ?', whereArgs: [clean]);
  }

  Future<int> count({String? category}) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      category == null
          ? 'SELECT COUNT(*) AS total FROM memory_records'
          : 'SELECT COUNT(*) AS total FROM memory_records WHERE category = ?',
      category == null ? null : [category.trim().toLowerCase()],
    );
    return (rows.first['total'] as int?) ?? 0;
  }
}

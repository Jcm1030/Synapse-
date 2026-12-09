import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/self_model_record.dart';

/// Stores and retrieves SYNAPSE's explicit self-knowledge.
class SelfModelRepository {
  SelfModelRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  static const Set<String> categories = {
    'identity',
    'capability',
    'limitation',
    'objective',
    'architecture',
    'health',
  };

  Future<SelfModelRecord> create({
    required String category,
    required String content,
    double confidence = 0.5,
    String verificationStatus = 'unverified',
    String source = 'self_observation',
  }) async {
    final cleanCategory = category.trim().toLowerCase();
    final cleanContent = content.trim();
    if (!categories.contains(cleanCategory)) {
      throw ArgumentError.value(category, 'category', 'Unsupported self-model category.');
    }
    if (cleanContent.isEmpty) {
      throw ArgumentError.value(content, 'content', 'Content cannot be empty.');
    }
    if (!confidence.isFinite || confidence < 0 || confidence > 1) {
      throw ArgumentError.value(confidence, 'confidence', 'Confidence must be between 0 and 1.');
    }

    final now = DateTime.now().toUtc();
    final id = 'self_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final record = SelfModelRecord(
      id: id,
      category: cleanCategory,
      content: cleanContent,
      confidence: confidence,
      verificationStatus: verificationStatus.trim().isEmpty
          ? 'unverified'
          : verificationStatus.trim(),
      source: source.trim().isEmpty ? 'self_observation' : source.trim(),
      createdAt: now,
      updatedAt: now,
    );
    final db = await _database.database;
    await db.insert('self_model_records', record.toMap());
    return record;
  }

  Future<SelfModelRecord?> getById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'self_model_records',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : SelfModelRecord.fromMap(rows.first);
  }

  Future<List<SelfModelRecord>> getAll({
    String? category,
    int limit = 200,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'self_model_records',
      where: category == null ? null : 'category = ?',
      whereArgs: category == null ? null : [category.trim().toLowerCase()],
      orderBy: 'updated_at DESC',
      limit: limit < 1 ? 1 : limit,
    );
    return rows.map(SelfModelRecord.fromMap).toList();
  }

  Future<List<SelfModelRecord>> search(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return getAll();
    final db = await _database.database;
    final rows = await db.query(
      'self_model_records',
      where: 'content LIKE ? OR category LIKE ?',
      whereArgs: ['%$cleanQuery%', '%$cleanQuery%'],
      orderBy: 'updated_at DESC',
    );
    return rows.map(SelfModelRecord.fromMap).toList();
  }

  Future<void> update(SelfModelRecord record) async {
    final category = record.category.trim().toLowerCase();
    final content = record.content.trim();
    if (!categories.contains(category)) {
      throw ArgumentError.value(record.category, 'category', 'Unsupported self-model category.');
    }
    if (content.isEmpty) {
      throw ArgumentError.value(record.content, 'content', 'Content cannot be empty.');
    }
    if (!record.confidence.isFinite ||
        record.confidence < 0 ||
        record.confidence > 1) {
      throw ArgumentError.value(record.confidence, 'confidence', 'Confidence must be between 0 and 1.');
    }

    final updated = SelfModelRecord(
      id: record.id,
      category: category,
      content: content,
      confidence: record.confidence,
      verificationStatus: record.verificationStatus,
      source: record.source,
      createdAt: record.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    final db = await _database.database;
    final changed = await db.update(
      'self_model_records',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
    if (changed == 0) throw StateError('Self-model record not found: ${record.id}');
  }

  Future<void> delete(String id) async {
    final db = await _database.database;
    await db.delete(
      'self_model_records',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> count({String? category}) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      category == null
          ? 'SELECT COUNT(*) AS total FROM self_model_records'
          : 'SELECT COUNT(*) AS total FROM self_model_records WHERE category = ?',
      category == null ? null : [category.trim().toLowerCase()],
    );
    return (rows.first['total'] as int?) ?? 0;
  }
}

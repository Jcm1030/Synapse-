import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/knowledge_node.dart';

/// CRUD operations for SYNAPSE knowledge nodes.
class KnowledgeRepository {
  KnowledgeRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<KnowledgeNode> create({
    required String title,
    String content = '',
    String nodeType = 'concept',
    String verificationStatus = 'unverified',
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Title cannot be empty.');
    }

    if (verificationStatus != 'unverified' &&
        verificationStatus != 'proposed') {
      throw ArgumentError(
        'New knowledge claims must begin as unverified/proposed. Use KnowledgeClaimReviewRepository for later status changes.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = 'kn_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';

    final node = KnowledgeNode(
      id: id,
      title: cleanTitle,
      content: content.trim(),
      nodeType: nodeType,
      verificationStatus: verificationStatus,
      createdAt: now,
      updatedAt: now,
    );

    final db = await _database.database;
    await db.insert('knowledge_nodes', node.toMap());
    return node;
  }

  Future<KnowledgeNode?> getById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_nodes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (rows.isEmpty) return null;
    return KnowledgeNode.fromMap(rows.first);
  }

  Future<List<KnowledgeNode>> getAll({int limit = 100}) async {
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_nodes',
      orderBy: 'updated_at DESC',
      limit: limit < 1 ? 1 : limit,
    );
    return rows.map(KnowledgeNode.fromMap).toList();
  }

  Future<List<KnowledgeNode>> search(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return getAll();

    final db = await _database.database;
    final rows = await db.query(
      'knowledge_nodes',
      where: 'title LIKE ? OR content LIKE ?',
      whereArgs: ['%$cleanQuery%', '%$cleanQuery%'],
      orderBy: 'updated_at DESC',
    );
    return rows.map(KnowledgeNode.fromMap).toList();
  }

  Future<void> update(KnowledgeNode node) async {
    final db = await _database.database;
    final currentRows = await db.query(
      'knowledge_nodes',
      columns: ['verification_status'],
      where: 'id = ?',
      whereArgs: [node.id],
      limit: 1,
    );
    if (currentRows.isEmpty) {
      throw StateError('Knowledge claim does not exist: ${node.id}');
    }
    final currentStatus = currentRows.first['verification_status'] as String;
    if (node.verificationStatus != currentStatus) {
      throw StateError(
        'Claim status can only change through KnowledgeClaimReviewRepository.',
      );
    }
    final updated = KnowledgeNode(
      id: node.id,
      title: node.title.trim(),
      content: node.content.trim(),
      nodeType: node.nodeType,
      verificationStatus: currentStatus,
      createdAt: node.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );

    await db.update(
      'knowledge_nodes',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [node.id],
    );
  }

  Future<void> delete(String id) async {
    final db = await _database.database;
    await db.delete(
      'knowledge_nodes',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> count() async {
    final db = await _database.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM knowledge_nodes',
    );
    return SqfliteCount.read(result);
  }
}

/// Small helper to keep the repository independent of database internals.
class SqfliteCount {
  static int read(List<Map<String, Object?>> rows) {
    return (rows.first['total'] as int?) ?? 0;
  }
}

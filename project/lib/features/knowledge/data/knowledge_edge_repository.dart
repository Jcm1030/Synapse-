import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/knowledge_edge.dart';

/// Persistence boundary for explicit relationships in the knowledge graph.
///
/// The repository verifies both endpoints and prevents duplicate directed
/// relationships of the same type. It does not infer relationships itself.
class KnowledgeEdgeRepository {
  KnowledgeEdgeRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<KnowledgeEdge> create({
    required String sourceNodeId,
    required String targetNodeId,
    required String relationType,
    double confidence = 0.5,
  }) async {
    final source = sourceNodeId.trim();
    final target = targetNodeId.trim();
    final relation = relationType.trim();

    if (source.isEmpty || source.length > 128) {
      throw ArgumentError.value(sourceNodeId, 'sourceNodeId');
    }
    if (target.isEmpty || target.length > 128) {
      throw ArgumentError.value(targetNodeId, 'targetNodeId');
    }
    if (source == target) {
      throw ArgumentError('A knowledge edge cannot connect a node to itself.');
    }
    if (relation.isEmpty || relation.length > 128) {
      throw ArgumentError.value(relationType, 'relationType');
    }
    if (!confidence.isFinite || confidence < 0 || confidence > 1) {
      throw ArgumentError.value(
        confidence,
        'confidence',
        'Confidence must be finite and between 0 and 1.',
      );
    }

    final now = DateTime.now().toUtc();
    final edge = KnowledgeEdge(
      id: 'ke_${now.microsecondsSinceEpoch}_'
          '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
      sourceNodeId: source,
      targetNodeId: target,
      relationType: relation,
      confidence: confidence,
      createdAt: now,
    );

    final db = await _database.database;
    await db.transaction((txn) async {
      final endpoints = await txn.query(
        'knowledge_nodes',
        columns: ['id'],
        where: 'id IN (?, ?)',
        whereArgs: [source, target],
      );
      if (endpoints.length != 2) {
        throw StateError('Both knowledge-edge endpoints must exist.');
      }

      final duplicates = await txn.query(
        'knowledge_edges',
        columns: ['id'],
        where: 'source_node_id = ? AND target_node_id = ? '
            'AND relation_type = ?',
        whereArgs: [source, target, relation],
        limit: 1,
      );
      if (duplicates.isNotEmpty) {
        throw StateError('This directed knowledge relationship already exists.');
      }

      await txn.insert('knowledge_edges', edge.toMap());
    });

    return edge;
  }

  Future<List<KnowledgeEdge>> getForNode(
    String nodeId, {
    int limit = 200,
  }) async {
    final cleanId = nodeId.trim();
    if (cleanId.isEmpty) return const [];

    final db = await _database.database;
    final rows = await db.query(
      'knowledge_edges',
      where: 'source_node_id = ? OR target_node_id = ?',
      whereArgs: [cleanId, cleanId],
      orderBy: 'created_at DESC',
      limit: limit < 1 ? 1 : (limit > 1000 ? 1000 : limit),
    );
    return rows.map(KnowledgeEdge.fromMap).toList(growable: false);
  }

  Future<void> delete(String edgeId) async {
    final cleanId = edgeId.trim();
    if (cleanId.isEmpty) return;
    final db = await _database.database;
    await db.delete(
      'knowledge_edges',
      where: 'id = ?',
      whereArgs: [cleanId],
    );
  }
}

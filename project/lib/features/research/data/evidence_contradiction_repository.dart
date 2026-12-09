import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/evidence_contradiction.dart';

/// Persists explicit conflicts without deleting, merging, or rewriting
/// either evidence source. Creating a record does not decide which source
/// is correct.
class EvidenceContradictionRepository {
  EvidenceContradictionRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<EvidenceContradiction> create({
    required String firstEvidenceId,
    required String secondEvidenceId,
    required String description,
    String? knowledgeNodeId,
  }) async {
    final first = _validateId(firstEvidenceId, 'firstEvidenceId');
    final second = _validateId(secondEvidenceId, 'secondEvidenceId');
    final nodeId = knowledgeNodeId == null
        ? null
        : _validateId(knowledgeNodeId, 'knowledgeNodeId');
    final cleanDescription = description.trim();
    if (first == second) {
      throw ArgumentError('A contradiction requires two different evidence records.');
    }
    if (cleanDescription.isEmpty || cleanDescription.length > 4000) {
      throw ArgumentError.value(description, 'description');
    }

    final ordered = [first, second]..sort();
    final now = DateTime.now().toUtc();
    final record = EvidenceContradiction(
      id: 'ec_${now.microsecondsSinceEpoch}_'
          '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
      firstEvidenceId: ordered[0],
      secondEvidenceId: ordered[1],
      knowledgeNodeId: nodeId,
      description: cleanDescription,
      status: EvidenceContradiction.open,
      createdAt: now,
    );

    final db = await _database.database;
    await db.transaction((txn) async {
      final evidenceRows = await txn.query(
        'evidence',
        columns: ['id'],
        where: 'id IN (?, ?)',
        whereArgs: ordered,
      );
      if (evidenceRows.length != 2) {
        throw StateError('Both contradiction evidence records must exist.');
      }

      if (nodeId != null) {
        final nodes = await txn.query(
          'knowledge_nodes',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [nodeId],
          limit: 1,
        );
        if (nodes.isEmpty) {
          throw StateError('The linked knowledge claim does not exist.');
        }
      }

      final existing = await txn.query(
        'evidence_contradictions',
        columns: ['id'],
        where: 'first_evidence_id = ? AND second_evidence_id = ? '
            'AND knowledge_node_id IS ?',
        whereArgs: [ordered[0], ordered[1], nodeId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('This evidence contradiction is already recorded.');
      }
      await txn.insert('evidence_contradictions', record.toMap());
    });
    return record;
  }

  Future<EvidenceContradiction?> getById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'evidence_contradictions',
      where: 'id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    return rows.isEmpty ? null : EvidenceContradiction.fromMap(rows.first);
  }

  Future<List<EvidenceContradiction>> getForEvidence(
    String evidenceId, {
    int limit = 100,
  }) async {
    final cleanId = evidenceId.trim();
    if (cleanId.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'evidence_contradictions',
      where: 'first_evidence_id = ? OR second_evidence_id = ?',
      whereArgs: [cleanId, cleanId],
      orderBy: 'created_at DESC',
      limit: _boundedLimit(limit),
    );
    return rows.map(EvidenceContradiction.fromMap).toList(growable: false);
  }

  Future<List<EvidenceContradiction>> getForKnowledgeNode(
    String knowledgeNodeId, {
    int limit = 100,
  }) async {
    final cleanId = knowledgeNodeId.trim();
    if (cleanId.isEmpty) return const [];
    final db = await _database.database;
    // A contradiction affects a claim when either source evidence is
    // linked to that claim, even if the contradiction was originally
    // recorded without an explicit knowledge_node_id.
    final rows = await db.rawQuery(
      'SELECT DISTINCT c.* FROM evidence_contradictions c '
      'LEFT JOIN knowledge_claim_evidence_links l '
      'ON (l.evidence_id = c.first_evidence_id '
      'OR l.evidence_id = c.second_evidence_id) '
      'WHERE c.knowledge_node_id = ? OR l.knowledge_node_id = ? '
      'ORDER BY c.created_at DESC LIMIT ?',
      [cleanId, cleanId, _boundedLimit(limit)],
    );
    return rows.map(EvidenceContradiction.fromMap).toList(growable: false);
  }

  Future<List<EvidenceContradiction>> getOpen({int limit = 100}) async {
    final db = await _database.database;
    final rows = await db.query(
      'evidence_contradictions',
      where: 'status IN (?, ?)',
      whereArgs: [
        EvidenceContradiction.open,
        EvidenceContradiction.contested,
      ],
      orderBy: 'created_at DESC',
      limit: _boundedLimit(limit),
    );
    return rows.map(EvidenceContradiction.fromMap).toList(growable: false);
  }

  /// Changes only the contradiction review state, never its source records.
  Future<EvidenceContradiction> review({
    required String contradictionId,
    required String status,
    String? resolutionNote,
  }) async {
    final id = _validateId(contradictionId, 'contradictionId');
    if (!EvidenceContradiction.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    final note = resolutionNote?.trim();
    if (note != null && note.length > 4000) {
      throw ArgumentError.value(resolutionNote, 'resolutionNote');
    }
    if (status == EvidenceContradiction.resolved &&
        (note == null || note.isEmpty)) {
      throw ArgumentError('A resolved contradiction requires a resolution note.');
    }

    final db = await _database.database;
    final changed = await db.update(
      'evidence_contradictions',
      {
        'status': status,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        'resolution_note': note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed == 0) {
      throw StateError('Contradiction record not found: $id');
    }
    final updated = await getById(id);
    if (updated == null) {
      throw StateError('Contradiction disappeared after review.');
    }
    return updated;
  }

  String _validateId(String value, String field) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, field);
    }
    return clean;
  }

  int _boundedLimit(int value) =>
      value < 1 ? 1 : (value > 500 ? 500 : value);
}

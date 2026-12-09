import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/research_synthesis_record.dart';
import '../domain/research_synthesis.dart';

/// Stores immutable synthesis snapshots with their exact research inputs.
class ResearchSynthesisRepository {
  ResearchSynthesisRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int maximumSnapshotBytes = 2 * 1024 * 1024;
  final SynapseDatabase _database;

  Future<ResearchSynthesisRecord> create({
    required String sessionId,
    required ResearchSynthesis synthesis,
    required String methodVersion,
    List<String> contradictionIds = const [],
    String? checkpointId,
    String? knowledgeNodeId,
    String? supersedesId,
  }) async {
    final session = _requiredId(sessionId, 'sessionId');
    final method = methodVersion.trim();
    if (method.isEmpty || method.length > 128) {
      throw ArgumentError.value(methodVersion, 'methodVersion');
    }
    final checkpoint = checkpointId == null
        ? null
        : _requiredId(checkpointId, 'checkpointId');
    final node = knowledgeNodeId == null
        ? null
        : _requiredId(knowledgeNodeId, 'knowledgeNodeId');
    final supersedes = supersedesId == null
        ? null
        : _requiredId(supersedesId, 'supersedesId');

    final validatedSynthesis = ResearchSynthesis.fromJson(synthesis.toJson());
    final evidenceIds = validatedSynthesis.conclusions
        .expand((conclusion) => conclusion.evidenceIds)
        .toSet()
        .toList(growable: false);
    final hypothesisIds = validatedSynthesis.conclusions
        .map((conclusion) => conclusion.hypothesisId)
        .whereType<String>()
        .toSet()
        .toList(growable: false);
    final conflicts = contradictionIds.map((id) {
      return _requiredId(id, 'contradictionIds');
    }).toSet().toList(growable: false);
    if (conflicts.length != contradictionIds.length) {
      throw ArgumentError('Duplicate contradiction IDs are not allowed.');
    }

    final db = await _database.database;
    late ResearchSynthesisRecord record;
    await db.transaction((txn) async {
      if (checkpoint != null) {
        final rows = await txn.query(
          'research_checkpoints',
          columns: ['checkpoint_id', 'request_id'],
          where: 'checkpoint_id = ?',
          whereArgs: [checkpoint],
          limit: 1,
        );
        if (rows.isEmpty || rows.first['request_id'] != session) {
          throw StateError('Checkpoint does not belong to this research session.');
        }
      }
      if (node != null) {
        final rows = await txn.query(
          'knowledge_nodes',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [node],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('Knowledge claim does not exist.');
      }
      if (supersedes != null) {
        final rows = await txn.query(
          'research_syntheses',
          columns: ['synthesis_id', 'session_id'],
          where: 'synthesis_id = ?',
          whereArgs: [supersedes],
          limit: 1,
        );
        if (rows.isEmpty || rows.first['session_id'] != session) {
          throw StateError('Superseded synthesis must belong to this session.');
        }
      }

      final evidenceRows = evidenceIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'evidence',
              where: 'id IN (${List.filled(evidenceIds.length, '?').join(',')})',
              whereArgs: evidenceIds,
            );
      if (evidenceRows.length != evidenceIds.length) {
        throw StateError('Synthesis references missing evidence records.');
      }
      final hypothesisRows = hypothesisIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'hypotheses',
              where: 'id IN (${List.filled(hypothesisIds.length, '?').join(',')})',
              whereArgs: hypothesisIds,
            );
      if (hypothesisRows.length != hypothesisIds.length) {
        throw StateError('Synthesis references missing hypotheses.');
      }
      final contradictionRows = conflicts.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'evidence_contradictions',
              where: 'id IN (${List.filled(conflicts.length, '?').join(',')})',
              whereArgs: conflicts,
            );
      if (contradictionRows.length != conflicts.length) {
        throw StateError('Synthesis references missing contradiction records.');
      }
      for (final conflict in contradictionRows) {
        final firstId = conflict['first_evidence_id'] as String;
        final secondId = conflict['second_evidence_id'] as String;
        final conflictNodeId = conflict['knowledge_node_id'] as String?;
        if (!evidenceIds.contains(firstId) || !evidenceIds.contains(secondId)) {
          throw StateError(
            'Both sides of each cited contradiction must appear in the synthesis evidence trail.',
          );
        }
        if (node != null && conflictNodeId != null && conflictNodeId != node) {
          throw StateError(
            'A cited contradiction belongs to a different knowledge claim.',
          );
        }
      }

      // Snapshot full source metadata and assessment JSON as it exists now.
      // Later assessment changes therefore cannot rewrite this synthesis.
      final snapshot = <String, Object?>{
        'snapshot_schema_version': 1,
        'session_id': session,
        'captured_at': DateTime.now().toUtc().toIso8601String(),
        'evidence': evidenceRows,
        'hypotheses': hypothesisRows,
        'contradictions': contradictionRows,
      };
      final synthesisJson = jsonEncode(validatedSynthesis.toJson());
      final snapshotJson = jsonEncode(snapshot);
      if (utf8.encode(synthesisJson).length +
              utf8.encode(snapshotJson).length >
          maximumSnapshotBytes) {
        throw ArgumentError('Synthesis and input snapshot exceed 2 MiB.');
      }

      final now = DateTime.now().toUtc();
      record = ResearchSynthesisRecord(
        id: 'syn_${now.microsecondsSinceEpoch}_'
            '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
        sessionId: session,
        checkpointId: checkpoint,
        knowledgeNodeId: node,
        supersedesId: supersedes,
        methodVersion: method,
        synthesisJson: synthesisJson,
        inputSnapshotJson: snapshotJson,
        createdAt: now,
      );
      await txn.insert('research_syntheses', record.toMap());
    });
    return record;
  }

  Future<ResearchSynthesisRecord?> getById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'research_syntheses',
      where: 'synthesis_id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : ResearchSynthesisRecord.fromMap(rows.first);
  }

  Future<List<ResearchSynthesisRecord>> getForSession(
    String sessionId, {
    int limit = 50,
  }) async {
    final clean = sessionId.trim();
    if (clean.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'research_syntheses',
      where: 'session_id = ?',
      whereArgs: [clean],
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 200).toInt(),
    );
    return rows
        .map(ResearchSynthesisRecord.fromMap)
        .toList(growable: false);
  }

  Future<List<ResearchSynthesisRecord>> getRecent({int limit = 50}) async {
    final db = await _database.database;
    final rows = await db.query(
      'research_syntheses',
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 200).toInt(),
    );
    return rows
        .map(ResearchSynthesisRecord.fromMap)
        .toList(growable: false);
  }

  String _requiredId(String value, String field) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, field);
    }
    return clean;
  }
}

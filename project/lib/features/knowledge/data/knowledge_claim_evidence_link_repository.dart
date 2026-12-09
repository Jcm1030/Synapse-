import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/knowledge_claim_evidence_link.dart';
import '../../../shared/models/knowledge_claim_hypothesis_link.dart';

/// Builds immutable claim-to-evidence links from a persisted synthesis.
/// Link creation never changes a claim's verification status.
class KnowledgeClaimEvidenceLinkRepository {
  KnowledgeClaimEvidenceLinkRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<List<KnowledgeClaimEvidenceLink>> linkSynthesisToClaim({
    required String knowledgeNodeId,
    required String synthesisId,
  }) async {
    final nodeId = _requiredId(knowledgeNodeId, 'knowledgeNodeId');
    final sourceSynthesisId = _requiredId(synthesisId, 'synthesisId');
    final db = await _database.database;
    final created = <KnowledgeClaimEvidenceLink>[];

    await db.transaction((txn) async {
      final nodes = await txn.query(
        'knowledge_nodes',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [nodeId],
        limit: 1,
      );
      if (nodes.isEmpty) throw StateError('Knowledge claim does not exist.');

      final syntheses = await txn.query(
        'research_syntheses',
        columns: ['synthesis_id', 'knowledge_node_id', 'synthesis_json',
          'input_snapshot_json'],
        where: 'synthesis_id = ?',
        whereArgs: [sourceSynthesisId],
        limit: 1,
      );
      if (syntheses.isEmpty) throw StateError('Research synthesis does not exist.');
      final synthesisRow = syntheses.first;
      final boundNode = synthesisRow['knowledge_node_id'] as String?;
      if (boundNode != null && boundNode != nodeId) {
        throw StateError('Synthesis is already associated with a different claim.');
      }

      final synthesisJson = _decodeObject(
        synthesisRow['synthesis_json'] as String,
        'synthesis',
      );
      final snapshot = _decodeObject(
        synthesisRow['input_snapshot_json'] as String,
        'input snapshot',
      );
      final rawConclusions = synthesisJson['conclusions'];
      final rawEvidence = snapshot['evidence'];
      if (rawConclusions is! List || rawEvidence is! List) {
        throw const FormatException('Synthesis is missing conclusions or evidence snapshot.');
      }
      final snapshotEvidenceIds = <String>{};
      final snapshotHypothesisIds = <String>{};
      for (final raw in rawEvidence) {
        if (raw is Map && raw['id'] is String) {
          snapshotEvidenceIds.add(raw['id'] as String);
        }
      }

      final rawHypotheses = snapshot['hypotheses'];
      if (rawHypotheses is! List) {
        throw const FormatException('Synthesis is missing its hypothesis snapshot.');
      }
      for (final raw in rawHypotheses) {
        if (raw is Map && raw['id'] is String) {
          snapshotHypothesisIds.add(raw['id'] as String);
        }
      }
      final liveHypotheses = snapshotHypothesisIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'hypotheses',
              columns: ['id'],
              where: 'id IN (${List.filled(snapshotHypothesisIds.length, '?').join(',')})',
              whereArgs: snapshotHypothesisIds.toList(),
            );
      final liveHypothesisIds =
          liveHypotheses.map((row) => row['id'] as String).toSet();

      final liveEvidence = snapshotEvidenceIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'evidence',
              columns: ['id'],
              where: 'id IN (${List.filled(snapshotEvidenceIds.length, '?').join(',')})',
              whereArgs: snapshotEvidenceIds.toList(),
            );
      final liveEvidenceIds = liveEvidence.map((row) => row['id'] as String).toSet();

      for (final rawConclusion in rawConclusions) {
        if (rawConclusion is! Map) {
          throw const FormatException('Invalid synthesis conclusion entry.');
        }
        final conclusion = Map<String, Object?>.from(rawConclusion);
        final conclusionId = conclusion['id'];
        final disposition = conclusion['disposition'];
        final rawIds = conclusion['evidence_ids'];
        if (conclusionId is! String ||
            conclusionId.trim().isEmpty ||
            disposition is! String ||
            rawIds is! List) {
          throw const FormatException('Invalid conclusion provenance fields.');
        }
        final relation = switch (disposition) {
          'supported' => KnowledgeClaimEvidenceLink.supports,
          'refuted' => KnowledgeClaimEvidenceLink.refutes,
          'mixed' => KnowledgeClaimEvidenceLink.qualifies,
          'unresolved' => KnowledgeClaimEvidenceLink.unresolved,
          _ => throw const FormatException('Unknown conclusion disposition.'),
        };

        final hypothesisId = conclusion['hypothesis_id'];
        if (hypothesisId != null) {
          if (hypothesisId is! String ||
              !snapshotHypothesisIds.contains(hypothesisId)) {
            throw StateError('Conclusion hypothesis is absent from the frozen synthesis snapshot.');
          }
          if (!liveHypothesisIds.contains(hypothesisId)) {
            throw StateError('A synthesis hypothesis record no longer exists.');
          }
          final existingHypothesisLink = await txn.query(
            'knowledge_claim_hypothesis_links',
            where: 'knowledge_node_id = ? AND hypothesis_id = ? '
                'AND synthesis_id = ? AND conclusion_id = ?',
            whereArgs: [nodeId, hypothesisId, sourceSynthesisId, conclusionId],
            limit: 1,
          );
          if (existingHypothesisLink.isEmpty) {
            final now = DateTime.now().toUtc();
            final hypothesisLink = KnowledgeClaimHypothesisLink(
              id: 'kchl_${now.microsecondsSinceEpoch}_'
                  '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
              knowledgeNodeId: nodeId,
              hypothesisId: hypothesisId,
              synthesisId: sourceSynthesisId,
              conclusionId: conclusionId,
              relation: KnowledgeClaimHypothesisLink.evaluates,
              createdAt: now,
            );
            await txn.insert(
              'knowledge_claim_hypothesis_links',
              hypothesisLink.toMap(),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }

        for (final rawEvidenceId in rawIds) {
          if (rawEvidenceId is! String ||
              !snapshotEvidenceIds.contains(rawEvidenceId)) {
            throw StateError('Conclusion evidence is absent from the frozen synthesis snapshot.');
          }
          if (!liveEvidenceIds.contains(rawEvidenceId)) {
            throw StateError('A synthesis evidence record no longer exists.');
          }
          final existing = await txn.query(
            'knowledge_claim_evidence_links',
            where: 'knowledge_node_id = ? AND evidence_id = ? '
                'AND synthesis_id = ? AND conclusion_id = ? AND relation = ?',
            whereArgs: [nodeId, rawEvidenceId, sourceSynthesisId,
              conclusionId, relation],
            limit: 1,
          );
          if (existing.isNotEmpty) continue;

          final now = DateTime.now().toUtc();
          final link = KnowledgeClaimEvidenceLink(
            id: 'kcel_${now.microsecondsSinceEpoch}_'
                '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
            knowledgeNodeId: nodeId,
            evidenceId: rawEvidenceId,
            synthesisId: sourceSynthesisId,
            conclusionId: conclusionId,
            relation: relation,
            createdAt: now,
          );
          await txn.insert(
            'knowledge_claim_evidence_links',
            link.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          created.add(link);
        }
      }
    });

    return List.unmodifiable(created);
  }

  Future<List<KnowledgeClaimEvidenceLink>> getForClaim(
    String knowledgeNodeId, {
    int limit = 500,
  }) async {
    final nodeId = knowledgeNodeId.trim();
    if (nodeId.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_claim_evidence_links',
      where: 'knowledge_node_id = ?',
      whereArgs: [nodeId],
      orderBy: 'created_at DESC',
      limit: limit < 1 ? 1 : (limit > 2000 ? 2000 : limit),
    );
    return rows.map(KnowledgeClaimEvidenceLink.fromMap).toList(growable: false);
  }

  Future<List<KnowledgeClaimHypothesisLink>> getHypothesesForClaim(
    String knowledgeNodeId, {
    int limit = 500,
  }) async {
    final nodeId = knowledgeNodeId.trim();
    if (nodeId.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_claim_hypothesis_links',
      where: 'knowledge_node_id = ?',
      whereArgs: [nodeId],
      orderBy: 'created_at DESC',
      limit: limit < 1 ? 1 : (limit > 2000 ? 2000 : limit),
    );
    return rows
        .map(KnowledgeClaimHypothesisLink.fromMap)
        .toList(growable: false);
  }

  Future<List<KnowledgeClaimEvidenceLink>> getForEvidence(
    String evidenceId, {
    int limit = 500,
  }) async {
    final id = evidenceId.trim();
    if (id.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_claim_evidence_links',
      where: 'evidence_id = ?',
      whereArgs: [id],
      orderBy: 'created_at DESC',
      limit: limit < 1 ? 1 : (limit > 2000 ? 2000 : limit),
    );
    return rows.map(KnowledgeClaimEvidenceLink.fromMap).toList(growable: false);
  }

  String _requiredId(String value, String name) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, name);
    }
    return clean;
  }

  Map<String, Object?> _decodeObject(String source, String label) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) {
      throw FormatException('Invalid $label JSON object.');
    }
    return Map<String, Object?>.from(decoded);
  }
}

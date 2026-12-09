import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/knowledge_claim_review.dart';

/// Applies explicit, evidence-gated claim reviews and preserves every decision.
class KnowledgeClaimReviewRepository {
  KnowledgeClaimReviewRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const String rulesVersion = 'claim-review-v1';
  final SynapseDatabase _database;

  Future<KnowledgeClaimReview> review({
    required String knowledgeNodeId,
    required String newStatus,
    required String rationale,
    required String reviewedBy,
    String? synthesisId,
    List<String> contradictionIds = const [],
  }) async {
    final nodeId = _requiredId(knowledgeNodeId, 'knowledgeNodeId');
    final reviewer = reviewedBy.trim();
    final reason = rationale.trim();
    if (!KnowledgeClaimReview.validStatuses.contains(newStatus)) {
      throw ArgumentError.value(newStatus, 'newStatus');
    }
    if (reviewer.isEmpty || reviewer.length > 256) {
      throw ArgumentError.value(reviewedBy, 'reviewedBy');
    }
    if (reason.isEmpty || reason.length > 4000) {
      throw ArgumentError.value(rationale, 'rationale');
    }
    final synthesis = synthesisId == null
        ? null
        : _requiredId(synthesisId, 'synthesisId');
    final conflicts = contradictionIds
        .map((id) => _requiredId(id, 'contradictionIds'))
        .toSet()
        .toList(growable: false);
    if (conflicts.length != contradictionIds.length) {
      throw ArgumentError('Duplicate contradiction IDs are not allowed.');
    }

    final db = await _database.database;
    late KnowledgeClaimReview result;
    await db.transaction((txn) async {
      final nodes = await txn.query(
        'knowledge_nodes',
        columns: ['id', 'title', 'content', 'verification_status'],
        where: 'id = ?',
        whereArgs: [nodeId],
        limit: 1,
      );
      if (nodes.isEmpty) throw StateError('Knowledge claim does not exist.');
      final rawPrevious = nodes.first['verification_status'] as String;
      final previous = rawPrevious == 'unverified'
          ? KnowledgeClaimReview.proposed
          : rawPrevious;
      if (!KnowledgeClaimReview.validStatuses.contains(previous)) {
        throw StateError('Claim has an unsupported legacy status: $rawPrevious');
      }
      if (previous == newStatus) {
        throw StateError('Claim already has status $newStatus.');
      }
      _validateTransition(previous, newStatus);

      List<Map<String, Object?>> evidenceRows = [];
      List<Map<String, Object?>> contradictionRows = [];
      final supportedConclusionEvidence = <String>{};
      if (synthesis != null) {
        final synthesisRows = await txn.query(
          'research_syntheses',
          where: 'synthesis_id = ?',
          whereArgs: [synthesis],
          limit: 1,
        );
        if (synthesisRows.isEmpty ||
            synthesisRows.first['knowledge_node_id'] != nodeId) {
          throw StateError(
            'Synthesis must exist and be explicitly linked to this claim.',
          );
        }
        final synthesisJson = jsonDecode(
          synthesisRows.first['synthesis_json'] as String,
        );
        final snapshotJson = jsonDecode(
          synthesisRows.first['input_snapshot_json'] as String,
        );
        if (synthesisJson is! Map ||
            snapshotJson is! Map ||
            synthesisJson['conclusions'] is! List ||
            snapshotJson['evidence'] is! List) {
          throw StateError('Synthesis record is not a usable research result.');
        }
        if ((newStatus == KnowledgeClaimReview.supported ||
                newStatus == KnowledgeClaimReview.verified) &&
            synthesisJson['status'] != 'completed') {
          throw StateError(
            'Supporting or verifying a claim requires a completed synthesis.',
          );
        }
        final conclusionEvidence = <String>{};
        for (final raw in synthesisJson['conclusions'] as List) {
          if (raw is! Map || raw['evidence_ids'] is! List) continue;
          final target = raw['disposition'] == 'supported'
              ? supportedConclusionEvidence
              : conclusionEvidence;
          for (final id in raw['evidence_ids'] as List) {
            if (id is String) {
              conclusionEvidence.add(id);
              if (identical(target, supportedConclusionEvidence)) {
                supportedConclusionEvidence.add(id);
              }
            }
          }
        }
        final snapshotEvidence = <String>{};
        for (final raw in snapshotJson['evidence'] as List) {
          if (raw is Map && raw['id'] is String) {
            snapshotEvidence.add(raw['id'] as String);
          }
        }
        if (conclusionEvidence.isEmpty ||
            !snapshotEvidence.containsAll(conclusionEvidence)) {
          throw StateError(
            'Synthesis has no complete, traceable conclusion evidence trail.',
          );
        }
        if ((newStatus == KnowledgeClaimReview.supported ||
                newStatus == KnowledgeClaimReview.verified) &&
            supportedConclusionEvidence.isEmpty) {
          throw StateError(
            'The synthesis contains no conclusion explicitly marked supported.',
          );
        }
        final reviewEvidenceIds =
            newStatus == KnowledgeClaimReview.supported ||
                newStatus == KnowledgeClaimReview.verified
            ? supportedConclusionEvidence
            : conclusionEvidence;
        evidenceRows = await txn.query(
          'evidence',
          where: 'id IN (${List.filled(reviewEvidenceIds.length, '?').join(',')})',
          whereArgs: reviewEvidenceIds.toList(),
        );
        if (evidenceRows.length != reviewEvidenceIds.length) {
          throw StateError('Synthesis evidence is no longer available.');
        }
        // Assessments and provenance must come from the immutable synthesis
        // snapshot, not mutable current evidence rows.
        final snapshotRows = (snapshotJson['evidence'] as List)
            .whereType<Map>()
            .where((row) => reviewEvidenceIds.contains(row['id']))
            .map((row) => Map<String, Object?>.from(row))
            .toList(growable: false);
        if (snapshotRows.length != reviewEvidenceIds.length) {
          throw StateError('Synthesis snapshot is missing cited evidence.');
        }
        evidenceRows = snapshotRows;
      }

      // Resolve conflicts through both direct claim association and either
      // evidence endpoint. This prevents an indirectly linked contradiction
      // from being omitted from a claim review.
      final relevantContradictions = await txn.rawQuery(
        'SELECT DISTINCT c.* FROM evidence_contradictions c '
        'LEFT JOIN knowledge_claim_evidence_links l '
        'ON (l.evidence_id = c.first_evidence_id '
        'OR l.evidence_id = c.second_evidence_id) '
        'WHERE c.knowledge_node_id = ? OR l.knowledge_node_id = ?',
        [nodeId, nodeId],
      );
      final relevantIds = relevantContradictions
          .map((row) => row['id'] as String)
          .toSet();
      if (!relevantIds.containsAll(conflicts)) {
        throw StateError(
          'One or more supplied contradictions are not linked to this claim.',
        );
      }
      // Keep the complete contradiction context in the immutable review event,
      // including resolved conflicts and conflicts discovered through evidence.
      contradictionRows = relevantContradictions;

      final openRows = relevantContradictions
          .where((row) =>
              row['status'] == 'open' || row['status'] == 'contested')
          .toList(growable: false);
      if (newStatus == KnowledgeClaimReview.contested && openRows.isEmpty) {
        throw StateError(
          'A contested claim must have at least one unresolved contradiction.',
        );
      }
      if (newStatus == KnowledgeClaimReview.supported ||
          newStatus == KnowledgeClaimReview.verified) {
        if (synthesis == null ||
            evidenceRows.isEmpty ||
            supportedConclusionEvidence.isEmpty) {
          throw StateError(
            'Supported claims require a linked synthesis and traceable evidence.',
          );
        }
        if (openRows.isNotEmpty) {
          throw StateError(
            'Resolve or explicitly review all linked contradictions before supporting this claim.',
          );
        }
        final supportedSources = <String>{};
        for (final row in evidenceRows) {
          final rawAssessment = row['assessment_json'];
          if (rawAssessment is! String) continue;
          final assessment = jsonDecode(rawAssessment);
          if (assessment is Map &&
              assessment['disposition'] == 'supports') {
            final reference = (row['source_reference'] as String? ?? '').trim();
            if (reference.isNotEmpty) supportedSources.add(reference);
          }
        }
        if (supportedSources.isEmpty) {
          throw StateError(
            'At least one cited evidence item needs an explicit supports assessment.',
          );
        }
        if (newStatus == KnowledgeClaimReview.verified &&
            supportedSources.length < 2) {
          throw StateError(
            'Verification requires at least two distinct supporting source references.',
          );
        }
      }

      final now = DateTime.now().toUtc();
      result = KnowledgeClaimReview(
        id: 'kcr_${now.microsecondsSinceEpoch}_'
            '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
        knowledgeNodeId: nodeId,
        previousStatus: previous,
        newStatus: newStatus,
        rationale: reason,
        reviewedBy: reviewer,
        synthesisId: synthesis,
        evidenceIds: evidenceRows.map((row) => row['id'] as String).toList()
          ..sort(),
        contradictionIds: contradictionRows
            .map((row) => row['id'] as String)
            .toList()
          ..sort(),
        rulesVersion: rulesVersion,
        createdAt: now,
      );
      await txn.insert('knowledge_claim_reviews', result.toMap());
      await txn.update(
        'knowledge_nodes',
        {
          'verification_status': newStatus,
          'updated_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [nodeId],
      );
    });
    return result;
  }

  Future<List<KnowledgeClaimReview>> getHistory(
    String knowledgeNodeId, {
    int limit = 100,
  }) async {
    final nodeId = knowledgeNodeId.trim();
    if (nodeId.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'knowledge_claim_reviews',
      where: 'knowledge_node_id = ?',
      whereArgs: [nodeId],
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 500).toInt(),
    );
    return rows
        .map(KnowledgeClaimReview.fromMap)
        .toList(growable: false);
  }

  void _validateTransition(String previous, String next) {
    final allowed = switch (previous) {
      KnowledgeClaimReview.proposed => {
          KnowledgeClaimReview.supported,
          KnowledgeClaimReview.contested,
        },
      KnowledgeClaimReview.supported => {
          KnowledgeClaimReview.proposed,
          KnowledgeClaimReview.contested,
          KnowledgeClaimReview.verified,
        },
      KnowledgeClaimReview.contested => {
          KnowledgeClaimReview.proposed,
          KnowledgeClaimReview.supported,
        },
      KnowledgeClaimReview.verified => {
          KnowledgeClaimReview.contested,
          KnowledgeClaimReview.proposed,
        },
      _ => <String>{},
    };
    if (!allowed.contains(next)) {
      throw StateError('Claim transition $previous -> $next is not permitted.');
    }
  }

  String _requiredId(String value, String field) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, field);
    }
    return clean;
  }
}

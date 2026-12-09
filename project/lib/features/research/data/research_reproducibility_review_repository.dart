import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/research_reproducibility_review.dart';

/// Compares a frozen synthesis snapshot with explicitly supplied later inputs.
class ResearchReproducibilityReviewRepository {
  ResearchReproducibilityReviewRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const String methodVersion = 'reproducibility-compare-v1';
  final SynapseDatabase _database;

  Future<ResearchReproducibilityReview> reassess({
    required String synthesisId,
    required List<String> currentEvidenceIds,
    List<String> currentContradictionIds = const [],
  }) async {
    final synthesisKey = _requiredId(synthesisId, 'synthesisId');
    final evidenceIds = _uniqueIds(currentEvidenceIds, 'currentEvidenceIds');
    final contradictionIds =
        _uniqueIds(currentContradictionIds, 'currentContradictionIds');
    final db = await _database.database;
    late ResearchReproducibilityReview result;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'research_syntheses',
        where: 'synthesis_id = ?',
        whereArgs: [synthesisKey],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Original synthesis does not exist.');
      final original = rows.first;
      final originalSynthesis = _decodeObject(original['synthesis_json']);
      final originalSnapshot = _decodeObject(original['input_snapshot_json']);
      final baselineEvidence = _snapshotIds(originalSnapshot['evidence']);
      final baselineContradictions =
          _snapshotIds(originalSnapshot['contradictions']);

      final liveEvidenceRows = evidenceIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'evidence',
              where: 'id IN (${List.filled(evidenceIds.length, '?').join(',')})',
              whereArgs: evidenceIds,
            );
      final liveContradictionRows = contradictionIds.isEmpty
          ? <Map<String, Object?>>[]
          : await txn.query(
              'evidence_contradictions',
              where: 'id IN (${List.filled(contradictionIds.length, '?').join(',')})',
              whereArgs: contradictionIds,
            );
      if (liveEvidenceRows.length != evidenceIds.length ||
          liveContradictionRows.length != contradictionIds.length) {
        throw StateError('A supplied reassessment input no longer exists.');
      }

      final liveEvidenceById = {
        for (final row in liveEvidenceRows) row['id'] as String: row,
      };
      final baselineById = <String, Map<String, Object?>>{};
      for (final raw in originalSnapshot['evidence'] as List? ?? const []) {
        if (raw is Map && raw['id'] is String) {
          baselineById[raw['id'] as String] = Map<String, Object?>.from(raw);
        }
      }

      final missing = baselineEvidence.difference(evidenceIds.toSet()).toList()..sort();
      final added = evidenceIds.toSet().difference(baselineEvidence).toList()..sort();
      final changedAssessments = <String>[];
      final changedProvenance = <String>[];
      for (final id in baselineEvidence.intersection(evidenceIds.toSet())) {
        final before = baselineById[id];
        final after = liveEvidenceById[id];
        if (before == null || after == null) continue;
        if (_canonical(before['assessment_json']) !=
            _canonical(after['assessment_json'])) {
          changedAssessments.add(id);
        }
        const provenanceFields = [
          'title', 'description', 'source_reference', 'source_type',
          'author', 'published_at', 'retrieved_at',
        ];
        if (provenanceFields.any(
          (field) => _canonical(before[field]) != _canonical(after[field]),
        )) {
          changedProvenance.add(id);
        }
      }
      changedAssessments.sort();
      changedProvenance.sort();

      final contradictionSet = contradictionIds.toSet();
      final missingContradictions =
          baselineContradictions.difference(contradictionSet).toList()..sort();
      final addedContradictions =
          contradictionSet.difference(baselineContradictions).toList()..sort();
      final baselineConflictById = <String, Map<String, Object?>>{};
      for (final raw in originalSnapshot['contradictions'] as List? ?? const []) {
        if (raw is Map && raw['id'] is String) {
          baselineConflictById[raw['id'] as String] =
              Map<String, Object?>.from(raw);
        }
      }
      final changedContradictions = <String>[];
      for (final live in liveContradictionRows) {
        final id = live['id'] as String;
        final before = baselineConflictById[id];
        if (before != null &&
            (_canonical(before['status']) != _canonical(live['status']) ||
                _canonical(before['description']) !=
                    _canonical(live['description']))) {
          changedContradictions.add(id);
        }
      }
      changedContradictions.sort();
      final originalConclusions =
          originalSynthesis['conclusions'] is List
              ? (originalSynthesis['conclusions'] as List)
              : const [];
      final comparison = <String, Object?>{
        'comparison_schema_version': 1,
        'captured_at': DateTime.now().toUtc().toIso8601String(),
        'baseline_evidence_ids': (baselineEvidence.toList()..sort()),
        'current_evidence_ids': (evidenceIds.toList()..sort()),
        'missing_evidence_ids': missing,
        'added_evidence_ids': added,
        'changed_assessment_ids': changedAssessments,
        'changed_provenance_ids': changedProvenance,
        'baseline_contradiction_ids': (baselineContradictions.toList()..sort()),
        'current_contradiction_ids': (contradictionIds.toList()..sort()),
        'missing_contradiction_ids': missingContradictions,
        'added_contradiction_ids': addedContradictions,
        'changed_contradiction_ids': changedContradictions,
        'original_conclusion_ids': originalConclusions
            .whereType<Map>()
            .map((item) => item['id'])
            .whereType<String>()
            .toList(),
        'interpretation':
            'Input comparison only; this does not independently reproduce or validate the original conclusion.',
      };

      final hasMissing = missing.isNotEmpty || missingContradictions.isNotEmpty;
      final hasChanges = added.isNotEmpty ||
          addedContradictions.isNotEmpty ||
          changedAssessments.isNotEmpty ||
          changedProvenance.isNotEmpty ||
          changedContradictions.isNotEmpty;
      final outcome = hasMissing
          ? 'incomplete'
          : (hasChanges
              ? 'changed'
              : (baselineEvidence.isEmpty ? 'inconclusive' : 'unchanged'));

      final now = DateTime.now().toUtc();
      result = ResearchReproducibilityReview(
        id: 'rrv_${now.microsecondsSinceEpoch}_'
            '${Random.secure().nextInt(1 << 32).toRadixString(16)}',
        synthesisId: synthesisKey,
        sessionId: original['session_id'] as String,
        methodVersion: methodVersion,
        outcome: outcome,
        comparisonJson: jsonEncode(comparison),
        createdAt: now,
      );
      await txn.insert('research_reproducibility_reviews', result.toMap());
    });
    return result;
  }

  Future<List<ResearchReproducibilityReview>> getForSynthesis(
    String synthesisId, {
    int limit = 50,
  }) async {
    final clean = _requiredId(synthesisId, 'synthesisId');
    final db = await _database.database;
    final rows = await db.query(
      'research_reproducibility_reviews',
      where: 'synthesis_id = ?',
      whereArgs: [clean],
      orderBy: 'created_at DESC',
      limit: limit.clamp(1, 200).toInt(),
    );
    return rows
        .map(ResearchReproducibilityReview.fromMap)
        .toList(growable: false);
  }

  Map<String, Object?> _decodeObject(Object? raw) {
    if (raw is! String) throw const FormatException('Missing stored JSON object.');
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Stored JSON value is not an object.');
    }
    return Map<String, Object?>.from(decoded);
  }

  Set<String> _snapshotIds(Object? raw) {
    if (raw is! List) throw const FormatException('Snapshot list is invalid.');
    final ids = <String>{};
    for (final item in raw) {
      if (item is Map && item['id'] is String) ids.add(item['id'] as String);
    }
    return ids;
  }

  List<String> _uniqueIds(List<String> values, String field) {
    final ids = values.map((value) => _requiredId(value, field)).toList();
    if (ids.toSet().length != ids.length) {
      throw ArgumentError('Duplicate IDs in $field.');
    }
    return ids;
  }

  String _requiredId(String value, String field) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, field);
    }
    return clean;
  }

  String _canonical(Object? value) => jsonEncode(value);
}

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/database/synapse_database.dart';
import '../domain/research_evidence.dart';

/// Stores source provenance separately from evidence interpretation.
///
/// Original source metadata is immutable after insertion. Assessments can be
/// added or replaced without rewriting the captured source record.
class ResearchEvidenceRepository {
  ResearchEvidenceRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int maximumRecordsPerQuery = 500;

  final SynapseDatabase _database;

  Future<ResearchEvidence> create({
    required ResearchEvidence evidence,
    String? hypothesisId,
    String? experimentId,
  }) async {
    _validateOptionalId(hypothesisId, 'hypothesisId');
    _validateOptionalId(experimentId, 'experimentId');

    final db = await _database.database;
    await db.insert('evidence', {
      'id': evidence.id,
      'hypothesis_id': hypothesisId,
      'experiment_id': experimentId,
      'evidence_type': evidence.sourceType,
      'description': evidence.summary,
      'source_reference': evidence.source,
      'created_at': evidence.retrievedAt.toUtc().toIso8601String(),
      'title': evidence.title,
      'source_type': evidence.sourceType,
      'author': evidence.author,
      'published_at': evidence.publishedAt?.toUtc().toIso8601String(),
      'retrieved_at': evidence.retrievedAt.toUtc().toIso8601String(),
      'assessment_json': evidence.assessment == null
          ? null
          : jsonEncode(evidence.assessment!.toJson()),
    });
    return evidence;
  }

  Future<ResearchEvidence?> getById(String id) async {
    final db = await _database.database;
    final rows = await db.query(
      'evidence',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  Future<List<ResearchEvidence>> getForHypothesis(
    String hypothesisId, {
    int limit = 100,
  }) async {
    final cleanId = hypothesisId.trim();
    if (cleanId.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'evidence',
      where: 'hypothesis_id = ?',
      whereArgs: [cleanId],
      orderBy: 'retrieved_at DESC, id ASC',
      limit: _boundedLimit(limit),
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<List<ResearchEvidence>> getAll({int limit = 100}) async {
    final db = await _database.database;
    final rows = await db.query(
      'evidence',
      orderBy: 'retrieved_at DESC, id ASC',
      limit: _boundedLimit(limit),
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  /// Adds an assessment without changing original source provenance.
  Future<ResearchEvidence> saveAssessment(
    String evidenceId,
    EvidenceAssessment assessment,
  ) async {
    final cleanId = evidenceId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError.value(evidenceId, 'evidenceId');
    }
    final db = await _database.database;
    final changed = await db.update(
      'evidence',
      {'assessment_json': jsonEncode(assessment.toJson())},
      where: 'id = ?',
      whereArgs: [cleanId],
    );
    if (changed == 0) {
      throw StateError('Cannot assess missing evidence: $cleanId');
    }
    final saved = await getById(cleanId);
    if (saved == null) {
      throw StateError('Evidence disappeared after assessment save.');
    }
    return saved;
  }

  ResearchEvidence _fromRow(Map<String, Object?> row) {
    final assessmentJson = row['assessment_json'] as String?;
    EvidenceAssessment? assessment;
    if (assessmentJson != null) {
      final decoded = jsonDecode(assessmentJson);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored evidence assessment is invalid.');
      }
      assessment = EvidenceAssessment.fromJson(decoded);
    }

    return ResearchEvidence(
      id: row['id'] as String,
      title: (row['title'] as String?) ?? (row['description'] as String),
      summary: row['description'] as String,
      source: row['source_reference'] as String,
      sourceType: (row['source_type'] as String?) ??
          (row['evidence_type'] as String),
      author: row['author'] as String?,
      publishedAt: _parseOptionalDate(row['published_at']),
      retrievedAt: DateTime.parse(
        (row['retrieved_at'] as String?) ?? (row['created_at'] as String),
      ).toUtc(),
      assessment: assessment,
    );
  }

  DateTime? _parseOptionalDate(Object? value) {
    if (value == null) return null;
    if (value is! String) {
      throw const FormatException('Stored evidence date is invalid.');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw const FormatException('Stored evidence date is invalid.');
    }
    return parsed.toUtc();
  }

  void _validateOptionalId(String? value, String field) {
    if (value != null && (value.trim().isEmpty || value.length > 128)) {
      throw ArgumentError.value(value, field);
    }
  }

  int _boundedLimit(int value) =>
      value < 1 ? 1 : (value > maximumRecordsPerQuery ? maximumRecordsPerQuery : value);
}

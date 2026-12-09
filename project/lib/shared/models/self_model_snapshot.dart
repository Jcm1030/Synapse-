import 'self_model_record.dart';

/// Read-only, in-memory view of the currently stored self-model.
class SelfModelSnapshot {
  SelfModelSnapshot({required List<SelfModelRecord> records})
      : records = List.unmodifiable(records) {
    final grouped = <String, List<SelfModelRecord>>{};
    for (final record in this.records) {
      grouped.putIfAbsent(record.category, () => []).add(record);
    }
    byCategory = Map.unmodifiable(
      grouped.map((key, value) => MapEntry(key, List.unmodifiable(value))),
    );
  }

  final List<SelfModelRecord> records;
  late final Map<String, List<SelfModelRecord>> byCategory;

  List<SelfModelRecord> recordsFor(String category) =>
      byCategory[category] ?? const [];

  int get totalRecords => records.length;

  int get verifiedCount => records
      .where((record) => record.verificationStatus == 'verified')
      .length;

  int get unverifiedCount => records
      .where((record) => record.verificationStatus == 'unverified')
      .length;

  double get averageConfidence {
    if (records.isEmpty) return 0;
    return records.fold<double>(
          0,
          (sum, record) => sum + record.confidence,
        ) /
        records.length;
  }

  bool get hasIdentity => recordsFor('identity').isNotEmpty;
  bool get hasCapabilities => recordsFor('capability').isNotEmpty;
  bool get hasLimitations => recordsFor('limitation').isNotEmpty;
  bool get hasObjectives => recordsFor('objective').isNotEmpty;
}

/// Persistent general/episodic memory entry (`memory_records` table).
class MemoryRecord {
  const MemoryRecord({
    required this.id,
    required this.category,
    required this.content,
    required this.source,
    required this.createdAt,
  });

  final String id;
  final String category;
  final String content;
  final String source;
  final DateTime createdAt;

  factory MemoryRecord.fromMap(Map<String, Object?> map) {
    return MemoryRecord(
      id: map['id'] as String,
      category: map['category'] as String,
      content: map['content'] as String,
      source: map['source'] as String,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'category': category,
    'content': content,
    'source': source,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

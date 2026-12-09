/// A persistent fact in SYNAPSE's self-model.
class SelfModelRecord {
  const SelfModelRecord({
    required this.id,
    required this.category,
    required this.content,
    required this.confidence,
    required this.verificationStatus,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String category;
  final String content;
  final double confidence;
  final String verificationStatus;
  final String source;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory SelfModelRecord.fromMap(Map<String, Object?> map) {
    return SelfModelRecord(
      id: map['id'] as String,
      category: map['category'] as String,
      content: map['content'] as String,
      confidence: (map['confidence'] as num).toDouble(),
      verificationStatus: map['verification_status'] as String,
      source: map['source'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'category': category,
        'content': content,
        'confidence': confidence,
        'verification_status': verificationStatus,
        'source': source,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

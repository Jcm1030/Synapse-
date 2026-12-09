class KnowledgeNode {
  const KnowledgeNode({
    required this.id,
    required this.title,
    required this.content,
    required this.nodeType,
    required this.verificationStatus,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final String nodeType;
  final String verificationStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory KnowledgeNode.fromMap(Map<String, Object?> map) {
    return KnowledgeNode(
      id: map['id'] as String,
      title: map['title'] as String,
      content: map['content'] as String,
      nodeType: map['node_type'] as String,
      verificationStatus: map['verification_status'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'node_type': nodeType,
      'verification_status': verificationStatus,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}

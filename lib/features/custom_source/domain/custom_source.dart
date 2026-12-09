class CustomSource {
  final String id;
  final String name;
  final String description;
  final String version;
  final String author;
  final String? homepage;

  /// 导入时用的直接下载链接。只有「链接导入」的源才有；有它卡片上才会
  /// 出现「更新」按钮（按原链接重新下载脚本）。
  final String? sourceUrl;
  final String script;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isEnabled;

  const CustomSource({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.author,
    this.homepage,
    this.sourceUrl,
    required this.script,
    required this.createdAt,
    required this.updatedAt,
    this.isEnabled = true,
  });

  CustomSource copyWith({
    String? id,
    String? name,
    String? description,
    String? version,
    String? author,
    String? homepage,
    String? sourceUrl,
    String? script,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isEnabled,
  }) {
    return CustomSource(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      version: version ?? this.version,
      author: author ?? this.author,
      homepage: homepage ?? this.homepage,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      script: script ?? this.script,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'version': version,
      'author': author,
      'homepage': homepage,
      if (sourceUrl != null) 'sourceUrl': sourceUrl,
      'script': script,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isEnabled': isEnabled,
    };
  }

  factory CustomSource.fromJson(Map<String, dynamic> json) {
    return CustomSource(
      id: json['id'],
      name: json['name'],
      description: json['description'] ?? '',
      version: json['version'] ?? '1.0.0',
      author: json['author'] ?? '',
      homepage: json['homepage'],
      sourceUrl: json['sourceUrl'] as String?,
      script: json['script'],
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
      isEnabled: json['isEnabled'] ?? true,
    );
  }

  /// Fields that belong on the wire. Enablement and timestamps stay local.
  bool sameSyncDefinition(CustomSource other) =>
      id == other.id &&
      name == other.name &&
      description == other.description &&
      version == other.version &&
      author == other.author &&
      homepage == other.homepage &&
      sourceUrl == other.sourceUrl &&
      script == other.script;
}

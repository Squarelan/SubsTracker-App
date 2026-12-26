class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    this.lastSyncedAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final DateTime? lastSyncedAt;

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      baseUrl: normalizeBaseUrl(json['baseUrl'] as String? ?? ''),
      username: json['username'] as String? ?? '',
      lastSyncedAt: json['lastSyncedAt'] is String
          ? DateTime.tryParse(json['lastSyncedAt'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'username': username,
        if (lastSyncedAt != null)
          'lastSyncedAt': lastSyncedAt!.toUtc().toIso8601String(),
      };

  ServerProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? username,
    DateTime? lastSyncedAt,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.expiresAt,
    required this.expiresInSeconds,
  });

  final String token;
  final DateTime expiresAt;
  final int expiresInSeconds;

  bool get needsRefresh {
    const refreshThreshold = Duration(days: 15);
    return expiresAt.difference(DateTime.now().toUtc()) < refreshThreshold;
  }

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final ttl = (json['expiresInSeconds'] as num?)?.toInt() ?? 30 * 86400;
    final expRaw = json['expiresAt'];
    final expiresAt = expRaw is String
        ? (DateTime.tryParse(expRaw)?.toUtc() ??
            DateTime.now().toUtc().add(Duration(seconds: ttl)))
        : DateTime.now().toUtc().add(Duration(seconds: ttl));
    return AuthSession(
      token: json['token'] as String? ?? '',
      expiresAt: expiresAt,
      expiresInSeconds: ttl,
    );
  }
}

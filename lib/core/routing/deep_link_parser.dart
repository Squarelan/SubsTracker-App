/// 解析 `substracker://` 深链为 GoRouter 内部路径。
///
/// 非 `substracker` scheme 返回 `null`。
String? parseSubstrackerDeepLink(Uri uri) {
  if (uri.scheme.toLowerCase() != 'substracker') return null;

  final host = uri.host.toLowerCase();
  final segments = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();

  switch (host) {
    case 'sub':
      if (segments.isEmpty) return '/subscriptions';
      // Uri.pathSegments 已完成一次 URL 解码，这里只做单次编码避免双重转义。
      final encodedId = Uri.encodeComponent(segments.first);
      return '/subscriptions/$encodedId';
    case 'dashboard':
      return '/dashboard';
    case 'logs':
      return '/logs';
    case 'settings':
      if (segments.isNotEmpty && segments.first == 'local-notify') {
        return '/settings/local-notify';
      }
      return '/settings';
    default:
      return '/subscriptions';
  }
}

/// 将字符串形式深链解析为 GoRouter 路径。
String? parseSubstrackerDeepLinkString(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  return parseSubstrackerDeepLink(uri);
}

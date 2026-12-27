/// 解析后的深链目标（路由路径 + 可选 `serverId` 归属标记）。
class ParsedDeepLink {
  const ParsedDeepLink({
    required this.route,
    this.serverId,
  });

  final String route;
  final String? serverId;
}

/// 解析 `substracker://` 深链详情（含可选 `serverId` 查询参数）。
///
/// 非 `substracker` scheme 返回 `null`。
ParsedDeepLink? parseSubstrackerDeepLinkDetails(Uri uri) {
  if (uri.scheme.toLowerCase() != 'substracker') return null;

  final host = uri.host.toLowerCase();
  final segments = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
  final rawServerId = uri.queryParameters['serverId']?.trim();
  final serverId =
      (rawServerId != null && rawServerId.isNotEmpty) ? rawServerId : null;

  final String route;
  switch (host) {
    case 'sub':
      if (segments.isEmpty) {
        route = '/subscriptions';
      } else {
        // Uri.pathSegments 已完成一次 URL 解码，这里只做单次编码避免双重转义。
        final encodedId = Uri.encodeComponent(segments.first);
        route = '/subscriptions/$encodedId';
      }
    case 'dashboard':
      route = '/dashboard';
    case 'logs':
      route = '/logs';
    case 'settings':
      if (segments.isNotEmpty && segments.first == 'local-notify') {
        route = '/settings/local-notify';
      } else {
        route = '/settings';
      }
    default:
      route = '/subscriptions';
  }
  return ParsedDeepLink(route: route, serverId: serverId);
}

/// 将字符串形式深链解析为详情对象。
ParsedDeepLink? parseSubstrackerDeepLinkDetailsString(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  return parseSubstrackerDeepLinkDetails(uri);
}

/// 解析 `substracker://` 深链为 GoRouter 内部路径（向后兼容旧签名）。
String? parseSubstrackerDeepLink(Uri uri) =>
    parseSubstrackerDeepLinkDetails(uri)?.route;

/// 将字符串形式深链解析为 GoRouter 路径（向后兼容旧签名）。
String? parseSubstrackerDeepLinkString(String? raw) =>
    parseSubstrackerDeepLinkDetailsString(raw)?.route;

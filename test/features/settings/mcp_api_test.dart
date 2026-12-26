import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/features/settings/mcp_api_settings_screen.dart';

void main() {
  test('buildMcpEndpointUrl handles subpaths and trailing slashes', () {
    expect(
      buildMcpEndpointUrl('https://example.invalid/app/'),
      'https://example.invalid/app/mcp',
    );
    expect(
      buildMcpEndpointUrl('https://example.invalid/sub'),
      'https://example.invalid/sub/mcp',
    );
    expect(
      buildMcpEndpointUrl('https://example.invalid/sub/mcp'),
      'https://example.invalid/sub/mcp',
    );
  });

  test('buildMcpConfigSnippet produces valid streamable-http JSON with placeholder default',
      () {
    final raw = buildMcpConfigSnippet(baseUrl: 'https://example.invalid/subs/');
    final parsed = jsonDecode(raw) as Map<String, dynamic>;
    final server =
        (parsed['mcpServers'] as Map<String, dynamic>)['substracker']
            as Map<String, dynamic>;
    expect(server['type'], 'streamable-http');
    expect(server['url'], 'https://example.invalid/subs/mcp');
    expect(
      (server['headers'] as Map<String, dynamic>)['Authorization'],
      'Bearer <YOUR_MCP_TOKEN>',
    );
  });
}

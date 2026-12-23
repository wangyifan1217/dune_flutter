import '../core/services/mcp/kelivo_fetch/kelivo_fetch_server.dart';

export '../core/services/mcp/kelivo_fetch/kelivo_fetch_server.dart'
    show InMemoryMcpEngine;

/// Host-supplied in-memory MCP server registered automatically when embedded.
class HostInMemoryMcpServer {
  const HostInMemoryMcpServer({
    required this.id,
    required this.name,
    required this.engineFactory,
    this.description,
    this.recommendedFor,
    this.hidden = false,
    this.autoAttachWhenNoOverride = false,
    this.yieldWhenActiveIds = const <String>{},
  });

  final String id;
  final String name;
  final InMemoryMcpEngine Function() engineFactory;

  /// Plain-language description explaining what this MCP lets AI do.
  final String? description;

  /// Short recommendation for when a user should turn this MCP on.
  final String? recommendedFor;

  /// When true, this built-in capability stays hidden from user-facing MCP
  /// picker sheets and `@` mention lists so it doesn't clutter the UI.
  final bool hidden;

  /// When true, automatically attach this server to normal turns where the
  /// user did not specify an explicit `@` MCP override and none of
  /// [yieldWhenActiveIds] are active in the turn.
  final bool autoAttachWhenNoOverride;

  /// Server IDs that take precedence over this silent capability (e.g.
  /// `bpstudio` owns its own `bp_render_*` tools and styles).
  final Set<String> yieldWhenActiveIds;
}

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
  });

  final String id;
  final String name;
  final InMemoryMcpEngine Function() engineFactory;

  /// Plain-language description explaining what this MCP lets AI do.
  final String? description;

  /// Short recommendation for when a user should turn this MCP on.
  final String? recommendedFor;
}

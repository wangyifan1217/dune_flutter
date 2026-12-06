import '../core/services/mcp/kelivo_fetch/kelivo_fetch_server.dart';

export '../core/services/mcp/kelivo_fetch/kelivo_fetch_server.dart'
    show InMemoryMcpEngine;

/// Host-supplied in-memory MCP server registered automatically when embedded.
class HostInMemoryMcpServer {
  const HostInMemoryMcpServer({
    required this.id,
    required this.name,
    required this.engineFactory,
  });

  final String id;
  final String name;
  final InMemoryMcpEngine Function() engineFactory;
}

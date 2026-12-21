import 'package:Kelivo/core/models/assistant.dart';
import 'package:Kelivo/core/providers/assistant_provider.dart';
import 'package:Kelivo/core/providers/mcp_provider.dart';
import 'package:Kelivo/core/services/mcp/mcp_tool_service.dart';
import 'package:Kelivo/embedded/host_inmemory_mcp.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_test_harness.dart';

class _StubInMemoryEngine implements InMemoryMcpEngine {
  _StubInMemoryEngine(this.toolName);

  final String toolName;

  @override
  Future<dynamic> handleMessage(dynamic message) async {
    if (message is! Map) return null;
    final id = message['id'];
    final method = message['method'];
    if (method == 'initialize') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'protocolVersion': '2024-11-05',
          'serverInfo': {'name': toolName, 'version': '1.0.0'},
          'capabilities': {
            'tools': {'listChanged': false},
          },
        },
      };
    }
    if (method == 'notifications/initialized') return null;
    if (method == 'tools/list') {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'tools': [
            {
              'name': toolName,
              'description': 'Stub tool $toolName',
              'inputSchema': {'type': 'object', 'properties': {}},
            },
          ],
        },
      };
    }
    if (method == 'ping') {
      return {'jsonrpc': '2.0', 'id': id, 'result': <String, dynamic>{}};
    }
    return null;
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'on-demand McpProvider skips eager startup connect and connects only selected server',
    () async {
      final harness = await BusinessTestHarness.create();
      addTearDown(harness.close);
      final created = <String>[];
      final mcp = McpProvider(
        preferences: harness.preferences,
        autoConnectOnLoad: false,
        hostMcpServers: [
          HostInMemoryMcpServer(
            id: 'dunes_a',
            name: 'Host A',
            engineFactory: () {
              created.add('dunes_a');
              return _StubInMemoryEngine('tool_a');
            },
          ),
          HostInMemoryMcpServer(
            id: 'dunes_b',
            name: 'Host B',
            engineFactory: () {
              created.add('dunes_b');
              return _StubInMemoryEngine('tool_b');
            },
          ),
        ],
      );
      addTearDown(mcp.dispose);
      await mcp.loaded;

      expect(created, isEmpty);
      expect(mcp.statusFor('dunes_a'), McpStatus.onDemand);
      expect(mcp.statusFor('dunes_b'), McpStatus.onDemand);
      expect(mcp.statusFor('kelivo_fetch'), McpStatus.onDemand);
      expect(mcp.canSelectServer(mcp.getById('dunes_a')!), isTrue);
      expect(mcp.connectedServers, isEmpty);

      final assistants = AssistantProvider(
        preferences: harness.preferences,
        clearLegacyAutoBoundHostMcp: true,
      );
      await assistants.loaded;
      await assistants.addAssistant(name: 'Default');
      final assistant = assistants.currentAssistant!;
      expect(assistant.mcpServerIds, isEmpty);

      final toolService = McpToolService();
      final emptyRoutes = await toolService.prepareRoutesForAssistant(
        mcp,
        assistants,
        assistantId: assistant.id,
        conversation: null,
      );
      expect(
        toolService.listAvailableToolsForAssistant(
          mcp,
          assistants,
          assistant.id,
          routeSnapshot: emptyRoutes,
        ),
        isEmpty,
      );
      expect(created, isEmpty);

      await assistants.updateAssistant(
        assistant.copyWith(mcpServerIds: const ['dunes_a']),
      );
      final selectedRoutes = await toolService.prepareRoutesForAssistant(
        mcp,
        assistants,
        assistantId: assistant.id,
        conversation: null,
      );
      final tools = toolService.listAvailableToolsForAssistant(
        mcp,
        assistants,
        assistant.id,
        routeSnapshot: selectedRoutes,
      );
      expect(created, ['dunes_a']);
      expect(mcp.statusFor('dunes_a'), McpStatus.connected);
      expect(mcp.statusFor('dunes_b'), McpStatus.onDemand);
      expect(tools.map((t) => t.name), ['tool_a']);
    },
  );

  test(
    'AssistantProvider clears legacy auto-bound host MCPs once and preserves manual re-selection',
    () async {
      final harness = await BusinessTestHarness.create();
      addTearDown(harness.close);
      await harness.preferences.setString(
        'assistants_v1',
        Assistant.encodeList(const [
          Assistant(
            id: 'a1',
            name: 'Turtle',
            mcpServerIds: ['dunes_kb', 'dunes_meeting', 'custom_remote'],
          ),
        ]),
      );
      await harness.preferences.setStringList(
        'host_mcp_auto_bound_ids_v1',
        const ['dunes_kb', 'dunes_meeting'],
      );

      final first = AssistantProvider(
        preferences: harness.preferences,
        clearLegacyAutoBoundHostMcp: true,
      );
      await first.loaded;
      expect(first.getById('a1')!.mcpServerIds, ['custom_remote']);

      await first.updateAssistant(
        first.getById('a1')!.copyWith(
          mcpServerIds: const ['custom_remote', 'dunes_kb'],
        ),
      );

      final second = AssistantProvider(
        preferences: harness.preferences,
        clearLegacyAutoBoundHostMcp: true,
      );
      await second.loaded;
      expect(second.getById('a1')!.mcpServerIds, ['custom_remote', 'dunes_kb']);
    },
  );
}

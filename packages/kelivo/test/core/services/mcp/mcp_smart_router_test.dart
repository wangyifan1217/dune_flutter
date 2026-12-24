import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/providers/mcp_provider.dart';
import 'package:Kelivo/core/services/mcp/mcp_smart_router.dart';

McpServerConfig _srv(String id, String name, {bool enabled = true}) =>
    McpServerConfig(
      id: id,
      name: name,
      enabled: enabled,
      transport: McpTransportType.inmemory,
    );

void main() {
  const allInternal = <String>[
    'dunes_kb',
    'dunes_meetings',
    'dunes_workbench',
    'dunes_qianji',
    'dunes_lighthouse',
    'dunes_requirement',
    'bpstudio',
    'shushang',
    'shushang-verify',
  ];

  test('casual chat attaches zero business MCPs', () {
    expect(
      inferAutoRouteMcpServerIds('帮我把这段话润色得更专业一点', allInternal),
      isEmpty,
    );
    expect(
      inferAutoRouteMcpServerIds('用 Python 写一个快速排序', allInternal),
      isEmpty,
    );
  });

  test('business intents auto-attach matching Tier-1 MCPs only', () {
    expect(
      inferAutoRouteMcpServerIds('帮我查一下今天的待办审批', allInternal),
      contains('dunes_workbench'),
    );
    expect(
      inferAutoRouteMcpServerIds('查一下上周能源项目的会议纪要', allInternal),
      equals({'dunes_meetings'}),
    );
    expect(
      inferAutoRouteMcpServerIds('看看本月资金流向和差旅汇总', allInternal),
      equals({'dunes_qianji'}),
    );
    // Respects user authorization: unauthorized lighthouse is never returned.
    expect(
      inferAutoRouteMcpServerIds('查一下灯塔销售额', const ['dunes_workbench']),
      isEmpty,
    );
  });

  test('Tier-2 heavy MCPs are never silently auto-attached', () {
    expect(
      inferAutoRouteMcpServerIds('帮我查数商核销数据并做一份融资BP', allInternal),
      isEmpty,
    );
  });

  test('suggestSpecializedMcpServer suggests Tier-2 MCP when authorized and inactive', () {
    final servers = [
      _srv('shushang-verify', '数商核销'),
      _srv('shushang', '数商'),
      _srv('bpstudio', '专业BP制作'),
    ];

    final s1 = suggestSpecializedMcpServer('帮我查一下数商核销数据', servers);
    expect(s1, isNotNull);
    expect(s1!.server.id, 'shushang-verify');

    // Already active -> no suggestion
    final s2 = suggestSpecializedMcpServer(
      '帮我查一下数商核销数据',
      servers,
      activeServerIds: const {'shushang-verify'},
    );
    expect(s2, isNull);

    // Already @mentioned -> no suggestion
    final s3 = suggestSpecializedMcpServer('@数商核销 查一下本月核销明细', servers);
    expect(s3, isNull);

    // BP suggestion
    final s4 = suggestSpecializedMcpServer('帮我写一份A轮商业计划书', servers);
    expect(s4, isNotNull);
    expect(s4!.server.id, 'bpstudio');
  });
}

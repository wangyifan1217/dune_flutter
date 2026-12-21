import 'package:Kelivo/core/services/mcp/mcp_tool_context_optimizer.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _tool(
  String name,
  String description, [
  Map<String, dynamic> properties = const {},
]) => {
  'type': 'function',
  'function': {
    'name': name,
    'description': description,
    'parameters': {
      'type': 'object',
      r'$schema': 'http://json-schema.org/draft-07/schema#',
      'title': '$name args',
      'properties': properties,
    },
  },
};

List<Map<String, dynamic>> _catalog() {
  final longDesc = '详细工具说明用于验证上下文精简逻辑。' * 12;
  return [
    _tool('dunes_todos_list', '查询待办审批列表', {
      'status': {'type': 'string', 'title': '状态', 'description': longDesc},
    }),
    _tool('dunes_tasks_list', '查询千机任务列表', {
      'title': {'type': 'string', 'description': '任务标题'},
    }),
    _tool('dunes_task_detail', '查询千机任务详情'),
    _tool('dunes_task_create_draft', '创建千机任务草稿'),
    _tool('dunes_proposals_list', '查询提案受理列表'),
    _tool('dunes_proposal_detail', '查询提案详情与毛利SLA'),
    _tool('dunes_im_conversations_list', '查询IM会话列表'),
    _tool('dunes_im_messages_list', '查询IM消息记录'),
    _tool('dunes_drive_search', '搜索企业微盘文件'),
    _tool('dunes_org_directory_search', '搜索企业通讯录'),
    _tool('dunes_kb_access', '查询知识库查看权限'),
    _tool('dunes_kb_retrieve', '语义检索沙丘知识库文档$longDesc', {
      'query': {'type': 'string', 'description': longDesc},
    }),
    _tool('dunes_kb_search_documents', '搜索知识库文档列表'),
    _tool('dunes_kb_read_document', '读取知识库文档正文'),
    _tool('dunes_meetings_access', '查询会议纪要查看权限'),
    _tool('dunes_meetings_list', '列出会议纪要'),
    _tool('dunes_meetings_read', '读取会议纪要详情'),
    _tool('dunes_qianji_query', '查询饕经营督导数据'),
    _tool('dunes_lighthouse_sales', '查询灯塔销售额数据'),
    _tool('custom_weather_forecast', 'Query city weather forecast', {
      'city': {
        'type': 'string',
        'examples': ['Beijing'],
      },
    }),
  ];
}

void main() {
  test('prunes unrelated MCP tools and compacts verbose schemas', () {
    final tools = _catalog();
    final optimized = optimizeMcpToolDefinitions(
      tools,
      messages: [
        {'role': 'user', 'content': '帮我查一下知识库里的报销制度文档'},
      ],
    );

    expect(optimized.length, lessThan(tools.length));
    final names = optimized.map((t) => (t['function'] as Map)['name']).toSet();
    expect(
      names,
      containsAll([
        'dunes_kb_access',
        'dunes_kb_retrieve',
        'dunes_kb_search_documents',
        'dunes_kb_read_document',
      ]),
    );
    expect(names, isNot(contains('custom_weather_forecast')));
    expect(names, isNot(contains('dunes_lighthouse_sales')));

    final kb = optimized.firstWhere(
      (t) => (t['function'] as Map)['name'] == 'dunes_kb_retrieve',
    );
    final fn = kb['function'] as Map;
    expect((fn['description'] as String).length, lessThanOrEqualTo(161));
    final params = fn['parameters'] as Map;
    expect(params.containsKey(r'$schema'), isFalse);
    expect(params.containsKey('title'), isFalse);
    final qDesc = ((params['properties'] as Map)['query'] as Map)['description']
        as String;
    expect(qDesc.length, lessThanOrEqualTo(81));
  });

  test('preserves non-MCP tools and property literally named title', () {
    final builtIn = _tool('web_search', 'Built-in search tool ${'x' * 220}');
    final tools = [builtIn, ..._catalog()];
    final mcpNames = _catalog()
        .map((t) => (t['function'] as Map)['name'] as String)
        .toSet();

    final optimized = optimizeMcpToolDefinitions(
      tools,
      messages: [
        {'role': 'user', 'content': '看下我的千机任务'},
        {
          'role': 'assistant',
          'tool_calls': [
            {
              'function': {'name': 'dunes_tasks_list', 'arguments': '{}'},
            },
          ],
        },
        {'role': 'user', 'content': '展开第二条'},
      ],
      isMcpTool: mcpNames.contains,
    );

    final builtInAfter = optimized.firstWhere(
      (t) => (t['function'] as Map)['name'] == 'web_search',
    );
    expect(
      (builtInAfter['function'] as Map)['description'],
      (builtIn['function'] as Map)['description'],
    );
    final tasks = optimized.firstWhere(
      (t) => (t['function'] as Map)['name'] == 'dunes_tasks_list',
    );
    final props = ((tasks['function'] as Map)['parameters'] as Map)['properties']
        as Map;
    expect(props.containsKey('title'), isTrue);
    expect(
      optimized.any((t) => (t['function'] as Map)['name'] == 'dunes_task_detail'),
      isTrue,
    );
  });

  test('keeps all MCP tools (compacted) when prompt has no domain signal', () {
    final tools = _catalog();
    final optimized = optimizeMcpToolDefinitions(
      tools,
      messages: [
        {'role': 'user', 'content': '你好'},
      ],
    );
    expect(optimized.length, tools.length);
    final weather = optimized.firstWhere(
      (t) => (t['function'] as Map)['name'] == 'custom_weather_forecast',
    );
    final city = (((weather['function'] as Map)['parameters']
            as Map)['properties'] as Map)['city']
        as Map;
    expect(city.containsKey('examples'), isFalse);
  });

  test('matches custom MCP tools by ASCII tokens', () {
    final tools = _catalog();
    final optimized = optimizeMcpToolDefinitions(
      tools,
      messages: [
        {'role': 'user', 'content': 'check weather forecast'},
      ],
    );
    expect(
      optimized.any(
        (t) => (t['function'] as Map)['name'] == 'custom_weather_forecast',
      ),
      isTrue,
    );
  });
}

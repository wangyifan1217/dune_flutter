import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/providers/mcp_provider.dart';
import 'package:Kelivo/core/services/mcp/mcp_mention_parser.dart';

McpServerConfig _server(
  String id,
  String name, {
  bool enabled = true,
}) {
  return McpServerConfig(
    id: id,
    name: name,
    enabled: enabled,
    transport: McpTransportType.inmemory,
  );
}

void main() {
  final servers = <McpServerConfig>[
    _server('lighthouse', '灯塔'),
    _server('lighthouse_data', '灯塔数据'),
    _server('kb', '沙丘知识库'),
    _server('bp', 'bp'),
    _server('bpstudio', 'bpstudio'),
    _server('disabled_srv', '停用服务', enabled: false),
  ];

  group('findActiveMcpMention', () {
    test('detects bare @ at start of input', () {
      final q = findActiveMcpMention('@', 1);
      expect(q, const McpMentionQuery(start: 0, end: 1, query: ''));
    });

    test('detects @query after whitespace or Chinese punctuation', () {
      final text1 = '请用 @灯塔';
      expect(
        findActiveMcpMention(text1, text1.length),
        McpMentionQuery(start: 3, end: text1.length, query: '灯塔'),
      );

      final text2 = '你好，@知识';
      expect(
        findActiveMcpMention(text2, text2.length),
        McpMentionQuery(start: 3, end: text2.length, query: '知识'),
      );
    });

    test('detects second @ mention in multi-mention input', () {
      const text = '@灯塔 @知识';
      expect(
        findActiveMcpMention(text, text.length),
        const McpMentionQuery(start: 4, end: 7, query: '知识'),
      );
    });

    test('returns null after whitespace closes mention', () {
      const text = '@灯塔 查今天数据';
      expect(findActiveMcpMention(text, text.length), isNull);
    });

    test('ignores email addresses', () {
      const text = '联系 foo@bpstudio.com';
      expect(findActiveMcpMention(text, text.length), isNull);
    });
  });

  group('filterMentionServers', () {
    test('excludes disabled servers and preserves order on empty query', () {
      final res = filterMentionServers(servers, '');
      expect(res.map((s) => s.id).toList(), [
        'lighthouse',
        'lighthouse_data',
        'kb',
        'bp',
        'bpstudio',
      ]);
    });

    test('ranks prefix matches before substring and id matches', () {
      final res = filterMentionServers(servers, 'kb');
      expect(res.map((s) => s.id).toList(), ['kb']);

      final res2 = filterMentionServers(servers, '灯塔');
      expect(res2.map((s) => s.id).toList(), ['lighthouse', 'lighthouse_data']);
    });
  });

  group('extractMentionedMcpServerIds', () {
    test('extracts single and multiple mentioned servers', () {
      expect(
        extractMentionedMcpServerIds('@灯塔 帮我查今天营收', servers),
        {'lighthouse'},
      );
      expect(
        extractMentionedMcpServerIds('@灯塔 @沙丘知识库 汇总本周数据', servers),
        {'lighthouse', 'kb'},
      );
    });

    test('prefers longest server name match', () {
      expect(
        extractMentionedMcpServerIds('@灯塔数据 看一下报表', servers),
        {'lighthouse_data'},
      );
    });

    test('respects ASCII word boundary to avoid partial prefix collision', () {
      expect(
        extractMentionedMcpServerIds('@bpstudio 帮我写BP', servers),
        {'bpstudio'},
      );
      expect(
        extractMentionedMcpServerIds('@bp 简写测试', servers),
        {'bp'},
      );
    });

    test('supports CJK mention even without trailing space', () {
      expect(
        extractMentionedMcpServerIds('@灯塔帮我查今日经营数据', servers),
        {'lighthouse'},
      );
    });

    test('ignores disabled servers and email addresses', () {
      expect(
        extractMentionedMcpServerIds('@停用服务 测试', servers),
        isEmpty,
      );
      expect(
        extractMentionedMcpServerIds('发邮件到 test@bpstudio.com', servers),
        isEmpty,
      );
    });
  });

  group('applyMcpMentionSelection', () {
    test('replaces active mention and appends trailing space', () {
      const value = TextEditingValue(
        text: '请用 @灯',
        selection: TextSelection.collapsed(offset: 5),
      );
      final mention = findActiveMcpMention(value.text, 5)!;
      final next = applyMcpMentionSelection(value, mention, servers.first);
      expect(next.text, '请用 @灯塔 ');
      expect(next.selection, const TextSelection.collapsed(offset: 7));
    });

    test('does not duplicate trailing space if one already exists', () {
      const value = TextEditingValue(
        text: '@灯 帮我查数据',
        selection: TextSelection.collapsed(offset: 2),
      );
      final mention = findActiveMcpMention(value.text, 2)!;
      final next = applyMcpMentionSelection(value, mention, servers.first);
      expect(next.text, '@灯塔 帮我查数据');
      expect(next.selection, const TextSelection.collapsed(offset: 4));
    });
  });
}

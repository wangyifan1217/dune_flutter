import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import 'dunes_kb_mcp_engine.dart';
import 'dunes_meeting_mcp_engine.dart';
import 'dunes_workbench_mcp_engine.dart';

class TurtleInlineMessage {
  const TurtleInlineMessage({
    required this.id,
    required this.role, // 'user' | 'assistant'
    required this.content,
    this.statusText = '',
    this.isStreaming = false,
    this.isError = false,
  });

  final String id;
  final String role;
  final String content;
  final String statusText;
  final bool isStreaming;
  final bool isError;

  TurtleInlineMessage copyWith({
    String? content,
    String? statusText,
    bool? isStreaming,
    bool? isError,
  }) {
    return TurtleInlineMessage(
      id: id,
      role: role,
      content: content ?? this.content,
      statusText: statusText ?? this.statusText,
      isStreaming: isStreaming ?? this.isStreaming,
      isError: isError ?? this.isError,
    );
  }
}

/// 轻量原地 Turtle 对话引擎：
/// 直连 `/conversations/turtle/v1/chat/completions`（SSE 流式 + Function Calling），
/// 复用了沙丘工作台、知识库、会议纪要 3 套本地 MCP 引擎，无需跳出到重型工作区，App/PC/Web 全端秒开。
class TurtleInlineChatService {
  TurtleInlineChatService({required this.session})
    : _workbenchMcp = DunesWorkbenchMcpEngine(originalSession: session),
      _kbMcp = DunesKbMcpEngine(originalSession: session),
      _meetingMcp = DunesMeetingMcpEngine(originalSession: session);

  final AuthSession session;
  final DunesWorkbenchMcpEngine _workbenchMcp;
  final DunesKbMcpEngine _kbMcp;
  final DunesMeetingMcpEngine _meetingMcp;

  final List<Map<String, dynamic>> _apiHistory = <Map<String, dynamic>>[];
  List<Map<String, dynamic>>? _cachedTools;
  final Map<String, dynamic> _toolOwners = <String, dynamic>{};

  void reset() {
    _apiHistory.clear();
  }

  void dispose() {
    unawaited(_workbenchMcp.close());
    _kbMcp.close();
    _meetingMcp.close();
  }

  Future<List<Map<String, dynamic>>> _loadTools() async {
    if (_cachedTools != null) return _cachedTools!;
    final tools = <Map<String, dynamic>>[];
    final engines = <dynamic>[_workbenchMcp, _kbMcp, _meetingMcp];
    for (final engine in engines) {
      try {
        final res = await engine.handleMessage({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/list',
        });
        if (res is Map &&
            res['result'] is Map &&
            res['result']['tools'] is List) {
          for (final raw in res['result']['tools'] as List) {
            if (raw is! Map) continue;
            final name = '${raw['name'] ?? ''}'.trim();
            if (name.isEmpty) continue;
            _toolOwners[name] = engine;
            tools.add({
              'type': 'function',
              'function': {
                'name': name,
                'description': '${raw['description'] ?? ''}',
                'parameters': raw['inputSchema'] is Map
                    ? raw['inputSchema']
                    : const {'type': 'object', 'properties': {}},
              },
            });
          }
        }
      } catch (_) {}
    }
    _cachedTools = tools;
    return tools;
  }

  Future<String> _executeTool(String name, Map<String, dynamic> args) async {
    final engine = _toolOwners[name];
    if (engine == null) {
      return '未找到工具：$name';
    }
    try {
      final res = await engine.handleMessage({
        'jsonrpc': '2.0',
        'id': DateTime.now().microsecondsSinceEpoch,
        'method': 'tools/call',
        'params': {'name': name, 'arguments': args},
      });
      if (res is Map &&
          res['result'] is Map &&
          res['result']['content'] is List) {
        final parts = <String>[];
        for (final item in res['result']['content'] as List) {
          if (item is Map && item['text'] != null) {
            parts.add('${item['text']}');
          }
        }
        return parts.join('\n');
      }
      if (res is Map && res['error'] is Map) {
        return '工具调用出错：${res['error']['message'] ?? res['error']}';
      }
      return jsonEncode(res);
    } catch (e) {
      return '工具执行异常：$e';
    }
  }

  String _friendlyToolLabel(String name) => switch (name) {
    'dunes_todos_list' => '正在查询待办审批…',
    'dunes_tasks_list' => '正在查询千机任务…',
    'dunes_task_detail' => '正在读取任务详情…',
    'dunes_proposals_list' => '正在查询提案列表…',
    'dunes_proposal_detail' => '正在读取提案与 SLA 详情…',
    'dunes_im_conversations_list' => '正在查找 IM 会话…',
    'dunes_im_messages_list' => '正在读取近期聊天记录…',
    'dunes_drive_search' => '正在检索企业微盘…',
    'dunes_org_directory_search' => '正在检索通讯录…',
    'dunes_kb_retrieve' || 'dunes_kb_search_documents' => '正在检索沙丘知识库…',
    'dunes_kb_read_document' => '正在精读知识库文档…',
    'dunes_meetings_list' || 'dunes_meetings_search' => '正在检索会议纪要…',
    'dunes_meetings_read' => '正在读取会议详情…',
    'dunes_task_create_draft' ||
    'dunes_task_batch_create_draft' ||
    'dunes_task_create_subtask_draft' ||
    'dunes_task_update_draft' => '正在生成任务确认卡片…',
    'dunes_im_send_draft' => '正在生成消息发送确认卡片…',
    'dunes_drive_save_note_draft' => '正在生成微盘保存确认卡片…',
    'dunes_kb_save_document_draft' => '正在生成知识库沉淀确认卡片…',
    _ => '正在调用沙丘能力…',
  };

  /// 发送一条消息并持续回调流式文本与工具状态。
  Future<String> send({
    required String userText,
    required void Function(String accumulatedText, String statusText) onDelta,
  }) async {
    if (_apiHistory.isEmpty) {
      _apiHistory.add({
        'role': 'system',
        'content':
            '你是沙丘内置的 Turtle 智能助手。回答要简洁、结论先行、结构清晰，使用中文。\n'
            '你可以直接调用沙丘工具查询当前用户的待办审批、千机任务、提案、会议纪要、知识库、企业微盘和 IM 会话。\n'
            '所有写操作（建任务、批量建任务、发 IM、存微盘、存知识库）必须调用对应的 *_draft 工具，生成底部确认卡片让用户人工点击确认。\n'
            '如果用户要求“把方案聊透 / 深度追问 / 压力测试”，请每次只聚焦 1 个最关键的上游决策点追问用户，并给出 2-3 个选项和你的推荐答案，直到形成《共识决策清单》。\n'
            '回答中可附带 [打开待办审批](dunes://screen/B1)、[打开千机任务](dunes://workbench/tasks) 等链接。',
      });
    }
    _apiHistory.add({'role': 'user', 'content': userText});

    final tools = await _loadTools();
    final base = session.apiBase.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/conversations/turtle/v1/chat/completions');

    final client = http.Client();
    try {
      var finalAnswer = '';
      for (var round = 0; round < 5; round++) {
        final req = http.Request('POST', uri)
          ..headers['Authorization'] = 'Bearer ${session.token}'
          ..headers['Content-Type'] = 'application/json'
          ..headers['Accept'] = 'text/event-stream'
          ..body = jsonEncode({
            'model': 'turtle-1.0-telos',
            'stream': true,
            'messages': _apiHistory,
            if (tools.isNotEmpty) 'tools': tools,
          });

        final streamed = await client
            .send(req)
            .timeout(const Duration(seconds: 60));
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          final errBody = await streamed.stream.bytesToString();
          throw Exception('Turtle 服务返回 ${streamed.statusCode}: $errBody');
        }

        final contentBuf = StringBuffer();
        final toolCallsByIndex = <int, Map<String, String>>{};
        final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();

        if (contentType.contains('text/event-stream')) {
          final lines = streamed.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter());
          await for (final line in lines) {
            final trimmed = line.trim();
            if (!trimmed.startsWith('data:')) continue;
            final payload = trimmed.substring(5).trim();
            if (payload.isEmpty || payload == '[DONE]') continue;
            Map<String, dynamic>? chunk;
            try {
              final decoded = jsonDecode(payload);
              if (decoded is Map<String, dynamic>) chunk = decoded;
            } catch (_) {}
            if (chunk == null) continue;
            final choices = chunk['choices'];
            if (choices is! List || choices.isEmpty) continue;
            final delta = choices.first is Map ? choices.first['delta'] : null;
            if (delta is! Map) continue;

            final textDelta = delta['content'];
            if (textDelta is String && textDelta.isNotEmpty) {
              contentBuf.write(textDelta);
              onDelta(contentBuf.toString(), '');
            }

            final tcList = delta['tool_calls'];
            if (tcList is List) {
              for (final rawTc in tcList) {
                if (rawTc is! Map) continue;
                final idx = (rawTc['index'] as num?)?.toInt() ?? 0;
                final entry = toolCallsByIndex.putIfAbsent(
                  idx,
                  () => {'id': '', 'name': '', 'arguments': ''},
                );
                if (rawTc['id'] is String && (rawTc['id'] as String).isNotEmpty) {
                  entry['id'] = rawTc['id'] as String;
                }
                final fn = rawTc['function'];
                if (fn is Map) {
                  if (fn['name'] is String &&
                      (fn['name'] as String).isNotEmpty) {
                    entry['name'] = (entry['name'] ?? '') + (fn['name'] as String);
                  }
                  if (fn['arguments'] is String &&
                      (fn['arguments'] as String).isNotEmpty) {
                    entry['arguments'] =
                        (entry['arguments'] ?? '') + (fn['arguments'] as String);
                  }
                }
              }
            }
          }
        } else {
          // 兼容非流式 JSON 响应
          final rawText = await streamed.stream.bytesToString();
          final decoded = jsonDecode(rawText);
          if (decoded is Map &&
              decoded['choices'] is List &&
              (decoded['choices'] as List).isNotEmpty) {
            final msg = decoded['choices'][0]['message'];
            if (msg is Map) {
              if (msg['content'] is String) {
                contentBuf.write(msg['content'] as String);
                onDelta(contentBuf.toString(), '');
              }
              if (msg['tool_calls'] is List) {
                var i = 0;
                for (final rawTc in msg['tool_calls'] as List) {
                  if (rawTc is! Map) continue;
                  final fn = rawTc['function'] is Map ? rawTc['function'] as Map : const {};
                  toolCallsByIndex[i++] = {
                    'id': '${rawTc['id'] ?? 'call_$i'}',
                    'name': '${fn['name'] ?? ''}',
                    'arguments': '${fn['arguments'] ?? '{}'}',
                  };
                }
              }
            }
          }
        }

        if (toolCallsByIndex.isEmpty) {
          finalAnswer = contentBuf.toString();
          _apiHistory.add({'role': 'assistant', 'content': finalAnswer});
          return finalAnswer;
        }

        // 执行本轮工具调用并继续下一轮
        final sortedKeys = toolCallsByIndex.keys.toList()..sort();
        final assistantToolCalls = <Map<String, dynamic>>[];
        for (final k in sortedKeys) {
          final tc = toolCallsByIndex[k]!;
          final callId = (tc['id'] ?? '').isNotEmpty ? tc['id']! : 'call_$k';
          assistantToolCalls.add({
            'id': callId,
            'type': 'function',
            'function': {
              'name': tc['name'] ?? '',
              'arguments': tc['arguments'] ?? '{}',
            },
          });
        }
        _apiHistory.add({
          'role': 'assistant',
          'content': contentBuf.toString(),
          'tool_calls': assistantToolCalls,
        });

        for (final tc in assistantToolCalls) {
          final fn = tc['function'] as Map<String, dynamic>;
          final name = '${fn['name'] ?? ''}';
          onDelta(contentBuf.toString(), _friendlyToolLabel(name));
          Map<String, dynamic> parsedArgs = const {};
          try {
            final decoded = jsonDecode('${fn['arguments'] ?? '{}'}');
            if (decoded is Map) {
              parsedArgs = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
          final toolResult = await _executeTool(name, parsedArgs);
          _apiHistory.add({
            'role': 'tool',
            'tool_call_id': tc['id'],
            'content': toolResult,
          });
        }
        onDelta(contentBuf.toString(), '正在整理回答…');
      }

      return finalAnswer;
    } finally {
      client.close();
    }
  }
}

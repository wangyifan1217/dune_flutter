import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;

import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../dunes_requirement/dunes_requirement_service.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;
import 'turtle_bridge.dart';

/// 沙丘需求 MCP 引擎：让内部员工在 Turtle 中对话式提报沙丘产品需求（支持确认卡片上传图片）、
/// 自动查重、对已有需求 +1 附议/补充场景、以及查询自己提报的需求进度。
class DunesRequirementMcpEngine implements InMemoryMcpEngine {
  DunesRequirementMcpEngine({required this.originalSession});

  static const String serverId = 'dunes_requirement';
  static const String serverName = '沙丘需求';

  final AuthSession originalSession;
  bool _closed = false;

  @override
  Future<dynamic> handleMessage(dynamic message) async {
    if (_closed) return null;
    if (message is List) {
      final responses = <dynamic>[];
      for (final item in message) {
        final result = await _handle(item);
        if (result != null) responses.add(result);
      }
      return responses;
    }
    return _handle(message);
  }

  Future<Map<String, dynamic>?> _handle(dynamic raw) async {
    if (raw is! Map || raw.keys.any((k) => k is! String)) {
      return _rpcError(null, -32600, 'Invalid Request');
    }
    final id = raw['id'];
    final method = '${raw['method'] ?? ''}';
    final params = raw['params'] is Map
        ? Map<String, dynamic>.from(raw['params'] as Map)
        : const <String, dynamic>{};

    switch (method) {
      case 'initialize':
        return _rpc(id, {
          'serverInfo': {'name': serverName, 'version': '1.0.0'},
          'protocolVersion': '2024-11-05',
          'capabilities': {
            'tools': {'listChanged': false},
          },
        });
      case 'notifications/initialized':
        return null;
      case 'ping':
        return _rpc(id, {});
      case 'tools/list':
        return _rpc(id, {'tools': _tools});
      case 'tools/call':
        final name = '${params['name'] ?? ''}';
        final args = params['arguments'] is Map
            ? Map<String, dynamic>.from(params['arguments'] as Map)
            : const <String, dynamic>{};
        return _rpc(id, await _call(name, args));
      default:
        return id == null ? null : _rpcError(id, -32601, 'Method not found');
    }
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> args,
  ) async {
    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session)) {
      return _error('沙丘登录状态已失效，请重新登录。');
    }
    final activeSession = session!;
    final svc = DunesRequirementService(activeSession);

    try {
      switch (name) {
        case 'dunes_req_search_similar':
          final q = '${args['keyword'] ?? args['q'] ?? ''}'.trim();
          final module = '${args['module'] ?? ''}'.trim();
          final items = await svc.searchSimilar(q: q, module: module);
          if (items.isEmpty) {
            return _ok('未找到相似的沙丘需求，可以直接整理后调用 dunes_req_submit 提交新需求。');
          }
          final lines = <String>['在「沙丘需求池」找到 ${items.length} 条相似需求：'];
          for (final it in items) {
            lines.add(
              '- #${it.id}【${dunesReqStatusLabel(it.status)} · ${dunesReqModuleLabel(it.module)} · ${it.voteCount}人支持】${it.title}（提报人：${it.creatorName}，${it.createdAt}）',
            );
          }
          lines.add('可询问用户是否直接对其中某条调用 dunes_req_upvote_or_comment 进行 +1 附议或补充场景，或仍提交新需求。');
          return _ok(lines.join('\n'));

        case 'dunes_req_submit':
          final title = '${args['title'] ?? ''}'.trim();
          if (title.isEmpty) {
            return _error('请先提供清晰的需求标题（title）。');
          }
          final reqType = '${args['reqType'] ?? 'feature'}'.trim();
          final module = '${args['module'] ?? 'other'}'.trim();
          final description = '${args['description'] ?? ''}'.trim();
          final expectedEffect = '${args['expectedEffect'] ?? ''}'.trim();
          final priority = '${args['priority'] ?? 'mid'}'.trim();
          final presetImages = <DunesReqImage>[];
          if (args['images'] is List) {
            for (final rawImg in args['images'] as List) {
              if (rawImg is Map) {
                final m = Map<String, dynamic>.from(rawImg);
                final u = '${m['url'] ?? ''}'.trim();
                final k = '${m['objectKey'] ?? ''}'.trim();
                if (u.isNotEmpty || k.isNotEmpty) {
                  presetImages.add(
                    DunesReqImage(
                      url: u,
                      objectKey: k,
                      name: '${m['name'] ?? ''}'.trim(),
                    ),
                  );
                }
              } else if (rawImg is String && rawImg.trim().isNotEmpty) {
                presetImages.add(DunesReqImage(url: rawImg.trim()));
              }
            }
          }

          final actionId =
              'dunes_req_${DateTime.now().microsecondsSinceEpoch}';
          TurtleBridge.instance.enqueuePendingAction(
            TurtlePendingAction(
              id: actionId,
              kind: 'submit_dunes_requirement',
              title: '提交沙丘需求',
              summary: title,
              supportsImageUpload: true,
              details: {
                '标题': title,
                '类型': dunesReqTypeLabel(reqType),
                '所属模块': dunesReqModuleLabel(module),
                '优先级': dunesReqPriorityLabel(priority),
                if (description.isNotEmpty) '背景痛点': description,
                if (expectedEffect.isNotEmpty) '期望效果': expectedEffect,
              },
              imageExecutor: (uploadedImages) async {
                final allImages = <DunesReqImage>[
                  ...presetImages,
                  ...uploadedImages.map(
                    (m) => DunesReqImage(
                      url: m['url'] ?? '',
                      objectKey: m['objectKey'] ?? '',
                      name: m['name'] ?? '',
                    ),
                  ),
                ];
                final created = await svc.createRequirement(
                  title: title,
                  reqType: reqType,
                  module: module,
                  description: description,
                  expectedEffect: expectedEffect,
                  priority: priority,
                  source: 'turtle',
                  images: allImages,
                );
                final imgHint = created.images.isNotEmpty
                    ? '（附 ${created.images.length} 张图片）'
                    : '';
                return '已提交至沙丘需求池 #${created.id}$imgHint';
              },
            ),
          );
          return _ok(
            '已在页面底部生成「提交沙丘需求」确认卡片（标题：$title）。\n'
            '请提醒用户：可以在确认卡片上点击「添加图片」上传截图，确认无误后点击「确认执行」即可进入沙丘需求池。',
          );

        case 'dunes_req_upvote_or_comment':
          final reqId = (args['requirementId'] as num?)?.toInt() ?? 0;
          if (reqId <= 0) {
            return _error('请提供有效的 requirementId。');
          }
          final upvote = args['upvote'] != false;
          final comment = '${args['comment'] ?? ''}'.trim();
          final results = <String>[];
          if (upvote) {
            final res = await svc.toggleVote(reqId);
            results.add(
              res.hasVoted
                  ? '已为需求 #$reqId 点赞 +1（当前共 ${res.voteCount} 人支持）'
                  : '已取消对需求 #$reqId 的 +1（当前共 ${res.voteCount} 人支持）',
            );
          }
          if (comment.isNotEmpty) {
            await svc.addComment(reqId, content: comment);
            results.add('已补充说明到需求 #$reqId');
          }
          if (results.isEmpty) {
            return _error('请指定 upvote 或 comment。');
          }
          return _ok(results.join('；'));

        case 'dunes_req_my_list':
          final items = await svc.fetchMine();
          if (items.isEmpty) {
            return _ok('你目前还没有提交过沙丘需求。有想法随时告诉我，我帮你整理提交！');
          }
          final lines = <String>['你已提交 ${items.length} 条沙丘需求：'];
          for (final it in items) {
            final reply = it.officialReply.isNotEmpty
                ? ' ｜ 官方回复：${it.officialReply}'
                : '';
            final imgNote = it.images.isNotEmpty ? '（${it.images.length}图）' : '';
            lines.add(
              '- #${it.id}【${dunesReqStatusLabel(it.status)}】${it.title}$imgNote（${dunesReqModuleLabel(it.module)} · ${it.voteCount}人支持 · ${it.createdAt}）$reply',
            );
          }
          return _ok(lines.join('\n'));

        default:
          return _error('未知沙丘需求工具：$name');
      }
    } catch (e) {
      return _error('沙丘需求操作失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
  }

  static Map<String, dynamic> _ok(String text) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
  };

  static Map<String, dynamic> _error(String text) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'isError': true,
  };

  static Map<String, dynamic> _rpc(dynamic id, Map<String, dynamic> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, dynamic> _rpcError(dynamic id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  static const List<Map<String, dynamic>> _tools = [
    {
      'name': 'dunes_req_search_similar',
      'description':
          '在「沙丘需求池」搜索相似需求（提交新需求前建议先查重，避免重复提报；若已有相似需求可建议用户 +1 附议）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'keyword': {'type': 'string', 'description': '搜索关键词，如「审批搜索」「微盘筛选」'},
          'module': {
            'type': 'string',
            'description':
                '可选模块过滤：approval/im/meeting/kb/drive/tag4/turtle/workbench/other',
          },
        },
      },
    },
    {
      'name': 'dunes_req_submit',
      'description':
          '向「沙丘需求池」提交一条结构化沙丘产品需求（会生成人工确认卡片，用户可在卡片上直接上传多张截图/图片后再确认提交，不会静默落库）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string', 'description': '简洁明确的需求标题（必填）'},
          'reqType': {
            'type': 'string',
            'enum': ['feature', 'ux', 'bug', 'data', 'ai'],
            'description': '需求类型：feature(新功能)/ux(体验优化)/bug(Bug反馈)/data(数据报表)/ai(AI能力)',
          },
          'module': {
            'type': 'string',
            'enum': [
              'approval',
              'im',
              'meeting',
              'kb',
              'drive',
              'tag4',
              'turtle',
              'workbench',
              'other',
            ],
            'description': '所属沙丘模块',
          },
          'description': {'type': 'string', 'description': '当前痛点、复现步骤或使用场景'},
          'expectedEffect': {'type': 'string', 'description': '期望改成的效果或目标'},
          'priority': {
            'type': 'string',
            'enum': ['high', 'mid', 'low'],
            'description': '建议优先级：high/mid/low',
          },
        },
        'required': ['title'],
      },
    },
    {
      'name': 'dunes_req_upvote_or_comment',
      'description': '对「沙丘需求池」中已有需求进行 +1 附议支持，或补充使用场景说明。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'requirementId': {'type': 'integer', 'description': '需求 ID（必填）'},
          'upvote': {'type': 'boolean', 'description': '是否 +1 支持，默认 true'},
          'comment': {'type': 'string', 'description': '可选的补充说明/使用场景'},
        },
        'required': ['requirementId'],
      },
    },
    {
      'name': 'dunes_req_my_list',
      'description': '查询当前用户提交过的所有沙丘需求及处理进度、官方回复。',
      'inputSchema': {'type': 'object', 'properties': {}},
    },
  ];
}

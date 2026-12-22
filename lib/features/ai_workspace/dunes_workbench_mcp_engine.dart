import 'dart:convert';
import 'dart:typed_data';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../drive/native_drive_service.dart';
import '../kb/native_kb_service.dart';
import '../tasks/native_task_quick_create.dart';
import '../tasks/task_api.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;
import 'turtle_bridge.dart';

/// 沙丘业务双向互通 MCP 引擎：
/// - 只读查询：待办审批、千机任务、IM 会话与消息、企业微盘、通讯录、周报
/// - 写操作（二次确认护栏）：创建千机任务、发送 IM 消息、保存文档到企业微盘
/// 严格携带当前用户的 AuthSession JWT，完全复用沙丘既有权限体系。
class DunesWorkbenchMcpEngine implements InMemoryMcpEngine {
  DunesWorkbenchMcpEngine({required this.originalSession, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const serverId = 'dunes_workbench';
  static const serverName = '沙丘工作台与协作';

  final AuthSession originalSession;
  final http.Client _client;
  final bool _ownsClient;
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
    final request = Map<String, dynamic>.from(raw);
    final id = request['id'];
    final method = request['method'];
    try {
      final params = request['params'] is Map
          ? Map<String, dynamic>.from(request['params'] as Map)
          : <String, dynamic>{};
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
          final args = params['arguments'] is Map
              ? Map<String, dynamic>.from(params['arguments'] as Map)
              : <String, dynamic>{};
          return _rpc(
            id,
            await _call('${params['name'] ?? ''}', args).timeout(
              const Duration(seconds: 25),
              onTimeout: () => _error('请求沙丘服务超时，请稍后重试。'),
            ),
          );
        default:
          return id == null ? null : _rpcError(id, -32601, 'Method not found');
      }
    } catch (_) {
      return _rpcError(id, -32603, 'Invalid request');
    }
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> args,
  ) async {
    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session)) {
      return _error('沙丘登录状态已失效，请重新登录后再试。');
    }
    final activeSession = session!;

    try {
      switch (name) {
        case 'dunes_todos_list':
          return await _listTodos(activeSession, args);
        case 'dunes_tasks_list':
          return await _listTasks(activeSession, args);
        case 'dunes_task_detail':
          return await _getTaskDetail(activeSession, args);
        case 'dunes_proposals_list':
          return await _listProposals(activeSession, args);
        case 'dunes_proposal_detail':
          return await _getProposalDetail(activeSession, args);
        case 'dunes_im_conversations_list':
          return await _listImConversations(activeSession, args);
        case 'dunes_im_messages_list':
          return await _listImMessages(activeSession, args);
        case 'dunes_drive_search':
          return await _searchDrive(activeSession, args);
        case 'dunes_org_directory_search':
          return await _searchDirectory(activeSession, args);
        case 'dunes_task_create_draft':
          return await _draftCreateTask(activeSession, args);
        case 'dunes_task_batch_create_draft':
          return await _draftBatchCreateTasks(activeSession, args);
        case 'dunes_task_update_draft':
          return await _draftUpdateTask(activeSession, args);
        case 'dunes_task_create_subtask_draft':
          return await _draftCreateSubtask(activeSession, args);
        case 'dunes_im_send_draft':
          return await _draftSendIm(activeSession, args);
        case 'dunes_drive_save_note_draft':
          return await _draftSaveDriveNote(activeSession, args);
        case 'dunes_kb_save_document_draft':
          return await _draftSaveKbDocument(activeSession, args);
        default:
          return _error('未知工具: $name');
      }
    } catch (e) {
      return _error('调用沙丘服务失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<Map<String, dynamic>> _listTodos(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final status = (args['status'] ?? 'PENDING').toString().trim().toUpperCase();
    final resp = await dunesHttpGet(
      session,
      '/todos?status=${Uri.encodeQueryComponent(status)}',
      client: _client,
    );
    final data = _unwrapData(resp);
    final rawList = data is List
        ? data
        : (data is Map && data['items'] is List ? data['items'] as List : const []);
    final limit = _clampInt(args['limit'], 20, 1, 50);
    final items = rawList.take(limit).map((item) {
      if (item is! Map) return item;
      return {
        'id': item['id'],
        'title': item['title'] ?? item['summary'] ?? '',
        'businessType': item['businessType'] ?? item['type'] ?? '',
        'businessId': item['businessId'],
        'status': item['status'] ?? '',
        'applicantName': item['applicantName'] ?? item['initiatorName'] ?? '',
        'createdAt': item['createdAt'] ?? '',
      };
    }).toList(growable: false);

    return _okJson({
      'total': rawList.length,
      'items': items,
    });
  }

  Future<Map<String, dynamic>> _listTasks(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final scope = (args['scope'] ?? 'mine').toString().trim();
    final q = (args['keyword'] ?? '').toString().trim();
    final status = (args['status'] ?? '').toString().trim();
    final size = _clampInt(args['limit'], 20, 1, 50);
    final params = <String, String>{
      'scope': scope.isEmpty ? 'mine' : scope,
      'page': '${_clampInt(args['page'], 0, 0, 1000)}',
      if (args['from_date'] != null) 'dateFrom': '${args['from_date']}',
      if (args['to_date'] != null) 'dateTo': '${args['to_date']}',
      'size': '$size',
      if (q.isNotEmpty) 'q': q,
      if (status.isNotEmpty) 'status': status,
    };
    final resp = await dunesHttpGet(
      session,
      '/qianji/tasks?${Uri(queryParameters: params).query}',
      client: _client,
    );
    final data = _unwrapData(resp);
    final rawList = data is Map && data['items'] is List
        ? data['items'] as List
        : (data is List ? data : const []);
    final items = rawList.take(size).map((item) {
      if (item is! Map) return item;
      return {
        'id': item['id'],
        'title': item['title'] ?? '',
        'status': item['status'] ?? '',
        'priority': item['priority'] ?? '',
        'ownerName': item['ownerName'] ?? '',
        'dueDate': item['dueDate'] ?? item['dueAt'] ?? '',
        'startAt': item['startAt'],
        'completedAt': item['completedAt'],
      };
    }).toList(growable: false);

    return _okJson({
      'total': data is Map ? (data['total'] ?? rawList.length) : rawList.length,
      'items': items,
    });
  }

  Future<Map<String, dynamic>> _getTaskDetail(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final taskId = _parseInt(args['task_id']);
    if (taskId <= 0) {
      return _error('请提供有效的 task_id。');
    }
    final resp = await dunesHttpGet(
      session,
      '/qianji/tasks/$taskId',
      client: _client,
    );
    final data = _unwrapData(resp);
    return _okJson({
      'task': data,
    });
  }

  Future<Map<String, dynamic>> _listProposals(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final q = (args['keyword'] ?? '').toString().trim();
    final status = (args['status'] ?? '').toString().trim();
    final size = _clampInt(args['limit'], 20, 1, 50);
    final params = <String, String>{
      'page': '0',
      'size': '$size',
      if (q.isNotEmpty) 'q': q,
      if (status.isNotEmpty) 'status': status,
    };
    final resp = await dunesHttpGet(
      session,
      '/proposal-intakes?${Uri(queryParameters: params).query}',
      client: _client,
    );
    final data = _unwrapData(resp);
    final rawList = data is Map && data['items'] is List
        ? data['items'] as List
        : (data is List ? data : const []);
    final items = rawList.take(size).map((item) {
      if (item is! Map) return item;
      return {
        'id': item['id'],
        'proposalNo': item['proposalNo'] ?? item['code'] ?? '',
        'title': item['title'] ?? item['projectName'] ?? item['customerName'] ?? '',
        'customerName': item['customerName'] ?? '',
        'status': item['status'] ?? '',
        'ownerName': item['ownerName'] ?? item['createdByName'] ?? '',
        'totalAmount': item['totalAmount'] ?? item['quoteAmount'] ?? '',
        'updatedAt': item['updatedAt'] ?? '',
      };
    }).toList(growable: false);

    return _okJson({
      'total': data is Map ? (data['total'] ?? rawList.length) : rawList.length,
      'items': items,
      'hint': '如需查看完整成本毛利与 SLA 超时情况，请调用 dunes_proposal_detail。',
    });
  }

  Future<Map<String, dynamic>> _getProposalDetail(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final id = _parseInt(args['proposal_id']);
    if (id <= 0) {
      return _error('请提供有效的 proposal_id。');
    }
    final detailResp = await dunesHttpGet(
      session,
      '/proposal-intakes/$id',
      client: _client,
    );
    final detail = _unwrapData(detailResp);
    dynamic sla;
    try {
      final slaResp = await dunesHttpGet(
        session,
        '/proposal-intakes/$id/sla',
        client: _client,
      );
      if (slaResp.statusCode >= 200 && slaResp.statusCode < 300) {
        sla = _unwrapData(slaResp);
      }
    } catch (_) {}

    return _okJson({
      'proposal': detail,
      if (sla != null) 'sla': sla,
      'hint': '可结合知识库检索历史同类案例对标风险与毛利；如发现超时卡点，可调用 dunes_im_send_draft 生成催办卡片。',
    });
  }

  Future<int> _resolveOwnerIdByName(
    AuthSession session,
    String ownerName,
  ) async {
    final needle = ownerName.trim();
    if (needle.isEmpty) return 0;
    try {
      final matches = await TaskApi(session).searchColleagues(needle);
      if (matches.isEmpty) return 0;
      for (final m in matches) {
        if (m.displayName.trim() == needle) return m.id;
      }
      return matches.first.id;
    } catch (_) {
      return 0;
    }
  }

  Future<Map<String, dynamic>> _listImConversations(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final q = (args['keyword'] ?? '').toString().trim();
    final path = q.isEmpty
        ? '/conversations'
        : '/conversations?q=${Uri.encodeQueryComponent(q)}';
    final resp = await dunesHttpGet(session, path, client: _client);
    final data = _unwrapData(resp);
    final rawList = data is List
        ? data
        : (data is Map && data['items'] is List ? data['items'] as List : const []);
    final limit = _clampInt(args['limit'], 20, 1, 40);
    final items = rawList.take(limit).map((item) {
      if (item is! Map) return item;
      return {
        'id': item['id'],
        'title': item['title'] ?? item['name'] ?? '',
        'type': item['type'] ?? '',
        'unreadCount': item['unreadCount'] ?? 0,
        'lastMessagePreview': item['lastMessagePreview'] ?? item['lastMessage'] ?? '',
        'updatedAt': item['updatedAt'] ?? '',
      };
    }).toList(growable: false);

    return _okJson({
      'total': rawList.length,
      'items': items,
      'hint': '如需查看某个会话的具体聊天记录，请用对应的 id 调用 dunes_im_messages_list。',
    });
  }

  Future<Map<String, dynamic>> _listImMessages(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final convId = _parseInt(args['conversation_id']);
    if (convId <= 0) {
      return _error('请提供有效的 conversation_id（可先调用 dunes_im_conversations_list 获取）。');
    }
    final size = _clampInt(args['limit'], 25, 1, 50);
    final resp = await dunesHttpGet(
      session,
      '/conversations/$convId/messages?size=$size',
      client: _client,
    );
    final data = _unwrapData(resp);
    final rawList = data is List
        ? data
        : (data is Map && data['items'] is List ? data['items'] as List : const []);
    final items = rawList.take(size).map((item) {
      if (item is! Map) return item;
      return {
        'id': item['id'],
        'senderName': item['senderName'] ?? item['senderDisplayName'] ?? '',
        'content': item['content'] ?? item['text'] ?? '',
        'msgType': item['msgType'] ?? item['type'] ?? 'TEXT',
        'createdAt': item['createdAt'] ?? '',
      };
    }).toList(growable: false);

    return _okJson({
      'conversationId': convId,
      'count': items.length,
      'messages': items,
    });
  }

  Future<Map<String, dynamic>> _searchDrive(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final q = (args['keyword'] ?? '').toString().trim();
    final spacesResp = await dunesHttpGet(session, '/drive/spaces', client: _client);
    final spacesData = _unwrapData(spacesResp);
    final spaces = spacesData is List ? spacesData : const [];

    final targetSpaces = spaces
        .take(6)
        .whereType<Map>()
        .where((s) => s['id'] != null)
        .toList(growable: false);
    final perSpaceItems = await Future.wait(
      targetSpaces.map((s) async {
        final sid = s['id'];
        final params = <String, String>{
          'spaceId': '$sid',
          if (q.isNotEmpty) 'q': q,
        };
        try {
          final itemsResp = await dunesHttpGet(
            session,
            '/drive/items?${Uri(queryParameters: params).query}',
            client: _client,
          );
          final itemsData = _unwrapData(itemsResp);
          final list = itemsData is List ? itemsData : const [];
          return [
            for (final it in list.take(10))
              if (it is Map)
                <String, dynamic>{
                  'id': it['id'],
                  'spaceName': s['name'] ?? '',
                  'name': it['name'] ?? '',
                  'isFolder': it['isFolder'] == true || it['kind'] == 'FOLDER',
                  'sizeBytes': it['sizeBytes'] ?? 0,
                  'updatedAt': it['updatedAt'] ?? '',
                },
          ];
        } catch (_) {
          return const <Map<String, dynamic>>[];
        }
      }),
    );
    final matchedItems = <Map<String, dynamic>>[
      for (final batch in perSpaceItems) ...batch,
    ];

    return _okJson({
      'spacesCount': spaces.length,
      'items': matchedItems.take(25).toList(growable: false),
    });
  }

  Future<Map<String, dynamic>> _searchDirectory(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final q = (args['keyword'] ?? '').toString().trim();
    final path = q.isEmpty
        ? '/drive/users'
        : '/drive/users?q=${Uri.encodeQueryComponent(q)}';
    final resp = await dunesHttpGet(session, path, client: _client);
    final data = _unwrapData(resp);
    final list = data is List ? data : const [];
    final items = list.take(25).map((u) {
      if (u is! Map) return u;
      return {
        'id': u['id'],
        'displayName': u['displayName'] ?? u['name'] ?? '',
        'departmentName': u['departmentName'] ?? '',
      };
    }).toList(growable: false);
    return _okJson({'total': list.length, 'users': items});
  }

  /// 安全写操作 1：生成「创建千机任务」确认卡片，由用户点击确认后才真正调用 TaskApi.createMain。
  Future<Map<String, dynamic>> _draftCreateTask(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final title = (args['title'] ?? '').toString().trim();
    if (title.isEmpty) {
      return _error('请提供任务标题 title。');
    }
    final description = (args['description'] ?? '').toString().trim();
    final priority = (args['priority'] ?? 'MEDIUM').toString().trim().toUpperCase();
    final dueDate = (args['due_date'] ?? '').toString().trim();
    final ownerName = (args['owner_name'] ?? '').toString().trim();
    var ownerId = _parseInt(args['owner_id']);
    if (ownerId <= 0 && ownerName.isNotEmpty) {
      ownerId = await _resolveOwnerIdByName(session, ownerName);
    }

    final actionId = 'task_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'create_task',
        title: '创建千机任务',
        summary: title,
        details: {
          '任务标题': title,
          if (description.isNotEmpty) '任务说明': description,
          '优先级': priority,
          if (dueDate.isNotEmpty) '截止日期': dueDate,
          if (ownerName.isNotEmpty)
            '负责人': ownerId > 0 ? '$ownerName (已匹配)' : '$ownerName (未匹配，将归属本人)',
          if (ownerName.isEmpty && ownerId > 0) '负责人 ID': '$ownerId',
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final now = DateTime.now();
          final dueAt = _parseDueAt(dueDate) ?? now.add(const Duration(days: 3));
          final body = buildTaskQuickCreateBody(
            title: title,
            description: description,
            startAt: now,
            dueAt: dueAt,
            ownerUserId: ownerId > 0 ? ownerId : current.userId,
            asMain: true,
            position: current.jobTitle,
          );
          final created = await TaskApi(current).createMain(body);
          return '已创建千机任务「${created.title}」';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'resolvedOwnerId': ownerId,
      'message': '已在页面底部生成「创建千机任务」确认卡片，请提醒用户核对信息后点击「确认执行」。',
    });
  }

  /// 安全写操作（批量）：会议纪要 / 方案拆解一次生成多条千机任务，用户勾选后一键批量落库。
  Future<Map<String, dynamic>> _draftBatchCreateTasks(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final rawTasks = args['tasks'];
    if (rawTasks is! List || rawTasks.isEmpty) {
      return _error('请提供非空的 tasks 数组。');
    }
    final sourceLabel = (args['source_label'] ?? '批量拆解任务').toString().trim();

    final parsedItems = <({
      String itemId,
      String title,
      String description,
      String priority,
      String dueDate,
      String ownerName,
      int ownerId,
    })>[];

    var idx = 0;
    for (final raw in rawTasks.take(15)) {
      if (raw is! Map) continue;
      final title = (raw['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      idx++;
      final desc = (raw['description'] ?? '').toString().trim();
      final prio = (raw['priority'] ?? 'MEDIUM').toString().trim().toUpperCase();
      final due = (raw['due_date'] ?? '').toString().trim();
      final ownerName = (raw['owner_name'] ?? '').toString().trim();
      var ownerId = _parseInt(raw['owner_id']);
      if (ownerId <= 0 && ownerName.isNotEmpty) {
        ownerId = await _resolveOwnerIdByName(session, ownerName);
      }
      parsedItems.add((
        itemId: 'b_$idx',
        title: title,
        description: desc,
        priority: prio,
        dueDate: due,
        ownerName: ownerName,
        ownerId: ownerId,
      ));
    }

    if (parsedItems.isEmpty) {
      return _error('tasks 中没有包含有效 title 的任务。');
    }

    final batchUiItems = parsedItems.map((it) {
      final parts = <String>[
        if (it.ownerName.isNotEmpty)
          '负责人: ${it.ownerName}${it.ownerId > 0 ? '' : '(归本人)'}',
        if (it.dueDate.isNotEmpty) '截止: ${it.dueDate}',
        '优先级: ${it.priority}',
      ];
      return TurtleBatchActionItem(
        id: it.itemId,
        title: it.title,
        subtitle: parts.join(' · '),
      );
    }).toList(growable: false);

    final actionId = 'batch_task_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'batch_create_task',
        title: '批量创建千机任务（$sourceLabel）',
        summary: '共 ${parsedItems.length} 条待确认',
        details: const {},
        batchItems: batchUiItems,
        batchExecutor: (selectedIds) async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final api = TaskApi(current);
          final selectedSet = selectedIds.toSet();
          final now = DateTime.now();
          var createdCount = 0;
          for (final it in parsedItems) {
            if (!selectedSet.contains(it.itemId)) continue;
            final dueAt =
                _parseDueAt(it.dueDate) ?? now.add(const Duration(days: 3));
            final body = buildTaskQuickCreateBody(
              title: it.title,
              description: it.description,
              startAt: now,
              dueAt: dueAt,
              ownerUserId: it.ownerId > 0 ? it.ownerId : current.userId,
              asMain: true,
              position: current.jobTitle,
            );
            await api.createMain(body);
            createdCount++;
          }
          return '已成功批量创建 $createdCount 条千机任务';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'count': parsedItems.length,
      'message': '已在页面底部生成批量创建千机任务确认清单（共 ${parsedItems.length} 条），请提醒用户勾选后点击「确认批量执行」。',
    });
  }

  /// 安全写操作：更新已有千机任务（状态 / 截止日 / 说明）。
  Future<Map<String, dynamic>> _draftUpdateTask(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final taskId = _parseInt(args['task_id']);
    if (taskId <= 0) return _error('请提供有效的 task_id。');
    final taskTitle = (args['task_title'] ?? '任务 #$taskId').toString().trim();
    final status = (args['status'] ?? '').toString().trim().toUpperCase();
    final dueDate = (args['due_date'] ?? '').toString().trim();
    final description = (args['description'] ?? '').toString().trim();
    if (status.isEmpty && dueDate.isEmpty && description.isEmpty) {
      return _error('请至少提供一个要更新的字段（status / due_date / description）。');
    }

    final actionId = 'upd_task_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'update_task',
        title: '更新千机任务',
        summary: taskTitle,
        details: {
          '目标任务': '$taskTitle (#$taskId)',
          if (status.isNotEmpty) '新状态': status,
          if (dueDate.isNotEmpty) '新截止日': dueDate,
          if (description.isNotEmpty) '更新说明': description,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final body = <String, dynamic>{
            if (status.isNotEmpty) 'status': status,
            if (dueDate.isNotEmpty) 'dueDate': dueDate,
            if (description.isNotEmpty) 'description': description,
          };
          await TaskApi(current).patchTask(taskId, body);
          return '已更新千机任务「$taskTitle」';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'message': '已在页面底部生成「更新千机任务」确认卡片，请提醒用户确认执行。',
    });
  }

  /// 安全写操作：为已有千机任务拆分子任务。
  Future<Map<String, dynamic>> _draftCreateSubtask(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final parentId = _parseInt(args['parent_task_id']);
    final title = (args['title'] ?? '').toString().trim();
    if (parentId <= 0 || title.isEmpty) {
      return _error('请提供有效的 parent_task_id 和子任务标题 title。');
    }
    final parentTitle = (args['parent_title'] ?? '主任务 #$parentId').toString().trim();
    final dueDate = (args['due_date'] ?? '').toString().trim();
    final ownerName = (args['owner_name'] ?? '').toString().trim();
    var ownerId = _parseInt(args['owner_id']);
    if (ownerId <= 0 && ownerName.isNotEmpty) {
      ownerId = await _resolveOwnerIdByName(session, ownerName);
    }

    final actionId = 'subtask_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'create_subtask',
        title: '创建千机子任务',
        summary: title,
        details: {
          '所属主任务': '$parentTitle (#$parentId)',
          '子任务标题': title,
          if (ownerName.isNotEmpty) '负责人': ownerName,
          if (dueDate.isNotEmpty) '截止日期': dueDate,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final now = DateTime.now();
          final dueAt = _parseDueAt(dueDate) ?? now.add(const Duration(days: 3));
          final body = buildTaskQuickCreateBody(
            title: title,
            description: title,
            startAt: now,
            dueAt: dueAt,
            ownerUserId: ownerId > 0 ? ownerId : current.userId,
            asMain: false,
            groupId: parentId,
            position: current.jobTitle,
          );
          final created = await TaskApi(current).createSubtask(parentId, body);
          return '已创建子任务「${created.title}」';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'message': '已在页面底部生成「创建千机子任务」确认卡片，请提醒用户确认执行。',
    });
  }

  /// 安全写操作 2：生成「发送 IM 消息」确认卡片，用户点确认才发送。
  Future<Map<String, dynamic>> _draftSendIm(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    final convId = _parseInt(args['conversation_id']);
    final convTitle = (args['conversation_title'] ?? '会话 #$convId').toString().trim();
    final content = (args['content'] ?? '').toString().trim();
    if (convId <= 0 || content.isEmpty) {
      return _error('请提供有效的 conversation_id 和消息正文 content。');
    }

    final actionId = 'im_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'send_im',
        title: '发送沙丘 IM 消息',
        summary: '发往「$convTitle」',
        details: {
          '目标会话': '$convTitle (#$convId)',
          '消息内容': content,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final resp = await dunesHttpPost(
            current,
            '/conversations/$convId/messages',
            body: jsonEncode({'kind': 'TEXT', 'bodyText': content}),
          );
          if (resp.statusCode < 200 || resp.statusCode >= 300) {
            throw Exception('发送失败 (${resp.statusCode})');
          }
          return '已发送消息到「$convTitle」';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'message': '已在页面底部生成「发送 IM 消息」确认卡片，请提醒用户核对内容后点击「确认执行」。',
    });
  }

  /// 安全写操作 3：生成「保存到企业微盘」确认卡片，支持 Markdown / HTML / TXT / JSON / CSV 等文本或网页文件上传至微盘。
  Future<Map<String, dynamic>> _draftSaveDriveNote(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    var fileName = (args['file_name'] ?? '').toString().trim();
    final content = (args['content'] ?? '').toString().trim();
    final spaceNameHint = (args['space_name'] ?? '').toString().trim();
    if (fileName.isEmpty || content.isEmpty) {
      return _error('请提供文件名 file_name 和文档内容 content。');
    }
    final lowerContent = content.toLowerCase();
    final looksLikeHtml =
        lowerContent.startsWith('<!doctype html') ||
        lowerContent.startsWith('<html') ||
        (lowerContent.contains('<html') && lowerContent.contains('</html>'));
    if (!fileName.contains('.')) {
      fileName = looksLikeHtml ? '$fileName.html' : '$fileName.md';
    }
    final mimeType = _inferDriveTextMimeType(fileName, looksLikeHtml: looksLikeHtml);
    final rawBytes = Uint8List.fromList(utf8.encode(content));
    final sizeLabel = rawBytes.length < 1024
        ? '${rawBytes.length} B'
        : '${(rawBytes.length / 1024).toStringAsFixed(1)} KB';

    final actionId = 'drive_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'save_drive',
        title: '保存到企业微盘',
        summary: fileName,
        downloadFileName: fileName,
        downloadBytes: rawBytes,
        details: {
          '文件名': fileName,
          '文件类型': mimeType.startsWith('text/html') ? 'HTML 交互网页' : mimeType,
          '大小': sizeLabel,
          if (spaceNameHint.isNotEmpty) '目标空间': spaceNameHint,
          '内容预览': content.length > 120 ? '${content.substring(0, 120)}…' : content,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final drive = NativeDriveService(session: current);
          final spaces = await drive.fetchSpaces();
          if (spaces.isEmpty) {
            throw Exception('未找到可用的微盘空间');
          }
          final editable = spaces.where((s) => s.canEdit).toList(growable: false);
          final pool = editable.isNotEmpty ? editable : spaces;
          final targetSpace = spaceNameHint.isNotEmpty
              ? pool.firstWhere(
                  (s) => s.name.toLowerCase().contains(spaceNameHint.toLowerCase()),
                  orElse: () => pool.firstWhere(
                    (s) => s.kind.toUpperCase() == 'PERSONAL',
                    orElse: () => pool.first,
                  ),
                )
              : pool.firstWhere(
                  (s) => s.kind.toUpperCase() == 'PERSONAL',
                  orElse: () => pool.first,
                );
          await drive.uploadBytes(
            spaceId: targetSpace.id,
            bytes: rawBytes,
            fileName: fileName,
            mimeType: mimeType,
          );
          return '已保存「$fileName」到企业微盘（${targetSpace.name}）';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'file_name': fileName,
      'mime_type': mimeType,
      'message': '已在页面底部生成「保存到企业微盘」确认卡片，请提醒用户核对后点击「确认执行」。',
    });
  }

  static String _inferDriveTextMimeType(
    String fileName, {
    bool looksLikeHtml = false,
  }) {
    final lower = fileName.trim().toLowerCase();
    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      return 'text/html; charset=utf-8';
    }
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return 'text/markdown; charset=utf-8';
    }
    if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
    if (lower.endsWith('.csv')) return 'text/csv; charset=utf-8';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    if (lower.endsWith('.xml')) return 'application/xml; charset=utf-8';
    if (lower.endsWith('.txt')) return 'text/plain; charset=utf-8';
    return looksLikeHtml
        ? 'text/html; charset=utf-8'
        : 'text/markdown; charset=utf-8';
  }

  /// 安全写操作 4：将调研结论 / 方案 / 共识决策清单直接沉淀到沙丘知识库。
  Future<Map<String, dynamic>> _draftSaveKbDocument(
    AuthSession session,
    Map<String, dynamic> args,
  ) async {
    var fileName = (args['file_name'] ?? '').toString().trim();
    final content = (args['content'] ?? '').toString().trim();
    final title = (args['title'] ?? '').toString().trim();
    final folderId = _parseInt(args['folder_id']);
    final folderName = (args['folder_name'] ?? (folderId > 0 ? '目录 #$folderId' : '默认知识库')).toString().trim();
    if (fileName.isEmpty || content.isEmpty) {
      return _error('请提供文件名 file_name 和正文内容 content。');
    }
    if (!fileName.contains('.')) {
      fileName = '$fileName.md';
    }

    final actionId = 'kb_${DateTime.now().microsecondsSinceEpoch}';
    TurtleBridge.instance.enqueuePendingAction(
      TurtlePendingAction(
        id: actionId,
        kind: 'save_kb',
        title: '沉淀到沙丘知识库',
        summary: title.isNotEmpty ? title : fileName,
        details: {
          '目标目录': folderName,
          '文档名称': fileName,
          '内容预览': content.length > 120 ? '${content.substring(0, 120)}…' : content,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          await NativeKbService(session: current).uploadDocument(
            bytes: utf8.encode(content),
            fileName: fileName,
            title: title.isNotEmpty ? title : fileName.replaceAll(RegExp(r'\.[^.]+$'), ''),
            folderId: folderId > 0 ? folderId : null,
          );
          return '已沉淀文档「$fileName」到沙丘知识库（$folderName）';
        },
      ),
    );

    return _okJson({
      'status': 'pending_confirmation',
      'actionId': actionId,
      'message': '已在页面底部生成「沉淀到沙丘知识库」确认卡片，请提醒用户核对后点击「确认执行」。',
    });
  }

  dynamic _unwrapData(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes);
    final decoded = jsonDecode(text);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final msg = decoded is Map
          ? (decoded['message'] ?? decoded['error'] ?? 'HTTP ${resp.statusCode}')
          : 'HTTP ${resp.statusCode}';
      throw Exception('$msg');
    }
    if (decoded is Map) {
      if (decoded['success'] == false) {
        throw Exception('${decoded['message'] ?? '请求失败'}');
      }
      if (decoded.containsKey('data')) return decoded['data'];
    }
    return decoded;
  }

  static int _clampInt(dynamic v, int fallback, int min, int max) {
    final n = _parseInt(v);
    if (n == 0 && v == null) return fallback;
    if (n < min) return min;
    if (n > max) return max;
    return n;
  }

  static DateTime? _parseDueAt(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final parsed = DateTime.tryParse(s);
    if (parsed == null) return null;
    if (!s.contains('T') && !s.contains(':')) {
      return DateTime(parsed.year, parsed.month, parsed.day, 18, 0);
    }
    return parsed;
  }

  static int _parseInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('${v ?? ''}'.trim()) ?? 0;
  }

  static Map<String, dynamic> _rpc(dynamic id, Map<String, dynamic> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, dynamic> _rpcError(dynamic id, int code, String message) =>
      {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  static Map<String, dynamic> _okJson(Map<String, dynamic> payload) => {
    'content': [
      {'type': 'text', 'text': jsonEncode(payload)},
    ],
    'isError': false,
  };

  static Map<String, dynamic> _error(String msg) => {
    'content': [
      {'type': 'text', 'text': msg},
    ],
    'isError': true,
  };

  @override
  Future<void> close() async {
    _closed = true;
    if (_ownsClient) {
      _client.close();
    }
  }

  static const List<Map<String, dynamic>> _tools = [
    {
      'name': 'dunes_todos_list',
      'description': '查询当前用户在沙丘的待办审批列表（如付款、报销、请假、提案等审批待办）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'status': {
            'type': 'string',
            'description': '审批状态：PENDING（待处理，默认）或 COMPLETED（已处理）',
          },
          'limit': {'type': 'integer', 'description': '返回条数，默认 20'},
        },
      },
    },
    {
      'name': 'dunes_tasks_list',
      'description': '查询当前用户在沙丘千机的任务列表，可按关键词和状态筛选。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': {
            'type': 'string',
            'description': '范围：mine（我的任务，默认）或 team（团队任务）',
          },
          'page': {'type':'integer','description':'页码，从 0 开始'},
          'from_date': {'type':'string','description':'周期开始 YYYY-MM-DD'},
          'to_date': {'type':'string','description':'周期结束 YYYY-MM-DD'},
          'keyword': {'type': 'string', 'description': '搜索关键词'},
          'status': {'type': 'string', 'description': '状态筛选'},
          'limit': {'type': 'integer', 'description': '返回条数，默认 20'},
        },
      },
    },
    {
      'name': 'dunes_im_conversations_list',
      'description': '查询当前用户的沙丘 IM 会话（单聊/群聊）列表与未读数。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'keyword': {'type': 'string', 'description': '按群名或联系人姓名搜索'},
          'limit': {'type': 'integer', 'description': '返回条数，默认 20'},
        },
      },
    },
    {
      'name': 'dunes_im_messages_list',
      'description': '读取指定沙丘 IM 会话的最近聊天记录，用于总结群聊、提炼待办或拟定回复。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'conversation_id': {'type': 'integer', 'description': 'IM 会话 ID'},
          'limit': {'type': 'integer', 'description': '拉取条数，默认 25，最大 50'},
        },
        'required': ['conversation_id'],
      },
    },
    {
      'name': 'dunes_drive_search',
      'description': '在当前用户有权限访问的沙丘企业微盘空间中搜索文件与文件夹。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'keyword': {'type': 'string', 'description': '文件名关键词'},
        },
      },
    },
    {
      'name': 'dunes_org_directory_search',
      'description': '搜索沙丘企业通讯录成员，获取用户 ID、姓名和部门信息。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'keyword': {'type': 'string', 'description': '姓名或部门关键词'},
        },
      },
    },
    {
      'name': 'dunes_task_create_draft',
      'description': '生成一条「创建千机任务」的待确认卡片（安全写操作：不会静默创建，需用户在页面底部点击确认执行）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string', 'description': '任务标题'},
          'description': {'type': 'string', 'description': '任务详细说明'},
          'priority': {
            'type': 'string',
            'description': '优先级：HIGH / MEDIUM / LOW',
          },
          'due_date': {'type': 'string', 'description': '截止日期 YYYY-MM-DD'},
          'owner_name': {'type': 'string', 'description': '可选，负责人姓名（自动匹配通讯录 ID）'},
          'owner_id': {'type': 'integer', 'description': '可选，负责人用户 ID'},
        },
        'required': ['title'],
      },
    },
    {
      'name': 'dunes_task_detail',
      'description': '查询单条千机任务的完整详情、子任务列表与进展记录。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'task_id': {'type': 'integer', 'description': '千机任务 ID'},
        },
        'required': ['task_id'],
      },
    },
    {
      'name': 'dunes_task_batch_create_draft',
      'description': '一次性批量生成多条千机任务的待确认勾选清单（非常适合从会议纪要或方案共识清单批量拆任务；支持按 owner_name 自动匹配负责人）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'source_label': {'type': 'string', 'description': '来源说明，如“周一产品评审会”'},
          'tasks': {
            'type': 'array',
            'description': '任务列表（最多 15 条）',
            'items': {
              'type': 'object',
              'properties': {
                'title': {'type': 'string'},
                'description': {'type': 'string'},
                'priority': {'type': 'string', 'description': 'HIGH / MEDIUM / LOW'},
                'due_date': {'type': 'string', 'description': 'YYYY-MM-DD'},
                'owner_name': {'type': 'string', 'description': '负责人姓名'},
                'owner_id': {'type': 'integer'},
              },
              'required': ['title'],
            },
          },
        },
        'required': ['tasks'],
      },
    },
    {
      'name': 'dunes_task_update_draft',
      'description': '生成「更新千机任务」确认卡片（修改任务状态、截止日期或任务说明）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'task_id': {'type': 'integer', 'description': '任务 ID'},
          'task_title': {'type': 'string', 'description': '任务标题（用于确认展示）'},
          'status': {'type': 'string', 'description': '如 IN_PROGRESS / COMPLETED'},
          'due_date': {'type': 'string', 'description': 'YYYY-MM-DD'},
          'description': {'type': 'string', 'description': '任务说明'},
        },
        'required': ['task_id'],
      },
    },
    {
      'name': 'dunes_task_create_subtask_draft',
      'description': '为已有千机任务拆分子任务（生成待确认卡片，支持按 owner_name 自动匹配负责人）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'parent_task_id': {'type': 'integer', 'description': '主任务 ID'},
          'parent_title': {'type': 'string', 'description': '主任务标题'},
          'title': {'type': 'string', 'description': '子任务标题'},
          'due_date': {'type': 'string', 'description': 'YYYY-MM-DD'},
          'owner_name': {'type': 'string', 'description': '负责人姓名'},
          'owner_id': {'type': 'integer'},
        },
        'required': ['parent_task_id', 'title'],
      },
    },
    {
      'name': 'dunes_proposals_list',
      'description': '查询沙丘提案受理列表（销售提案/采购提案等），可按客户名、项目关键词或状态筛选。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'keyword': {'type': 'string', 'description': '客户名、提案名或编号关键词'},
          'status': {'type': 'string', 'description': '提案状态筛选'},
          'limit': {'type': 'integer', 'description': '返回条数，默认 20'},
        },
      },
    },
    {
      'name': 'dunes_proposal_detail',
      'description': '查询指定提案的完整详情（含报价、业务成本、毛利、复核状态及 SLA 超时节点）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'proposal_id': {'type': 'integer', 'description': '提案 ID'},
        },
        'required': ['proposal_id'],
      },
    },
    {
      'name': 'dunes_kb_save_document_draft',
      'description': '将调研结论、方案或共识决策清单直接沉淀为 Markdown 文档存入沙丘知识库（安全写操作：生成确认卡片，用户确认后上传）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'file_name': {'type': 'string', 'description': '文件名，如 Q2产品方案共识.md'},
          'title': {'type': 'string', 'description': '文档标题'},
          'content': {'type': 'string', 'description': 'Markdown 正文内容'},
          'folder_id': {'type': 'integer', 'description': '可选，目标知识库目录 ID（可先用 dunes_kb_list_folders 查询）'},
          'folder_name': {'type': 'string', 'description': '目标目录名称（用于确认卡片展示）'},
        },
        'required': ['file_name', 'content'],
      },
    },
    {
      'name': 'dunes_im_send_draft',
      'description': '生成一条「发送沙丘 IM 消息」的待确认卡片（安全写操作：需用户在页面底部确认后才会真正发送）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'conversation_id': {'type': 'integer', 'description': '目标 IM 会话 ID'},
          'conversation_title': {'type': 'string', 'description': '目标会话名称（用于展示确认）'},
          'content': {'type': 'string', 'description': '要发送的文本内容'},
        },
        'required': ['conversation_id', 'content'],
      },
    },
    {
      'name': 'dunes_drive_save_note_draft',
      'description': '将生成的文档、HTML 交互网页、方案、报告或数据文件（支持 .html / .md / .txt / .json / .csv / .svg）保存到沙丘企业微盘（安全写操作：生成确认卡片，用户确认后上传）。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'file_name': {'type': 'string', 'description': '文件名（含扩展名），如 路演报告.html、会议纪要总结.md、数据表.csv'},
          'content': {'type': 'string', 'description': '文件完整正文（支持 HTML 源码、Markdown、JSON、CSV、纯文本等）'},
          'space_name': {'type': 'string', 'description': '可选：指定目标微盘空间名称，默认存入个人微盘'},
        },
        'required': ['file_name', 'content'],
      },
    },
  ];
}

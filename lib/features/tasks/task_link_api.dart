import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import 'task_link_models.dart';
import 'task_models.dart';

/// 任务 × 会议 × 知识库绑定接口（全部为新增端点，不影响既有 TaskApi）。
class TaskLinkApi {
  TaskLinkApi(this.session);

  final AuthSession session;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = session.apiBase.replaceAll(RegExp(r'/+$'), '');
    final p = path.replaceAll(RegExp(r'^/+'), '');
    return Uri.parse('$base/qianji/$p').replace(queryParameters: query);
  }

  dynamic _unwrap(http.Response resp) {
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    if (body is! Map) {
      throw Exception('invalid response');
    }
    if (body['success'] == false) {
      throw Exception('${body['message'] ?? '请求失败'}');
    }
    if (resp.statusCode >= 400) {
      throw Exception('${body['message'] ?? 'HTTP ${resp.statusCode}'}');
    }
    return body['data'];
  }

  Future<TaskLinksResult> fetchLinks(int taskId) async {
    final resp = await http.get(_uri('tasks/$taskId/links'), headers: _headers);
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    final links = (map['links'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => TaskLink.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    return TaskLinksResult(
      links: links,
      bindRun: TaskBindRun.fromJson(map['bindRun']),
    );
  }

  Future<void> regenerateMeetingTasks(int meetingId) async {
    _unwrap(
      await http.post(
        _uri('meetings/$meetingId/task-suggestions/regenerate'),
        headers: _headers,
      ),
    );
  }

  Future<TaskLink> addLink(int taskId, Map<String, dynamic> body) async {
    final resp = await http.post(
      _uri('tasks/$taskId/links'),
      headers: _headers,
      body: jsonEncode(body),
    );
    final data = _unwrap(resp);
    return TaskLink.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<Map<String, dynamic>>> recommendMeetingTasks(
    int meetingId,
  ) async {
    final response = await http
        .post(
          _uri('meetings/$meetingId/task-suggestions/recommendations'),
          headers: _headers,
        )
        .timeout(const Duration(minutes: 3));
    final data = _unwrap(response);
    if (data is! Map || data['items'] is! List) return [];
    return (data['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> recommendMeetingProposals(
    int meetingId,
    List<Map<String, dynamic>> candidates,
  ) async {
    final response = await http
        .post(
          _uri('meetings/$meetingId/task-suggestions/proposal-recommendations'),
          headers: _headers,
          body: jsonEncode({'candidates': candidates}),
        )
        .timeout(const Duration(minutes: 3));
    final data = _unwrap(response);
    if (data is! Map || data['items'] is! List) return [];
    return (data['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchMeetingDirectionFollowup(
    int meetingId,
  ) async {
    final data = _unwrap(
      await http.get(
        _uri('meetings/$meetingId/task-suggestions/direction-followup'),
        headers: _headers,
      ),
    );
    if (data is! Map || data['items'] is! List) return [];
    return (data['items'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> saveMeetingDirectionFollowup(
    int meetingId,
    Map<String, dynamic> value,
  ) async {
    _unwrap(
      await http.put(
        _uri('meetings/$meetingId/task-suggestions/direction-followup'),
        headers: _headers,
        body: jsonEncode(value),
      ),
    );
  }

  Future<TaskLink> updateLink(
    int taskId,
    int linkId,
    Map<String, dynamic> body,
  ) async {
    final resp = await http.patch(
      _uri('tasks/$taskId/links/$linkId'),
      headers: _headers,
      body: jsonEncode(body),
    );
    final data = _unwrap(resp);
    return TaskLink.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// 删除关联，返回被删行（用于撤销时原样加回）。
  Future<TaskLink> deleteLink(int taskId, int linkId) async {
    final resp = await http.delete(
      _uri('tasks/$taskId/links/$linkId'),
      headers: _headers,
    );
    final data = _unwrap(resp);
    return TaskLink.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<TaskLinkCandidates> fetchCandidates(int taskId, {String? q}) async {
    final query = <String, String>{};
    if (q != null && q.trim().isNotEmpty) query['q'] = q.trim();
    final resp = await http.get(
      _uri('tasks/$taskId/links/candidates', query.isEmpty ? null : query),
      headers: _headers,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return TaskLinkCandidates(
      meetings: (map['meetings'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                TaskLinkCandidateMeeting.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
      docs: (map['kbDocs'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => TaskLinkCandidateDoc.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
    );
  }

  Future<void> rematch(int taskId) async {
    final resp = await http.post(
      _uri('tasks/$taskId/links/rematch'),
      headers: _headers,
      body: jsonEncode(const <String, dynamic>{}),
    );
    _unwrap(resp);
  }

  Future<MeetingTaskBindData> fetchMeetingSuggestions(int meetingId) async {
    final resp = await http.get(
      _uri('meetings/$meetingId/task-suggestions'),
      headers: _headers,
    );
    final data = _unwrap(resp);
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : <String, dynamic>{};
    return MeetingTaskBindData(
      suggestions: (map['suggestions'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => MeetingTaskSuggestion.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
      syncedTasks: (map['syncedTasks'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => MeetingSyncedTask.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      bindRun: TaskBindRun.fromJson(map['bindRun']),
      canRegenerate: map['canRegenerate'] == true,
    );
  }

  Future<TaskItem> acceptSuggestion(
    int meetingId,
    int suggestionId, {
    String? title,
    String? description,
    String? acceptanceCriteria,
    int? ownerUserId,
    String? priority,
    required DateTime startAt,
    required DateTime dueAt,
    int? parentTaskId,
  }) async {
    final start = DateTime(startAt.year, startAt.month, startAt.day);
    final due = DateTime(dueAt.year, dueAt.month, dueAt.day, 23, 59, 59);
    final resp = await http.post(
      _uri('meetings/$meetingId/task-suggestions/$suggestionId/accept'),
      headers: _headers,
      body: jsonEncode({
        if (title != null) 'title': title,
        if (description != null) 'description': description,
        if (acceptanceCriteria != null)
          'acceptanceCriteria': acceptanceCriteria,
        if (ownerUserId != null) 'ownerUserId': ownerUserId,
        if (priority != null && priority.isNotEmpty) 'priority': priority,
        if (parentTaskId != null && parentTaskId > 0)
          'parentTaskId': parentTaskId,
        'startAt': start.toUtc().toIso8601String(),
        'dueAt': due.toUtc().toIso8601String(),
      }),
    );
    final data = _unwrap(resp);
    return TaskItem.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> dismissSuggestion(int meetingId, int suggestionId) async {
    final resp = await http.post(
      _uri('meetings/$meetingId/task-suggestions/$suggestionId/dismiss'),
      headers: _headers,
      body: jsonEncode(const <String, dynamic>{}),
    );
    _unwrap(resp);
  }

  /// 延迟再通知：建议仍保持待处理，到期后任务助手会再推一次。
  Future<void> snoozeSuggestion(
    int meetingId,
    int suggestionId, {
    required DateTime remindAt,
    String preset = '',
  }) async {
    final resp = await http.post(
      _uri('meetings/$meetingId/task-suggestions/$suggestionId/snooze'),
      headers: _headers,
      body: jsonEncode({
        if (preset.isNotEmpty) 'preset': preset,
        'remindAt': remindAt.toUtc().toIso8601String(),
      }),
    );
    _unwrap(resp);
  }

  /// 批量拉取会议列表的待跟进状态（优先走批量端点，旧服务端自动回退至前 8 场单查）。
  Future<Map<int, MeetingFollowupBadge>> fetchMeetingsFollowupStatus(
    List<int> meetingIds,
  ) async {
    final ids = meetingIds.where((id) => id > 0).toSet().take(50).toList();
    if (ids.isEmpty) return const {};
    try {
      final resp = await http.get(
        _uri('meetings/followup-status', {'ids': ids.join(',')}),
        headers: _headers,
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = _unwrap(resp);
        if (data is Map && data['items'] is Map) {
          final rawItems = Map<String, dynamic>.from(data['items'] as Map);
          final out = <int, MeetingFollowupBadge>{};
          for (final entry in rawItems.entries) {
            final id = int.tryParse(entry.key);
            if (id != null && entry.value is Map) {
              out[id] = MeetingFollowupBadge.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              );
            }
          }
          return out;
        }
      }
    } catch (_) {
      // 后端尚未部署批量接口时，优雅降级查询最近 8 场。
    }

    final fallbackIds = ids.take(8).toList(growable: false);
    final out = <int, MeetingFollowupBadge>{};
    await Future.wait(
      fallbackIds.map((id) async {
        var pendingSuggestions = 0;
        var confirmedDirections = 0;
        var pendingDirections = 0;
        try {
          final data = await fetchMeetingSuggestions(id);
          pendingSuggestions = data.suggestions.length;
        } catch (_) {}
        try {
          final dirs = await fetchMeetingDirectionFollowup(id);
          for (final item in dirs) {
            final stale = item['stale'] == true;
            final state = '${item['state'] ?? ''}';
            if (!stale && (state == 'following' || state == 'no_followup')) {
              confirmedDirections++;
            } else {
              pendingDirections++;
            }
          }
        } catch (_) {}
        out[id] = MeetingFollowupBadge(
          pendingSuggestions: pendingSuggestions,
          pendingDirections: pendingDirections,
          confirmedDirections: confirmedDirections,
        );
      }),
    );
    return out;
  }

  /// 批量拉取多场会议已关联的跟进任务摘要（提案详情展示用，旧服务端自动回退）。
  Future<List<MeetingSyncedTask>> fetchLinkedTasksForMeetings(
    List<int> meetingIds,
  ) async {
    final ids = meetingIds.where((id) => id > 0).toSet().take(50).toList();
    if (ids.isEmpty) return const [];
    try {
      final resp = await http.get(
        _uri('meetings/linked-tasks', {'ids': ids.join(',')}),
        headers: _headers,
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = _unwrap(resp);
        if (data is Map && data['items'] is List) {
          return (data['items'] as List)
              .whereType<Map>()
              .map(
                (e) => MeetingSyncedTask.fromJson(Map<String, dynamic>.from(e)),
              )
              .where((t) => t.taskId > 0)
              .toList(growable: false);
        }
      }
    } catch (_) {}

    final byId = <int, MeetingSyncedTask>{};
    await Future.wait(
      ids.take(10).map((id) async {
        try {
          final data = await fetchMeetingSuggestions(id);
          for (final t in data.syncedTasks) {
            if (t.taskId > 0) byId.putIfAbsent(t.taskId, () => t);
          }
        } catch (_) {}
      }),
    );
    return byId.values.toList(growable: false);
  }
}

class MeetingFollowupBadge {
  const MeetingFollowupBadge({
    this.pendingSuggestions = 0,
    this.pendingDirections = 0,
    this.confirmedDirections = 0,
  });

  final int pendingSuggestions;
  final int pendingDirections;
  final int confirmedDirections;

  factory MeetingFollowupBadge.fromJson(Map<String, dynamic> json) {
    return MeetingFollowupBadge(
      pendingSuggestions: (json['pendingSuggestions'] as num?)?.toInt() ?? 0,
      pendingDirections: (json['pendingDirections'] as num?)?.toInt() ?? 0,
      confirmedDirections: (json['confirmedDirections'] as num?)?.toInt() ?? 0,
    );
  }
}

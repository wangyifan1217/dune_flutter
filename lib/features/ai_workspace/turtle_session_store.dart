import 'package:crypto/crypto.dart';

import 'turtle_context_sanitizer.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 轻副驾驶持久化消息记录。
class TurtlePersistedMessage {
  const TurtlePersistedMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAtMs,
    this.isError = false,
    this.ttftMs,
    this.totalMs,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final int createdAtMs;
  final bool isError;
  final int? ttftMs;
  final int? totalMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'role': role,
    'content': content,
    'createdAtMs': createdAtMs,
    if (isError) 'isError': true,
    if (ttftMs != null) 'ttftMs': ttftMs,
    if (totalMs != null) 'totalMs': totalMs,
  };

  static TurtlePersistedMessage fromJson(Map<String, dynamic> json) {
    return TurtlePersistedMessage(
      id: '${json['id'] ?? ''}',
      role: '${json['role'] ?? 'assistant'}',
      content: '${json['content'] ?? ''}',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      isError: json['isError'] == true,
      ttftMs: (json['ttftMs'] as num?)?.toInt(),
      totalMs: (json['totalMs'] as num?)?.toInt(),
    );
  }
}

/// 轻副驾驶持久化会话记录（同时预留与 Turtle Workspace 话题列表桥接的字段）。
class TurtlePersistedSession {
  const TurtlePersistedSession({
    required this.id,
    required this.assistantId,
    required this.source,
    required this.sourceTag,
    required this.contextKey,
    required this.title,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.messages,
    this.origin = '',
    this.jobId = '',
    this.pending = false,
    this.unread = false,
    this.draftTools = const [],
    this.pinnedContext = '',
    this.workspaceTopicId,
    this.syncedToWorkspace = false,
  });

  final String id;
  final String assistantId;
  final String source;
  final String sourceTag;
  final String contextKey;
  final String title;
  final int createdAtMs;
  final int updatedAtMs;
  final List<TurtlePersistedMessage> messages;

  /// 若已桥接同步到 Turtle Workspace，记录对应的话题 ID。
  final String origin;
  final String jobId;
  final bool pending, unread;
  final List<String> draftTools;
  final String pinnedContext;
  final String? workspaceTopicId;
  final bool syncedToWorkspace;

  TurtlePersistedSession copyWith({
    String? assistantId,
    String? source,
    String? sourceTag,
    String? contextKey,
    String? title,
    int? updatedAtMs,
    List<TurtlePersistedMessage>? messages,
    String? origin,
    String? jobId,
    bool? pending,
    bool? unread,
    List<String>? draftTools,
    String? pinnedContext,
    String? workspaceTopicId,
    bool? syncedToWorkspace,
  }) {
    return TurtlePersistedSession(
      id: id,
      assistantId: assistantId ?? this.assistantId,
      source: source ?? this.source,
      sourceTag: sourceTag ?? this.sourceTag,
      contextKey: contextKey ?? this.contextKey,
      title: title ?? this.title,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      messages: messages ?? this.messages,
      origin: origin ?? this.origin,
      jobId: jobId ?? this.jobId,
      pending: pending ?? this.pending,
      unread: unread ?? this.unread,
      draftTools: draftTools ?? this.draftTools,
      pinnedContext: pinnedContext ?? this.pinnedContext,
      workspaceTopicId: workspaceTopicId ?? this.workspaceTopicId,
      syncedToWorkspace: syncedToWorkspace ?? this.syncedToWorkspace,
    );
  }

  /// 生成用于同步至 Turtle Workspace 的稳定桥接负载（解耦 Kelivo 内部表结构）。
  Map<String, dynamic> toWorkspaceBridgePayload() => <String, dynamic>{
    'bridgeVersion': 1,
    'origin': 'dunes_inline',
    'sessionId': id,
    'assistantId': assistantId,
    'source': source,
    'sourceTag': sourceTag,
    'contextKey': contextKey,
    'title': '[$sourceTag] $title',
    'updatedAtMs': updatedAtMs,
    'messages': [
      if (pinnedContext.trim().isNotEmpty)
        {
          'role': 'user',
          'content': '【业务上下文】\n${TurtleContextSanitizer.sanitize(pinnedContext, maxChars: 16000, headTail: true).text}',
        },
      ...messages
          .where((m) => !m.isError && m.content.trim().isNotEmpty)
          .map(
            (m) => {
              'role': m.role,
              'content': TurtleContextSanitizer.sanitize(m.content, maxChars: 16000, headTail: true).text,
            },
          ),
    ],
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'assistantId': assistantId,
    'source': source,
    'sourceTag': sourceTag,
    if (origin.isNotEmpty) 'origin': origin,
    if (jobId.isNotEmpty) 'jobId': jobId,
    if (pending) 'pending': true,
    if (unread) 'unread': true,
    if (draftTools.isNotEmpty) 'draftTools': draftTools,
    if (pinnedContext.isNotEmpty) 'pinnedContext': pinnedContext,
    'contextKey': contextKey,
    'title': title,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
    if (workspaceTopicId != null) 'workspaceTopicId': workspaceTopicId,
    if (syncedToWorkspace) 'syncedToWorkspace': true,
    'messages': messages.map((m) => m.toJson()).toList(growable: false),
  };

  static TurtlePersistedSession fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'];
    final msgs = <TurtlePersistedMessage>[];
    if (rawMsgs is List) {
      for (final raw in rawMsgs) {
        if (raw is Map) {
          msgs.add(
            TurtlePersistedMessage.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }
    return TurtlePersistedSession(
      id: '${json['id'] ?? ''}',
      assistantId: '${json['assistantId'] ?? 'general'}',
      source: '${json['source'] ?? 'general'}',
      sourceTag: '${json['sourceTag'] ?? '通用'}',
      origin: '${json['origin'] ?? ''}',
      jobId: '${json['jobId'] ?? ''}',
      pending: json['pending'] == true,
      unread: json['unread'] == true,
      draftTools:
          (json['draftTools'] as List?)?.whereType<String>().toList() ??
          const [],
      pinnedContext: '${json['pinnedContext'] ?? ''}',
      contextKey: '${json['contextKey'] ?? ''}',
      title: '${json['title'] ?? '新对话'}',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      workspaceTopicId: json['workspaceTopicId']?.toString(),
      syncedToWorkspace: json['syncedToWorkspace'] == true,
      messages: msgs,
    );
  }
}

/// 解耦的轻副驾驶本地持久化仓库：
/// - 独立于 `packages/kelivo` 内部 SQLite 表，避免上游/本地 Schema 迭代冲突；
/// - 按账号隔离存储，支持按助手或业务上下文检索历史，以及一键导出给工作台桥接。
class TurtleSessionStore extends ChangeNotifier {
  TurtleSessionStore._();

  static final TurtleSessionStore instance = TurtleSessionStore._();

  static String promptKey(
    String prompt,
    String unread,
    String from,
    String to,
  ) => sha256
      .convert(utf8.encode(jsonEncode([prompt, unread, from, to])))
      .toString();
  static String accountKey(String apiBase, int userId) =>
      sha256.convert(utf8.encode('$apiBase|$userId')).toString();
  static const String _storagePrefix = 'dunes_turtle_inline_sessions_v1_';
  static const int maxSessions = 60;
  static const int maxMessagesPerSession = 60;

  String _loadedUserKey = '';
  bool _loaded = false;
  final List<TurtlePersistedSession> _sessions = <TurtlePersistedSession>[];

  String _keyFor(String userKey) {
    final normalized = userKey.trim().isEmpty ? 'default' : userKey.trim();
    return '$_storagePrefix$normalized';
  }

  bool isLoadedFor(String key) => _loaded && _loadedUserKey == key;

  Future<void> ensureLoaded(String userKey) async {
    final target = userKey.trim().isEmpty ? 'default' : userKey.trim();
    if (_loaded && _loadedUserKey == target) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyFor(target));
    if (isLoadedFor(target)) return;
    _sessions.clear();
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              _sessions.add(
                TurtlePersistedSession.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              );
            }
          }
        }
      } catch (_) {
        // 存储损坏时安全清空，避免阻塞打开浮窗。
      }
    }
    _sessions.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    _loadedUserKey = target;
    _loaded = true;
    notifyListeners();
  }

  List<TurtlePersistedSession> list({String? assistantId, String? contextKey}) {
    final aId = (assistantId ?? '').trim();
    final cKey = (contextKey ?? '').trim();
    return _sessions
        .where((s) {
          if (aId.isNotEmpty && s.assistantId != aId) return false;
          if (cKey.isNotEmpty && s.contextKey != cKey) return false;
          return true;
        })
        .toList(growable: false);
  }

  TurtlePersistedSession? getById(String sessionId) {
    for (final s in _sessions) {
      if (s.id == sessionId) return s;
    }
    return null;
  }

  Future<void> upsert(String userKey, TurtlePersistedSession session) async {
    await ensureLoaded(userKey);
    final trimmedMessages = session.messages.length > maxMessagesPerSession
        ? session.messages.sublist(
            session.messages.length - maxMessagesPerSession,
          )
        : session.messages;
    final next = session.copyWith(messages: trimmedMessages);
    _sessions.removeWhere((s) => s.id == next.id);
    _sessions.insert(0, next);
    while (_sessions.length > maxSessions) {
      final idx = _sessions.lastIndexWhere((s) => !s.pending && !s.unread);
      if (idx <= 0) break;
      _sessions.removeAt(idx);
    }
    _sessions.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    await _persist();
    notifyListeners();
  }

  Future<void> delete(String userKey, String sessionId) async {
    await ensureLoaded(userKey);
    final before = _sessions.length;
    _sessions.removeWhere((s) => s.id == sessionId);
    if (_sessions.length != before) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> clearAll(String userKey) async {
    await ensureLoaded(userKey);
    if (_sessions.isEmpty) return;
    _sessions.removeWhere((s) => !s.pending);
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final key = _keyFor(_loadedUserKey);
    final encoded = jsonEncode(
      _sessions.map((s) => s.toJson()).toList(growable: false),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, encoded);
  }
}

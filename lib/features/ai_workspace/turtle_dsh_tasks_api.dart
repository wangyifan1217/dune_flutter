import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';

class TurtleDshTaskEvent {
  const TurtleDshTaskEvent({
    required this.jobId,
    required this.attemptId,
    required this.seq,
    required this.stateVersion,
    required this.type,
    required this.ts,
    this.raw = const <String, dynamic>{},
  });

  final String jobId;
  final String attemptId;
  final int seq;
  final int stateVersion;
  final String type;
  final int ts;
  final Map<String, dynamic> raw;

  factory TurtleDshTaskEvent.fromJson(Map<String, dynamic> json) {
    return TurtleDshTaskEvent(
      jobId: '${json['job_id'] ?? ''}',
      attemptId: '${json['attempt_id'] ?? ''}',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      stateVersion: (json['state_version'] as num?)?.toInt() ?? 0,
      type: '${json['type'] ?? ''}',
      ts: (json['ts'] as num?)?.toInt() ?? 0,
      raw: json,
    );
  }
}

class TurtleDshTaskRecord {
  const TurtleDshTaskRecord({
    required this.jobId,
    required this.attemptId,
    required this.requestId,
    required this.preset,
    required this.phase,
    required this.stateVersion,
    required this.seq,
    required this.deliveryAck,
    this.model,
    this.resultVersion = 0,
    this.resultSize = 0,
    this.resultSha256,
    this.errorCode,
    this.cleanupStatus = 'pending',
    this.copyExpiresAt,
    this.approvalExpiresAt,
    this.executionMode = 'direct',
    this.planVersion = 0,
    this.events = const <TurtleDshTaskEvent>[],
  });

  final String jobId;
  final String attemptId;
  final String requestId;
  final String preset;
  final String? model;
  final String phase;
  final int stateVersion;
  final int seq;
  final bool deliveryAck;
  final int resultVersion;
  final int resultSize;
  final String? resultSha256;
  final String? errorCode;
  final String cleanupStatus;
  final int? copyExpiresAt;
  final int? approvalExpiresAt;
  final String executionMode;
  final int planVersion;
  final List<TurtleDshTaskEvent> events;

  bool get isTerminal =>
      phase == 'delivered' ||
      phase == 'cancelled' ||
      phase == 'failed' ||
      phase == 'expired';

  bool get isPendingDelivery => phase == 'pending_delivery';
  bool get isWaitingUser => phase == 'waiting_user';
  bool get isAwaitingPlanApproval => phase == 'awaiting_plan_approval';

  factory TurtleDshTaskRecord.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];
    final events = rawEvents is List
        ? rawEvents
              .whereType<Map>()
              .map(
                (e) =>
                    TurtleDshTaskEvent.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList(growable: false)
        : const <TurtleDshTaskEvent>[];
    return TurtleDshTaskRecord(
      jobId: '${json['job_id'] ?? ''}',
      attemptId: '${json['attempt_id'] ?? ''}',
      requestId: '${json['request_id'] ?? ''}',
      preset: '${json['preset'] ?? 'chat'}',
      model: json['model']?.toString(),
      phase: '${json['phase'] ?? 'queued'}',
      stateVersion: (json['state_version'] as num?)?.toInt() ?? 0,
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      deliveryAck: json['delivery_ack'] == true,
      resultVersion: (json['result_version'] as num?)?.toInt() ?? 0,
      resultSize: (json['result_size'] as num?)?.toInt() ?? 0,
      resultSha256: json['result_sha256']?.toString(),
      errorCode: json['error_code']?.toString(),
      cleanupStatus: '${json['cleanup_status'] ?? 'pending'}',
      copyExpiresAt: (json['copy_expires_at'] as num?)?.toInt(),
      approvalExpiresAt: (json['approval_expires_at'] as num?)?.toInt(),
      executionMode: '${json['execution_mode'] ?? 'direct'}',
      planVersion: (json['plan_version'] as num?)?.toInt() ?? 0,
      events: events,
    );
  }
}

/// Monotonic event cursor enforcing V5.1 ordering rules:
/// drops duplicate, out-of-order, or stale-attempt events.
class TurtleDshEventCursor {
  TurtleDshEventCursor({required this.jobId, required this.attemptId});

  final String jobId;
  String attemptId;
  int lastSeq = 0;
  int lastStateVersion = 0;

  bool acceptSnapshot(TurtleDshTaskRecord rec) {
    if (rec.jobId != jobId) return false;
    if (rec.attemptId != attemptId) {
      // Newer attempt replaces previous attempt cursor
      attemptId = rec.attemptId;
      lastSeq = rec.seq;
      lastStateVersion = rec.stateVersion;
      return true;
    }
    if (rec.stateVersion < lastStateVersion) return false;
    lastStateVersion = rec.stateVersion;
    if (rec.seq > lastSeq) lastSeq = rec.seq;
    return true;
  }

  List<TurtleDshTaskEvent> filterNewEvents(List<TurtleDshTaskEvent> incoming) {
    final accepted = <TurtleDshTaskEvent>[];
    for (final ev in incoming) {
      if (ev.jobId != jobId || ev.attemptId != attemptId) continue;
      if (ev.seq <= lastSeq) continue;
      lastSeq = ev.seq;
      if (ev.stateVersion > lastStateVersion) {
        lastStateVersion = ev.stateVersion;
      }
      accepted.add(ev);
    }
    return accepted;
  }
}

/// Pending ACK retry queue (V5.1 T5.3):
/// When local save succeeds (hash verified) but ACK fails on weak network,
/// keeps a body-free pending ACK marker and retries idempotently on reconnect.
class TurtleDshPendingAckQueue {
  final Map<String, ({String ownerKey, String jobId, int resultVersion})>
  _pending = {};

  static String ownerKeyFor(AuthSession s) => '${s.apiBase.trim()}|${s.userId}';

  int get length => _pending.length;

  void enqueue({
    required AuthSession session,
    required String jobId,
    required int resultVersion,
  }) {
    final key = '${ownerKeyFor(session)}|$jobId';
    _pending[key] = (
      ownerKey: ownerKeyFor(session),
      jobId: jobId,
      resultVersion: resultVersion,
    );
  }

  Future<int> flushForSession(
    AuthSession session,
    Future<void> Function(String jobId, int resultVersion) sendAck,
  ) async {
    final targetOwner = ownerKeyFor(session);
    var flushed = 0;
    for (final entry in _pending.entries.toList(growable: false)) {
      if (entry.value.ownerKey != targetOwner) continue;
      try {
        await sendAck(entry.value.jobId, entry.value.resultVersion);
        _pending.remove(entry.key);
        flushed++;
      } catch (_) {
        // Keep in queue for next reconnect retry
      }
    }
    return flushed;
  }
}

/// Body-free conversation deletion cleanup queue (V5.1 T5.4):
/// - Immediately records deleted conversation IDs so late events never recreate them.
/// - Stores only opaque {ownerKey, jobId} markers when offline; flushes cancel+cleanup
///   when reconnected under the exact same account.
class TurtleDshCleanupQueue {
  final Set<String> _deletedConversations = <String>{};
  final Map<String, ({String ownerKey, String jobId})> _pendingCleanup = {};

  static String ownerKeyFor(AuthSession s) => '${s.apiBase.trim()}|${s.userId}';

  bool isConversationDeleted(String conversationId) =>
      _deletedConversations.contains(conversationId);

  int get pendingCount => _pendingCleanup.length;

  void markConversationDeleted({
    required AuthSession session,
    required String conversationId,
    Iterable<String> associatedJobIds = const <String>[],
  }) {
    if (conversationId.isNotEmpty) {
      _deletedConversations.add(conversationId);
    }
    final owner = ownerKeyFor(session);
    for (final jobId in associatedJobIds) {
      if (jobId.trim().isEmpty) continue;
      _pendingCleanup['$owner|$jobId'] = (ownerKey: owner, jobId: jobId.trim());
    }
  }

  Future<int> flushForSession(
    AuthSession session,
    Future<void> Function(String jobId) sendCancelAndCleanup,
  ) async {
    final owner = ownerKeyFor(session);
    var cleaned = 0;
    for (final entry in _pendingCleanup.entries.toList(growable: false)) {
      if (entry.value.ownerKey != owner) continue;
      try {
        await sendCancelAndCleanup(entry.value.jobId);
        _pendingCleanup.remove(entry.key);
        cleaned++;
      } catch (_) {}
    }
    return cleaned;
  }
}

/// Smart execution policy for Pro Mode:
/// - Broad/from-scratch creation tasks default to `plan_first` (brainstorm
///   outline & verified data mapping before rendering).
/// - Explicit micro-edits (single-page edit with parentJobId + scopePages),
///   format conversions, or explicit user bypass ("直接生成") take the `direct`
///   fast lane without unnecessary back-and-forth.
class TurtleProExecutionPolicy {
  const TurtleProExecutionPolicy._();

  static final RegExp _directBypassRe = RegExp(
    r'直接生成|跳过大纲|不要大纲|不用大纲|直接出稿|立刻生成|转成\s*pdf|导出\s*pdf|转\s*html',
    caseSensitive: false,
  );

  static String decideExecutionMode({
    required String instruction,
    required bool planFirstEnabled,
    bool hasParentJob = false,
    List<int> scopePages = const <int>[],
  }) {
    if (!planFirstEnabled) return 'direct';
    if (hasParentJob && scopePages.isNotEmpty) return 'direct';
    if (_directBypassRe.hasMatch(instruction.trim())) return 'direct';
    return 'plan_first';
  }
}

class TurtleDshTasksApi {
  TurtleDshTasksApi(this.session, {http.Client? client})
    : _client = client ?? http.Client();

  final AuthSession session;
  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    var base = session.apiBase.replaceAll(RegExp(r'/+$'), '');
    if (!base.endsWith('/api/v1')) {
      base = '$base/api/v1';
    }
    final full = '$base/conversations/turtle/dsh-tasks$path';
    return Uri.parse(full).replace(queryParameters: query);
  }

  Map<String, String> get _headers => <String, String>{
    'Authorization': 'Bearer ${session.token}',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  Future<TurtleDshTaskRecord> submitTask({
    required String requestId,
    required String preset,
    required String prompt,
    String contextVersion = '',
    String baseFileVersion = '',
    bool allowWebSearch = false,
    String executionMode = 'direct',
  }) async {
    final resp = await _client
        .post(
          _uri(''),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{
            'request_id': requestId,
            'preset': preset,
            'prompt': prompt,
            'context_version': contextVersion,
            'base_file_version': baseFileVersion,
            'allow_web_search': allowWebSearch,
            'execution_mode': executionMode,
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (resp.statusCode != 200 && resp.statusCode != 202) {
      throw Exception('submitTask failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<TurtleDshTaskRecord> getTask(String jobId, {int afterSeq = 0}) async {
    final resp = await _client
        .get(
          _uri('/$jobId', afterSeq > 0 ? {'after_seq': '$afterSeq'} : null),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception('getTask failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<TurtleDshTaskRecord> cancelTask(String jobId) async {
    final resp = await _client
        .post(_uri('/$jobId/cancel'), headers: _headers, body: '{}')
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception('cancelTask failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<TurtleDshTaskRecord> submitApproval({
    required String jobId,
    required String requestId,
    required Map<String, dynamic> decision,
  }) async {
    final resp = await _client
        .post(
          _uri('/$jobId/approval'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{
            'request_id': requestId,
            'decision': decision,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception(
        'submitApproval failed (${resp.statusCode}): ${resp.body}',
      );
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<Uint8List> downloadResult(String jobId) async {
    final resp = await _client
        .get(_uri('/$jobId/result'), headers: _headers)
        .timeout(const Duration(seconds: 600));
    if (resp.statusCode != 200) {
      throw Exception(
        'downloadResult failed (${resp.statusCode}): ${resp.body}',
      );
    }
    return resp.bodyBytes;
  }

  Future<TurtleDshTaskRecord> ackDelivery({
    required String jobId,
    required int resultVersion,
  }) async {
    final resp = await _client
        .post(
          _uri('/$jobId/ack'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{'result_version': resultVersion}),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception('ackDelivery failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Sends user refinement feedback during `awaiting_plan_approval` to iterate
  /// on the outline & data mapping without triggering heavy file rendering.
  Future<TurtleDshTaskRecord> revisePlan({
    required String jobId,
    required String feedback,
    bool allowWebSearch = false,
  }) async {
    final resp = await _client
        .post(
          _uri('/$jobId/revise-plan'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{
            'feedback': feedback,
            'allow_web_search': allowWebSearch,
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (resp.statusCode != 200 && resp.statusCode != 202) {
      throw Exception('revisePlan failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Confirms the approved plan version and transitions the task to execution.
  Future<TurtleDshTaskRecord> confirmPlan({
    required String jobId,
    String finalNote = '',
    bool allowWebSearch = false,
  }) async {
    final resp = await _client
        .post(
          _uri('/$jobId/confirm-plan'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{
            'final_note': finalNote,
            'allow_web_search': allowWebSearch,
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (resp.statusCode != 200 && resp.statusCode != 202) {
      throw Exception('confirmPlan failed (${resp.statusCode}): ${resp.body}');
    }
    return TurtleDshTaskRecord.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../auth/auth_session.dart';
import 'turtle_assistant_registry.dart';
import 'turtle_context_sanitizer.dart';
import 'turtle_inline_chat_service.dart';
import 'turtle_job_api.dart';
import 'turtle_session_store.dart';

/// The sheet observes a task. Dismissing it never owns cancellation.
class TurtleJobs {
  TurtleJobs._();
  static final instance = TurtleJobs._();
  final store = TurtleSessionStore.instance;
  final active = <String, TurtleInlineChatService>{};
  final _checking = <String>{};
  final _visible = <String>{};
  final _stopping = <String>{};
  AuthSession? _session;
  Timer? _timer;
  String key(AuthSession s) =>
      TurtleSessionStore.accountKey(s.apiBase, s.userId);
  bool current(AuthSession s) =>
      _session != null && key(_session!) == key(s) && store.isLoadedFor(key(s));
  bool get foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  void attach(AuthSession session) {
    if (session.isExternalUser || !session.effectiveTurtleAccess) {
      detach();
      return;
    }
    _session = session;
    for (final service in active.values) {
      if (key(service.session) == key(session)) unawaited(service.resumeJob());
    }
    unawaited(resume());
  }

  void detach() {
    _timer?.cancel();
    _session = null;
    _visible.clear();
  }

  void visible(String id, bool yes) {
    if (yes) {
      _visible.add(id);
    } else {
      _visible.remove(id);
    }
  }

  Future<void> begin(
    TurtleJobApi api,
    TurtlePersistedSession snapshot,
    TurtleInlineChatService service,
  ) async {
    active[api.id] = service;
    if (_session == null) attach(api.session);
    await store.ensureLoaded(key(api.session));
    if (!current(api.session)) throw const TurtleStopped();
    await store.upsert(
      key(api.session),
      snapshot.copyWith(jobId: api.id, pending: true, unread: false),
    );
  }

  Future<void> finish(
    TurtleJobApi api,
    String sessionId,
    String answer, {
    bool error = false,
    bool seen = false,
  }) async {
    if (!current(api.session)) return;
    final row = store.getById(sessionId);
    if (row == null ||
        !row.pending ||
        row.jobId != api.id ||
        row.messages.isEmpty)
      return;
    final read = foreground && (seen || _visible.contains(sessionId));
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = TurtlePersistedMessage(
      id: row.messages.last.id,
      role: 'assistant',
      content: TurtleContextSanitizer.sanitize(answer, maxChars: 32000).text,
      createdAtMs: now,
      isError: error,
    );
    final next = row.copyWith(
      pending: false,
      unread: !read,
      updatedAtMs: now,
      messages: [...row.messages.take(row.messages.length - 1), last],
    );
    await store.upsert(key(api.session), next);
    if (read && !error) unawaited(api.signal('PATCH'));
  }

  Future<void> read(AuthSession s, TurtlePersistedSession row) async {
    if (!current(s) || row.pending || !row.unread) return;
    await store.upsert(key(s), row.copyWith(unread: false));
    if (row.jobId.isNotEmpty)
      unawaited(TurtleJobApi(s, row.jobId).signal('PATCH'));
  }

  Future<bool> stop(AuthSession s, String id) async {
    if (!current(s) || !_stopping.add(id)) return false;
    try {
      final api = TurtleJobApi(s, id);
      if (!await api.signal('DELETE')) return false;
      if (!current(s)) return false;
      active[id]?.cancel();
      for (final row in store.list().where((e) => e.pending && e.jobId == id)) {
        await finish(api, row.id, '已停止生成', error: true, seen: true);
      }
      return true;
    } finally {
      _stopping.remove(id);
    }
  }

  Future<void> resume() async {
    final session = _session;
    if (session == null) return;
    await store.ensureLoaded(key(session));
    if (!current(session)) return;
    final pending = store
        .list()
        .where((s) => s.pending && s.jobId.isNotEmpty)
        .toList();
    await Future.wait(pending.map((s) => _recover(session, s)));
    if (!current(session)) return;
    _timer?.cancel();
    if (foreground &&
        store.list().any((s) => s.pending && !active.containsKey(s.jobId))) {
      _timer = Timer(const Duration(seconds: 4), () => unawaited(resume()));
    }
  }

  Future<void> _recover(AuthSession s, TurtlePersistedSession row) async {
    final id = row.jobId;
    if (active.containsKey(id) || !_checking.add(id)) return;
    final api = TurtleJobApi(s, id);
    try {
      final ev = await api.status();
      if (!current(s) || active.containsKey(id)) return;
      if (ev == null) {
        if (DateTime.now().millisecondsSinceEpoch - row.updatedAtMs > 30000)
          await finish(api, row.id, '任务未受理或已过期，请重新分析', error: true);
        return;
      }
      if (ev['state'] == 'running') return;
      final service = TurtleInlineChatService(session: s);
      try {
        final base = TurtleAssistantRegistry.byId(row.assistantId);
        final spec = TurtleAssistantRegistry.forTurn(
          base,
          row.messages.length >= 2
              ? row.messages[row.messages.length - 2].content
              : '',
          batch:
              row.draftTools.contains('dunes_task_batch_create_draft') &&
              base.id == TurtleAssistantRegistry.meetingHelperId,
        );
        final answer = await service.acceptJob(ev, spec, row.draftTools);
        await finish(api, row.id, answer);
      } finally {
        service.dispose();
      }
    } on TurtleStopped {
      await finish(api, row.id, '已停止生成', error: true, seen: true);
    } on TurtleJobUnavailable catch (e) {
      await finish(api, row.id, e.message, error: true);
    } catch (_) {
      /* Retry transient connection failures on resume or next poll. */
    } finally {
      _checking.remove(id);
    }
  }
}

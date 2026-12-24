import 'package:flutter/foundation.dart' show kDebugMode;

import 'dart:async';
import 'package:Kelivo/embedded/turtle_reply_text.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'turtle_action_dock.dart';
import 'turtle_assistant_registry.dart';
import 'turtle_bridge.dart';
import 'turtle_context_sanitizer.dart';
import 'turtle_entry_card.dart';
import 'turtle_im_share_card.dart';
import 'turtle_inline_chat_service.dart';
import 'turtle_session_store.dart';
import 'turtle_job_api.dart';
import 'turtle_jobs.dart';
import 'turtle_mac_file_card.dart';

/// 嵌入式原地 Turtle 对话视图：
/// - 接入 `TurtleAssistantRegistry`（支持切换助手、0 工具极速路径与场景工具白名单）；
/// - 接入 `TurtleSessionStore`（自动持久化对话、查看历史、删除与工作台桥接）；
/// - 发送前自动通过 `TurtleContextSanitizer` 脱敏与预算截断，并展示耗时与风险提醒。
class TurtleInlineChatView extends StatefulWidget {
  const TurtleInlineChatView({
    super.key,
    required this.session,
    this.source = 'general',
    this.request,
    this.sheetScrollController,
    this.contextKey = '',
    this.resumeSession,
    this.initialPrompt,
    this.initialDisplayTitle,
    this.autoSendInitialPrompt = false,
    this.onFillBack,
    this.onAfterFillBack,
    this.onOpenWorkspace,
  });

  final AuthSession session;
  final TurtleContextRequest? request;
  final ScrollController? sheetScrollController;
  final String source;
  final String contextKey;
  final TurtlePersistedSession? resumeSession;
  final String? initialPrompt;
  final String? initialDisplayTitle;

  /// 是否进入即自动调用 AI 分析。默认 false：先展示历史记录与快捷提问按钮，等待用户主动输入或点击。
  final bool autoSendInitialPrompt;
  final ValueChanged<String>? onFillBack;
  final VoidCallback? onAfterFillBack;
  final ValueChanged<TurtlePersistedSession>? onOpenWorkspace;

  @override
  State<TurtleInlineChatView> createState() => TurtleInlineChatViewState();
}

class TurtleInlineChatViewState extends State<TurtleInlineChatView> {
  late final TurtleInlineChatService _service = TurtleInlineChatService(
    session: widget.session,
  );
  final TextEditingController _inputCtrl = TextEditingController();
  final _ownScroll = ScrollController();
  ScrollController get _scrollCtrl =>
      widget.sheetScrollController ?? _ownScroll;
  bool _follow = true, _scheduled = false, _stopped = false;
  String _coverage = '';
  bool _lastWasInitial = false;

  final List<TurtleInlineMessage> _messages = <TurtleInlineMessage>[];
  final Map<String, ({int? ttftMs, int totalMs})> _metricsById =
      <String, ({int? ttftMs, int totalMs})>{};
  final Map<String, List<String>> _stepsByMsgId = <String, List<String>>{};
  final Set<String> _expandedStepsMsgIds = <String>{};
  String? _copiedMsgId;
  Timer? _copiedResetTimer;

  void _recordStep(String msgId, String rawStatus) {
    final s = rawStatus.trim();
    if (s.isEmpty) return;
    final list = _stepsByMsgId.putIfAbsent(msgId, () => <String>[]);
    if (list.isEmpty || list.last != s) {
      list.add(s);
    }
  }

  bool _sending = false;
  bool _showHistory = false;
  String? _historyAssistantFilter;
  String _lastUserPrompt = '';
  String? _lastDisplayUserText;
  TurtleSanitizedContext? _lastSanitizeNotice;
  bool _contextAttached = false;
  String _attachedContextPrompt = '';
  late TurtleAssistantSpec _assistant = TurtleAssistantRegistry.forSource(
    widget.source,
  );
  late String _activeSessionId = 'ts_${DateTime.now().microsecondsSinceEpoch}';
  late int _activeSessionCreatedMs = DateTime.now().millisecondsSinceEpoch;
  String _activeSessionTitle = '';

  List<({String label, String prompt, IconData icon})> _quickPromptsFor(
    TurtleAssistantSpec spec,
  ) => switch (spec.id) {
    TurtleAssistantRegistry.imDigestId => const [
      (
        label: '总结讨论要点',
        prompt: '请总结这段会话的核心讨论要点与当前结论，使用简洁 Markdown 和要点列表输出。',
        icon: Icons.summarize_outlined,
      ),
      (
        label: '提炼待办事项',
        prompt: '请从这段会话中提炼需要跟进的待办事项（含事项、建议责任人与紧急程度）。',
        icon: Icons.task_alt_rounded,
      ),
      (
        label: '排查风险/敏感信息',
        prompt: '请检查这段会话中是否存在风险卡点、未决争议或疑似明文密码/敏感信息并给出处理建议。',
        icon: Icons.shield_outlined,
      ),
      (
        label: '起草回复话术',
        prompt: '请结合当前对话语境，帮我起草一条专业、简明的回复。',
        icon: Icons.reply_rounded,
      ),
    ],
    TurtleAssistantRegistry.meetingHelperId => const [
      (
        label: '总结核心结论',
        prompt: '请提炼这次会议的核心结论与关键决策。',
        icon: Icons.summarize_outlined,
      ),
      (
        label: '拆解千机任务',
        prompt: '请按责任人与时间建议，将会议行动项拆解为可执行任务清单。',
        icon: Icons.task_alt_rounded,
      ),
      (
        label: '列出未决风险',
        prompt: '请列出会议中尚未闭环的问题与风险点。',
        icon: Icons.warning_amber_rounded,
      ),
    ],
    TurtleAssistantRegistry.weeklyWriterId => const [
      (
        label: '草拟本周周报',
        prompt: '请按「本周完成 / 推进中 / 风险卡点 / 下周计划」草拟一份结构化周报。',
        icon: Icons.edit_note_rounded,
      ),
      (
        label: '提炼重点成果',
        prompt: '请帮我提炼本周最值得汇报的 3-5 项重点成果。',
        icon: Icons.star_outline_rounded,
      ),
      (
        label: '梳理需协调事项',
        prompt: '请汇总需要跨部门协同推进或领导决策的事项。',
        icon: Icons.handshake_outlined,
      ),
    ],
    TurtleAssistantRegistry.approvalReviewId => const [
      (
        label: '速审金额与风险',
        prompt: '请快速核查这份审批单的关键金额、主体、日期与潜在风险点。',
        icon: Icons.verified_user_outlined,
      ),
      (
        label: '检查缺漏字段',
        prompt: '请检查是否存在关键信息缺失或描述不清的地方。',
        icon: Icons.fact_check_outlined,
      ),
    ],
    TurtleAssistantRegistry.taskPlannerId => const [
      (
        label: '按紧急程度排序',
        prompt: '请按紧急度与业务影响对当前任务排序，给出优先处理建议。',
        icon: Icons.sort_rounded,
      ),
      (
        label: '拆解子任务',
        prompt: '请帮我把目标任务拆解为清晰可执行的子任务步骤。',
        icon: Icons.account_tree_outlined,
      ),
    ],
    _ => const [
      (
        label: '总结关键信息',
        prompt: '请帮我简洁总结当前上下文里的关键信息与结论。',
        icon: Icons.summarize_outlined,
      ),
      (
        label: '给出下一步建议',
        prompt: '请基于当前信息给出 3 条最可落地的下一步建议。',
        icon: Icons.lightbulb_outline_rounded,
      ),
    ],
  };

  String get _userKey => TurtleSessionStore.accountKey(
    widget.session.apiBase,
    widget.session.userId,
  );

  TurtlePersistedSession buildCurrentPersistedSession() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final firstUser = _messages.firstWhere(
      (m) => m.role == 'user' && m.content.trim().isNotEmpty,
      orElse: () =>
          const TurtleInlineMessage(id: '', role: 'user', content: '新对话'),
    );
    final rawTitle = _activeSessionTitle.trim().isNotEmpty
        ? _activeSessionTitle.trim()
        : firstUser.content.trim();
    final title = rawTitle.length > 26
        ? '${rawTitle.substring(0, 26)}…'
        : rawTitle;
    return TurtlePersistedSession(
      id: _activeSessionId,
      assistantId: _assistant.id,
      source: widget.source,
      sourceTag: _assistant.sourceTag,
      contextKey: widget.contextKey,
      title: title.isEmpty
          ? '新对话'
          : TurtleContextSanitizer.sanitize(title).text,
      createdAtMs: _activeSessionCreatedMs,
      updatedAtMs: now,
      pinnedContext: _attachedContextPrompt.trim(),
      messages: _messages
          .map((m) {
            final metric = _metricsById[m.id];
            return TurtlePersistedMessage(
              id: m.id,
              role: m.role,
              content: TurtleContextSanitizer.sanitize(m.content).text,
              createdAtMs: now,
              isError: m.isError,
              ttftMs: metric?.ttftMs,
              totalMs: metric?.totalMs,
            );
          })
          .toList(growable: false),
    );
  }

  String get _origin => TurtleSessionStore.promptKey(
    widget.initialPrompt ?? '',
    widget.request?.unreadContext?.toString() ?? '',
    widget.request?.periodStart ?? '',
    widget.request?.periodEnd ?? '',
  );

  final _jobs = TurtleJobs.instance;
  String _jobId = '';
  bool _watching = false;
  bool _interruptedWaiting = false;
  bool _checkingResume = false;
  void _onJobsChanged() {
    if (!mounted ||
        !_watching ||
        !TurtleSessionStore.instance.isLoadedFor(_userKey))
      return;
    final row = TurtleSessionStore.instance.getById(_activeSessionId);
    if (row == null || row.pending || row.jobId != _jobId) return;
    _watching = false;
    _sending = false;
    _interruptedWaiting = false;
    final failed = row.messages.isNotEmpty && row.messages.last.isError;
    _restoreSession(row);
    showDunesToast(
      context,
      failed ? '执行失败，请重试' : '已恢复执行并完成',
      kind: failed ? DunesToastKind.error : DunesToastKind.normal,
    );
  }

  static bool _isInterruptedErrorText(String text) {
    final lower = text.toLowerCase();
    return text.contains('中断') ||
        text.contains('超时') ||
        text.contains('未完成') ||
        text.contains('恢复') ||
        text.contains('连接') ||
        lower.contains('timeout') ||
        lower.contains('eof');
  }

  Future<void> _resumeOrRetryTurn(
    String prompt, {
    bool initial = false,
    String? displayUserText,
    bool isInterrupted = false,
  }) async {
    final rawText = prompt.trim();
    if (rawText.isEmpty || _checkingResume) return;
    if (_sending && !_interruptedWaiting) return;
    if (_jobId.isNotEmpty && (isInterrupted || _interruptedWaiting)) {
      _checkingResume = true;
      final sessionId = _activeSessionId;
      final jobId = _jobId;
      final api = TurtleJobApi(widget.session, jobId);
      try {
        final ev = await api.status();
        if (!mounted) return;
        if (ev != null && ev['state'] == 'running') {
          setState(() {
            _watching = true;
            _sending = true;
            _interruptedWaiting = false;
            if (_messages.isNotEmpty && _messages.last.role == 'assistant') {
              _messages[_messages.length - 1] = _messages.last.copyWith(
                statusText: '已恢复执行，正在同步后台结果…',
                isStreaming: true,
                isError: false,
              );
            }
          });
          _jobs.visible(sessionId, true);
          unawaited(_jobs.resume());
          showDunesToast(context, '已恢复执行');
          return;
        }
        if (ev != null && ev['state'] == 'done') {
          final base = _assistant;
          final spec = TurtleAssistantRegistry.forTurn(
            base,
            rawText,
            source: widget.source,
            batch: initial && widget.request?.batchTasks == true,
          );
          final allowedDrafts = spec.allowedToolNames
              .where((n) => n.endsWith('_draft'))
              .toList();
          final answer = await _service.acceptJob(ev, spec, allowedDrafts);
          await _jobs.finish(api, sessionId, answer, seen: true);
          if (!mounted) return;
          setState(() {
            _watching = false;
            _sending = false;
            _interruptedWaiting = false;
            if (_messages.isNotEmpty && _messages.last.role == 'assistant') {
              _messages[_messages.length - 1] = _messages.last.copyWith(
                content: answer,
                statusText: '',
                isStreaming: false,
                isError: false,
              );
            }
          });
          final persisted = buildCurrentPersistedSession().copyWith(
            pending: false,
            unread: false,
          );
          await TurtleSessionStore.instance.upsert(_userKey, persisted);
          _service.restoreHistory(
            persisted.messages
                .where((m) => !m.isError)
                .map((m) => {'role': m.role, 'content': m.content})
                .toList(growable: false),
            assistant: spec,
            pinnedContext: _attachedContextPrompt.trim(),
          );
          final saved = TurtleSessionStore.instance.getById(sessionId);
          if (saved != null && _jobs.current(widget.session)) {
            TurtleBridge.instance.publishSyncedInlineSession(saved);
          }
          if (!mounted) return;
          showDunesToast(context, '已恢复执行并获取结果');
          _scrollToBottom();
          return;
        }
      } catch (_) {
        // 状态查询失败时回退到重新恢复执行，避免界面卡死。
      } finally {
        _checkingResume = false;
      }
      if (!mounted) return;
    }
    setState(() {
      _watching = false;
      _sending = false;
      _interruptedWaiting = false;
    });
    await sendPrompt(
      rawText,
      displayUserText: displayUserText,
      initial: initial,
      refresh: true,
      resuming: true,
    );
  }

  Future<void> _stopJob() async {
    _stopped = true;
    _service.cancel();
    if (_jobId.isEmpty) {
      if (mounted) showDunesToast(context, '已停止生成');
      return;
    }
    final ok = await _jobs.stop(widget.session, _jobId);
    if (!mounted) return;
    showDunesToast(context, ok ? '已停止生成' : '已停止本地接收');
  }

  @override
  void initState() {
    super.initState();
    TurtleSessionStore.instance.addListener(_onJobsChanged);
    final notice = widget.request?.sanitized;
    if (notice != null && notice.hasNotice) _lastSanitizeNotice = notice;
    final initialTitle = (widget.initialDisplayTitle ?? '').trim();
    if (initialTitle.isNotEmpty) {
      _activeSessionTitle = initialTitle;
    }
    final initial = (widget.initialPrompt ?? '').trim();
    if (initial.isNotEmpty) {
      _attachedContextPrompt = initial;
      _contextAttached = true;
    }
    unawaited(_bootstrapHistoryAndOptionalPrompt(initial));
  }

  Future<void> _bootstrapHistoryAndOptionalPrompt(String initial) async {
    await TurtleSessionStore.instance.ensureLoaded(_userKey);
    if (!mounted || !TurtleSessionStore.instance.isLoadedFor(_userKey)) return;
    if (_sending || _messages.isNotEmpty) return;
    final resume = widget.resumeSession;
    if (resume != null) {
      _restoreSession(TurtleSessionStore.instance.getById(resume.id) ?? resume);
      return;
    }
    if (widget.autoSendInitialPrompt && initial.isNotEmpty) {
      if (widget.contextKey.isNotEmpty) {
        final matches = TurtleSessionStore.instance
            .list(contextKey: widget.contextKey)
            .where((s) => (s.pending || s.unread) && s.origin == _origin);
        if (matches.isNotEmpty) {
          _restoreSession(matches.first);
          return;
        }
      }
      await sendPrompt(
        initial,
        displayUserText: widget.initialDisplayTitle,
        initial: true,
      );
      return;
    }
  }

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    TurtleSessionStore.instance.removeListener(_onJobsChanged);
    _jobs.visible(_activeSessionId, false);
    if (_messages.isNotEmpty) {
      final fallbackTitle = _activeSessionTitle.trim().isNotEmpty
          ? _activeSessionTitle.trim()
          : _lastUserPrompt.trim();
      TurtleBridge.instance.recordClosedInlineSession(
        sessionId: _activeSessionId,
        title: fallbackTitle.isEmpty ? '轻副驾驶对话' : fallbackTitle,
      );
    }
    if (!_sending || _watching) _service.dispose();
    _inputCtrl.dispose();
    _ownScroll.dispose();
    super.dispose();
  }

  void clearConversation() {
    if (_sending) return;
    _jobs.visible(_activeSessionId, false);
    _service.reset();
    setState(() {
      _messages.clear();
      _lastUserPrompt = '';
      _coverage = '';
      _lastWasInitial = false;
      _metricsById.clear();
      _stepsByMsgId.clear();
      _expandedStepsMsgIds.clear();
      _copiedMsgId = null;
      _lastSanitizeNotice = null;
      _showHistory = false;
      _contextAttached = _attachedContextPrompt.trim().isNotEmpty;
      _activeSessionId = 'ts_${DateTime.now().microsecondsSinceEpoch}';
      _activeSessionCreatedMs = DateTime.now().millisecondsSinceEpoch;
      _activeSessionTitle = '';
    });
  }

  TurtleAssistantSpec _resolveAssistantById(String id) {
    if (id.startsWith('ws:')) {
      final rawId = id.substring(3);
      for (final wa in TurtleBridge.instance.workspaceAssistants.value) {
        if (wa.id == rawId) {
          return TurtleAssistantSpec(
            id: id,
            name: wa.name,
            subtitle: 'Turtle 工作台助手',
            icon: Icons.smart_toy_outlined,
            defaultTier: TurtleModelTier.standard,
            allowedToolNames: const <String>[
              'dunes_todos_list',
              'dunes_tasks_list',
              'dunes_task_detail',
              'dunes_kb_retrieve',
              'dunes_meetings_list',
            ],
            sourceTag: '工作台',
            systemPrompt: wa.systemPrompt.isNotEmpty
                ? wa.systemPrompt
                : '你是 Turtle 工作台助手「${wa.name}」，请用简洁清晰的中文回答。',
          );
        }
      }
    }
    return TurtleAssistantRegistry.byId(id);
  }

  void _restoreSession(TurtlePersistedSession s) {
    if (_sending) return;
    if (widget.request != null && s.contextKey != widget.contextKey) return;
    _jobs.visible(_activeSessionId, false);
    _jobs.visible(s.id, s.pending);
    _watching = s.pending;
    _sending = s.pending;
    _interruptedWaiting = false;
    _jobId = s.jobId;
    unawaited(_jobs.read(widget.session, s));
    _contextAttached = _attachedContextPrompt.isNotEmpty;
    String restoredPrompt = '';
    if (s.messages.isNotEmpty && s.messages.last.role == 'assistant') {
      for (int i = s.messages.length - 2; i >= 0; i--) {
        final candidate = s.messages[i];
        if (candidate.role == 'user' && candidate.content.trim().isNotEmpty) {
          restoredPrompt = candidate.content.trim();
          break;
        }
      }
    }
    _lastUserPrompt = restoredPrompt;
    _lastDisplayUserText = restoredPrompt.isNotEmpty ? restoredPrompt : null;
    _coverage = '';
    final spec = _resolveAssistantById(s.assistantId);
    final restoredPin = s.pinnedContext.trim().isNotEmpty
        ? s.pinnedContext.trim()
        : _attachedContextPrompt.trim();
    _service.restoreHistory(
      s.messages
          .where((m) => !m.isError)
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(growable: false),
      assistant: spec,
      pinnedContext: restoredPin,
    );
    setState(() {
      _assistant = spec;
      _activeSessionId = s.id;
      _activeSessionCreatedMs = s.createdAtMs;
      _activeSessionTitle = s.title;
      _showHistory = false;
      _lastSanitizeNotice = null;
      _metricsById.clear();
      _messages
        ..clear()
        ..addAll(
          s.messages.map((m) {
            if (m.totalMs != null) {
              _metricsById[m.id] = (ttftMs: m.ttftMs, totalMs: m.totalMs!);
            }
            return TurtleInlineMessage(
              id: m.id,
              role: m.role,
              content: m.content,
              isStreaming: s.pending && m.id == s.messages.last.id,
              statusText: s.pending && m.id == s.messages.last.id
                  ? '后台分析中，关闭窗口后可在历史中查看'
                  : '',
              isError: m.isError,
            );
          }),
        );
    });
    _scrollToBottom();
  }

  void _switchAssistant(TurtleAssistantSpec spec) {
    if (_sending || spec.id == _assistant.id) return;
    setState(() {
      _assistant = spec;
      _showHistory = false;
    });
    _contextAttached = _attachedContextPrompt.isNotEmpty;
    if (_messages.isNotEmpty) {
      _service.restoreHistory(
        _messages
            .where((m) => !m.isError && m.content.trim().isNotEmpty)
            .map((m) => {'role': m.role, 'content': m.content})
            .toList(growable: false),
        assistant: spec,
        pinnedContext: _attachedContextPrompt.trim(),
      );
    }
    showDunesToast(
      context,
      spec.usesTools ? '已切换至「${spec.name}」' : '已切换至「${spec.name}（极速模式）」',
    );
  }

  Future<void> sendPrompt(
    String prompt, {
    String? displayUserText,
    bool initial = false,
    bool refresh = false,
    bool resuming = false,
  }) async {
    final rawText = prompt.trim();
    if (rawText.isEmpty || _sending) return;
    _follow = true;
    _stopped = false;
    _interruptedWaiting = false;
    _lastWasInitial = initial;
    final attach = _contextAttached;
    final sendText = initial
        ? rawText
        : (_contextAttached && _attachedContextPrompt.trim().isNotEmpty)
        ? '${_attachedContextPrompt.trim()}\n\n用户问题：$rawText'
        : rawText;
    final shownText = (displayUserText ?? '').trim().isNotEmpty
        ? displayUserText!.trim()
        : rawText;
    _lastUserPrompt = rawText;
    _coverage = '';
    _lastDisplayUserText = shownText;
    _contextAttached = false;

    final userMsg = TurtleInlineMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      role: 'user',
      content: TurtleContextSanitizer.sanitize(shownText).text,
    );
    final assistantId = 'a_${DateTime.now().microsecondsSinceEpoch}';
    final assistantMsg = TurtleInlineMessage(
      id: assistantId,
      role: 'assistant',
      content: '',
      statusText: resuming
          ? '已恢复执行，正在继续…'
          : initial && widget.request?.unreadContext != null
          ? '正在读取未读消息…'
          : _assistant.usesTools
          ? '${_assistant.name}正在分析…'
          : '极速分析中…',
      isStreaming: true,
    );

    if (resuming && mounted) {
      showDunesToast(context, '已恢复执行');
    }

    setState(() {
      _sending = true;
      _showHistory = false;
      if (refresh &&
          _messages.length >= 2 &&
          (_messages.last.isError || _messages.last.isStreaming) &&
          _messages[_messages.length - 2].role == 'user') {
        final failed = _messages.removeLast();
        _stepsByMsgId.remove(failed.id);
        _metricsById.remove(failed.id);
        _messages.removeLast();
      }
      _messages.add(userMsg);
      _messages.add(assistantMsg);
    });
    _scrollToBottom();

    final request = widget.request;
    final contextKey = widget.contextKey;
    final session = widget.session;
    final api = TurtleJobApi(session, TurtleJobApi.newId());
    _jobId = api.id;
    final sessionId = _activeSessionId;
    final service = _service;
    if (_attachedContextPrompt.trim().isNotEmpty) {
      service.setPinnedContext(_attachedContextPrompt);
    }
    service.prepareTurn();
    final period = initial && request?.periodStart != null;
    final turn = TurtleAssistantRegistry.forTurn(
      _assistant,
      rawText,
      source: widget.source,
      direct:
          initial &&
          !period &&
          const {'approval', 'im', 'weekly_report'}.contains(widget.source),
      batch: initial && request?.batchTasks == true,
    );
    final useServerJob =
        widget.source != 'qianji' &&
        turn.id != TurtleAssistantRegistry.qianjiAnalystId;
    final snapshot = buildCurrentPersistedSession().copyWith(
      origin: initial ? _origin : '',
      draftTools: turn.allowedToolNames
          .where((n) => n.endsWith('_draft'))
          .toList(),
    );
    bool seen() =>
        mounted && !_showHistory && (ModalRoute.of(context)?.isCurrent ?? true);
    try {
      if (useServerJob) {
        await _jobs.begin(api, snapshot, service);
        if (service.cancelled) throw const TurtleStopped();
      }
      final finalAnswer = await service.send(
        job: useServerJob ? api : null,
        backgroundBP: initial && widget.session.effectiveBpStudioMcpAccess
            ? request?.backgroundBP
            : null,
        unreadContext: initial || attach ? request?.unreadContext : null,
        cacheScope: initial ? contextKey : null,
        refresh: refresh,
        periodStart: period ? request!.periodStart : null,
        periodEnd: period ? request!.periodEnd : null,
        userText: sendText,
        assistant: turn,
        onSanitized: (notice) {
          if (mounted) setState(() => _lastSanitizeNotice = notice);
        },
        onMetrics: ({required int? ttftMs, required int totalMs}) {
          _metricsById[assistantId] = (ttftMs: ttftMs, totalMs: totalMs);
        },
        onDelta: (accumulated, status) {
          if (!mounted) return;
          final idx = _messages.indexWhere((m) => m.id == assistantId);
          if (idx < 0) return;
          setState(() {
            _recordStep(assistantId, status);
            _messages[idx] = _messages[idx].copyWith(
              content: accumulated,
              statusText: status,
              isStreaming: true,
            );
          });
          _scrollToBottom();
        },
      );
      if (service.coverage.isNotEmpty) _coverage = service.coverage;
      if (service.cacheHit) _coverage += '已复用相同内容的分析';
      if (useServerJob) {
        await _jobs.finish(api, sessionId, finalAnswer, seen: seen());
      }
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx >= 0) {
        setState(
          () => _messages[idx] = _messages[idx].copyWith(
            content: finalAnswer,
            statusText: '',
            isStreaming: false,
          ),
        );
      }
      if (!useServerJob) {
        await TurtleSessionStore.instance.upsert(
          _userKey,
          buildCurrentPersistedSession(),
        );
      }
      final saved = TurtleSessionStore.instance.getById(sessionId);
      if (saved != null && _jobs.current(session))
        TurtleBridge.instance.publishSyncedInlineSession(saved);
    } catch (e) {
      if (e is TimeoutException && e.message == '稍后恢复后台分析') {
        _watching = mounted;
        _interruptedWaiting = mounted;
        if (mounted) {
          _jobs.visible(sessionId, true);
          final idx = _messages.indexWhere((m) => m.id == assistantId);
          if (idx >= 0) {
            setState(
              () => _messages[idx] = _messages[idx].copyWith(
                statusText: '连接等待超时，仍在后台尝试恢复，可点击「继续」立即同步',
                isStreaming: true,
              ),
            );
          }
          showDunesToast(context, '连接等待超时，正在后台尝试恢复，也可点击继续');
        }
        return;
      }
      _contextAttached = attach;
      final stopped = e is TurtleStopped || _stopped;
      final error = stopped
          ? '已停止生成'
          : e is TimeoutException
          ? '资料读取超时，请点击继续或重试'
          : '请求失败：${TurtleContextSanitizer.sanitize(e.toString().replaceFirst("Exception: ", ""), maxChars: 150).text}';
      if (useServerJob) {
        await _jobs.finish(api, sessionId, error, error: true, seen: seen());
      }
      if (!mounted) return;
      if (!stopped) {
        showDunesToast(context, '执行失败，请重试', kind: DunesToastKind.error);
      }
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx >= 0) {
        final existing = _messages[idx].content.trim();
        final keepPartial = stopped && existing.isNotEmpty;
        final displayError = !stopped && existing.isNotEmpty && !existing.contains(error)
            ? '$existing\n\n> $error'
            : error;
        setState(
          () => _messages[idx] = _messages[idx].copyWith(
            content: keepPartial ? _messages[idx].content : displayError,
            statusText: '',
            isStreaming: false,
            isError: !keepPartial,
          ),
        );
      }
      if (!useServerJob) {
        await TurtleSessionStore.instance.upsert(
          _userKey,
          buildCurrentPersistedSession(),
        );
      }
    } finally {
      _jobs.active.remove(api.id);
      if (!mounted) {
        service.dispose();
      } else {
        setState(() => _sending = _watching);
        _scrollToBottom();
      }
      unawaited(_jobs.resume());
    }
  }

  void _scrollToBottom() {
    if (!_follow || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_follow || !_scrollCtrl.hasClients) return;
      if (_sending) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        return;
      }
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _handleInputSubmit() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    if ((text == '继续' || text == '继续执行') &&
        _messages.length >= 2 &&
        (_messages.last.isError || _interruptedWaiting) &&
        _messages[_messages.length - 2].role == 'user' &&
        (!_sending || _interruptedWaiting)) {
      _inputCtrl.clear();
      final retryPrompt = _lastUserPrompt.isNotEmpty
          ? _lastUserPrompt
          : _messages[_messages.length - 2].content;
      unawaited(
        _resumeOrRetryTurn(
          retryPrompt,
          initial: _lastWasInitial,
          displayUserText: _lastDisplayUserText ?? retryPrompt,
          isInterrupted: true,
        ),
      );
      return;
    }
    if (_sending) return;
    _inputCtrl.clear();
    unawaited(sendPrompt(text));
  }

  Widget _buildThinkingTimeline({
    required TurtleInlineMessage msg,
    required ({int? ttftMs, int totalMs})? metric,
    required bool isDark,
    required Color muted,
    required Color border,
  }) {
    final steps = _stepsByMsgId[msg.id] ?? const <String>[];
    final isRunning = msg.isStreaming && msg.statusText.isNotEmpty;
    final expanded = _expandedStepsMsgIds.contains(msg.id);
    final chipBg = isDark ? const Color(0xFF252038) : const Color(0xFFF5F1FD);
    final activeColor = isDark ? const Color(0xFFC4B5FD) : kTurtleBridgePurple;

    if (isRunning) {
      final completed = steps.length > 1
          ? steps.sublist(0, steps.length - 1)
          : const <String>[];
      return Padding(
        padding: EdgeInsets.only(bottom: msg.content.isNotEmpty ? 10 : 0),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: chipBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: kTurtleBridgePurple.withValues(
                alpha: isDark ? 0.30 : 0.16,
              ),
              width: 0.7,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in completed.take(3)) ...[
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 12.5,
                      color: activeColor.withValues(alpha: 0.75),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        s,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              Row(
                children: [
                  _TurtleBreathingDot(color: activeColor, size: 7),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      msg.statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: activeColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TurtleElapsedText(
                    key: ValueKey('inline-elapsed-${msg.id}'),
                    color: muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (steps.isEmpty) return const SizedBox.shrink();
    final durationLabel = metric != null
        ? ' · ${(metric.totalMs / 1000).toStringAsFixed(1)}s'
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedStepsMsgIds.remove(msg.id);
                } else {
                  _expandedStepsMsgIds.add(msg.id);
                }
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border, width: 0.7),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_rounded, size: 12.5, color: activeColor),
                  const SizedBox(width: 5),
                  Text(
                    '已完成 ${steps.length} 步分析$durationLabel',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: activeColor,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 14,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final s in steps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: activeColor.withValues(alpha: 0.8),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    s,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryPanel({
    required bool isDark,
    required Color surface,
    required Color border,
    required Color ink,
    required Color muted,
  }) {
    return ListenableBuilder(
      listenable: TurtleSessionStore.instance,
      builder: (context, _) {
        final items = !TurtleSessionStore.instance.isLoadedFor(_userKey)
            ? <TurtlePersistedSession>[]
            : TurtleSessionStore.instance.list(
                assistantId: _historyAssistantFilter,
                contextKey: widget.request == null ? null : widget.contextKey,
              );
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _HorizontalScrollBox(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                    child: Row(
                      children: [
                        _historyFilterChip(
                          label: '全部',
                          selected: _historyAssistantFilter == null,
                          isDark: isDark,
                          onTap: () =>
                              setState(() => _historyAssistantFilter = null),
                        ),
                        for (final spec in TurtleAssistantRegistry.all) ...[
                          const SizedBox(width: 6),
                          _historyFilterChip(
                            label: spec.name,
                            selected: _historyAssistantFilter == spec.id,
                            isDark: isDark,
                            onTap: () => setState(
                              () => _historyAssistantFilter = spec.id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (items.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: muted,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('清空历史记录'),
                          content: const Text(
                            '确定清空当前账号的 Turtle 轻副驾驶历史记录吗？（不会删除工作台内已同步的话题）',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('清空'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) {
                        TurtleInlineChatService.clearCache();
                        await TurtleSessionStore.instance.clearAll(_userKey);
                      }
                    },
                    child: const Text('清空', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        '暂无历史记录',
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final s = items[idx];
                        final active = s.id == _activeSessionId;
                        final dt = DateTime.fromMillisecondsSinceEpoch(
                          s.updatedAtMs,
                        );
                        final timeStr =
                            '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
                            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        return Material(
                          color: surface,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _restoreSession(s),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: active ? kTurtleBridgePurple : border,
                                  width: active ? 1.1 : 0.8,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: kTurtleBridgePurple
                                                    .withValues(
                                                      alpha: isDark
                                                          ? 0.24
                                                          : 0.10,
                                                    ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                s.sourceTag,
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: kTurtleBridgePurple,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                s.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: ink,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          s.pending
                                              ? '$timeStr · 分析中'
                                              : s.unread
                                              ? '$timeStr · ${s.messages.last.isError ? "未完成" : "已完成"} · 未读'
                                              : '$timeStr · ${s.messages.length} 条消息',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: s.pending ? '分析完成后可删除' : '删除记录',
                                    padding: const EdgeInsets.all(6),
                                    constraints: const BoxConstraints(),
                                    onPressed: s.pending
                                        ? null
                                        : () {
                                            TurtleInlineChatService.clearCache();
                                            unawaited(
                                              TurtleSessionStore.instance
                                                  .delete(_userKey, s.id),
                                            );
                                          },
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _historyFilterChip({
    required String label,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? kTurtleBridgePurple
              : (isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? kTurtleBridgePurple
                : (isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFE3DDF2)),
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? Colors.white
                : (isDark ? Colors.white70 : const Color(0xFF4A445E)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF14121B) : const Color(0xFFF7F5FB);
    final surface = isDark ? const Color(0xFF1E1B29) : Colors.white;
    final border = isDark ? const Color(0xFF2E293D) : const Color(0xFFE9E3F4);
    final ink = isDark ? const Color(0xFFF2EFFA) : const Color(0xFF1E192B);
    final muted = isDark ? const Color(0xFF9F98B2) : const Color(0xFF746E85);

    return ColoredBox(
      color: bg,
      child: Column(
        children: [
          // 助手切换 + 历史 + 新建对话轻工具条
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: surface,
              border: Border(bottom: BorderSide(color: border, width: 0.7)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PopupMenuButton<TurtleAssistantSpec>(
                      tooltip: '切换助手',
                      enabled: !_sending,
                      onSelected: _switchAssistant,
                      itemBuilder: (_) {
                        final wsAssistants =
                            TurtleBridge.instance.workspaceAssistants.value;
                        final wsSpecs = <TurtleAssistantSpec>[
                          for (final wa in wsAssistants)
                            TurtleAssistantSpec(
                              id: 'ws:${wa.id}',
                              name: wa.name,
                              subtitle: 'Turtle 工作台助手',
                              icon: Icons.smart_toy_outlined,
                              defaultTier: TurtleModelTier.standard,
                              allowedToolNames: const <String>[
                                'dunes_todos_list',
                                'dunes_tasks_list',
                                'dunes_task_detail',
                                'dunes_kb_retrieve',
                                'dunes_meetings_list',
                              ],
                              sourceTag: '工作台',
                              systemPrompt: wa.systemPrompt.isNotEmpty
                                  ? wa.systemPrompt
                                  : '你是 Turtle 工作台助手「${wa.name}」，请用简洁清晰的中文回答。',
                            ),
                        ];
                        return [
                          for (final spec in TurtleAssistantRegistry.all)
                            PopupMenuItem<TurtleAssistantSpec>(
                              value: spec,
                              child: Row(
                                children: [
                                  Icon(
                                    spec.icon,
                                    size: 16,
                                    color: spec.id == _assistant.id
                                        ? kTurtleBridgePurple
                                        : muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          spec.name,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: spec.id == _assistant.id
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        Text(
                                          spec.usesTools
                                              ? spec.subtitle
                                              : '${spec.subtitle} · 极速',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (spec.id == _assistant.id)
                                    const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: kTurtleBridgePurple,
                                    ),
                                ],
                              ),
                            ),
                          if (wsSpecs.isNotEmpty) ...[
                            const PopupMenuDivider(),
                            PopupMenuItem<TurtleAssistantSpec>(
                              enabled: false,
                              height: 26,
                              child: Text(
                                'Turtle 工作台助手',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: muted,
                                ),
                              ),
                            ),
                            for (final spec in wsSpecs)
                              PopupMenuItem<TurtleAssistantSpec>(
                                value: spec,
                                child: Row(
                                  children: [
                                    Icon(
                                      spec.icon,
                                      size: 16,
                                      color: spec.id == _assistant.id
                                          ? kTurtleBridgePurple
                                          : muted,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        spec.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: spec.id == _assistant.id
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (spec.id == _assistant.id)
                                      const Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: kTurtleBridgePurple,
                                      ),
                                  ],
                                ),
                              ),
                          ] else ...[
                            const PopupMenuDivider(),
                            PopupMenuItem<TurtleAssistantSpec>(
                              enabled: false,
                              height: 30,
                              child: Text(
                                '打开一次完整工作区后可同步工作台助手',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ),
                          ],
                        ];
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: kTurtleBridgePurple.withValues(
                            alpha: isDark ? 0.20 : 0.08,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _assistant.icon,
                              size: 13.5,
                              color: kTurtleBridgePurple,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                _assistant.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: kTurtleBridgePurple,
                                ),
                              ),
                            ),
                            if (!_assistant.usesTools) ...[
                              const SizedBox(width: 4),
                              const Text(
                                '极速',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: kTurtleBridgePurple,
                                ),
                              ),
                            ],
                            const SizedBox(width: 2),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 15,
                              color: kTurtleBridgePurple,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: _showHistory ? kTurtleBridgePurple : muted,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    unawaited(
                      TurtleSessionStore.instance.ensureLoaded(_userKey),
                    );
                    setState(() => _showHistory = !_showHistory);
                  },
                  icon: Icon(
                    _showHistory
                        ? Icons.chat_bubble_outline_rounded
                        : Icons.history_rounded,
                    size: 15,
                  ),
                  label: Text(
                    _showHistory ? '返回对话' : '历史',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '新对话',
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(),
                  onPressed: _sending ? null : clearConversation,
                  icon: Icon(
                    Icons.add_comment_outlined,
                    size: 17,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
          if (_lastSanitizeNotice != null &&
              _lastSanitizeNotice!.hasNotice &&
              !_showHistory)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: isDark ? const Color(0xFF3A2D16) : const Color(0xFFFFF8E8),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    size: 14,
                    color: Color(0xFFB96B00),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _lastSanitizeNotice!.warnings.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark
                            ? const Color(0xFFFFD88A)
                            : const Color(0xFF8C5200),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _lastSanitizeNotice = null),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: Color(0xFFB96B00),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final isHistory = child.key == const ValueKey('history');
                final offset = Tween<Offset>(
                  begin: Offset(isHistory ? 0.04 : -0.04, 0),
                  end: Offset.zero,
                ).animate(animation);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: offset, child: child),
                );
              },
              child: _showHistory
                  ? KeyedSubtree(
                      key: const ValueKey('history'),
                      child: _buildHistoryPanel(
                        isDark: isDark,
                        surface: surface,
                        border: border,
                        ink: ink,
                        muted: muted,
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('chat'),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_messages.isEmpty)
                            Center(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  18,
                                  18,
                                  22,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 240),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: SlideTransition(
                                            position: Tween<Offset>(
                                              begin: const Offset(0, 0.04),
                                              end: Offset.zero,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        ),
                                    child: Column(
                                      key: ValueKey('empty_${_assistant.id}'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFF7B57DF),
                                                Color(0xFF5333B6),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: kTurtleBridgePurple
                                                    .withValues(
                                                      alpha: isDark
                                                          ? 0.40
                                                          : 0.28,
                                                    ),
                                                blurRadius: 16,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                          ),
                                          alignment: Alignment.center,
                                          child: Icon(
                                            _assistant.icon,
                                            size: 24,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        if (_attachedContextPrompt
                                            .isNotEmpty) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 3.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: kTurtleBridgePurple
                                                  .withValues(
                                                    alpha: isDark ? 0.22 : 0.08,
                                                  ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.link_rounded,
                                                  size: 13,
                                                  color: kTurtleBridgePurple,
                                                ),
                                                const SizedBox(width: 4),
                                                Flexible(
                                                  child: Text(
                                                    widget.initialDisplayTitle !=
                                                                null &&
                                                            widget
                                                                .initialDisplayTitle!
                                                                .trim()
                                                                .isNotEmpty
                                                        ? '已挂载 · ${widget.initialDisplayTitle!.trim()}'
                                                        : '已挂载当前业务上下文',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          kTurtleBridgePurple,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                        ],
                                        Text(
                                          '今天想让 ${_assistant.name} 帮你做什么？',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                            color: ink,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _assistant.usesTools
                                              ? '点选下方推荐指令，或在底部直接提问'
                                              : '极速模式 · 点选指令秒出结果，也可直接提问',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: muted,
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        Column(
                                          children: [
                                            for (final q in _quickPromptsFor(
                                              _assistant,
                                            ))
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 8,
                                                ),
                                                child: _QuickPromptCard(
                                                  icon: q.icon,
                                                  label: q.label,
                                                  isDark: isDark,
                                                  surface: surface,
                                                  border: border,
                                                  ink: ink,
                                                  muted: muted,
                                                  onTap: () => unawaited(
                                                    sendPrompt(
                                                      q.prompt,
                                                      displayUserText: q.label,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (n.depth == 0 &&
                                    (n is UserScrollNotification ||
                                        n is ScrollUpdateNotification &&
                                            n.dragDetails != null)) {
                                  _follow = n.metrics.extentAfter < 36;
                                }
                                return false;
                              },
                              child: ListView.separated(
                                controller: _scrollCtrl,
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  14,
                                  14,
                                  24,
                                ),
                                itemCount: _messages.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  final original = _messages[index];
                                  final msg = original.role == 'assistant'
                                      ? original.copyWith(content: turtleReplyText(original.content))
                                      : original;
                                  if (msg.role == 'user') {
                                    return Align(
                                      alignment: Alignment.centerRight,
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 420,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 9,
                                        ),
                                        decoration: const BoxDecoration(
                                          color: kTurtleBridgePurple,
                                          borderRadius: BorderRadius.only(
                                            topLeft: Radius.circular(14),
                                            topRight: Radius.circular(14),
                                            bottomLeft: Radius.circular(14),
                                            bottomRight: Radius.circular(4),
                                          ),
                                        ),
                                        child: Text(
                                          msg.content,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            height: 1.45,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    );
                                  }

                                  final metric = _metricsById[msg.id];
                                  final reply = widget.source == 'im'
                                      ? TurtleContextSanitizer.replyOnly(
                                          msg.content,
                                        )
                                      : msg.content.trim();
                                  final hasRiskHint =
                                      !msg.isStreaming &&
                                      !msg.isError &&
                                      (msg.content.contains('明文') ||
                                          msg.content.contains('密码') ||
                                          msg.content.contains('需协调') ||
                                          msg.content.contains('逾期'));

                                  return Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        maxWidth: 680,
                                      ),
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        12,
                                        14,
                                        13,
                                      ),
                                      decoration: BoxDecoration(
                                        color: surface,
                                        borderRadius: const BorderRadius.only(
                                          topLeft: Radius.circular(6),
                                          topRight: Radius.circular(16),
                                          bottomLeft: Radius.circular(16),
                                          bottomRight: Radius.circular(16),
                                        ),
                                        border: Border.all(
                                          color: msg.isError
                                              ? const Color(0xFFDC2626)
                                                    .withValues(alpha: 0.4)
                                              : msg.isStreaming
                                              ? kTurtleBridgePurple.withValues(
                                                  alpha: isDark ? 0.42 : 0.28,
                                                )
                                              : (isDark
                                                    ? border
                                                    : const Color(0xFFE8E2F6)),
                                          width: 0.9,
                                        ),
                                        boxShadow: isDark
                                            ? null
                                            : <BoxShadow>[
                                                BoxShadow(
                                                  color: const Color(0xFF2B1B5E)
                                                      .withValues(alpha: 0.04),
                                                  blurRadius: 12,
                                                  offset: const Offset(0, 3),
                                                ),
                                              ],
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 8,
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 20,
                                                  height: 20,
                                                  decoration: BoxDecoration(
                                                    color: kTurtleBridgePurple
                                                        .withValues(
                                                          alpha: isDark
                                                              ? 0.24
                                                              : 0.10,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Icon(
                                                    _assistant.icon,
                                                    size: 12,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFC4B5FD,
                                                          )
                                                        : kTurtleBridgePurple,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  _assistant.name,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: muted,
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (msg.isStreaming)
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const _TurtleBreathingDot(
                                                        color:
                                                            kTurtleBridgePurple,
                                                        size: 6,
                                                      ),
                                                      const SizedBox(width: 5),
                                                      Text(
                                                        '思考输出中',
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFC4B5FD,
                                                                )
                                                              : kTurtleBridgePurple,
                                                        ),
                                                      ),
                                                    ],
                                                  )
                                                else if (metric != null)
                                                  Text(
                                                    metric.ttftMs != null
                                                        ? '首字 ${(metric.ttftMs! / 1000).toStringAsFixed(1)}s · 共 ${(metric.totalMs / 1000).toStringAsFixed(1)}s'
                                                        : '${(metric.totalMs / 1000).toStringAsFixed(1)}s',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: muted.withValues(
                                                        alpha: 0.8,
                                                      ),
                                                      fontFeatures: const <FontFeature>[
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          if (msg.isStreaming &&
                                                  msg.statusText.isNotEmpty ||
                                              (!msg.isStreaming &&
                                                  (_stepsByMsgId[msg.id]
                                                          ?.isNotEmpty ??
                                                      false)))
                                            _buildThinkingTimeline(
                                              msg: msg,
                                              metric: metric,
                                              isDark: isDark,
                                              muted: muted,
                                              border: border,
                                            ),
                                          if (index == _messages.length - 1 &&
                                              msg.isStreaming &&
                                              _interruptedWaiting &&
                                              !_checkingResume) ...[
                                            const SizedBox(height: 8),
                                            Builder(
                                              builder: (_) {
                                                final resumePrompt =
                                                    _lastUserPrompt.isNotEmpty
                                                    ? _lastUserPrompt
                                                    : (index > 0 &&
                                                              _messages[index -
                                                                          1]
                                                                      .role ==
                                                                  'user'
                                                          ? _messages[index - 1]
                                                                .content
                                                          : '');
                                                if (resumePrompt.isEmpty) {
                                                  return const SizedBox.shrink();
                                                }
                                                return _InlineActionPill(
                                                  icon: Icons.play_arrow_rounded,
                                                  label: '继续',
                                                  primary: true,
                                                  onTap: () => unawaited(
                                                    _resumeOrRetryTurn(
                                                      resumePrompt,
                                                      initial: _lastWasInitial,
                                                      displayUserText:
                                                          _lastDisplayUserText ??
                                                          resumePrompt,
                                                      isInterrupted: true,
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ],
                                          if (msg.content.isNotEmpty)
                                            msg.isError
                                                ? Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      SelectableText(
                                                        msg.content,
                                                        style: const TextStyle(
                                                          fontSize: 13.5,
                                                          height: 1.55,
                                                          color: Color(
                                                            0xFFDC2626,
                                                          ),
                                                        ),
                                                      ),
                                                      if (index ==
                                                              _messages.length -
                                                                  1 &&
                                                          !_sending)
                                                        Builder(
                                                          builder: (_) {
                                                            final retryPrompt =
                                                                _lastUserPrompt
                                                                    .isNotEmpty
                                                                ? _lastUserPrompt
                                                                : (index > 0 &&
                                                                          _messages[index -
                                                                                      1]
                                                                                  .role ==
                                                                              'user'
                                                                      ? _messages[index -
                                                                                1]
                                                                            .content
                                                                      : '');
                                                            if (retryPrompt
                                                                .isEmpty) {
                                                              return const SizedBox.shrink();
                                                            }
                                                            final isInterrupted =
                                                                _isInterruptedErrorText(
                                                                  msg.content,
                                                                );
                                                            return Padding(
                                                              padding:
                                                                  const EdgeInsets.only(
                                                                    top: 8,
                                                                  ),
                                                              child: _InlineActionPill(
                                                                icon: isInterrupted
                                                                    ? Icons
                                                                          .play_arrow_rounded
                                                                    : Icons
                                                                          .refresh_rounded,
                                                                label:
                                                                    isInterrupted
                                                                    ? '继续'
                                                                    : '重试',
                                                                primary:
                                                                    isInterrupted,
                                                                onTap: () => unawaited(
                                                                  _resumeOrRetryTurn(
                                                                    retryPrompt,
                                                                    initial:
                                                                        _lastWasInitial,
                                                                    displayUserText:
                                                                        _lastDisplayUserText ??
                                                                        retryPrompt,
                                                                    isInterrupted:
                                                                        isInterrupted,
                                                                  ),
                                                                ),
                                                              ),
                                                            );
                                                          },
                                                        ),
                                                    ],
                                                  )
                                                : _TurtleInlineMarkdownBody(
                                                    data: msg.content,
                                                    isStreaming:
                                                        msg.isStreaming,
                                                    isDark: isDark,
                                                    ink: ink,
                                                    muted: muted,
                                                    border: border,
                                                  ),
                                          if (!msg.isStreaming &&
                                              original.content.contains('dunes://bp-file/') &&
                                              widget.session.effectiveBpStudioMcpAccess)
                                            TurtleGeneratedFilesCard.maybeBuild(
                                              context,
                                              session: widget.session,
                                              rawMessageContent: original.content,
                                            ) ?? const SizedBox.shrink(),
                                          if (hasRiskHint) ...[
                                            const SizedBox(height: 8),
                                            Container(
                                              width: double.infinity,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 6,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? const Color(0xFF3B2C16)
                                                    : const Color(0xFFFFF6E5),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: const Row(
                                                children: [
                                                  Icon(
                                                    Icons.priority_high_rounded,
                                                    size: 14,
                                                    color: Color(0xFFB96B00),
                                                  ),
                                                  SizedBox(width: 5),
                                                  Expanded(
                                                    child: Text(
                                                      '检测到风险或待协调要点，建议核实后处理。',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Color(
                                                          0xFFB96B00,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                          if (!msg.isStreaming &&
                                              !msg.isError &&
                                              msg.content
                                                  .trim()
                                                  .isNotEmpty) ...[
                                            const SizedBox(height: 10),
                                            TweenAnimationBuilder<double>(
                                              tween: Tween<double>(
                                                begin: 0,
                                                end: 1,
                                              ),
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              curve: Curves.easeOutCubic,
                                              builder: (context, t, child) =>
                                                  Opacity(
                                                    opacity: t,
                                                    child: Transform.translate(
                                                      offset: Offset(
                                                        0,
                                                        (1 - t) * 4,
                                                      ),
                                                      child: child,
                                                    ),
                                                  ),
                                              child: Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                if (widget.onFillBack != null &&
                                                    reply.isNotEmpty)
                                                  _InlineActionPill(
                                                    icon: Icons.reply_rounded,
                                                    label: widget.source == 'im'
                                                        ? '回填回复'
                                                        : '回填沙丘',
                                                    primary: true,
                                                    onTap: () {
                                                      widget.onFillBack!(reply);
                                                      showDunesToast(
                                                        context,
                                                        '已回填到沙丘输入框',
                                                      );
                                                      widget.onAfterFillBack
                                                          ?.call();
                                                    },
                                                  ),
                                                _InlineActionPill(
                                                  icon: _copiedMsgId == msg.id
                                                      ? Icons.check_rounded
                                                      : Icons.copy_rounded,
                                                  label: _copiedMsgId == msg.id
                                                      ? '已复制'
                                                      : '复制',
                                                  onTap: () {
                                                    Clipboard.setData(
                                                      ClipboardData(
                                                        text: msg.content
                                                            .trim(),
                                                      ),
                                                    );
                                                    _copiedResetTimer?.cancel();
                                                    setState(
                                                      () =>
                                                          _copiedMsgId = msg.id,
                                                    );
                                                    _copiedResetTimer = Timer(
                                                      const Duration(
                                                        milliseconds: 1500,
                                                      ),
                                                      () {
                                                        if (mounted &&
                                                            _copiedMsgId ==
                                                                msg.id) {
                                                          setState(
                                                            () => _copiedMsgId =
                                                                null,
                                                          );
                                                        }
                                                      },
                                                    );
                                                    showDunesToast(
                                                      context,
                                                      '已复制回答',
                                                    );
                                                  },
                                                ),
                                                _InlineActionPill(
                                                  icon: Icons
                                                      .forward_to_inbox_rounded,
                                                  label: '转发 IM',
                                                  onTap: () => unawaited(
                                                    forwardTurtleReplyToIm(
                                                      context,
                                                      session: widget.session,
                                                      content: msg.content,
                                                      assistantName:
                                                          _assistant.name,
                                                      sourceTag:
                                                          _assistant.sourceTag,
                                                    ),
                                                  ),
                                                ),
                                                if (widget.onOpenWorkspace !=
                                                    null)
                                                  _InlineActionPill(
                                                    icon: Icons
                                                        .open_in_new_rounded,
                                                    label: '转工作台深聊',
                                                    onTap: () =>
                                                        widget.onOpenWorkspace!(
                                                          buildCurrentPersistedSession(),
                                                        ),
                                                  ),
                                                _InlineActionPill(
                                                  icon:
                                                      Icons.menu_book_outlined,
                                                  label: '存知识库',
                                                  onTap: () => TurtleBridge
                                                      .instance
                                                      .queueSaveReplyToKb(
                                                        msg.content,
                                                      ),
                                                ),
                                                _InlineActionPill(
                                                  icon: Icons
                                                      .cloud_upload_outlined,
                                                  label: '存微盘',
                                                  onTap: () => TurtleBridge
                                                      .instance
                                                      .queueSaveReplyToDrive(
                                                        msg.content,
                                                      ),
                                                ),
                                                if (index ==
                                                        _messages.length - 1 &&
                                                    _coverage.isNotEmpty)
                                                  Text(
                                                    _coverage,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: muted,
                                                    ),
                                                  ),
                                                if (index ==
                                                        _messages.length - 1 &&
                                                    _lastWasInitial &&
                                                    !_sending &&
                                                    widget
                                                            .request
                                                            ?.batchTasks !=
                                                        true)
                                                  _InlineActionPill(
                                                    icon: Icons.refresh_rounded,
                                                    label: '重新分析',
                                                    onTap: () {
                                                      final title =
                                                          _lastDisplayUserText;
                                                      clearConversation();
                                                      unawaited(
                                                        sendPrompt(
                                                          widget.initialPrompt!,
                                                          displayUserText:
                                                              title,
                                                          initial: true,
                                                          refresh: true,
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                if (kDebugMode &&
                                                    metric != null)
                                                  Text(
                                                    metric.ttftMs != null
                                                        ? '首字 ${(metric.ttftMs! / 1000).toStringAsFixed(1)}s · 共 ${(metric.totalMs / 1000).toStringAsFixed(1)}s'
                                                        : '共 ${(metric.totalMs / 1000).toStringAsFixed(1)}s',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: muted,
                                                      fontFeatures:
                                                          const <FontFeature>[
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            ),
                                            if (index == _messages.length - 1 &&
                                                !_sending) ...[
                                              const SizedBox(height: 8),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 6,
                                                children: [
                                                  _InlineActionPill(
                                                    icon: Icons
                                                        .short_text_rounded,
                                                    label: '精简为 3 条要点',
                                                    onTap: () => unawaited(
                                                      sendPrompt(
                                                        '请把上面的结论精简为 3 条最核心、可直接行动的要点。',
                                                        displayUserText:
                                                            '精简为 3 条要点',
                                                      ),
                                                    ),
                                                  ),
                                                  if (_assistant.usesTools)
                                                    _InlineActionPill(
                                                      icon:
                                                          Icons.groups_outlined,
                                                      label: '扩大到团队范围',
                                                      onTap: () => unawaited(
                                                        sendPrompt(
                                                          '请将刚才的分析范围扩大到团队视角（如有权限），补充团队整体的关键待办与风险。',
                                                          displayUserText:
                                                              '扩大到团队范围',
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          const TurtlePendingActionDock(),
                        ],
                      ),
                    ),
            ),
          ),
          // 底部多轮追问输入框（有消息时上方提供支持鼠标拖拽+滚轮横滑的快捷问条）
          if (!_showHistory && _messages.isNotEmpty && !_sending)
            Container(
              width: double.infinity,
              color: surface,
              child: _HorizontalScrollBox(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                child: Row(
                  children: [
                    for (final q in _quickPromptsFor(_assistant))
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => unawaited(
                            sendPrompt(q.prompt, displayUserText: q.label),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: kTurtleBridgePurple.withValues(
                                alpha: isDark ? 0.18 : 0.06,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: kTurtleBridgePurple.withValues(
                                  alpha: isDark ? 0.30 : 0.16,
                                ),
                                width: 0.7,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  q.icon,
                                  size: 12.5,
                                  color: kTurtleBridgePurple,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  q.label,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: kTurtleBridgePurple,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Container(
            padding: EdgeInsets.fromLTRB(
              12,
              8,
              12,
              MediaQuery.viewInsetsOf(context).bottom > 0
                  ? 10
                  : 10 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: border, width: 0.7)),
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF171422)
                    : const Color(0xFFFAF9FD),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: 0.9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      enabled: !_sending,
                      textAlignVertical: TextAlignVertical.center,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _handleInputSubmit(),
                      strutStyle: const StrutStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        forceStrutHeight: true,
                      ),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: ink,
                        height: 1.35,
                      ),
                      decoration: InputDecoration(
                        hintText: _sending
                            ? '分析中，可关闭窗口，点右侧停止'
                            : '输入你想问 Turtle 的内容…',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: muted,
                          height: 1.35,
                        ),
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: _sending
                          ? const Color(0xFFDC2626)
                          : kTurtleBridgePurple,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _sending
                            ? () {
                                unawaited(_stopJob());
                              }
                            : _handleInputSubmit,
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            transitionBuilder: (child, anim) =>
                                ScaleTransition(scale: anim, child: child),
                            child: Icon(
                              _sending
                                  ? Icons.stop_rounded
                                  : Icons.arrow_upward_rounded,
                              key: ValueKey(_sending ? 'stop' : 'send'),
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 通用横向滚动容器：同时兼容 App 触控、PC 鼠标拖拽与鼠标滚轮横向滑动。
class _HorizontalScrollBox extends StatefulWidget {
  const _HorizontalScrollBox({
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  State<_HorizontalScrollBox> createState() => _HorizontalScrollBoxState();
}

class _HorizontalScrollBoxState extends State<_HorizontalScrollBox> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent && _controller.hasClients) {
          final delta = event.scrollDelta.dy != 0
              ? event.scrollDelta.dy
              : event.scrollDelta.dx;
          final target = (_controller.offset + delta).clamp(
            0.0,
            _controller.position.maxScrollExtent,
          );
          _controller.jumpTo(target);
        }
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: const <PointerDeviceKind>{
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: widget.padding,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 精致的推荐提问卡片（带悬停紫韵高亮、图标圆角块与右上微箭头）。
class _QuickPromptCard extends StatefulWidget {
  const _QuickPromptCard({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.surface,
    required this.border,
    required this.ink,
    required this.muted,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isDark;
  final Color surface;
  final Color border;
  final Color ink;
  final Color muted;
  final VoidCallback onTap;

  @override
  State<_QuickPromptCard> createState() => _QuickPromptCardState();
}

class _QuickPromptCardState extends State<_QuickPromptCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final activeBorder = kTurtleBridgePurple.withValues(
      alpha: widget.isDark ? 0.55 : 0.42,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: _hovered
              ? (widget.isDark
                    ? const Color(0xFF252036)
                    : const Color(0xFFFBF9FF))
              : widget.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: _hovered ? activeBorder : widget.border,
            width: _hovered ? 1.0 : 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: widget.isDark ? 0.16 : (_hovered ? 0.06 : 0.025),
              ),
              blurRadius: _hovered ? 10 : 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: kTurtleBridgePurple.withValues(
                        alpha: widget.isDark ? 0.24 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.icon,
                      size: 16,
                      color: kTurtleBridgePurple,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: widget.ink,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.north_east_rounded,
                    size: 15,
                    color: _hovered ? kTurtleBridgePurple : widget.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TurtleBreathingDot extends StatefulWidget {
  const _TurtleBreathingDot({required this.color, this.size = 7});

  final Color color;
  final double size;

  @override
  State<_TurtleBreathingDot> createState() => _TurtleBreathingDotState();
}

class _TurtleBreathingDotState extends State<_TurtleBreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final t = Curves.easeInOut.transform(_ctrl.value);
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: 0.65 + 0.35 * t),
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: widget.color.withValues(alpha: 0.22 + 0.28 * t),
                blurRadius: 4 + 4 * t,
                spreadRadius: 0.8 * t,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TurtleInlineMarkdownBody extends StatelessWidget {
  const _TurtleInlineMarkdownBody({
    required this.data,
    required this.isStreaming,
    required this.isDark,
    required this.ink,
    required this.muted,
    required this.border,
  });

  final String data;
  final bool isStreaming;
  final bool isDark;
  final Color ink;
  final Color muted;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final codeBg = isDark ? const Color(0xFF282436) : const Color(0xFFF3F0FA);
    final quoteBg = isDark ? const Color(0xFF231F30) : const Color(0xFFF8F6FC);
    final headBg = isDark ? const Color(0xFF2A2538) : const Color(0xFFF5F2FB);

    final styleSheet = MarkdownStyleSheet(
      p: TextStyle(fontSize: 13.5, height: 1.58, color: ink),
      pPadding: const EdgeInsets.only(bottom: 7),
      h1: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        height: 1.38,
        letterSpacing: -0.2,
        color: ink,
      ),
      h1Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h2: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.38,
        letterSpacing: -0.1,
        color: isDark ? const Color(0xFFC4B5FD) : kTurtleBridgePurple,
      ),
      h2Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h3: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.38,
        color: ink,
      ),
      h3Padding: const EdgeInsets.only(top: 8, bottom: 4),
      strong: TextStyle(fontWeight: FontWeight.w700, color: ink),
      em: TextStyle(fontStyle: FontStyle.italic, color: ink),
      listBullet: TextStyle(fontSize: 13.5, height: 1.58, color: muted),
      listIndent: 18,
      blockSpacing: 8,
      code: TextStyle(
        fontSize: 12.2,
        color: isDark ? const Color(0xFFD9C9FF) : const Color(0xFF5B3FA8),
        backgroundColor: codeBg,
      ),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border, width: 0.7),
      ),
      blockquote: TextStyle(fontSize: 13, height: 1.52, color: muted),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 7,
      ),
      blockquoteDecoration: BoxDecoration(
        color: quoteBg,
        border: Border(
          left: BorderSide(
            color: kTurtleBridgePurple.withValues(alpha: 0.8),
            width: 3,
          ),
        ),
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: border, width: 0.8)),
      ),
      a: TextStyle(
        color: isDark ? const Color(0xFFB9A1FF) : kTurtleBridgePurple,
        decoration: TextDecoration.underline,
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableHead: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        height: 1.4,
        color: ink,
      ),
      tableBody: TextStyle(
        fontSize: 12.5,
        height: 1.48,
        color: ink,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
      tableHeadAlign: TextAlign.left,
      tableBorder: TableBorder.all(
        color: border.withValues(alpha: isDark ? 0.9 : 0.85),
        width: 0.7,
        borderRadius: BorderRadius.circular(8),
      ),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 8,
      ),
      tableCellsDecoration: BoxDecoration(
        color: headBg.withValues(alpha: 0.42),
      ),
    );

    final body = MarkdownBody(
      data: data,
      selectable: false,
      softLineBreak: true,
      styleSheet: styleSheet,
      onTapLink: (_, href, _) {
        final raw = (href ?? '').trim();
        if (raw.isEmpty) return;
        final uri = Uri.tryParse(raw);
        if (uri == null) return;
        if (uri.isScheme('dunes')) return;
        unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
      },
    );

    if (isStreaming) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          body,
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: kTurtleBridgePurple.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text('正在生成…', style: TextStyle(fontSize: 11, color: muted)),
            ],
          ),
        ],
      );
    }

    return SelectionArea(child: body);
  }
}

class _InlineActionPill extends StatelessWidget {
  const _InlineActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: primary
              ? kTurtleBridgePurple
              : kTurtleBridgePurple.withValues(alpha: isDark ? 0.2 : 0.09),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: primary ? Colors.white : kTurtleBridgePurple,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: primary ? Colors.white : kTurtleBridgePurple,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _kSavedTurtleDrawerWidth = 420;

/// PC 端右侧可拖拽调宽抽屉（360px ~ 640px，记忆上次拖拽宽度）。
class _ResizableTurtleRightDrawer extends StatefulWidget {
  const _ResizableTurtleRightDrawer({required this.child});

  final Widget child;

  @override
  State<_ResizableTurtleRightDrawer> createState() =>
      _ResizableTurtleRightDrawerState();
}

class _ResizableTurtleRightDrawerState
    extends State<_ResizableTurtleRightDrawer> {
  late double _width = _kSavedTurtleDrawerWidth;

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final maxW = (screenW * 0.65).clamp(380.0, 640.0);
    final clampedW = _width.clamp(360.0, maxW);
    return SizedBox(
      width: clampedW,
      height: MediaQuery.sizeOf(context).height,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 7,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) {
                  setState(() {
                    _width = (_width - d.delta.dx).clamp(360.0, maxW);
                    _kSavedTurtleDrawerWidth = _width;
                  });
                },
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 在沙丘当前页面原地弹出 Turtle 轻副驾驶：
/// - PC 端（>= 900px）：右侧可拖拽调宽分栏抽屉（360~640px）；
/// - App 端（< 900px）：三档可拖拽 BottomSheet（52% / 88% / 下滑收起）。
Future<void> showTurtleInlineSheet({
  required BuildContext context,
  required AuthSession session,
  required TurtleContextRequest request,
  TurtlePersistedSession? resumeSession,
}) async {
  final wide = MediaQuery.sizeOf(context).width >= 900;
  final chatKey = GlobalKey<TurtleInlineChatViewState>();

  Widget buildSheetBody(
    BuildContext sheetCtx, {
    ScrollController? sheetScrollController,
  }) {
    final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
    final headerBg = isDark ? const Color(0xFF1C1926) : Colors.white;
    final border = isDark ? const Color(0xFF2E293D) : const Color(0xFFE9E3F4);
    final ink = isDark ? const Color(0xFFF2EFFA) : const Color(0xFF1E192B);

    return Material(
      color: headerBg,
      borderRadius: wide
          ? const BorderRadius.horizontal(left: Radius.circular(16))
          : const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (!wide)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: border, width: 0.8)),
            ),
            child: Row(
              children: [
                TurtleLogoMark(
                  width: 22,
                  height: 22,
                  variant: TurtleLogoVariant.inner,
                  rawOriginal: !isDark,
                  color: isDark ? Colors.white : const Color(0xFF111113),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    request.title.isNotEmpty ? request.title : 'Turtle 轻副驾驶',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: kTurtleBridgePurple,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    final persisted = chatKey.currentState
                        ?.buildCurrentPersistedSession();
                    Navigator.of(sheetCtx).pop();
                    final bridgeRequest =
                        persisted != null && persisted.messages.isNotEmpty
                        ? TurtleContextRequest(
                            source: request.source,
                            title:
                                '[${persisted.sourceTag}] ${persisted.title}',
                            prompt: persisted.messages
                                .where((m) => !m.isError)
                                .map((m) => '${m.role}: ${m.content}')
                                .join('\n\n'),
                            autoSend: false,
                          )
                        : request;
                    TurtleBridge.instance.openFullWorkspace(
                      context,
                      request: bridgeRequest,
                    );
                  },
                  child: const Text(
                    '完整工作区',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  icon: const Icon(Icons.close_rounded, size: 19),
                  tooltip: '关闭',
                ),
              ],
            ),
          ),
          Expanded(
            child: TurtleInlineChatView(
              key: chatKey,
              session: session,
              source: request.source,
              contextKey:
                  resumeSession?.contextKey ??
                  '${request.source}:${request.objectKey.isEmpty ? request.id : request.objectKey}',
              resumeSession: resumeSession,
              autoSendInitialPrompt: request.autoSend,
              request: request,
              sheetScrollController: sheetScrollController,
              initialPrompt: request.prompt,
              initialDisplayTitle: request.title,
              onFillBack: request.onFillBack,
              onOpenWorkspace: (persisted) {
                Navigator.of(sheetCtx).pop();
                final bridge = persisted.toWorkspaceBridgePayload();
                final summary = (bridge['messages'] as List)
                    .map((m) => '${m['role']}: ${m['content']}')
                    .join('\n\n');
                TurtleBridge.instance.openFullWorkspace(
                  context,
                  request: TurtleContextRequest(
                    source: persisted.source,
                    title: '${bridge['title']}',
                    prompt: summary,
                    autoSend: false,
                  ),
                );
              },
              onAfterFillBack: () {
                if (Navigator.of(sheetCtx).canPop()) {
                  Navigator.of(sheetCtx).pop();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  if (wide) {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭 Turtle 轻副驾驶',
      barrierColor: Colors.black.withValues(alpha: 0.22),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => Align(
        alignment: Alignment.centerRight,
        child: _ResizableTurtleRightDrawer(child: buildSheetBody(ctx)),
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic));
        return SlideTransition(position: offset, child: child);
      },
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.42,
        maxChildSize: 0.92,
        snap: true,
        snapSizes: const <double>[0.52, 0.72, 0.88],
        expand: false,
        builder: (sheetCtx, scrollController) =>
            buildSheetBody(sheetCtx, sheetScrollController: scrollController),
      ),
    ),
  );
}

class _TurtleElapsedText extends StatefulWidget {
  const _TurtleElapsedText({super.key, required this.color});
  final Color color;

  @override
  State<_TurtleElapsedText> createState() => _TurtleElapsedTextState();
}

class _TurtleElapsedTextState extends State<_TurtleElapsedText> {
  final Stopwatch _stopwatch = Stopwatch()..start();
  Timer? _timer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = _stopwatch.elapsed.inSeconds;
      if (next != _seconds) setState(() => _seconds = next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stopwatch.stop();
    super.dispose();
  }

  String _format(int s) {
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m分$rem秒';
  }

  @override
  Widget build(BuildContext context) {
    if (_seconds < 3) return const SizedBox.shrink();
    return Text(
      _format(_seconds),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: widget.color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

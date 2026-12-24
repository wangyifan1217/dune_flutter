import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:Kelivo/embedded/host_bridge.dart'
    show HostSyncedSession, HostWorkspaceAssistant;

import '../auth/auth_session_coordinator.dart';
import '../drive/native_drive_service.dart';
import '../kb/native_kb_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_inline_chat_sheet.dart';
import 'turtle_session_store.dart';
import 'turtle_context_sanitizer.dart';

const Color kTurtleBridgePurple = Color(0xFF7045B2);

/// 沙丘业务页「快捷询问 Turtle」总开关。
/// 已完成底座重构（助手切换、0 工具极速路径、自动脱敏、持久化历史、PC可拖拽抽屉 / App三档Sheet），开启灰度可用。
const bool kEnableTurtleQuickAsk = true;

/// 「饕」板块内嵌 Turtle 快捷面板开关（按当前决策保持关闭，保留 QianjiChatPanel）。
const bool kEnableTurtleInQianjiHub = true;

/// 工作台顶部「Turtle 帮我」横向快捷指令条开关（默认保持屏蔽，按需开启）。
const bool kEnableTurtlePromptStrip = false;

/// 从沙丘任意业务页面发往 Turtle 的结构化上下文请求。
class TurtleContextRequest {
  TurtleContextRequest({
    required this.source,
    required String title,
    required String prompt,
    this.autoSend = false,
    this.objectKey = '',
    this.batchTasks = false,
    this.backgroundBP,
    this.periodStart,
    this.periodEnd,
    this.unreadContext,
    this.startNewChat = true,
    this.preferDrawerOnDesktop = true,
    this.onFillBack,
  }) : title = TurtleContextSanitizer.sanitize(title, maxChars: 200).text,
       sanitized = TurtleContextSanitizer.sanitize(prompt, maxChars: 32000),
       id = '${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  final String source;
  final String title;
  final TurtleSanitizedContext sanitized;
  String get prompt => sanitized.text;
  final bool autoSend;
  final String objectKey;
  final bool batchTasks;
  final Map<String,String>? backgroundBP;
  final String? periodStart, periodEnd;
  final ({int conversationId, int unread, int? until})? unreadContext;
  final bool startNewChat;
  final bool preferDrawerOnDesktop;
  final ValueChanged<String>? onFillBack;
}

/// 挂在 Turtle 顶部的多上下文引用胶囊（支持叠加引用多个沙丘对象交叉对比）。
class TurtleContextChip {
  const TurtleContextChip({
    required this.id,
    required this.source,
    required this.label,
    required this.contextText,
  });

  final String id;
  final String source;
  final String label;
  final String contextText;
}

/// 批量操作中的单条可勾选项（如会议纪要一次拆出的多条千机任务）。
class TurtleBatchActionItem {
  const TurtleBatchActionItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.defaultSelected = true,
  });

  final String id;
  final String title;
  final String subtitle;
  final bool defaultSelected;
}

/// Turtle MCP 工具发起的写操作待确认卡片（安全护栏：AI 提议，用户点确认才真正落库）。
class TurtlePendingAction {
  TurtlePendingAction({
    required this.id,
    required this.kind,
    required this.title,
    required this.summary,
    required this.details,
    this.executor,
    this.batchItems = const [],
    this.batchExecutor,
    this.supportsImageUpload = false,
    this.imageExecutor,
    this.downloadFileName,
    this.downloadBytes,
  });

  final String id;
  final String kind; // 'create_task' | 'batch_create_task' | 'update_task' | 'create_subtask' | 'send_im' | 'save_drive' | 'save_kb' | 'submit_dunes_requirement'
  final String title;
  final String summary;
  final Map<String, String> details;
  final Future<String> Function()? executor;
  final List<TurtleBatchActionItem> batchItems;
  final Future<String> Function(List<String> selectedIds)? batchExecutor;
  final bool supportsImageUpload;
  final Future<String> Function(List<Map<String, String>> uploadedImages)?
  imageExecutor;
  final String? downloadFileName;
  final Uint8List? downloadBytes;

  bool get isBatch => batchItems.isNotEmpty && batchExecutor != null;
  bool get canDownloadLocally =>
      (downloadFileName ?? '').trim().isNotEmpty &&
      (downloadBytes?.isNotEmpty ?? false);
}

/// 沙丘 ⇄ Turtle 双向互通核心总线（单进程零延迟）。
class TurtleBridge extends ChangeNotifier {
  TurtleBridge._() {
    AuthSessionCoordinator.instance.addListener(_sessionChanged);
    _account = _activeAccount;
  }
  String? _account;
  String? get _activeAccount {
    final current = AuthSessionCoordinator.instance.session;
    if (current == null ||
        current.isExternalUser ||
        !current.effectiveTurtleAccess)
      return null;
    return TurtleSessionStore.accountKey(current.apiBase, current.userId);
  }

  void _sessionChanged() {
    if (_activeAccount == _account) return;
    _account = _activeAccount;
    pendingActions.value = const [];
    attachedContexts.value = const [];
    syncedInlineSessions.value = const [];
    workspaceAssistants.value = const [];
    promptRequest.value = null;
    _activeContext = null;
    notifyListeners();
  }

  final _runningActions = <String>{};

  static final TurtleBridge instance = TurtleBridge._();

  /// 发往 KelivoEmbeddedView 的最新上下文提问请求。
  final ValueNotifier<TurtleContextRequest?> promptRequest =
      ValueNotifier<TurtleContextRequest?>(null);

  /// 当前待用户确认执行的写操作卡片队列。
  final ValueNotifier<List<TurtlePendingAction>> pendingActions =
      ValueNotifier<List<TurtlePendingAction>>(const []);

  /// 已引用的沙丘多上下文胶囊列表（最多保留 5 个，支持叠加交叉对比）。
  final ValueNotifier<List<TurtleContextChip>> attachedContexts =
      ValueNotifier<List<TurtleContextChip>>(const []);

  /// 来自 Turtle 工作台的助手列表（供轻副驾驶直接选用并复用其人设 Prompt）。
  final ValueNotifier<List<HostWorkspaceAssistant>> workspaceAssistants =
      ValueNotifier<List<HostWorkspaceAssistant>>(const []);

  /// 自动同步至 Turtle 工作台左侧「话题」明细的轻副驾驶会话列表。
  final ValueNotifier<List<HostSyncedSession>> syncedInlineSessions =
      ValueNotifier<List<HostSyncedSession>>(const []);

  /// 最近关闭的轻副驾驶会话（用于在全站悬浮胶囊提供一键“回到刚才的对话”入口）。
  final ValueNotifier<({String sessionId, String title, int closedAtMs})?>
  lastClosedInlineSession =
      ValueNotifier<({String sessionId, String title, int closedAtMs})?>(null);

  void recordClosedInlineSession({
    required String sessionId,
    required String title,
  }) {
    final id = sessionId.trim();
    if (id.isEmpty) return;
    lastClosedInlineSession.value = (
      sessionId: id,
      title: title.trim(),
      closedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void clearClosedInlineSession() {
    if (lastClosedInlineSession.value != null) {
      lastClosedInlineSession.value = null;
    }
  }

  /// 批量推送轻副驾驶历史会话（冷启动补同步时仅触发 1 次通知，避免重复重建同步）。
  void publishSyncedInlineSessionsBatch(
    Iterable<TurtlePersistedSession> sessions,
  ) {
    final map = <String, HostSyncedSession>{
      for (final item in syncedInlineSessions.value) item.sessionId: item,
    };
    var changed = false;
    for (final session in sessions) {
      final item = _toHostSyncedSession(session);
      if (item == null) continue;
      map[item.sessionId] = item;
      changed = true;
    }
    if (!changed) return;
    syncedInlineSessions.value = map.values.toList(growable: false);
  }

  /// 将轻副驾驶已保存的会话自动推送至工作台桥接队列（按 sessionId 去重更新）。
  void publishSyncedInlineSession(TurtlePersistedSession session) {
    final nextItem = _toHostSyncedSession(session);
    if (nextItem == null) return;
    final list = List<HostSyncedSession>.from(syncedInlineSessions.value);
    list.removeWhere((e) => e.sessionId == nextItem.sessionId);
    list.insert(0, nextItem);
    syncedInlineSessions.value = list;
  }

  HostSyncedSession? _toHostSyncedSession(TurtlePersistedSession session) {
    final validMessages = session.messages
        .where((m) => !m.isError && m.content.trim().isNotEmpty)
        .map(
          (m) => (
            id: m.id,
            role: m.role,
            content: TurtleContextSanitizer.sanitize(m.content).text,
            createdAtMs: m.createdAtMs,
          ),
        )
        .toList(growable: false);
    if (validMessages.isEmpty) return null;
    return HostSyncedSession(
      sessionId: session.id,
      title: '[${session.sourceTag}] ${session.title}',
      assistantId: session.assistantId.startsWith('ws:')
          ? session.assistantId.substring(3)
          : null,
      messages: validMessages,
    );
  }

  /// 最近一次带入的「回填到沙丘」回调（如 IM 输入框回填）。
  TurtleContextRequest? _activeContext;
  TurtleContextRequest? get activeContext => _activeContext;
  bool get canFillBack => _activeContext?.onFillBack != null;

  void Function({bool preferDrawer})? _onOpenTurtle;

  void registerHost({
    required void Function({bool preferDrawer}) onOpenTurtle,
  }) {
    _onOpenTurtle = onOpenTurtle;
  }

  void unregisterHost() {
    _onOpenTurtle = null;
  }

  /// 沙丘 → Turtle：默认以原地轻浮层（不跳出当前页、全端秒开）响应业务提问；
  /// 若 prompt 为空则直接打开完整 Turtle 工作区。
  bool ask(
    BuildContext context,
    TurtleContextRequest request, {
    bool forceFullWorkspace = false,
  }) {
    final session = AuthSessionCoordinator.instance.session;
    if (session == null ||
        session.isExternalUser ||
        !session.effectiveTurtleAccess) {
      showDunesToast(context, '当前账号暂未开通 Turtle AI 助手权限');
      return false;
    }
    _activeContext = request;
    if (request.prompt.trim().isNotEmpty) {
      _upsertContextChip(
        TurtleContextChip(
          id: request.id,
          source: request.source,
          label: request.title,
          contextText: request.prompt,
        ),
      );
    }
    notifyListeners();

    if (!forceFullWorkspace && request.prompt.trim().isNotEmpty) {
      showTurtleInlineSheet(
        context: context,
        session: session,
        request: request,
      );
      return true;
    }

    return openFullWorkspace(context, request: request);
  }

  /// 显式跳入完整 Turtle 工作区（用于需要多会话管理/复杂工作区文件时）。
  bool openFullWorkspace(
    BuildContext context, {
    TurtleContextRequest? request,
  }) {
    final session = AuthSessionCoordinator.instance.session;
    if (session == null ||
        session.isExternalUser ||
        !session.effectiveTurtleAccess) {
      showDunesToast(context, '当前账号暂未开通 Turtle AI 助手权限');
      return false;
    }
    if (request != null && request.prompt.trim().isNotEmpty) {
      _activeContext = request;
      promptRequest.value = request;
      notifyListeners();
    }
    if (_onOpenTurtle != null) {
      _onOpenTurtle!.call(
        preferDrawer: request?.preferDrawerOnDesktop ?? false,
      );
      return true;
    }
    showDunesToast(context, 'Turtle 工作区正在准备中，请稍后再试');
    return false;
  }

  /// Turtle MCP 写操作入队等待用户二次确认。
  void enqueuePendingAction(TurtlePendingAction action) {
    final list = List<TurtlePendingAction>.from(pendingActions.value);
    list.removeWhere((item) => item.id == action.id);
    list.insert(0, action);
    if (list.length > 5) {
      list.removeRange(5, list.length);
    }
    pendingActions.value = List.unmodifiable(list);
    notifyListeners();
  }

  void dismissPendingAction(String id) {
    final list = pendingActions.value
        .where((item) => item.id != id)
        .toList(growable: false);
    pendingActions.value = list;
    notifyListeners();
  }

  Future<String> executePendingAction(
    String id, {
    List<String>? selectedBatchIds,
    List<Map<String, String>>? uploadedImages,
  }) async {
    final idx = pendingActions.value.indexWhere((item) => item.id == id);
    if (idx < 0) return '操作已过期或已处理';
    if (_activeAccount == null || _account != _activeAccount)
      throw Exception('当前账号无法执行此操作');
    if (!_runningActions.add(id)) return '正在处理，请勿重复提交';
    try {
      final action = pendingActions.value[idx];
      final String result;
      if (action.isBatch) {
        result = await action.batchExecutor!(selectedBatchIds ?? const []);
      } else if (action.imageExecutor != null) {
        result = await action.imageExecutor!(uploadedImages ?? const []);
      } else if (action.executor != null) {
        result = await action.executor!();
      } else {
        result = '无可执行动作';
      }
      dismissPendingAction(id);
      return result;
    } finally {
      _runningActions.remove(id);
    }
  }

  /// 若当前上下文支持回填（如 IM 聊天输入框），将文本回填到沙丘。
  bool fillBackToDunes(String text) {
    final cb = _activeContext?.onFillBack;
    if (cb == null) return false;
    cb(text);
    return true;
  }

  void _upsertContextChip(TurtleContextChip chip) {
    if (chip.source == 'radar' || chip.source == 'compare') return;
    final list = List<TurtleContextChip>.from(attachedContexts.value)
      ..removeWhere((c) => c.label == chip.label);
    list.insert(0, chip);
    if (list.length > 5) {
      list.removeRange(5, list.length);
    }
    attachedContexts.value = List.unmodifiable(list);
  }

  void removeContextChip(String id) {
    attachedContexts.value = attachedContexts.value
        .where((c) => c.id != id)
        .toList(growable: false);
    notifyListeners();
  }

  void clearContextChips() {
    attachedContexts.value = const [];
    notifyListeners();
  }

  /// 一键交叉对比当前挂在顶部的多个沙丘上下文胶囊。
  void compareAttachedContexts(
    BuildContext context, {
    bool forceFullWorkspace = false,
  }) {
    final chips = attachedContexts.value;
    if (chips.length < 2) return;
    final buf = StringBuffer()
      ..writeln('【沙丘多上下文交叉对比】')
      ..writeln(
        '以下是我引用的 ${chips.length} 份沙丘业务上下文，请帮我交叉核对异同、发现口径冲突或遗漏项，并给出整合结论：\n',
      );
    for (var i = 0; i < chips.length; i++) {
      final c = chips[i];
      final clipped = c.contextText.length > 900
          ? '${c.contextText.substring(0, 900)}…'
          : c.contextText;
      buf
        ..writeln('--- 引用 ${i + 1}：${c.label} ---')
        ..writeln(clipped)
        ..writeln();
    }
    ask(
      context,
      TurtleContextRequest(
        source: 'compare',
        title: '多上下文对比 (${chips.length})',
        prompt: buf.toString(),
      ),
      forceFullWorkspace: forceFullWorkspace,
    );
  }

  /// 消费已送达 Turtle 工作区的提问请求，防止后续返回沙丘或重建页面时重复自动建新会话。
  void consumePromptRequest(String id) {
    if (promptRequest.value?.id == id) {
      promptRequest.value = null;
    }
  }

  /// 一键触发「今日管理雷达」：汇总待办审批 + 超时提案 + 逾期千机任务 + 近期会议未落地事项。
  void triggerManagementRadar(
    BuildContext context, {
    bool forceFullWorkspace = false,
    bool preferDrawerOnDesktop = true,
  }) {
    ask(
      context,
      TurtleContextRequest(
        source: 'radar',
        title: '今日管理雷达',
        autoSend: true,
        preferDrawerOnDesktop: preferDrawerOnDesktop,
        prompt:
            '请帮我生成今天的【沙丘管理雷达简报】（默认仅聚焦我本人的事项，不要主动汇总他人/团队数据，除非我后续要求扩大范围）：\n'
            '1. 调用 dunes_todos_list 列出我当前最紧急的待办审批；\n'
            '2. 调用 dunes_proposals_list 排查与我相关、处于复核/审批中或可能超时的提案；\n'
            '3. 调用 dunes_tasks_list(scope="mine") 排查我本人的逾期或高优先级未完成任务；\n'
            '4. 调用 dunes_meetings_list 查看我参与的最近 2 场会议是否有未建任务落地的行动项。\n'
            '最后用清晰的分点给出「今天最值得我先处理的 3 件事」；如需查看团队/他人或催办拆任务，可由我进一步指示。',
      ),
      forceFullWorkspace: forceFullWorkspace,
    );
  }

  /// Turtle 回答底部一键回流动作：直接把内容存知识库 / 存微盘（走安全确认卡片）或回填到沙丘输入框。
  void queueSaveReplyToKb(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final session = AuthSessionCoordinator.instance.session;
    if (session == null) return;
    final firstLine = trimmed
        .split('\n')
        .first
        .replaceAll(RegExp(r'[#*_`\[\]<>:/\\|?]'), '')
        .trim();
    final safeName =
        (firstLine.isEmpty
                ? 'Turtle沉淀文档'
                : (firstLine.length > 22
                      ? firstLine.substring(0, 22)
                      : firstLine))
            .trim();
    final fileName = '$safeName.md';
    enqueuePendingAction(
      TurtlePendingAction(
        id: 'reply_kb_${DateTime.now().microsecondsSinceEpoch}',
        kind: 'save_kb',
        title: '沉淀到沙丘知识库',
        summary: fileName,
        details: {
          '目标目录': '默认知识库',
          '文档名称': fileName,
          '内容预览': trimmed.length > 120
              ? '${trimmed.substring(0, 120)}…'
              : trimmed,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          await NativeKbService(session: current).uploadDocument(
            bytes: utf8.encode(trimmed),
            fileName: fileName,
            title: safeName,
          );
          return '已沉淀「$fileName」到沙丘知识库';
        },
      ),
    );
  }

  void queueSaveReplyToDrive(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final session = AuthSessionCoordinator.instance.session;
    if (session == null) return;
    final firstLine = trimmed
        .split('\n')
        .first
        .replaceAll(RegExp(r'[#*_`\[\]<>:/\\|?]'), '')
        .trim();
    final safeName =
        (firstLine.isEmpty
                ? 'Turtle工作记录'
                : (firstLine.length > 22
                      ? firstLine.substring(0, 22)
                      : firstLine))
            .trim();
    final fileName = '$safeName.md';
    final rawBytes = Uint8List.fromList(utf8.encode(trimmed));
    enqueuePendingAction(
      TurtlePendingAction(
        id: 'reply_drive_${DateTime.now().microsecondsSinceEpoch}',
        kind: 'save_drive',
        title: '保存到企业微盘',
        summary: fileName,
        downloadFileName: fileName,
        downloadBytes: rawBytes,
        details: {
          '文件名': fileName,
          '内容预览': trimmed.length > 120
              ? '${trimmed.substring(0, 120)}…'
              : trimmed,
        },
        executor: () async {
          final current = AuthSessionCoordinator.instance.session ?? session;
          final drive = NativeDriveService(session: current);
          final spaces = await drive.fetchSpaces();
          if (spaces.isEmpty) throw Exception('未找到可用的微盘空间');
          final targetSpace = spaces.firstWhere(
            (s) => s.kind.toUpperCase() == 'PERSONAL',
            orElse: () => spaces.first,
          );
          await drive.uploadBytes(
            spaceId: targetSpace.id,
            bytes: rawBytes,
            fileName: fileName,
            mimeType: 'text/markdown',
          );
          return '已保存「$fileName」到企业微盘（${targetSpace.name}）';
        },
      ),
    );
  }
}

/// 统一的「问 Turtle」轻巧按钮，供沙丘各业务页复用，风格保持品牌紫统一且不侵占现有布局。
class TurtleAskButton extends StatelessWidget {
  const TurtleAskButton({
    super.key,
    required this.onTap,
    this.label = '问 Turtle',
    this.compact = false,
    this.tooltip,
  });

  final VoidCallback onTap;
  final String label;
  final bool compact;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    if (!kEnableTurtleQuickAsk) {
      return const SizedBox.shrink();
    }
    final session = AuthSessionCoordinator.instance.session;
    if (session == null || !session.effectiveTurtleAccess) {
      return const SizedBox.shrink();
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? kTurtleBridgePurple.withValues(alpha: 0.22)
        : kTurtleBridgePurple.withValues(alpha: 0.10);
    final border = kTurtleBridgePurple.withValues(alpha: isDark ? 0.45 : 0.26);

    final btn = InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        height: compact ? 28 : 30,
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.auto_awesome_rounded,
              size: 14,
              color: kTurtleBridgePurple,
            ),
            if (!compact || label.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kTurtleBridgePurple,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

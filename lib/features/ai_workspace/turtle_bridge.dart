import 'dart:convert';

import 'package:flutter/material.dart';

import '../auth/auth_session_coordinator.dart';
import '../drive/native_drive_service.dart';
import '../kb/native_kb_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_inline_chat_sheet.dart';

const Color kTurtleBridgePurple = Color(0xFF7045B2);

/// 从沙丘任意业务页面发往 Turtle 的结构化上下文请求。
class TurtleContextRequest {
  TurtleContextRequest({
    required this.source,
    required this.title,
    required this.prompt,
    this.autoSend = true,
    this.startNewChat = true,
    this.preferDrawerOnDesktop = true,
    this.onFillBack,
  }) : id = '${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  final String source;
  final String title;
  final String prompt;
  final bool autoSend;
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
  });

  final String id;
  final String kind; // 'create_task' | 'batch_create_task' | 'update_task' | 'create_subtask' | 'send_im' | 'save_drive' | 'save_kb'
  final String title;
  final String summary;
  final Map<String, String> details;
  final Future<String> Function()? executor;
  final List<TurtleBatchActionItem> batchItems;
  final Future<String> Function(List<String> selectedIds)? batchExecutor;

  bool get isBatch => batchItems.isNotEmpty && batchExecutor != null;
}

/// 沙丘 ⇄ Turtle 双向互通核心总线（单进程零延迟）。
class TurtleBridge extends ChangeNotifier {
  TurtleBridge._();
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

  /// 最近一次带入的「回填到沙丘」回调（如 IM 输入框回填）。
  TurtleContextRequest? _activeContext;
  TurtleContextRequest? get activeContext => _activeContext;
  bool get canFillBack => _activeContext?.onFillBack != null;

  void Function({bool preferDrawer})? _onOpenTurtle;
  void Function(Uri uri)? _onOpenDunesUri;

  void registerHost({
    required void Function({bool preferDrawer}) onOpenTurtle,
    required void Function(Uri uri) onOpenDunesUri,
  }) {
    _onOpenTurtle = onOpenTurtle;
    _onOpenDunesUri = onOpenDunesUri;
  }

  void unregisterHost() {
    _onOpenTurtle = null;
    _onOpenDunesUri = null;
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
      _onOpenTurtle!.call(preferDrawer: request?.preferDrawerOnDesktop ?? false);
      return true;
    }
    showDunesToast(context, 'Turtle 工作区正在准备中，请稍后再试');
    return false;
  }

  /// Turtle → 沙丘：响应 `dunes://...` DeepLink，直达沙丘对应页面/单据。
  bool openDunesUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'dunes') return false;
    if (_onOpenDunesUri == null) return false;
    _onOpenDunesUri!.call(uri);
    return true;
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
  }) async {
    final idx = pendingActions.value.indexWhere((item) => item.id == id);
    if (idx < 0) return '操作已过期或已处理';
    final action = pendingActions.value[idx];
    final String result;
    if (action.isBatch) {
      result = await action.batchExecutor!(selectedBatchIds ?? const []);
    } else if (action.executor != null) {
      result = await action.executor!();
    } else {
      result = '无可执行动作';
    }
    dismissPendingAction(id);
    return result;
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
      ..writeln('以下是我引用的 ${chips.length} 份沙丘业务上下文，请帮我交叉核对异同、发现口径冲突或遗漏项，并给出整合结论：\n');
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

  /// 一键触发「今日管理雷达」：汇总待办审批 + 超时提案 + 逾期千机任务 + 近期会议未落地事项。
  void triggerManagementRadar(
    BuildContext context, {
    bool forceFullWorkspace = false,
  }) {
    ask(
      context,
      TurtleContextRequest(
        source: 'radar',
        title: '今日管理雷达',
        prompt:
            '请帮我生成今天的【沙丘管理雷达简报】：\n'
            '1. 调用 dunes_todos_list 列出我当前最紧急的待办审批；\n'
            '2. 调用 dunes_proposals_list 排查近期处于复核/审批中或可能超时的提案；\n'
            '3. 调用 dunes_tasks_list(scope="team") 排查逾期或高优先级未完成千机任务；\n'
            '4. 调用 dunes_meetings_list 查看最近 2 场会议是否有未建任务落地的行动项。\n'
            '最后用清晰的分点给出「今天最值得先处理的 3 件事」，附带可点击的 dunes:// 跳转链接；如需催办或拆任务，可随时由我确认生成卡片。',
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
    final safeName = (firstLine.isEmpty
            ? 'Turtle沉淀文档'
            : (firstLine.length > 22 ? firstLine.substring(0, 22) : firstLine))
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
          '内容预览': trimmed.length > 120 ? '${trimmed.substring(0, 120)}…' : trimmed,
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
    final safeName = (firstLine.isEmpty
            ? 'Turtle工作记录'
            : (firstLine.length > 22 ? firstLine.substring(0, 22) : firstLine))
        .trim();
    final fileName = '$safeName.md';
    enqueuePendingAction(
      TurtlePendingAction(
        id: 'reply_drive_${DateTime.now().microsecondsSinceEpoch}',
        kind: 'save_drive',
        title: '保存到企业微盘',
        summary: fileName,
        details: {
          '文件名': fileName,
          '内容预览': trimmed.length > 120 ? '${trimmed.substring(0, 120)}…' : trimmed,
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
            bytes: utf8.encode(trimmed),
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

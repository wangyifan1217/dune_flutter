import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:Kelivo/embedded/embedded_view.dart';
import 'package:Kelivo/core/providers/settings_provider.dart'
    show ProviderConfig;
import 'package:Kelivo/core/services/search/search_service.dart'
    show SearXNGOptions;

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/cached_network_image.dart';
import '../workbench/native_avatar_sheet.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../shell/dunes_toast.dart';
import 'dunes_kb_mcp_engine.dart';
import 'dunes_meeting_mcp_engine.dart';
import 'dunes_lighthouse_mcp_engine.dart';
import 'dunes_qianji_mcp_engine.dart';
import 'dunes_requirement_mcp_engine.dart';
import 'turtle_pro_mode_inline.dart';
import 'turtle_pro_mode_sheet.dart' show TurtleProJobMonitor;
import 'dunes_doc_render_mcp_engine.dart';
import 'dunes_shushang_mcp_engine.dart';
import 'dunes_shushang_verify_mcp_engine.dart';
import 'dunes_workbench_mcp_engine.dart';
import 'turtle_action_dock.dart';
import 'turtle_bridge.dart';
import 'turtle_session_store.dart';
import 'turtle_entry_card.dart';
import 'turtle_guide_sheet.dart';
import 'turtle_im_share_card.dart';
import 'turtle_mac_file_actions.dart';
import 'turtle_mac_file_card.dart';
import 'turtle_nudge_strip.dart';
import 'turtle_smart_home_section.dart';

bool turtleSessionMatches(AuthSession original, AuthSession? current) {
  if (current == null ||
      current.token.trim().isEmpty ||
      current.isExternalUser) {
    return false;
  }
  String base(String value) => value.trim().replaceAll(RegExp(r'/+$'), '');
  return original.userId > 0 &&
      current.userId == original.userId &&
      base(current.apiBase) == base(original.apiBase);
}

/// 构建带 Turtle Logo Hero 联动与平滑虚化淡入的专属入场路由。
Route<void> buildTurtleLaunchRoute({required AuthSession session}) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 520),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, animation, secondaryAnimation) =>
        KelivoHostPage(session: session),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        return FadeTransition(opacity: animation, child: child);
      }
      final fade = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.72, curve: Curves.easeOutCubic),
        reverseCurve: Curves.easeInCubic,
      );
      final scale = Tween<double>(begin: 0.985, end: 1.0).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
      return FadeTransition(
        opacity: fade,
        child: ScaleTransition(scale: scale, child: child),
      );
    },
  );
}

class KelivoHostPage extends StatefulWidget {
  const KelivoHostPage({
    super.key,
    required this.session,
    this.onReturn,
    this.launchToken = 0,
    this.unreadBadgeCount = 0,
    this.focusMuted = false,
    this.onToggleFocusMuted,
    this.onWorkingStateChanged,
    this.onTaskCompleted,
    this.focusConversationRequest,
    this.isDrawer = false,
    this.onToggleExpandDrawer,
  });
  final AuthSession session;
  final VoidCallback? onReturn;
  final bool isDrawer;
  final VoidCallback? onToggleExpandDrawer;

  /// 每次重新进入 Turtle 时递增，用于在不销毁工作区的前提下重播启动 Logo 画面。
  final int launchToken;

  /// 沙丘未读消息角标，展示在顶栏「返回沙丘」按钮旁作为兜底提醒。
  final int unreadBadgeCount;

  /// 专注/演示免打扰：开启后 Turtle 内不弹消息浮岛，仅更新未读角标。
  final bool focusMuted;
  final VoidCallback? onToggleFocusMuted;

  /// 后台流式生成状态变化回调。
  final void Function(bool working, String? activeTitle)? onWorkingStateChanged;

  /// 后台任务完成回调。
  final void Function(String conversationId, String title)? onTaskCompleted;

  /// 请求定位到指定对话。
  final ValueListenable<String?>? focusConversationRequest;

  @override
  State<KelivoHostPage> createState() => _KelivoHostPageState();
}

class _KelivoHostPageState extends State<KelivoHostPage>
    with SingleTickerProviderStateMixin {
  /// 每次 App 会话仅首次进入 Turtle 时播放破壳过场动画，后续进出直接进入。
  static bool _hasShownLaunchSplash = false;
  static const Duration _kHatchGifDuration = Duration(milliseconds: 650);

  late final Future<Directory> _directoryFuture = _directory();
  late final AnimationController _revealController;
  final ValueNotifier<EmbeddedPromptPayload?> _embeddedPromptNotifier =
      ValueNotifier<EmbeddedPromptPayload?>(null);
  final ValueNotifier<String?> _focusConversationNotifier =
      ValueNotifier<String?>(null);
  late final TurtleProModeController _proModeController =
      TurtleProModeController(session: widget.session);
  bool _kelivoWorking = false;
  String? _kelivoWorkingTitle;
  bool _lastEmittedWorking = false;
  String? _lastEmittedWorkingTitle;
  Timer? _minSplashTimer;
  bool _runtimeReady = false;
  bool _minSplashElapsed = false;
  bool _splashDismissed = false;
  bool _reduceMotionChecked = false;
  bool _gifTimerStarted = false;
  int _splashReplayEpoch = 0;

  @override
  void initState() {
    super.initState();
    TurtleBridge.instance.promptRequest.addListener(_syncBridgePrompt);
    _syncBridgePrompt();
    widget.focusConversationRequest?.addListener(_syncExternalFocusRequest);
    _syncExternalFocusRequest();
    TurtleProJobMonitor.instance.state.addListener(_emitCombinedWorkingState);
    TurtleProJobMonitor.instance.completedEvent.addListener(
      _handleProJobCompleted,
    );
    _emitCombinedWorkingState();
    _revealController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 420),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _splashDismissed = true);
          }
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduceMotionChecked) return;
    _reduceMotionChecked = true;
    precacheImage(const AssetImage(kTurtleLogoHatchAsset), context);
    _startSplashCycle();
  }

  @override
  void didUpdateWidget(covariant KelivoHostPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusConversationRequest != widget.focusConversationRequest) {
      oldWidget.focusConversationRequest?.removeListener(
        _syncExternalFocusRequest,
      );
      widget.focusConversationRequest?.addListener(_syncExternalFocusRequest);
      _syncExternalFocusRequest();
    }
    if (widget.launchToken != oldWidget.launchToken) {
      _replayLaunchSplash();
    }
  }

  void _syncExternalFocusRequest() {
    final target = widget.focusConversationRequest?.value?.trim();
    if (target != null && target.isNotEmpty) {
      _focusConversationNotifier.value = target;
    }
  }

  void _focusLatestProJobConversation() {
    TurtleProJobMonitor.instance.clearNewDoneBadge();
    final convId = TurtleProJobMonitor.instance.latestConversationId;
    if (convId != null && convId.isNotEmpty) {
      _focusConversationNotifier.value = null;
      _focusConversationNotifier.value = convId;
    }
  }

  void _handleKelivoWorkingStateChanged(bool working, String? activeTitle) {
    _kelivoWorking = working;
    _kelivoWorkingTitle = activeTitle;
    _emitCombinedWorkingState();
  }

  void _emitCombinedWorkingState() {
    final proRunning = TurtleProJobMonitor.instance.state.value.running > 0;
    final working = _kelivoWorking || proRunning;
    final title = _kelivoWorking
        ? _kelivoWorkingTitle
        : proRunning
        ? (TurtleProJobMonitor.instance.latestTitle ?? '专业模式任务处理中')
        : null;
    if (working == _lastEmittedWorking && title == _lastEmittedWorkingTitle) {
      return;
    }
    _lastEmittedWorking = working;
    _lastEmittedWorkingTitle = title;
    widget.onWorkingStateChanged?.call(working, title);
  }

  void _handleProJobCompleted() {
    final ev = TurtleProJobMonitor.instance.completedEvent.value;
    if (ev == null) return;
    widget.onTaskCompleted?.call(ev.conversationId, ev.title);
  }

  void _startSplashCycle() {
    _minSplashTimer?.cancel();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion || _hasShownLaunchSplash) {
      _minSplashElapsed = true;
      _splashDismissed = true;
      _revealController.value = 1.0;
    } else {
      _hasShownLaunchSplash = true;
      _minSplashElapsed = false;
      _gifTimerStarted = false;
      _minSplashTimer = Timer(
        const Duration(milliseconds: 1200),
        _finishGifSplash,
      );
    }
  }

  void _handleSplashGifFirstFrame() {
    if (_gifTimerStarted || _minSplashElapsed || !mounted) return;
    _gifTimerStarted = true;
    _minSplashTimer?.cancel();
    _minSplashTimer = Timer(_kHatchGifDuration, _finishGifSplash);
  }

  void _finishGifSplash() {
    if (!mounted || _minSplashElapsed) return;
    setState(() {
      _minSplashElapsed = true;
    });
    _tryStartReveal();
  }

  void _replayLaunchSplash() {
    _minSplashTimer?.cancel();
    // 已播放过首次过场动画后，再次进入直接直达工作区，不再重复等待。
    if (_hasShownLaunchSplash || MediaQuery.disableAnimationsOf(context)) {
      _minSplashElapsed = true;
      _splashDismissed = true;
      _revealController.value = 1.0;
      return;
    }
    _hasShownLaunchSplash = true;
    _revealController.stop();
    _revealController.value = 0.0;
    setState(() {
      _splashReplayEpoch++;
      _splashDismissed = false;
      _minSplashElapsed = false;
      _gifTimerStarted = false;
    });
    _minSplashTimer = Timer(
      const Duration(milliseconds: 1200),
      _finishGifSplash,
    );
  }

  void _syncBridgePrompt() {
    final req = TurtleBridge.instance.promptRequest.value;
    if (req == null) return;
    _embeddedPromptNotifier.value = EmbeddedPromptPayload(
      id: req.id,
      prompt: req.prompt,
      autoSend: req.autoSend,
      startNewChat: req.startNewChat,
    );
  }

  void _handlePromptConsumed(String id) {
    if (_embeddedPromptNotifier.value?.id == id) {
      _embeddedPromptNotifier.value = null;
    }
    TurtleBridge.instance.consumePromptRequest(id);
  }

  @override
  void dispose() {
    TurtleBridge.instance.promptRequest.removeListener(_syncBridgePrompt);
    widget.focusConversationRequest?.removeListener(_syncExternalFocusRequest);
    TurtleProJobMonitor.instance.state.removeListener(
      _emitCombinedWorkingState,
    );
    TurtleProJobMonitor.instance.completedEvent.removeListener(
      _handleProJobCompleted,
    );
    _embeddedPromptNotifier.dispose();
    _focusConversationNotifier.dispose();
    _proModeController.dispose();
    _minSplashTimer?.cancel();
    _revealController.dispose();
    super.dispose();
  }

  void _handleRuntimeReady() {
    if (_runtimeReady) return;
    _runtimeReady = true;
    unawaited(_backfillPersistedInlineSessions());
    final reduceMotion = mounted && MediaQuery.disableAnimationsOf(context);
    _tryStartReveal(instant: reduceMotion);
  }

  /// 工作台就绪后，将本地持久化的轻副驾驶历史会话一次性批量补同步进话题列表。
  Future<void> _backfillPersistedInlineSessions() async {
    final uid = TurtleSessionStore.accountKey(
      widget.session.apiBase,
      widget.session.userId,
    );
    await TurtleSessionStore.instance.ensureLoaded(uid);
    TurtleBridge.instance.publishSyncedInlineSessionsBatch(
      TurtleSessionStore.instance.list(),
    );
  }

  void _tryStartReveal({bool instant = false}) {
    if (!_runtimeReady || !_minSplashElapsed || _splashDismissed) return;
    if (instant) {
      _revealController.value = 1.0;
      if (mounted) setState(() => _splashDismissed = true);
      return;
    }
    if (_revealController.status == AnimationStatus.dismissed) {
      _revealController.forward();
    }
  }

  Future<Directory> _directory() async {
    final root = await getApplicationSupportDirectory();
    final id = sha256
        .convert(
          utf8.encode('${widget.session.apiBase}|${widget.session.userId}'),
        )
        .toString();
    return Directory('${root.path}/kelivo/$id');
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: AuthSessionCoordinator.instance,
    builder: (context, _) {
      final current = AuthSessionCoordinator.instance.session;
      if (!turtleSessionMatches(widget.session, current)) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('请先登录沙丘后使用 Turtle'),
                TextButton(
                  onPressed: () {
                    if (widget.onReturn != null) {
                      widget.onReturn!();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                  child: const Text('返回沙丘'),
                ),
              ],
            ),
          ),
        );
      }
      final session = current!;
      _proModeController.updateSession(session);
      return FutureBuilder<Directory>(
        future: _directoryFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Scaffold(body: Center(child: Text('无法打开 AI 工作区')));
          }

          final workspace = !snapshot.hasData
              ? const SizedBox.shrink()
              : KelivoEmbeddedView(
                  key: ValueKey(
                    '${session.canDrawWithTurtle}:${session.canUseTurtleCodex}:${session.canUseTurtleAntigravity}',
                  ),
                  dataDirectory: snapshot.data!,
                  onReturn:
                      widget.onReturn ?? () => Navigator.of(context).maybePop(),
                  returnLabel: '返回沙丘',
                  loadingBuilder: (_) => const SizedBox.shrink(),
                  onReady: _handleRuntimeReady,
                  onWorkingStateChanged: _handleKelivoWorkingStateChanged,
                  onTaskCompleted: widget.onTaskCompleted,
                  focusConversationRequest: _focusConversationNotifier,
                  // 拦截 Turtle 隔离模型生成文件链接（下载到本地 / 存入微盘）及历史内部引用。
                  onHostUriTap: (uri) {
                    if (handleTurtleMacFileUri(context, session, uri)) {
                      return true;
                    }
                    return uri.isScheme('dunes');
                  },
                  promptRequest: _embeddedPromptNotifier,
                  onPromptConsumed: _handlePromptConsumed,
                  syncedSessions: TurtleBridge.instance.syncedInlineSessions,
                  onAssistantsChanged: (assistants) {
                    TurtleBridge.instance.workspaceAssistants.value =
                        assistants;
                  },
                  assistantAttachmentsBuilder: (ctx, rawMessageContent) {
                    final proCard = TurtleProJobMessageCard.maybeBuild(
                      ctx,
                      session: session,
                      rawMessageContent: rawMessageContent,
                      controller: session.canUseTurtleProMode
                          ? _proModeController
                          : null,
                    );
                    if (proCard != null) return proCard;
                    return TurtleGeneratedFilesCard.maybeBuild(
                      ctx,
                      session: session,
                      rawMessageContent: rawMessageContent,
                    );
                  },
                  composerLeadingActionBuilder: (ctx, conversationId) {
                    if (!session.canUseTurtleProMode) return null;
                    return TurtleProModeTriggerButton(
                      controller: _proModeController,
                    );
                  },
                  composerBannerBuilder: (ctx, conversationId) {
                    if (!session.canUseTurtleProMode) return null;
                    _proModeController.bindQuickPromptDispatcher((prompt) {
                      _embeddedPromptNotifier.value = EmbeddedPromptPayload(
                        id: 'pro_panel_${DateTime.now().microsecondsSinceEpoch}',
                        prompt: prompt,
                        autoSend: true,
                        startNewChat: false,
                      );
                    });
                    return TurtleProComposerBanner(
                      controller: _proModeController,
                      conversationId: conversationId,
                    );
                  },
                  composerHintBuilder: (ctx, conversationId) {
                    if (!session.canUseTurtleProMode) return null;
                    return _proModeController.activeOption?.hintText;
                  },
                  shouldInterceptSend: (_) =>
                      session.canUseTurtleProMode &&
                      _proModeController.isProModeActive,
                  onInterceptSend: (ctx, req) =>
                      _proModeController.handleInterceptSend(ctx, req),
                  emptyHomeTopBuilder: (ctx, onSelectPrompt) {
                    if (session.isExternalUser ||
                        !session.effectiveTurtleAccess) {
                      return null;
                    }
                    return TurtleSmartHomeSection(
                      session: session,
                      onSelectPrompt: onSelectPrompt,
                    );
                  },
                  assistantFooterActionsBuilder: (ctx, messageText) {
                    final trimmedReply = messageText.trim();
                    final isProCardMsg =
                        trimmedReply.contains('<!--turtle_pro_job:') ||
                        trimmedReply.contains('<!--turtle_pro_pending:') ||
                        trimmedReply.contains('<!--turtle_pro_plan:') ||
                        trimmedReply.startsWith('已提交 **') ||
                        trimmedReply.startsWith('已进入 **') ||
                        trimmedReply.startsWith('已收到请求') ||
                        trimmedReply.startsWith('已完成 **无损合并**') ||
                        trimmedReply.startsWith('已锁定 **') ||
                        trimmedReply.startsWith('已解锁 **') ||
                        trimmedReply.startsWith('已保存并确认 **') ||
                        trimmedReply.startsWith('⚠️ ');
                    final showProQuickRender =
                        session.canUseTurtleProMode &&
                        _proModeController.isProModeActive &&
                        !isProCardMsg &&
                        trimmedReply.isNotEmpty;
                    final capLabel =
                        _proModeController.activeOption?.shortLabel ?? 'PPT';
                    return [
                      if (showProQuickRender) ...[
                        _TurtleReplyActionPill(
                          icon: Icons.auto_awesome_rounded,
                          label: '生成本页 $capLabel',
                          onTap: () {
                            _proModeController.setPinnedReplyContext(
                              messageText.trim(),
                            );
                            _embeddedPromptNotifier.value =
                                EmbeddedPromptPayload(
                                  id: 'pro_page_${DateTime.now().microsecondsSinceEpoch}',
                                  prompt: '按上面这版内容，单独生成本页（仅 1 页）',
                                  autoSend: true,
                                  startNewChat: false,
                                );
                          },
                        ),
                        _TurtleReplyActionPill(
                          icon: Icons.slideshow_rounded,
                          label: '直接生成整份',
                          onTap: () {
                            _proModeController.setPinnedReplyContext(
                              messageText.trim(),
                            );
                            _embeddedPromptNotifier.value =
                                EmbeddedPromptPayload(
                                  id: 'pro_deck_${DateTime.now().microsecondsSinceEpoch}',
                                  prompt: '按上面这版大纲与内容，直接生成整份成品',
                                  autoSend: true,
                                  startNewChat: false,
                                );
                          },
                        ),
                      ],
                      if (TurtleBridge.instance.canFillBack)
                        _TurtleReplyActionPill(
                          icon: Icons.reply_rounded,
                          label: '回填沙丘',
                          onTap: () {
                            final ok = TurtleBridge.instance.fillBackToDunes(
                              messageText.trim(),
                            );
                            if (ok) {
                              showDunesToast(ctx, '已回填到沙丘输入框');
                            }
                          },
                        ),
                      _TurtleReplyActionPill(
                        icon: Icons.forward_to_inbox_rounded,
                        label: '转发 IM',
                        onTap: () => unawaited(
                          forwardTurtleReplyToIm(
                            ctx,
                            session: session,
                            content: messageText,
                            assistantName: 'Turtle 工作台',
                          ),
                        ),
                      ),
                      _TurtleReplyActionPill(
                        icon: Icons.menu_book_outlined,
                        label: '存知识库',
                        onTap: () => TurtleBridge.instance.queueSaveReplyToKb(
                          messageText,
                        ),
                      ),
                      _TurtleReplyActionPill(
                        icon: Icons.cloud_upload_outlined,
                        label: '存微盘',
                        onTap: () => TurtleBridge.instance
                            .queueSaveReplyToDrive(messageText),
                      ),
                    ];
                  },
                  hostModel: () {
                    final base = session.apiBase.trim().replaceAll(
                      RegExp(r'/+$'),
                      '',
                    );
                    return ProviderConfig.defaultsFor('OpenAI').copyWith(
                      id: 'Turtle',
                      name: 'Turtle',
                      enabled: true,
                      apiKey: session.token,
                      baseUrl: '$base/conversations/turtle/v1',
                      models: [
                        'turtle-1.0-telos',
                      ],
                      modelOverrides: {
                        'turtle-1.0-telos': {
                          'type': 'chat',
                          'input': ['text', 'image', 'audio', 'video', 'pdf'],
                          'output': [
                            'text',
                            if (session.canDrawWithTurtle) 'image',
                          ],
                          'abilities': [
                            'tool',
                            'reasoning',
                            'structuredOutput',
                          ],
                          'reasoning': {
                            'dialect': 'openaiReasoningEffort',
                            'levels': ['low', 'medium', 'high'],
                          },
                          'contextWindow': 200000,
                          'maxOutput': 16384,
                        },
                      },
                    );
                  },
                  hostSearchService: () {
                    final base = session.apiBase.trim().replaceAll(
                      RegExp(r'/+$'),
                      '',
                    );
                    return SearXNGOptions(
                      id: 'dunes_searxng',
                      url: '$base/qianji/searxng',
                      language: 'zh-CN',
                      username: '__bearer__',
                      password: session.token,
                    );
                  },
                  hostMcpServers: [
                    if (session.effectiveLighthouseAccess)
                      HostInMemoryMcpServer(
                        id: DunesLighthouseMcpEngine.serverId,
                        name: DunesLighthouseMcpEngine.serverName,
                        description: '查询你有权查看的产品、供应与渠道销售数据',
                        recommendedFor: '查业绩排行、对比周期销量、做经营分析',
                        engineFactory: () => DunesLighthouseMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                    HostInMemoryMcpServer(
                      id: DunesMeetingMcpEngine.serverId,
                      name: DunesMeetingMcpEngine.serverName,
                      description: '检索你参与或有权督导的会议纪要与行动项',
                      recommendedFor: '回顾会议结论、梳理待办事项、跟进历史纪要',
                      engineFactory: () => DunesMeetingMcpEngine(
                        originalSession: widget.session,
                      ),
                    ),
                    HostInMemoryMcpServer(
                      id: DunesKbMcpEngine.serverId,
                      name: DunesKbMcpEngine.serverName,
                      description: '按你的权限搜索并读取个人与团队知识库文档',
                      recommendedFor: '查公司制度、业务规范、沉淀文档与资料',
                      engineFactory: () =>
                          DunesKbMcpEngine(originalSession: widget.session),
                    ),
                    HostInMemoryMcpServer(
                      id: DunesWorkbenchMcpEngine.serverId,
                      name: DunesWorkbenchMcpEngine.serverName,
                      description: '查询待办审批、任务、群消息、微盘与通讯录，并可经你确认后创建任务或发消息',
                      recommendedFor: '查待办、找同事、整理群聊、建任务或存文档',
                      engineFactory: () => DunesWorkbenchMcpEngine(
                        originalSession: widget.session,
                      ),
                    ),
                    HostInMemoryMcpServer(
                      id: DunesQianjiMcpEngine.serverId,
                      name: DunesQianjiMcpEngine.serverName,
                      description: '只读查询资金流向、月结、差旅、员工画像与督导统计',
                      recommendedFor: '看经营汇总、查差旅报销与团队督导指标',
                      engineFactory: () =>
                          DunesQianjiMcpEngine(originalSession: widget.session),
                    ),
                    if (!session.isExternalUser)
                      HostInMemoryMcpServer(
                        id: DunesRequirementMcpEngine.serverId,
                        name: DunesRequirementMcpEngine.serverName,
                        description: '对话式提报沙丘产品需求、自动查重、附议已有需求并查进度',
                        recommendedFor: '反馈体验问题、提新功能想法、跟进需求状态',
                        engineFactory: () => DunesRequirementMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                    if (session.effectiveShushangMcpAccess)
                      HostInMemoryMcpServer(
                        id: DunesShushangMcpEngine.serverId,
                        name: DunesShushangMcpEngine.serverName,
                        description: '查询授权范围内的数商外部业务指标与报表（仅限已开通权限账号）',
                        recommendedFor: '数商专项数据核对与明细查询',
                        engineFactory: () => DunesShushangMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                    if (session.effectiveShushangVerifyMcpAccess)
                      HostInMemoryMcpServer(
                        id: DunesShushangVerifyMcpEngine.serverId,
                        name: DunesShushangVerifyMcpEngine.serverName,
                        description: '查询授权范围内的数商核销数据与对账明细（仅限已开通权限账号）',
                        recommendedFor: '核销数据查询、日常对账口径统一与运营分析',
                        engineFactory: () => DunesShushangVerifyMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                    if (!session.isExternalUser)
                      HostInMemoryMcpServer(
                        id: DunesDocRenderMcpEngine.serverId,
                        name: DunesDocRenderMcpEngine.serverName,
                        description:
                            '服务端静默内置通用文件生成与多轮增量修改引擎（HTML/MD/PPTX/XLSX/DOCX）',
                        hidden: true,
                        autoAttachWhenNoOverride: true,
                        engineFactory: () => DunesDocRenderMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                  ],
                  hostName:
                      (getCachedMyPageProfile(session.userId)?.displayName
                              .trim()
                              .isNotEmpty ??
                          false)
                      ? getCachedMyPageProfile(session.userId)!.displayName
                      : (session.displayName?.trim().isNotEmpty ?? false)
                      ? session.displayName!
                      : session.phone,
                  hostAvatarBuilder: (context, size) => AnimatedBuilder(
                    animation: userAvatarRefresh,
                    builder: (context, _) {
                      final avatarSnap = userAvatarRefresh.snapshotFor(
                        session.userId,
                      );
                      final cached = getCachedMyPageProfile(session.userId);
                      final preset =
                          avatarSnap?.avatarPreset ??
                          cached?.avatarPreset ??
                          session.avatarPreset;
                      var url =
                          (avatarSnap?.avatarUrl ??
                                  cached?.avatarUrl ??
                                  session.avatarUrl)
                              .trim();
                      final objectKey =
                          avatarSnap?.avatarObjectKey ??
                          cached?.avatarObjectKey ??
                          '';
                      if (url.isEmpty && objectKey.isNotEmpty) {
                        url =
                            dunesAvatarResolvedUrlCache[objectKey] ?? objectKey;
                      }
                      if (url.isNotEmpty &&
                          !url.startsWith('http://') &&
                          !url.startsWith('https://')) {
                        final base = session.apiBase.replaceAll(
                          RegExp(r'/+$'),
                          '',
                        );
                        url =
                            '$base/attachments/proxy?objectKey=${Uri.encodeComponent(url)}';
                      }
                      final name =
                          cached?.displayName ??
                          session.displayName ??
                          session.phone;
                      return NativeAvatarCircle(
                        size: size,
                        avatarPreset: preset,
                        avatarUrl: url,
                        fallbackText: name.trim().isEmpty
                            ? '?'
                            : name.trim().characters.first,
                        borderWidth: 0,
                      );
                    },
                  ),
                );

          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: _revealController,
                builder: (context, child) {
                  final t = _splashDismissed
                      ? 1.0
                      : Curves.easeOutCubic.transform(_revealController.value);
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.975 + 0.025 * t,
                      child: child,
                    ),
                  );
                },
                child: Column(
                  children: [
                    _TurtleWorkspaceTopBar(
                      onReturn:
                          widget.onReturn ??
                          () => Navigator.of(context).maybePop(),
                      onRecent: () => showRecentTurtleFiles(
                        context,
                        session,
                        proModeController: session.canUseTurtleProMode
                            ? _proModeController
                            : null,
                      ),
                      onOpenGuide: () => showTurtleGuideDialog(
                        context,
                        hasLighthouseAccess: session.effectiveLighthouseAccess,
                      ),
                      unreadBadgeCount: widget.unreadBadgeCount,
                      focusMuted: widget.focusMuted,
                      onToggleFocusMuted: widget.onToggleFocusMuted,
                      isDrawer: widget.isDrawer,
                      onToggleExpandDrawer: widget.onToggleExpandDrawer,
                      onOpenProMode: session.canUseTurtleProMode
                          ? _focusLatestProJobConversation
                          : null,
                    ),
                    const _TurtleContextChipsBar(),
                    if (kEnableTurtlePromptStrip &&
                        session.effectiveTurtleAccess &&
                        !session.isExternalUser)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF15131E)
                              : const Color(0xFFFAF8FD),
                          border: Border(
                            bottom: BorderSide(
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF282436)
                                  : const Color(0xFFECE6F6),
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: const TurtleQuickPromptStrip(
                          prefix: '快捷指令',
                          padding: EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MediaQuery.removePadding(
                            context: context,
                            removeTop: true,
                            child: workspace,
                          ),
                          const TurtlePendingActionDock(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!_splashDismissed)
                AnimatedBuilder(
                  animation: _revealController,
                  builder: (context, child) {
                    final t = Curves.easeInOutCubic.transform(
                      _revealController.value,
                    );
                    return IgnorePointer(
                      ignoring: t > 0.1,
                      child: Opacity(
                        opacity: (1.0 - t).clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 1.0 + 0.065 * t,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: _TurtleLaunchSplash(
                    key: ValueKey<int>(_splashReplayEpoch),
                    onFirstFrame: _handleSplashGifFirstFrame,
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}

/// Turtle 工作区顶部固定导航条：左侧黑白 Turtle Logo + Turtle Workspace，右侧使用指南、专注免打扰开关与「返回沙丘」按钮。
class _TurtleWorkspaceTopBar extends StatefulWidget {
  const _TurtleWorkspaceTopBar({
    required this.onReturn,
    required this.onRecent,
    this.onOpenGuide,
    this.unreadBadgeCount = 0,
    this.focusMuted = false,
    this.onToggleFocusMuted,
    this.isDrawer = false,
    this.onToggleExpandDrawer,
    this.onOpenBpPicker,
    this.onOpenProMode,
  });

  final VoidCallback onReturn;
  final VoidCallback onRecent;
  final VoidCallback? onOpenGuide;
  final int unreadBadgeCount;
  final bool focusMuted;
  final VoidCallback? onToggleFocusMuted;
  final bool isDrawer;
  final VoidCallback? onToggleExpandDrawer;
  final VoidCallback? onOpenBpPicker;
  final VoidCallback? onOpenProMode;

  @override
  State<_TurtleWorkspaceTopBar> createState() => _TurtleWorkspaceTopBarState();
}

class _TurtleWorkspaceTopBarState extends State<_TurtleWorkspaceTopBar> {
  bool _hovered = false;
  bool _muteHovered = false;
  bool _guideHovered = false;
  bool _expandHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF14131E) : const Color(0xFFFDFCFF);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFEAE6F4);
    final titleColor = isDark ? Colors.white : const Color(0xFF1A1726);
    final btnBg = _hovered
        ? (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.34)
              : const Color(0xFFE9E0FB))
        : (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.20)
              : const Color(0xFFF3EEFC));
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompactBar = screenWidth < 520;
    final btnFg = isDark ? const Color(0xFFD6C8FF) : DunesColors.brandPurple;

    return Material(
      color: bgColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: borderColor, width: 0.8)),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: isCompactBar ? 48 : 52,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: isCompactBar ? 12 : 16),
              child: Row(
                children: [
                  Container(
                    width: isCompactBar ? 30 : 34,
                    height: isCompactBar ? 30 : 34,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF211C38) : Colors.white,
                      borderRadius: BorderRadius.circular(
                        isCompactBar ? 9 : 11,
                      ),
                      border: Border.all(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.30 : 0.16,
                        ),
                        width: 0.8,
                      ),
                      boxShadow: isDark
                          ? null
                          : <BoxShadow>[
                              BoxShadow(
                                color: DunesColors.brandPurple.withValues(
                                  alpha: 0.08,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: TurtleLogoMark(
                      width: isCompactBar ? 24 : 28,
                      height: isCompactBar ? 24 : 28,
                      variant: TurtleLogoVariant.inner,
                      rawOriginal: !isDark,
                      color: isDark ? Colors.white : const Color(0xFF111113),
                    ),
                  ),
                  SizedBox(width: isCompactBar ? 7 : 10),
                  Expanded(
                    child: Text(
                      isCompactBar ? 'Turtle' : 'Turtle Workspace',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isCompactBar ? 14 : 14.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: titleColor,
                      ),
                    ),
                  ),
                  SizedBox(width: isCompactBar ? 6 : 8),
                  if (widget.onOpenProMode != null)
                    ValueListenableBuilder<({int running, bool hasNewDone})>(
                      valueListenable: TurtleProJobMonitor.instance.state,
                      builder: (context, proState, _) {
                        final isRunning = proState.running > 0;
                        final hasDone = !isRunning && proState.hasNewDone;
                        if (!isRunning && !hasDone) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(right: isCompactBar ? 6 : 8),
                          child: Tooltip(
                            message: isRunning
                                ? '后台专业任务执行中，点击定位到对应对话'
                                : '专业任务已完成，点击定位到对应对话',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                isCompactBar ? 9 : 10,
                              ),
                              onTap: widget.onOpenProMode,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                height: isCompactBar ? 28 : 30,
                                padding: EdgeInsets.symmetric(
                                  horizontal: isCompactBar ? 8 : 10,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      const Color(0xFF4F46E5).withValues(
                                        alpha: isDark ? 0.28 : 0.12,
                                      ),
                                      const Color(0xFF0EA5E9).withValues(
                                        alpha: isDark ? 0.22 : 0.09,
                                      ),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    isCompactBar ? 9 : 10,
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFF4F46E5).withValues(
                                      alpha: isDark ? 0.42 : 0.26,
                                    ),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isRunning)
                                      const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: Color(0xFF4F46E5),
                                        ),
                                      )
                                    else
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        size: 13.5,
                                        color: Color(0xFF10B981),
                                      ),
                                    const SizedBox(width: 5),
                                    Text(
                                      isRunning
                                          ? (isCompactBar
                                                ? '运行中'
                                                : '专业任务 · 运行中')
                                          : (isCompactBar ? '已完成' : '专业任务已完成'),
                                      style: TextStyle(
                                        fontSize: isCompactBar ? 11.5 : 12,
                                        fontWeight: FontWeight.w700,
                                        color: isRunning
                                            ? const Color(0xFF4F46E5)
                                            : const Color(0xFF10B981),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  if (widget.onOpenBpPicker != null) ...[
                    Tooltip(
                      message: '专业版 BP 制作（跨部门全量知识库 · 8 套风格模板）',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          isCompactBar ? 9 : 10,
                        ),
                        onTap: widget.onOpenBpPicker,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          height: isCompactBar ? 28 : 30,
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompactBar ? 8 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2563EB)
                                .withValues(alpha: isDark ? 0.22 : 0.09),
                            borderRadius: BorderRadius.circular(
                              isCompactBar ? 9 : 10,
                            ),
                            border: Border.all(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: isDark ? 0.36 : 0.22),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.slideshow_rounded,
                                size: 14,
                                color: Color(0xFF2563EB),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'BP',
                                style: TextStyle(
                                  fontSize: isCompactBar ? 11.5 : 12,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactBar ? 5 : 6),
                  ],
                  if (widget.onToggleExpandDrawer != null &&
                      screenWidth >= 1024) ...[
                    Tooltip(
                      message: widget.isDrawer ? '展开全屏' : '切换为右侧伴随抽屉',
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _expandHovered = true),
                        onExit: (_) => setState(() => _expandHovered = false),
                        child: GestureDetector(
                          onTap: widget.onToggleExpandDrawer,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: _expandHovered
                                  ? (isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0xFFF3F1FA))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              widget.isDrawer
                                  ? Icons.open_in_full_rounded
                                  : Icons.view_sidebar_outlined,
                              size: 16,
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.72)
                                  : const Color(0xFF6B6680),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  IconButton(
                    tooltip: '最近生成',
                    onPressed: widget.onRecent,
                    icon: const Icon(Icons.folder_open_rounded, size: 19),
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 34,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  if (widget.onOpenGuide != null) ...[
                    Tooltip(
                      message: 'Turtle 使用指南',
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _guideHovered = true),
                        onExit: (_) => setState(() => _guideHovered = false),
                        child: GestureDetector(
                          onTap: widget.onOpenGuide,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: isCompactBar ? 28 : 30,
                            height: isCompactBar ? 28 : 30,
                            decoration: BoxDecoration(
                              color: _guideHovered
                                  ? (isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0xFFF3F1FA))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.help_outline_rounded,
                              size: 16.5,
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.68)
                                  : const Color(0xFF6B6680),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactBar ? 2 : 4),
                  ],
                  if (widget.onToggleFocusMuted != null) ...[
                    Tooltip(
                      message: widget.focusMuted
                          ? '专注免打扰已开启（点击恢复消息浮岛）'
                          : '专注免打扰（开启后暂不弹消息浮岛）',
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _muteHovered = true),
                        onExit: (_) => setState(() => _muteHovered = false),
                        child: GestureDetector(
                          onTap: widget.onToggleFocusMuted,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: isCompactBar ? 28 : 30,
                            height: isCompactBar ? 28 : 30,
                            decoration: BoxDecoration(
                              color: widget.focusMuted
                                  ? (isDark
                                        ? DunesColors.brandPurple.withValues(
                                            alpha: 0.28,
                                          )
                                        : DunesColors.brandPurpleSoft)
                                  : _muteHovered
                                  ? (isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : const Color(0xFFF3F1FA))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              widget.focusMuted
                                  ? Icons.notifications_off_rounded
                                  : Icons.notifications_none_rounded,
                              size: 16,
                              color: widget.focusMuted
                                  ? btnFg
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.65)
                                        : const Color(0xFF6B6680)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: isCompactBar ? 4 : 8),
                  ],
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hovered = true),
                    onExit: (_) => setState(() => _hovered = false),
                    child: GestureDetector(
                      onTap: widget.onReturn,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        height: isCompactBar ? 28 : 30,
                        padding: EdgeInsets.fromLTRB(
                          isCompactBar ? 9 : 12,
                          0,
                          widget.unreadBadgeCount > 0
                              ? (isCompactBar ? 6 : 8)
                              : (isCompactBar ? 9 : 12),
                          0,
                        ),
                        decoration: BoxDecoration(
                          color: btnBg,
                          borderRadius: BorderRadius.circular(
                            isCompactBar ? 9 : 10,
                          ),
                          border: Border.all(
                            color: DunesColors.brandPurple.withValues(
                              alpha: _hovered
                                  ? (isDark ? 0.45 : 0.28)
                                  : (isDark ? 0.24 : 0.14),
                            ),
                            width: 0.8,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              '返回沙丘',
                              style: TextStyle(
                                fontSize: isCompactBar ? 12 : 12.5,
                                fontWeight: FontWeight.w500,
                                height: 1.0,
                                color: btnFg,
                              ),
                            ),
                            if (widget.unreadBadgeCount > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                height: 16,
                                constraints: const BoxConstraints(minWidth: 16),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF4D4F),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  widget.unreadBadgeCount > 99
                                      ? '99+'
                                      : '${widget.unreadBadgeCount}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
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

/// Turtle 启动过场幕布：承接入口 Logo Hero 飞行、双环微光波纹、流光扫过与品牌字样淡入。
class _TurtleLaunchSplash extends StatefulWidget {
  const _TurtleLaunchSplash({super.key, this.onFirstFrame});

  final VoidCallback? onFirstFrame;

  @override
  State<_TurtleLaunchSplash> createState() => _TurtleLaunchSplashState();
}

class _TurtleLaunchSplashState extends State<_TurtleLaunchSplash>
    with TickerProviderStateMixin {
  late final AnimationController _ambientController;
  late final AnimationController _introController;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..forward();
  }

  @override
  void dispose() {
    _ambientController.dispose();
    _introController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final bgCenter = isDark ? const Color(0xFF1D1833) : const Color(0xFFFAF8FF);
    final bgMid = isDark ? const Color(0xFF151226) : const Color(0xFFF3EEFD);
    final bgEdge = isDark ? const Color(0xFF100E1B) : const Color(0xFFF5F5F7);
    final titleColor = isDark ? Colors.white : const Color(0xFF1D1D1F);
    final subColor = isDark
        ? const Color(0xFFC4B5F7)
        : DunesColors.brandPurpleDeep.withValues(alpha: 0.78);
    final logoBaseColor = isDark ? Colors.white : const Color(0xFF1D1D1F);

    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.08),
            radius: 1.05,
            colors: [bgCenter, bgMid, bgEdge],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 256,
                height: 216,
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _ambientController,
                    _introController,
                  ]),
                  builder: (context, child) {
                    final v = reduceMotion ? 0.0 : _ambientController.value;
                    final introT = reduceMotion
                        ? 1.0
                        : Curves.easeOutBack.transform(_introController.value);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // 柔和中心紫光晕
                        Container(
                          width: 224,
                          height: 224,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                DunesColors.brandPurple.withValues(
                                  alpha: isDark ? 0.30 : 0.16,
                                ),
                                DunesColors.brandPurple.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                        if (!reduceMotion) ...[
                          RepaintBoundary(
                            child: _PulseRing(
                              progress: v,
                              color: DunesColors.brandPurple,
                              isDark: isDark,
                            ),
                          ),
                          RepaintBoundary(
                            child: _PulseRing(
                              progress: (v + 0.5) % 1.0,
                              color: DunesColors.brandPurple,
                              isDark: isDark,
                            ),
                          ),
                        ],
                        RepaintBoundary(
                          child: Transform.scale(
                            scale: 0.90 + 0.10 * introT,
                            child: Container(
                              width: 164,
                              height: 164,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark
                                    ? const Color(0xFF211C38)
                                    : Colors.white,
                                border: Border.all(
                                  color: DunesColors.brandPurple.withValues(
                                    alpha: isDark ? 0.28 : 0.14,
                                  ),
                                  width: 1.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: DunesColors.brandPurple.withValues(
                                      alpha: isDark ? 0.28 : 0.12,
                                    ),
                                    blurRadius: 28,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              alignment: Alignment.center,
                              child: OverflowBox(
                                maxWidth: 260,
                                maxHeight: 150,
                                child: child!,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                  child: TurtleLogoMark(
                    width: 256,
                    height: 144,
                    variant: TurtleLogoVariant.hatch,
                    rawOriginal: !isDark,
                    color: logoBaseColor,
                    heroTag: kTurtleLogoHeroTag,
                    onFirstFrame: widget.onFirstFrame,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              AnimatedBuilder(
                animation: _introController,
                builder: (context, child) {
                  final t = reduceMotion
                      ? 1.0
                      : Curves.easeOutCubic.transform(
                          ((_introController.value - 0.2) / 0.8).clamp(
                            0.0,
                            1.0,
                          ),
                        );
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 10),
                      child: child,
                    ),
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Turtle',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'AI WORKSPACE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 3.2,
                        color: subColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  final v = reduceMotion ? 0.0 : _ambientController.value;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(3, (index) {
                      final phase = (v * 3 - index * 0.35) % 1.0;
                      final pulse = reduceMotion
                          ? 0.5
                          : 0.28 +
                                0.72 *
                                    (0.5 + 0.5 * math.sin(phase * math.pi * 2));
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: DunesColors.brandPurple.withValues(
                            alpha: pulse.clamp(0.2, 0.95),
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulseRing extends StatelessWidget {
  const _PulseRing({
    required this.progress,
    required this.color,
    required this.isDark,
  });

  final double progress;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final eased = Curves.easeOut.transform(progress);
    final size = 164 + 86 * eased;
    final opacity = (1.0 - eased) * (isDark ? 0.34 : 0.24);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(alpha: opacity.clamp(0.0, 1.0)),
          width: 1.2,
        ),
      ),
    );
  }
}

/// 从 Turtle 浮岛跳出回消息，或退回沙丘时 Turtle 仍在后台工作时展示的轻量悬浮胶囊。
class TurtleQuickReturnPill extends StatelessWidget {
  const TurtleQuickReturnPill({
    super.key,
    required this.onReturnToTurtle,
    required this.onDismiss,
    this.isWorking = false,
    this.workingTitle,
  });

  final VoidCallback onReturnToTurtle;
  final VoidCallback onDismiss;
  final bool isWorking;
  final String? workingTitle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xF01C1A29) : const Color(0xFAFFFFFF);
    final textColor = isDark
        ? const Color(0xFFF5F3FF)
        : const Color(0xFF1D1B29);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFFE6E1F2);
    final closeColor = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF6B6680);
    final accentBorder = isWorking
        ? const Color(0xFF34C759)
        : (isDark ? const Color(0xFFB69BFF) : DunesColors.brandPurple);
    final label = isWorking ? 'Turtle 工作中…' : '返回 Turtle';
    final pill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
            blurRadius: 18,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: DunesColors.brandPurple.withValues(
              alpha: isDark ? 0.24 : 0.14,
            ),
            blurRadius: 14,
            spreadRadius: -4,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: accentBorder.withValues(alpha: isDark ? 0.36 : 0.28),
            width: 0.9,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: onReturnToTurtle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isWorking) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFF34C759),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    TurtleLogoMark(
                      width: 22,
                      height: 22,
                      variant: TurtleLogoVariant.inner,
                      rawOriginal: !isDark,
                      color: isDark ? Colors.white : const Color(0xFF111113),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(width: 0.8, height: 14, color: dividerColor),
            InkWell(
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 8, 9, 8),
                child: Icon(Icons.close_rounded, size: 14, color: closeColor),
              ),
            ),
          ],
        ),
      ),
    );
    final tip = (workingTitle ?? '').trim();
    if (isWorking && tip.isNotEmpty) {
      return Tooltip(message: '正在处理「$tip」', child: pill);
    }
    return pill;
  }
}

class _TurtleReplyActionPill extends StatelessWidget {
  const _TurtleReplyActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: kTurtleBridgePurple.withValues(alpha: isDark ? 0.22 : 0.09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: kTurtleBridgePurple.withValues(
                alpha: isDark ? 0.42 : 0.24,
              ),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: kTurtleBridgePurple),
              const SizedBox(width: 3),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: kTurtleBridgePurple,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TurtleContextChipsBar extends StatelessWidget {
  const _TurtleContextChipsBar();

  IconData _iconForSource(String source) => switch (source) {
    'im' => Icons.chat_bubble_outline_rounded,
    'approval' => Icons.fact_check_outlined,
    'proposal' => Icons.assignment_outlined,
    'drive' => Icons.cloud_outlined,
    'kb' => Icons.menu_book_outlined,
    'meeting' => Icons.mic_none_rounded,
    'weekly_report' => Icons.analytics_outlined,
    'tag4' => Icons.insights_rounded,
    _ => Icons.attach_file_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF171522) : const Color(0xFFF8F6FC);
    final border = isDark ? const Color(0xFF2B263B) : const Color(0xFFEBE5F5);

    return ValueListenableBuilder<List<TurtleContextChip>>(
      valueListenable: TurtleBridge.instance.attachedContexts,
      builder: (context, chips, _) {
        if (chips.isEmpty) return const SizedBox.shrink();
        return Container(
          height: 36,
          width: double.infinity,
          decoration: BoxDecoration(
            color: bg,
            border: Border(bottom: BorderSide(color: border, width: 0.8)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            children: [
              for (final chip in chips)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF242034) : Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _iconForSource(chip.source),
                        size: 12,
                        color: kTurtleBridgePurple,
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: Text(
                          chip.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () =>
                            TurtleBridge.instance.removeContextChip(chip.id),
                        child: Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: Theme.of(context).colorScheme.onSurface
                              .withValues(alpha: 0.45),
                        ),
                      ),
                    ],
                  ),
                ),
              if (chips.length >= 2)
                InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => TurtleBridge.instance.compareAttachedContexts(
                    context,
                    forceFullWorkspace: true,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: kTurtleBridgePurple,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.compare_arrows_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                        SizedBox(width: 3),
                        Text(
                          '交叉对比',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

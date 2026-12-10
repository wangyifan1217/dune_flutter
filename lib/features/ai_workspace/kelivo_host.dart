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

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/cached_network_image.dart';
import '../workbench/native_avatar_sheet.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'dunes_kb_mcp_engine.dart';
import 'dunes_meeting_mcp_engine.dart';
import 'dunes_lighthouse_mcp_engine.dart';
import 'turtle_entry_card.dart';
import 'turtle_guide_sheet.dart';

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
  });
  final AuthSession session;
  final VoidCallback? onReturn;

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
  static const Duration _kHatchGifDuration = Duration(milliseconds: 1820);
  static const Duration _kWorkspaceMountDelay = Duration(milliseconds: 650);

  late final Future<Directory> _directoryFuture = _directory();
  late final AnimationController _revealController;
  Timer? _minSplashTimer;
  Timer? _workspaceMountTimer;
  bool _runtimeReady = false;
  bool _workspaceMountReady = false;
  bool _minSplashElapsed = false;
  bool _splashDismissed = false;
  bool _reduceMotionChecked = false;
  bool _gifTimerStarted = false;
  int _splashReplayEpoch = 0;

  @override
  void initState() {
    super.initState();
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
    if (widget.launchToken != oldWidget.launchToken) {
      _replayLaunchSplash();
    }
  }

  void _startSplashCycle() {
    _minSplashTimer?.cancel();
    _workspaceMountTimer?.cancel();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion || _hasShownLaunchSplash) {
      _workspaceMountReady = true;
      _minSplashElapsed = true;
      _splashDismissed = true;
      _revealController.value = 1.0;
    } else {
      _hasShownLaunchSplash = true;
      _workspaceMountReady = false;
      _minSplashElapsed = false;
      _gifTimerStarted = false;
      // 兜底定时器：若 GIF 解码异常耗时，最多 3.5 秒后自动挂载并进入
      _workspaceMountTimer = Timer(const Duration(milliseconds: 1200), () {
        if (!mounted || _workspaceMountReady) return;
        setState(() => _workspaceMountReady = true);
      });
      _minSplashTimer = Timer(
        const Duration(milliseconds: 3500),
        _finishGifSplash,
      );
    }
  }

  void _handleSplashGifFirstFrame() {
    if (_gifTimerStarted || _minSplashElapsed || !mounted) return;
    _gifTimerStarted = true;
    _minSplashTimer?.cancel();
    _workspaceMountTimer?.cancel();
    // GIF 首帧上屏并顺滑播放 650ms 后在后台预挂载工作区，这样 GIF 1820ms 播完时工作区刚好就绪，无需额外等待
    _workspaceMountTimer = Timer(_kWorkspaceMountDelay, () {
      if (!mounted || _workspaceMountReady) return;
      setState(() => _workspaceMountReady = true);
    });
    _minSplashTimer = Timer(_kHatchGifDuration, _finishGifSplash);
  }

  void _finishGifSplash() {
    if (!mounted || _minSplashElapsed) return;
    setState(() {
      _workspaceMountReady = true;
      _minSplashElapsed = true;
    });
    _tryStartReveal();
  }

  void _replayLaunchSplash() {
    _minSplashTimer?.cancel();
    _workspaceMountTimer?.cancel();
    // 已播放过首次过场动画后，再次进入直接直达工作区，不再重复等待。
    if (_hasShownLaunchSplash || MediaQuery.disableAnimationsOf(context)) {
      _workspaceMountReady = true;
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
      _workspaceMountReady = false;
      _minSplashElapsed = false;
      _gifTimerStarted = false;
    });
    _workspaceMountTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || _workspaceMountReady) return;
      setState(() => _workspaceMountReady = true);
    });
    _minSplashTimer = Timer(
      const Duration(milliseconds: 3500),
      _finishGifSplash,
    );
  }

  @override
  void dispose() {
    _minSplashTimer?.cancel();
    _workspaceMountTimer?.cancel();
    _revealController.dispose();
    super.dispose();
  }

  void _handleRuntimeReady() {
    if (_runtimeReady) return;
    _runtimeReady = true;
    final reduceMotion = mounted && MediaQuery.disableAnimationsOf(context);
    _tryStartReveal(instant: reduceMotion);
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
      return FutureBuilder<Directory>(
        future: _directoryFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Scaffold(body: Center(child: Text('无法打开 AI 工作区')));
          }

          // GIF 先顺滑播完前 650ms 再后台预挂载工作区，避免首帧卡顿且 1820ms 动作结束即刻直进
          final workspace = (!snapshot.hasData || !_workspaceMountReady)
              ? const SizedBox.shrink()
              : KelivoEmbeddedView(
                  dataDirectory: snapshot.data!,
                  onReturn:
                      widget.onReturn ?? () => Navigator.of(context).maybePop(),
                  returnLabel: '返回沙丘',
                  loadingBuilder: (_) => const SizedBox.shrink(),
                  onReady: _handleRuntimeReady,
                  onWorkingStateChanged: widget.onWorkingStateChanged,
                  onTaskCompleted: widget.onTaskCompleted,
                  focusConversationRequest: widget.focusConversationRequest,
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
                      models: const ['turtle-1.0-telos'],
                      modelOverrides: const {
                        'turtle-1.0-telos': {
                          'type': 'chat',
                          'input': ['text', 'image', 'audio', 'video', 'pdf'],
                          'output': ['text', 'image'],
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
                  hostMcpServers: [
                    if (session.effectiveLighthouseAccess)
                      HostInMemoryMcpServer(
                        id: DunesLighthouseMcpEngine.serverId,
                        name: DunesLighthouseMcpEngine.serverName,
                        engineFactory: () => DunesLighthouseMcpEngine(
                          originalSession: widget.session,
                        ),
                      ),
                    HostInMemoryMcpServer(
                      id: DunesMeetingMcpEngine.serverId,
                      name: DunesMeetingMcpEngine.serverName,
                      engineFactory: () => DunesMeetingMcpEngine(
                        originalSession: widget.session,
                      ),
                    ),
                    HostInMemoryMcpServer(
                      id: DunesKbMcpEngine.serverId,
                      name: DunesKbMcpEngine.serverName,
                      engineFactory: () =>
                          DunesKbMcpEngine(originalSession: widget.session),
                    ),
                  ],
                  hostName:
                      (getCachedMyPageProfile(
                            session.userId,
                          )?.displayName.trim().isNotEmpty ??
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
                      onOpenGuide: () => showTurtleGuideDialog(
                        context,
                        hasLighthouseAccess: session.effectiveLighthouseAccess,
                      ),
                      unreadBadgeCount: widget.unreadBadgeCount,
                      focusMuted: widget.focusMuted,
                      onToggleFocusMuted: widget.onToggleFocusMuted,
                    ),
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        child: workspace,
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
    this.onOpenGuide,
    this.unreadBadgeCount = 0,
    this.focusMuted = false,
    this.onToggleFocusMuted,
  });

  final VoidCallback onReturn;
  final VoidCallback? onOpenGuide;
  final int unreadBadgeCount;
  final bool focusMuted;
  final VoidCallback? onToggleFocusMuted;

  @override
  State<_TurtleWorkspaceTopBar> createState() => _TurtleWorkspaceTopBarState();
}

class _TurtleWorkspaceTopBarState extends State<_TurtleWorkspaceTopBar> {
  bool _hovered = false;
  bool _muteHovered = false;
  bool _guideHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF14131E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFECE9F5);
    final titleColor = isDark ? Colors.white : const Color(0xFF1D1D1F);
    final btnBg = _hovered
        ? (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.34)
              : const Color(0xFFEAE1FA))
        : (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.22)
              : DunesColors.brandPurpleSoft);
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
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF211C38) : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.28 : 0.14,
                        ),
                        width: 0.8,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: TurtleLogoMark(
                      width: 28,
                      height: 28,
                      variant: TurtleLogoVariant.inner,
                      rawOriginal: !isDark,
                      color: isDark ? Colors.white : const Color(0xFF111113),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Turtle Workspace',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: titleColor,
                    ),
                  ),
                  const Spacer(),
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
                            width: 30,
                            height: 30,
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
                    const SizedBox(width: 4),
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
                            width: 30,
                            height: 30,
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
                    const SizedBox(width: 8),
                  ],
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hovered = true),
                    onExit: (_) => setState(() => _hovered = false),
                    child: GestureDetector(
                      onTap: widget.onReturn,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        height: 30,
                        padding: EdgeInsets.fromLTRB(
                          12,
                          0,
                          widget.unreadBadgeCount > 0 ? 8 : 12,
                          0,
                        ),
                        decoration: BoxDecoration(
                          color: btnBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              '返回沙丘',
                              style: TextStyle(
                                fontSize: 12.5,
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
      duration: const Duration(milliseconds: 1800),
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
    final bg = isDark ? const Color(0xF01C1A29) : const Color(0xF5151320);
    final label = isWorking ? 'Turtle 工作中…' : '返回 Turtle';
    final pill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: DunesColors.brandPurple.withValues(alpha: 0.24),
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
            color: (isWorking
                    ? const Color(0xFF34C759)
                    : const Color(0xFFB69BFF))
                .withValues(alpha: 0.36),
            width: 0.85,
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
                    const TurtleLogoMark(
                      width: 20,
                      height: 20,
                      variant: TurtleLogoVariant.inner,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF5F3FF),
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              width: 0.8,
              height: 14,
              color: Colors.white.withValues(alpha: 0.14),
            ),
            InkWell(
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 8, 9, 8),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.65),
                ),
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

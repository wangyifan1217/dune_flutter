import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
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
import 'turtle_entry_card.dart';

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
  const KelivoHostPage({super.key, required this.session, this.onReturn});
  final AuthSession session;
  final VoidCallback? onReturn;

  @override
  State<KelivoHostPage> createState() => _KelivoHostPageState();
}

class _KelivoHostPageState extends State<KelivoHostPage>
    with SingleTickerProviderStateMixin {
  late final Future<Directory> _directoryFuture = _directory();
  late final AnimationController _revealController;
  Timer? _minSplashTimer;
  bool _runtimeReady = false;
  bool _minSplashElapsed = false;
  bool _splashDismissed = false;
  bool _reduceMotionChecked = false;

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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _minSplashElapsed = true;
      _tryStartReveal(instant: true);
    } else {
      _minSplashTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        _minSplashElapsed = true;
        _tryStartReveal();
      });
    }
  }

  @override
  void dispose() {
    _minSplashTimer?.cancel();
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

          final workspace = !snapshot.hasData
              ? const SizedBox.shrink()
              : KelivoEmbeddedView(
                  dataDirectory: snapshot.data!,
                  onReturn:
                      widget.onReturn ?? () => Navigator.of(context).maybePop(),
                  returnLabel: '返回沙丘',
                  loadingBuilder: (_) => const SizedBox.shrink(),
                  onReady: _handleRuntimeReady,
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
                          'abilities': ['tool', 'reasoning', 'structuredOutput'],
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
                    HostInMemoryMcpServer(
                      id: DunesKbMcpEngine.serverId,
                      name: DunesKbMcpEngine.serverName,
                      engineFactory: () =>
                          DunesKbMcpEngine(originalSession: widget.session),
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
                  child: const _TurtleLaunchSplash(),
                ),
            ],
          );
        },
      );
    },
  );
}

/// Turtle 工作区顶部固定导航条：左侧黑白 Turtle Logo + Turtle Workspace，右侧「返回沙丘」按钮。
class _TurtleWorkspaceTopBar extends StatefulWidget {
  const _TurtleWorkspaceTopBar({required this.onReturn});

  final VoidCallback onReturn;

  @override
  State<_TurtleWorkspaceTopBar> createState() => _TurtleWorkspaceTopBarState();
}

class _TurtleWorkspaceTopBarState extends State<_TurtleWorkspaceTopBar> {
  bool _hovered = false;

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
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  TurtleLogoMark(
                    width: 28,
                    height: 16,
                    color: isDark ? Colors.white : const Color(0xFF1D1D1F),
                  ),
                  const SizedBox(width: 9),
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
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hovered = true),
                    onExit: (_) => setState(() => _hovered = false),
                    child: GestureDetector(
                      onTap: widget.onReturn,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: btnBg,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '返回沙丘',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: btnFg,
                          ),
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
  const _TurtleLaunchSplash();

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
                width: 210,
                height: 150,
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, child) {
                    final v = reduceMotion ? 0.0 : _ambientController.value;
                    final breathe = reduceMotion
                        ? 1.0
                        : 1.0 + 0.025 * math.sin(v * math.pi * 2);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // 柔和中心紫光晕
                        Container(
                          width: 176,
                          height: 132,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                DunesColors.brandPurple.withValues(
                                  alpha: isDark ? 0.28 : 0.16,
                                ),
                                DunesColors.brandPurple.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                        if (!reduceMotion) ...[
                          _PulseRing(
                            progress: v,
                            color: DunesColors.brandPurple,
                            isDark: isDark,
                          ),
                          _PulseRing(
                            progress: (v + 0.5) % 1.0,
                            color: DunesColors.brandPurple,
                            isDark: isDark,
                          ),
                        ],
                        Transform.scale(
                          scale: breathe,
                          child: _ShimmerLogoOverlay(
                            progress: v,
                            enabled: !reduceMotion,
                            isDark: isDark,
                            child: child!,
                          ),
                        ),
                      ],
                    );
                  },
                  child: TurtleLogoMark(
                    width: 108,
                    height: 60,
                    color: logoBaseColor,
                    heroTag: kTurtleLogoHeroTag,
                  ),
                ),
              ),
              const SizedBox(height: 8),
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
    final size = 92 + 114 * eased;
    final opacity = (1.0 - eased) * (isDark ? 0.30 : 0.22);
    return Container(
      width: size,
      height: size * 0.72,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size),
        border: Border.all(
          color: color.withValues(alpha: opacity.clamp(0.0, 1.0)),
          width: 1.2,
        ),
      ),
    );
  }
}

class _ShimmerLogoOverlay extends StatelessWidget {
  const _ShimmerLogoOverlay({
    required this.progress,
    required this.enabled,
    required this.isDark,
    required this.child,
  });

  final double progress;
  final bool enabled;
  final bool isDark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final slide = -1.6 + progress * 3.2;
    final glow = isDark ? const Color(0xFFEAEAEA) : Colors.white;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: Alignment(slide - 0.55, -0.4),
          end: Alignment(slide + 0.55, 0.4),
          colors: [
            glow.withValues(alpha: 0.0),
            glow.withValues(alpha: isDark ? 0.55 : 0.48),
            glow.withValues(alpha: 0.0),
          ],
          stops: const [0.15, 0.5, 0.85],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

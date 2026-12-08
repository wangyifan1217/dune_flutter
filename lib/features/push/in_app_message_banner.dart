import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import 'desktop_notification_card.dart';
import '../auth/auth_session.dart';
import '../chat/group_composite_avatar.dart';
import '../chat/user_avatar_widget.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_service.dart';

class _InAppMessageBannerPayload {
  const _InAppMessageBannerPayload({
    required this.revision,
    required this.conversationId,
    required this.title,
    required this.body,
    required this.onTap,
    required this.duration,
    this.conversation,
    this.session,
    this.mentionHighlight = false,
    this.extraConversationCount = 0,
  });

  final int revision;
  final int conversationId;
  final String title;
  final String body;
  final NativeConversation? conversation;
  final AuthSession? session;
  final VoidCallback onTap;
  final Duration duration;
  final bool mentionHighlight;
  final int extraConversationCount;
}

OverlayEntry? _activeInAppMessageBanner;
ValueNotifier<_InAppMessageBannerPayload>? _activeInAppMessageBannerData;
int _activeBannerConversationId = 0;
final Set<int> _activeBannerConversationIds = <int>{};
int _bannerRevision = 0;

/// 当前应用内 IM 横幅对应的会话；没有横幅时为 0。
int get inAppMessageBannerConversationId => _activeBannerConversationId;

/// 前台 IM 通知：桌面使用右上角毛玻璃通知卡片，移动端使用顶部灵动岛胶囊。
/// 若当前已有浮岛在展示，则原地平滑更新文案并重置倒计时，避免刷屏时反复弹跳。
void showInAppMessageBanner({
  required BuildContext context,
  required int conversationId,
  required String title,
  required String body,
  NativeConversation? conversation,
  AuthSession? session,
  required VoidCallback onTap,
  Duration duration = const Duration(milliseconds: 4500),
  bool mentionHighlight = false,
}) {
  if (conversationId <= 0) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  final existingData = _activeInAppMessageBannerData;
  final reusing = _activeInAppMessageBanner != null && existingData != null;
  if (!reusing) {
    _activeBannerConversationIds.clear();
  }
  _activeBannerConversationIds.add(conversationId);
  final extraCount = (_activeBannerConversationIds.length - 1).clamp(0, 99);

  final payload = _InAppMessageBannerPayload(
    revision: ++_bannerRevision,
    conversationId: conversationId,
    title: title,
    body: body,
    conversation: conversation,
    session: session,
    onTap: onTap,
    duration: duration,
    mentionHighlight: mentionHighlight,
    extraConversationCount: extraCount,
  );
  _activeBannerConversationId = conversationId;

  if (reusing) {
    existingData.value = payload;
    return;
  }

  final notifier = ValueNotifier<_InAppMessageBannerPayload>(payload);
  late OverlayEntry entry;
  void removeEntry() {
    if (_activeInAppMessageBanner == entry) {
      _activeInAppMessageBanner = null;
      _activeInAppMessageBannerData = null;
      _activeBannerConversationId = 0;
      _activeBannerConversationIds.clear();
      entry.remove();
      notifier.dispose();
    }
  }

  entry = OverlayEntry(
    builder: (ctx) =>
        _InAppMessageBannerOverlay(data: notifier, onRemove: removeEntry),
  );

  _activeInAppMessageBanner = entry;
  _activeInAppMessageBannerData = notifier;
  overlay.insert(entry);
}

void dismissInAppMessageBanner() {
  final entry = _activeInAppMessageBanner;
  final data = _activeInAppMessageBannerData;
  _activeInAppMessageBanner = null;
  _activeInAppMessageBannerData = null;
  _activeBannerConversationId = 0;
  _activeBannerConversationIds.clear();
  entry?.remove();
  data?.dispose();
}

class _InAppMessageBannerOverlay extends StatefulWidget {
  const _InAppMessageBannerOverlay({
    required this.data,
    required this.onRemove,
  });

  final ValueNotifier<_InAppMessageBannerPayload> data;
  final VoidCallback onRemove;

  @override
  State<_InAppMessageBannerOverlay> createState() =>
      _InAppMessageBannerOverlayState();
}

class _InAppMessageBannerOverlayState extends State<_InAppMessageBannerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.22),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  late final Animation<double> _scale = Tween<double>(
    begin: 0.9,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

  ConversationService? _avatarService;
  AuthSession? _avatarSession;
  Timer? _autoTimer;
  bool _closing = false;
  bool _hovered = false;

  _InAppMessageBannerPayload get _payload => widget.data.value;

  @override
  void initState() {
    super.initState();
    _syncAvatarService(_payload.session);
    _scheduleAutoDismiss();
    widget.data.addListener(_handlePayloadChanged);
    if (!isDesktopCommOnly) {
      HapticFeedback.lightImpact();
    }
  }

  void _syncAvatarService(AuthSession? session) {
    if (identical(_avatarSession, session)) return;
    _avatarService?.close();
    _avatarService = null;
    _avatarSession = session;
    if (session != null) {
      _avatarService = ConversationService(session: session);
    }
  }

  void _handlePayloadChanged() {
    if (!mounted) return;
    _syncAvatarService(_payload.session);
    if (_closing) {
      _closing = false;
      _controller.forward();
    }
    if (!_hovered) {
      _scheduleAutoDismiss();
    }
    if (!isDesktopCommOnly) {
      HapticFeedback.selectionClick();
    }
    setState(() {});
  }

  void _scheduleAutoDismiss() {
    _autoTimer?.cancel();
    _autoTimer = Timer(_payload.duration, () {
      if (!_hovered) {
        unawaited(_close(act: false));
      }
    });
  }

  Future<void> _close({required bool act}) async {
    if (_closing) return;
    _closing = true;
    _autoTimer?.cancel();
    final action = _payload.onTap;
    try {
      if (mounted) await _controller.reverse();
    } catch (_) {}
    if (!mounted) return;
    if (act) action();
    widget.onRemove();
  }

  @override
  void dispose() {
    widget.data.removeListener(_handlePayloadChanged);
    _autoTimer?.cancel();
    _controller.dispose();
    _avatarService?.close();
    super.dispose();
  }

  String _initial(String name) {
    final t = name.trim();
    if (t.isEmpty) return '?';
    return String.fromCharCode(t.runes.first);
  }

  Widget _buildAvatar({double size = 40.0}) {
    final conv = _payload.conversation;
    final title = _payload.title.trim();
    final initial = _initial(
      conv?.title.trim().isNotEmpty == true ? conv!.title : title,
    );
    if (conv?.isTaskAssistant == true || title == '任务助手') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DunesColors.resolve(
                context,
                const Color(0xFF2F8F7E),
                role: DunesColorRole.surface,
              ),
              DunesColors.resolve(
                context,
                const Color(0xFF5EAEDE),
                role: DunesColorRole.surface,
              ),
            ],
          ),
        ),
        child: Icon(
          Icons.assignment_turned_in_outlined,
          color: DunesColors.resolve(context, Colors.white),
          size: size * 0.44,
        ),
      );
    }
    if (conv?.isKpiAssistant == true || title == '绩效助手') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DunesColors.resolve(
                context,
                const Color(0xFF8C5A91),
                role: DunesColorRole.surface,
              ),
              DunesColors.resolve(
                context,
                const Color(0xFFC17B7B),
                role: DunesColorRole.surface,
              ),
            ],
          ),
        ),
        child: Icon(
          Icons.insights_outlined,
          color: DunesColors.resolve(context, Colors.white),
          size: size * 0.44,
        ),
      );
    }
    if (conv != null &&
        (conv.isGroup || conv.isWorkgroupApproval) &&
        conv.avatarMembers.isNotEmpty) {
      return GroupCompositeAvatar(
        members: conv.avatarMembers,
        size: size,
        avatarService: _avatarService,
      );
    }
    return ImUserAvatar(
      initial: initial,
      seed: conv?.peerUserId ?? conv?.id ?? title.hashCode,
      size: size,
      avatarPreset: conv?.peerAvatarPreset,
      avatarObjectKey: conv?.peerAvatarObjectKey,
      avatarUrl: conv?.peerAvatarUrl,
      avatarService: _avatarService,
      borderRadius: size * 0.22,
    );
  }

  @override
  Widget build(BuildContext context) {
    final payload = _payload;
    final safeTitle = payload.title.trim().isEmpty ? '沙丘' : payload.title.trim();
    final safeBody = payload.body.trim().isEmpty ? '您有新消息' : payload.body.trim();

    if (isDesktopCommOnly) {
      final desktopTitleBase = payload.mentionHighlight
          ? '[有人@你] $safeTitle'
          : safeTitle;
      final desktopTitle = payload.extraConversationCount > 0
          ? '$desktopTitleBase (+${payload.extraConversationCount})'
          : desktopTitleBase;
      return DesktopNotificationPosition(
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: DesktopNotificationCard(
              title: desktopTitle,
              body: safeBody,
              leading: _buildAvatar(size: 40),
              onTap: () => _close(act: true),
              onClose: () => _close(act: false),
              onEnter: () {
                _hovered = true;
                _autoTimer?.cancel();
              },
              onExit: () {
                _hovered = false;
                if (!_closing) {
                  _scheduleAutoDismiss();
                }
              },
            ),
          ),
        ),
      );
    }

    final topInset = MediaQuery.paddingOf(context).top;
    final islandTop = topInset > 14 ? topInset - 2.0 : 10.0;
    final accentColor = payload.mentionHighlight
        ? const Color(0xFFFFB340)
        : const Color(0xFFB69BFF);

    return Positioned(
      top: islandTop,
      left: 14,
      right: 14,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _slide,
              child: ScaleTransition(
                scale: _scale,
                child: Dismissible(
                  key: const ValueKey<String>('in-app-im-banner'),
                  direction: DismissDirection.up,
                  dismissThresholds: const {DismissDirection.up: 0.18},
                  onDismissed: (_) {
                    if (_closing) return;
                    _closing = true;
                    _autoTimer?.cancel();
                    widget.onRemove();
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.42),
                          blurRadius: 24,
                          spreadRadius: -4,
                          offset: const Offset(0, 10),
                        ),
                        BoxShadow(
                          color: accentColor.withValues(alpha: 0.22),
                          blurRadius: 18,
                          spreadRadius: -6,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(26),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(26),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              unawaited(_close(act: true));
                            },
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(
                                10,
                                8,
                                10,
                                8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xF50D0C14),
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: accentColor.withValues(alpha: 0.30),
                                  width: 0.85,
                                ),
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                switchInCurve: Curves.easeOut,
                                switchOutCurve: Curves.easeIn,
                                child: Row(
                                  key: ValueKey<int>(payload.revision),
                                  children: [
                                    _buildAvatar(size: 36),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              if (payload.mentionHighlight)
                                                Container(
                                                  margin: const EdgeInsets.only(
                                                    right: 5,
                                                  ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: accentColor
                                                        .withValues(
                                                          alpha: 0.22,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    '@你',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: accentColor,
                                                      height: 1.2,
                                                    ),
                                                  ),
                                                ),
                                              Expanded(
                                                child: Text(
                                                  safeTitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFFF5F3FF),
                                                    height: 1.22,
                                                    letterSpacing: -0.1,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            safeBody,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFFC5BFE0),
                                              height: 1.28,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (payload.extraConversationCount > 0) ...[
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '+${payload.extraConversationCount}',
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFE6E1FF),
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accentColor.withValues(
                                          alpha: 0.20,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        '查看',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: accentColor,
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

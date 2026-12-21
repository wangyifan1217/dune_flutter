import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../chat/assistant_ui_kit.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../chat/chat_widgets.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_realtime_hub.dart';
import '../conversation/conversation_realtime_service.dart';
import '../conversation/conversation_service.dart';
import '../conversation/inbox_format.dart';
import '../desktop/windows_desktop_tray.dart';
import '../shell/dunes_toast.dart';
import 'xrxs_chat_card.dart';
import 'xrxs_opening_indicator.dart';
import 'xrxs_service.dart';

/// 临时静态预览开关；正式联调请保持 false。
const bool kXrxsAssistantStaticPreview = false;

/// 与普通 IM 一致：旧消息在上、最新在下。接口已按时间正序返回，按 createdAt / id 再排一次。
List<NativeChatMessage> xrxsAssistantFeedMessages(
  List<NativeChatMessage> chronological,
) {
  if (chronological.length <= 1) return chronological;
  final out = List<NativeChatMessage>.from(chronological);
  out.sort((a, b) {
    final at = a.createdAt;
    final bt = b.createdAt;
    if (at != null && bt != null) {
      final byTime = at.compareTo(bt);
      if (byTime != 0) return byTime;
    } else if (at != null) {
      return 1;
    } else if (bt != null) {
      return -1;
    }
    return a.id.compareTo(b.id);
  });
  return List<NativeChatMessage>.unmodifiable(out);
}

List<NativeChatMessage> xrxsAssistantStaticPreviewMessages() {
  final now = DateTime.now();
  NativeChatMessage card({
    required int id,
    required String body,
    required String sid,
    required String title,
    required String subtitle,
    required String statusLabel,
    required String eventType,
    required String roleHint,
    required Duration ago,
  }) {
    return NativeChatMessage(
      id: id,
      senderUserId: 0,
      senderName: '薪人薪事',
      kind: 'TEXT',
      bodyText: body,
      createdAt: now.subtract(ago),
      payload: {
        'type': 'xrxsApprovalCard',
        'xrxsCard': {
          'sid': sid,
          'title': title,
          'subtitle': subtitle,
          'statusLabel': statusLabel,
          'eventType': eventType,
          'roleHint': roleHint,
        },
      },
    );
  }

  return [
    card(
      id: -3,
      body: '薪人薪事审批已结束：采购申请',
      sid: '597873626267779120',
      title: '采购申请',
      subtitle: '审批已结束',
      statusLabel: '已通过',
      eventType: 'flow_process',
      roleHint: 'viewer',
      ago: const Duration(hours: 2),
    ),
    card(
      id: -2,
      body: '你有一条薪人薪事审批抄送：张三的请假',
      sid: '597873626267779099',
      title: '张三的请假',
      subtitle: '审批抄送',
      statusLabel: '抄送',
      eventType: 'flow_copy',
      roleHint: 'viewer',
      ago: const Duration(minutes: 18),
    ),
    card(
      id: -1,
      body: '你有一条薪人薪事审批待办：测试员工的调岗',
      sid: '597873626267779073',
      title: '测试员工的调岗',
      subtitle: '待你审批',
      statusLabel: '待审批',
      eventType: 'flow_todo',
      roleHint: 'approver',
      ago: const Duration(minutes: 2),
    ),
  ];
}

class NativeXrxsAssistantPage extends StatefulWidget {
  const NativeXrxsAssistantPage({
    super.key,
    required this.session,
    required this.conversationHint,
    required this.onOpenHome,
    this.onOpenDetail,
    this.showBackButton = true,
    this.onBack,
    this.onConversationRead,
    this.autoMarkRead = true,
  });

  final AuthSession session;
  final NativeConversation conversationHint;

  /// 打开薪人薪事首页（XR1：APP 内嵌 H5 / PC 系统浏览器）。
  final VoidCallback onOpenHome;

  /// 打开审批详情或考勤确认；APP 走内嵌 XR1，PC 可外跳系统浏览器。
  final void Function(
    String sid,
    String role, {
    String page,
    String url,
    String pcUrl,
  })?
  onOpenDetail;
  final bool showBackButton;
  final VoidCallback? onBack;
  final ValueChanged<int>? onConversationRead;
  final bool autoMarkRead;

  @override
  State<NativeXrxsAssistantPage> createState() =>
      _NativeXrxsAssistantPageState();
}

class _NativeXrxsAssistantPageState extends State<NativeXrxsAssistantPage> {
  late final ConversationService _service = ConversationService(
    session: widget.session,
  );
  late final XrxsService _xrxs = XrxsService(widget.session);
  final ScrollController _scroll = ScrollController();
  List<NativeChatMessage> _messages = const [];
  bool _loading = true;
  bool _clearing = false;
  bool _opening = false;
  String? _error;
  int _conversationId = 0;
  StreamSubscription<ConversationRealtimeEvent>? _realtimeSubscription;
  Timer? _reloadDebounce;

  @override
  void initState() {
    super.initState();
    final realtime = ConversationRealtimeHub.instance.of(widget.session);
    unawaited(realtime.connect());
    _realtimeSubscription = realtime.events.listen(_onRealtime);
    _load();
  }

  @override
  void didUpdateWidget(covariant NativeXrxsAssistantPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.autoMarkRead && widget.autoMarkRead) {
      unawaited(_markReadIfViewing());
    }
  }

  Future<void> _markReadIfViewing() async {
    if (!widget.autoMarkRead || _conversationId <= 0) return;
    if (windowsTrayIsWindowInactive()) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    try {
      await _service.markConversationRead(_conversationId);
      if (!mounted) return;
      widget.onConversationRead?.call(_conversationId);
    } catch (_) {}
  }

  @override
  void dispose() {
    _realtimeSubscription?.cancel();
    _reloadDebounce?.cancel();
    _scroll.dispose();
    _service.close();
    super.dispose();
  }

  bool _nearLatest() {
    if (!_scroll.hasClients) return true;
    final pos = _scroll.position;
    return pos.maxScrollExtent - pos.pixels < 80;
  }

  void _scrollToLatest() {
    void jump() {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      jump();
      WidgetsBinding.instance.addPostFrameCallback((_) => jump());
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (mounted && !silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      if (kXrxsAssistantStaticPreview) {
        if (!mounted) return;
        final followLatest = !silent || _nearLatest();
        setState(() {
          _conversationId = widget.conversationHint.id;
          _messages = xrxsAssistantStaticPreviewMessages();
          _loading = false;
          _error = null;
        });
        if (followLatest) _scrollToLatest();
        return;
      }
      var id = widget.conversationHint.id;
      if (id <= 0) {
        id = (await _service.ensureXrxsAssistantSession()).id;
      }
      if (id <= 0) throw Exception('薪人薪事会话无效');
      _conversationId = id;
      unawaited(
        ConversationRealtimeHub.instance
            .of(widget.session)
            .ensureConversationSubscription(id),
      );
      final messages = await _service.fetchMessages(id);
      unawaited(_markReadIfViewing());
      if (!mounted) return;
      final followLatest = !silent || _nearLatest();
      setState(() => _messages = xrxsAssistantFeedMessages(messages));
      if (followLatest) _scrollToLatest();
    } catch (e) {
      if (mounted && !silent) setState(() => _error = '$e');
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  void _onRealtime(ConversationRealtimeEvent event) {
    if (_conversationId <= 0 || event.conversationId != _conversationId) return;
    // 自己 mark-read 会推 conversation_updated，不能再 mark-read/reload，否则死循环刷日志。
    if (event.type != 'message') return;
    _reloadDebounce?.cancel();
    _reloadDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) unawaited(_load(silent: true));
    });
  }

  Future<void> _confirmClearHistory() async {
    if (_clearing || _conversationId <= 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空记录？'),
        content: const Text('将清空薪人薪事的通知记录，仅对你不可见，不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.resolve(
                ctx,
                const Color(0xFFC44949),
              ),
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await _service.clearConversationHistory(_conversationId);
      if (!mounted) return;
      setState(() {
        _messages = const [];
        _error = null;
      });
      showDunesToast(context, '已清空记录');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          friendlyErrorText(e),
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _openCard(XrxsChatCard card) async {
    if (_opening) return;
    if (!card.canOpenDetail) {
      final openHome = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('无法直接打开审批'),
          content: const Text('这条消息没有可靠的审批详情信息，请前往薪人薪事的审批列表查看。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('打开薪人薪事'),
            ),
          ],
        ),
      );
      if (openHome == true && mounted) widget.onOpenHome();
      return;
    }
    final onOpenDetail = widget.onOpenDetail;
    if (onOpenDetail != null) {
      onOpenDetail(
        card.sid,
        card.roleHint,
        page: card.opensAttendanceConfirm ? 'attendance_confirm' : '',
        url: card.url,
        pcUrl: card.pcUrl,
      );
      return;
    }
    // 兜底：无宿主回调时 PC 外跳；APP 仍应尽量走 XR1 内嵌。
    setState(() => _opening = true);
    try {
      final preferPc =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.linux);
      if (!preferPc) {
        widget.onOpenHome();
        return;
      }
      final login = await _xrxs.fetchPcLoginUrl(
        sid: card.sid,
        role: card.roleHint,
        page: card.opensAttendanceConfirm ? 'attendance_confirm' : null,
        url: card.url,
        pcUrl: card.pcUrl,
      );
      if (!mounted) return;
      final opened = await _xrxs.openInSystemBrowser(login);
      if (!mounted) return;
      if (!opened) {
        showDunesToast(context, '无法打开系统浏览器', kind: DunesToastKind.error);
      }
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          friendlyErrorText(e),
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.imSurface,
        role: DunesColorRole.surface,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ChatConvHeader(
              title: '薪人薪事',
              subtitle: _loading
                  ? '加载中…'
                  : (kXrxsAssistantStaticPreview ? '静态预览' : '审批与考勤'),
              onBack: widget.onBack ?? () => Navigator.maybePop(context),
              showBackButton: widget.showBackButton,
              leadingAvatar: const XrxsAssistantAvatar(size: 45),
              actions: [
                IconButton(
                  tooltip: '清空记录',
                  onPressed:
                      (_clearing ||
                          _loading ||
                          _conversationId <= 0 ||
                          _messages.isEmpty)
                      ? null
                      : _confirmClearHistory,
                  icon: _clearing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline_rounded, size: 22),
                ),
              ],
            ),
            Expanded(child: AssistantFeedFrame(child: _buildBody())),
            AssistantDockBar(
              actions: [
                AssistantDockAction(
                  label: _opening ? '正在打开…' : '打开薪人薪事',
                  icon: Icons.open_in_new_rounded,
                  primary: true,
                  onTap: _opening ? () {} : widget.onOpenHome,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_opening) return const XrxsOpeningIndicator();
    if (_loading) return const DunesListSkeleton();
    if (_error != null) {
      return AssistantEmptyCard(
        icon: Icons.cloud_off_rounded,
        title: '薪人薪事通知加载失败',
        subtitle: _error!,
        accent: const Color(0xFFFF5B61),
        actionLabel: '重试',
        onAction: _load,
      );
    }
    if (_messages.isEmpty) {
      return const AssistantEmptyCard(
        icon: Icons.badge_rounded,
        title: '暂无审批与考勤通知',
        subtitle: '薪人薪事的审批提醒和考勤确认会第一时间推送到这里',
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        itemCount: _messages.length,
        itemBuilder: (context, index) {
          final message = _messages[index];
          final card = XrxsChatCard.fromPayload(message.payload);
          return ChatMessageRow(
            message: message,
            mine: false,
            showSenderMeta: true,
            readLabel: null,
            timeLabel: InboxFormat.formatTime(
              message.createdAt,
              withClock: true,
            ),
            avatar: const XrxsAssistantAvatar(size: 45),
            content: card == null
                ? ChatTextBubble(text: message.bodyText, mine: false)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.bodyText.trim().isNotEmpty) ...[
                        ChatTextBubble(text: message.bodyText, mine: false),
                        const SizedBox(height: 8),
                      ],
                      ChatXrxsCard(
                        card: card,
                        onTap: () => unawaited(_openCard(card)),
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class XrxsAssistantAvatar extends StatelessWidget {
  const XrxsAssistantAvatar({super.key, this.size = 45});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFF0F766E),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(size * .18),
      ),
      child: Icon(
        Icons.badge_outlined,
        color: DunesColors.resolve(context, Colors.white),
        size: size * .48,
      ),
    );
  }
}

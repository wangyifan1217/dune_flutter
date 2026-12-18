import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/platform/desktop_features.dart';
import '../../core/widgets/cached_network_image.dart';
import '../nova/nova_background_coordinator.dart';
import '../nova/nova_generating_storage.dart';
import '../nova/nova_inbox_preview.dart';
import '../nova/nova_web_storage.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../ai_summary/ai_summary_models.dart';
import '../ai_summary/ai_summary_service.dart';
import '../auth/auth_session.dart';
import '../compute_monitor/compute_monitor_page.dart';
import '../contacts/contact_models.dart';
import '../contacts/contact_service.dart';
import '../shell/dunes_main_tab_bar.dart';
import '../workbench/workbench_badge_notifier.dart';
import 'comm_unread_notifier.dart';
import 'desktop_unread_edits.dart';
import 'conversation_inbox_cache.dart';
import 'conversation_inbox_merge.dart';
import 'conversation_inbox_realtime.dart';
import 'conversation_mention_utils.dart';
import 'marked_unread_storage.dart';
import 'conversation_models.dart';
import 'conversation_realtime_dedup.dart';
import 'conversation_realtime_hub.dart';
import 'conversation_realtime_service.dart';
import 'conversation_service.dart';
import 'im_user_status.dart';
import 'inbox_conversation_file_drop.dart';
import 'inbox_format.dart';
import 'inbox_hidden_storage.dart';
import 'inbox_widgets.dart';
import 'notification_service.dart';
import '../chat/im_ui_kit.dart';
import '../desktop/windows_desktop_tray.dart';
import '../desktop/windows_tray_unread_items.dart';
import '../robots/robot_analyzing_coordinator.dart';
import '../robots/robot_catalog_cache.dart';
import '../shell/dunes_toast.dart';
import '../robots/robot_character.dart';
import '../robots/robot_markdown.dart';

class NativeConversationPage extends StatefulWidget {
  const NativeConversationPage({
    super.key,
    required this.session,
    required this.navigation,
    required this.commUnread,
    this.workbenchBadge,
    required this.onOpenPrivate,
    required this.onOpenGroup,
    required this.onOpenContacts,
    required this.onOpenNova,
    required this.onOpenNotifications,
    required this.onOpenNewChat,
    required this.onOpenAiSummary,
    this.onOpenDailyReport,
    this.onOpenFavorites,
    this.onOpenRobot,
    this.onOpenApprovalAssistant,
    this.onOpenTaskAssistant,
    this.onOpenKpiAssistant,
    this.onOpenDriveAssistant,
    this.onOpenXrxsAssistant,
    this.onOpenWeeklySummary,
    this.onOpenAdministrativeNotice,
    this.onOpenHrPerformance,
    this.onOpenReconciliationAssistant,
    this.onStartPrivateChat,
    this.onOpenGlobalSearch,
    this.onQuickMeeting,
    this.selectedConversationId,
    this.conversationReadSignal,
    this.notificationsReadSignal,
    this.memberSettingsSignal,
    this.conversationRemovedSignal,
    this.scrollToUnreadSignal,
    this.listVisible = true,
  });

  final AuthSession session;
  final DunesNavigationController navigation;
  final CommUnreadNotifier commUnread;
  final WorkbenchBadgeNotifier? workbenchBadge;
  final ValueChanged<NativeConversation> onOpenPrivate;
  final ValueChanged<NativeConversation> onOpenGroup;
  final VoidCallback onOpenContacts;
  final VoidCallback onOpenNova;

  /// 打开沙丘公告。`tab` 为 `notice` / `broadcast`。
  final ValueChanged<String> onOpenNotifications;
  final VoidCallback onOpenNewChat;
  final VoidCallback onOpenAiSummary;
  final VoidCallback? onOpenDailyReport;
  final VoidCallback? onOpenFavorites;

  /// 消息页左上角「快速开会」。
  final VoidCallback? onQuickMeeting;
  final ValueChanged<NativeConversation>? onOpenRobot;
  final ValueChanged<NativeConversation>? onOpenApprovalAssistant;
  final ValueChanged<NativeConversation>? onOpenTaskAssistant;
  final ValueChanged<NativeConversation>? onOpenKpiAssistant;
  final ValueChanged<NativeConversation>? onOpenDriveAssistant;
  final ValueChanged<NativeConversation>? onOpenXrxsAssistant;
  final ValueChanged<NativeConversation>? onOpenWeeklySummary;
  final ValueChanged<NativeConversation>? onOpenAdministrativeNotice;
  final ValueChanged<NativeConversation>? onOpenHrPerformance;
  final ValueChanged<NativeConversation>? onOpenReconciliationAssistant;

  /// 搜索命中尚无会话的联系人时，按 peerId 打开私聊（首条消息前不建会话）。
  final ValueChanged<int>? onStartPrivateChat;

  /// 点按搜索栏进入企微式全局搜索（Z4）。未传时仍走列表内筛选。
  final VoidCallback? onOpenGlobalSearch;

  /// 双栏布局中当前选中的会话，用于列表高亮。
  final int? selectedConversationId;

  /// Host 在 mark-read 成功后通知列表清零对应未读角标。
  final ConversationReadSignal? conversationReadSignal;

  /// Host 在系统通知列表完成已读后，通知会话列表同步清零通知角标。
  final NotificationsReadSignal? notificationsReadSignal;

  /// Host 在资料页切换置顶/免打扰后，立刻同步列表排序与角标。
  final ConversationMemberSettingsSignal? memberSettingsSignal;

  /// Host 在退出群聊等场景后，立刻从列表移除对应会话。
  final ConversationRemovedSignal? conversationRemovedSignal;

  /// 手机端 keep-alive 时：进会话隐藏列表为 false，返回后为 true，用于恢复滚动。
  final ValueListenable<int>? scrollToUnreadSignal;
  final bool listVisible;

  @override
  State<NativeConversationPage> createState() => _NativeConversationPageState();
}

/// Host → 会话列表：mark-read 成功后清零未读角标。
class ConversationReadSignal extends ChangeNotifier {
  int _conversationId = 0;

  int get conversationId => _conversationId;

  void notifyRead(int conversationId) {
    if (conversationId <= 0) return;
    _conversationId = conversationId;
    notifyListeners();
  }
}

/// Host → 会话列表：系统通知列表进入后完成已读，刷新通讯角标。
class NotificationsReadSignal extends ChangeNotifier {
  void notifyRead() => notifyListeners();
}

/// Host → 会话列表：同步成员级置顶 / 免打扰。
class ConversationMemberSettingsSignal extends ChangeNotifier {
  int _conversationId = 0;
  bool? _muted;
  bool? _pinned;

  int get conversationId => _conversationId;
  bool? get muted => _muted;
  bool? get pinned => _pinned;

  void notifySettings({
    required int conversationId,
    bool? muted,
    bool? pinned,
  }) {
    if (conversationId <= 0) return;
    if (muted == null && pinned == null) return;
    _conversationId = conversationId;
    _muted = muted;
    _pinned = pinned;
    notifyListeners();
  }
}

/// Host → 会话列表：退出群聊等后立刻移除会话行。
class ConversationRemovedSignal extends ChangeNotifier {
  int _conversationId = 0;

  int get conversationId => _conversationId;

  void notifyRemoved(int conversationId) {
    if (conversationId <= 0) return;
    _conversationId = conversationId;
    notifyListeners();
  }
}

class _InboxSection {
  const _InboxSection({
    required this.key,
    required this.label,
    required this.count,
    required this.timestamp,
    required this.pinned,
    required this.leading,
    required this.rows,
  });

  final String key;
  final String label;
  final int count;
  final int timestamp;
  final bool pinned;
  final Widget? leading;
  final List<Widget> rows;
}

class _NativeConversationPageState extends State<NativeConversationPage>
    with WidgetsBindingObserver {
  static const _yunshuName = '小饕';

  late final ConversationService _service;
  late final NotificationService _notificationService;
  late final AiSummaryService _aiSummaryService;
  late final ContactService _contactService;
  late final ConversationRealtimeService _realtime;
  final ConversationRealtimeDedup _realtimeDedup = ConversationRealtimeDedup();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();

  StreamSubscription<ConversationRealtimeEvent>? _rtSub;
  StreamSubscription<Set<int>>? _onlineSub;
  Timer? _rtRefreshDebounce;
  Timer? _searchDebounce;
  Timer? _novaInboxPollTimer;
  Timer? _scrollRestoreRetry;
  Timer? _inboxRetryTimer;
  int _inboxRetryCount = 0;

  bool _loading = true;
  bool _inboxPausedOffscreen = false;
  String? _error;
  List<NativeConversation> _items = const <NativeConversation>[];
  Set<int> _markedUnreadIds = <int>{};
  final _desktopUnreadEdits = DesktopUnreadEdits();
  AiSummaryItem? _aiSummaryPreview;
  int _aiSummaryUnread = 0;
  NativeNotificationSummary _notif = const NativeNotificationSummary(
    unreadCount: 0,
  );
  Set<int> _onlineUsers = <int>{};
  String _searchQuery = '';
  List<NativeContact> _contactHits = const <NativeContact>[];
  bool _contactSearching = false;
  int _contactSearchSeq = 0;
  Map<String, String> _novaStorage = const {};
  Map<String, InboxHiddenEntry> _hiddenConversations = const {};
  ImUserStatusValue _selfImStatus = ImUserStatusValue.online;
  ChatInboxFilter _activeFilter = ChatInboxFilter.all;
  final InboxSwipeGroupController _swipeGroup = InboxSwipeGroupController();

  // IM 通讯主页整体右滑进入小饕。
  double? _swipeStartX;
  double? _swipeStartY;
  int _swipeStartTime = 0;
  bool _swipeIsVertical = false;
  bool _swipeMovedLeft = false;

  void _handleSwipePointerDown(PointerDownEvent event) {
    _swipeStartX = event.position.dx;
    _swipeStartY = event.position.dy;
    _swipeStartTime = DateTime.now().millisecondsSinceEpoch;
    _swipeIsVertical = false;
    _swipeMovedLeft = false;
  }

  void _handleSwipePointerMove(PointerMoveEvent event) {
    if (_swipeStartX == null || _swipeStartY == null || _swipeIsVertical) {
      return;
    }
    final dx = event.position.dx - _swipeStartX!;
    final dy = event.position.dy - _swipeStartY!;
    if (dx < -16) _swipeMovedLeft = true;
    if (dy.abs() > 18 && dy.abs() > dx.abs() * 1.3) {
      _swipeIsVertical = true;
    }
  }

  void _handleSwipePointerUp(PointerUpEvent event) {
    if (_swipeStartX == null || _swipeStartY == null) return;
    final dx = event.position.dx - _swipeStartX!;
    final dy = event.position.dy - _swipeStartY!;
    final elapsed = DateTime.now().millisecondsSinceEpoch - _swipeStartTime;
    final wasVertical = _swipeIsVertical;
    final movedLeft = _swipeMovedLeft;
    final startedAtScreenEdge = _swipeStartX! <= 36;

    _swipeStartX = null;
    _swipeStartY = null;
    _swipeIsVertical = false;
    _swipeMovedLeft = false;

    if (isDesktopCommOnly || widget.session.isExternalUser) return;
    // 仅接受从屏幕左边缘开始、方向明确且没有先向左反向滑动的手势，
    // 避免列表卡片横滑操作结束后误进入小饕。
    if (!startedAtScreenEdge ||
        movedLeft ||
        dx < 90 ||
        dx.abs() <= dy.abs() * 1.5) {
      return;
    }
    if (inboxSwipeOpensNova(
      dx: dx,
      dy: dy,
      elapsedMs: elapsed,
      isVertical: wasVertical,
    )) {
      _openNovaConversation();
    }
  }

  void _handleSwipePointerCancel(PointerCancelEvent event) {
    _swipeStartX = null;
    _swipeStartY = null;
    _swipeIsVertical = false;
    _swipeMovedLeft = false;
  }

  @override
  void initState() {
    super.initState();
    _service = ConversationService(session: widget.session);
    unawaited(_loadMarkedUnread());
    _notificationService = NotificationService(session: widget.session);
    _aiSummaryService = AiSummaryService(session: widget.session);
    _contactService = ContactService(session: widget.session);
    _realtime = ConversationRealtimeHub.instance.of(widget.session);
    WidgetsBinding.instance.addObserver(this);
    _listScrollController.addListener(_onListScroll);
    userAvatarRefresh.addListener(_onSelfAvatarUpdated);
    widget.conversationReadSignal?.addListener(_onConversationReadSignal);
    widget.notificationsReadSignal?.addListener(_onNotificationsReadSignal);
    widget.memberSettingsSignal?.addListener(_onMemberSettingsSignal);
    widget.conversationRemovedSignal?.addListener(_onConversationRemovedSignal);
    widget.scrollToUnreadSignal?.addListener(_onCommTabRetap);
    final cached = ConversationInboxCache.instance.peek(widget.session.userId);
    if (cached != null) {
      _items = cached.conversations;
      _notif = cached.notif;
      _novaStorage = cached.novaStorage;
      _aiSummaryPreview = cached.aiSummaryPreview;
      _aiSummaryUnread = cached.aiSummaryUnread;
      _loading = false;
      unawaited(_load(silent: true));
    } else {
      unawaited(_load());
    }
    _bootRealtime();
    unawaited(_preloadRobotCatalog());
    unawaited(_loadSelfImStatus());
    NovaBackgroundCoordinator.instance.addListener(_onNovaBackgroundUpdate);
    RobotAnalyzingCoordinator.instance.bindSession(widget.session);
    RobotAnalyzingCoordinator.instance.addListener(_onRobotAnalyzingUpdate);
    if (widget.listVisible) {
      _scheduleScrollRestore();
    }
  }

  void _persistScrollNow() {
    if (!_listScrollController.hasClients) return;
    ConversationInboxCache.instance.saveScrollOffset(
      userId: widget.session.userId,
      offset: _listScrollController.offset,
    );
  }

  void _onCommTabRetap() {
    if (!mounted || !_listScrollController.hasClients) return;
    final pos = _listScrollController.position;
    final max = pos.maxScrollExtent;
    if (max <= 0) return;

    // 基于当前可见会话列表循环定位下一条未读会话；无未读或已在唯一未读处时平滑回顶。
    final visible = _items.where(_matchesActiveFilter).toList(growable: false);
    final unreadIndices = <int>[];
    for (var i = 0; i < visible.length; i++) {
      if (_isConvUnreadForFilter(visible[i])) unreadIndices.add(i);
    }
    const estimatedRowHeight = 72.0;
    double target = 0.0;
    if (unreadIndices.isNotEmpty) {
      final currentRow = (pos.pixels / estimatedRowHeight).floor();
      final nextIdx = unreadIndices.firstWhere(
        (idx) => idx > currentRow,
        orElse: () => unreadIndices.first,
      );
      final candidate = (nextIdx * estimatedRowHeight).clamp(0.0, max);
      target = (pos.pixels - candidate).abs() < 8 ? 0.0 : candidate;
    }
    if ((pos.pixels - target).abs() < 4) return;
    HapticFeedback.selectionClick();
    unawaited(
      _listScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onListScroll() {
    // 隐藏期间不写入，避免异常布局把 0 偏移覆盖掉真实位置。
    if (!widget.listVisible) return;
    if (windowsTrayIsWindowInactive()) return;
    if (!_listScrollController.hasClients) return;
    // 最小化时视口坍缩也会把 offset 打成 0。
    if (_listScrollController.position.viewportDimension <= 80) return;
    _persistScrollNow();
  }

  void _scheduleScrollRestore() {
    _scrollRestoreRetry?.cancel();
    void attempt() {
      if (!mounted || !widget.listVisible) return;
      _applySavedScroll();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
    // 覆盖「返回后静默刷新 / 布局完成」竞态，连续多帧回写偏移。
    _scrollRestoreRetry = Timer.periodic(const Duration(milliseconds: 48), (t) {
      if (!mounted || !widget.listVisible || t.tick > 12) {
        t.cancel();
        return;
      }
      attempt();
    });
  }

  void _applySavedScroll() {
    if (!mounted || !widget.listVisible) return;
    final target = ConversationInboxCache.instance.peekScrollOffset(
      widget.session.userId,
    );
    if (target <= 0 || !_listScrollController.hasClients) return;
    final max = _listScrollController.position.maxScrollExtent;
    final next = target.clamp(0.0, max);
    if ((_listScrollController.offset - next).abs() < 0.5) return;
    _listScrollController.jumpTo(next);
  }

  VoidCallback _openWithScrollPersist(VoidCallback open) {
    return () {
      _persistScrollNow();
      open();
    };
  }

  Future<void> _preloadRobotCatalog() async {
    try {
      await RobotCatalogCache.instance.refresh(widget.session);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant NativeConversationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationReadSignal != widget.conversationReadSignal) {
      oldWidget.conversationReadSignal?.removeListener(
        _onConversationReadSignal,
      );
      widget.conversationReadSignal?.addListener(_onConversationReadSignal);
    }
    if (oldWidget.notificationsReadSignal != widget.notificationsReadSignal) {
      oldWidget.notificationsReadSignal?.removeListener(
        _onNotificationsReadSignal,
      );
      widget.notificationsReadSignal?.addListener(_onNotificationsReadSignal);
    }
    if (oldWidget.memberSettingsSignal != widget.memberSettingsSignal) {
      oldWidget.memberSettingsSignal?.removeListener(_onMemberSettingsSignal);
      widget.memberSettingsSignal?.addListener(_onMemberSettingsSignal);
    }
    if (oldWidget.conversationRemovedSignal !=
        widget.conversationRemovedSignal) {
      oldWidget.conversationRemovedSignal?.removeListener(
        _onConversationRemovedSignal,
      );
      widget.conversationRemovedSignal?.addListener(
        _onConversationRemovedSignal,
      );
    }
    if (oldWidget.scrollToUnreadSignal != widget.scrollToUnreadSignal) {
      oldWidget.scrollToUnreadSignal?.removeListener(_onCommTabRetap);
      widget.scrollToUnreadSignal?.addListener(_onCommTabRetap);
    }
    final selected = widget.selectedConversationId ?? 0;
    final prev = oldWidget.selectedConversationId ?? 0;
    if (selected > 0 && selected != prev) {
      // 行政通知未确认前保留未读；确认后由 onAcknowledged / readSignal 再清。
      final idx = _items.indexWhere((c) => c.id == selected);
      final keepUnread = idx >= 0 && _items[idx].isAdministrativeNotice;
      if (!keepUnread) {
        _clearUnreadLocally(selected);
      }
    }
    // 从会话页返回：列表重新可见时强制恢复滚动（并扛住随后的静默刷新）。
    if (!oldWidget.listVisible && widget.listVisible) {
      _scheduleScrollRestore();
    } else if (oldWidget.listVisible && !widget.listVisible) {
      _persistScrollNow();
      _scrollRestoreRetry?.cancel();
    }
  }

  void _onConversationReadSignal() {
    final id = widget.conversationReadSignal?.conversationId ?? 0;
    // A late automatic read response must not erase a reminder just set by
    // the user on the currently open desktop conversation.
    final current = _items.where((item) => item.id == id).firstOrNull;
    if (isDesktopCommOnly &&
        widget.selectedConversationId == id &&
        current != null &&
        !current.isAdministrativeNotice &&
        _desktopUnreadEdits.isManualReminder(id)) {
      return;
    }
    if (id > 0) _clearUnreadLocally(id);
  }

  void _onNotificationsReadSignal() {
    if (!mounted || _notif.unreadCount <= 0) return;
    setState(() {
      _notif = NativeNotificationSummary(
        unreadCount: 0,
        latest: _notif.latest,
        aiSummaryUnreadCount: _notif.aiSummaryUnreadCount,
      );
    });
    ConversationInboxCache.instance.put(
      userId: widget.session.userId,
      conversations: _items,
      notif: _notif,
      novaStorage: _novaStorage,
      aiSummaryPreview: _aiSummaryPreview,
      aiSummaryUnread: _aiSummaryUnread,
    );
    _updateCommBadge(_items, 0);
  }

  void _onMemberSettingsSignal() {
    final signal = widget.memberSettingsSignal;
    if (signal == null || !mounted) return;
    final id = signal.conversationId;
    if (id <= 0) return;
    final idx = _items.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    final old = _items[idx];
    final nextMuted = signal.muted ?? old.muted;
    final nextPinned = signal.pinned ?? old.pinned;
    if (nextMuted == old.muted && nextPinned == old.pinned) return;
    setState(() {
      final copy = _items.toList(growable: true);
      copy[idx] = ConversationInboxRealtime.copyConversation(
        old,
        muted: nextMuted,
        pinned: nextPinned,
      );
      copy.sort((a, b) {
        final ap = a.pinned ? 1 : 0;
        final bp = b.pinned ? 1 : 0;
        if (ap != bp) return bp.compareTo(ap);
        return b.sortTimestamp.compareTo(a.sortTimestamp);
      });
      _items = copy;
    });
    _updateCommBadge(_items, _notif.unreadCount);
  }

  void _onConversationRemovedSignal() {
    final id = widget.conversationRemovedSignal?.conversationId ?? 0;
    if (id <= 0 || !mounted) return;
    unawaited(_removeConversationLocally(id));
  }

  Future<void> _removeConversationLocally(int conversationId) async {
    if (conversationId <= 0 || !mounted) return;
    _hiddenConversations = await InboxHiddenStorage.load();
    if (!mounted) return;
    final next = _items
        .where((c) => c.id != conversationId)
        .toList(growable: false);
    if (next.length == _items.length) {
      // 列表暂无该项时仍刷新隐藏集，避免后续静默拉取又露出来。
      return;
    }
    setState(() => _items = next);
    ConversationInboxCache.instance.put(
      userId: widget.session.userId,
      conversations: _items,
      notif: _notif,
      novaStorage: _novaStorage,
      aiSummaryPreview: _aiSummaryPreview,
      aiSummaryUnread: _aiSummaryUnread,
    );
    _updateCommBadge(_items, _notif.unreadCount);
  }

  Future<void> _loadMarkedUnread() async {
    final ids = await MarkedUnreadStorage.load(widget.session.userId);
    if (!mounted || ids.isEmpty) return;
    setState(() => _markedUnreadIds = ids);
  }

  void _rememberMarkedUnread(int conversationId, bool marked) {
    if (conversationId <= 0) return;
    final next = Set<int>.of(_markedUnreadIds);
    if (marked) {
      next.add(conversationId);
    } else {
      next.remove(conversationId);
    }
    _markedUnreadIds = next;
    unawaited(MarkedUnreadStorage.save(widget.session.userId, next));
  }

  void _forgetMarkedUnread(int conversationId) {
    if (!_markedUnreadIds.contains(conversationId)) return;
    _rememberMarkedUnread(conversationId, false);
  }

  void _reconcileMarkedUnread(List<NativeConversation> items) {
    final next = Set<int>.of(_markedUnreadIds);
    var changed = false;
    for (final item in items) {
      if (item.markedUnread == null) continue;
      if (item.markedUnread!) {
        changed |= next.add(item.id);
      } else {
        changed |= next.remove(item.id);
      }
    }
    if (!changed) return;
    _markedUnreadIds = next;
    unawaited(MarkedUnreadStorage.save(widget.session.userId, next));
  }

  bool _showsMarkedUnreadDot(NativeConversation conversation) {
    if (conversation.markedUnread == false) return false;
    if (conversation.markedUnread == true) return true;
    return _markedUnreadIds.contains(conversation.id);
  }

  Future<void> _setMarkedUnread(
    NativeConversation conversation,
    bool marked,
  ) async {
    if (conversation.id <= 0) return;
    final edit = isDesktopCommOnly
        ? _desktopUnreadEdits.record(conversation.id, marked, pending: true)
        : 0;
    _rememberMarkedUnread(conversation.id, marked);
    if (!mounted) return;
    setState(() {
      _items = [
        for (final item in _items)
          if (item.id == conversation.id)
            ConversationInboxRealtime.copyConversation(
              item,
              updateMarkedUnread: true,
              markedUnread: marked,
            )
          else
            item,
      ];
    });
    try {
      await _service.patchMySettings(conversation.id, markedUnread: marked);
      if (isDesktopCommOnly) {
        _desktopUnreadEdits.finish(conversation.id, edit, synced: true);
      }
    } catch (_) {
      if (isDesktopCommOnly) {
        _desktopUnreadEdits.finish(conversation.id, edit, synced: false);
      }
      // 旧服务端不认这个字段时，本机记录仍然生效。
    }
  }

  Future<void> _onInboxUnreadAction(
    NativeConversation conversation, {
    bool? markAsUnread,
  }) async {
    final mark =
        markAsUnread ??
        (conversation.unreadCount <= 0 && !_showsMarkedUnreadDot(conversation));
    if (mark) {
      await _setMarkedUnread(conversation, true);
      return;
    }
    await _setMarkedUnread(conversation, false);
    if (conversation.unreadCount > 0) {
      try {
        await _service.markConversationRead(conversation.id);
      } catch (_) {}
      _clearUnreadLocally(conversation.id);
    }
  }

  Future<void> _toggleConversationPinned(NativeConversation conversation) async {
    if (conversation.id <= 0) return;
    final nextPinned = !conversation.pinned;
    final idx = _items.indexWhere((c) => c.id == conversation.id);
    if (idx < 0) return;
    final previous = _items[idx];
    setState(() {
      final copy = _items.toList(growable: true);
      copy[idx] = ConversationInboxRealtime.copyConversation(
        previous,
        pinned: nextPinned,
      );
      _items = _sorted(copy);
    });
    ConversationInboxCache.instance.put(
      userId: widget.session.userId,
      conversations: _items,
      notif: _notif,
      novaStorage: _novaStorage,
      aiSummaryPreview: _aiSummaryPreview,
      aiSummaryUnread: _aiSummaryUnread,
    );
    try {
      await _service.patchMySettings(conversation.id, pinned: nextPinned);
    } catch (_) {
      if (!mounted) return;
      final revertIdx = _items.indexWhere((c) => c.id == conversation.id);
      if (revertIdx >= 0) {
        setState(() {
          final copy = _items.toList(growable: true);
          copy[revertIdx] = previous;
          _items = _sorted(copy);
        });
      }
      showDunesToast(context, '置顶设置失败，请稍后重试');
    }
  }

  Future<void> _toggleConversationMuted(NativeConversation conversation) async {
    if (conversation.id <= 0) return;
    final nextMuted = !conversation.muted;
    final idx = _items.indexWhere((c) => c.id == conversation.id);
    if (idx < 0) return;
    final previous = _items[idx];
    setState(() {
      final copy = _items.toList(growable: true);
      copy[idx] = ConversationInboxRealtime.copyConversation(
        previous,
        muted: nextMuted,
      );
      _items = copy;
    });
    ConversationInboxCache.instance.put(
      userId: widget.session.userId,
      conversations: _items,
      notif: _notif,
      novaStorage: _novaStorage,
      aiSummaryPreview: _aiSummaryPreview,
      aiSummaryUnread: _aiSummaryUnread,
    );
    _updateCommBadge(_items, _notif.unreadCount);
    try {
      await _service.patchMySettings(conversation.id, muted: nextMuted);
    } catch (_) {
      if (!mounted) return;
      final revertIdx = _items.indexWhere((c) => c.id == conversation.id);
      if (revertIdx >= 0) {
        setState(() {
          final copy = _items.toList(growable: true);
          copy[revertIdx] = previous;
          _items = copy;
        });
        _updateCommBadge(_items, _notif.unreadCount);
      }
      showDunesToast(context, '免打扰设置失败，请稍后重试');
    }
  }

  Future<void> _showMobileInboxActionSheet(
    NativeConversation conversation, {
    required String title,
    required bool allowDelete,
  }) async {
    _swipeGroup.closeAll();
    HapticFeedback.mediumImpact();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF232234) : Colors.white;
    final divider = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final canPin = conversation.id > 0 && !conversation.isWorkgroupApproval;
    final canEdit = conversation.id > 0;
    final isUnread =
        conversation.unreadCount > 0 || _showsMarkedUnreadDot(conversation);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(sheetCtx, DunesColors.text3),
                    context: sheetCtx,
                  ),
                ),
              ),
              Divider(height: 1, thickness: 0.8, color: divider),
              if (canPin) ...[
                ListTile(
                  leading: Icon(
                    conversation.pinned
                        ? Icons.push_pin_outlined
                        : Icons.push_pin_rounded,
                    size: 20,
                    color: DunesColors.resolve(
                      sheetCtx,
                      DunesColors.brandPurple,
                    ),
                  ),
                  title: Text(conversation.pinned ? '取消置顶' : '置顶会话'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_toggleConversationPinned(conversation));
                  },
                ),
                Divider(height: 1, thickness: 0.8, color: divider),
              ],
              if (canEdit) ...[
                ListTile(
                  leading: Icon(
                    isUnread
                        ? Icons.mark_chat_read_outlined
                        : Icons.mark_chat_unread_outlined,
                    size: 20,
                    color: DunesColors.resolve(
                      sheetCtx,
                      DunesColors.brandPurple,
                    ),
                  ),
                  title: Text(isUnread ? '标为已读' : '标为未读'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_onInboxUnreadAction(conversation));
                  },
                ),
                Divider(height: 1, thickness: 0.8, color: divider),
                ListTile(
                  leading: Icon(
                    conversation.muted
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    size: 20,
                    color: DunesColors.resolve(sheetCtx, DunesColors.text2),
                  ),
                  title: Text(conversation.muted ? '开启消息提醒' : '消息免打扰'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_toggleConversationMuted(conversation));
                  },
                ),
              ],
              if (allowDelete) ...[
                Divider(height: 1, thickness: 0.8, color: divider),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: DunesColors.resolve(sheetCtx, DunesColors.coral),
                  ),
                  title: Text(
                    '隐藏会话',
                    style: TextStyle(
                      color: DunesColors.resolve(sheetCtx, DunesColors.coral),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_hideConversation(conversation));
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showInboxUnreadMenu(
    Offset position,
    NativeConversation conversation,
  ) async {
    final mark =
        conversation.unreadCount <= 0 && !_showsMarkedUnreadDot(conversation);
    final selected = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem<bool>(value: true, child: Text(mark ? '标为未读' : '标为已读')),
      ],
    );
    if (selected != true || !mounted) return;
    final current = _items
        .where((item) => item.id == conversation.id)
        .firstOrNull;
    if (current != null) {
      await _onInboxUnreadAction(current, markAsUnread: mark);
    }
  }

  void _clearUnreadLocally(int conversationId) {
    if (conversationId <= 0 || !mounted) return;
    final idx = _items.indexWhere((c) => c.id == conversationId);
    if (idx < 0) return;
    final old = _items[idx];
    final hadMark = _showsMarkedUnreadDot(old);
    if (old.unreadCount <= 0 &&
        !old.hasUnreadMention &&
        !old.hasUnreadAtAll &&
        !hadMark) {
      return;
    }
    if (isDesktopCommOnly) _desktopUnreadEdits.record(conversationId, false);
    _forgetMarkedUnread(conversationId);
    setState(() {
      final copy = _items.toList(growable: true);
      copy[idx] = ConversationInboxRealtime.copyConversation(
        old,
        unreadCount: 0,
        hasUnreadMention: false,
        hasUnreadAtAll: false,
        updateMarkedUnread: true,
        markedUnread: false,
      );
      _items = copy;
    });
    widget.commUnread.clearMutedMention(conversationId);
    _updateCommBadge(_items, _notif.unreadCount);
  }

  void _onSelfAvatarUpdated() {
    if (!mounted || _loading) return;
    final snap = userAvatarRefresh.snapshotFor(widget.session.userId);
    if (snap == null) return;
    setState(() {
      _items = applySelfAvatarToConversations(_items, snap);
    });
    unawaited(_load(silent: true, skipAvatarMerge: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final desktopVisible =
        isDesktopCommOnly && !windowsTrayIsWindowObscured();
    if (state == AppLifecycleState.inactive && desktopVisible) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _inboxPausedOffscreen = true;
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    if (isDesktopCommOnly && !_inboxPausedOffscreen) return;
    _inboxPausedOffscreen = false;
    // 从后台（含点击推送通知）回到前台时，重连实时通道并刷新未读，
    // 避免会话列表未读条数图标停留在旧状态。
    unawaited(_realtime.connect());
    if (widget.listVisible) {
      _scheduleScrollRestore();
    }
    if (mounted && !_loading) {
      _load(silent: true);
    }
  }

  void _onNovaBackgroundUpdate() {
    if (!mounted || _loading) return;
    _load(silent: true);
  }

  void _onRobotAnalyzingUpdate() {
    if (!mounted || _loading) return;
    setState(() {});
  }

  @override
  void dispose() {
    if (_listScrollController.hasClients) {
      ConversationInboxCache.instance.saveScrollOffset(
        userId: widget.session.userId,
        offset: _listScrollController.offset,
      );
    }
    WidgetsBinding.instance.removeObserver(this);
    userAvatarRefresh.removeListener(_onSelfAvatarUpdated);
    widget.conversationReadSignal?.removeListener(_onConversationReadSignal);
    widget.notificationsReadSignal?.removeListener(_onNotificationsReadSignal);
    widget.memberSettingsSignal?.removeListener(_onMemberSettingsSignal);
    widget.conversationRemovedSignal?.removeListener(
      _onConversationRemovedSignal,
    );
    NovaBackgroundCoordinator.instance.removeListener(_onNovaBackgroundUpdate);
    RobotAnalyzingCoordinator.instance.removeListener(_onRobotAnalyzingUpdate);
    _scrollRestoreRetry?.cancel();
    _inboxRetryTimer?.cancel();
    _rtRefreshDebounce?.cancel();
    _searchDebounce?.cancel();
    _novaInboxPollTimer?.cancel();
    _rtSub?.cancel();
    _onlineSub?.cancel();
    _listScrollController.removeListener(_onListScroll);
    widget.scrollToUnreadSignal?.removeListener(_onCommTabRetap);
    _listScrollController.dispose();
    _searchController.dispose();
    _swipeGroup.dispose();
    super.dispose();
  }

  Future<void> _bootRealtime() async {
    try {
      await _realtime.connect();
      _onlineSub = _realtime.trackOnlineUsers((ids) {
        if (!mounted) return;
        setState(() => _onlineUsers = ids);
      });
      _rtSub = _realtime.events.listen((event) {
        if (event.type == 'ai_summary_updated') {
          _onAiSummaryRealtime(event);
          return;
        }
        const liveEvents = <String>{
          'message',
          'system_flow',
          'conversation_updated',
          'read',
          'message_recalled',
          'message_updated',
          'message_deleted',
        };
        if (!liveEvents.contains(event.type)) return;
        _onInboxRealtimeEvent(event);
      });
    } catch (_) {
      // Realtime is best-effort.
    }
  }

  bool get _isViewingAiSummary {
    final screen = widget.navigation.currentScreen;
    return screen == 'AS1' || screen == 'AS2' || screen == 'AS3';
  }

  bool get _isViewingApprovalAssistant =>
      widget.navigation.currentScreen == 'AA1';

  void _onAiSummaryRealtime(ConversationRealtimeEvent event) {
    final update = AiSummaryRealtimeUpdate.fromPayload(event.raw);
    if (!mounted) return;
    final terminal = update.status == 'SUCCESS' || update.status == 'FAILED';
    // 仅终态更新通讯列表预览；未读由服务端 read_at 统计。
    if (terminal) {
      setState(() {
        if (update.id > 0) {
          final prev = _aiSummaryPreview;
          _aiSummaryPreview = AiSummaryItem(
            id: update.id,
            theme: update.theme.isNotEmpty
                ? update.theme
                : (prev?.theme ?? '智能总结'),
            template: prev?.template ?? 'custom',
            conversationIds: prev?.conversationIds ?? const <int>[],
            memberUserIds: prev?.memberUserIds ?? const <int>[],
            memberCount: prev?.memberCount ?? 0,
            from: prev?.from,
            to: prev?.to,
            status: update.status,
            summaryPreview:
                update.preview ?? update.body ?? prev?.summaryPreview,
            createdAt: DateTime.now(),
            finishedAt: DateTime.now(),
            initiator:
                prev?.initiator ??
                const AiSummaryInitiator(userId: 0, displayName: ''),
          );
        }
      });
      unawaited(_syncAiSummaryUnreadFromServer());
    }
    unawaited(_refreshAiSummaryPreview());
  }

  Future<void> _syncAiSummaryUnreadFromServer() async {
    if (widget.session.isExternalUser) return;
    try {
      final unread = await _aiSummaryService.fetchUnreadCount();
      if (!mounted) return;
      setState(() => _aiSummaryUnread = unread);
      _updateCommBadge(_items, _notif.unreadCount);
    } catch (_) {
      if (mounted) _updateCommBadge(_items, _notif.unreadCount);
    }
  }

  Future<void> _openAiSummaryHub() async {
    widget.onOpenAiSummary();
  }

  Future<AiSummaryItem?> _safeFetchAiSummaryPreview() async {
    try {
      return await _aiSummaryService.fetchLatestPreview();
    } catch (_) {
      return null;
    }
  }

  Future<NativeNotificationSummary> _safeFetchNotif() async {
    try {
      return await _notificationService.fetchSummary();
    } catch (e) {
      debugPrint('[inbox] notification summary failed: $e');
      return const NativeNotificationSummary(unreadCount: 0);
    }
  }

  Future<int> _safeFetchAiUnread() async {
    try {
      return await _aiSummaryService.fetchUnreadCount();
    } catch (e) {
      debugPrint('[inbox] ai unread failed: $e');
      return 0;
    }
  }

  Future<Map<String, InboxHiddenEntry>> _safeLoadHidden() async {
    try {
      return await InboxHiddenStorage.load();
    } catch (e) {
      debugPrint('[inbox] hidden storage failed: $e');
      return <String, InboxHiddenEntry>{};
    }
  }

  void _scheduleInboxRetry() {
    if (!mounted || _items.isNotEmpty || _inboxRetryCount >= 2) return;
    _inboxRetryCount += 1;
    _inboxRetryTimer?.cancel();
    _inboxRetryTimer = Timer(
      Duration(milliseconds: 900 * _inboxRetryCount),
      () {
        if (!mounted || _items.isNotEmpty) return;
        unawaited(_load());
      },
    );
  }

  Future<void> _refreshAiSummaryPreview() async {
    if (widget.session.isExternalUser) return;
    final latest = await _safeFetchAiSummaryPreview();
    if (!mounted) return;
    setState(() => _aiSummaryPreview = latest);
  }

  Future<void> _loadSelfImStatus() async {
    try {
      final status = await _service.fetchImStatus();
      if (!mounted) return;
      if (status != _selfImStatus) {
        setState(() => _selfImStatus = status);
      }
    } catch (_) {}
  }

  Future<void> _setSelfImStatus(ImUserStatusValue status) async {
    if (status == _selfImStatus) return;
    final prev = _selfImStatus;
    setState(() => _selfImStatus = status);
    try {
      final saved = await _service.putImStatus(status);
      if (!mounted) return;
      if (saved != _selfImStatus) {
        setState(() => _selfImStatus = saved);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _selfImStatus = prev);
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '状态更新失败'),
        kind: DunesToastKind.error,
      );
    }
  }

  void _applyImStatusEvent(ConversationRealtimeEvent event) {
    final userId = (event.raw['userId'] as num?)?.toInt() ?? 0;
    final status = ImUserStatusCatalog.parse(
      status: event.raw['status']?.toString(),
      text: event.raw['text']?.toString(),
      icon: event.raw['icon']?.toString(),
      color: event.raw['color']?.toString(),
    );
    if (userId <= 0 || !mounted) return;
    if (userId == widget.session.userId) {
      if (status != _selfImStatus) {
        setState(() => _selfImStatus = status);
      }
      return;
    }
    var changed = false;
    final next = <NativeConversation>[];
    for (final item in _items) {
      if (item.isPrivate &&
          !item.isSelfMemo &&
          (item.peerUserId ?? 0) == userId &&
          (item.peerImStatus != status.key ||
              item.peerImStatusText != status.text ||
              item.peerImStatusIcon != status.icon ||
              item.peerImStatusColor != status.color)) {
        changed = true;
        next.add(
          ConversationInboxRealtime.copyConversation(
            item,
            peerImStatus: status.key,
            peerImStatusText: status.text,
            peerImStatusIcon: status.icon,
            peerImStatusColor: status.color,
          ),
        );
      } else {
        next.add(item);
      }
    }
    if (changed) {
      setState(() => _items = next);
      ConversationInboxCache.instance.put(
        userId: widget.session.userId,
        conversations: _items,
        notif: _notif,
        novaStorage: _novaStorage,
        aiSummaryPreview: _aiSummaryPreview,
        aiSummaryUnread: _aiSummaryUnread,
      );
    }
  }

  void _onInboxRealtimeEvent(ConversationRealtimeEvent event) {
    if (event.type == 'im_status') {
      _applyImStatusEvent(event);
      return;
    }
    final like = ConversationInboxRealtime.fromEvent(event);
    final convId = like.conversationId ?? 0;

    if (convId > 0 &&
        shouldUnhideFromRealtimeEvent(
          like,
          _hiddenConversations,
          widget.session.userId,
        )) {
      unawaited(_unhideConversation(convId));
      _scheduleRealtimeRefresh();
      return;
    }

    if (convId > 0 && isConversationHidden(_hiddenConversations, convId)) {
      return;
    }

    if (!_realtimeDedup.consume(event)) {
      return;
    }

    if (event.type == 'read') {
      final userId = (like.raw['userId'] as num?)?.toInt() ?? 0;
      if (userId == widget.session.userId && convId > 0) {
        widget.commUnread.clearMutedMention(convId);
        _forgetMarkedUnread(convId);
      }
    }

    if (ConversationInboxRealtime.needsFullRefresh(like, _items)) {
      _scheduleRealtimeRefresh();
      return;
    }

    if (!mounted || _loading) return;
    final mentionHit = ConversationMentionUtils.eventMentionsMe(
      event: like,
      selfUserId: widget.session.userId,
      selfDisplayName: widget.session.displayName,
    );
    NativeConversation? conv;
    for (final item in _items) {
      if (item.id == convId) {
        conv = item;
        break;
      }
    }
    final isMutedGroup = conv != null && CommUnreadNotifier.isMutedGroup(conv);
    setState(() {
      _items = ConversationInboxRealtime.applyEvent(
        items: _items,
        event: like,
        selfUserId: widget.session.userId,
        selfDisplayName: widget.session.displayName,
        activeOnChatScreen:
            (widget.selectedConversationId ?? 0) > 0 &&
            widget.selectedConversationId == convId,
      );
    });
    if (mentionHit && isMutedGroup && convId > 0) {
      widget.commUnread.recordMutedMention(convId);
    }
    _updateCommBadge(_items, _notif.unreadCount);
  }

  Future<void> _unhideConversation(int conversationId) async {
    await InboxHiddenStorage.unhide(conversationId);
    _hiddenConversations = await InboxHiddenStorage.load();
  }

  Future<void> _hideConversation(NativeConversation conv) async {
    await InboxHiddenStorage.hide(conv.id);
    _hiddenConversations = await InboxHiddenStorage.load();
    if (!mounted) return;
    setState(() {
      _items = _items.where((c) => c.id != conv.id).toList(growable: false);
    });
    ConversationInboxCache.instance.put(
      userId: widget.session.userId,
      conversations: _items,
      notif: _notif,
      novaStorage: _novaStorage,
      aiSummaryPreview: _aiSummaryPreview,
      aiSummaryUnread: _aiSummaryUnread,
    );
    _updateCommBadge(_items, _notif.unreadCount);
  }

  void _scheduleRealtimeRefresh() {
    if (!mounted) return;
    _rtRefreshDebounce?.cancel();
    _rtRefreshDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _loading) return;
      _load(silent: true);
    });
  }

  Future<void> _load({
    bool silent = false,
    bool skipAvatarMerge = false,
  }) async {
    // 已有列表时不再整页转圈（下拉刷新用 RefreshIndicator，切 Tab 用静默刷新）。
    if (!silent && _items.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (!silent) {
      setState(() => _error = null);
    }
    final unreadRefreshRevision = _desktopUnreadEdits.revision;
    try {
      var hidden = await _safeLoadHidden();
      final results = await Future.wait(<Future<Object?>>[
        _service.fetchConversations(),
        _safeFetchNotif(),
        NovaWebStorage.load(widget.session.userId),
        if (!widget.session.isExternalUser) _safeFetchAiSummaryPreview(),
        if (!widget.session.isExternalUser) _safeFetchAiUnread(),
      ]);
      final fetched = results[0] as List<NativeConversation>;
      // 退群后本地软隐藏：若服务端又把会话拉回 inbox，说明已重新入群，应取消隐藏。
      try {
        hidden = await unhideSoftHiddenPresentInInbox(fetched.map((c) => c.id));
      } catch (e) {
        debugPrint('[inbox] unhide failed: $e');
      }
      var rows = fetched
          .where(
            (c) => c.isListedInInbox && !isConversationHidden(hidden, c.id),
          )
          .toList(growable: true);
      // 内部用户确保审批助手会话存在，并入列表按 updatedAt 排序（不硬置顶）。
      if (!widget.session.isExternalUser &&
          widget.onOpenApprovalAssistant != null &&
          !rows.any((c) => c.isApprovalAssistant)) {
        try {
          final ensured = await _service.ensureApprovalAssistantSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (_) {
          // 后端未就绪时不影响其它会话列表。
        }
      }
      if (!widget.session.isExternalUser &&
          widget.onOpenTaskAssistant != null &&
          !rows.any((c) => c.isTaskAssistant)) {
        try {
          final ensured = await _service.ensureTaskAssistantSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (e) {
          // 后端未就绪时仍展示入口，点击时再尝试同步。
          debugPrint('[task-assistant] ensure failed: $e');
          rows = <NativeConversation>[
            ...rows,
            NativeConversation(
              id: 0,
              kind: 'TASK_ASSISTANT',
              title: '任务助手',
              unreadCount: 0,
              preview: '子任务分配 · 进度跟进',
              updatedAt: DateTime.now(),
            ),
          ];
        }
      }
      if (!widget.session.isExternalUser &&
          widget.onOpenKpiAssistant != null &&
          !rows.any((c) => c.isKpiAssistant)) {
        try {
          final ensured = await _service.ensureKpiAssistantSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (e) {
          debugPrint('[kpi-assistant] ensure failed: $e');
          rows = <NativeConversation>[
            ...rows,
            NativeConversation(
              id: 0,
              kind: 'KPI_ASSISTANT',
              title: '绩效助手',
              unreadCount: 0,
              preview: '写分后请确认已知悉',
              updatedAt: DateTime.now(),
            ),
          ];
        }
      }
      if (!rows.any((c) => c.isSelfMemo)) {
        try {
          final ensured = await _service.ensureSelfMemoSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            // 不强制置顶：与普通私聊一致，由用户自行设置置顶状态。
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (e) {
          // 失败时不影响既有会话加载，但保留诊断信息以便排查部署问题。
          debugPrint('[self-memo] ensure failed: $e');
        }
      }
      if (!widget.session.isExternalUser &&
          widget.onOpenDriveAssistant != null &&
          !rows.any((c) => c.isDriveAssistant)) {
        try {
          final ensured = await _service.ensureDriveAssistantSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (_) {
          // 后端灰度期间不影响其它会话列表。
        }
      }
      if (!widget.session.isExternalUser &&
          widget.onOpenXrxsAssistant != null &&
          !rows.any((c) => c.isXrxsAssistant)) {
        try {
          final ensured = await _service.ensureXrxsAssistantSession();
          if (ensured.id > 0 && !rows.any((c) => c.id == ensured.id)) {
            rows = <NativeConversation>[...rows, ensured];
          }
        } catch (e) {
          debugPrint('[xrxs-assistant] ensure failed: $e');
          rows = <NativeConversation>[
            ...rows,
            NativeConversation(
              id: 0,
              kind: 'XRXS_ASSISTANT',
              title: '薪人薪事',
              unreadCount: 0,
              preview: '审批待办 · 抄送 · 催办',
              updatedAt: DateTime.now(),
            ),
          ];
        }
      }
      rows = List<NativeConversation>.unmodifiable(rows);
      final dissolved = (results[0] as List<NativeConversation>)
          .where((c) => c.dissolved && c.id > 0)
          .map((c) => c.id)
          .toList(growable: false);
      if (dissolved.isNotEmpty) {
        try {
          await InboxHiddenStorage.upgradeDissolved(dissolved);
        } catch (e) {
          debugPrint('[inbox] upgrade dissolved failed: $e');
        }
      }
      final notif = results[1] as NativeNotificationSummary;
      final novaStorage = results[2] as Map<String, String>;
      final aiPreview = !widget.session.isExternalUser && results.length > 3
          ? results[3] as AiSummaryItem?
          : null;
      final aiUnread = !widget.session.isExternalUser && results.length > 4
          ? (results[4] as int? ?? 0)
          : 0;
      final refreshedHidden = await _safeLoadHidden();
      if (!mounted) return;
      final selfAvatar = userAvatarRefresh.snapshotFor(widget.session.userId);
      var merged = silent && !skipAvatarMerge
          ? mergeInboxConversations(_items, rows, selfAvatar: selfAvatar)
          : applySelfAvatarToConversations(rows, selfAvatar);
      if (isDesktopCommOnly) {
        merged = [
          for (final item in merged)
            ConversationInboxRealtime.copyConversation(
              item,
              updateMarkedUnread: true,
              markedUnread: _desktopUnreadEdits.resolve(
                item.id,
                item.markedUnread,
                unreadRefreshRevision,
              ),
            ),
        ];
      }
      warmConversationAvatarCache(merged);
      _reconcileMarkedUnread(merged);
      setState(() {
        _items = merged;
        _notif = notif;
        _novaStorage = novaStorage;
        _hiddenConversations = refreshedHidden;
        if (aiPreview != null || !silent) {
          _aiSummaryPreview = aiPreview;
        }
        // 智能总结未读：走 /ai/summaries/unread-count，不再依赖 AI_SUMMARY 通知。
        if (!_isViewingAiSummary) {
          _aiSummaryUnread = aiUnread;
        } else {
          _aiSummaryUnread = 0;
        }
        _loading = false;
        _error = null;
      });
      _inboxRetryCount = 0;
      ConversationInboxCache.instance.put(
        userId: widget.session.userId,
        conversations: merged,
        notif: notif,
        novaStorage: novaStorage,
        aiSummaryPreview: _aiSummaryPreview,
        aiSummaryUnread: _aiSummaryUnread,
      );
      _syncNovaInboxPoll(merged, novaStorage);
      _updateCommBadge(merged, notif.unreadCount);
      // 静默刷新后 ListView 可能重建，把保存的偏移再写回去。
      if (widget.listVisible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _applySavedScroll();
        });
      }
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(
            prefetchConversationAvatars(merged, avatarService: _service),
          );
        });
      }
    } catch (e) {
      debugPrint('[inbox] load failed: $e');
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(e);
        _loading = false;
      });
      _scheduleInboxRetry();
    }
  }

  void _updateCommBadge(List<NativeConversation> rows, int notifUnread) {
    final selected = widget.selectedConversationId ?? 0;
    final visibleRows = widget.session.isExternalUser
        ? rows.where((c) => !c.isBroadcast && !c.isAiAssistant).toList()
        : rows;
    final total = widget.commUnread.sumConversationUnread(
      rows: visibleRows,
      notifUnread: widget.session.isExternalUser ? 0 : notifUnread,
      aiSummaryUnread: _isViewingAiSummary ? 0 : _aiSummaryUnread,
      treatAsReadIds: selected > 0 ? <int>{selected} : const <int>{},
    );
    widget.commUnread.update(total);
    windowsTrayUpdateUnread(total);
    windowsTrayPushUnreadFromConversations(
      rows: visibleRows,
      commUnread: widget.commUnread,
      viewingId: selected,
      session: widget.session,
      avatarService: _service,
    );
  }

  NativeConversation? _primaryAiConversation(List<NativeConversation> rows) {
    final aiRows = rows.where((c) => c.isAiAssistant).toList();
    if (aiRows.isEmpty) return null;
    aiRows.sort((a, b) => b.sortTimestamp.compareTo(a.sortTimestamp));
    return aiRows.first;
  }

  void _openNovaConversation([NativeConversation? conversation]) {
    if (widget.session.isExternalUser) return;
    final nova = conversation ?? _primaryAiConversation(_items);
    if (nova != null) {
      NovaBackgroundCoordinator.instance.markReplySeen(nova.id);
      final remaining = widget.commUnread.total - nova.unreadCount;
      widget.commUnread.update(remaining > 0 ? remaining : 0);
      unawaited(
        _service.markConversationRead(nova.id).whenComplete(() {
          if (mounted) unawaited(_load(silent: true));
        }),
      );
    }
    widget.onOpenNova();
  }

  ({bool generating, String status}) _novaGeneratingFor(
    NativeConversation? ai,
  ) {
    final activeConvId = novaActiveConvIdFromStorage(_novaStorage);
    final local = readNovaGeneratingFromStorage(
      _novaStorage,
      convId: activeConvId,
      activeConvId: activeConvId,
    );
    final draft = readNovaStreamDraftFromStorage(_novaStorage, activeConvId);
    final streamInFlight = NovaBackgroundCoordinator.instance
        .serviceFor(widget.session)
        .isStreamInFlight;
    final localGenerating =
        local != null &&
        shouldPersistNovaGenerating(
          localGen: local,
          draft: draft,
          streamInFlight: streamInFlight,
        );
    final preview = (ai?.preview ?? '').trim();
    final serverGenerating = (ai?.assistantGenerating ?? false) && preview.isEmpty;
    final generating = streamInFlight || serverGenerating || localGenerating;
    final apiStatus = (ai?.assistantGeneratingStatus ?? '').trim();
    final status = apiStatus.isNotEmpty ? apiStatus : (local?.status ?? '');
    return (generating: generating, status: status);
  }

  void _syncNovaInboxPoll(
    List<NativeConversation> rows,
    Map<String, String> storage,
  ) {
    final ai = _primaryAiConversation(rows);
    final activeConvId = novaActiveConvIdFromStorage(storage);
    final local = readNovaGeneratingFromStorage(
      storage,
      convId: activeConvId,
      activeConvId: activeConvId,
    );
    final draft = readNovaStreamDraftFromStorage(storage, activeConvId);
    final streamInFlight = NovaBackgroundCoordinator.instance
        .serviceFor(widget.session)
        .isStreamInFlight;
    final shouldPoll =
        (ai?.assistantGenerating ?? false) ||
        (local != null &&
            shouldPersistNovaGenerating(
              localGen: local,
              draft: draft,
              streamInFlight: streamInFlight,
            ));
    if (shouldPoll) {
      _novaInboxPollTimer ??= Timer.periodic(
        const Duration(milliseconds: 2500),
        (_) {
          if (!mounted || _loading) return;
          if (windowsTrayIsWindowObscured()) return;
          _load(silent: true);
        },
      );
    } else {
      _novaInboxPollTimer?.cancel();
      _novaInboxPollTimer = null;
    }
  }

  bool _isStoppedStatus(String status) => status.trim().contains('停止');

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final raw = value.trim();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      setState(() {
        _searchQuery = raw.toLowerCase();
        if (raw.isEmpty) {
          _contactHits = const <NativeContact>[];
          _contactSearching = false;
        }
      });
      if (raw.isNotEmpty && widget.onStartPrivateChat != null) {
        unawaited(_searchContacts(raw));
      }
    });
  }

  Future<void> _searchContacts(String keyword) async {
    final seq = ++_contactSearchSeq;
    if (mounted) setState(() => _contactSearching = true);
    try {
      final org = await _contactService.fetchOrgContacts(keyword: keyword);
      final external = await _contactService.fetchExternalContacts(
        keyword: keyword,
      );
      if (!mounted || seq != _contactSearchSeq) return;

      final existingPeers = <int>{};
      for (final c in _items) {
        if (!c.isPrivate || c.isSelfMemo) continue;
        final peer = c.peerUserId;
        if (peer != null && peer > 0) existingPeers.add(peer);
      }

      final seen = <int>{};
      final hits = <NativeContact>[];
      for (final c in [...org.searchItems, ...external]) {
        if (c.userId <= 0 || c.userId == widget.session.userId) continue;
        if (!c.enabled) continue;
        if (existingPeers.contains(c.userId)) continue;
        if (!seen.add(c.userId)) continue;
        hits.add(c);
      }
      setState(() {
        _contactHits = hits;
        _contactSearching = false;
      });
    } catch (_) {
      if (!mounted || seq != _contactSearchSeq) return;
      setState(() {
        _contactHits = const <NativeContact>[];
        _contactSearching = false;
      });
    }
  }

  bool _inboxAcceptsFileDrop(NativeConversation c) {
    if (c.dissolved || c.id <= 0) return false;
    return c.isPrivate || c.isGroup || c.isWorkgroupApproval || c.isSelfMemo;
  }

  Widget _wrapInboxFileDrop({
    required String targetTitle,
    required bool acceptsFiles,
    required Future<int?> Function() resolveConversationId,
    required Widget child,
    int? peerUserId,
    VoidCallback? onActivate,
  }) {
    if (!isDesktopCommOnly) return child;
    return InboxConversationFileDropTarget(
      targetTitle: targetTitle,
      acceptsFiles: acceptsFiles,
      enabled: widget.listVisible,
      peerUserId: peerUserId,
      resolveConversationId: resolveConversationId,
      onActivateTarget: onActivate,
      child: child,
    );
  }

  Widget _buildContactHitRow(NativeContact contact) {
    final dept = (contact.department ?? '').trim();
    final role = contact.primaryRole;
    final previewParts = <String>[
      if (dept.isNotEmpty) dept,
      if (role.isNotEmpty) role,
    ];
    final preview = previewParts.isEmpty ? '点击发起会话' : previewParts.join(' · ');
    final initial = contact.displayLabel.isNotEmpty
        ? contact.displayLabel.substring(0, 1)
        : '?';
    final row = ChatInboxRow(
      kind: ChatInboxRowKind.private,
      title: contact.displayLabel,
      preview: preview,
      timeLabel: '',
      showOnlineDot: _onlineUsers.contains(contact.userId),
      avatarInitial: initial,
      avatarSeed: contact.userId,
      avatarPreset: contact.avatarPreset,
      avatarObjectKey: contact.avatarObjectKey,
      avatarService: _service,
      onTap: _openWithScrollPersist(() {
        widget.onStartPrivateChat?.call(contact.userId);
      }),
    );
    return KeyedSubtree(
      key: ValueKey<String>('inbox-contact-${contact.userId}'),
      child: _wrapInboxFileDrop(
        targetTitle: contact.displayLabel,
        acceptsFiles: contact.userId > 0,
        peerUserId: contact.userId,
        resolveConversationId: () =>
            _service.ensurePrivateConversationForPeer(contact.userId),
        onActivate: () => widget.onStartPrivateChat?.call(contact.userId),
        child: row,
      ),
    );
  }

  List<NativeConversation> _sorted(List<NativeConversation> rows) {
    final copy = rows.toList(growable: true);
    copy.sort((a, b) {
      final ap = a.pinned ? 1 : 0;
      final bp = b.pinned ? 1 : 0;
      if (ap != bp) return bp.compareTo(ap);
      return b.sortTimestamp.compareTo(a.sortTimestamp);
    });
    return copy;
  }

  bool _matchesSearch(String title, String preview) {
    if (_searchQuery.isEmpty) return true;
    return title.toLowerCase().contains(_searchQuery) ||
        preview.toLowerCase().contains(_searchQuery);
  }

  String _privateTitle(NativeConversation c) => c.displayTitle;

  int? _peerUserId(NativeConversation c) {
    final id = c.peerUserId;
    if (id == null || id <= 0 || id == widget.session.userId) return null;
    return id;
  }

  bool _isPeerOnline(NativeConversation c) {
    final peerId = _peerUserId(c);
    return peerId != null && _onlineUsers.contains(peerId);
  }

  ChatInboxFilter get _effectiveFilter =>
      isDesktopCommOnly || _searchQuery.isNotEmpty
      ? ChatInboxFilter.all
      : _activeFilter;

  bool _isConvUnreadForFilter(NativeConversation c) {
    final selected = widget.selectedConversationId == c.id;
    if (selected && !c.isAdministrativeNotice) return false;
    final unread =
        c.isAiAssistant &&
            NovaBackgroundCoordinator.instance.hasUnreadReplyFor(c.id)
        ? (c.unreadCount > 0 ? c.unreadCount : 1)
        : widget.commUnread.effectiveUnreadCount(c);
    return unread > 0 || _showsMarkedUnreadDot(c);
  }

  ({int unread, int mention}) _filterCounts() {
    var unread = 0;
    var mention = 0;
    for (final c in _items) {
      if (widget.session.isExternalUser &&
          (c.isAiAssistant || c.isBroadcast)) {
        continue;
      }
      if (_isConvUnreadForFilter(c)) unread++;
      if ((c.unreadMentionLabel ?? '').trim().isNotEmpty) mention++;
    }
    if (!widget.session.isExternalUser) {
      final preview = _aiSummaryPreview;
      if (preview != null && preview.isSuccess && _aiSummaryUnread > 0) {
        unread++;
      }
      if (_messageCenterUnread > 0) {
        unread++;
      }
    }
    return (unread: unread, mention: mention);
  }

  bool _matchesActiveFilter(NativeConversation c) {
    switch (_effectiveFilter) {
      case ChatInboxFilter.all:
        return true;
      case ChatInboxFilter.unread:
        return _isConvUnreadForFilter(c);
      case ChatInboxFilter.mention:
        return (c.unreadMentionLabel ?? '').trim().isNotEmpty;
      case ChatInboxFilter.group:
        return c.isGroup || c.isWorkgroupApproval;
    }
  }

  Widget? _buildConvRow(NativeConversation c) {
    final kind = c.kind.toUpperCase();
    final title = c.isPrivate ? _privateTitle(c) : c.title;
    if (!_matchesSearch(title, c.preview)) {
      return null;
    }
    if (widget.session.isExternalUser && c.isAiAssistant) {
      return null;
    }
    if (widget.session.isExternalUser && c.isBroadcast) {
      return null;
    }
    if (!_matchesActiveFilter(c)) {
      return null;
    }

    ChatInboxRowKind rowKind;
    VoidCallback onTap;
    if (c.isSelfMemo) {
      // 备忘录复用私聊消息能力，但使用专用图标和入口。
      rowKind = ChatInboxRowKind.selfMemo;
      onTap = _openWithScrollPersist(() => widget.onOpenPrivate(c));
    } else if (c.isPrivate) {
      rowKind = ChatInboxRowKind.private;
      onTap = _openWithScrollPersist(() => widget.onOpenPrivate(c));
    } else if (c.isRobot) {
      rowKind = ChatInboxRowKind.robot;
      onTap = _openWithScrollPersist(() => widget.onOpenRobot?.call(c));
    } else if (c.isApprovalAssistant) {
      rowKind = ChatInboxRowKind.approvalAssistant;
      onTap = _openWithScrollPersist(
        () => widget.onOpenApprovalAssistant?.call(c),
      );
    } else if (c.isTaskAssistant) {
      rowKind = ChatInboxRowKind.taskAssistant;
      onTap = _openWithScrollPersist(() => widget.onOpenTaskAssistant?.call(c));
    } else if (c.isHrPerformance) {
      rowKind = ChatInboxRowKind.administrativeNotice;
      onTap = _openWithScrollPersist(
        () => widget.onOpenHrPerformance?.call(c),
      );
    } else if (c.isKpiAssistant) {
      rowKind = ChatInboxRowKind.kpiAssistant;
      onTap = _openWithScrollPersist(() => widget.onOpenKpiAssistant?.call(c));
    } else if (c.isDriveAssistant) {
      rowKind = ChatInboxRowKind.driveAssistant;
      onTap = _openWithScrollPersist(
        () => widget.onOpenDriveAssistant?.call(c),
      );
    } else if (c.isXrxsAssistant) {
      rowKind = ChatInboxRowKind.xrxsAssistant;
      onTap = _openWithScrollPersist(() => widget.onOpenXrxsAssistant?.call(c));
    } else if (c.isWeeklySummary) {
      rowKind = ChatInboxRowKind.weeklySummary;
      onTap = _openWithScrollPersist(() => widget.onOpenWeeklySummary?.call(c));
    } else if (c.isAdministrativeNotice) {
      rowKind = ChatInboxRowKind.administrativeNotice;
      onTap = _openWithScrollPersist(
        () => widget.onOpenAdministrativeNotice?.call(c),
      );
    } else if (c.isReconciliationAssistant) {
      rowKind = ChatInboxRowKind.reconciliationAssistant;
      onTap = _openWithScrollPersist(
        () => widget.onOpenReconciliationAssistant?.call(c),
      );
    } else if (c.isWorkgroupApproval) {
      rowKind = ChatInboxRowKind.workgroupApproval;
      onTap = _openWithScrollPersist(() => widget.onOpenGroup(c));
    } else if (c.isGroup) {
      rowKind = ChatInboxRowKind.group;
      onTap = _openWithScrollPersist(() => widget.onOpenGroup(c));
    } else if (c.isBroadcast) {
      rowKind = ChatInboxRowKind.broadcast;
      onTap = _openWithScrollPersist(_openDuneAnnouncement);
    } else if (c.isAiAssistant) {
      rowKind = ChatInboxRowKind.aiAssistant;
      onTap = _openWithScrollPersist(() => _openNovaConversation(c));
    } else {
      rowKind = ChatInboxRowKind.group;
      onTap = _openWithScrollPersist(() => widget.onOpenGroup(c));
    }

    final gen = c.isAiAssistant
        ? _novaGeneratingFor(c)
        : (generating: false, status: '');

    // 暂时屏蔽私聊/群聊/机器人的左滑删除功能。
    final allowSwipeDelete =
        !(rowKind == ChatInboxRowKind.private ||
            rowKind == ChatInboxRowKind.group ||
            rowKind == ChatInboxRowKind.workgroupApproval ||
            rowKind == ChatInboxRowKind.robot ||
            rowKind == ChatInboxRowKind.approvalAssistant ||
            rowKind == ChatInboxRowKind.taskAssistant ||
            rowKind == ChatInboxRowKind.kpiAssistant ||
            rowKind == ChatInboxRowKind.administrativeNotice ||
            rowKind == ChatInboxRowKind.weeklySummary ||
            rowKind == ChatInboxRowKind.reconciliationAssistant ||
            rowKind == ChatInboxRowKind.driveAssistant ||
            rowKind == ChatInboxRowKind.xrxsAssistant ||
            c.isSelfMemo);

    final robotKey = c.robotKey ?? '';
    final analyzingRobot =
        c.isRobot && RobotAnalyzingCoordinator.instance.isAnalyzing(c.id);
    final selected = widget.selectedConversationId == c.id;
    final inboxTitle = c.isAdministrativeNotice
        ? '行政通知'
        : c.isReconciliationAssistant
        ? '对账助手'
        : c.isAiAssistant
        ? _yunshuName
        : c.isApprovalAssistant
        ? '审批助手'
        : c.isTaskAssistant
        ? '任务助手'
        : c.isKpiAssistant
        ? '绩效助手'
        : c.isHrPerformance
        ? '绩效考核'
        : c.isDriveAssistant
        ? '企业微盘'
        : c.isXrxsAssistant
        ? '薪人薪事'
        : c.isWeeklySummary
        ? '一周小结'
        : title;
    final row = ChatInboxRow(
      kind: rowKind,
      title: inboxTitle,
      subtitle: null,
      preview: analyzingRobot
          ? '正在分析…'
          : c.isAiAssistant
          ? resolveNovaInboxPreview(
              storage: _novaStorage,
              convId: c.id,
              serverPreview: c.preview,
              generating: gen.generating,
              generatingStatus: gen.status,
              allowLocalCache: true,
            )
          : c.isAdministrativeNotice
          ? (c.preview.isEmpty ? '待确认的行政通知' : c.preview)
          : c.isReconciliationAssistant
          ? (c.preview.isEmpty ? '每日对账 · 待你确认' : c.preview)
          : c.isRobot
          ? robotPlainPreview(c.preview, maxChars: 48)
          : c.preview.isEmpty && c.isApprovalAssistant
          ? '待办简报 · 解释 · 催办'
          : c.preview.isEmpty && c.isTaskAssistant
          ? '子任务分配 · 进度跟进'
          : c.preview.isEmpty && c.isKpiAssistant
          ? '写分后请确认已知悉'
          : c.preview.isEmpty && c.isHrPerformance
          ? '考核待办 · 结果下发 · 督办'
          : c.preview.isEmpty && c.isDriveAssistant
          ? '共享空间文件动态'
          : c.preview.isEmpty && c.isXrxsAssistant
          ? '审批待办 · 抄送 · 催办'
          : c.preview.isEmpty && c.isWeeklySummary
          ? '每周五 18:00 送达'
          : c.preview,
      timeLabel: InboxFormat.formatTime(c.updatedAt, withClock: c.isPrivate),
      unreadCount: selected && !c.isAdministrativeNotice
          ? 0
          : (c.isAiAssistant &&
                    NovaBackgroundCoordinator.instance.hasUnreadReplyFor(c.id)
                ? (c.unreadCount > 0 ? c.unreadCount : 1)
                : widget.commUnread.effectiveUnreadCount(c)),
      markedUnread: showInboxManualUnread(
        desktop: isDesktopCommOnly,
        selected: selected,
        marked: _showsMarkedUnreadDot(c),
      ),
      muted: c.muted,
      pinned: c.pinned,
      showAiMark: c.isAiAssistant,
      selected:
          selected || (c.isApprovalAssistant && _isViewingApprovalAssistant),
      previewGenerating: (c.isAiAssistant && gen.generating) || analyzingRobot,
      showOnlineDot: c.isPrivate && !c.isSelfMemo && _isPeerOnline(c),
      avatarInitial: c.isSelfMemo
          ? '备'
          : c.isPrivate
          ? (_privateTitle(c).isNotEmpty
                ? _privateTitle(c).substring(0, 1)
                : '?')
          : null,
      avatarSeed: _peerUserId(c) ?? c.id,
      avatarPreset: c.isPrivate ? c.peerAvatarPreset : null,
      avatarObjectKey: c.isPrivate ? c.peerAvatarObjectKey : null,
      avatarUrl: c.isPrivate ? c.peerAvatarUrl : null,
      avatarService: c.isPrivate || c.isGroup || c.isWorkgroupApproval
          ? _service
          : null,
      groupAvatarMembers: c.isPrivate
          ? const <ConversationAvatarMember>[]
          : c.avatarMembers,
      robotAvatar: c.isRobot
          ? RobotFaceAvatar(
              role: RobotCatalogCache.instance.resolve(
                robotKey.isEmpty ? 'r_lighthouse' : robotKey,
              ),
              size: 45,
              // 会话列表常驻桌面侧栏，空闲态保持静态零帧率，仅在分析中启动动态。
              animate: analyzingRobot,
              busy: analyzingRobot,
            )
          : null,
      sysTag: c.businessType,
      workgroupTag: c.isReplySlaWorkgroup,
      mentionLabel: selected ? null : c.unreadMentionLabel,
      imStatus: c.isPrivate && !c.isSelfMemo ? c.peerImStatus : null,
      imStatusText: c.isPrivate && !c.isSelfMemo ? c.peerImStatusText : null,
      imStatusIcon: c.isPrivate && !c.isSelfMemo ? c.peerImStatusIcon : null,
      imStatusColor: c.isPrivate && !c.isSelfMemo ? c.peerImStatusColor : null,
      showDivider: true,
      onTap: () {
        if (isDesktopCommOnly &&
            selected &&
            !c.isAdministrativeNotice &&
            _showsMarkedUnreadDot(c)) {
          _clearUnreadLocally(c.id);
          unawaited(_setMarkedUnread(c, false));
        }
        onTap();
      },
    );

    final dropTitle = c.isAdministrativeNotice
        ? '行政通知'
        : c.isReconciliationAssistant
        ? '对账助手'
        : c.isAiAssistant
        ? _yunshuName
        : c.isApprovalAssistant
        ? '审批助手'
        : c.isTaskAssistant
        ? '任务助手'
        : c.isKpiAssistant
        ? '绩效助手'
        : c.isHrPerformance
        ? '绩效考核'
        : c.isDriveAssistant
        ? '企业微盘'
        : c.isXrxsAssistant
        ? '薪人薪事'
        : c.isWeeklySummary
        ? '一周小结'
        : (title.isEmpty ? '该会话' : title);
    final canMarkUnread = c.id > 0;
    final canPin = c.id > 0 && !c.isWorkgroupApproval;
    final markLabel = c.unreadCount <= 0 && !_showsMarkedUnreadDot(c)
        ? '标为未读'
        : '标为已读';

    final rowWithLongPress = !isDesktopCommOnly && (canMarkUnread || allowSwipeDelete)
        ? ChatInboxRow(
            kind: row.kind,
            title: row.title,
            subtitle: row.subtitle,
            preview: row.preview,
            timeLabel: row.timeLabel,
            unreadCount: row.unreadCount,
            markedUnread: row.markedUnread,
            muted: row.muted,
            pinned: row.pinned,
            showAiMark: row.showAiMark,
            selected: row.selected,
            previewGenerating: row.previewGenerating,
            showOnlineDot: row.showOnlineDot,
            avatarInitial: row.avatarInitial,
            avatarSeed: row.avatarSeed,
            avatarPreset: row.avatarPreset,
            avatarObjectKey: row.avatarObjectKey,
            avatarUrl: row.avatarUrl,
            avatarService: row.avatarService,
            groupAvatarMembers: row.groupAvatarMembers,
            robotAvatar: row.robotAvatar,
            sysTag: row.sysTag,
            workgroupTag: row.workgroupTag,
            mentionLabel: row.mentionLabel,
            imStatus: row.imStatus,
            imStatusText: row.imStatusText,
            imStatusIcon: row.imStatusIcon,
            imStatusColor: row.imStatusColor,
            showDivider: row.showDivider,
            onTap: row.onTap,
            onLongPress: () => unawaited(
              _showMobileInboxActionSheet(
                c,
                title: inboxTitle,
                allowDelete: allowSwipeDelete,
              ),
            ),
          )
        : row;

    final dropChild = _wrapInboxFileDrop(
      targetTitle: dropTitle,
      acceptsFiles: _inboxAcceptsFileDrop(c),
      peerUserId: _peerUserId(c),
      resolveConversationId: () async => c.id,
      onActivate: _inboxAcceptsFileDrop(c)
          ? () {
              if (c.isPrivate || c.isSelfMemo) {
                widget.onOpenPrivate(c);
              } else {
                widget.onOpenGroup(c);
              }
            }
          : null,
      child: rowWithLongPress,
    );

    Widget inboxChild = dropChild;
    if (canMarkUnread && isDesktopCommOnly) {
      inboxChild = GestureDetector(
        onSecondaryTapDown: (details) =>
            unawaited(_showInboxUnreadMenu(details.globalPosition, c)),
        child: dropChild,
      );
    } else if (canMarkUnread || allowSwipeDelete) {
      inboxChild = SwipeableChatInboxRow(
        rowKey: c.id,
        swipeGroup: _swipeGroup,
        onTogglePin: canPin
            ? () => unawaited(_toggleConversationPinned(c))
            : null,
        pinLabel: c.pinned ? '取消置顶' : '置顶',
        onMarkUnread: canMarkUnread
            ? () => unawaited(_onInboxUnreadAction(c))
            : null,
        markUnreadLabel: markLabel,
        onToggleMute: canMarkUnread
            ? () => unawaited(_toggleConversationMuted(c))
            : null,
        muteLabel: c.muted ? '取消免打扰' : '免打扰',
        onDelete: allowSwipeDelete ? () => _hideConversation(c) : null,
        child: dropChild,
      );
    }

    return KeyedSubtree(key: ValueKey<int>(c.id), child: inboxChild);
  }

  List<_InboxSection> _buildSections() {
    final approvals = _sorted(
      _items.where((c) => c.isWorkgroupApproval).toList(),
    );
    // 私聊与普通群聊共用一个按置顶、最近消息排序的会话流，和常见聊天
    // 应用一致；审批工作群仍保留在独立的系统分区中。
    // 审批助手 / 任务助手与机器人同属「聊天」区，内部用户全员可见。
    final chats = _sorted(
      _items
          .where(
            (c) =>
                c.isGroup ||
                c.isPrivate ||
                c.isSelfMemo ||
                c.isRobot ||
                c.isApprovalAssistant ||
                c.isTaskAssistant ||
                c.isKpiAssistant ||
                c.isHrPerformance ||
                c.isDriveAssistant ||
                c.isXrxsAssistant ||
                (c.isWeeklySummary && !widget.session.isExternalUser) ||
                c.isAdministrativeNotice ||
                c.isReconciliationAssistant,
          )
          .toList(),
    );

    List<Widget> convRows(Iterable<NativeConversation> rows) =>
        rows.map(_buildConvRow).whereType<Widget>().toList();

    if (widget.session.isExternalUser) {
      final chatRows = _buildChatRowsMergedWithAiSummary(chats);
      final sections = <_InboxSection>[
        if (chatRows.isNotEmpty)
          _InboxSection(
            key: 'chat',
            label: '聊天',
            count: chatRows.length,
            timestamp: chats.isNotEmpty
                ? chats.first.sortTimestamp
                : _duneAnnouncementSortTs,
            pinned: false,
            leading: Icon(
              Icons.chat_bubble_outline,
              size: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            rows: chatRows,
          ),
      ];
      sections.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return sections;
    }

    final chatRows = _buildChatRowsMergedWithAiSummary(chats);
    final aiTs = _aiSummaryPreview?.sortTime?.millisecondsSinceEpoch ?? 0;
    final announcementTs = _duneAnnouncementSortTs;
    final chatTs = chats.isNotEmpty
        ? (chats.first.sortTimestamp > aiTs ? chats.first.sortTimestamp : aiTs)
        : aiTs;
    final sectionTs = chatTs > announcementTs ? chatTs : announcementTs;

    final approvalRows = approvals.isEmpty ? const <Widget>[] : convRows(approvals);
    final sections = <_InboxSection>[
      if (approvalRows.isNotEmpty)
        _InboxSection(
          key: 'approval',
          label: '审批工作群 · 系统自动建群',
          count: approvalRows.length,
          timestamp: approvals.first.sortTimestamp,
          pinned: true,
          leading: Icon(
            Icons.route_outlined,
            size: 11,
            color: DunesColors.resolve(context, DunesColors.accent),
          ),
          rows: approvalRows,
        ),
      if (chatRows.isNotEmpty)
        _InboxSection(
          key: 'chat',
          label: '聊天',
          count: chatRows.length,
          timestamp: sectionTs,
          pinned: false,
          leading: Icon(
            Icons.chat_bubble_outline,
            size: 11,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          rows: chatRows,
        ),
    ];

    sections.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return sections;
  }

  /// 智能总结、沙丘公告与私聊/群/机器人同一排序：用户置顶优先，再按最近时间。
  /// 沙丘公告不默认置顶。
  List<Widget> _buildChatRowsMergedWithAiSummary(
    List<NativeConversation> chats,
  ) {
    final entries = <({int ts, bool pinned, Widget row})>[];
    for (final c in chats) {
      final row = _buildConvRow(c);
      if (row == null) continue;
      entries.add((ts: c.sortTimestamp, pinned: c.pinned, row: row));
    }
    final aiRow = _buildAiSummaryInboxRow();
    if (aiRow != null) {
      final ts = _aiSummaryPreview?.sortTime?.millisecondsSinceEpoch ?? 0;
      entries.add((ts: ts, pinned: false, row: aiRow));
    }
    if (!widget.session.isExternalUser) {
      final announcementRow = _buildDuneAnnouncementInboxRow();
      if (announcementRow != null) {
        entries.add((
          ts: _duneAnnouncementSortTs,
          pinned: false,
          row: announcementRow,
        ));
      }
    }
    entries.sort((a, b) {
      final ap = a.pinned ? 1 : 0;
      final bp = b.pinned ? 1 : 0;
      if (ap != bp) return bp.compareTo(ap);
      return b.ts.compareTo(a.ts);
    });
    return entries.map((e) => e.row).toList(growable: false);
  }

  int get _duneAnnouncementSortTs {
    final notifTs = _notif.latest?.createdAt?.millisecondsSinceEpoch ?? 0;
    var broadcastTs = 0;
    for (final conversation in _items.where((c) => c.isBroadcast)) {
      if (conversation.sortTimestamp > broadcastTs) {
        broadcastTs = conversation.sortTimestamp;
      }
    }
    return notifTs > broadcastTs ? notifTs : broadcastTs;
  }

  Widget? _buildDuneAnnouncementInboxRow() {
    if (widget.session.isExternalUser) return null;
    final latest = _notif.latest;
    NativeConversation? broadcast;
    for (final conversation in _items.where((c) => c.isBroadcast)) {
      if (broadcast == null ||
          conversation.sortTimestamp > broadcast.sortTimestamp) {
        broadcast = conversation;
      }
    }
    final notifTime = latest?.createdAt;
    final broadcastTime = broadcast?.updatedAt;
    final useBroadcast =
        broadcastTime != null &&
        (notifTime == null || broadcastTime.isAfter(notifTime));
    final preview = useBroadcast
        ? (broadcast!.preview.trim().isEmpty
              ? '公司广播'
              : broadcast.preview.trim())
        : (latest == null
              ? '系统通告 · 公司广播'
              : () {
                  final title = latest.title.trim();
                  final body = latest.body.trim();
                  if (title.isNotEmpty && body.isNotEmpty) {
                    return '$title · $body';
                  }
                  if (body.isNotEmpty) return body;
                  if (title.isNotEmpty) return title;
                  return '系统通告';
                }());
    final time = useBroadcast ? broadcastTime : notifTime;
    if (_effectiveFilter == ChatInboxFilter.mention ||
        _effectiveFilter == ChatInboxFilter.group) {
      return null;
    }
    if (_effectiveFilter == ChatInboxFilter.unread &&
        _messageCenterUnread <= 0) {
      return null;
    }
    if (!_matchesSearch('沙丘公告', preview) &&
        !_matchesSearch('系统通告', preview) &&
        !_matchesSearch('公司广播', preview)) {
      return null;
    }
    return KeyedSubtree(
      key: const ValueKey<String>('dune-announcement-inbox'),
      child: ChatInboxRow(
        kind: ChatInboxRowKind.duneAnnouncement,
        title: '沙丘公告',
        preview: preview,
        timeLabel: InboxFormat.formatTime(time),
        unreadCount: _messageCenterUnread,
        pinned: false,
        selected: widget.navigation.currentScreen == 'Z2',
        onTap: _openWithScrollPersist(_openDuneAnnouncement),
      ),
    );
  }

  Widget? _buildAiSummaryInboxRow() {
    if (widget.session.isExternalUser) return null;
    final preview = _aiSummaryPreview;
    // 默认不展示；仅分析产出结果（SUCCESS）后出现在通讯页。
    if (preview == null || !preview.isSuccess) return null;
    final previewText = preview.inboxPreview;
    if (_effectiveFilter == ChatInboxFilter.mention ||
        _effectiveFilter == ChatInboxFilter.group) {
      return null;
    }
    if (_effectiveFilter == ChatInboxFilter.unread && _aiSummaryUnread <= 0) {
      return null;
    }
    if (!_matchesSearch('智能总结', previewText)) return null;
    return KeyedSubtree(
      key: const ValueKey<String>('ai-summary-inbox'),
      child: ChatInboxRow(
        kind: ChatInboxRowKind.aiSummary,
        title: '智能总结',
        preview: previewText,
        timeLabel: InboxFormat.formatTime(preview.sortTime),
        unreadCount: _aiSummaryUnread,
        previewGenerating: false,
        selected: _isViewingAiSummary,
        onTap: () => unawaited(_openAiSummaryHub()),
      ),
    );
  }

  int get _messageCenterUnread {
    return _notif.unreadCount +
        _items
            .where((conversation) => conversation.isBroadcast)
            .fold(0, (total, conversation) => total + conversation.unreadCount);
  }

  int get _broadcastUnread {
    return _items
        .where((conversation) => conversation.isBroadcast)
        .fold(0, (total, conversation) => total + conversation.unreadCount);
  }

  /// 有未读则进未读一侧；两侧都未读时先系统通告。
  String get _preferredAnnouncementTab {
    final noticeUnread = _notif.unreadCount > 0;
    final broadcastUnread = _broadcastUnread > 0;
    if (broadcastUnread && !noticeUnread) return 'broadcast';
    return 'notice';
  }

  void _openDuneAnnouncement() {
    if (widget.session.isExternalUser) return;
    final tab = _preferredAnnouncementTab;
    // 点进合并入口即视为已读：先清本地角标，详情页再写服务端已读。
    _markDuneAnnouncementReadLocally();
    widget.onOpenNotifications(tab);
  }

  void _markDuneAnnouncementReadLocally() {
    for (final conversation in _items.where((c) => c.isBroadcast)) {
      _clearUnreadLocally(conversation.id);
    }
    if (!mounted || _notif.unreadCount <= 0) return;
    setState(() {
      _notif = NativeNotificationSummary(
        unreadCount: 0,
        latest: _notif.latest,
        aiSummaryUnreadCount: _notif.aiSummaryUnreadCount,
      );
    });
    _updateCommBadge(_items, 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.imSurface,
        role: DunesColorRole.surface,
      ),
      // 搜索聚焦时键盘不顶起底部 Tab，与灯塔页一致。
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Listener(
          onPointerDown: _handleSwipePointerDown,
          onPointerMove: _handleSwipePointerMove,
          onPointerUp: _handleSwipePointerUp,
          onPointerCancel: _handleSwipePointerCancel,
          behavior: HitTestBehavior.translucent,
          child: GestureDetector(
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            behavior: HitTestBehavior.translucent,
            child: Column(
              children: [
                ChatInboxHeader(
                  onOpenContacts: widget.onOpenContacts,
                  onNewChat: widget.onOpenNewChat,
                  showNovaLeading: false,
                  onQuickMeeting:
                      isDesktopCommOnly || widget.session.isExternalUser
                      ? null
                      : widget.onQuickMeeting,
                  onOpenComputeMonitor:
                      !isDesktopCommOnly &&
                          !widget.session.isExternalUser &&
                          widget.session.effectiveComputeMonitorAccess
                      ? () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) =>
                                  ComputeMonitorPage(session: widget.session),
                            ),
                          );
                        }
                      : null,
                  onOpenNova: widget.session.isExternalUser
                      ? null
                      : _openNovaConversation,
                  onOpenFavorites: widget.onOpenFavorites,
                  onOpenDailyReport: widget.session.isExternalUser
                      ? null
                      : widget.onOpenDailyReport,
                  onOpenAiSummary: widget.session.isExternalUser
                      ? null
                      : () => unawaited(_openAiSummaryHub()),
                  onSelectImStatus: (status) =>
                      unawaited(_setSelfImStatus(status)),
                  selfImStatus: _selfImStatus,
                  novaThinking: widget.session.isExternalUser
                      ? false
                      : _novaGeneratingFor(
                          _primaryAiConversation(_items),
                        ).generating,
                  novaUnread: widget.session.isExternalUser
                      ? false
                      : NovaBackgroundCoordinator.instance.hasUnreadReply,
                ),
                ChatInboxSearchBar(
                  controller: widget.onOpenGlobalSearch == null
                      ? _searchController
                      : null,
                  onChanged: widget.onOpenGlobalSearch == null
                      ? _onSearchChanged
                      : null,
                  onTap: widget.onOpenGlobalSearch,
                ),
                if (!isDesktopCommOnly && _searchQuery.isEmpty)
                  Builder(
                    builder: (context) {
                      final counts = _filterCounts();
                      return ChatInboxSegmentedFilter(
                        selected: _activeFilter,
                        unreadCount: counts.unread,
                        mentionCount: counts.mention,
                        onSelected: (filter) {
                          _swipeGroup.closeAll();
                          setState(() => _activeFilter = filter);
                        },
                      );
                    },
                  ),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_error != null && _items.isEmpty) {
      return _ErrorPanel(error: _error!, onRetry: _load);
    }

    final sections = _buildSections();
    final children = <Widget>[];
    for (final section in sections) {
      // 「聊天」分区标题（含会话条数）不展示；审批工作群等其它分区仍保留。
      if (section.key != 'chat') {
        children.add(
          ChatInboxSectionHeader(
            label: section.label,
            count: section.count,
            pinned: section.pinned,
            leading: section.leading,
          ),
        );
      }
      children.addAll(section.rows);
    }

    final showContactSection =
        _searchQuery.isNotEmpty && widget.onStartPrivateChat != null;
    if (showContactSection) {
      final contactRows = _contactHits
          .map(_buildContactHitRow)
          .toList(growable: false);
      if (_contactSearching || contactRows.isNotEmpty) {
        children.add(
          ChatInboxSectionHeader(
            label: '联系人',
            count: contactRows.length,
            pinned: false,
            leading: Icon(
              Icons.person_outline_rounded,
              size: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
        );
        if (_contactSearching && contactRows.isEmpty) {
          children.add(const ImShimmerRow(count: 3));
        } else {
          children.addAll(contactRows);
        }
      }
    }

    if (_searchQuery.isNotEmpty &&
        sections.isEmpty &&
        _contactHits.isEmpty &&
        !_contactSearching) {
      children.add(
        const ImEmptyState(
          icon: Icons.search_off_rounded,
          title: '无匹配的会话或联系人',
          subtitle: '换个关键词试试',
        ),
      );
    } else if (_searchQuery.isEmpty &&
        sections.isEmpty &&
        _effectiveFilter != ChatInboxFilter.all) {
      final emptyText = switch (_effectiveFilter) {
        ChatInboxFilter.unread => '暂无未读消息',
        ChatInboxFilter.mention => '暂无 @我的会话',
        ChatInboxFilter.group => '暂无群聊会话',
        ChatInboxFilter.all => '',
      };
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 44),
          child: Center(
            child: Text(
              emptyText,
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ),
        ),
      );
    }

    return NotificationListener<ScrollStartNotification>(
      onNotification: (_) {
        _swipeGroup.closeAll();
        return false;
      },
      child: RefreshIndicator(
        onRefresh: () => _load(silent: true),
        child: ListView.builder(
          // 不用 PageStorageKey：曾被 Offstage 钳成 0 的偏移会写回并盖掉恢复。
          controller: _listScrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          clipBehavior: Clip.hardEdge,
          padding: EdgeInsets.only(
            bottom: dunesAppBottomNavContentPadding(context, fallback: 6),
          ),
          itemCount: children.length,
          itemBuilder: (context, index) => children[index],
        ),
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '消息列表加载失败',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}

/// APP 通讯列表右滑进入小饕的手势判定。
bool inboxSwipeOpensNova({
  required double dx,
  required double dy,
  required int elapsedMs,
  required bool isVertical,
}) {
  if (isVertical) return false;
  return dx > 55 && dx.abs() > dy.abs() * 1.3 && (elapsedMs < 650 || dx > 110);
}

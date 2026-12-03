import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../chat/assistant_ui_kit.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import '../chat/user_avatar_widget.dart';
import '../conversation/conversation_inbox_cache.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_realtime_hub.dart';
import '../conversation/conversation_realtime_service.dart';
import '../conversation/conversation_service.dart';
import '../conversation/im_user_status.dart';
import '../chat/group_type_picker.dart';
import 'contact_models.dart';
import 'contact_service.dart';
import 'contacts_widgets.dart';

class NativeContactsPage extends StatefulWidget {
  const NativeContactsPage({
    super.key,
    required this.session,
    required this.onBack,
    required this.onOpenContact,
    required this.onStartPrivateChat,
    this.onOpenGroupChat,
    this.initialGroupPickMode = false,
    this.initialSelectedUserIds = const <int>{},
    this.lockedSelectedUserIds = const <int>{},
    this.initialSelectedNames = const <int, String>{},
    this.groupPickTitle = '创建群聊',
    this.groupPickSubtitle = '选择成员',
    this.minPickCount = 2,
    this.onPickCompleted,
    this.allowSelfInPickMode = false,
    this.onOpenGlobalSearch,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final ValueChanged<NativeContact> onOpenContact;
  final ValueChanged<int> onStartPrivateChat;
  final ValueChanged<NativeConversation>? onOpenGroupChat;
  final bool initialGroupPickMode;

  /// 进入建群多选时预勾选的成员（如私聊详情「+」带入的当前联系人）。
  final Set<int> initialSelectedUserIds;

  /// 不可取消勾选的成员（通常与 [initialSelectedUserIds] 中的发起人一致）。
  final Set<int> lockedSelectedUserIds;

  /// 预选成员展示名兜底（通讯录尚未加载完时用）。
  final Map<int, String> initialSelectedNames;

  /// 多选模式标题（如行政通知选人）。
  final String groupPickTitle;
  final String groupPickSubtitle;

  /// 完成多选所需最少人数；建群默认 2，行政通知等场景可设为 1。
  final int minPickCount;

  /// 非建群场景：点「完成」时回传已选 userId 与展示名，不再创建群聊。
  final void Function(Set<int> ids, Map<int, String> names)? onPickCompleted;

  /// 多选时是否允许勾选当前登录用户（如行政通知发给自己）。
  final bool allowSelfInPickMode;

  /// 顶栏搜索进入全局搜索；未传时仍展开本页联系人筛选。
  final VoidCallback? onOpenGlobalSearch;

  @override
  State<NativeContactsPage> createState() => _NativeContactsPageState();
}

class _NativeContactsPageState extends State<NativeContactsPage> {
  late final ContactService _service;
  late final ConversationService _convService;
  late final ConversationRealtimeService _realtime;
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  StreamSubscription<Set<int>>? _onlineSub;
  StreamSubscription<ConversationRealtimeEvent>? _rtSub;

  bool _loading = true;
  bool _searchOpen = false;
  DateTime? _searchCollapsedOutsideAt;
  bool _groupPickMode = false;
  bool _creating = false;
  bool _alphaMode = false;
  String? _activeAlphaPreview;
  final ScrollController _bodyScroll = ScrollController();
  final Map<String, GlobalKey> _alphaSectionKeys = <String, GlobalKey>{};
  String? _error;
  int _total = 0;
  List<NativeDepartment> _departments = const <NativeDepartment>[];
  List<NativeContact> _searchItems = const <NativeContact>[];
  List<NativeContact> _externalContacts = const <NativeContact>[];
  int _externalTotal = 0;
  Set<int> _onlineUsers = <int>{};
  Map<int, ImUserStatusValue> _imStatuses = <int, ImUserStatusValue>{};
  Set<int> _selectedUserIds = <int>{};

  /// 跨搜索保留已见过的联系人，避免已选成员头像/姓名退化成 userId。
  final Map<int, NativeContact> _knownContacts = <int, NativeContact>{};

  @override
  void initState() {
    super.initState();
    _groupPickMode = widget.initialGroupPickMode;
    if (_groupPickMode) {
      _selectedUserIds = _normalizedInitialSelected();
    }
    _seedInitialSelectedNames();
    _service = ContactService(session: widget.session);
    _convService = ConversationService(session: widget.session);
    _realtime = ConversationRealtimeHub.instance.of(widget.session);
    _load();
    _seedStatusesFromInboxCache();
    unawaited(_bootRealtime());
    unawaited(_hydrateSelfImStatus());
    unawaited(_hydratePeerStatuses());
    unawaited(_hydrateDirectoryStatuses());
  }

  @override
  void didUpdateWidget(covariant NativeContactsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialGroupPickMode != widget.initialGroupPickMode &&
        widget.initialGroupPickMode &&
        !_groupPickMode) {
      setState(() {
        _groupPickMode = true;
        _selectedUserIds = _normalizedInitialSelected();
      });
    } else if (widget.initialGroupPickMode &&
        (oldWidget.initialSelectedUserIds != widget.initialSelectedUserIds ||
            oldWidget.lockedSelectedUserIds != widget.lockedSelectedUserIds)) {
      setState(() {
        _selectedUserIds = {
          ..._selectedUserIds,
          ..._normalizedInitialSelected(),
        };
      });
    }
  }

  Set<int> _normalizedInitialSelected() {
    return widget.initialSelectedUserIds.where((id) {
      if (id <= 0) return false;
      if (widget.allowSelfInPickMode) return true;
      return id != widget.session.userId;
    }).toSet();
  }

  Set<int> get _lockedSelectedIds {
    return widget.lockedSelectedUserIds
        .where((id) => id > 0 && id != widget.session.userId)
        .toSet();
  }

  bool _isLockedSelected(int userId) => _lockedSelectedIds.contains(userId);

  @override
  void dispose() {
    _debounce?.cancel();
    _onlineSub?.cancel();
    _rtSub?.cancel();
    _searchController.dispose();
    _bodyScroll.dispose();
    super.dispose();
  }

  Future<void> _bootRealtime() async {
    try {
      await _realtime.connect();
      _onlineSub = _realtime.trackOnlineUsers((ids) {
        if (!mounted) return;
        setState(() => _onlineUsers = ids);
      });
      _rtSub = _realtime.events.listen(_onRealtimeEvent);
    } catch (_) {}
  }

  void _onRealtimeEvent(ConversationRealtimeEvent event) {
    if (event.type != 'im_status') return;
    final userId = (event.raw['userId'] as num?)?.toInt() ?? 0;
    final status = ImUserStatusCatalog.parse(
      status: event.raw['status']?.toString(),
      text: event.raw['text']?.toString(),
      icon: event.raw['icon']?.toString(),
      color: event.raw['color']?.toString(),
    );
    _putImStatus(userId, status);
  }

  void _putImStatus(int userId, ImUserStatusValue status) {
    if (userId <= 0 || !mounted) return;
    if (_imStatuses[userId] == status) return;
    setState(() {
      _imStatuses = Map<int, ImUserStatusValue>.from(_imStatuses)
        ..[userId] = status;
    });
  }

  bool _seedStatusesFromInboxCache() {
    final snap = ConversationInboxCache.instance.peek(widget.session.userId);
    if (snap == null) return false;
    final next = Map<int, ImUserStatusValue>.from(_imStatuses);
    var changed = false;
    for (final item in snap.conversations) {
      if (!item.isPrivate || item.isSelfMemo) continue;
      final peerId = item.peerUserId ?? 0;
      if (peerId <= 0 || next.containsKey(peerId)) continue;
      final status = ImUserStatusCatalog.parse(
        status: item.peerImStatus,
        text: item.peerImStatusText,
        icon: item.peerImStatusIcon,
        color: item.peerImStatusColor,
      );
      if (!status.showsBadge) continue;
      next[peerId] = status;
      changed = true;
    }
    if (changed) {
      _imStatuses = next;
    }
    return changed;
  }

  Future<void> _hydrateSelfImStatus() async {
    try {
      final status = await _convService.fetchImStatus();
      _putImStatus(widget.session.userId, status);
    } catch (_) {}
  }

  Future<void> _hydrateDirectoryStatuses() async {
    try {
      final rows = await _convService.fetchImStatusDirectory();
      if (!mounted) return;
      setState(() => _imStatuses = rows);
    } catch (_) {}
  }

  Future<void> _hydratePeerStatuses() async {
    try {
      final rows = await _convService.fetchConversations();
      if (!mounted) return;
      final incoming = <int, ImUserStatusValue>{};
      for (final item in rows) {
        if (!item.isPrivate || item.isSelfMemo) continue;
        final peerId = item.peerUserId ?? 0;
        if (peerId <= 0) continue;
        final status = ImUserStatusCatalog.parse(
          status: item.peerImStatus,
          text: item.peerImStatusText,
          icon: item.peerImStatusIcon,
          color: item.peerImStatusColor,
        );
        if (!status.showsBadge) continue;
        incoming[peerId] = status;
      }
      if (incoming.isEmpty) return;
      setState(() {
        final next = Map<int, ImUserStatusValue>.from(_imStatuses);
        var changed = false;
        for (final entry in incoming.entries) {
          if (next.containsKey(entry.key)) continue;
          next[entry.key] = entry.value;
          changed = true;
        }
        if (changed) _imStatuses = next;
      });
    } catch (_) {}
  }

  NativeContact _withLiveStatus(NativeContact contact) {
    final live = _imStatuses[contact.userId];
    if (live == null) return contact;
    return contact.copyWith(
      imStatus: live.key,
      imStatusText: live.text,
      imStatusIcon: live.icon,
      imStatusColor: live.color,
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final keyword = _searchController.text;
      final data = await _service.fetchOrgContacts(keyword: keyword);
      final external = keyword.trim().isEmpty
          ? await _service.fetchExternalContacts()
          : await _service.fetchExternalContacts(keyword: keyword);
      if (!mounted) return;
      final searching = keyword.trim().isNotEmpty;
      setState(() {
        _total = data.total;
        _departments = data.departments;
        if (searching) {
          final seen = <int>{};
          _searchItems = [
            ...data.searchItems,
            ...external,
          ].where((c) => seen.add(c.userId)).toList(growable: false);
        } else {
          _searchItems = data.searchItems;
        }
        _externalContacts = external;
        _externalTotal = external.length;
        _rememberContacts(data.searchItems);
        _rememberDepartments(data.departments);
        _rememberContacts(external);
        _seedStatusesFromInboxCache();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(e);
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _enterGroupPickMode() {
    setState(() {
      _groupPickMode = true;
      _selectedUserIds = <int>{};
      _searchOpen = true;
    });
  }

  void _handleBack() {
    if (_groupPickMode && !widget.initialGroupPickMode) {
      setState(() {
        _groupPickMode = false;
        _selectedUserIds = <int>{};
        _creating = false;
      });
      return;
    }
    widget.onBack();
  }

  void _toggleSelected(NativeContact contact) {
    if (!contact.enabled || contact.userId <= 0) {
      return;
    }
    if (!widget.allowSelfInPickMode &&
        contact.userId == widget.session.userId) {
      return;
    }
    _rememberContacts([contact]);
    if (_selectedUserIds.contains(contact.userId)) {
      if (_isLockedSelected(contact.userId)) {
        showDunesToast(context, '当前会话联系人不可移除');
        return;
      }
      setState(() {
        _selectedUserIds = Set<int>.from(_selectedUserIds)
          ..remove(contact.userId);
      });
      return;
    }
    setState(() {
      _selectedUserIds = {..._selectedUserIds, contact.userId};
    });
  }

  void _removeSelected(int userId) {
    if (_isLockedSelected(userId)) {
      showDunesToast(context, '当前会话联系人不可移除', kind: DunesToastKind.normal);
      return;
    }
    setState(() => _selectedUserIds.remove(userId));
  }

  List<NativeContact> _allSelectableContacts() {
    final all = <NativeContact>[];
    bool selectable(NativeContact c) {
      if (!c.enabled || c.userId <= 0) return false;
      if (widget.allowSelfInPickMode) return true;
      return c.userId != widget.session.userId;
    }

    void walk(NativeDepartment dep) {
      all.addAll(dep.users.where(selectable));
      for (final child in dep.children) {
        walk(child);
      }
    }

    for (final dep in _departments) {
      walk(dep);
    }
    for (final c in _externalContacts) {
      if (selectable(c)) {
        all.add(c);
      }
    }
    final seen = <int>{};
    return all.where((c) => seen.add(c.userId)).toList(growable: false);
  }

  void _seedInitialSelectedNames() {
    widget.initialSelectedNames.forEach((id, name) {
      if (id <= 0 || _knownContacts.containsKey(id)) return;
      final trimmed = name.trim();
      if (trimmed.isEmpty) return;
      _knownContacts[id] = NativeContact(userId: id, displayName: trimmed);
    });
  }

  void _rememberContacts(Iterable<NativeContact> rows) {
    for (final c in rows) {
      if (c.userId > 0) _knownContacts[c.userId] = c;
    }
  }

  void _rememberDepartments(List<NativeDepartment> deps) {
    for (final d in deps) {
      _rememberContacts(d.users);
      _rememberDepartments(d.children);
    }
  }

  NativeContact? _contactById(int userId) {
    final cached = _knownContacts[userId];
    if (cached != null) return cached;
    for (final c in _searchItems) {
      if (c.userId == userId) {
        _rememberContacts([c]);
        return c;
      }
    }
    for (final c in _externalContacts) {
      if (c.userId == userId) {
        _rememberContacts([c]);
        return c;
      }
    }
    NativeContact? hit;
    void walk(NativeDepartment dep) {
      for (final c in dep.users) {
        if (c.userId == userId) {
          hit = c;
          return;
        }
      }
      for (final child in dep.children) {
        if (hit != null) return;
        walk(child);
      }
    }

    for (final dep in _departments) {
      if (hit != null) break;
      walk(dep);
    }
    if (hit != null) {
      _rememberContacts([hit!]);
      return hit;
    }
    final fallbackName = (widget.initialSelectedNames[userId] ?? '').trim();
    if (fallbackName.isEmpty) return null;
    return NativeContact(userId: userId, displayName: fallbackName);
  }

  void _selectAllMembers() {
    final contacts = _allSelectableContacts();
    _rememberContacts(contacts);
    setState(() {
      _selectedUserIds = contacts
          .map((c) => c.userId)
          .where((id) => id > 0)
          .toSet();
    });
  }

  void _clearSelected() {
    setState(() => _selectedUserIds = Set<int>.from(_lockedSelectedIds));
  }

  Future<void> _showSelectedMembersSheet() async {
    if (_selectedUserIds.isEmpty) {
      showDunesToast(context, '请先选择群成员');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return _SelectedMembersSheet(
          selectedUserIds: _selectedUserIds,
          resolveContact: _contactById,
          avatarService: _convService,
          onRemove: (userId) {
            _removeSelected(userId);
            if (_selectedUserIds.isEmpty && sheetContext.mounted) {
              Navigator.pop(sheetContext);
            }
          },
          onDone: () => Navigator.pop(sheetContext),
        );
      },
    );
  }

  Future<void> _startPrivateChat(NativeContact contact) async {
    if (contact.userId <= 0) return;
    if (contact.userId == widget.session.userId) {
      showDunesToast(context, '不能与自己发起私聊', kind: DunesToastKind.error);
      return;
    }
    // 不预先创建服务端会话：首次发消息再建，避免对方未收到消息就看到空会话。
    widget.onStartPrivateChat(contact.userId);
  }

  Future<void> _confirmGroupPick() async {
    if (widget.onPickCompleted != null) {
      final ids = _selectedUserIds.where((id) {
        if (id <= 0) return false;
        if (widget.allowSelfInPickMode) return true;
        return id != widget.session.userId;
      }).toSet();
      if (ids.length < widget.minPickCount) {
        showDunesToast(
          context,
          widget.minPickCount <= 1
              ? '请至少选择一位接收人'
              : '群聊至少选择 ${widget.minPickCount} 位同事',
          kind: DunesToastKind.error,
        );
        return;
      }
      final names = <int, String>{
        for (final id in ids)
          id:
              _contactById(id)?.displayName ??
              widget.initialSelectedNames[id] ??
              '成员',
      };
      widget.onPickCompleted!(ids, names);
      return;
    }
    await _createGroupChat();
  }

  Future<void> _createGroupChat() async {
    if (_creating) return;
    final onOpenGroup = widget.onOpenGroupChat;
    if (onOpenGroup == null) {
      showDunesToast(context, '暂不支持创建群聊', kind: DunesToastKind.error);
      return;
    }
    final ids = _selectedUserIds
        .where((id) => id > 0 && id != widget.session.userId)
        .toList(growable: false);
    if (ids.length < widget.minPickCount) {
      showDunesToast(
        context,
        '群聊至少选择 ${widget.minPickCount} 位同事',
        kind: DunesToastKind.error,
      );
      return;
    }
    final previewNames = ids
        .take(3)
        .map((id) => _contactById(id)?.displayName ?? '成员')
        .join('、');
    final more = ids.length > 3 ? ' 等' : '';
    final groupType = await showCreateGroupTypeDialog(
      context,
      membersText: '将与 $previewNames$more共 ${ids.length} 人创建群聊，是否继续？',
    );
    if (groupType == null || !mounted) return;
    setState(() => _creating = true);
    try {
      final title = ids
          .take(3)
          .map((id) => _contactById(id)?.displayName ?? '成员')
          .join('、');
      final conversation = await _convService.createConversation(
        kind: groupType.kind,
        memberUserIds: ids,
        title: title.isEmpty ? '群聊' : title,
        replySla: groupType.replySla,
      );
      if (!mounted) return;
      if (conversation == null) throw Exception('创建群聊失败');
      setState(() {
        _groupPickMode = false;
        _selectedUserIds = <int>{};
      });
      onOpenGroup(conversation);
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '创建群聊失败：${friendlyErrorText(e)}',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: GestureDetector(
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          behavior: HitTestBehavior.translucent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
                child: ContactsHeader(
                  total: _total,
                  onBack: _handleBack,
                  searchOpen: _searchOpen,
                  groupPickMode: _groupPickMode,
                  groupPickTitle: widget.groupPickTitle,
                  groupPickSubtitle: widget.groupPickSubtitle,
                  creating: _creating,
                  onCreateGroup:
                      widget.onOpenGroupChat == null ||
                          widget.onPickCompleted != null
                      ? null
                      : _enterGroupPickMode,
                  onConfirmCreate: _confirmGroupPick,
                  onToggleSearch: () {
                    if (!_groupPickMode && widget.onOpenGlobalSearch != null) {
                      widget.onOpenGlobalSearch!();
                      return;
                    }
                    final closedAt = _searchCollapsedOutsideAt;
                    if (!_searchOpen &&
                        closedAt != null &&
                        DateTime.now().difference(closedAt) <
                            const Duration(milliseconds: 250)) {
                      _searchCollapsedOutsideAt = null;
                      return;
                    }
                    setState(() {
                      _searchOpen = !_searchOpen;
                      if (!_searchOpen) {
                        FocusManager.instance.primaryFocus?.unfocus();
                      }
                    });
                  },
                ),
              ),
              if (_searchOpen || _groupPickMode)
                TapRegion(
                  onTapOutside: (_) {
                    FocusManager.instance.primaryFocus?.unfocus();
                    if (!_groupPickMode &&
                        _searchOpen &&
                        _searchController.text.trim().isEmpty) {
                      _searchCollapsedOutsideAt = DateTime.now();
                      setState(() => _searchOpen = false);
                    }
                  },
                  child: ColoredBox(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.bgApp,
                      role: DunesColorRole.surface,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            context,
                            Colors.white,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: _onSearchChanged,
                                autofocus: _searchOpen && !_groupPickMode,
                                style: DunesTypography.sans(
                                  fontSize: 14,
                                  context: context,
                                ),
                                textInputAction: TextInputAction.search,
                                decoration: InputDecoration(
                                  isDense: true,
                                  border: InputBorder.none,
                                  hintText: '搜索姓名',
                                  hintStyle: DunesTypography.sans(
                                    fontSize: 14,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    ),
                                    context: context,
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
              if (_groupPickMode) ...[
                _SelectedMembersBar(
                  selectedUserIds: _selectedUserIds.toList()..sort(),
                  resolveContact: _contactById,
                  avatarService: _convService,
                  onRemove: _removeSelected,
                ),
                _BulkSelectBar(
                  onShowList: _showSelectedMembersSheet,
                  onSelectAll: _selectAllMembers,
                  onClearAll: _clearSelected,
                ),
              ],
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const DunesListSkeleton();
    }
    if (_error != null) {
      return AssistantEmptyCard(
        icon: Icons.cloud_off_rounded,
        title: '通讯录加载失败',
        subtitle: _error!,
        accent: const Color(0xFFFF5B61),
        actionLabel: '重试',
        onAction: _load,
      );
    }

    final searching = _searchController.text.trim().isNotEmpty;
    final alphaGroups = (!searching && _alphaMode && _departments.isNotEmpty)
        ? _buildAlphaGroups()
        : const <MapEntry<String, List<NativeContact>>>[];
    final alphaLetters = alphaGroups.map((e) => e.key).toList(growable: false);

    final listView = RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        controller: _bodyScroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          0,
          0,
          !searching && _alphaMode && alphaLetters.isNotEmpty ? 22 : 0,
          24,
        ),
        children: [
          Row(
            children: [
              Expanded(child: OrgSectionLabel(total: _total)),
              if (!searching && _departments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _ContactsViewModeToggle(
                    alphaMode: _alphaMode,
                    onChanged: (v) {
                      if (_alphaMode == v) return;
                      HapticFeedback.selectionClick();
                      setState(() {
                        _alphaMode = v;
                        _activeAlphaPreview = null;
                      });
                    },
                  ),
                ),
            ],
          ),
          if (searching) ...[
            if (_searchItems.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    '无匹配联系人',
                    style: TextStyle(
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                ),
              )
            else
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _searchItems.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 66,
                          color: DunesColors.resolve(
                            context,
                            Color(0xFFF0F1F3),
                            role: DunesColorRole.border,
                          ),
                        ),
                      ContactRowTile(
                        contact: _searchItems[i],
                        currentUserId: widget.session.userId,
                        showOnline: _onlineUsers.contains(
                          _searchItems[i].userId,
                        ),
                        imStatus: _imStatuses[_searchItems[i].userId],
                        onOpenProfile: () => widget.onOpenContact(
                          _withLiveStatus(_searchItems[i]),
                        ),
                        onMessage: () => _startPrivateChat(_searchItems[i]),
                        avatarService: _convService,
                        pickMode: _groupPickMode,
                        selected: _selectedUserIds.contains(
                          _searchItems[i].userId,
                        ),
                        onToggleSelect: () => _toggleSelected(_searchItems[i]),
                        allowSelfInPickMode: widget.allowSelfInPickMode,
                      ),
                    ],
                  ],
                ),
              ),
          ] else if (_departments.isEmpty)
            Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  '暂无组织数据',
                  style: TextStyle(
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ),
            )
          else if (_alphaMode)
            for (final group in alphaGroups) ...[
              Padding(
                key: _alphaSectionKeys.putIfAbsent(group.key, GlobalKey.new),
                padding: const EdgeInsets.fromLTRB(18, 10, 14, 4),
                child: Text(
                  group.key,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.brandPurple),
                    context: context,
                  ),
                ),
              ),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < group.value.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 66,
                          color: DunesColors.resolve(
                            context,
                            Color(0xFFF0F1F3),
                            role: DunesColorRole.border,
                          ),
                        ),
                      ContactRowTile(
                        contact: group.value[i],
                        currentUserId: widget.session.userId,
                        showOnline: _onlineUsers.contains(
                          group.value[i].userId,
                        ),
                        imStatus: _imStatuses[group.value[i].userId],
                        onOpenProfile: () => widget.onOpenContact(
                          _withLiveStatus(group.value[i]),
                        ),
                        onMessage: () => _startPrivateChat(group.value[i]),
                        avatarService: _convService,
                        pickMode: _groupPickMode,
                        selected: _selectedUserIds.contains(
                          group.value[i].userId,
                        ),
                        onToggleSelect: () => _toggleSelected(group.value[i]),
                        allowSelfInPickMode: widget.allowSelfInPickMode,
                      ),
                    ],
                  ],
                ),
              ),
            ]
          else
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _departments.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFF0F1F3),
                          role: DunesColorRole.border,
                        ),
                      ),
                    DeptBlockTile(
                      department: _departments[i],
                      currentUserId: widget.session.userId,
                      onlineUsers: _onlineUsers,
                      imStatuses: _imStatuses,
                      onOpenContact: (c) =>
                          widget.onOpenContact(_withLiveStatus(c)),
                      onMessageContact: _startPrivateChat,
                      avatarService: _convService,
                      pickMode: _groupPickMode,
                      selectedUserIds: _selectedUserIds,
                      onToggleContact: _toggleSelected,
                      allowSelfInPickMode: widget.allowSelfInPickMode,
                    ),
                  ],
                ],
              ),
            ),
          if (!searching && _externalContacts.isNotEmpty) ...[
            ExternalSectionLabel(total: _externalTotal),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _externalContacts.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 66,
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFF0F1F3),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ContactRowTile(
                      contact: _externalContacts[i],
                      currentUserId: widget.session.userId,
                      showOnline: _onlineUsers.contains(
                        _externalContacts[i].userId,
                      ),
                      imStatus: _imStatuses[_externalContacts[i].userId],
                      onOpenProfile: () => widget.onOpenContact(
                        _withLiveStatus(_externalContacts[i]),
                      ),
                      onMessage: () => _startPrivateChat(_externalContacts[i]),
                      avatarService: _convService,
                      pickMode: _groupPickMode,
                      selected: _selectedUserIds.contains(
                        _externalContacts[i].userId,
                      ),
                      onToggleSelect: () =>
                          _toggleSelected(_externalContacts[i]),
                      allowSelfInPickMode: widget.allowSelfInPickMode,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );

    if (searching || !_alphaMode || alphaLetters.isEmpty) {
      return listView;
    }
    return Stack(
      children: [
        listView,
        Positioned(
          right: 2,
          top: 44,
          bottom: 24,
          child: Center(
            child: _ContactsAlphaIndexBar(
              letters: alphaLetters,
              activeLetter: _activeAlphaPreview,
              onSelectLetter: _jumpToAlphaLetter,
              onScrubEnd: () {
                if (mounted) setState(() => _activeAlphaPreview = null);
              },
            ),
          ),
        ),
        if (_activeAlphaPreview != null)
          IgnorePointer(
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurple,
                  ).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x28000000),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  _activeAlphaPreview!,
                  style: DunesTypography.sans(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    context: context,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<MapEntry<String, List<NativeContact>>> _buildAlphaGroups() {
    final byId = <int, NativeContact>{};
    void collect(NativeDepartment d) {
      for (final m in d.users) {
        byId.putIfAbsent(m.userId, () => m);
      }
      for (final child in d.children) {
        collect(child);
      }
    }

    for (final d in _departments) {
      collect(d);
    }
    final groups = <String, List<NativeContact>>{};
    for (final c in byId.values) {
      final letter = _contactInitialLetter(c.displayName);
      groups.putIfAbsent(letter, () => <NativeContact>[]).add(c);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (a == '#') return 1;
        if (b == '#') return -1;
        return a.compareTo(b);
      });
    return [
      for (final k in keys)
        MapEntry(
          k,
          groups[k]!..sort((a, b) => a.displayName.compareTo(b.displayName)),
        ),
    ];
  }

  void _jumpToAlphaLetter(String letter) {
    if (_activeAlphaPreview != letter) {
      HapticFeedback.selectionClick();
      setState(() => _activeAlphaPreview = letter);
    }
    final key = _alphaSectionKeys[letter];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      );
    }
  }
}

class _SelectedMembersSheet extends StatefulWidget {
  const _SelectedMembersSheet({
    required this.selectedUserIds,
    required this.resolveContact,
    required this.avatarService,
    required this.onRemove,
    required this.onDone,
  });

  final Set<int> selectedUserIds;
  final NativeContact? Function(int userId) resolveContact;
  final ConversationService avatarService;
  final ValueChanged<int> onRemove;
  final VoidCallback onDone;

  @override
  State<_SelectedMembersSheet> createState() => _SelectedMembersSheetState();
}

class _SelectedMembersSheetState extends State<_SelectedMembersSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<int> _filteredIds() {
    final ids = widget.selectedUserIds.toList()..sort();
    final q = _keyword.trim().toLowerCase();
    if (q.isEmpty) return ids;
    return ids
        .where((id) {
          final name = (widget.resolveContact(id)?.displayName ?? '$id')
              .trim()
              .toLowerCase();
          return name.contains(q);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final ids = _filteredIds();
    final total = widget.selectedUserIds.length;
    final maxH = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFD5D7DE),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _keyword.trim().isEmpty
                            ? '已选成员（$total）'
                            : '已选成员（${ids.length}/$total）',
                        style: DunesTypography.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onDone,
                      child: Text(
                        '完成',
                        style: DunesTypography.sans(
                          fontSize: 14,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF7B5CD8),
                          ),
                          context: context,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _keyword = v),
                  style: DunesTypography.sans(fontSize: 14, context: context),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索已选成员姓名',
                    hintStyle: DunesTypography.sans(
                      fontSize: 14,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 20,
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFF9CA3AF),
                      ),
                    ),
                    suffixIcon: _keyword.trim().isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _keyword = '');
                            },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                    filled: true,
                    fillColor: DunesColors.resolve(
                      context,
                      DunesColors.bgApp,
                      role: DunesColorRole.surface,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              Divider(
                height: 1,
                color: DunesColors.resolve(
                  context,
                  Color(0xFFE8E9ED),
                  role: DunesColorRole.border,
                ),
              ),
              Flexible(
                child: ids.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          _keyword.trim().isEmpty ? '暂无已选成员' : '未找到匹配成员',
                          style: DunesTypography.sans(
                            fontSize: 14,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                            context: context,
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 4, 12, 16),
                        itemCount: ids.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: DunesColors.resolve(
                            context,
                            Color(0xFFF0F1F5),
                            role: DunesColorRole.border,
                          ),
                        ),
                        itemBuilder: (context, index) {
                          final id = ids[index];
                          final contact = widget.resolveContact(id);
                          final name = contact?.displayName ?? '$id';
                          final subtitle = [
                            if ((contact?.title ?? '').trim().isNotEmpty)
                              contact!.title!.trim(),
                            if ((contact?.department ?? '').trim().isNotEmpty)
                              contact!.department!.trim(),
                          ].join(' · ');
                          final initial = name.trim().isEmpty
                              ? '?'
                              : String.fromCharCode(name.runes.first);
                          return InkWell(
                            onTap: () {
                              widget.onRemove(id);
                              setState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  ImUserAvatar(
                                    initial: initial,
                                    seed: id,
                                    size: 40,
                                    avatarPreset: contact?.avatarPreset,
                                    avatarObjectKey: contact?.avatarObjectKey,
                                    avatarService: widget.avatarService,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: DunesTypography.sans(
                                            fontSize: 15,
                                            color: DunesColors.resolve(
                                              context,
                                              DunesColors.text,
                                            ),
                                            context: context,
                                          ),
                                        ),
                                        if (subtitle.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: DunesTypography.sans(
                                              fontSize: 12,
                                              color: DunesColors.resolve(
                                                context,
                                                DunesColors.text3,
                                              ),
                                              context: context,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: DunesColors.resolveNullable(
                                        context,
                                        Color(0xFF9CA3AF),
                                        role: DunesColorRole.surface,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.close,
                                      size: 14,
                                      color: DunesColors.resolve(
                                        context,
                                        Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedMembersBar extends StatelessWidget {
  const _SelectedMembersBar({
    required this.selectedUserIds,
    required this.resolveContact,
    required this.avatarService,
    required this.onRemove,
  });

  final List<int> selectedUserIds;
  final NativeContact? Function(int userId) resolveContact;
  final ConversationService avatarService;
  final ValueChanged<int> onRemove;

  String _initial(String? name) {
    final t = (name ?? '').trim();
    if (t.isEmpty) return '?';
    return String.fromCharCode(t.runes.first);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              Color(0xFFE8E9ED),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: selectedUserIds.isEmpty
          ? Text(
              '请选择群成员',
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final id in selectedUserIds)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: GestureDetector(
                        onTap: () => onRemove(id),
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ImUserAvatar(
                                  initial: _initial(
                                    resolveContact(id)?.displayName,
                                  ),
                                  seed: id,
                                  size: 40,
                                  avatarPreset: resolveContact(
                                    id,
                                  )?.avatarPreset,
                                  avatarObjectKey: resolveContact(
                                    id,
                                  )?.avatarObjectKey,
                                  avatarService: avatarService,
                                ),
                                Positioned(
                                  right: -2,
                                  top: -2,
                                  child: Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: DunesColors.resolveNullable(
                                        context,
                                        Color(0xFF9CA3AF),
                                        role: DunesColorRole.surface,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.close,
                                      size: 11,
                                      color: DunesColors.resolve(
                                        context,
                                        Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 48,
                              child: Text(
                                resolveContact(id)?.displayName ?? '$id',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: DunesTypography.sans(
                                  fontSize: 11,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                  context: context,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _BulkSelectBar extends StatelessWidget {
  const _BulkSelectBar({
    required this.onShowList,
    required this.onSelectAll,
    required this.onClearAll,
  });

  final VoidCallback onShowList;
  final VoidCallback onSelectAll;
  final VoidCallback onClearAll;

  ButtonStyle _outlineStyle(BuildContext context) => OutlinedButton.styleFrom(
    side: BorderSide(
      color: DunesColors.resolve(
        context,
        const Color(0xFFE0E1E6),
        role: DunesColorRole.border,
      ),
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  );

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            OutlinedButton(
              onPressed: onSelectAll,
              style: _outlineStyle(context),
              child: Text(
                '全选',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: onClearAll,
              style: _outlineStyle(context),
              child: Text(
                '清空已选',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: onShowList,
              style: _outlineStyle(context),
              child: Text(
                '列表显示',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContactsViewModeToggle extends StatelessWidget {
  const _ContactsViewModeToggle({
    required this.alphaMode,
    required this.onChanged,
  });

  final bool alphaMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final bg = DunesColors.resolve(
      context,
      const Color(0xFFE9E9F0),
      role: DunesColorRole.surface,
    );
    final activeBg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final muted = DunesColors.resolve(context, DunesColors.text3);

    Widget pill(String label, bool selected, VoidCallback onTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? accent : muted,
              context: context,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pill('按部门', !alphaMode, () => onChanged(false)),
          pill('按姓名', alphaMode, () => onChanged(true)),
        ],
      ),
    );
  }
}

class _ContactsAlphaIndexBar extends StatelessWidget {
  const _ContactsAlphaIndexBar({
    required this.letters,
    required this.activeLetter,
    required this.onSelectLetter,
    required this.onScrubEnd,
  });

  final List<String> letters;
  final String? activeLetter;
  final ValueChanged<String> onSelectLetter;
  final VoidCallback onScrubEnd;

  static const double _itemHeight = 18.0;

  void _handleDy(double localY) {
    if (letters.isEmpty) return;
    final idx = (localY / _itemHeight).floor().clamp(0, letters.length - 1);
    onSelectLetter(letters[idx]);
  }

  @override
  Widget build(BuildContext context) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) => _handleDy(d.localPosition.dy),
      onVerticalDragUpdate: (d) => _handleDy(d.localPosition.dy),
      onVerticalDragEnd: (_) => onScrubEnd(),
      onVerticalDragCancel: onScrubEnd,
      onTapUp: (_) => onScrubEnd(),
      child: Container(
        width: 22,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ).withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final letter in letters)
              SizedBox(
                height: _itemHeight,
                child: Center(
                  child: Container(
                    width: 15,
                    height: 15,
                    decoration: letter == activeLetter
                        ? BoxDecoration(color: accent, shape: BoxShape.circle)
                        : null,
                    alignment: Alignment.center,
                    child: Text(
                      letter,
                      style: DunesTypography.sans(
                        fontSize: 10,
                        fontWeight: letter == activeLetter
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: letter == activeLetter ? Colors.white : muted,
                        context: context,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const Map<String, String> _commonZhInitials = <String, String>{
  'A': '阿艾安敖',
  'B': '白班包鲍毕边卜薄贝',
  'C': '蔡曹岑常陈程池崔柴车成迟楚丛',
  'D': '戴邓丁董杜段党狄窦刁东都',
  'E': '鄂',
  'F': '范方房费冯符傅樊封丰付',
  'G': '高葛耿龚巩谷顾关管郭甘盖戈古桂国',
  'H': '韩郝何贺洪侯胡华黄霍海杭和衡红候花怀桓皇惠',
  'J': '姬吉纪季贾简江姜蒋金靳焦景井鞠居贾纪',
  'K': '康柯孔寇蒯邝况',
  'L': '赖蓝郎劳乐雷黎李连廉梁廖林凌刘柳龙卢鲁陆路吕罗骆兰冷励厉利励',
  'M': '马麦毛茅梅孟米苗闵明莫牟穆满蒙',
  'N': '倪聂宁牛农南那',
  'O': '欧',
  'P': '潘庞裴彭皮平蒲浦朴',
  'Q': '戚齐祁钱强乔秦邱秋屈瞿全权曲阙',
  'R': '冉饶任荣容阮芮茹',
  'S': '沙单商邵申沈盛施石时史司宋苏孙舒束帅双水司马',
  'T': '谈谭汤唐陶滕田童涂屠邰',
  'W': '万汪王危韦卫魏温文闻翁巫吴伍武务乌',
  'X': '奚席夏鲜肖萧谢辛邢熊徐许薛荀向项解',
  'Y': '严颜阎闫燕杨阳姚叶易殷尹印应雍尤游于余俞虞宇郁喻袁岳云乐',
  'Z': '臧曾查翟詹张章赵甄郑钟周朱诸祝庄卓宗邹左祖',
};

String _contactInitialLetter(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '#';
  final first = trimmed[0].toUpperCase();
  final code = first.codeUnitAt(0);
  if (code >= 65 && code <= 90) return first;
  for (final entry in _commonZhInitials.entries) {
    if (entry.value.contains(first)) return entry.key;
  }
  return '#';
}

import 'dart:ui';

import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import '../chat/user_avatar_widget.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import 'permission_console_service.dart';

const _kBrandPurple = Color(0xFF7045B2);
const _kRiskRed = Color(0xFFDC2626);
const _kRiskAmber = Color(0xFFD97706);

enum _ConsoleTab { byFeature, byPerson, audit }

class NativePermissionConsolePage extends StatefulWidget {
  const NativePermissionConsolePage({
    super.key,
    required this.session,
    this.embedded = false,
    this.onBack,
  });

  final AuthSession session;
  final bool embedded;
  final VoidCallback? onBack;

  @override
  State<NativePermissionConsolePage> createState() =>
      _NativePermissionConsolePageState();
}

class _NativePermissionConsolePageState
    extends State<NativePermissionConsolePage> {
  late final PermissionConsoleService _service = PermissionConsoleService(
    widget.session,
  );
  late final ConversationService _avatarService = ConversationService(
    session: widget.session,
  );

  _ConsoleTab _tab = _ConsoleTab.byFeature;
  bool _loading = true;
  bool _isPreviewMode = false;
  String? _error;
  List<PermissionUserItem> _users = const [];
  List<PermissionAuditItem> _audits = const [];
  bool _loadingAudit = false;

  // By-feature state
  String _selectedDomainId = 'all';
  final TextEditingController _featureSearchCtrl = TextEditingController();
  String _featureQuery = '';
  String _selectedPermKey = kPermissionDefs.first.key;
  String _tag4FilterScope = 'all_non_self'; // 'all_non_self' | 'all' | 'team' | 'self' | 'none'
  String _weeklyReportFilterScope = 'active'; // 'active' | 'boss' | 'leader' | 'none'

  // By-person state
  final TextEditingController _personSearchCtrl = TextEditingController();
  String _personQuery = '';
  int? _selectedUserId;

  @override
  void dispose() {
    _featureSearchCtrl.dispose();
    _personSearchCtrl.dispose();
    super.dispose();
  }

  // In-flight toggle keys to prevent double clicks: "$userId:$permKey"
  final Set<String> _busyKeys = <String>{};

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  Future<void> _loadOverview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await _service.fetchOverview();
      if (!mounted) return;
      setState(() {
        _users = users;
        _isPreviewMode = false;
        _loading = false;
        if (_selectedUserId == null && users.isNotEmpty) {
          _selectedUserId = users.first.id;
        } else if (_selectedUserId != null &&
            !users.any((u) => u.id == _selectedUserId) &&
            users.isNotEmpty) {
          _selectedUserId = users.first.id;
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      if (msg.contains('not migrated') ||
          msg.contains('501') ||
          msg.contains('404')) {
        final demo = _buildPreviewUsers();
        setState(() {
          _users = demo;
          _audits = _buildPreviewAudits();
          _isPreviewMode = true;
          _error = null;
          _loading = false;
          _selectedUserId = demo.first.id;
        });
        return;
      }
      setState(() {
        _error = msg;
        _loading = false;
      });
    }
  }

  Future<void> _loadAudit() async {
    if (_isPreviewMode) return;
    setState(() => _loadingAudit = true);
    try {
      final items = await _service.fetchAudit();
      if (!mounted) return;
      setState(() {
        _audits = items;
        _loadingAudit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingAudit = false);
      showDunesToast(context, '加载变更记录失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  PermissionDef get _selectedDef => kPermissionDefs.firstWhere(
        (d) => d.key == _selectedPermKey,
        orElse: () => kPermissionDefs.first,
      );

  PermissionUserItem? get _selectedUser {
    if (_selectedUserId == null) return _users.isEmpty ? null : _users.first;
    for (final u in _users) {
      if (u.id == _selectedUserId) return u;
    }
    return _users.isEmpty ? null : _users.first;
  }

  List<PermissionUserItem> _authorizedUsersFor(PermissionDef def) {
    if (def.isTag4Scope) {
      return _users
          .where((u) => u.tag4Scope == 'all' || u.tag4Scope == 'team')
          .toList(growable: false);
    }
    if (def.isWeeklyReportScope) {
      return _users
          .where(
            (u) =>
                u.dunesWeeklyReportScope == 'boss' ||
                u.dunesWeeklyReportScope == 'leader',
          )
          .toList(growable: false);
    }
    return _users.where((u) => u.boolValueFor(def)).toList(growable: false);
  }

  List<PermissionDef> get _filteredDefs {
    final q = _featureQuery.trim().toLowerCase();
    return kPermissionDefs.where((d) {
      if (_selectedDomainId != 'all' && d.domainId != _selectedDomainId) {
        return false;
      }
      if (q.isEmpty) return true;
      return d.label.toLowerCase().contains(q) ||
          d.description.toLowerCase().contains(q) ||
          d.key.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  List<PermissionUserItem> get _filteredUsers {
    final q = _personQuery.trim().toLowerCase();
    if (q.isEmpty) return _users;
    return _users.where((u) {
      return u.nameOrFallback.toLowerCase().contains(q) ||
          u.departmentName.toLowerCase().contains(q) ||
          u.title.toLowerCase().contains(q) ||
          u.phone.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  Future<void> _toggleSingle(
    PermissionUserItem user,
    PermissionDef def,
    dynamic nextValue,
  ) async {
    final busyId = '${user.id}:${def.key}';
    if (_busyKeys.contains(busyId)) return;

    final prevUsers = _users;
    setState(() {
      _busyKeys.add(busyId);
      _users = _users
          .map((u) => u.id == user.id ? u.withUpdated(def.key, nextValue) : u)
          .toList(growable: false);
    });

    try {
      if (!_isPreviewMode) {
        await _service.toggleUsers(
          userIds: [user.id],
          key: def.key,
          value: nextValue,
        );
      } else {
        final oldVal = def.isTag4Scope
            ? (kTag4ScopeLabels[user.tag4Scope] ?? user.tag4Scope)
            : def.isWeeklyReportScope
                ? (kWeeklyReportScopeLabels[user.dunesWeeklyReportScope] ??
                    user.dunesWeeklyReportScope)
                : (user.boolValueFor(def) ? '开启' : '关闭');
        final newVal = def.isTag4Scope
            ? (kTag4ScopeLabels[nextValue.toString()] ?? nextValue.toString())
            : def.isWeeklyReportScope
                ? (kWeeklyReportScopeLabels[nextValue.toString()] ??
                    nextValue.toString())
                : (nextValue == true ? '开启' : '关闭');
        _audits = [
          PermissionAuditItem(
            id: DateTime.now().millisecondsSinceEpoch,
            operatorName: widget.session.displayName ?? '当前管理员',
            targetUserName: user.nameOrFallback,
            permissionKey: def.key,
            permissionLabel: def.label,
            oldValue: oldVal,
            newValue: newVal,
            action: 'toggle',
            createdAt: '刚刚',
          ),
          ..._audits,
        ];
      }
      if (!mounted) return;
      final valLabel = def.isTag4Scope
          ? (kTag4ScopeLabels[nextValue.toString()] ?? nextValue.toString())
          : def.isWeeklyReportScope
              ? (kWeeklyReportScopeLabels[nextValue.toString()] ??
                  nextValue.toString())
              : (nextValue == true ? '已开启' : '已关闭');
      showDunesToast(context, '${user.nameOrFallback} · ${def.label} $valLabel');
    } catch (e) {
      if (!mounted) return;
      setState(() => _users = prevUsers);
      showDunesToast(
        context,
        '修改失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(busyId));
      }
    }
  }

  Future<void> _batchGrant(PermissionDef def, List<int> userIds) async {
    if (userIds.isEmpty) return;
    final nextVal = def.isTag4Scope
        ? 'all'
        : def.isWeeklyReportScope
            ? 'leader'
            : true;
    final prevUsers = _users;
    final idSet = userIds.toSet();
    setState(() {
      _users = _users
          .map((u) => idSet.contains(u.id) ? u.withUpdated(def.key, nextVal) : u)
          .toList(growable: false);
    });
    try {
      if (!_isPreviewMode) {
        await _service.toggleUsers(
          userIds: userIds,
          key: def.key,
          value: nextVal,
        );
      }
      if (!mounted) return;
      showDunesToast(context, '已为 ${userIds.length} 人开通「${def.label}」');
    } catch (e) {
      if (!mounted) return;
      setState(() => _users = prevUsers);
      showDunesToast(
        context,
        '批量授权失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<void> _openAddPeopleSheet(PermissionDef def) async {
    final alreadyIds = _authorizedUsersFor(def).map((u) => u.id).toSet();
    final selectedIds = <int>{};
    var search = '';

    final confirmed = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1A1822) : Colors.white;
        final border = isDark ? const Color(0xFF2D293A) : const Color(0xFFE7E2F0);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = search.trim().toLowerCase();
            final candidates = _users.where((u) {
              if (alreadyIds.contains(u.id)) return false;
              if (q.isEmpty) return true;
              return u.nameOrFallback.toLowerCase().contains(q) ||
                  u.departmentName.toLowerCase().contains(q) ||
                  u.title.toLowerCase().contains(q);
            }).toList(growable: false);

            return Material(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.78,
                child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '添加授权人员 · ${def.label}',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                def.isTag4Scope
                                    ? '选中成员将设为「全局」查看范围'
                                    : def.isWeeklyReportScope
                                        ? '选中成员将默认设为「板块负责人」推送视角'
                                        : '选中后点击底部按钮立即开通权限',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(ctx)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.58),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索姓名、部门或岗位',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF242130)
                            : const Color(0xFFF6F4FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => search = v),
                    ),
                  ),
                  Expanded(
                    child: candidates.isEmpty
                        ? Center(
                            child: Text(
                              q.isEmpty ? '所有在职成员均已拥有此权限' : '未找到匹配成员',
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(ctx)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: candidates.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: border.withValues(alpha: 0.6),
                            ),
                            itemBuilder: (_, i) {
                              final u = candidates[i];
                              final checked = selectedIds.contains(u.id);
                              return ListTile(
                                dense: true,
                                onTap: () {
                                  setSheetState(() {
                                    if (checked) {
                                      selectedIds.remove(u.id);
                                    } else {
                                      selectedIds.add(u.id);
                                    }
                                  });
                                },
                                leading: _UserAvatarCircle(
                                  name: u.nameOrFallback,
                                  size: 34,
                                  userId: u.id,
                                  avatarPreset: u.avatarPreset,
                                  avatarObjectKey: u.avatarObjectKey,
                                  avatarService: _avatarService,
                                ),
                                title: Text(
                                  u.nameOrFallback,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  u.shortSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Checkbox(
                                  value: checked,
                                  activeColor: _kBrandPurple,
                                  onChanged: (_) {
                                    setSheetState(() {
                                      if (checked) {
                                        selectedIds.remove(u.id);
                                      } else {
                                        selectedIds.add(u.id);
                                      }
                                    });
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      12 + MediaQuery.of(ctx).padding.bottom,
                    ),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: border)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '已选 ${selectedIds.length} 人',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _kBrandPurple,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: selectedIds.isEmpty
                              ? null
                              : () => Navigator.of(ctx).pop(selectedIds.toList()),
                          child: const Text('一键开通'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        );
      },
    );

    if (confirmed != null && confirmed.isNotEmpty) {
      await _batchGrant(def, confirmed);
    }
  }

  Future<void> _openCopyFromUserSheet(PermissionUserItem target) async {
    var search = '';
    final picked = await showModalBottomSheet<PermissionUserItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1A1822) : Colors.white;
        final border = isDark ? const Color(0xFF2D293A) : const Color(0xFFE7E2F0);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final q = search.trim().toLowerCase();
            final list = _users.where((u) {
              if (u.id == target.id) return false;
              if (q.isEmpty) return true;
              return u.nameOrFallback.toLowerCase().contains(q) ||
                  u.departmentName.toLowerCase().contains(q);
            }).toList(growable: false);

            return Material(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '复制他人权限给「${target.nameOrFallback}」',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '覆盖全部非灯塔功能开关与标签四范围（不含权限控制台入口）',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(ctx)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.58),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索参考成员姓名或部门',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF242130)
                            : const Color(0xFFF6F4FA),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => search = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: border.withValues(alpha: 0.6),
                      ),
                      itemBuilder: (_, i) {
                        final u = list[i];
                        return ListTile(
                          dense: true,
                          onTap: () => Navigator.of(ctx).pop(u),
                          leading: _UserAvatarCircle(
                            name: u.nameOrFallback,
                            size: 34,
                            userId: u.id,
                            avatarPreset: u.avatarPreset,
                            avatarObjectKey: u.avatarObjectKey,
                            avatarService: _avatarService,
                          ),
                          title: Text(
                            u.nameOrFallback,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            u.shortSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _kBrandPurple.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${u.activePermissionCount} 项',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: _kBrandPurple,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        );
      },
    );

    if (picked == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认复制权限'),
        content: Text(
          '确定将「${picked.nameOrFallback}」的全部非灯塔权限复制并覆盖到「${target.nameOrFallback}」吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kBrandPurple),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认复制'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      if (!_isPreviewMode) {
        await _service.copyFromUser(fromUserId: picked.id, toUserId: target.id);
        if (!mounted) return;
        showDunesToast(
          context,
          '已将「${picked.nameOrFallback}」权限复制给「${target.nameOrFallback}」',
        );
        await _loadOverview();
      } else {
        setState(() {
          _users = _users.map((u) {
            if (u.id != target.id) return u;
            final copiedPerms = Map<String, bool>.from(picked.permissions);
            copiedPerms['permissionConsoleAccess'] =
                u.permissions['permissionConsoleAccess'] == true;
            return PermissionUserItem(
              id: u.id,
              username: u.username,
              displayName: u.displayName,
              phone: u.phone,
              departmentName: u.departmentName,
              title: u.title,
              avatarPreset: u.avatarPreset,
              avatarObjectKey: u.avatarObjectKey,
              roles: u.roles,
              permissions: copiedPerms,
              tag4Scope: picked.tag4Scope,
              dunesWeeklyReportScope: picked.dunesWeeklyReportScope,
              taskPermissions: Map<String, bool>.from(picked.taskPermissions),
            );
          }).toList(growable: false);
        });
        showDunesToast(
          context,
          '已将「${picked.nameOrFallback}」权限复制给「${target.nameOrFallback}」（预览模式）',
        );
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '复制失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  void _openMobilePermissionSheet(PermissionDef def) {
    setState(() => _selectedPermKey = def.key);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1A1822) : Colors.white;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Material(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.82,
                child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF343044)
                          : const Color(0xFFE3DDF0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: _buildPermissionDetailPane(
                      def,
                      onStateChanged: () => setSheetState(() {}),
                      onClose: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121118) : const Color(0xFFF6F4FA);
    final surface = isDark ? const Color(0xFF1B1924) : Colors.white;
    final border = isDark ? const Color(0xFF2B2738) : const Color(0xFFE9E4F2);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(surface, border),
            if (_loading)
              const Expanded(
                child: Center(
                  child: CircularProgressIndicator(color: _kBrandPurple),
                ),
              )
            else if (_error != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 42,
                          color: _kBrandPurple.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.tonal(
                          onPressed: _loadOverview,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              if (_isPreviewMode)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  color: _kRiskAmber.withValues(alpha: 0.14),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 15,
                        color: _kRiskAmber,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '后端接口尚未发布至当前环境，当前为本地交互预览数据（发版 flow-go 后自动切换真实组织数据）',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _kRiskAmber,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _buildHighRiskStrip(surface, border),
              _buildTabBar(surface, border),
              Expanded(
                child: switch (_tab) {
                  _ConsoleTab.byFeature => _buildByFeatureBody(surface, border),
                  _ConsoleTab.byPerson => _buildByPersonBody(surface, border),
                  _ConsoleTab.audit => _buildAuditBody(surface, border),
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(Color surface, Color border) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          if (!widget.embedded && widget.onBack != null)
            IconButton(
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              tooltip: '返回工作台',
            ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7045B2), Color(0xFF9366DC)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.admin_panel_settings_rounded,
              color: Colors.white,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '权限控制台',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF2B243A)
                            : const Color(0xFFF1EBFA),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '不含灯塔',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _kBrandPurple,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '在职成员 ${_users.length} 人 · 覆盖 6 大域 ${kPermissionDefs.length} 项权限',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.56),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _tab == _ConsoleTab.audit ? _loadAudit : _loadOverview,
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: '刷新数据',
          ),
        ],
      ),
    );
  }

  Widget _buildHighRiskStrip(Color surface, Color border) {
    final highRiskDefs = kPermissionDefs
        .where((d) => d.isHighRisk)
        .toList(growable: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: 82,
      child: _horizontalDragScroll(
        ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          itemCount: highRiskDefs.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final def = highRiskDefs[index];
          final holders = _authorizedUsersFor(def);
          final selected =
              _tab == _ConsoleTab.byFeature && _selectedPermKey == def.key;
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              final width = MediaQuery.of(context).size.width;
              setState(() {
                _tab = _ConsoleTab.byFeature;
                _selectedDomainId = def.domainId;
                _selectedPermKey = def.key;
              });
              if (width < 860) {
                _openMobilePermissionSheet(def);
              }
            },
            child: Container(
              width: 158,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: selected
                    ? (isDark
                        ? const Color(0xFF2B223C)
                        : const Color(0xFFF3ECFC))
                    : surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? _kBrandPurple : border,
                  width: selected ? 1.4 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: _kRiskRed,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          def.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Text(
                        '${holders.length} 人',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: holders.isEmpty
                              ? Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.4)
                              : _kBrandPurple,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          holders.isEmpty
                              ? '暂未授权'
                              : holders
                                  .take(2)
                                  .map((u) => u.nameOrFallback)
                                  .join('、'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.56),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
        ),
      ),
    );
  }

  Widget _horizontalDragScroll(Widget child) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        scrollbars: false,
        dragDevices: const <PointerDeviceKind>{
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        },
      ),
      child: child,
    );
  }

  Widget _buildSearchInput({
    required TextEditingController controller,
    required String hint,
    required String value,
    required ValueChanged<String> onChanged,
    required Color surface,
    required Color border,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark ? const Color(0xFF232030) : Colors.white;
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: 12.5,
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.42),
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 17,
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.45),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 34,
          ),
          suffixIcon: value.isEmpty
              ? null
              : IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  icon: Icon(
                    Icons.cancel_rounded,
                    size: 16,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.36),
                  ),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          filled: true,
          fillColor: fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: _kBrandPurple, width: 1.2),
          ),
        ),
        onChanged: onChanged,
      ),
    );
  }

  Widget _buildTabBar(Color surface, Color border) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget tabBtn(_ConsoleTab t, String label, IconData icon) {
      final active = _tab == t;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () {
            setState(() => _tab = t);
            if (t == _ConsoleTab.audit) {
              _loadAudit();
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: active
                  ? _kBrandPurple
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: active
                      ? Colors.white
                      : Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.68),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active
                          ? Colors.white
                          : Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F1C2A) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            tabBtn(_ConsoleTab.byFeature, '按功能查人', Icons.tune_rounded),
            tabBtn(_ConsoleTab.byPerson, '按人配权', Icons.person_search_rounded),
            tabBtn(_ConsoleTab.audit, '变更记录', Icons.history_rounded),
          ],
        ),
      ),
    );
  }

  Widget _buildByFeatureBody(Color surface, Color border) {
    final wide = MediaQuery.of(context).size.width >= 860;
    final defs = _filteredDefs;

    const shortDomainLabels = <String, String>{
      'finance': '资金全景',
      'hr': '薪酬绩效',
      'qianji': '千机汇报',
      'proposal': '提案合同',
      'ai': 'AI助手',
      'supervise': '全域督查',
    };

    final leftPane = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: _buildSearchInput(
            controller: _featureSearchCtrl,
            hint: '搜索权限功能名称或说明...',
            value: _featureQuery,
            onChanged: (v) => setState(() => _featureQuery = v),
            surface: surface,
            border: border,
          ),
        ),
        SizedBox(
          height: 32,
          child: _horizontalDragScroll(
            ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                _buildFilterChip('all', '全部', null),
                ...kPermissionDomains.map(
                  (d) => _buildFilterChip(
                    d.id,
                    shortDomainLabels[d.id] ?? d.title,
                    d.color,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 18),
            itemCount: defs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final def = defs[i];
              final holders = _authorizedUsersFor(def);
              final isSelected = wide && _selectedPermKey == def.key;
              final domain = kPermissionDomains.firstWhere(
                (d) => d.id == def.domainId,
              );
              return InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () {
                  if (wide) {
                    setState(() => _selectedPermKey = def.key);
                  } else {
                    _openMobilePermissionSheet(def);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? _kBrandPurple.withValues(alpha: 0.09)
                        : surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: isSelected ? _kBrandPurple : border,
                      width: isSelected ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: domain.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(domain.icon, size: 18, color: domain.color),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    def.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (def.isHighRisk) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _kRiskRed.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      '敏感',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: _kRiskRed,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              holders.isEmpty
                                  ? def.description
                                  : '已授权：${holders.take(4).map((u) => u.nameOrFallback).join('、')}${holders.length > 4 ? ' 等${holders.length}人' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.58),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: holders.isEmpty
                              ? border.withValues(alpha: 0.5)
                              : _kBrandPurple.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${holders.length} 人',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: holders.isEmpty
                                ? Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.5)
                                : _kBrandPurple,
                          ),
                        ),
                      ),
                      if (!wide) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.4),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );

    if (!wide) return leftPane;

    return Row(
      children: [
        SizedBox(width: 390, child: leftPane),
        VerticalDivider(width: 1, color: border),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: _buildPermissionDetailPane(_selectedDef),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionDetailPane(
    PermissionDef def, {
    VoidCallback? onStateChanged,
    VoidCallback? onClose,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF2B2738) : const Color(0xFFE9E4F2);
    final holders = _authorizedUsersFor(def);

    // For tag4Scope / dunesWeeklyReportScope, allow viewing users filtered by scope
    final displayUsers = def.isTag4Scope
        ? _users.where((u) {
            if (_tag4FilterScope == 'all_non_self') {
              return u.tag4Scope == 'all' || u.tag4Scope == 'team';
            }
            return u.tag4Scope == _tag4FilterScope;
          }).toList(growable: false)
        : def.isWeeklyReportScope
            ? _users.where((u) {
                if (_weeklyReportFilterScope == 'active') {
                  return u.dunesWeeklyReportScope == 'boss' ||
                      u.dunesWeeklyReportScope == 'leader';
                }
                return u.dunesWeeklyReportScope == _weeklyReportFilterScope;
              }).toList(growable: false)
            : holders;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            def.label,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (def.isHighRisk) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _kRiskRed.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              '高敏感权限',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _kRiskRed,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      def.description,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _kBrandPurple,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () async {
                  await _openAddPeopleSheet(def);
                  onStateChanged?.call();
                },
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                label: const Text('添加人员', style: TextStyle(fontSize: 12.5)),
              ),
              if (onClose != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ],
          ),
        ),
        if (def.isTag4Scope)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildTag4FilterPill(
                    'all_non_self',
                    '团队+全局 (${holders.length})',
                    onStateChanged,
                  ),
                  _buildTag4FilterPill(
                    'all',
                    '全局 (${_users.where((u) => u.tag4Scope == 'all').length})',
                    onStateChanged,
                  ),
                  _buildTag4FilterPill(
                    'team',
                    '团队 (${_users.where((u) => u.tag4Scope == 'team').length})',
                    onStateChanged,
                  ),
                  _buildTag4FilterPill(
                    'self',
                    '仅本人 (${_users.where((u) => u.tag4Scope == 'self').length})',
                    onStateChanged,
                  ),
                  _buildTag4FilterPill(
                    'none',
                    '隐藏 (${_users.where((u) => u.tag4Scope == 'none').length})',
                    onStateChanged,
                  ),
                ],
              ),
            ),
          ),
        if (def.isWeeklyReportScope)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildWeeklyReportFilterPill(
                    'active',
                    '全部已开通 (${holders.length})',
                    onStateChanged,
                  ),
                  _buildWeeklyReportFilterPill(
                    'boss',
                    '老板全局 (${_users.where((u) => u.dunesWeeklyReportScope == 'boss').length})',
                    onStateChanged,
                  ),
                  _buildWeeklyReportFilterPill(
                    'leader',
                    '板块负责人 (${_users.where((u) => u.dunesWeeklyReportScope == 'leader').length})',
                    onStateChanged,
                  ),
                  _buildWeeklyReportFilterPill(
                    'none',
                    '不推送 (${_users.where((u) => u.dunesWeeklyReportScope == 'none').length})',
                    onStateChanged,
                  ),
                ],
              ),
            ),
          ),
        Divider(height: 1, color: border),
        Expanded(
          child: displayUsers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.group_off_rounded,
                        size: 36,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.25),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '当前暂无人员拥有此权限',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.5),
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await _openAddPeopleSheet(def);
                          onStateChanged?.call();
                        },
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('添加授权人员'),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  itemCount: displayUsers.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: border.withValues(alpha: 0.65),
                  ),
                  itemBuilder: (_, i) {
                    final u = displayUsers[i];
                    final busy = _busyKeys.contains('${u.id}:${def.key}');
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          _UserAvatarCircle(
                            name: u.nameOrFallback,
                            size: 36,
                            userId: u.id,
                            avatarPreset: u.avatarPreset,
                            avatarObjectKey: u.avatarObjectKey,
                            avatarService: _avatarService,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  u.nameOrFallback,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  u.shortSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.56),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (def.isTag4Scope)
                            _Tag4ScopeSelector(
                              value: u.tag4Scope,
                              disabled: busy,
                              onChanged: (next) async {
                                await _toggleSingle(u, def, next);
                                onStateChanged?.call();
                              },
                            )
                          else if (def.isWeeklyReportScope)
                            _WeeklyReportScopeSelector(
                              value: u.dunesWeeklyReportScope,
                              disabled: busy,
                              onChanged: (next) async {
                                await _toggleSingle(u, def, next);
                                onStateChanged?.call();
                              },
                            )
                          else
                            Switch.adaptive(
                              value: u.boolValueFor(def),
                              activeThumbColor: _kBrandPurple,
                              activeTrackColor: _kBrandPurple.withValues(alpha: 0.4),
                              onChanged: busy
                                  ? null
                                  : (v) async {
                                      await _toggleSingle(u, def, v);
                                      onStateChanged?.call();
                                    },
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildTag4FilterPill(
    String value,
    String label,
    VoidCallback? onStateChanged,
  ) {
    final active = _tag4FilterScope == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () {
          setState(() => _tag4FilterScope = value);
          onStateChanged?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? _kBrandPurple
                : (isDark ? const Color(0xFF232030) : const Color(0xFFF3EFF9)),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? Colors.white
                  : Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWeeklyReportFilterPill(
    String value,
    String label,
    VoidCallback? onStateChanged,
  ) {
    final active = _weeklyReportFilterScope == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () {
          setState(() => _weeklyReportFilterScope = value);
          onStateChanged?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? _kBrandPurple
                : (isDark ? const Color(0xFF232030) : const Color(0xFFF3EFF9)),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? Colors.white
                  : Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String id, String label, Color? dotColor) {
    final active = _selectedDomainId == id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark
        ? const Color(0xFF2E2A3C)
        : const Color(0xFFE7E1F2);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _selectedDomainId = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: active
                ? _kBrandPurple
                : (isDark ? const Color(0xFF1F1C2B) : Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? _kBrandPurple : borderColor,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: active ? Colors.white : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active
                      ? Colors.white
                      : Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.76),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildByPersonBody(Color surface, Color border) {
    final wide = MediaQuery.of(context).size.width >= 860;
    final users = _filteredUsers;
    final current = _selectedUser;

    final userList = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: _buildSearchInput(
            controller: _personSearchCtrl,
            hint: '搜索成员姓名、部门或手机号...',
            value: _personQuery,
            onChanged: (v) => setState(() => _personQuery = v),
            surface: surface,
            border: border,
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            itemCount: users.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final u = users[i];
              final selected = current?.id == u.id;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedUserId = u.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? _kBrandPurple.withValues(alpha: 0.1)
                        : surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? _kBrandPurple : border,
                      width: selected ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      _UserAvatarCircle(
                        name: u.nameOrFallback,
                        size: 34,
                        userId: u.id,
                        avatarPreset: u.avatarPreset,
                        avatarObjectKey: u.avatarObjectKey,
                        avatarService: _avatarService,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.nameOrFallback,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              u.shortSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.56),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _kBrandPurple.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${u.activePermissionCount} 项',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _kBrandPurple,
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
    );

    final detailPane = current == null
        ? const Center(child: Text('暂无在职成员'))
        : _buildUserPermissionsPane(current, surface, border);

    if (wide) {
      return Row(
        children: [
          SizedBox(width: 340, child: userList),
          VerticalDivider(width: 1, color: border),
          Expanded(child: detailPane),
        ],
      );
    }

    // Mobile: horizontal member selector bar + full 6-domain permission list
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openMobileUserPicker(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _kBrandPurple.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      children: [
                        if (current != null)
                          _UserAvatarCircle(
                            name: current.nameOrFallback,
                            size: 30,
                            userId: current.id,
                            avatarPreset: current.avatarPreset,
                            avatarObjectKey: current.avatarObjectKey,
                            avatarService: _avatarService,
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current?.nameOrFallback ?? '选择成员',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (current != null)
                                Text(
                                  current.shortSubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.58),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Text(
                          '切换成员',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _kBrandPurple,
                          ),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: _kBrandPurple,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: detailPane),
      ],
    );
  }

  Future<void> _openMobileUserPicker() async {
    var q = '';
    final picked = await showModalBottomSheet<PermissionUserItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1A1822) : Colors.white;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final query = q.trim().toLowerCase();
            final list = _users.where((u) {
              if (query.isEmpty) return true;
              return u.nameOrFallback.toLowerCase().contains(query) ||
                  u.departmentName.toLowerCase().contains(query);
            }).toList(growable: false);
            return Material(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.75,
                child: Column(
                children: [
                  const SizedBox(height: 12),
                  const Text(
                    '选择要配权的成员',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索姓名或部门',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => q = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final u = list[i];
                        return ListTile(
                          leading: _UserAvatarCircle(
                            name: u.nameOrFallback,
                            size: 34,
                            userId: u.id,
                            avatarPreset: u.avatarPreset,
                            avatarObjectKey: u.avatarObjectKey,
                            avatarService: _avatarService,
                          ),
                          title: Text(u.nameOrFallback),
                          subtitle: Text(
                            u.shortSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            '${u.activePermissionCount} 项',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _kBrandPurple,
                            ),
                          ),
                          onTap: () => Navigator.of(ctx).pop(u),
                        );
                      },
                    ),
                  ),
                ],
              ),
              ),
            );
          },
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _selectedUserId = picked.id);
    }
  }

  Widget _buildUserPermissionsPane(
    PermissionUserItem user,
    Color surface,
    Color border,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              _UserAvatarCircle(
                name: user.nameOrFallback,
                size: 42,
                userId: user.id,
                avatarPreset: user.avatarPreset,
                avatarObjectKey: user.avatarObjectKey,
                avatarService: _avatarService,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.nameOrFallback,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${user.shortSubtitle} · 已开通 ${user.activePermissionCount} 项',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _kBrandPurple,
                  side: BorderSide(color: _kBrandPurple.withValues(alpha: 0.5)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _openCopyFromUserSheet(user),
                icon: const Icon(Icons.copy_all_rounded, size: 16),
                label: const Text('复制他人权限', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        ...kPermissionDomains.map((domain) {
          final defs = kPermissionDefs
              .where((d) => d.domainId == domain.id)
              .toList(growable: false);
          final enabledCount =
              defs.where((d) => user.isAuthorizedFor(d)).length;
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded:
                    domain.id == 'finance' || domain.id == 'hr',
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                leading: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: domain.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(domain.icon, color: domain.color, size: 17),
                ),
                title: Text(
                  domain.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '已开通 $enabledCount / ${defs.length} 项',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.56),
                  ),
                ),
                children: [
                  Divider(height: 1, color: border),
                  ...defs.map((def) {
                    final busy = _busyKeys.contains('${user.id}:${def.key}');
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        def.label,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (def.isHighRisk) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _kRiskAmber.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          '敏感',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: _kRiskAmber,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  def.description,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.56),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (def.isTag4Scope)
                            _Tag4ScopeSelector(
                              value: user.tag4Scope,
                              disabled: busy,
                              onChanged: (next) =>
                                  _toggleSingle(user, def, next),
                            )
                          else if (def.isWeeklyReportScope)
                            _WeeklyReportScopeSelector(
                              value: user.dunesWeeklyReportScope,
                              disabled: busy,
                              onChanged: (next) =>
                                  _toggleSingle(user, def, next),
                            )
                          else
                            Switch.adaptive(
                              value: user.boolValueFor(def),
                              activeThumbColor: _kBrandPurple,
                              activeTrackColor:
                                  _kBrandPurple.withValues(alpha: 0.4),
                              onChanged: busy
                                  ? null
                                  : (v) => _toggleSingle(user, def, v),
                            ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildAuditBody(Color surface, Color border) {
    if (_loadingAudit) {
      return const Center(
        child: CircularProgressIndicator(color: _kBrandPurple),
      );
    }
    if (_audits.isEmpty) {
      return Center(
        child: Text(
          '暂无权限变更记录',
          style: TextStyle(
            fontSize: 13.5,
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.5),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
      itemCount: _audits.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final it = _audits[i];
        final isCopy = it.action == 'copy';
        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: (isCopy ? const Color(0xFF2563EB) : _kBrandPurple)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  isCopy ? Icons.copy_all_rounded : Icons.tune_rounded,
                  size: 16,
                  color: isCopy ? const Color(0xFF2563EB) : _kBrandPurple,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${it.operatorName} 调整了 ${it.targetUserName}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          it.createdAt,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          it.permissionLabel.isNotEmpty
                              ? it.permissionLabel
                              : it.permissionKey,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _kBrandPurple.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            it.oldValue.isNotEmpty
                                ? '${it.oldValue} → ${it.newValue}'
                                : it.newValue,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _kBrandPurple,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<PermissionUserItem> _buildPreviewUsers() {
    return [
      PermissionUserItem(
        id: 1,
        username: 'wang',
        displayName: widget.session.displayName?.trim().isNotEmpty == true
            ? widget.session.displayName!.trim()
            : '总经办 · 老板',
        phone: widget.session.phone,
        departmentName: '总经办',
        title: 'CEO',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: const ['ADMIN', 'BOSS'],
        permissions: {
          for (final d in kPermissionDefs)
            if (!d.isTag4Scope && !d.isWeeklyReportScope && !d.isTaskSubKey) d.key: true,
        },
        tag4Scope: 'all',
        dunesWeeklyReportScope: 'boss',
        taskPermissions: const {
          'pending': true,
          'teamSummary': true,
          'recurring': true,
          'config': true,
          'calendar': true,
          'import': true,
          'importHistory': true,
        },
      ),
      const PermissionUserItem(
        id: 2,
        username: 'finance_lead',
        displayName: '林财务',
        phone: '13800000002',
        departmentName: '财务部',
        title: '财务总监',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: ['FINANCE'],
        permissions: {
          'fundSecondmentAccess': true,
          'cashFlowAccess': true,
          'monthlyBillAccess': true,
          'dailyReconAccess': true,
          'payrollReportAccess': true,
          'paymentInvoiceAccess': true,
          'contractViewAccess': true,
          'proposalIntakeAccess': true,
          'proposalIntakeViewAll': true,
          'weeklyReportAccess': true,
          'weeklyReportDualTreeAccess': true,
          'turtleAccess': true,
        },
        tag4Scope: 'all',
        taskPermissions: {'pending': true, 'teamSummary': true},
      ),
      const PermissionUserItem(
        id: 3,
        username: 'hr_lead',
        displayName: '周人事',
        phone: '13800000003',
        departmentName: '人事行政部',
        title: 'HRBP 负责人',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: ['HR'],
        permissions: {
          'payrollReportAccess': true,
          'kpiPerformanceAccess': true,
          'kpiFollowupAccess': true,
          'hrPerformanceHrAccess': true,
          'hrPerformanceFinalAccess': true,
          'hrPerformanceFollowupAccess': true,
          'administrativeNoticeAccess': true,
          'broadcastAccess': true,
          'travelImportAccess': true,
          'travelViewAll': true,
          'weeklyReportAccess': true,
          'weeklyReportDualTreeAccess': true,
        },
        tag4Scope: 'team',
        taskPermissions: {'pending': true, 'teamSummary': true},
      ),
      const PermissionUserItem(
        id: 4,
        username: 'mkt_lead',
        displayName: '陈市场',
        phone: '13800000004',
        departmentName: '市场部',
        title: '市场负责人',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: ['BUSINESS'],
        permissions: {
          'proposalIntakeAccess': true,
          'proposalIntakeViewAll': true,
          'contractViewAccess': true,
          'qianjiAccess': true,
          'weeklyReportAccess': true,
          'weeklyReportDualTreeAccess': true,
          'turtleAccess': true,
          'workSituationViewAll': true,
        },
        tag4Scope: 'team',
        taskPermissions: {'pending': true, 'teamSummary': true, 'calendar': true},
      ),
      const PermissionUserItem(
        id: 5,
        username: 'rd_lead',
        displayName: '赵研发',
        phone: '13800000005',
        departmentName: '研发中心',
        title: '技术负责人',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: ['ADMIN'],
        permissions: {
          'qianjiAccess': true,
          'qianjiAdminAccess': true,
          'weeklyReportAccess': true,
          'weeklyReportDualTreeAccess': true,
          'turtleAccess': true,
          'robotAccess': true,
          'digitalEmployeeAccess': true,
          'cursorSuperviseAll': true,
          'kbSuperviseAll': true,
        },
        tag4Scope: 'team',
        taskPermissions: {
          'pending': true,
          'teamSummary': true,
          'config': true,
          'calendar': true,
        },
      ),
      const PermissionUserItem(
        id: 6,
        username: 'sales_staff',
        displayName: '吴销售',
        phone: '13800000006',
        departmentName: '市场部 · 华东组',
        title: '客户经理',
        avatarPreset: '',
        avatarObjectKey: '',
        roles: ['INITIATOR'],
        permissions: {
          'proposalIntakeAccess': true,
          'qianjiAccess': true,
          'weeklyReportAccess': true,
          'turtleAccess': true,
        },
        tag4Scope: 'self',
        taskPermissions: {'pending': true},
      ),
    ];
  }

  List<PermissionAuditItem> _buildPreviewAudits() {
    return const [
      PermissionAuditItem(
        id: 101,
        operatorName: '总经办',
        targetUserName: '林财务',
        permissionKey: 'fundSecondmentAccess',
        permissionLabel: '资金拆借',
        oldValue: '关闭',
        newValue: '开启',
        action: 'toggle',
        createdAt: '今天 11:20',
      ),
      PermissionAuditItem(
        id: 102,
        operatorName: '总经办',
        targetUserName: '陈市场',
        permissionKey: 'tag4Scope',
        permissionLabel: '标签四查看范围',
        oldValue: '仅本人',
        newValue: '团队',
        action: 'toggle',
        createdAt: '昨天 18:05',
      ),
    ];
  }
}

class _UserAvatarCircle extends StatelessWidget {
  const _UserAvatarCircle({
    required this.name,
    required this.size,
    this.userId = 0,
    this.avatarPreset,
    this.avatarObjectKey,
    this.avatarService,
  });

  final String name;
  final double size;
  final int userId;
  final String? avatarPreset;
  final String? avatarObjectKey;
  final ConversationService? avatarService;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final hasPreset = (avatarPreset ?? '').trim().isNotEmpty;
    final hasKey = (avatarObjectKey ?? '').trim().isNotEmpty;
    if (avatarService != null && (hasPreset || hasKey)) {
      return ImUserAvatar(
        initial: trimmed.isEmpty ? '?' : trimmed.characters.first,
        seed: userId > 0 ? userId : trimmed.hashCode,
        size: size,
        borderRadius: size * 0.32,
        avatarPreset: avatarPreset,
        avatarObjectKey: avatarObjectKey,
        avatarService: avatarService,
      );
    }
    final initial = trimmed.isEmpty
        ? '?'
        : trimmed.characters.take(trimmed.length >= 2 ? 2 : 1).toString();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C52BE), Color(0xFF9E77DF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Tag4ScopeSelector extends StatelessWidget {
  const _Tag4ScopeSelector({
    required this.value,
    required this.disabled,
    required this.onChanged,
  });

  final String value;
  final bool disabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const options = <String>['none', 'self', 'team', 'all'];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF262333) : const Color(0xFFF3EFF9),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final selected = value == opt;
          return InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: disabled || selected ? null : () => onChanged(opt),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? _kBrandPurple : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                kTag4ScopeLabels[opt] ?? opt,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? Colors.white
                      : Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.72),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

class _WeeklyReportScopeSelector extends StatelessWidget {
  const _WeeklyReportScopeSelector({
    required this.value,
    required this.disabled,
    required this.onChanged,
  });

  final String value;
  final bool disabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const options = <String>['none', 'leader', 'boss'];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF262333) : const Color(0xFFF3EFF9),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final selected = value == opt;
          return InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: disabled || selected ? null : () => onChanged(opt),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? _kBrandPurple : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                kWeeklyReportScopeLabels[opt] ?? opt,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? Colors.white
                      : Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.72),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

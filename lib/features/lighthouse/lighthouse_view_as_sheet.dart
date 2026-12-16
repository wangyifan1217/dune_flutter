import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../chat/user_avatar_widget.dart';
import 'lighthouse_feedback.dart';
import 'lighthouse_service.dart';
import 'lighthouse_theme.dart';
import 'lighthouse_view_as.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 · 快捷切换视角抽屉（2026-12-16）
//
//   入口：灯塔顶栏右侧「眼睛」浮岛（窄屏自动折进「···」菜单第一项），以及视角模式
//   顶部紫色横条右侧的「换人」按钮。
//   拉人员名单时强制 asSelf=true（不带 X-Lighthouse-View-As），保证视角模式下也能连续换人。
// ═════════════════════════════════════════════════════════════════════════════

const Color _kPickerAccent = Color(0xFF6E52C9);
const Color _kPickerDeep = Color(0xFF5A458F);
const Color _kPickerSoft = Color(0xFFF3EEFF);

List<Map<String, dynamic>>? _cachedPickerUsers;
int _cachedPickerSelfId = 0;

Future<void> showLighthouseViewAsPicker(
  BuildContext context, {
  required LighthouseService service,
  required int selfUserId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xFF241A3D).withAlpha(76),
    builder: (sheetContext) => _LighthouseViewAsSheet(
      service: service,
      selfUserId: selfUserId,
    ),
  );
}

class _LighthouseViewAsSheet extends StatefulWidget {
  const _LighthouseViewAsSheet({
    required this.service,
    required this.selfUserId,
  });

  final LighthouseService service;
  final int selfUserId;

  @override
  State<_LighthouseViewAsSheet> createState() => _LighthouseViewAsSheetState();
}

class _LighthouseViewAsSheetState extends State<_LighthouseViewAsSheet> {
  final TextEditingController _searchCtl = TextEditingController();
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (_cachedPickerUsers != null && _cachedPickerSelfId == widget.selfUserId) {
      _users = _cachedPickerUsers!;
      _loading = false;
      unawaited(_load(quiet: true));
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Color _c(Color light, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, light, role: role);

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: _c(color), weight: w, height: height);

  int _int(Object? v) => (v as num?)?.toInt() ?? 0;

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.service.fetchPermOverview(asSelf: true);
      final raw = data['users'];
      final list = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      _cachedPickerUsers = list;
      _cachedPickerSelfId = widget.selfUserId;
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_users.isEmpty) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _pick(int userId, String name, {String avatarUrl = ''}) {
    LighthouseFeedback.instance.play(LighthouseFeedbackKind.navigate);
    Navigator.of(context).pop();
    if (userId <= 0 || userId == widget.selfUserId) {
      lighthouseExitViewAs();
    } else {
      lighthouseEnterViewAs(userId, name, avatarUrl: avatarUrl);
    }
  }

  String _avatarFor(int userId, [String fallback = '']) {
    if (fallback.trim().isNotEmpty) return fallback.trim();
    for (final u in _users) {
      if (_int(u['userId']) == userId) {
        return (u['avatarUrl'] ?? '').toString().trim();
      }
    }
    return '';
  }

  Widget _avatarWidget(int userId, String name, {String avatarUrl = '', double size = 34, bool dim = false}) {
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Opacity(
      opacity: dim ? 0.55 : 1,
      child: ImUserAvatar(
        initial: initial,
        seed: userId,
        size: size,
        avatarUrl: avatarUrl.isEmpty ? null : avatarUrl,
        fallbackBackground: _c(dim ? const Color(0xFFF4F2F7) : const Color(0xFFEEE8FB), role: DunesColorRole.surface),
        fallbackForeground: _c(dim ? LhColors.mute2 : _kPickerDeep),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = lighthouseViewAs.value;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.78;
    final q = _query.trim().toLowerCase();
    final filtered = _users.where((u) {
      final id = _int(u['userId']);
      if (id <= 0 || id == widget.selfUserId) return false;
      if (q.isEmpty) return true;
      final name = (u['userName'] ?? '').toString().toLowerCase();
      final dept = (u['department'] ?? '').toString().toLowerCase();
      return name.contains(q) || dept.contains(q);
    }).toList();

    final recent = lighthouseRecentViewAs
        .where((e) => e.userId > 0 && e.userId != widget.selfUserId)
        .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxH),
          child: Container(
            decoration: BoxDecoration(
              color: _c(Colors.white, role: DunesColorRole.surface),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(color: _c(const Color(0xFFE7E1F5), role: DunesColorRole.border)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: _c(const Color(0xFFDCD6EB), role: DunesColorRole.border),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('切换视角', style: _s(16, LhColors.ink, w: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('以对方权限只读查看灯塔，对方不可见', style: _s(12, LhColors.mute2)),
                          ],
                        ),
                      ),
                      if (current != null)
                        TextButton(
                          onPressed: () {
                            LighthouseFeedback.instance.play(LighthouseFeedbackKind.navigate);
                            Navigator.of(context).pop();
                            lighthouseExitViewAs();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: _c(_kPickerAccent),
                            backgroundColor: _c(_kPickerSoft, role: DunesColorRole.surface),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: const Size(0, 32),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                          ),
                          child: Text('恢复本人视角', style: _s(12, _kPickerDeep, w: FontWeight.w600)),
                        ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded, size: 20, color: _c(LhColors.mute)),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    controller: _searchCtl,
                    onChanged: (v) => setState(() => _query = v),
                    style: _s(14, LhColors.ink),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜姓名或部门',
                      hintStyle: _s(13, LhColors.mute2),
                      prefixIcon: Icon(Icons.search_rounded, size: 18, color: _c(LhColors.mute2)),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtl.clear();
                                setState(() => _query = '');
                              },
                              icon: Icon(Icons.cancel_rounded, size: 16, color: _c(LhColors.mute2)),
                            )
                          : null,
                      filled: true,
                      fillColor: _c(const Color(0xFFF5F3FA), role: DunesColorRole.surface),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (recent.isNotEmpty && _query.trim().isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text('最近看过', style: _s(11.5, LhColors.mute2, w: FontWeight.w600)),
                  ),
                  SizedBox(
                    height: 70,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      itemCount: recent.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final r = recent[index];
                        final av = _avatarFor(r.userId, r.avatarUrl);
                        final active = current?.userId == r.userId;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _pick(r.userId, r.name, avatarUrl: av),
                          child: SizedBox(
                            width: 54,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(1.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: active ? Border.all(color: _c(_kPickerAccent), width: 2) : null,
                                  ),
                                  child: _avatarWidget(r.userId, r.name, avatarUrl: av, size: 40),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: _s(11.5, active ? _kPickerDeep : LhColors.ink, w: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                Flexible(
                  child: _loading
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : _error != null
                          ? Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_error!, style: _s(13, LhColors.mute2), textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  TextButton(
                                    onPressed: () => unawaited(_load()),
                                    child: const Text('重试'),
                                  ),
                                ],
                              ),
                            )
                          : filtered.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 36),
                                  child: Center(child: Text('没有匹配的人', style: _s(13, LhColors.mute2))),
                                )
                              : ListView.separated(
                                  shrinkWrap: true,
                                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, _) => Divider(
                                    height: 1,
                                    thickness: 0.6,
                                    indent: 52,
                                    color: _c(const Color(0xFFF1EEF7), role: DunesColorRole.border),
                                  ),
                                  itemBuilder: (context, index) => _userTile(filtered[index], current?.userId),
                                ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _userTile(Map<String, dynamic> u, int? activeUserId) {
    final id = _int(u['userId']);
    final name = (u['userName'] ?? '').toString().trim();
    final dept = (u['department'] ?? '').toString().trim();
    final avatarUrl = (u['avatarUrl'] ?? '').toString().trim();
    final modules = _int(u['modules']);
    final rules = _int(u['rules']);
    final overrides = _int(u['overrides']);
    final viewAll = u['viewAll'] == true;
    final active = activeUserId == id;

    final metaParts = <String>[
      if (dept.isNotEmpty) dept,
      '$modules 板块',
      if (rules > 0) '$rules 规则',
      if (overrides > 0) '$overrides 例外',
    ];

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _pick(id, name, avatarUrl: avatarUrl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: active
            ? BoxDecoration(
                color: _c(_kPickerSoft, role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(12),
              )
            : null,
        child: Row(
          children: [
            _avatarWidget(id, name, avatarUrl: avatarUrl, size: 34, dim: modules == 0),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name.isEmpty ? '用户$id' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _s(14, modules == 0 ? LhColors.mute2 : LhColors.ink, w: FontWeight.w600),
                        ),
                      ),
                      if (viewAll) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: _c(const Color(0xFFEEE8FB), role: DunesColorRole.surface),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text('看全部', style: _s(10.5, _kPickerDeep, w: FontWeight.w600)),
                        ),
                      ],
                      if (active) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: _c(_kPickerAccent, role: DunesColorRole.surface),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '当前',
                            style: LhTypography.sans(
                              context: context,
                              size: 10.5,
                              weight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metaParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _s(12, LhColors.mute2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              active ? '查看中' : '查看 ▸',
              style: _s(12, active ? _kPickerDeep : _kPickerAccent, w: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

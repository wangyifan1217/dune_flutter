import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import 'lighthouse_feedback.dart';
import 'lighthouse_service.dart';
import 'lighthouse_theme.dart';
import 'lighthouse_visibility_sheet.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 › 权限（2026-12-15）· 授权管理人的总览页，顶栏「运营」右边那一格。
//
//   按板块：顶部四个数（总入口 / 看全部 / 限时例外 / 待过期）+ 三组板块，每行「N人 + 细项」，
//           点一行 = 这个板块的「谁能看到」（沿用原弹窗，可开关）。
//   按人员：搜人 → 进人员页。
//   待过期：30 天内到期的例外和规则，点进人员页。
//   人员页：1 入口（数据范围）→ 2 板块 → 3 规则（只读，规则在管理后台改）→ 4 例外（可撤销）。
//   数据：lighthouse-go /lighthouse/perm/*；改权限走 /lighthouse/visibility/override。
// ═════════════════════════════════════════════════════════════════════════════

const Color _kPermBg = Color(0xFFF5F3F8);
const Color _kPermLine = Color(0xFFF2EFF6);
const Color _kPermChip = Color(0xFFF1EDF8);
const Color _kPermDeep = Color(0xFF5A458F);
const Color _kPermKpi = Color(0xFF2F5DA8);
const Color _kPermKpiSoft = Color(0xFFE8EEF8);
const Color _kPermOff = Color(0xFF9A3B22);
const Color _kPermOffSoft = Color(0xFFFBEDE8);
const Color _kPermWarn = Color(0xFFB5651D);

const _kPermLedger = {'product', 'supply', 'channel', 'people', 'net_ta', 'analysis'};
const _kPermFundItems = {'fund_pool', 'business_finance'};

/// 页内返回：人员页开着时先回列表。
class LighthousePermBackController {
  bool Function()? _handler;

  bool handleBack() => _handler?.call() ?? false;
}

class LighthousePermPage extends StatefulWidget {
  const LighthousePermPage({
    super.key,
    required this.service,
    required this.session,
    this.backController,
  });

  final LighthouseService service;
  final AuthSession session;
  final LighthousePermBackController? backController;

  @override
  State<LighthousePermPage> createState() => _LighthousePermPageState();
}

class _LighthousePermPageState extends State<LighthousePermPage> {
  int _tab = 0; // 0 按板块 / 1 按人员 / 2 待过期
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _overview = const {};
  String _query = '';

  int? _userId;
  bool _userLoading = false;
  String? _userError;
  Map<String, dynamic>? _user;
  bool _showOffModules = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.backController?._handler = _handleBack;
    unawaited(_loadOverview());
  }

  @override
  void dispose() {
    if (widget.backController?._handler == _handleBack) {
      widget.backController?._handler = null;
    }
    super.dispose();
  }

  bool _handleBack() {
    if (_userId != null) {
      setState(() {
        _userId = null;
        _user = null;
      });
      return true;
    }
    return false;
  }

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, x, role: role);

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: _c(color), weight: w, height: height);

  List<Map<String, dynamic>> _list(Object? raw) => raw is List
      ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  int _int(Object? v) => (v as num?)?.toInt() ?? 0;

  Future<void> _loadOverview({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.service.fetchPermOverview();
      if (!mounted) return;
      setState(() {
        _overview = data;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openUser(int userId) async {
    LighthouseFeedback.instance.play(LighthouseFeedbackKind.navigate);
    setState(() {
      _userId = userId;
      _user = null;
      _userError = null;
      _showOffModules = false;
    });
    await _loadUser();
  }

  Future<void> _loadUser({bool quiet = false}) async {
    final id = _userId;
    if (id == null) return;
    if (!quiet) setState(() => _userLoading = true);
    try {
      final data = await widget.service.fetchPermUser(id);
      if (!mounted || _userId != id) return;
      setState(() {
        _user = data;
        _userLoading = false;
        _userError = null;
      });
    } catch (e) {
      if (!mounted || _userId != id) return;
      setState(() {
        _userLoading = false;
        _userError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _save(List<Map<String, dynamic>> items) async {
    if (_saving || items.isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.service.putVisibilityOverrides(items);
      LighthouseFeedback.instance.play(LighthouseFeedbackKind.select, sound: false);
      await Future.wait([_loadUser(quiet: true), _loadOverview(quiet: true)]);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openModule(Map<String, dynamic> m) async {
    final key = (m['key'] ?? '').toString();
    if (key.isEmpty) return;
    await showLighthouseVisibilitySheet(
      context,
      service: widget.service,
      session: widget.session,
      title: (m['label'] ?? key).toString(),
      module: key,
    );
    if (mounted) unawaited(_loadOverview(quiet: true));
  }

  // ───────────────────────────── 外框 ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _c(_kPermBg, role: DunesColorRole.surface),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: _userId != null
            ? KeyedSubtree(key: ValueKey('u$_userId'), child: _userPage())
            : KeyedSubtree(key: const ValueKey('home'), child: _home()),
      ),
    );
  }

  Widget _home() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: _c(Colors.white, role: DunesColorRole.surface),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: _tabs(),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _loadOverview(quiet: true),
            child: _homeBody(),
          ),
        ),
      ],
    );
  }

  Widget _tabs() {
    final expiring = _list(_overview['expiring']).length;
    final labels = ['按板块', '按人员', expiring > 0 ? '待过期 $expiring' : '待过期'];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF1EEF6), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: _tab == i,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (_tab == i) return;
                    LighthouseFeedback.instance.play(LighthouseFeedbackKind.select, sound: false);
                    setState(() => _tab = i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _tab == i ? _c(LhColors.purple) : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      labels[i],
                      style: _s(13, _tab == i ? Colors.white : const Color(0xFF4A4360),
                          w: _tab == i ? FontWeight.w700 : FontWeight.w500),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _homeBody() {
    if (_loading && _overview.isEmpty) {
      return ListView(children: const [SizedBox(height: 160), Center(child: CircularProgressIndicator(strokeWidth: 2))]);
    }
    if (_error != null && _overview.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Center(child: Text(_error!, style: _s(13, LhColors.mute2))),
          const SizedBox(height: 12),
          Center(
            child: TextButton(onPressed: _loadOverview, child: const Text('重试')),
          ),
        ],
      );
    }
    final children = switch (_tab) {
      1 => _peopleList(),
      2 => _expiringList(),
      _ => _boardList(),
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: children,
    );
  }

  Widget _card({required List<Widget> children, EdgeInsets padding = const EdgeInsets.fromLTRB(14, 4, 14, 4)}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: padding,
        decoration: BoxDecoration(
          color: _c(Colors.white, role: DunesColorRole.surface),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _chip(String text, {Color fg = _kPermDeep, Color bg = _kPermChip}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: _c(bg, role: DunesColorRole.surface),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(text, style: _s(11, fg)),
  );

  Widget _divider() => Container(height: 1, color: _c(_kPermLine, role: DunesColorRole.border));

  Widget _chevron() => Icon(Icons.chevron_right_rounded, size: 18, color: _c(const Color(0xFFB5AFC4)));

  // ───────────────────────────── 按板块 ─────────────────────────────

  List<Widget> _boardList() {
    final expiring = _list(_overview['expiring']).length;
    Widget stat(String label, int v, {Color? color, VoidCallback? onTap}) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: _c(Colors.white, role: DunesColorRole.surface),
            border: Border.all(color: _c(const Color(0xFFECE8F2), role: DunesColorRole.border)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Text(label, style: _s(11, LhColors.mute2)),
              const SizedBox(height: 2),
              Text('$v',
                  style: LhTypography.number(context: context, size: 20, color: _c(color ?? LhColors.ink))),
            ],
          ),
        ),
      ),
    );
    final modules = _list(_overview['modules']);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final m in modules) {
      groups.putIfAbsent((m['group'] ?? '').toString(), () => []).add(m);
    }
    return [
      Row(
        children: [
          stat('总入口', _int(_overview['entry']), onTap: () => setState(() => _tab = 1)),
          const SizedBox(width: 8),
          stat('看全部', _int(_overview['viewAll'])),
          const SizedBox(width: 8),
          stat('限时例外', _int(_overview['timed'])),
          const SizedBox(width: 8),
          stat('待过期', expiring, color: expiring > 0 ? _kPermWarn : null, onTap: () => setState(() => _tab = 2)),
        ],
      ),
      const SizedBox(height: 10),
      for (final g in groups.entries)
        _card(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text('${g.key}（${g.value.length}）', style: _s(13, LhColors.ink, w: FontWeight.w800)),
            ),
            for (final m in g.value) ...[_divider(), _boardRow(m)],
          ],
        ),
      Padding(
        padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
        child: Text('点一个板块：看谁能进、直接开关。数据规则在管理后台改。', style: _s(11, LhColors.mute2)),
      ),
    ];
  }

  Widget _boardRow(Map<String, dynamic> m) {
    final key = (m['key'] ?? '').toString();
    final count = _int(m['count']);
    final tags = <String>[];
    if (_kPermLedger.contains(key)) {
      if (_int(m['drill']) > 0) tags.add('下钻 ${_int(m['drill'])}');
      if (count > 0 && _int(m['cash']) < count) tags.add('现金流 ${_int(m['cash'])}');
    } else if (_kPermFundItems.contains(key)) {
      tags.add('合计 ${_int(m['fundTotal'])}');
      tags.add('主体 ${_int(m['fundEntity'])}');
    }
    return Semantics(
      button: true,
      label: '${m['label']} $count 人',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openModule(m),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: [
              Expanded(child: Text((m['label'] ?? key).toString(), style: _s(14, LhColors.ink, w: FontWeight.w600))),
              Text('$count人', style: _s(12, LhColors.mute2)),
              for (final t in tags) ...[const SizedBox(width: 6), _chip(t)],
              const SizedBox(width: 4),
              _chevron(),
            ],
          ),
        ),
      ),
    );
  }

  // ───────────────────────────── 按人员 ─────────────────────────────

  List<Widget> _peopleList() {
    final q = _query.trim();
    final users = _list(_overview['users']).where((u) {
      if (q.isEmpty) return true;
      return '${u['userName'] ?? ''}'.contains(q) || '${u['department'] ?? ''}'.contains(q);
    }).toList();
    return [
      TextField(
        onChanged: (v) => setState(() => _query = v),
        style: _s(14, LhColors.ink),
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜姓名或部门',
          hintStyle: _s(13, LhColors.mute2),
          prefixIcon: Icon(Icons.search_rounded, size: 18, color: _c(LhColors.mute2)),
          filled: true,
          fillColor: _c(Colors.white, role: DunesColorRole.surface),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 10),
      _card(
        children: [
          if (users.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('没有匹配的人', style: _s(13, LhColors.mute2))),
            ),
          for (var i = 0; i < users.length; i++) ...[
            if (i > 0) _divider(),
            _personRow(users[i]),
          ],
        ],
      ),
    ];
  }

  Widget _avatar(String name, {bool dim = false}) => Container(
    width: 34,
    height: 34,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _c(dim ? const Color(0xFFF4F2F7) : const Color(0xFFEEE8FB), role: DunesColorRole.surface),
      shape: BoxShape.circle,
    ),
    child: Text(name.isEmpty ? '?' : name.characters.first,
        style: _s(14, dim ? LhColors.mute2 : _kPermDeep, w: FontWeight.w700)),
  );

  Widget _personRow(Map<String, dynamic> u) {
    final name = (u['userName'] ?? '').toString();
    final dept = (u['department'] ?? '').toString();
    final modules = _int(u['modules']);
    final meta = [
      '$modules 板块',
      if (_int(u['rules']) > 0) '${_int(u['rules'])} 规则',
      if (_int(u['overrides']) > 0) '${_int(u['overrides'])} 例外',
    ].join(' · ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openUser(_int(u['userId'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            _avatar(name, dim: modules == 0),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: _s(14, modules == 0 ? LhColors.mute2 : LhColors.ink, w: FontWeight.w600)),
                      ),
                      if (u['viewAll'] == true) ...[const SizedBox(width: 6), _chip('看全部')],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(dept.isEmpty ? meta : '$dept · $meta',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(12, LhColors.mute2)),
                ],
              ),
            ),
            _chevron(),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────── 待过期 ─────────────────────────────

  List<Widget> _expiringList() {
    final items = _list(_overview['expiring']);
    if (items.isEmpty) {
      return [
        const SizedBox(height: 80),
        Center(child: Text('30 天内没有要到期的权限', style: _s(13, LhColors.mute2))),
      ];
    }
    return [
      _card(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) _divider(),
            _expiringRow(items[i]),
          ],
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(left: 4, right: 4),
        child: Text('到期当天结束后自动关闭。点一项进他的权限页。', style: _s(11, LhColors.mute2)),
      ),
    ];
  }

  Widget _expiringRow(Map<String, dynamic> e) {
    final days = _int(e['daysLeft']);
    final kind = e['kind'] == 'rule' ? '规则' : '例外';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openUser(_int(e['userId'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${e['userName'] ?? ''} · ${e['label'] ?? ''}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(14, LhColors.ink, w: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('$kind · ${e['validTo'] ?? ''} 到期', style: _s(12, LhColors.mute2)),
                ],
              ),
            ),
            Text(days <= 0 ? '今天到期' : '剩 $days 天',
                style: _s(12, days <= 7 ? _kPermWarn : LhColors.mute2, w: FontWeight.w600)),
            const SizedBox(width: 4),
            _chevron(),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────── 人员页 ─────────────────────────────

  Widget _userPage() {
    final u = _user;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: _c(Colors.white, role: DunesColorRole.surface),
          padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
          child: Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: _handleBack,
                icon: Icon(Icons.chevron_left_rounded, color: _c(LhColors.ink)),
              ),
              Expanded(
                child: Text('人员权限', textAlign: TextAlign.center, style: _s(16, LhColors.ink, w: FontWeight.w700)),
              ),
              SizedBox(
                width: 48,
                child: _saving
                    ? const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                    : null,
              ),
            ],
          ),
        ),
        Expanded(
          child: u == null
              ? Center(
                  child: _userLoading
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : Text(_userError ?? '加载失败', style: _s(13, LhColors.mute2)),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadUser(quiet: true),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                    children: [
                      _userHead(u),
                      _layerEntry(u),
                      _layerModules(u),
                      _layerRules(u),
                      _layerOverrides(u),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _userHead(Map<String, dynamic> u) {
    final name = (u['userName'] ?? '').toString();
    final on = _list(u['modules']).where((m) => m['on'] == true).length;
    final meta = '$on 板块 · ${_list(u['rules']).length} 规则 · ${_list(u['overrides']).length} 例外';
    return _card(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            _avatar(name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: _s(15, LhColors.ink, w: FontWeight.w700)),
                  if ((u['department'] ?? '').toString().isNotEmpty)
                    Text(u['department'].toString(), style: _s(12, LhColors.mute2)),
                ],
              ),
            ),
            Text(meta, style: _s(12, LhColors.mute2)),
          ],
        ),
      ],
    );
  }

  Widget _layerHead(int n, String title, String sub) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Row(
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _c(LhColors.purple), shape: BoxShape.circle),
          child: Text('$n', style: _s(12, Colors.white, w: FontWeight.w800)),
        ),
        const SizedBox(width: 8),
        Text(title, style: _s(15, LhColors.ink, w: FontWeight.w800)),
        const SizedBox(width: 8),
        Expanded(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(12, LhColors.mute2))),
      ],
    ),
  );

  // 1 入口：数据范围（按规则 / 仅例外 / 全部）。看全部的人由管理后台设置，这里只读。
  Widget _layerEntry(Map<String, dynamic> u) {
    final id = _int(u['userId']);
    final viewAll = u['viewAll'] == true;
    final scope = (u['dataScope'] ?? 'rules').toString();
    final hasOv = u['dataScopeOverride'] is Map;
    const options = [('rules', '按规则'), ('rows', '仅例外'), ('all', '全部')];
    void pick(String v) {
      if (viewAll || v == scope || _saving) return;
      final item = v == 'rules'
          ? <String, dynamic>{'userId': id, 'module': '*', 'enabled': true, 'reset': true}
          : <String, dynamic>{
              'userId': id,
              'module': '*',
              'enabled': true,
              'validTo': '',
              'reset': false,
              'access': {'dataScope': v},
            };
      if (v == 'rules' && !hasOv) return;
      unawaited(_save([item]));
    }

    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      children: [
        _layerHead(1, '入口', '看多大范围'),
        _divider(),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: Text('数据范围', style: _s(14, LhColors.ink))),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: _c(const Color(0xFFF1EEF6), role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final o in options)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => pick(o.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: scope == o.$1 ? _c(Colors.white, role: DunesColorRole.surface) : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(o.$2,
                            style: _s(12, scope == o.$1 ? _kPermDeep : const Color(0xFF4A4360),
                                w: scope == o.$1 ? FontWeight.w700 : FontWeight.w400)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          viewAll
              ? '他有「看全部数据」（管理后台设置），下面的规则不限制他。'
              : switch (scope) {
                  'rows' => '只看下面「例外」里放行的行。',
                  'all' => '账本数据全部能看，不受规则限制。',
                  _ => '按下面的「规则」看数据。',
                },
          style: _s(12, LhColors.mute2),
        ),
      ],
    );
  }

  // 2 板块：开着的在上；没开的收起。
  Widget _layerModules(Map<String, dynamic> u) {
    final modules = _list(u['modules']);
    final on = modules.where((m) => m['on'] == true).toList();
    final off = modules.where((m) => m['on'] != true).toList();
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      children: [
        _layerHead(2, '板块', '能进哪些板块'),
        for (final m in on) ...[_divider(), _moduleRow(u, m)],
        if (on.isEmpty) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('还没开任何板块', style: _s(13, LhColors.mute2)),
          ),
        ],
        if (off.isNotEmpty) ...[
          _divider(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _showOffModules = !_showOffModules),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Text(
                _showOffModules ? '收起未开的板块 ▴' : '还有 ${off.length} 个板块未开 ▾',
                textAlign: TextAlign.center,
                style: _s(12, LhColors.mute2),
              ),
            ),
          ),
          if (_showOffModules)
            for (final m in off) ...[_divider(), _moduleRow(u, m)],
        ],
      ],
    );
  }

  Widget _moduleRow(Map<String, dynamic> u, Map<String, dynamic> m) {
    final key = (m['key'] ?? '').toString();
    final on = m['on'] == true;
    final viewAll = u['viewAll'] == true;
    final access = m['access'] is Map ? Map<String, dynamic>.from(m['access'] as Map) : const <String, dynamic>{};
    final items = (access['fundItems'] as List?)?.map((e) => '$e').toSet() ?? const <String>{};
    final hasOv = m['moduleOverride'] is Map;
    final details = <(String, bool)>[];
    if (_kPermLedger.contains(key)) {
      details.add(('汇总', true));
      details.add(('下钻', access['drill'] == true));
      details.add(('现金流', access['cash'] != false));
    } else if (_kPermFundItems.contains(key)) {
      details.add(('合计', items.contains('assets_total')));
      details.add(('主体明细', items.contains('assets_entity')));
    }
    final muted = _c(const Color(0xFFA9A3B8));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text((m['label'] ?? key).toString(), style: _s(14, on ? LhColors.ink : LhColors.mute2)),
                    if (hasOv) ...[const SizedBox(width: 6), _chip('单独设置')],
                  ],
                ),
                if (on && details.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text.rich(
                    TextSpan(
                      children: [
                        for (var i = 0; i < details.length; i++) ...[
                          if (i > 0) const TextSpan(text: '  '),
                          TextSpan(
                            text: details[i].$1,
                            style: details[i].$2
                                ? _s(12, LhColors.mute2)
                                : _s(12, muted).copyWith(decoration: TextDecoration.lineThrough, decorationColor: muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Switch.adaptive(
            value: on,
            activeTrackColor: _c(LhColors.purple),
            onChanged: viewAll || _saving ? null : (v) => _toggleModule(u, m, v),
          ),
        ],
      ),
    );
  }

  void _toggleModule(Map<String, dynamic> u, Map<String, dynamic> m, bool on) {
    final id = _int(u['userId']);
    final key = (m['key'] ?? '').toString();
    final base = (m['baseSource'] ?? '').toString();
    final ov = m['moduleOverride'] is Map ? Map<String, dynamic>.from(m['moduleOverride'] as Map) : null;
    final Map<String, dynamic> item;
    if (on && base.isNotEmpty && ov != null && ov['enabled'] != true) {
      // 原来就有这个板块，只是被单独关了：去掉单独设置，回到原授予。
      item = {'userId': id, 'module': key, 'enabled': true, 'reset': true};
    } else {
      item = {
        'userId': id,
        'module': key,
        'enabled': on,
        'validTo': on ? (ov?['validTo'] ?? '').toString() : '',
        'reset': false,
        if (on)
          'access': ov?['access'] is Map
              ? Map<String, dynamic>.from(ov!['access'] as Map)
              : {
                  if (_kPermLedger.contains(key)) 'drill': true,
                  if (_kPermLedger.contains(key)) 'cash': true,
                  if (_kPermFundItems.contains(key)) 'fundItems': ['assets_total', 'assets_entity'],
                },
      };
    }
    unawaited(_save([item]));
  }

  // 3 规则：只读（管理后台导入 / 编辑）。
  Widget _layerRules(Map<String, dynamic> u) {
    final rules = _list(u['rules']);
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      children: [
        _layerHead(3, '规则', '板块里能看哪些数据'),
        if (rules.isEmpty) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(u['viewAll'] == true ? '看全部数据，不需要规则' : '没有规则：有板块入口的话按全量看', style: _s(13, LhColors.mute2)),
          ),
        ],
        for (final r in rules) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text((r['label'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _s(14, r['active'] == false ? LhColors.mute2 : LhColors.ink)),
                ),
                if (r['kpiTask'] == true) ...[const SizedBox(width: 6), _chip('绩效任务', fg: _kPermKpi, bg: _kPermKpiSoft)],
                const SizedBox(width: 8),
                SizedBox(
                  width: 64,
                  child: Text(
                    r['active'] == false
                        ? '未生效'
                        : ((r['validTo'] ?? '').toString().isEmpty ? '永久' : '至 ${_md(r['validTo'].toString())}'),
                    textAlign: TextAlign.right,
                    style: _s(12, LhColors.mute2),
                  ),
                ),
              ],
            ),
          ),
        ],
        _divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Text('规则在管理后台改', style: _s(11, LhColors.mute2)),
        ),
      ],
    );
  }

  // 4 例外：单独放行 / 屏蔽，可撤销。
  Widget _layerOverrides(Map<String, dynamic> u) {
    final list = _list(u['overrides']);
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      children: [
        _layerHead(4, '例外', '单独开或关，最优先'),
        if (list.isEmpty) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('没有例外。到产品 / 供给卡上点「👥」可以单独放行或屏蔽。', style: _s(13, LhColors.mute2)),
          ),
        ],
        for (final o in list) ...[_divider(), _overrideRow(u, o)],
      ],
    );
  }

  Widget _overrideRow(Map<String, dynamic> u, Map<String, dynamic> o) {
    final enabled = o['enabled'] == true;
    final on = o['on'] == true;
    final validTo = (o['validTo'] ?? '').toString();
    final today = (u['today'] ?? '').toString();
    String term;
    if (validTo.isEmpty) {
      term = '永久';
    } else if (enabled && !on) {
      term = '已到期';
    } else {
      final d = DateTime.tryParse(validTo)?.difference(DateTime.tryParse(today) ?? DateTime.now()).inDays;
      term = d == null ? '至 ${_md(validTo)}' : (d <= 0 ? '今天到期' : '剩 $d 天');
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          enabled ? _chip('放行') : _chip('屏蔽', fg: _kPermOff, bg: _kPermOffSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text((o['label'] ?? '').toString(),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(14, on || !enabled ? LhColors.ink : LhColors.mute2)),
          ),
          Text(term, style: _s(12, term.startsWith('剩') || term == '今天到期' ? _kPermWarn : LhColors.mute2)),
          const SizedBox(width: 4),
          TextButton(
            onPressed: _saving ? null : () => _resetOverride(u, o),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 36),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              foregroundColor: _c(LhColors.purple),
            ),
            child: const Text('撤销'),
          ),
        ],
      ),
    );
  }

  Future<void> _resetOverride(Map<String, dynamic> u, Map<String, dynamic> o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('撤销这条例外？'),
        content: Text('「${o['label'] ?? ''}」撤销后，回到板块和规则本来的结果。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('撤销')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _save([
      {
        'userId': _int(u['userId']),
        'module': (o['module'] ?? '').toString(),
        'product': (o['product'] ?? '').toString(),
        'productL3': (o['productL3'] ?? '').toString(),
        'province': (o['province'] ?? '').toString(),
        'entity': (o['entity'] ?? '').toString(),
        'enabled': o['enabled'] == true,
        'reset': true,
      },
    ]);
  }

  String _md(String ymd) {
    final d = DateTime.tryParse(ymd);
    if (d == null) return ymd;
    return '${d.month}-${d.day.toString().padLeft(2, '0')}';
  }
}

import 'dart:async';

import 'package:file_selector/file_selector.dart';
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
//   人员页：1 入口（数据范围）→ 2 板块 → 3 规则（2026-12-16 起管理人能直接增删改）→ 4 例外（可撤销）
//           → 复制权限（从别人那里照抄一份）。
//   查看记录（2026-12-16）：谁用「看他的灯塔」看过谁，管理人可见。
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
    this.canManage = true,
    this.onViewAs,
  });

  final LighthouseService service;
  final AuthSession session;
  final LighthousePermBackController? backController;

  /// 能不能改权限（授权管理人）。只能切换视角的人进来是只读的。
  final bool canManage;

  /// 2026-12-16 · 「看他的灯塔」：进视角模式（null = 不能切）。
  final void Function(int userId, String name)? onViewAs;

  @override
  State<LighthousePermPage> createState() => _LighthousePermPageState();
}

class _LighthousePermPageState extends State<LighthousePermPage> {
  int _tab = 0; // 0 按板块 / 1 按人员 / 2 待过期 / 3 查看记录（管理人）
  List<Map<String, dynamic>>? _viewLog;
  String? _viewLogError;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _overview = const {};
  String _query = '';

  int? _userId;
  bool _userLoading = false;
  String? _userError;
  Map<String, dynamic>? _user;
  bool _showOffModules = false;
  bool _showDisabledRules = false;
  bool _saving = false;
  // 管理人看到的规则（带 id，能改）；拉不到时退回只读列表。
  List<Map<String, dynamic>>? _adminRules;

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

  /// 正在保存，或只读（不是授权管理人）：开关都不能动。
  bool get _locked => _saving || !widget.canManage;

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
      _adminRules = null;
      _showOffModules = false;
      _showDisabledRules = false;
    });
    await _loadUser();
  }

  Future<void> _loadUser({bool quiet = false}) async {
    final id = _userId;
    if (id == null) return;
    if (!quiet) setState(() => _userLoading = true);
    try {
      final results = await Future.wait<Object?>([
        widget.service.fetchPermUser(id),
        if (widget.canManage) widget.service.fetchPermRules(id).then<Object?>((v) => v, onError: (_) => null),
      ]);
      final data = results[0] as Map<String, dynamic>;
      final adminRules = results.length > 1 ? results[1] as List<Map<String, dynamic>>? : null;
      if (!mounted || _userId != id) return;
      setState(() {
        _user = data;
        _adminRules = adminRules;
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

  Future<void> _save(List<Map<String, dynamic>> items, {bool grantEntry = false}) async {
    if (_locked || items.isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.service.putVisibilityOverrides(items, grantEntry: grantEntry);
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
    final expiring = _list(_overview['expiring']).length + _list(_overview['rulesEnding']).length;
    final labels = ['按板块', '按人员', expiring > 0 ? '待过期 $expiring' : '待过期', if (widget.canManage) '查看记录'];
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
                    if (i == 3) unawaited(_loadViewLog());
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
      3 => _viewLogList(),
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
    final expiring = _list(_overview['expiring']).length + _list(_overview['rulesEnding']).length;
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
    final changes = _list(_overview['changes']);
    return [
      if (changes.isNotEmpty) _changesCard(changes),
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
        child: Text('点一个板块：看谁能进、直接开关；按人员页可改规则或按负责人表导入。', style: _s(11, LhColors.mute2)),
      ),
    ];
  }

  /// 2026-12-16 · 新规则「一个开关管一件事」后多看到资金板块的人（以前开着却被账本规则挡住）。
  Widget _changesCard(List<Map<String, dynamic>> changes) => _card(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    children: [
      Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: _c(_kPermWarn)),
          const SizedBox(width: 6),
          Expanded(
            child: Text('新规则下多看到资金板块 · ${changes.length} 人',
                style: _s(13, LhColors.ink, w: FontWeight.w700)),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text('他们的资金板块本来开着，以前被账本的数据规则挡住；现在开了就能看。不该看的，点进去关掉。',
          style: _s(11, LhColors.mute2, height: 1.5)),
      for (final c in changes)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openUser(_int(c['userId'])),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${c['userName'] ?? ''} · ${((c['modules'] as List?) ?? const []).join('、')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _s(13, LhColors.ink),
                  ),
                ),
                _chevron(),
              ],
            ),
          ),
        ),
    ],
  );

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
      if (widget.canManage)
        _card(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          children: [
            TextButton.icon(
              onPressed: _locked ? null : _importSheet,
              style: TextButton.styleFrom(
                foregroundColor: _c(LhColors.purple),
                alignment: Alignment.centerLeft,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('按绩效负责人表更新规则'),
            ),
          ],
        ),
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
    final ending = _list(_overview['rulesEnding']);
    if (items.isEmpty && ending.isEmpty) {
      return [
        const SizedBox(height: 80),
        Center(child: Text('30 天内没有要到期的权限', style: _s(13, LhColors.mute2))),
      ];
    }
    return [
      // 2026-12-16 · 整个人的规则都到期：之后他一行数据都看不到，最要紧，放最上面。
      if (ending.isNotEmpty) ...[
        _card(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          children: [
            Text('${ending.length} 人的规则将全部到期', style: _s(14, _kPermOff, w: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('到期后他们看不到任何数据。请导入新的绩效负责人表，或改规则日期。', style: _s(12, LhColors.mute2)),
            const SizedBox(height: 4),
            for (final e in ending) ...[
              _divider(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openUser(_int(e['userId'])),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${e['userName'] ?? ''} · ${_int(e['rules'])} 条规则',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(14, LhColors.ink)),
                      ),
                      Text(
                        _int(e['daysLeft']) < 0
                            ? '已全部过期'
                            : '${_md((e['lastDay'] ?? '').toString())} 后看不到',
                        style: _s(12, _kPermOff, w: FontWeight.w600),
                      ),
                      _chevron(),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
      if (items.isNotEmpty)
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
              if (_saving)
                const SizedBox(
                  width: 48,
                  child: Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
                )
              else if (widget.onViewAs != null && u != null)
                TextButton(
                  onPressed: () => widget.onViewAs!(_int(u['userId']), (u['userName'] ?? '').toString()),
                  style: TextButton.styleFrom(foregroundColor: _c(LhColors.purple), minimumSize: const Size(48, 40)),
                  child: const Text('看他的灯塔'),
                )
              else
                const SizedBox(width: 48),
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
                      _layerFeatures(u),
                      _layerRules(u),
                      _layerOverrides(u),
                      if (widget.canManage) _copyCard(u),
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
      if (viewAll || v == scope || _locked) return;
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
        const SizedBox(height: 6),
        _divider(),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('可以切换视角', style: _s(14, LhColors.ink)),
                    const SizedBox(height: 2),
                    Text(
                      u['isManager'] == true ? '授权管理人默认可以' : '能看别人的灯塔（只读），被看的人不知道',
                      style: _s(11, LhColors.mute2),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: u['isManager'] == true || u['viewAs'] == true,
                activeTrackColor: _c(LhColors.purple),
                onChanged: u['isManager'] == true || _locked
                    ? null
                    : (v) => unawaited(_save([
                        v
                            ? {'userId': id, 'module': 'view_as', 'enabled': true, 'validTo': '', 'reset': false}
                            : {'userId': id, 'module': 'view_as', 'enabled': true, 'reset': true},
                      ])),
              ),
            ],
          ),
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
        _layerHead(2, '板块', '一个开关管一个板块'),
        if (off.isNotEmpty && u['viewAll'] != true) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(child: Text('已开 ${on.length} 个，未开 ${off.length} 个', style: _s(12, LhColors.mute2))),
                TextButton(
                  onPressed: _locked ? null : () => _openAll(u, off),
                  style: TextButton.styleFrom(foregroundColor: _c(LhColors.purple), minimumSize: const Size(44, 36)),
                  child: const Text('一键全开'),
                ),
              ],
            ),
          ),
        ],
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
    final access = m['access'] is Map ? Map<String, dynamic>.from(m['access'] as Map) : const <String, dynamic>{};
    final items = (access['fundItems'] as List?)?.map((e) => '$e').toSet() ?? const <String>{};
    final hasOv = m['moduleOverride'] is Map;
    // 细项：(名字, 开没开, 改哪一项)。2026-12-16 起看全部的人也能单独关。
    final details = <(String, bool, String?)>[];
    if (_kPermLedger.contains(key)) {
      details.add(('下钻', access['drill'] == true, 'drill'));
      details.add(('现金流', access['cash'] != false, 'cash'));
    } else if (_kPermFundItems.contains(key)) {
      details.add(('合计', items.contains('assets_total'), 'assets_total'));
      details.add(('主体明细', items.contains('assets_entity'), 'assets_entity'));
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
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final d in details)
                        Semantics(
                          button: !_locked,
                          toggled: d.$2,
                          label: d.$1,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _locked ? null : () => _toggleDetail(u, m, d.$3!, !d.$2),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 28),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: _c(d.$2 ? _kPermChip : const Color(0xFFF4F2F7), role: DunesColorRole.surface),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${d.$2 ? '✓' : '✕'} ${d.$1}',
                                style: d.$2
                                    ? _s(12, _kPermDeep, w: FontWeight.w600)
                                    : _s(12, muted).copyWith(decoration: TextDecoration.lineThrough, decorationColor: muted),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Switch.adaptive(
            value: on,
            activeTrackColor: _c(LhColors.purple),
            onChanged: _locked ? null : (v) => _toggleModule(u, m, v),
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
    if (on && base.isNotEmpty && ov != null && ov['enabled'] != true && ov['access'] == null) {
      // 原来就有这个板块、只是被单独关了，也没单独调过细项：去掉单独设置，回到原授予。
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
    // 2026-12-16 · 开了任意一个板块就能进灯塔：开的时候顺带打开入口。
    unawaited(_save([item], grantEntry: on));
  }

  /// 细项单独开关（下钻 / 现金流 / 合计 / 主体明细）。写在这个板块的单独设置上，期限不变。
  void _toggleDetail(Map<String, dynamic> u, Map<String, dynamic> m, String item, bool on) {
    final key = (m['key'] ?? '').toString();
    final access = m['access'] is Map ? Map<String, dynamic>.from(m['access'] as Map) : <String, dynamic>{};
    final ov = m['moduleOverride'] is Map ? Map<String, dynamic>.from(m['moduleOverride'] as Map) : null;
    final next = <String, dynamic>{};
    if (_kPermLedger.contains(key)) {
      next['drill'] = item == 'drill' ? on : access['drill'] == true;
      next['cash'] = item == 'cash' ? on : access['cash'] != false;
    } else {
      final items = ((access['fundItems'] as List?) ?? const []).map((e) => '$e').toSet();
      if (on) {
        items.add(item);
      } else {
        items.remove(item);
      }
      next['fundItems'] = [
        for (final k in const ['assets_total', 'assets_entity'])
          if (items.contains(k)) k,
      ];
    }
    unawaited(_save([
      {
        'userId': _int(u['userId']),
        'module': key,
        'enabled': true,
        'validTo': (ov?['validTo'] ?? '').toString(),
        'reset': false,
        'access': next,
      },
    ]));
  }

  /// 一键全开：没开的板块全部打开（细项全开、永久）。
  Future<void> _openAll(Map<String, dynamic> u, List<Map<String, dynamic>> off) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('一键全开？'),
        content: Text('把${u['userName'] ?? '他'}没开的 ${off.length} 个板块全部打开，细项全开、永久有效。之后可以单独关。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('全开')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final id = _int(u['userId']);
    await _save([
      for (final m in off)
        {
          'userId': id,
          'module': (m['key'] ?? '').toString(),
          'enabled': true,
          'validTo': '',
          'reset': false,
          'access': {
            if (_kPermLedger.contains(m['key'])) 'drill': true,
            if (_kPermLedger.contains(m['key'])) 'cash': true,
            if (_kPermFundItems.contains(m['key'])) 'fundItems': ['assets_total', 'assets_entity'],
          },
        },
    ], grantEntry: true);
  }

  /// 2026-12-16 · 只有全公司数的功能（分时 / 今日异动 / 资管损益全量 / 经营性净现金流），各一个开关。
  /// 没单独设时按默认（看全部或没有数据规则的人给）；单独开了给全公司的数，单独关了不给。
  Widget _layerFeatures(Map<String, dynamic> u) {
    final list = _list(u['features']);
    if (list.isEmpty) return const SizedBox.shrink();
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Row(
            children: [
              Text('全公司数', style: _s(15, LhColors.ink, w: FontWeight.w800)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('没法按省份拆的功能，开了就给全公司的数',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(12, LhColors.mute2)),
              ),
            ],
          ),
        ),
        for (final f in list) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((f['label'] ?? '').toString(), style: _s(14, f['on'] == true ? LhColors.ink : LhColors.mute2)),
                      const SizedBox(height: 2),
                      Text(
                        f['override'] is Map
                            ? '单独设置 · 默认${f['default'] == true ? '给' : '不给'}'
                            : (f['default'] == true ? '默认给（看全部 / 没有数据规则）' : '默认不给（他的数据被规则限定了范围）'),
                        style: _s(11, LhColors.mute2),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: f['on'] == true,
                  activeTrackColor: _c(LhColors.purple),
                  onChanged: _locked ? null : (v) => _toggleFeature(u, f, v),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _toggleFeature(Map<String, dynamic> u, Map<String, dynamic> f, bool on) {
    final id = _int(u['userId']);
    final key = (f['key'] ?? '').toString();
    // 改回和默认一样：去掉单独设置；否则写一条单独设置。
    final backToDefault = f['override'] is Map && on == (f['default'] == true);
    unawaited(_save([
      backToDefault
          ? {'userId': id, 'module': key, 'enabled': true, 'reset': true}
          : {'userId': id, 'module': key, 'enabled': on, 'validTo': '', 'reset': false},
    ]));
  }

  // 3 规则：只读（管理后台导入 / 编辑）。
  Widget _layerRules(Map<String, dynamic> u) {
    if (widget.canManage && _adminRules != null) return _layerRulesEdit(u, _adminRules!);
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
            onPressed: _locked ? null : () => _resetOverride(u, o),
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

  // ───────────────────────────── 按绩效表更新 ─────────────────────────────

  /// 选「灯塔绩效产品负责人收集」表 → 预览每人几条 → 确认后只替换表里这些人的规则。
  Future<void> _importSheet() async {
    XFile? file;
    try {
      file = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'Excel', extensions: ['xlsx'])]);
    } catch (_) {
      file = await openFile();
    }
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() => _saving = true);
    List<Map<String, dynamic>> preview;
    try {
      preview = await widget.service.syncPermSheet(bytes, dryRun: true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final validNames = [
      for (final u in preview)
        if (u['found'] == true && (u['error'] ?? '').toString().isEmpty) (u['userName'] ?? '').toString(),
    ];
    final selected = Set<String>.from(validNames);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('更新 ${selected.length} 人的规则？'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('只更新勾选的人，其他人不动；原规则停用保留。', style: _s(12, LhColors.mute2)),
                const SizedBox(height: 8),
                for (final u in preview)
                  Builder(builder: (_) {
                    final name = (u['userName'] ?? '').toString();
                    final err = (u['error'] ?? '').toString();
                    final okRow = u['found'] == true && err.isEmpty;
                    final checked = okRow && selected.contains(name);
                    return InkWell(
                      onTap: !okRow
                          ? null
                          : () => setLocal(() {
                                if (checked) {
                                  selected.remove(name);
                                } else {
                                  selected.add(name);
                                }
                              }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              height: 28,
                              child: Checkbox(
                                value: checked,
                                onChanged: !okRow
                                    ? null
                                    : (v) => setLocal(() {
                                          if (v == true) {
                                            selected.add(name);
                                          } else {
                                            selected.remove(name);
                                          }
                                        }),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                name,
                                style: _s(14, checked ? LhColors.ink : LhColors.mute2),
                              ),
                            ),
                            Text(
                              err.isNotEmpty ? err : '${_int(u['before'])} → ${_int(u['after'])} 条',
                              style: _s(12, err.isNotEmpty ? _kPermOff : LhColors.mute2),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            TextButton(
              onPressed: selected.isEmpty ? null : () => Navigator.of(ctx).pop(true),
              child: Text('更新 (${selected.length})'),
            ),
          ],
        ),
      ),
    );
    if (go != true || selected.isEmpty || !mounted) return;
    await _ruleAction(() async {
      final res = await widget.service.syncPermSheet(bytes, dryRun: false, onlyUsers: selected.toList());
      final done = res.where((u) => (u['error'] ?? '').toString().isEmpty).length;
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已更新 $done 人的规则')));
      }
    });
  }

  // ───────────────────────────── 查看记录 ─────────────────────────────

  Future<void> _loadViewLog() async {
    try {
      final list = await widget.service.fetchViewAsLog();
      if (!mounted) return;
      setState(() {
        _viewLog = list;
        _viewLogError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _viewLogError = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  List<Widget> _viewLogList() {
    final log = _viewLog;
    if (log == null) {
      return [
        const SizedBox(height: 80),
        Center(
          child: _viewLogError != null
              ? Text(_viewLogError!, style: _s(13, LhColors.mute2))
              : const CircularProgressIndicator(strokeWidth: 2),
        ),
      ];
    }
    if (log.isEmpty) {
      return [
        const SizedBox(height: 80),
        Center(child: Text('还没有人切换过视角', style: _s(13, LhColors.mute2))),
      ];
    }
    return [
      _card(
        children: [
          for (var i = 0; i < log.length; i++) ...[
            if (i > 0) _divider(),
            _viewLogRow(log[i]),
          ],
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text('同一人 10 分钟内只记一次。员工看不到这里。', style: _s(11, LhColors.mute2)),
      ),
    ];
  }

  Widget _viewLogRow(Map<String, dynamic> e) {
    final viewer = (e['viewerName'] ?? '').toString();
    final target = (e['targetName'] ?? '').toString();
    final targetId = _int(e['targetId']);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: targetId > 0 ? () => _openUser(targetId) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${viewer.isEmpty ? '#${e['viewerId']}' : viewer} 看了 ${target.isEmpty ? '#$targetId' : target}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _s(14, LhColors.ink),
              ),
            ),
            Text((e['at'] ?? '').toString(), style: _s(12, LhColors.mute2)),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────── 3 规则（可改） ─────────────────────────────

  static const _ruleFields = <(String, String)>[
    ('productGroup', '板块/类型'),
    ('productName', '产品'),
    ('productL3', '三级'),
    ('province', '省份'),
    ('channelGroup', '渠道组'),
    ('channelName', '渠道'),
  ];

  String _ruleLabel(Map<String, dynamic> r) {
    final parts = <String>[
      for (final f in const ['productGroup', 'productName', 'productL3', 'supplyGroup', 'province', 'channelGroup', 'channelName'])
        if ((r[f] ?? '').toString().trim().isNotEmpty) r[f].toString().trim(),
    ];
    return parts.isEmpty ? '全部' : parts.join(' · ');
  }

  Widget _adminRuleRow(Map<String, dynamic> u, Map<String, dynamic> r, String today) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _locked ? null : () => _editRule(u, r),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(_ruleLabel(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _s(14, _ruleActive(r, today) ? LhColors.ink : LhColors.mute2)),
          ),
          if (r['kpiTask'] == true) ...[const SizedBox(width: 6), _chip('绩效任务', fg: _kPermKpi, bg: _kPermKpiSoft)],
          const SizedBox(width: 8),
          Text(
            r['enabled'] != true
                ? '已停用'
                : !_ruleActive(r, today)
                    ? '未生效'
                    : ((r['validTo'] ?? '').toString().isEmpty ? '永久' : '至 ${_md(r['validTo'].toString())}'),
            style: _s(12, LhColors.mute2),
          ),
          _chevron(),
        ],
      ),
    ),
  );

  Widget _layerRulesEdit(Map<String, dynamic> u, List<Map<String, dynamic>> rules) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final activeRules = rules.where((r) => r['enabled'] == true).toList();
    final disabledRules = rules.where((r) => r['enabled'] != true).toList();
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      children: [
        _layerHead(3, '规则', '板块里能看哪些数据'),
        if (activeRules.isEmpty) ...[
          _divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(u['viewAll'] == true ? '看全部数据，不需要规则' : '没有启用中的规则：有板块入口的话按全量看', style: _s(13, LhColors.mute2)),
          ),
        ],
        for (final r in activeRules) ...[_divider(), _adminRuleRow(u, r, today)],
        // 2026-12-16 · 他的绩效任务也算数据规则（绩效那边维护，这里只读）。
        for (final r in _list(u['rules']).where((r) => r['source'] == 'kpi')) ...[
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
                const SizedBox(width: 6),
                _chip('来自绩效', fg: _kPermKpi, bg: _kPermKpiSoft),
              ],
            ),
          ),
        ],
        if (disabledRules.isNotEmpty) ...[
          _divider(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _showDisabledRules = !_showDisabledRules),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                _showDisabledRules ? '收起已停用的规则 ▴' : '还有 ${disabledRules.length} 条已停用规则 ▾',
                textAlign: TextAlign.center,
                style: _s(12, LhColors.mute2),
              ),
            ),
          ),
          if (_showDisabledRules)
            for (final r in disabledRules) ...[_divider(), _adminRuleRow(u, r, today)],
        ],
        _divider(),
        TextButton.icon(
          onPressed: _locked ? null : () => _editRule(u, null),
          style: TextButton.styleFrom(foregroundColor: _c(LhColors.purple), alignment: Alignment.centerLeft),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('加一条规则'),
        ),
      ],
    );
  }

  bool _ruleActive(Map<String, dynamic> r, String today) {
    if (r['enabled'] != true) return false;
    final from = (r['validFrom'] ?? '').toString();
    final to = (r['validTo'] ?? '').toString();
    if (from.isNotEmpty && today.compareTo(from) < 0) return false;
    if (to.isNotEmpty && today.compareTo(to) > 0) return false;
    return true;
  }

  Future<void> _editRule(Map<String, dynamic> u, Map<String, dynamic>? r) async {
    final ctrls = {
      for (final f in _ruleFields) f.$1: TextEditingController(text: (r?[f.$1] ?? '').toString()),
      'validFrom': TextEditingController(text: (r?['validFrom'] ?? '').toString()),
      'validTo': TextEditingController(text: (r?['validTo'] ?? '').toString()),
    };
    var kpi = r?['kpiTask'] == true;
    var enabled = r == null || r['enabled'] == true;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(r == null ? '加一条规则' : '改规则'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in _ruleFields)
                  TextField(
                    controller: ctrls[f.$1],
                    decoration: InputDecoration(labelText: f.$2, hintText: '不填 = 不限', isDense: true),
                  ),
                TextField(
                  controller: ctrls['validFrom'],
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(labelText: '开始日期', hintText: 'YYYY-MM-DD，不填 = 不限', isDense: true),
                ),
                TextField(
                  controller: ctrls['validTo'],
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(labelText: '有效至', hintText: 'YYYY-MM-DD，不填 = 永久', isDense: true),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('绩效任务'),
                  value: kpi,
                  onChanged: (v) => setLocal(() => kpi = v),
                ),
                if (r != null)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用'),
                    value: enabled,
                    onChanged: (v) => setLocal(() => enabled = v),
                  ),
              ],
            ),
          ),
          actions: [
            if (r != null)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('delete'),
                style: TextButton.styleFrom(foregroundColor: _kPermOff),
                child: const Text('删除'),
              ),
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.of(ctx).pop('save'), child: const Text('保存')),
          ],
        ),
      ),
    );
    final values = {for (final e in ctrls.entries) e.key: e.value.text.trim()};
    for (final c in ctrls.values) {
      c.dispose();
    }
    if (result == null || !mounted) return;
    if (result == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('删除这条规则？'),
          content: Text('「${_ruleLabel(r!)}」删除后不能恢复。'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('删除')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      await _ruleAction(() => widget.service.deletePermRule(_int(r!['id'])));
      return;
    }
    final body = <String, dynamic>{
      'userId': _int(u['userId']),
      // 没在表单里的坐标（供给组 / 备注）原样带回去，免得改一下就丢了。
      'supplyGroup': (r?['supplyGroup'] ?? '').toString(),
      'note': (r?['note'] ?? '').toString(),
      for (final f in _ruleFields) f.$1: values[f.$1] ?? '',
      'validFrom': values['validFrom'] ?? '',
      'validTo': values['validTo'] ?? '',
      'kpiTask': kpi,
      'enabled': enabled,
    };
    await _ruleAction(() => widget.service.savePermRule(body, id: r == null ? null : _int(r['id'])));
  }

  Future<void> _ruleAction(Future<void> Function() run) async {
    if (_locked) return;
    setState(() => _saving = true);
    try {
      await run();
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

  // ───────────────────────────── 复制权限 ─────────────────────────────

  Widget _copyCard(Map<String, dynamic> u) => _card(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
    children: [
      TextButton.icon(
        onPressed: _locked ? null : () => _copyFrom(u),
        style: TextButton.styleFrom(
          foregroundColor: _c(LhColors.purple),
          alignment: Alignment.centerLeft,
          minimumSize: const Size.fromHeight(48),
        ),
        icon: const Icon(Icons.content_copy_rounded, size: 18),
        label: const Text('从别人那里复制权限'),
      ),
    ],
  );

  Future<void> _copyFrom(Map<String, dynamic> u) async {
    final toId = _int(u['userId']);
    final toName = (u['userName'] ?? '').toString();
    final people = _list(_overview['users']).where((p) => _int(p['userId']) != toId).toList();
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _CopyPicker(people: people, style: _s),
    );
    if (picked == null || !mounted) return;
    final fromName = (picked['userName'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('把 $fromName 的权限复制给 $toName？'),
        content: Text('板块、细项、数据范围、规则、例外都会和 $fromName 一样，$toName 现在的会被替换。「可切换视角」不复制。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('复制')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _ruleAction(() async {
      await widget.service.copyPerm(fromUserId: _int(picked['userId']), toUserId: toId);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已复制 $fromName 的权限')));
      }
    });
  }

  String _md(String ymd) {
    final d = DateTime.tryParse(ymd);
    if (d == null) return ymd;
    return '${d.month}-${d.day.toString().padLeft(2, '0')}';
  }
}

/// 复制权限：挑一个来源人（搜姓名或部门）。
class _CopyPicker extends StatefulWidget {
  const _CopyPicker({required this.people, required this.style});

  final List<Map<String, dynamic>> people;
  final TextStyle Function(double size, Color color, {FontWeight w, double? height}) style;

  @override
  State<_CopyPicker> createState() => _CopyPickerState();
}

class _CopyPickerState extends State<_CopyPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim();
    final list = widget.people
        .where((p) => q.isEmpty || '${p['userName'] ?? ''}'.contains(q) || '${p['department'] ?? ''}'.contains(q))
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text('复制谁的权限', style: widget.style(16, LhColors.ink, w: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(isDense: true, hintText: '搜姓名或部门', prefixIcon: Icon(Icons.search_rounded)),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final p = list[i];
                    return ListTile(
                      title: Text('${p['userName'] ?? ''}'),
                      subtitle: '${p['department'] ?? ''}'.isEmpty ? null : Text('${p['department']}'),
                      onTap: () => Navigator.of(ctx).pop(p),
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

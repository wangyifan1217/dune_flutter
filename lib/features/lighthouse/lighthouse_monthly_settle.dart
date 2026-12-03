import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/http/session_http.dart';
import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import 'lighthouse_hscroll.dart';
import 'lighthouse_theme.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 › 运营 › 日清月结 › 月结（2026-12 整改）
//
//   依据：2026-11-26 运营对账专题会 +《1.0 日清月结》Excel，
//   原型：claude 画布「日清月结 · 整改原型」② 应收、③ 应付。
//   · 对账只在月结里做：应收（能源 / 运营商 / 多渠道）、应付（推广商，按省）；
//   · 一行 = 项目 × 省份（应付为推广渠道），一列 = 账单月份；
//   · 已对账未回款 = 红，超账期 = 深红「逾期」，回了 = 白，资管还没对账 = 虚线「未出」；
//   · 有情况说明才显示，没有就不备注；业务 / 运营只看自己的行，领导看全部、能换负责人。
//   数据：千机 /qianji/monthly-settle/matrix（读资管应收 / 应付账单，只读）。
// ════════════════════════════════════════════════════════════════════════

class MonthlySettleCell {
  const MonthlySettleCell({
    required this.month,
    required this.state,
    required this.amount,
    required this.unpaid,
    required this.overdueDays,
  });

  final String month;

  /// paid / unpaid / overdue / unreconciled / none
  final String state;
  final double amount;
  final double unpaid;
  final int overdueDays;

  factory MonthlySettleCell.fromJson(Map<String, dynamic> j) => MonthlySettleCell(
    month: '${j['month'] ?? ''}',
    state: '${j['state'] ?? 'none'}',
    amount: _num(j['amountYuan']),
    unpaid: _num(j['unpaidYuan']),
    overdueDays: _num(j['overdueDays']).round(),
  );
}

class MonthlySettleNote {
  const MonthlySettleNote({required this.body, required this.author, required this.updatedAt});

  final String body;
  final String author;
  final String updatedAt;

  static MonthlySettleNote? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final body = '${raw['body'] ?? ''}'.trim();
    if (body.isEmpty) return null;
    return MonthlySettleNote(
      body: body,
      author: '${raw['authorName'] ?? ''}'.trim(),
      updatedAt: '${raw['updatedAt'] ?? ''}',
    );
  }
}

class MonthlySettleRow {
  const MonthlySettleRow({
    required this.key,
    required this.name,
    required this.project,
    required this.termDays,
    required this.unpaid,
    required this.overdue,
    required this.biz,
    required this.ops,
    required this.note,
    required this.canNote,
    required this.cells,
    this.earlierUnpaid = 0,
  });

  final String key;
  final String name;
  final String project;
  final int termDays;
  final double unpaid;
  final double overdue;
  final String biz;
  final String ops;
  final MonthlySettleNote? note;
  final bool canNote;
  final List<MonthlySettleCell> cells;

  /// 表格最左一个月之前的账单还没回的钱（已算进 [unpaid]），显示在「更早」列。
  final double earlierUnpaid;

  factory MonthlySettleRow.fromJson(Map<String, dynamic> j) => MonthlySettleRow(
    key: '${j['key'] ?? ''}',
    name: '${j['name'] ?? ''}',
    project: '${j['project'] ?? ''}',
    termDays: _num(j['termDays']).round(),
    unpaid: _num(j['unpaidYuan']),
    overdue: _num(j['overdueYuan']),
    biz: '${j['bizOwner'] ?? ''}'.trim(),
    ops: '${j['opsOwner'] ?? ''}'.trim(),
    note: MonthlySettleNote.fromJson(j['note']),
    canNote: j['canNote'] == true,
    cells: _list(j['cells']).map(MonthlySettleCell.fromJson).toList(growable: false),
    earlierUnpaid: _num(j['earlierUnpaidYuan']),
  );
}

class MonthlySettleSection {
  const MonthlySettleSection({
    required this.title,
    required this.termLabel,
    required this.unpaid,
    required this.overdue,
    required this.rows,
    required this.idleRows,
  });

  final String title;
  final String termLabel;
  final double unpaid;
  final double overdue;
  final List<MonthlySettleRow> rows;
  final List<String> idleRows;

  factory MonthlySettleSection.fromJson(Map<String, dynamic> j) => MonthlySettleSection(
    title: '${j['title'] ?? ''}',
    termLabel: '${j['termLabel'] ?? ''}',
    unpaid: _num(j['unpaidYuan']),
    overdue: _num(j['overdueYuan']),
    rows: _list(j['rows']).map(MonthlySettleRow.fromJson).toList(growable: false),
    idleRows: [
      if (j['idleRows'] is List)
        for (final v in j['idleRows'] as List) '$v',
    ],
  );
}

class MonthlySettleMatrix {
  const MonthlySettleMatrix({
    required this.side,
    required this.months,
    required this.unpaid,
    required this.overdue,
    required this.overdueRows,
    required this.pendingMonth,
    required this.viewAll,
    required this.canEditOwner,
    required this.mineRows,
    required this.sections,
  });

  final String side;
  final List<String> months;
  final double unpaid;
  final double overdue;
  final int overdueRows;
  final String pendingMonth;
  final bool viewAll;
  final bool canEditOwner;
  final int mineRows;
  final List<MonthlySettleSection> sections;

  factory MonthlySettleMatrix.fromJson(Map<String, dynamic> j) => MonthlySettleMatrix(
    side: '${j['side'] ?? 'receivable'}',
    months: [
      if (j['months'] is List)
        for (final v in j['months'] as List) '$v',
    ],
    unpaid: _num(j['unpaidYuan']),
    overdue: _num(j['overdueYuan']),
    overdueRows: _num(j['overdueRows']).round(),
    pendingMonth: '${j['pendingMonth'] ?? ''}',
    viewAll: j['viewAll'] == true,
    canEditOwner: j['canEditOwner'] == true,
    mineRows: _num(j['mineRows']).round(),
    sections: _list(j['sections']).map(MonthlySettleSection.fromJson).toList(growable: false),
  );
}

double _num(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? 0;
}

List<Map<String, dynamic>> _list(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) Map<String, dynamic>.from(e),
];

/// 元 → 万，表格里统一用万。
String monthlySettleWan(double yuan) {
  if (yuan.abs() < 0.005) return '0';
  final w = yuan / 10000;
  if (w.abs() >= 100) return w.toStringAsFixed(0);
  if (w.abs() >= 1) return w.toStringAsFixed(1);
  return w.toStringAsFixed(2);
}

/// 2026-06 → 6月
String monthlySettleMonthLabel(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) return ym;
  final m = int.tryParse(parts[1]);
  return m == null ? ym : '$m月';
}

/// 后端报错转成中文、能照着处理的话（页面上不出英文）。
String monthlySettleErrorText(int status, String msg) {
  final m = msg.toLowerCase();
  if (status == 503 || m.contains('not configured') || msg.contains('未配置')) {
    return '月结账单库没连上：千机服务（qianji-go）没有拿到 LIGHTHOUSE_DB_DSN，'
        '或启动时连不上灯塔库。配好后重启 qianji-go 再刷新。';
  }
  if (status == 404) return '月结接口还没部署：请更新并重启千机服务（qianji-go）。';
  if (status == 403) return msg.isEmpty || !RegExp(r'[\u4e00-\u9fa5]').hasMatch(msg) ? '没有月结权限' : msg;
  if (status == 502 || m.contains('permission check failed')) return '权限校验失败，请稍后重试。';
  if (msg.isNotEmpty && RegExp(r'[\u4e00-\u9fa5]').hasMatch(msg)) return msg;
  return '月结加载失败（$status），请稍后重试。';
}

class MonthlySettleApi {
  MonthlySettleApi(this.session);

  final AuthSession session;

  /// [months] 不传 = 后端默认：当年 1 月排到上月（和 Excel 一样），更早没回的钱进「更早」列。
  Future<MonthlySettleMatrix> matrix({required String side, int? months}) async {
    final resp = await dunesHttpGet(
      session,
      '/qianji/monthly-settle/matrix?side=${Uri.encodeQueryComponent(side)}'
      '${months == null ? '' : '&months=$months'}',
    );
    return MonthlySettleMatrix.fromJson(_unwrap(resp.statusCode, resp.body));
  }

  Future<void> saveNote({required String side, required String rowKey, required String body}) async {
    final resp = await dunesHttpPost(
      session,
      '/qianji/monthly-settle/note',
      body: jsonEncode({'side': side, 'rowKey': rowKey, 'body': body}),
    );
    _unwrap(resp.statusCode, resp.body);
  }

  Future<void> saveOwner({
    required String side,
    required String project,
    required String rowName,
    required String biz,
    required String ops,
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/qianji/monthly-settle/owner',
      body: jsonEncode({
        'side': side,
        'project': project,
        'rowName': rowName,
        'bizName': biz,
        'opsName': ops,
      }),
    );
    _unwrap(resp.statusCode, resp.body);
  }

  static Map<String, dynamic> _unwrap(int status, String raw) {
    Object? body;
    try {
      body = raw.isEmpty ? const <String, dynamic>{} : jsonDecode(raw);
    } catch (_) {
      body = null;
    }
    if (status >= 400) {
      final msg = body is Map ? (body['message'] ?? body['error'] ?? '') : '';
      throw Exception(monthlySettleErrorText(status, '$msg'.trim()));
    }
    final data = body is Map && body.containsKey('data') ? body['data'] : body;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }
}

/// 外层（运营页）下拉刷新时让月结面板强制重拉。
class LighthouseMonthlySettleRefresh {
  Future<void> Function()? _handler;

  Future<void> refresh() => _handler?.call() ?? Future<void>.value();
}

/// 月结面板：嵌在灯塔 › 运营的日清月结卡片里（月结模式）。
///
/// 2026-12-03 平铺：不再分「应收 / 应付」两个页签，应收（回款）、应付（推广商）
/// 从上往下排开；表格冻结到「逾期」列（Excel 冻结到 F 列），可以打开整表缩放。
class LighthouseMonthlySettlePanel extends StatefulWidget {
  const LighthouseMonthlySettlePanel({
    super.key,
    required this.session,
    this.refresh,
    this.onEdgeBack,
  });

  final AuthSession session;
  final LighthouseMonthlySettleRefresh? refresh;

  /// 横滑表格滑到最左还往右拉：交给外层当右滑返回。
  final VoidCallback? onEdgeBack;

  @override
  State<LighthouseMonthlySettlePanel> createState() => _LighthouseMonthlySettlePanelState();
}

class _LighthouseMonthlySettlePanelState extends State<LighthouseMonthlySettlePanel> {
  late final MonthlySettleApi _api = MonthlySettleApi(widget.session);

  static final Map<(String, int, String), (DateTime, MonthlySettleMatrix)> _cache = {};

  static const _sides = ['receivable', 'payable'];

  final Map<String, MonthlySettleMatrix> _data = {};
  final Map<String, String> _error = {};
  final Set<String> _loading = {};
  final Set<String> _openIdle = {};

  @override
  void initState() {
    super.initState();
    for (final side in _sides) {
      _restore(side);
      unawaited(_load(side));
    }
    widget.refresh?._handler = _reloadAll;
  }

  @override
  void didUpdateWidget(covariant LighthouseMonthlySettlePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refresh != widget.refresh) {
      if (oldWidget.refresh?._handler == _reloadAll) oldWidget.refresh?._handler = null;
      widget.refresh?._handler = _reloadAll;
    }
  }

  @override
  void dispose() {
    if (widget.refresh?._handler == _reloadAll) widget.refresh?._handler = null;
    super.dispose();
  }

  Future<void> _reloadAll() async {
    await Future.wait([for (final side in _sides) _load(side, force: true)]);
  }

  (String, int, String) _cacheKey(String side) => (widget.session.apiBase, widget.session.userId, side);

  void _restore(String side) {
    final hit = _cache[_cacheKey(side)];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 5)) {
      _data[side] = hit.$2;
    }
  }

  Future<void> _load(String side, {bool force = false}) async {
    if (_loading.contains(side)) return;
    if (!force && _data[side] != null) {
      final hit = _cache[_cacheKey(side)];
      if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 5)) return;
    }
    setState(() => _loading.add(side));
    try {
      final m = await _api.matrix(side: side);
      _cache[_cacheKey(side)] = (DateTime.now(), m);
      if (!mounted) return;
      setState(() {
        _data[side] = m;
        _error.remove(side);
      });
    } catch (e) {
      if (!mounted) return;
      final s = e.toString();
      setState(() => _error[side] = s.startsWith('Exception: ') ? s.substring(11) : s);
    } finally {
      if (mounted) setState(() => _loading.remove(side));
    }
  }

  // ── 样式 ──────────────────────────────────────────────────────────────

  static const _kInk = Color(0xFF1F1B2D);
  static const _kInk2 = Color(0xFF5F5873);
  static const _kMute = Color(0xFF6E6880);
  static const _kMute2 = Color(0xFF8A8399);
  static const _kPurple = Color(0xFF7B5CD8);
  static const _kPurpleText = Color(0xFF5A458F);
  static const _kLine = Color(0xFFECE7F5);
  static const _kHair = Color(0xFFF1EEF6);
  static const _kSoft = Color(0xFFF7F3FC);
  static const _kHead = Color(0xFFFBFAFD);
  static const _kRed = Color(0xFFB3261E);
  static const _kRedText = Color(0xFF8E2F22);
  static const _kRedBg = Color(0xFFFCECEA);
  static const _kRedDeep = Color(0xFFF6CFC9);

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, x, role: role);

  TextStyle _t(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _kInk,
    bool tabular = false,
    double? height,
  }) {
    final s = LhTypography.sans(context: context, size: size, weight: weight, color: _c(color), height: height);
    return tabular ? s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]) : s;
  }

  BoxDecoration _box({Color color = Colors.white, double radius = 12, Color border = _kLine}) => BoxDecoration(
    color: _c(color, role: DunesColorRole.surface),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: _c(border, role: DunesColorRole.border), width: 0.8),
  );

  Widget _chip(String text, {Color bg = _kSoft, Color fg = _kPurpleText}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: _c(bg, role: DunesColorRole.surface), borderRadius: BorderRadius.circular(7)),
    child: Text(text, style: _t(11.5, weight: FontWeight.w600, color: fg)),
  );

  // ── 页面 ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final side in _sides) ...[
          if (side != _sides.first) const SizedBox(height: 22),
          _sideBlock(side),
        ],
      ],
    );
  }

  /// 应收 / 应付各一段，从上往下排开。
  Widget _sideBlock(String side) {
    final pay = side == 'payable';
    final data = _data[side];
    final error = _error[side];
    final loading = _loading.contains(side);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 16,
              decoration: BoxDecoration(
                color: _c(pay ? const Color(0xFFB98A2E) : _kPurple),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(pay ? '应付 · 推广商' : '应收 · 回款', style: _t(16, weight: FontWeight.w800)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                pay ? '能源 / 运营商项目付给推广渠道' : '能源 · 运营商 · 多渠道',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(11.5, color: _kMute),
              ),
            ),
            if (loading && data != null)
              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
        const SizedBox(height: 12),
        if (data == null && loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (data == null && error != null)
          _errorBox(side, error)
        else if (data != null) ...[
          _kpis(data),
          const SizedBox(height: 12),
          _legend(pay),
          const SizedBox(height: 12),
          if (data.sections.isEmpty)
            _emptyBox(data)
          else
            for (final sec in data.sections) ...[
              _section(data, sec),
              const SizedBox(height: 12),
            ],
          Text(
            // 2026-12-03：以前写「待结算 = 双方对账金额 − 退费」，但算的是账单金额 − 已付，
            // 没扣退费也没有欠票，文案照实写。
            pay
                ? '数据来自资管应付账单；待打款 = 账单金额 − 已付金额，暂未扣减退费、未含渠道欠票'
                : '数据来自资管应收账单；账期内未回款是正常等待，超过账期才算逾期；'
                    '「更早」= ${data.months.isEmpty ? '表格最左一个月' : monthlySettleMonthLabel(data.months.first)}之前还没回的钱',
            textAlign: TextAlign.center,
            style: _t(11, color: _kMute2, height: 1.4),
          ),
        ],
      ],
    );
  }

  Widget _kpis(MonthlySettleMatrix m) {
    final pay = m.side == 'payable';
    Widget tile(String label, String value, String unit, {String sub = '', bool red = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
        decoration: BoxDecoration(
          color: _c(red ? _kRedBg : _kSoft, role: DunesColorRole.surface),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(11.5, color: red ? _kRedText : _kMute)),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: value, style: _t(19, weight: FontWeight.w700, color: red ? _kRed : _kInk, tabular: true)),
                  TextSpan(text: unit, style: _t(11.5, color: red ? _kRed : _kInk)),
                ],
              ),
              maxLines: 1,
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(10.5, color: red ? _kRedText : _kMute)),
            ],
          ],
        ),
      ),
    );
    final pending = m.pendingMonth.isEmpty ? '无' : monthlySettleMonthLabel(m.pendingMonth);
    return Row(
      children: [
        tile(pay ? '待打款' : '待回款', monthlySettleWan(m.unpaid), '万'),
        const SizedBox(width: 8),
        tile('逾期', monthlySettleWan(m.overdue), '万', sub: m.overdueRows > 0 ? '${m.overdueRows} 行' : '', red: m.overdue >= 0.005),
        const SizedBox(width: 8),
        tile('账单未出', pending, '', sub: m.pendingMonth.isEmpty ? '' : '等资管对账'),
        const SizedBox(width: 8),
        tile('我负责', '${m.mineRows}', '行', sub: m.viewAll ? '你能看全部' : '只看自己的行'),
      ],
    );
  }

  Widget _legend(bool pay) {
    Widget item(Color fill, String text, {bool dashed = false, Color? border}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: dashed ? null : _c(fill, role: DunesColorRole.surface),
            borderRadius: BorderRadius.circular(3),
            border: border == null && !dashed
                ? null
                : Border.all(color: _c(border ?? const Color(0xFFB9B4C8), role: DunesColorRole.border), width: 0.8),
          ),
        ),
        const SizedBox(width: 5),
        Text(text, style: _t(11, color: _kMute)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        item(Colors.white, pay ? '已打款' : '已回款', border: const Color(0xFFDDD5C0)),
        item(_kRedBg, pay ? '已对账 · 未打款' : '已对账 · 未回款'),
        item(_kRedDeep, '超账期（逾期）'),
        item(Colors.white, '资管未对账', dashed: true),
        Text('单位：万元', style: _t(11, color: _kMute2)),
      ],
    );
  }

  Widget _section(MonthlySettleMatrix m, MonthlySettleSection sec) {
    final pay = m.side == 'payable';
    final notes = [
      for (final r in sec.rows)
        if (r.note != null) r,
    ];
    final idleOpen = _openIdle.contains('${m.side}|${sec.title}');
    return Container(
      decoration: _box(radius: 14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _c(_kHead, role: DunesColorRole.surface),
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    pay ? '推广商 · ${sec.title}' : sec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(14.5, weight: FontWeight.w700),
                  ),
                ),
                if (sec.termLabel.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _chip('账期 ${sec.termLabel}'),
                ],
                const Spacer(),
                Text.rich(
                  TextSpan(
                    style: _t(12, color: _kMute),
                    children: [
                      TextSpan(text: pay ? '待打款 ' : '待回款 '),
                      TextSpan(text: monthlySettleWan(sec.unpaid), style: _t(12, weight: FontWeight.w700, tabular: true)),
                      if (sec.overdue >= 0.005) ...[
                        const TextSpan(text: ' · 逾期 '),
                        TextSpan(text: monthlySettleWan(sec.overdue), style: _t(12, weight: FontWeight.w700, color: _kRed, tabular: true)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 0.8, color: _c(_kLine, role: DunesColorRole.border)),
          if (sec.rows.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text('单位：万元 · 点行看明细', style: _t(11, color: _kMute2)),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _openZoom(m, sec),
                    icon: const Icon(Icons.open_in_full_rounded, size: 14),
                    label: const Text('整表'),
                  ),
                ],
              ),
            ),
            _table(m, sec),
          ],
          for (final r in notes) _noteLine(m, r),
          if (sec.idleRows.isNotEmpty)
            InkWell(
              onTap: () => setState(() {
                final k = '${m.side}|${sec.title}';
                if (!_openIdle.remove(k)) _openIdle.add(k);
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sec.rows.isEmpty ? '本期没有账单' : '其余 ${sec.idleRows.length} 个本期没有账单',
                            style: _t(12, color: _kMute),
                          ),
                        ),
                        Text(idleOpen ? '收起' : '展开', style: _t(12, weight: FontWeight.w600, color: _kPurple)),
                      ],
                    ),
                    if (idleOpen) ...[
                      const SizedBox(height: 6),
                      Text(sec.idleRows.join(' · '), style: _t(12, color: _kInk2, height: 1.6)),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static const double _rowH = 50;
  // 2026-12-03：待回款 / 逾期跟省份一起冻结（Excel 冻结到 F 列），三列加起来不能太宽。
  static const double _nameW = 96;
  static const double _sumW = 56;
  static const double _monthW = 58;

  /// 一个项目的矩阵。冻结 = 省份（推广渠道）+ 待回款 + 逾期；右边 = 更早 + 各月，可横滑。
  /// [full] = 放到整表缩放里：不套横滑，整张铺开。
  Widget _table(MonthlySettleMatrix m, MonthlySettleSection sec, {bool full = false}) {
    final pay = m.side == 'payable';
    final hasEarlier = sec.rows.any((r) => r.earlierUnpaid >= 0.005);
    Widget head(String text, double w, {TextAlign align = TextAlign.right}) => Container(
      width: w,
      height: 32,
      alignment: align == TextAlign.left ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(11.5, color: _kMute)),
    );
    BoxDecoration rowLine() => BoxDecoration(
      border: Border(bottom: BorderSide(color: _c(_kHair, role: DunesColorRole.border), width: 0.8)),
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          color: _c(_kHead, role: DunesColorRole.surface),
          child: Row(
            children: [
              head(pay ? '推广渠道' : '省份', _nameW, align: TextAlign.left),
              head(pay ? '待打款' : '待回款', _sumW),
              head('逾期', _sumW),
            ],
          ),
        ),
        for (final r in sec.rows)
          InkWell(
            onTap: full ? null : () => _openRow(m, r),
            child: Container(
              height: _rowH,
              decoration: rowLine(),
              child: Row(
                children: [
                  Container(
                    width: _nameW,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          _ownersShort(r),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(10.5, color: r.biz.isEmpty && r.ops.isEmpty ? _kRedText : _kMute),
                        ),
                      ],
                    ),
                  ),
                  _numCell(monthlySettleWan(r.unpaid), _sumW, bold: true),
                  _numCell(
                    monthlySettleWan(r.overdue),
                    _sumW,
                    bold: r.overdue >= 0.005,
                    color: r.overdue >= 0.005 ? _kRed : _kMute2,
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    // 月份列宽：至少 58，月份少的时候平分剩下的宽度，表格铺满不留白。
    Widget rightOf(double colW) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          color: _c(_kHead, role: DunesColorRole.surface),
          child: Row(
            children: [
              if (hasEarlier) head('更早', colW),
              for (final mo in m.months) head(monthlySettleMonthLabel(mo), colW),
            ],
          ),
        ),
        for (final r in sec.rows)
          InkWell(
            onTap: full ? null : () => _openRow(m, r),
            child: Container(
              height: _rowH,
              decoration: rowLine(),
              child: Row(
                children: [
                  if (hasEarlier)
                    r.earlierUnpaid >= 0.005
                        ? _monthCell(width: colW, MonthlySettleCell(
                            month: '',
                            // 更早的钱是不是已逾期，后端没单独给，统一按「已对账未回」标红。
                            state: 'unpaid',
                            amount: r.earlierUnpaid,
                            unpaid: r.earlierUnpaid,
                            overdueDays: 0,
                          ))
                        : _monthCell(width: colW, const MonthlySettleCell(month: '', state: 'none', amount: 0, unpaid: 0, overdueDays: 0)),
                  for (final c in r.cells) _monthCell(c, width: colW),
                ],
              ),
            ),
          ),
      ],
    );

    final frozen = Container(
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: _c(_kLine, role: DunesColorRole.border), width: 0.8)),
      ),
      child: left,
    );
    if (full) {
      return Container(
        decoration: _box(radius: 12),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [frozen, rightOf(_monthW)],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        frozen,
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final cols = m.months.length + (hasEarlier ? 1 : 0);
              final fill = box.maxWidth.isFinite && cols > 0 ? (box.maxWidth / cols).floorToDouble() : 0.0;
              return LighthouseHScroll(
                fadeColor: _c(Colors.white, role: DunesColorRole.surface),
                onEdgeBack: widget.onEdgeBack,
                child: rightOf(fill > _monthW ? fill : _monthW),
              );
            },
          ),
        ),
      ],
    );
  }

  void _openZoom(MonthlySettleMatrix m, MonthlySettleSection sec) {
    final pay = m.side == 'payable';
    unawaited(showLighthouseTableZoom(
      context: context,
      title: '${pay ? '应付 · 推广商 · ' : '应收 · '}${sec.title} · 单位万元',
      table: () => _table(m, sec, full: true),
    ));
  }

  String _ownersShort(MonthlySettleRow r) {
    if (r.biz.isEmpty && r.ops.isEmpty) return '未配负责人';
    final b = r.biz.isEmpty ? '—' : r.biz;
    final o = r.ops.isEmpty ? '—' : r.ops;
    return '$b / $o';
  }

  Widget _numCell(String text, double w, {bool bold = false, Color color = _kInk}) => Container(
    width: w,
    alignment: Alignment.centerRight,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(text, style: _t(12.5, weight: bold ? FontWeight.w700 : FontWeight.w400, color: color, tabular: true)),
  );

  Widget _monthCell(MonthlySettleCell c, {double width = _monthW}) {
    Color? bg;
    Color fg = _kInk;
    var text = c.state == 'none' ? '' : monthlySettleWan(c.amount);
    var weight = FontWeight.w400;
    var dashed = false;
    switch (c.state) {
      case 'unpaid':
        bg = _kRedBg;
        fg = _kRedText;
      case 'overdue':
        bg = _kRedDeep;
        fg = _kRedText;
        weight = FontWeight.w700;
      case 'unreconciled':
        text = '未出';
        fg = _kMute2;
        dashed = true;
      case 'none':
        text = '·';
        fg = const Color(0xFFC9C4D6);
    }
    return Container(
      width: width,
      height: _rowH,
      padding: const EdgeInsets.all(4),
      child: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: bg == null ? null : _c(bg, role: DunesColorRole.surface),
          borderRadius: BorderRadius.circular(6),
          border: dashed ? Border.all(color: _c(const Color(0xFFD6D1E2), role: DunesColorRole.border), width: 0.8) : null,
        ),
        child: Text(text, style: _t(dashed ? 11 : 12.5, weight: weight, color: fg, tabular: true)),
      ),
    );
  }

  Widget _noteLine(MonthlySettleMatrix m, MonthlySettleRow r) => InkWell(
    onTap: () => _openRow(m, r),
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFFFFDFF), role: DunesColorRole.surface),
        border: Border(bottom: BorderSide(color: _c(_kHair, role: DunesColorRole.border), width: 0.8)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _chip('${r.name} · 情况说明', bg: _kRedBg, fg: _kRedText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              r.note!.author.isEmpty ? r.note!.body : '${r.note!.body} — ${r.note!.author}',
              style: _t(12, color: const Color(0xFF4A3A7A), height: 1.5),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _errorBox(String side, String error) => Container(
    padding: const EdgeInsets.all(16),
    decoration: _box(radius: 14),
    child: Row(
      children: [
        Expanded(child: Text(error, style: _t(13, color: _kInk2, height: 1.45))),
        TextButton(onPressed: () => _load(side, force: true), child: const Text('重试')),
      ],
    ),
  );

  Widget _emptyBox(MonthlySettleMatrix m) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    decoration: _box(radius: 12),
    child: Text(
      m.viewAll
          ? (m.side == 'payable' ? '近 ${m.months.length} 个月没有推广商应付账单' : '近 ${m.months.length} 个月没有应收账单')
          : '负责人表里还没有你的行。如果你负责某个省或项目，请联系领导在月结里把你配上。',
      style: _t(12.5, color: _kMute, height: 1.45),
    ),
  );

  // ── 行详情：按月明细 + 情况说明 + 换负责人 ───────────────────────────────

  Future<void> _openRow(MonthlySettleMatrix m, MonthlySettleRow r) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _RowSheet(
        api: _api,
        side: m.side,
        row: r,
        canEditOwner: m.canEditOwner,
      ),
    );
    if (changed == true && mounted) {
      await _load(m.side, force: true);
    }
  }
}

class _RowSheet extends StatefulWidget {
  const _RowSheet({required this.api, required this.side, required this.row, required this.canEditOwner});

  final MonthlySettleApi api;
  final String side;
  final MonthlySettleRow row;
  final bool canEditOwner;

  @override
  State<_RowSheet> createState() => _RowSheetState();
}

class _RowSheetState extends State<_RowSheet> {
  late final TextEditingController _note = TextEditingController(text: widget.row.note?.body ?? '');
  late final TextEditingController _biz = TextEditingController(text: widget.row.biz);
  late final TextEditingController _ops = TextEditingController(text: widget.row.ops);
  bool _saving = false;
  String _error = '';

  @override
  void dispose() {
    _note.dispose();
    _biz.dispose();
    _ops.dispose();
    super.dispose();
  }

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, x, role: role);

  TextStyle _t(double size, {FontWeight weight = FontWeight.w400, Color color = const Color(0xFF1F1B2D), double? height}) =>
      LhTypography.sans(context: context, size: size, weight: weight, color: _c(color), height: height);

  Future<void> _save() async {
    final r = widget.row;
    final noteChanged = _note.text.trim() != (r.note?.body ?? '');
    final ownerChanged = widget.canEditOwner && (_biz.text.trim() != r.biz || _ops.text.trim() != r.ops);
    if (!noteChanged && !ownerChanged) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      if (noteChanged) {
        await widget.api.saveNote(side: widget.side, rowKey: r.key, body: _note.text.trim());
      }
      if (ownerChanged) {
        await widget.api.saveOwner(
          side: widget.side,
          project: r.project,
          rowName: r.name,
          biz: _biz.text.trim(),
          ops: _ops.text.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      final s = e.toString();
      if (mounted) {
        setState(() {
          _saving = false;
          _error = s.startsWith('Exception: ') ? s.substring(11) : s;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final pay = widget.side == 'payable';
    final inset = MediaQuery.of(context).viewInsets.bottom;
    String stateText(MonthlySettleCell c) => switch (c.state) {
      'paid' => pay ? '已打款' : '已回款',
      'unpaid' => pay ? '已对账未打款' : '已对账未回款',
      'overdue' => c.overdueDays > 0 ? '逾期 ${c.overdueDays} 天' : '逾期',
      'unreconciled' => '资管未对账',
      _ => '无账单',
    };
    Color stateColor(String s) => switch (s) {
      'unpaid' || 'overdue' => const Color(0xFF8E2F22),
      'paid' => const Color(0xFF2F7A3A),
      _ => const Color(0xFF8A8399),
    };
    final owners = r.biz.isEmpty && r.ops.isEmpty
        ? '还没配负责人'
        : '业务 ${r.biz.isEmpty ? '—' : r.biz} · 运营 ${r.ops.isEmpty ? '—' : r.ops}';

    InputDecoration deco(String hint) => InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: _c(const Color(0xFFFBFAFD), role: DunesColorRole.surface),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: _c(const Color(0xFFE4DCF4), role: DunesColorRole.border)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: _c(const Color(0xFFE4DCF4), role: DunesColorRole.border)),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.of(context).size.height * 0.86),
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            decoration: BoxDecoration(
              color: _c(Colors.white, role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(18),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${r.project} · ${r.name}', style: _t(16, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(owners, style: _t(12, color: const Color(0xFF6E6880))),
                  if (r.ops.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text('报表出没出、钱回没回，可以直接问运营 ${r.ops}', style: _t(12, color: const Color(0xFF6E6880))),
                  ],
                  const SizedBox(height: 14),
                  for (final c in r.cells.reversed)
                    if (c.state != 'none')
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            SizedBox(width: 56, child: Text(monthlySettleMonthLabel(c.month), style: _t(13, weight: FontWeight.w600))),
                            Expanded(child: Text('${monthlySettleWan(c.amount)} 万', style: _t(13))),
                            if (c.unpaid >= 0.005)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: Text('未回 ${monthlySettleWan(c.unpaid)} 万', style: _t(12, color: const Color(0xFF8E2F22))),
                              ),
                            Text(stateText(c), style: _t(12, weight: FontWeight.w600, color: stateColor(c.state))),
                          ],
                        ),
                      ),
                  const SizedBox(height: 14),
                  Text('情况说明', style: _t(13.5, weight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (r.canNote)
                    TextField(
                      controller: _note,
                      maxLines: 3,
                      minLines: 2,
                      maxLength: 300,
                      style: _t(13),
                      decoration: deco('有情况才写，比如「9月返利对方走流程，预计 12/10 到」；清空即删除'),
                    )
                  else
                    Text(r.note?.body ?? '没有情况说明', style: _t(13, color: const Color(0xFF5F5873), height: 1.5)),
                  if (widget.canEditOwner) ...[
                    const SizedBox(height: 10),
                    Text('负责人', style: _t(13.5, weight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _biz, style: _t(13), decoration: deco('业务负责人'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _ops, style: _t(13), decoration: deco('运营负责人'))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('多人用 / 分隔；两个都清空即取消配置', style: _t(11, color: const Color(0xFF8A8399))),
                  ],
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_error, style: _t(12, color: const Color(0xFFB3261E))),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                          child: const Text('关闭'),
                        ),
                      ),
                      if (r.canNote || widget.canEditOwner) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: _saving ? null : _save,
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7B5CD8)),
                            child: Text(_saving ? '保存中…' : '保存'),
                          ),
                        ),
                      ],
                    ],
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

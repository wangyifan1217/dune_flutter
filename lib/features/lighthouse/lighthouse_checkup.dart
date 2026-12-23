import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_feedback.dart';
import 'lighthouse_service.dart';
import 'lighthouse_theme.dart';

part 'lighthouse_checkup_link.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 · AI 体检（2026-12-17，原型「产品卡 · AI 体检」）
//
//   产品卡近14天那块多一个切换：「近14天 | AI 体检」。体检里：
//     · 一句结论（红「2 个项目要处理，影响利润约 1.5 万」/ 绿「没问题」）+ 一句说明；
//     · 逐个项目看：只看异常 / 全部；点开一个项目 = 三个对比数、AI 分析、差在哪里、建议；
//     · 重跑此刻 / 去 AI 工作台追问 / 复制体检发群；当天各版本可切换（12:05 / 15:32 …）。
//   卡片标题旁的角标「要处理 N / 没问题」、列表顶上的汇总条也在这里。
//   数据：lighthouse-go /lighthouse/checkup*（见 internal/lighthouse/checkup*.go）。
//   级别和数字是规则算的，AI 只写原因和建议；模型挂了是模板句，结论照出。
//   2026-12-21 · 要处理的项目下面多「关联提案」和「推送给负责人」，见 lighthouse_checkup_link.dart。
// ═════════════════════════════════════════════════════════════════════════════

const Color _kRed = Color(0xFFDC2626);
const Color _kRedDot = Color(0xFFEF4444);
const Color _kAmber = Color(0xFFB45309);
const Color _kAmberDot = Color(0xFFF59E0B);
const Color _kGreen = Color(0xFF047857);
const Color _kGreenDot = Color(0xFF10B981);

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;

String lhCheckupWan(double yuan) {
  final w = yuan / 10000;
  return '${w.toStringAsFixed(2)}万';
}

class LhCheckupPart {
  const LhCheckupPart({required this.dim, required this.name, required this.diff});
  final String dim;
  final String name;
  final double diff;

  factory LhCheckupPart.fromJson(Map<String, dynamic> j) => LhCheckupPart(
    dim: (j['dim'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    diff: _num(j['diff']),
  );
}

class LhCheckupProject {
  const LhCheckupProject({
    required this.name,
    required this.level,
    required this.issue,
    required this.impact,
    required this.tag,
    required this.today,
    required this.yday,
    required this.base,
    required this.parts,
    required this.why,
    required this.tip,
    required this.byAi,
  });

  final String name;
  final String level; // bad | warn | ok
  final String issue;
  final double impact;
  final String tag;
  final double today;
  final double yday;
  final double base;
  final List<LhCheckupPart> parts;
  final String why;
  final String tip;
  final bool byAi;

  bool get needsFix => level != 'ok';

  factory LhCheckupProject.fromJson(Map<String, dynamic> j) => LhCheckupProject(
    name: (j['name'] ?? '').toString(),
    level: (j['level'] ?? 'ok').toString(),
    issue: (j['issue'] ?? '').toString(),
    impact: _num(j['impact']),
    tag: (j['tag'] ?? '').toString(),
    today: _num(j['today']),
    yday: _num(j['yday']),
    base: _num(j['base']),
    parts: [
      for (final p in (j['parts'] as List? ?? const []))
        if (p is Map) LhCheckupPart.fromJson(Map<String, dynamic>.from(p)),
    ],
    why: (j['why'] ?? '').toString(),
    tip: (j['tip'] ?? '').toString(),
    byAi: j['byAi'] == true,
  );
}

class LhCheckupVersion {
  const LhCheckupVersion({required this.id, required this.runAt, required this.trigger});
  final int id;
  final String runAt;
  final String trigger;
}

class LhCheckupProduct {
  const LhCheckupProduct({
    required this.product,
    required this.level,
    required this.fixCount,
    required this.today,
    required this.headline,
    required this.summary,
    required this.projects,
    required this.okNames,
    required this.runId,
    required this.runAt,
    required this.asOf,
    required this.versions,
    this.review = false,
  });

  final String product;
  final String level;
  final int fixCount;
  final double today;
  final String headline;
  final String summary;
  final List<LhCheckupProject> projects;
  final List<String> okNames;
  final int runId;
  final String runAt;
  final String asOf;
  final List<LhCheckupVersion> versions;

  /// 昨日复盘：看的是那一整天，不写「今日 / 此刻」。
  final bool review;

  bool get needsFix => fixCount > 0;

  factory LhCheckupProduct.fromJson(Map<String, dynamic> j) => LhCheckupProduct(
    product: (j['product'] ?? '').toString(),
    level: (j['level'] ?? 'ok').toString(),
    fixCount: (j['fixCount'] as num?)?.toInt() ?? 0,
    today: _num(j['today']),
    headline: (j['headline'] ?? '').toString(),
    summary: (j['summary'] ?? '').toString(),
    projects: [
      for (final p in (j['projects'] as List? ?? const []))
        if (p is Map) LhCheckupProject.fromJson(Map<String, dynamic>.from(p)),
    ],
    okNames: [for (final n in (j['okNames'] as List? ?? const [])) '$n'],
    runId: (j['runId'] as num?)?.toInt() ?? 0,
    runAt: (j['runAt'] ?? '').toString(),
    asOf: (j['asOf'] ?? '').toString(),
    review: j['review'] == true,
    versions: [
      for (final v in (j['versions'] as List? ?? const []))
        if (v is Map)
          LhCheckupVersion(
            id: (v['id'] as num?)?.toInt() ?? 0,
            runAt: (v['runAt'] ?? '').toString(),
            trigger: (v['trigger'] ?? '').toString(),
          ),
    ],
  );

  /// 重跑 / 切版本拿到的单个产品，沿用原来的版本列表（再补上这一版）。
  LhCheckupProduct withVersions(List<LhCheckupVersion> prior) {
    final list = [...prior];
    if (runId > 0 && !list.any((v) => v.id == runId)) {
      list.add(LhCheckupVersion(id: runId, runAt: runAt, trigger: 'manual'));
    }
    return LhCheckupProduct(
      product: product,
      level: level,
      fixCount: fixCount,
      today: today,
      headline: headline,
      summary: summary,
      projects: projects,
      okNames: okNames,
      runId: runId,
      runAt: runAt,
      asOf: asOf,
      versions: list,
      review: review,
    );
  }
}

class LhCheckupView {
  const LhCheckupView({
    required this.date,
    required this.available,
    required this.restricted,
    required this.runAt,
    required this.fix,
    required this.ok,
    required this.products,
    this.review,
  });

  final String date;
  final bool available;
  final bool restricted;
  final String runAt;
  final int fix;
  final int ok;
  final Map<String, LhCheckupProduct> products;

  /// 今天还没体检时后端带来的昨天那份（昨日复盘）。
  final LhCheckupView? review;

  /// 要处理的里最要紧的那个产品（红的在前，再看几个项目要处理）。
  LhCheckupProduct? get worst {
    LhCheckupProduct? out;
    int rank(LhCheckupProduct p) => (p.level == 'bad' ? 1000 : 0) + p.fixCount;
    for (final p in products.values) {
      if (p.needsFix && (out == null || rank(p) > rank(out))) out = p;
    }
    return out;
  }

  static const empty = LhCheckupView(
    date: '',
    available: false,
    restricted: false,
    runAt: '',
    fix: 0,
    ok: 0,
    products: <String, LhCheckupProduct>{},
  );

  factory LhCheckupView.fromJson(Map<String, dynamic> j) {
    final products = <String, LhCheckupProduct>{};
    for (final p in (j['products'] as List? ?? const [])) {
      if (p is! Map) continue;
      final cp = LhCheckupProduct.fromJson(Map<String, dynamic>.from(p));
      if (cp.product.isNotEmpty) products[cp.product] = cp;
    }
    return LhCheckupView(
      date: (j['date'] ?? '').toString(),
      available: j['available'] == true,
      restricted: j['restricted'] == true,
      runAt: (j['runAt'] ?? '').toString(),
      fix: (j['fix'] as num?)?.toInt() ?? 0,
      ok: (j['ok'] as num?)?.toInt() ?? 0,
      products: products,
      review: j['review'] is Map
          ? LhCheckupView.fromJson(Map<String, dynamic>.from(j['review'] as Map))
          : null,
    );
  }

  LhCheckupView replace(LhCheckupProduct p) {
    final next = Map<String, LhCheckupProduct>.from(products)..[p.product] = p;
    var fix = 0;
    for (final x in next.values) {
      if (x.needsFix) fix++;
    }
    return LhCheckupView(
      date: date,
      available: true,
      restricted: restricted,
      runAt: runAt,
      fix: fix,
      ok: next.length - fix,
      products: next,
      review: review,
    );
  }
}

/// 今天忽略的项目（日期|产品|项目），只在这次打开 App 有效。
final Set<String> _ignoredToday = <String>{};

// ── 标题旁的角标 ─────────────────────────────────────────────────────────────

class LhCheckupBadge extends StatelessWidget {
  const LhCheckupBadge({super.key, required this.product});
  final LhCheckupProduct product;

  @override
  Widget build(BuildContext context) {
    final fix = product.needsFix;
    final fg = fix ? (product.level == 'bad' ? _kRed : _kAmber) : _kGreen;
    final bg = fix
        ? (product.level == 'bad' ? _kRedDot : _kAmberDot).withValues(alpha: 0.12)
        : _kGreenDot.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, bg, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Text(
        fix ? '🩺 要处理 ${product.fixCount}' : '🩺 没问题',
        style: LhTypography.sans(context: context, size: 10.5, weight: FontWeight.w600, color: fg),
      ),
    );
  }
}

// ── 列表顶上的汇总条 ─────────────────────────────────────────────────────────

class LhCheckupSummaryBar extends StatelessWidget {
  const LhCheckupSummaryBar({
    super.key,
    required this.view,
    required this.onlyFix,
    required this.onToggleOnlyFix,
    this.onRerunAll,
    this.rerunning = false,
  });

  final LhCheckupView view;
  final bool onlyFix;
  final VoidCallback onToggleOnlyFix;
  final VoidCallback? onRerunAll;
  final bool rerunning;

  @override
  Widget build(BuildContext context) {
    Widget chip(String text, Color fg, Color dot, {bool active = false, VoidCallback? onTap}) {
      return Semantics(
        button: onTap != null,
        selected: active,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 26),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: DunesColors.resolve(context, dot.withValues(alpha: active ? 0.22 : 0.12), role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: fg.withValues(alpha: active ? 0.6 : 0.25), width: active ? 1.4 : 1),
            ),
            child: Text(text, style: LhTypography.sans(context: context, size: 11, weight: FontWeight.w600, color: fg)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
      child: Row(
        children: [
          Text('🩺 今日体检', style: LhTypography.sans(context: context, size: 12, weight: FontWeight.w700, color: LhColors.ink)),
          const SizedBox(width: 6),
          if (view.runAt.isNotEmpty)
            Text(view.runAt, style: LhTypography.sans(context: context, size: 10.5, color: LhColors.mute2)),
          const Spacer(),
          if (onRerunAll != null) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: rerunning ? null : onRerunAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  rerunning ? '全部重跑中…' : '全部重跑',
                  style: LhTypography.sans(context: context, size: 11, weight: FontWeight.w600, color: LhColors.purple),
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (view.fix > 0) ...[
            chip('${view.fix} 个要处理', _kRed, _kRedDot, active: onlyFix, onTap: onToggleOnlyFix),
            const SizedBox(width: 6),
          ],
          chip('${view.ok} 个没问题', _kGreen, _kGreenDot),
        ],
      ),
    );
  }
}

// ── 近14天 | AI 体检 切换 ────────────────────────────────────────────────────

class LhCheckupSwitch extends StatefulWidget {
  const LhCheckupSwitch({
    super.key,
    required this.chart,
    required this.product,
    required this.date,
    this.initialCheckup = false,
    this.currentProfit,
    this.onRerun,
    this.onVersion,
    this.onAsk,
    this.onUpdated,
    this.service,
  });

  /// 原来的近14天大图。
  final Widget chart;
  final LhCheckupProduct product;
  final String date;
  final bool initialCheckup;

  /// 卡上此刻的利润（元），体检之后变化大时提示重跑。
  final double? currentProfit;
  final Future<LhCheckupProduct> Function(String product)? onRerun;
  final Future<LhCheckupProduct> Function(int id, String product)? onVersion;
  final void Function(LhCheckupProduct p)? onAsk;
  final void Function(LhCheckupProduct p)? onUpdated;

  /// 2026-12-21 · 有了才显示「关联提案 / 推送给负责人」。
  final LighthouseService? service;

  @override
  State<LhCheckupSwitch> createState() => _LhCheckupSwitchState();
}

class _LhCheckupSwitchState extends State<LhCheckupSwitch> {
  late bool _checkup = widget.initialCheckup;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    Widget seg(String label, bool on, VoidCallback onTap, {Widget? trailing}) => Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: on ? DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: on ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 2, offset: const Offset(0, 1))] : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: LhTypography.sans(
                    context: context,
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: on ? LhColors.purple : LhColors.ink2,
                  )),
              if (trailing != null) ...[const SizedBox(width: 4), trailing],
            ],
          ),
        ),
      ),
    );
    final countDot = p.needsFix
        ? Container(
            constraints: const BoxConstraints(minWidth: 16),
            height: 16,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(color: p.level == 'bad' ? _kRedDot : _kAmberDot, borderRadius: BorderRadius.circular(99)),
            child: Text('${p.fixCount}', style: LhTypography.sans(context: context, size: 10.5, weight: FontWeight.w700, color: Colors.white)),
          )
        : Container(width: 6, height: 6, decoration: const BoxDecoration(color: _kGreenDot, shape: BoxShape.circle));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: DunesColors.resolve(context, const Color(0xFFF1EEF6), role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                seg('近14天', !_checkup, () {
                  if (!_checkup) return;
                  LighthouseFeedback.instance.play(LighthouseFeedbackKind.select, sound: false);
                  setState(() => _checkup = false);
                }),
                seg('🩺 AI 体检', _checkup, () {
                  if (_checkup) return;
                  LighthouseFeedback.instance.play(LighthouseFeedbackKind.select, sound: false);
                  setState(() => _checkup = true);
                }, trailing: countDot),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_checkup)
          LhCheckupPanel(
            product: p,
            date: widget.date,
            currentProfit: widget.currentProfit,
            onRerun: widget.onRerun,
            onVersion: widget.onVersion,
            onAsk: widget.onAsk,
            onUpdated: widget.onUpdated,
            service: widget.service,
          )
        else
          widget.chart,
      ],
    );
  }
}

// ── 体检面板 ─────────────────────────────────────────────────────────────────

class LhCheckupPanel extends StatefulWidget {
  const LhCheckupPanel({
    super.key,
    required this.product,
    required this.date,
    this.currentProfit,
    this.onRerun,
    this.onVersion,
    this.onAsk,
    this.onUpdated,
    this.service,
    this.yesterday = false,
  });

  /// 今天还没体检，先放的是昨天那份：抬头写「昨日复盘」。
  final bool yesterday;
  final LhCheckupProduct product;
  final String date;
  final double? currentProfit;
  final Future<LhCheckupProduct> Function(String product)? onRerun;
  final Future<LhCheckupProduct> Function(int id, String product)? onVersion;
  final void Function(LhCheckupProduct p)? onAsk;
  final void Function(LhCheckupProduct p)? onUpdated;
  final LighthouseService? service;

  @override
  State<LhCheckupPanel> createState() => _LhCheckupPanelState();
}

class _LhCheckupPanelState extends State<LhCheckupPanel> {
  late LhCheckupProduct _p = widget.product;
  bool _running = false;
  bool _loadingVersion = false;
  final Set<String> _open = <String>{};

  @override
  void initState() {
    super.initState();
    final first = _p.projects.where((x) => x.needsFix).firstOrNull;
    if (first != null) _open.add(first.name);
  }

  @override
  void didUpdateWidget(covariant LhCheckupPanel old) {
    super.didUpdateWidget(old);
    if (old.product.runId != widget.product.runId) _p = widget.product;
  }

  TextStyle _s(double size, Color color, {FontWeight w = FontWeight.w400, double? height}) =>
      LhTypography.sans(context: context, size: size, color: color, weight: w, height: height);

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) => DunesColors.resolve(context, x, role: role);

  String _ignoreKey(LhCheckupProject x) => '${widget.date}|${_p.product}|${x.name}';

  void _toast(String msg) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _rerun() async {
    final run = widget.onRerun;
    if (run == null || _running) return;
    setState(() => _running = true);
    try {
      final next = (await run(_p.product)).withVersions(_p.versions);
      if (!mounted) return;
      setState(() {
        _p = next;
        _open
          ..clear()
          ..addAll(next.projects.where((x) => x.needsFix).take(1).map((x) => x.name));
      });
      widget.onUpdated?.call(next);
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _pickVersion(LhCheckupVersion v) async {
    final load = widget.onVersion;
    if (load == null || v.id == _p.runId || _loadingVersion) return;
    setState(() => _loadingVersion = true);
    try {
      final next = (await load(v.id, _p.product)).withVersions(_p.versions);
      if (mounted) setState(() => _p = next);
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loadingVersion = false);
    }
  }

  String _copyText() {
    final b = StringBuffer('【灯塔 AI 体检 · ${_p.product}】${_p.runAt} 体检，数据截至 ${_p.asOf}\n');
    b.writeln('结论：${_p.headline}');
    var i = 0;
    for (final x in _p.projects.where((x) => x.needsFix)) {
      i++;
      b.writeln('$i. ${x.name}：${x.issue}。${x.why} 要做：${x.tip}');
    }
    if (_p.okNames.isNotEmpty) b.writeln('不用处理：${_p.okNames.join('、')}');
    return b.toString().trim();
  }

  String _projectCopy(LhCheckupProject x) =>
      '【灯塔 AI 体检 · ${_p.product}】${x.name}：${x.issue}。${x.why} 要做：${x.tip}';

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final fix = p.needsFix;
    final headColor = !fix ? _kGreen : (p.level == 'bad' ? _kRed : _kAmber);
    final shown = p.projects;
    final drift = widget.currentProfit == null ? 0.0 : widget.currentProfit! - p.today;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFFCFBFE), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _c(const Color(0xFFE7E2F0), role: DunesColorRole.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 5,
            children: [
              if (p.versions.length > 1)
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final v in p.versions) _versionPill(v),
                  ],
                ),
              Text(
                '${widget.yesterday ? '昨日复盘 · ' : ''}'
                '${p.review ? (widget.yesterday ? '看的是昨天整天' : '全天复盘') : '${p.runAt} ${_versionActionLabel(p)} · 数据截至 ${p.asOf}'}',
                style: _s(10.5, LhColors.mute2),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_running)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  Text('🩺 AI 正在用此刻的数据重新体检…', style: _s(12, LhColors.purple, w: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('大约 10 秒', style: _s(10.5, LhColors.mute2)),
                ],
              ),
            )
          else ...[
            Text(p.headline, style: _s(13.5, headColor, w: FontWeight.w700)),
            if (p.summary.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(p.summary, style: _s(11.5, LhColors.ink2, height: 1.45)),
            ],
            if (p.projects.isNotEmpty) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  Text('逐个项目看', style: _s(12, LhColors.ink, w: FontWeight.w700)),
                  const SizedBox(width: 6),
                  Text(
                    fix ? '共 ${p.projects.length} 个（${p.fixCount} 个异常已置顶）' : '共 ${p.projects.length} 个',
                    style: _s(10.5, LhColors.mute2),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final x in shown) ...[
                _projectRow(x),
                const SizedBox(height: 5),
              ],
            ],
            if (drift.abs() >= 3000)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '体检之后利润又${drift > 0 ? '多了' : '少了'} ${lhCheckupWan(drift.abs())}，可以重跑看看最新情况。',
                  style: _s(11, _kAmber),
                ),
              ),
          ],
          Container(height: 1, margin: const EdgeInsets.only(top: 3, bottom: 8), color: _c(const Color(0xFFEEEBF4), role: DunesColorRole.border)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.onRerun != null)
                OutlinedButton(
                  onPressed: _running ? null : _rerun,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _c(LhColors.purple),
                    side: BorderSide(color: _c(LhColors.purple), width: 1.1),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    textStyle: _s(11.5, LhColors.purple, w: FontWeight.w600),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(_running ? '体检中…' : '↻ 重跑此刻'),
                ),
              if (widget.onAsk != null)
                FilledButton(
                  onPressed: () => widget.onAsk!(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: _c(LhColors.purple),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    textStyle: _s(11.5, Colors.white, w: FontWeight.w600),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('🩺 去 AI 工作台追问 →'),
                ),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _copyText()));
                  _toast('已复制体检结果，可以直接发群');
                },
                style: TextButton.styleFrom(
                  foregroundColor: _c(LhColors.mute2),
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  textStyle: _s(11.5, LhColors.mute2),
                ),
                child: const Text('复制体检发群'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _versionActionLabel(LhCheckupProduct p) {
    for (final v in p.versions) {
      if (v.id == p.runId) {
        if (v.trigger == 'manual') return '手动重跑';
        if (v.trigger == 'auto' || v.trigger == 'noon') return '自动体检';
      }
    }
    return p.versions.isNotEmpty && p.versions.first.id == p.runId ? '自动体检' : '重跑';
  }

  Widget _versionPill(LhCheckupVersion v) {
    final on = v.id == _p.runId;
    final tip = v.trigger == 'review' ? '全天复盘' : v.trigger == 'manual' ? '${v.runAt} 手动重跑' : '${v.runAt} 自动体检';
    return Tooltip(
      message: tip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pickVersion(v),
        child: Container(
          constraints: const BoxConstraints(minHeight: 24),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: on ? _c(LhColors.purple.withValues(alpha: 0.10), role: DunesColorRole.surface) : _c(Colors.white, role: DunesColorRole.surface),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? _c(LhColors.purple) : _c(const Color(0xFFDDD7E8), role: DunesColorRole.border), width: on ? 1.2 : 1),
          ),
          child: Text(v.runAt, style: _s(10.5, on ? LhColors.purple : LhColors.ink2, w: FontWeight.w600)),
        ),
      ),
    );
  }

  Widget _projectRow(LhCheckupProject x) {
    final open = _open.contains(x.name);
    final ignored = _ignoredToday.contains(_ignoreKey(x));
    final dot = ignored ? const Color(0xFFB5AFC4) : (x.level == 'bad' ? _kRedDot : (x.level == 'warn' ? _kAmberDot : _kGreenDot));
    final fg = x.level == 'bad' ? _kRed : (x.level == 'warn' ? _kAmber : _kGreen);
    return Container(
      decoration: BoxDecoration(
        color: _c(Colors.white, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: open && x.needsFix ? fg.withValues(alpha: 0.32) : _c(const Color(0xFFEEEBF4), role: DunesColorRole.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            label: '${x.name}，${x.issue}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                if (open) {
                  _open.remove(x.name);
                } else {
                  _open.add(x.name);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                child: Row(
                  children: [
                    Container(width: 6.5, height: 6.5, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            x.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _s(12.5, ignored ? LhColors.mute2 : LhColors.ink, w: FontWeight.w600).copyWith(
                              decoration: ignored ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          if (x.tag.isNotEmpty) Text(x.tag, maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(10.5, LhColors.mute2)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: _c(dot.withValues(alpha: 0.12), role: DunesColorRole.surface),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: fg.withValues(alpha: 0.28)),
                          ),
                          child: Text(ignored ? '今天已忽略' : x.issue, style: _s(10.5, ignored ? LhColors.mute2 : fg, w: FontWeight.w600)),
                        ),
                        const SizedBox(height: 1.5),
                        Text(
                          '${_p.review ? '当天' : '今日'}利润 ${lhCheckupWan(x.today)}',
                          style: _s(10.5, x.today < -50 ? _kRed.withValues(alpha: 0.85) : LhColors.mute2),
                        ),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Text(open ? '收起' : '分析', style: _s(11, LhColors.purple, w: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
          if (open) _projectDetail(x, ignored),
        ],
      ),
    );
  }

  Widget _projectDetail(LhCheckupProject x, bool ignored) {
    Widget stat(String label, double v) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: _c(Colors.white, role: DunesColorRole.surface),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: _c(const Color(0xFFEEEBF4), role: DunesColorRole.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(10, LhColors.mute2)),
            const SizedBox(height: 1.5),
            Text(lhCheckupWan(v), style: _s(12.5, v < -50 ? _kRed : LhColors.ink, w: FontWeight.w700)),
          ],
        ),
      ),
    );
    final maxPart = x.parts.fold<double>(0, (m, p) => p.diff.abs() > m ? p.diff.abs() : m);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: _c(const Color(0xFFEEEBF4), role: DunesColorRole.border))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              stat(_p.review ? '当天利润' : '今日利润（截至此刻）', x.today),
              const SizedBox(width: 5),
              stat(_p.review ? '前一天' : '昨天同一时刻', x.yday),
              const SizedBox(width: 5),
              stat(_p.review ? '近 7 天平时' : '近 7 天同一时刻', x.base),
            ],
          ),
          const SizedBox(height: 7),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: x.byAi ? 'AI 分析  ' : '原因  ', style: _s(11.5, LhColors.purple, w: FontWeight.w700)),
              TextSpan(text: x.why, style: _s(11.5, LhColors.ink2, height: 1.5)),
            ]),
          ),
          if (x.parts.isNotEmpty && maxPart > 0) ...[
            const SizedBox(height: 7),
            Text('差在哪里', style: _s(10.5, LhColors.mute2)),
            const SizedBox(height: 3),
            for (final part in x.parts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(part.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _s(11, LhColors.ink2)),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: (part.diff.abs() / maxPart).clamp(0.0, 1.0),
                          minHeight: 5,
                          backgroundColor: _c(const Color(0xFFF1EEF6), role: DunesColorRole.surface),
                          color: part.diff < 0 ? _kRedDot : _kGreenDot,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 56,
                      child: Text(
                        '${part.diff < 0 ? '-' : '+'}${lhCheckupWan(part.diff.abs())}',
                        textAlign: TextAlign.right,
                        style: _s(11, part.diff < 0 ? _kRed : _kGreen, w: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
            decoration: BoxDecoration(
              color: _c(const Color(0xFFF3F0FA), role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text('建议：${x.tip}', style: _s(11.5, LhColors.ink2, height: 1.4)),
          ),
          if (x.needsFix && widget.service != null)
            LhCheckupLinkBlock(
              key: ValueKey('link|${widget.date}|${_p.product}|${x.name}'),
              service: widget.service!,
              date: widget.date,
              product: _p.product,
              project: x.name,
              checkupProject: x,
            ),
          if (x.needsFix) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                _smallButton('复制发群', () {
                  Clipboard.setData(ClipboardData(text: _projectCopy(x)));
                  _toast('已复制，可以直接发群');
                }),
                const SizedBox(width: 6),
                _smallButton(ignored ? '恢复关注' : '今日忽略', () {
                  setState(() {
                    final k = _ignoreKey(x);
                    if (!_ignoredToday.remove(k)) _ignoredToday.add(k);
                  });
                }),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _smallButton(String text, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: _c(Colors.white, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: _c(const Color(0xFFDDD7E8), role: DunesColorRole.border)),
      ),
      child: Text(text, style: _s(11, LhColors.ink2)),
    ),
  );
}

/// 去 AI 工作台追问时带过去的上下文。
String lhCheckupAskPrompt(LhCheckupProduct p) {
  final b = StringBuffer('【灯塔 AI 体检上下文】\n');
  b.writeln('产品：${p.product}（${p.runAt} 体检，数据截至 ${p.asOf}）');
  b.writeln('结论：${p.headline}。${p.summary}');
  for (final x in p.projects.where((x) => x.needsFix)) {
    b.writeln('- ${x.name}（${x.tag}）：${x.issue}；今日 ${lhCheckupWan(x.today)}，昨天同一时刻 ${lhCheckupWan(x.yday)}，近 7 天同一时刻 ${lhCheckupWan(x.base)}。${x.why}');
  }
  b.writeln('\n请结合灯塔数据进一步分析这些项目今天的问题原因，列出要找谁、查什么；需要跟进的可以生成任务草稿。');
  return b.toString();
}

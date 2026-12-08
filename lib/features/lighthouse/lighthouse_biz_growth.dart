part of 'lighthouse_biz.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 › 业务 › 业务新增（2026-12-08）
//
//   业务脉搏下面一张白卡：今日 / 本月新增了多少渠道产品、供应商产品、渠道、供应商。
//     · 数据：overview.growth（business-go mobile/growth.go）。新增 = create_time 落在区间内且未删除；
//       不用 update_time（同步会批量改写它）。本月不含批量导入日，批量日在折线上截顶、单独说明。
//     · 对比：今日比昨日同时段（四格）/ 昨日全天（大数）/ 上周同日同时段；本月比上月同期。
//     · 折线：与灯塔「近 7 天 · 每日盈利」同一套画法——完整日紫线、前几日日均虚线、今天红色空心点。
//     · 点四格 / 最新建档 / 查看全部 → 下面列表切到对应分段并带上「今日新增 / 本月新增」筛选。
// ════════════════════════════════════════════════════════════════════════

// 涨跌色与灯塔一致：涨红、跌绿。
const _kRise = Color(0xFFBC5C40);
const _kFall = Color(0xFF5D8A4E);
const _kLive = Color(0xFFD9785F);
const _kLiveSoft = Color(0xFFFBE7E1);
const _kBatch = Color(0xFFB98A3E);

/// growth 里的四类：键 · 名称 · 合格口径 · 单位。
const _kGrowthKinds = [
  ('channelProducts', '渠道产品', '已审核', '个'),
  ('supplierProducts', '供应商产品', '已审核', '个'),
  ('channels', '渠道', '已关联主体', '家'),
  ('suppliers', '供应商', '已关联主体', '家'),
];

int? _gTotal(Map<String, dynamic> set, String key) => set[key] is Map ? _i(_map(set[key])['total']) : null;
int? _gQualified(Map<String, dynamic> set, String key) => set[key] is Map ? _i(_map(set[key])['qualified']) : null;

/// 渠道产品 + 供应商产品；两张表都查不动 → null。
int? _gProducts(Map<String, dynamic> set) {
  final a = _gTotal(set, 'channelProducts'), b = _gTotal(set, 'supplierProducts');
  if (a == null && b == null) return null;
  return (a ?? 0) + (b ?? 0);
}

/// 列表筛选对应 growth 的哪一类：渠道产品 / 供应商产品 / 渠道 / 供应商；推广商不统计。
String? _growthKeyFor(_BizTab tab, String productSide, String partnerKind) => switch (tab) {
  _BizTab.product => productSide == 'supplier' ? 'supplierProducts' : 'channelProducts',
  _BizTab.partner => switch (partnerKind) {
    'channel' => 'channels',
    'supplier' => 'suppliers',
    _ => null,
  },
  _ => null,
};

/// 变化：绝对差（▲4 / ▼3 / 持平）或百分比（▲18%）；基数为 0 时退回绝对差，取不到 → 「—」。
(String, Color) _growthDelta(int? cur, int? base, {bool pct = false}) {
  if (cur == null || base == null) return ('—', _kMute);
  final d = cur - base;
  if (d == 0) return ('持平', _kMute);
  final arrow = d > 0 ? '▲' : '▼';
  String v;
  if (pct && base > 0) {
    final p = d.abs() * 100 / base;
    v = '${p < 10 ? p.toStringAsFixed(1) : p.round()}%';
  } else {
    v = _count(d.abs());
  }
  return ('$arrow$v', d > 0 ? _kRise : _kFall);
}

/// 「2026-12-01」→「12/1」。
String _growthMd(String date) {
  if (date.length < 10) return date;
  final m = int.tryParse(date.substring(5, 7)), d = int.tryParse(date.substring(8, 10));
  return m == null || d == null ? date : '$m/$d';
}

class _BizGrowthCard extends StatelessWidget {
  const _BizGrowthCard({
    required this.growth,
    required this.today,
    required this.mode,
    required this.onMode,
    required this.onOpen,
    required this.onOpenItem,
  });

  final Map<String, dynamic> growth;
  final String today;
  final String mode;
  final ValueChanged<String> onMode;

  /// 打开下面列表：类（channelProducts / supplierProducts / channels / suppliers）+ 区间（today / month）。
  final void Function(String kind, String range) onOpen;
  final ValueChanged<Map<String, dynamic>> onOpenItem;

  bool get _month => mode == 'month';

  @override
  Widget build(BuildContext context) {
    final g = growth;
    final cur = _map(_month ? g['month'] : g['today']);
    final asOf = _s(g['asOf']);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: _cardDeco(context, radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, asOf),
          const SizedBox(height: 14),
          _hero(context, cur),
          const SizedBox(height: 14),
          _tiles(context, cur),
          const SizedBox(height: 12),
          _chart(context),
          const SizedBox(height: 12),
          _recent(context),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String asOf) {
    Widget seg(String value, String label) {
      final on = mode == value;
      return Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onMode(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? _fg(context, _kPurple) : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(label, style: _sans(context, size: 12.5, weight: on ? FontWeight.w700 : FontWeight.w500, color: on ? Colors.white : _kDeep)),
          ),
        ),
      );
    }

    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: _bg(context, _kLavender), borderRadius: BorderRadius.circular(8)),
          child: Icon(Icons.add_rounded, size: 17, color: _fg(context, _kDeep)),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('业务新增', style: _sans(context, size: 14.5, weight: FontWeight.w700)),
              const SizedBox(height: 1),
              Text(
                asOf.isEmpty ? '按建档时间统计' : '按建档时间统计 · 截至 $asOf',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _sans(context, size: 10.5, color: _kMute),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: _bg(context, _kLavender), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [seg('today', '今日'), seg('month', '本月')]),
        ),
      ],
    );
  }

  // ── 大数：新增产品 + 对比 ──

  Widget _hero(BuildContext context, Map<String, dynamic> cur) {
    final g = growth;
    final products = _gProducts(cur);
    final String label;
    final List<InlineSpan> lines;
    TextSpan plain(String t, {Color color = _kInk2, FontWeight weight = FontWeight.w400, double size = 11.5}) =>
        TextSpan(text: t, style: _sans(context, size: size, weight: weight, color: color));
    if (_month) {
      final lm = _gProducts(_map(g['lastMonthSame']));
      final (d, dc) = _growthDelta(products, lm, pct: true);
      final batch = _i(g['monthBatchProducts']) ?? 0;
      final monthStart = _s(g['monthStart']);
      final day = int.tryParse(today.length >= 10 ? today.substring(8, 10) : '') ?? 0;
      final completeDays = _list(g['days'])
          .where((item) => _s(item['date']).compareTo(monthStart) >= 0 && _s(item['date']) != today && item['batch'] != true)
          .toList();
      final dailyAvg = completeDays.isEmpty
          ? null
          : (completeDays.fold<int>(0, (s, item) => s + (_i(item['channelProducts']) ?? 0) + (_i(item['supplierProducts']) ?? 0)) / completeDays.length).round();
      label = '本月新增（${_growthMd(monthStart)}–${_growthMd(today)}）';
      lines = [
        TextSpan(children: [plain('vs 上月同期 ', color: _kInk, weight: FontWeight.w700, size: 12.5), plain(d, color: dc, weight: FontWeight.w700, size: 12.5)]),
        plain('上月同期 ${_count(lm)} 个（${_growthMd(_s(g['lastMonthFrom']))}–${_growthMd(_s(g['lastMonthTo']))}）'),
        batch > 0
            ? plain('批量导入 ${_count(batch)} 个未计入', color: _kCopper)
            : plain(dailyAvg != null ? '日均 ${_count(dailyAvg)} 个' : (day == 1 ? '本月第 1 天' : '日均 —')),
      ];
    } else {
      final yFull = _gProducts(_map(g['yesterdayFull']));
      final lw = _gProducts(_map(g['lastWeekSame']));
      final (d, dc) = _growthDelta(products, lw, pct: true);
      label = '今日新增';
      lines = [
        if (yFull != null && yFull > 0 && products != null)
          plain('已达昨日全天 ${(products * 100 / yFull).round()}%', color: _kRise, weight: FontWeight.w700, size: 12.5),
        // 昨日被判为批量导入时后端不给昨日数（null），不拿它比。
        plain(yFull == null ? '昨日全天 —' : (yFull == 0 ? '昨日全天没有新增' : '昨日全天 ${_count(yFull)} 个')),
        TextSpan(children: [plain('vs 上周同日 '), plain(d, color: dc, weight: FontWeight.w700)]),
        if (g['todayBatch'] == true) plain('今天含批量导入，见折线下说明', color: _kCopper),
      ];
    }
    return Semantics(
      label: '$label ${products == null ? '—' : '${_count(products)} 个产品'}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _sans(context, size: 11.5, color: _kInk2)),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(products == null ? '—' : '+${_count(products)}', style: _num(context, size: 36, color: _kHeroNum)),
                  const SizedBox(width: 3),
                  Text('个产品', style: _sans(context, size: 12, weight: FontWeight.w600, color: _kHeroNum)),
                ],
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: _ln(context, _kLine), width: 1))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const SizedBox(height: 3),
                    Text.rich(TextSpan(children: [lines[i]]), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 四格 ──

  Widget _tiles(BuildContext context, Map<String, dynamic> cur) {
    final base = _map(_month ? growth['lastMonthSame'] : growth['yesterdaySame']);
    Widget tile((String, String, String, String) k) {
      final (key, name, qualName, unit) = k;
      final total = _gTotal(cur, key);
      final q = _gQualified(cur, key);
      final (d, dc) = _growthDelta(total, _gTotal(base, key), pct: _month);
      final sub = total == null
          ? '—'
          : (total > 0 && q == total ? '全部$qualName' : '$qualName ${_count(q)}');
      return Expanded(
        child: Semantics(
          button: true,
          label: '$name 新增 ${_count(total)} $unit，$sub，${_month ? '较上月同期' : '较昨日同时段'} $d，查看列表',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onOpen(key, mode),
            child: Container(
              padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
              decoration: BoxDecoration(color: _bg(context, _kPanel), borderRadius: BorderRadius.circular(13)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, style: _sans(context, size: 11.5, color: _kInk2))),
                      Icon(Icons.chevron_right_rounded, size: 15, color: _fg(context, _kChainGrey)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(total == null ? '—' : '+${_count(total)}', style: _num(context, size: 21)),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _sans(context, size: 10.5, color: _kMute))),
                      Text(d, style: LhTypography.mono(context: context, size: 10.5, weight: FontWeight.w700, color: _fg(context, dc))),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(children: [tile(_kGrowthKinds[0]), const SizedBox(width: 8), tile(_kGrowthKinds[1])]),
        const SizedBox(height: 8),
        Row(children: [tile(_kGrowthKinds[2]), const SizedBox(width: 8), tile(_kGrowthKinds[3])]),
      ],
    );
  }

  // ── 折线 ──

  Widget _chart(BuildContext context) {
    final all = _list(growth['days']);
    final monthStart = _s(growth['monthStart']);
    final days = _month
        ? all.where((d) => _s(d['date']).compareTo(monthStart) >= 0).toList()
        : (all.length > 7 ? all.sublist(all.length - 7) : all);
    final points = [
      for (final d in days)
        _GrowthPoint(
          label: _s(d['date']) == today ? '今天' : _growthMd(_s(d['date'])),
          value: (_i(d['channelProducts']) ?? 0) + (_i(d['supplierProducts']) ?? 0),
          live: _s(d['date']) == today,
          batch: d['batch'] == true,
          batchCount: d['batch'] == true
              ? (_i(d['batchCount']) ?? ((_i(d['channelProducts']) ?? 0) + (_i(d['supplierProducts']) ?? 0)))
              : 0,
        ),
    ];
    final complete = points.where((p) => !p.live && !p.batch).toList();
    final avg = complete.isEmpty ? null : complete.fold<int>(0, (s, p) => s + p.value) / complete.length;
    final batches = points.where((p) => p.batch).toList();
    final batchCount = batches.fold<int>(0, (s, p) => s + p.batchCount);
    final batchDayTotal = batches.fold<int>(0, (s, p) => s + p.value);
    final live = points.where((p) => p.live).toList();
    final aria = [
      '${_month ? '本月' : '近 7 天'}每日新增产品折线图',
      if (avg != null) '日均 ${avg.round()} 个',
      if (live.isNotEmpty) '今天截至目前 ${live.first.value} 个',
      if (batches.isNotEmpty) '${batches.map((p) => p.label).join('、')} 为批量导入',
    ].join('，');

    Widget legend(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [mark, const SizedBox(width: 4), Text(text, style: _sans(context, size: 10.5, color: _kMute))],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      decoration: BoxDecoration(color: _bg(context, _kPanel), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(_month ? '本月 · 每日新增' : '近 7 天 · 每日新增', style: _sans(context, size: 12.5, weight: FontWeight.w700))),
              Text('单位：个 · 渠道+供应商产品', style: _sans(context, size: 10, color: _kMute)),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            label: aria,
            excludeSemantics: true,
            child: SizedBox(
              height: 150,
              child: points.length < 2
                  ? Center(
                      child: Text(
                        points.isEmpty ? '暂无数据' : (_month ? '本月第 1 天，明天起出折线；先看「今日」' : '暂无足够数据'),
                        style: _sans(context, size: 12, color: _kMute),
                      ),
                    )
                  : CustomPaint(
                      size: Size.infinite,
                      painter: _GrowthLinePainter(
                        points: points,
                        avg: avg,
                        line: _fg(context, _kPurple),
                        area: _fg(context, const Color(0xFF9A86DE)),
                        live: _fg(context, _kLive),
                        liveSoft: _bg(context, _kLiveSoft),
                        batch: _fg(context, _kBatch),
                        dotFill: _bg(context, Colors.white),
                        avgLine: _fg(context, const Color(0xFF8F86A8)),
                        axis: _ln(context, const Color(0xFFDCD7E5)),
                        value: LhTypography.mono(context: context, size: 10, weight: FontWeight.w700, color: _fg(context, _kHeroNum)),
                        tick: LhTypography.mono(context: context, size: 9.5, color: _fg(context, _kMute)),
                        note: _sans(context, size: 9, weight: FontWeight.w700, color: _kRise),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              legend(Container(width: 14, height: 2.5, decoration: BoxDecoration(color: _fg(context, _kPurple), borderRadius: BorderRadius.circular(2))), '完整日'),
              legend(SizedBox(width: 14, height: 2, child: CustomPaint(painter: _DashPainter(_fg(context, const Color(0xFF8F86A8))))), '日均'),
              legend(Container(width: 14, height: 2.5, decoration: BoxDecoration(color: _fg(context, _kLive), borderRadius: BorderRadius.circular(2))), '今天（进行中）'),
            ],
          ),
          if (batches.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(color: _bg(context, _kCopperSoft), borderRadius: BorderRadius.circular(10)),
              child: Text(
                batchDayTotal > batchCount
                    ? '* ${batches.map((p) => p.label).join('、')} 含批量同步 ${_count(batchCount)} 条（当日共 ${_count(batchDayTotal)} 条，超过日均 10 倍），折线截顶显示'
                      '${_month ? '，不计入本月新增' : ''}。'
                    : '* ${batches.map((p) => p.label).join('、')} 为批量同步（${_count(batchCount)} 条，超过日均 10 倍），折线截顶显示'
                      '${_month ? '，不计入本月新增' : ''}。',
                style: _sans(context, size: 11, color: _kCopper, height: 1.45),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── 最新建档 ──

  Widget _recent(BuildContext context) {
    final items = _list(growth['recent']).where((r) => _month || _s(r['createTime']).startsWith(today)).take(4).toList();
    (String, _Tone) kindTag(String kind) => switch (kind) {
      'channelProduct' => ('渠道产品', _Tone.purple),
      'supplierProduct' => ('供应商产品', _Tone.purple),
      'channel' => ('渠道', _Tone.grey),
      _ => ('供应商', _Tone.grey),
    };
    (String, _Tone) stateTag(String state) => switch (state) {
      'effective' => ('已审核', _Tone.purple),
      'pending' => ('待审核', _Tone.copper),
      'linked' => ('已关联主体', _Tone.purple),
      _ => ('未关联主体', _Tone.copper),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('最新建档', style: _sans(context, size: 12.5, weight: FontWeight.w700))),
            Semantics(
              button: true,
              label: '查看全部${_month ? '本月' : '今日'}新增渠道产品',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onOpen('channelProducts', mode),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('查看全部 ›', style: _sans(context, size: 11.5, weight: FontWeight.w600, color: _kDeep)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_month ? '本月还没有新建档' : '今天还没有新建档', style: _sans(context, size: 12, color: _kMute)),
          ),
        for (final r in items)
          Semantics(
            button: true,
            label: '${kindTag(_s(r['kind'])).$1} ${_s(r['name'])}，${stateTag(_s(r['state'])).$1}，查看详情',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onOpenItem(r),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: _ln(context, _kLine), width: 0.8))),
                child: Row(
                  children: [
                    _tag(context, kindTag(_s(r['kind'])).$1, kindTag(_s(r['kind'])).$2),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_s(r['name']).isEmpty ? '—' : _s(r['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: _sans(context, size: 12.5, weight: FontWeight.w600)),
                          const SizedBox(height: 1),
                          Text(
                            [if (_s(r['owner']).isNotEmpty) _s(r['owner']), '${_when(r['createTime'], today)} 建档'].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _sans(context, size: 10.5, color: _kMute),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _tag(context, stateTag(_s(r['state'])).$1, stateTag(_s(r['state'])).$2),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GrowthPoint {
  const _GrowthPoint({required this.label, required this.value, required this.live, required this.batch, this.batchCount = 0});
  final String label;
  final int value;
  final bool live;
  final bool batch;
  final int batchCount;
}

/// 每日新增折线：完整日紫线 + 浅紫面积，前几日日均虚线，今天红色空心点（虚线接上），批量导入日截顶铜色点。
class _GrowthLinePainter extends CustomPainter {
  _GrowthLinePainter({
    required this.points,
    required this.avg,
    required this.line,
    required this.area,
    required this.live,
    required this.liveSoft,
    required this.batch,
    required this.dotFill,
    required this.avgLine,
    required this.axis,
    required this.value,
    required this.tick,
    required this.note,
  });

  final List<_GrowthPoint> points;
  final double? avg;
  final Color line, area, live, liveSoft, batch, dotFill, avgLine, axis;
  final TextStyle value, tick, note;

  static const _padX = 16.0;
  static const _top = 30.0;
  static const _bottomGap = 22.0;

  void _text(Canvas canvas, String s, TextStyle style, Offset center, {double maxWidth = 60, bool alignRight = false}) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout(maxWidth: maxWidth);
    final dx = alignRight ? center.dx - tp.width : center.dx - tp.width / 2;
    tp.paint(canvas, Offset(dx, center.dy - tp.height / 2));
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint, {double dash = 4, double gap = 3}) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    for (var d = 0.0; d < total; d += dash + gap) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + dash, total), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    final bottom = size.height - _bottomGap;
    final plotH = bottom - _top;
    final normal = points.where((p) => !p.batch).map((p) => p.value);
    final maxV = math.max(1, normal.isEmpty ? 1 : normal.reduce(math.max)).toDouble();
    final ceil = maxV * 1.12;
    double x(int i) => n == 1 ? size.width / 2 : _padX + i * (size.width - 2 * _padX) / (n - 1);
    double y(_GrowthPoint p) => p.batch ? _top : bottom - math.min(p.value, ceil) / ceil * plotH;
    final dense = n > 10;
    final dotR = dense ? 2.6 : 3.6;

    // 今天：浅红底带 + 「进行中」。
    final liveIdx = points.lastIndexWhere((p) => p.live);
    if (liveIdx >= 0) {
      final lx = x(liveIdx);
      final half = dense ? 10.0 : 15.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(lx - half, 2, math.min(size.width, lx + half), bottom), const Radius.circular(7)),
        Paint()..color = liveSoft,
      );
      if (!dense) _text(canvas, '进行中', note, Offset(math.min(lx, size.width - 16), 11));
    }

    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), Paint()..color = axis..strokeWidth = 1);

    // 日均虚线（只算完整日，不含今天和批量日）。
    if (avg != null && avg! > 0) {
      final ay = bottom - math.min(avg!, ceil) / ceil * plotH;
      final end = liveIdx >= 0 ? x(liveIdx) - (dense ? 12 : 18) : size.width;
      _dashed(canvas, Offset(0, ay), Offset(end, ay), Paint()..color = avgLine..strokeWidth = 1);
      _text(canvas, '均${avg!.round()}', value.copyWith(fontSize: 9, color: avgLine), Offset(end, ay - 8), alignRight: true);
    }

    // 完整日折线与面积（跳过批量日）。
    final idx = [for (var i = 0; i < n; i++) if (!points[i].live && !points[i].batch) i];
    if (idx.isNotEmpty) {
      final path = Path()..moveTo(x(idx.first), y(points[idx.first]));
      for (final i in idx.skip(1)) {
        path.lineTo(x(i), y(points[i]));
      }
      final fill = Path.from(path)
        ..lineTo(x(idx.last), bottom)
        ..lineTo(x(idx.first), bottom)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [area.withValues(alpha: 0.30), area.withValues(alpha: 0.03)],
          ).createShader(Rect.fromLTRB(0, _top, size.width, bottom)),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      if (liveIdx >= 0 && idx.last < liveIdx) {
        _dashed(
          canvas,
          Offset(x(idx.last), y(points[idx.last])),
          Offset(x(liveIdx), y(points[liveIdx])),
          Paint()..color = live..strokeWidth = 1.6,
          dash: 3,
          gap: 3,
        );
      }
    }

    // 点、数值、横轴。
    final topIdx = idx.isEmpty ? -1 : idx.reduce((a, b) => points[b].value >= points[a].value ? b : a);
    final lowIdx = idx.isEmpty ? -1 : idx.reduce((a, b) => points[b].value < points[a].value ? b : a);
    final tickEvery = n <= 8 ? 1 : (n / 7).ceil();
    for (var i = 0; i < n; i++) {
      final p = points[i];
      final c = Offset(x(i), y(p));
      final isTop = i == topIdx;
      if (p.live) {
        canvas.drawCircle(c, dense ? 4.2 : 5.2, Paint()..color = dotFill);
        canvas.drawCircle(c, dense ? 4.2 : 5.2, Paint()..color = live..style = PaintingStyle.stroke..strokeWidth = 2.6);
      } else if (p.batch) {
        canvas.drawCircle(c, dotR + 0.6, Paint()..color = dotFill);
        canvas.drawCircle(c, dotR + 0.6, Paint()..color = batch..style = PaintingStyle.stroke..strokeWidth = 2);
      } else {
        canvas.drawCircle(c, isTop ? dotR + 1 : dotR, Paint()..color = isTop ? line : dotFill);
        if (!isTop) canvas.drawCircle(c, dotR, Paint()..color = line..style = PaintingStyle.stroke..strokeWidth = 2);
      }
      final showValue = !dense || p.live || p.batch || i == topIdx || i == lowIdx;
      if (showValue) {
        final color = p.live ? live : (p.batch ? batch : value.color);
        final label = p.batch ? '${_count(p.value)}*' : _count(p.value);
        // 「进行中」占了今天那一格的顶部，今天的数字压到点下面。
        final below = p.live && c.dy - 12 < 18;
        _text(canvas, label, value.copyWith(color: color), Offset(c.dx, below ? c.dy + 13 : c.dy - 12));
      }
      final nearEnd = tickEvery > 1 && i < n - 1 && (n - 1 - i) < (tickEvery * 0.7).ceil();
      if ((i % tickEvery == 0 && !nearEnd) || i == n - 1) {
        final color = p.live ? live : (p.batch ? batch : tick.color);
        _text(canvas, p.label, tick.copyWith(color: color, fontWeight: p.live ? FontWeight.w700 : null), Offset(c.dx, bottom + 11));
      }
    }
  }

  @override
  bool shouldRepaint(_GrowthLinePainter old) =>
      old.points != points || old.avg != avg || old.line != line || old.value != value;
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(x + 3.5, size.width), size.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

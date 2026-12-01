import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_detail_page.dart';
import 'weekly_report_api.dart';
import 'weekly_report_models.dart';

/// 周报体系 + 三列双树汇报页：
/// - 周期：周报（周日~周六）、月报、自然季报
/// - 模式一：我的周报（任务自评复核 + 市场标签一/科技产品/经营成果填报）
/// - 模式二：待我复核（上级复核、评语、通过上报/退回，支持点进任务看进度与评价）
/// - 模式三：三列双树汇总（管理精简版 / 执行明细版，支持下钻任务详情）
class NativeWeeklyReportPage extends StatefulWidget {
  const NativeWeeklyReportPage({
    super.key,
    required this.session,
    this.onBack,
    this.initialTab = 0,
    this.initialPeriodType = 'week',
    this.initialDate,
    this.initialDualView = 'executive',
    this.initialSector = '',
  });

  final AuthSession session;
  final VoidCallback? onBack;
  final int initialTab;
  final String initialPeriodType;
  final DateTime? initialDate;
  final String initialDualView;
  final String initialSector;

  @override
  State<NativeWeeklyReportPage> createState() => _NativeWeeklyReportPageState();
}

class _NativeWeeklyReportPageState extends State<NativeWeeklyReportPage> {
  late final WeeklyReportApi _api = WeeklyReportApi(widget.session);
  late String _periodType = widget.initialPeriodType; // week | month | quarter
  late DateTime _anchor = widget.initialDate ?? DateTime.now();
  late int _tabIdx = widget.initialTab; // 0 = 我的周报, 1 = 三列双树汇总, 2 = 待我复核
  late String _dualView = widget.initialDualView; // executive | detail
  String _groupBy = 'market'; // market | tech
  late String _sectorFilter = widget.initialSector;

  bool _loading = true;
  bool _saving = false;
  bool _reviewing = false;
  bool _forwardingToIm = false;
  String? _error;

  WeeklyMyBundle? _myBundle;
  WeeklyDualTreeReportModel? _dualTree;
  List<WeeklyReportModel> _pendingReviews = const [];

  final _sectorCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _highlightsCtrl = TextEditingController();
  final _risksCtrl = TextEditingController();
  final _nextPlanCtrl = TextEditingController();
  String _departmentType = 'business';
  List<WeeklyReportItemModel> _draftItems = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _sectorCtrl.dispose();
    _summaryCtrl.dispose();
    _highlightsCtrl.dispose();
    _risksCtrl.dispose();
    _nextPlanCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  void _shiftPeriod(int delta) {
    setState(() {
      if (_periodType == 'month') {
        _anchor = DateTime(_anchor.year, _anchor.month + delta, 1);
      } else if (_periodType == 'quarter') {
        _anchor = DateTime(_anchor.year, _anchor.month + delta * 3, 1);
      } else {
        _anchor = _anchor.add(Duration(days: delta * 7));
      }
    });
    unawaited(_load());
  }

  Future<void> _forwardDualTreeToIm() async {
    if (_forwardingToIm) return;
    setState(() => _forwardingToIm = true);
    try {
      final res = await _api.fetchDualTreeMarkdown(
        periodType: _periodType,
        date: _fmtDate(_anchor),
        sector: _sectorFilter,
        view: _dualView,
        groupBy: _groupBy,
      );
      if (!mounted) return;
      if (res.markdown.trim().isEmpty) {
        showDunesToast(context, '暂无可发送的周报内容');
        return;
      }
      final service = ConversationService(session: widget.session);
      final convId = await showConversationPickerSheet(
        context: context,
        service: service,
        title: '发送双树周报至',
      );
      if (convId == null || convId <= 0 || !mounted) return;
      await service.sendText(
        convId,
        res.markdown,
        payload: res.payload,
      );
      if (mounted) showDunesToast(context, '已发送双树周报卡片到 IM');
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _forwardingToIm = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pendingFuture = _api
          .fetchPendingReviews()
          .catchError((_) => const <WeeklyReportModel>[]);
      final dateStr = _fmtDate(_anchor);
      if (_tabIdx == 0) {
        final bundle = await _api.fetchMy(
          periodType: _periodType,
          date: dateStr,
        );
        final pending = await pendingFuture;
        if (!mounted) return;
        final report = bundle.report;
        setState(() {
          _myBundle = bundle;
          _pendingReviews = pending;
          _sectorCtrl.text = report?.sector ?? '';
          _departmentType = report?.departmentType ?? 'business';
          _summaryCtrl.text = report?.summary ?? '';
          _highlightsCtrl.text = report?.highlights ?? '';
          _risksCtrl.text = report?.risks ?? '';
          _nextPlanCtrl.text = report?.nextPlan ?? '';
          _draftItems = report != null && report.items.isNotEmpty
              ? List<WeeklyReportItemModel>.from(report.items)
              : List<WeeklyReportItemModel>.from(bundle.candidates);
          _loading = false;
        });
      } else if (_tabIdx == 1) {
        final dual = await _api.fetchDualTree(
          periodType: _periodType,
          date: dateStr,
          sector: _sectorFilter,
          view: _dualView,
          groupBy: _groupBy,
        );
        final pending = await pendingFuture;
        if (!mounted) return;
        setState(() {
          _dualTree = dual;
          _pendingReviews = pending;
          _loading = false;
        });
      } else {
        final pending = await pendingFuture;
        if (!mounted) return;
        setState(() {
          _pendingReviews = pending;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(e, fallback: '加载周报失败');
        _loading = false;
      });
    }
  }

  Future<void> _save({required bool submit}) async {
    if (_saving) return;
    final period = _myBundle?.period;
    if (period == null) return;
    setState(() => _saving = true);
    try {
      await _api.saveMy(
        periodType: _periodType,
        periodStart: period.startDate,
        sector: _sectorCtrl.text.trim(),
        departmentType: _departmentType,
        submit: submit,
        summary: _summaryCtrl.text.trim(),
        highlights: _highlightsCtrl.text.trim(),
        risks: _risksCtrl.text.trim(),
        nextPlan: _nextPlanCtrl.text.trim(),
        items: _draftItems,
      );
      if (!mounted) return;
      showDunesToast(context, submit ? '周报已提交上报' : '周报草稿已保存');
      await _load();
    } catch (e) {
      if (mounted) {
        showDunesToast(context, friendlyErrorText(e, fallback: '保存失败'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = DunesColors.resolve(
      context,
      DunesColors.bgApp,
      role: DunesColorRole.surface,
    );
    final periodLabel = _tabIdx == 0
        ? (_myBundle?.period.label ?? '加载中…')
        : (_dualTree?.period.label ?? '加载中…');

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        leading: widget.onBack != null
            ? BackButton(onPressed: widget.onBack)
            : null,
        title: const Text('周报与双树汇报'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTopToolbar(periodLabel),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.coral,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _load, child: const Text('重试')),
                      ],
                    ),
                  )
                : _tabIdx == 0
                ? _buildMyReportBody()
                : _tabIdx == 2
                ? _buildPendingReviewBody()
                : _buildDualTreeBody(),
          ),
        ],
      ),
    );
  }

  Widget _buildTopToolbar(String periodLabel) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );

    Widget pill(String label, bool active, VoidCallback onTap) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active ? accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? accent.withValues(alpha: 0.4) : border,
            ),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              context: context,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? accent
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        border: Border(bottom: BorderSide(color: border, width: 0.8)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          pill('我的周报', _tabIdx == 0, () {
            if (_tabIdx == 0) return;
            setState(() => _tabIdx = 0);
            unawaited(_load());
          }),
          pill(
            _pendingReviews.isEmpty
                ? '待我复核'
                : '待我复核 (${_pendingReviews.length})',
            _tabIdx == 2,
            () {
              if (_tabIdx == 2) return;
              setState(() => _tabIdx = 2);
              unawaited(_load());
            },
          ),
          pill('三列双树汇总', _tabIdx == 1, () {
            if (_tabIdx == 1) return;
            setState(() => _tabIdx = 1);
            unawaited(_load());
          }),
          const SizedBox(width: 8),
          for (final (code, label) in const [
            ('week', '周报(周日~周六)'),
            ('month', '月报'),
            ('quarter', '季报'),
          ])
            pill(label, _periodType == code, () {
              if (_periodType == code) return;
              setState(() => _periodType = code);
              unawaited(_load());
            }),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _shiftPeriod(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                periodLabel,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _shiftPeriod(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMyReportBody() {
    final tree = _myBundle?.techTree ?? const <TechProductNode>[];
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_tree_outlined, size: 17, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    '上报链路：个人自评 → 板块负责人（周日汇总）→ 部门上报 → 终审',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sectorCtrl,
                      decoration: const InputDecoration(
                        labelText: '所属板块（如：卫健 / 能源 / 数字权益 / 研发）',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _departmentType,
                    items: const [
                      DropdownMenuItem(value: 'business', child: Text('业务部门')),
                      DropdownMenuItem(value: 'rd', child: Text('研发部门')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _departmentType = v);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              '本周任务自评与三列归属 (${_draftItems.length})',
              style: DunesTypography.sans(
                context: context,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => setState(
                () => _draftItems.add(
                  WeeklyReportItemModel(marketSector: _sectorCtrl.text.trim()),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('新增条目'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _draftItems.length; i++)
          _buildDraftItemCard(_draftItems[i], i, tree, border),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _summaryCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '本周总结',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _highlightsCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '核心成果 / 增长亮点',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _risksCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '风险与阻塞',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nextPlanCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '下周计划',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => _save(submit: false),
                    child: const Text('保存草稿'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _saving ? null : () => _save(submit: true),
                    icon: const Icon(Icons.send_rounded, size: 16),
                    label: const Text('提交周报'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDraftItemCard(
    WeeklyReportItemModel item,
    int index,
    List<TechProductNode> tree,
    Color border,
  ) {
    final selectedProduct = tree.cast<TechProductNode?>().firstWhere(
      (n) => n?.name == item.techProductL1,
      orElse: () => null,
    );
    final caps = selectedProduct?.capabilities ?? const <TechProductNode>[];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: item.taskTitle,
                    decoration: const InputDecoration(
                      labelText: '事项 / 任务标题',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => item.taskTitle = v,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '移除条目',
                  onPressed: () => setState(() => _draftItems.removeAt(index)),
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 180,
                  child: TextFormField(
                    initialValue: item.marketTagL1,
                    decoration: const InputDecoration(
                      labelText: '第一列 · 标签一（产品/项目）',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => item.marketTagL1 = v,
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextFormField(
                    initialValue: item.marketChannel,
                    decoration: const InputDecoration(
                      labelText: '渠道（能源多渠道等）',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => item.marketChannel = v,
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: tree.any((n) => n.name == item.techProductL1)
                        ? item.techProductL1
                        : '',
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '第二列 · 科技产品',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('未选择')),
                      for (final node in tree)
                        DropdownMenuItem(
                          value: node.name,
                          child: Text(node.name),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      item.techProductL1 = v ?? '';
                      item.techCapabilityL2 = '';
                    }),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    initialValue:
                        caps.any((n) => n.name == item.techCapabilityL2)
                        ? item.techCapabilityL2
                        : '',
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '二级能力',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('未选择')),
                      for (final cap in caps)
                        DropdownMenuItem(
                          value: cap.name,
                          child: Text(cap.name),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => item.techCapabilityL2 = v ?? ''),
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: DropdownButtonFormField<String>(
                    initialValue: item.growthRelevance,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '第三列 · 成长相关性',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'high', child: Text('高相关')),
                      DropdownMenuItem(value: 'medium', child: Text('中相关')),
                      DropdownMenuItem(value: 'low', child: Text('低相关')),
                    ],
                    onChanged: (v) =>
                        setState(() => item.growthRelevance = v ?? 'medium'),
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: TextFormField(
                    initialValue: item.receivableAmount?.toString() ?? '',
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '应收金额（元）',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) =>
                        item.receivableAmount = double.tryParse(v.trim()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: item.businessOutcome,
              decoration: const InputDecoration(
                labelText: '第三列 · 经营成果 / 推进结论',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => item.businessOutcome = v,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '自评进度：${item.selfEvalProgress}%',
                  style: DunesTypography.mono(
                    context: context,
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: item.selfEvalProgress.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    onChanged: (v) =>
                        setState(() => item.selfEvalProgress = v.round()),
                  ),
                ),
                FilterChip(
                  label: const Text('高亮'),
                  selected: item.isHighlighted,
                  onSelected: (v) => setState(() => item.isHighlighted = v),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDualTreeBody() {
    final data = _dualTree;
    if (data == null) return const SizedBox.shrink();
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final green = DunesColors.resolve(context, DunesColors.green);
    final amber = DunesColors.resolve(context, DunesColors.amber);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        Row(
          children: [
            ChoiceChip(
              label: const Text('管理精简版'),
              selected: _dualView == 'executive',
              onSelected: (_) {
                if (_dualView == 'executive') return;
                setState(() => _dualView = 'executive');
                unawaited(_load());
              },
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('执行明细版'),
              selected: _dualView == 'detail',
              onSelected: (_) {
                if (_dualView == 'detail') return;
                setState(() => _dualView = 'detail');
                unawaited(_load());
              },
            ),
            const SizedBox(width: 14),
            ChoiceChip(
              label: const Text('市场树视角'),
              selected: _groupBy == 'market',
              onSelected: (_) {
                if (_groupBy == 'market') return;
                setState(() => _groupBy = 'market');
                unawaited(_load());
              },
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('科技树视角'),
              selected: _groupBy == 'tech',
              onSelected: (_) {
                if (_groupBy == 'tech') return;
                setState(() => _groupBy = 'tech');
                unawaited(_load());
              },
            ),
            const Spacer(),
            Text(
              '已提交 ${data.submittedCount} 份 · 共 ${data.totalItems} 项 · 高亮 ${data.highlighted} · 应收 ¥${data.receivableTotal.toStringAsFixed(0)}',
              style: DunesTypography.sans(
                context: context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _forwardingToIm ? null : _forwardDualTreeToIm,
              icon: const Icon(Icons.reply_rounded, size: 16, textDirection: TextDirection.rtl),
              label: Text(_forwardingToIm ? '发送中...' : '发送到 IM'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (code, label) in const [
              ('', '全部板块'),
              ('卫健', '卫健双树'),
              ('能源', '能源（多渠道）'),
              ('研发部', '研发部'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _sectorFilter == code,
                onSelected: (_) {
                  if (_sectorFilter == code) return;
                  setState(() => _sectorFilter = code);
                  unawaited(_load());
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (data.rows.isEmpty)
          _card(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  '本周期暂无已提交的周报数据',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ),
            ),
          )
        else
          for (final row in data.rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 第一列：市场视角=市场标签一；科技视角=科技一级产品/二级能力
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _groupBy == 'tech'
                                    ? '科技产品 · 一级/二级能力'
                                    : '市场标签一 · ${row.marketSector}',
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 11,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _groupBy == 'tech'
                                    ? (row.techProductL1.isEmpty
                                          ? '通用科技能力'
                                          : row.techProductL1)
                                    : row.marketTagL1,
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text,
                                  ),
                                ),
                              ),
                              if (_groupBy == 'tech' &&
                                  row.techCapabilityL2.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  '二级能力：${row.techCapabilityL2}',
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11.5,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ],
                              if (_groupBy == 'tech' &&
                                  row.rdTaskCount > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '独立研发任务：${row.rdTaskCount} 项（不绑提案）',
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                              ],
                              if (_groupBy != 'tech' &&
                                  row.channels.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '渠道：${row.channels.join('、')}',
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11.5,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // 第二列：市场视角=科技产品+同产品研发进展；科技视角=赋能市场标签一
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _groupBy == 'tech' ? '赋能市场标签一' : '科技产品与能力',
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 11,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if ((_groupBy == 'tech'
                                          ? row.marketTags
                                          : row.techProducts)
                                      .isEmpty)
                                    Text(
                                      _groupBy == 'tech' ? '研发底座 / 通用建设' : '—',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text3,
                                        ),
                                      ),
                                    )
                                  else
                                    for (final tag
                                        in (_groupBy == 'tech'
                                            ? row.marketTags
                                            : row.techProducts))
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: DunesColors.resolveNullable(
                                            context,
                                            accent.withValues(alpha: 0.11),
                                            role: DunesColorRole.surface,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          tag,
                                          style: DunesTypography.sans(
                                            context: context,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                              if (_groupBy != 'tech' &&
                                  row.relatedTechProgress.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DunesColors.resolveNullable(
                                      context,
                                      accent.withValues(alpha: 0.06),
                                      role: DunesColorRole.surface,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '关联本周研发进展：',
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: accent,
                                        ),
                                      ),
                                      for (final rp in row.relatedTechProgress)
                                        Text(
                                          '• $rp',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: DunesTypography.sans(
                                            context: context,
                                            fontSize: 11,
                                            color: DunesColors.resolve(
                                              context,
                                              DunesColors.text2,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              if (row.techCapabilities.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  row.techCapabilities.join(' · '),
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11.5,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // 第三列：经营成果、成长相关性、应收
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '经营成果 · 成长 · 应收',
                                    style: DunesTypography.sans(
                                      context: context,
                                      fontSize: 11,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: DunesColors.resolveNullable(
                                        context,
                                        (row.maxGrowth == 'high'
                                                ? green
                                                : amber)
                                            .withValues(alpha: 0.12),
                                        role: DunesColorRole.surface,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      row.maxGrowth == 'high'
                                          ? '高成长相关'
                                          : row.maxGrowth == 'low'
                                          ? '低成长相关'
                                          : '中成长相关',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: row.maxGrowth == 'high'
                                            ? green
                                            : amber,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                row.outcomes.isEmpty
                                    ? '平均进度 ${row.avgProgress}%（${row.itemCount} 项）'
                                    : row.outcomes.join('；'),
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text,
                                  ),
                                ),
                              ),
                              if (row.receivableTotal > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '关联应收：¥${row.receivableTotal.toStringAsFixed(2)}',
                                  style: DunesTypography.mono(
                                    context: context,
                                    fontSize: 11.5,
                                    color: green,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_dualView == 'detail' && row.items.isNotEmpty) ...[
                      const Divider(height: 18),
                      for (final it in row.items) _drilldownTaskTile(it),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Future<void> _handleReviewAction(
    WeeklyReportModel rep, {
    required String action,
  }) async {
    if (_reviewing) return;
    final isReturn = action == 'returned';
    final commentCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isReturn ? '退回修改周报' : '复核通过并上报'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isReturn
                    ? '退回后「${rep.userName.isEmpty ? '成员#${rep.userId}' : rep.userName}」可重新编辑并再次提交。'
                    : '通过后将自动流转给下一级上级；若下一级为许总或郑总将自动跳过并直接生效。',
                style: DunesTypography.sans(
                  context: ctx,
                  fontSize: 12.5,
                  color: DunesColors.resolve(ctx, DunesColors.text2),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: commentCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: isReturn ? '填写退回原因或补充要求…' : '填写复核意见（可选）…',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isReturn ? '确认退回' : '通过并上报'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _reviewing = true);
    try {
      await _api.escalateReport(
        rep.id,
        action: action,
        comment: commentCtrl.text.trim(),
      );
      if (mounted) {
        showDunesToast(context, isReturn ? '已退回修改' : '已复核通过并流转');
        await _load();
      }
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Widget _buildPendingReviewBody() {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    if (_pendingReviews.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.task_alt_rounded,
                size: 36,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
              const SizedBox(height: 10),
              Text(
                '暂无待你复核的周报',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '下属提交周报或上一级上报给你时，会自动出现在这里',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        for (final rep in _pendingReviews)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${rep.userName.isEmpty ? '成员#${rep.userId}' : rep.userName} · ${rep.sector.isEmpty ? '综合板块' : rep.sector}',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '周期：${rep.periodStart} ~ ${rep.periodEnd} · 共 ${rep.items.length} 条任务自评',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11.5,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: _reviewing
                            ? null
                            : () => _handleReviewAction(rep, action: 'returned'),
                        child: const Text('退回修改'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _reviewing
                            ? null
                            : () =>
                                  _handleReviewAction(rep, action: 'escalated'),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('通过并上报'),
                      ),
                    ],
                  ),
                  if (rep.summary.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '本周总结：${rep.summary}',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  if (rep.highlights.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '高亮成果：${rep.highlights}',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (rep.items.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    for (final it in rep.items) _drilldownTaskTile(it),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openTaskDetail(int taskId) async {
    if (taskId <= 0) return;
    if (isDesktopCommOnly) {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final size = MediaQuery.sizeOf(ctx);
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 36,
              vertical: 24,
            ),
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 880,
                maxHeight: size.height * 0.9,
                minWidth: 560,
                minHeight: 420,
              ),
              child: Material(
                color: DunesColors.resolve(
                  ctx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: NativeTaskDetailView(
                  session: widget.session,
                  taskId: taskId,
                  onBack: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          );
        },
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            body: SafeArea(
              child: NativeTaskDetailView(
                session: widget.session,
                taskId: taskId,
                onBack: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ),
      );
    }
    if (mounted) unawaited(_load());
  }

  Widget _drilldownTaskTile(WeeklyReportItemModel it) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final green = DunesColors.resolve(context, DunesColors.green);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final taskId = it.taskId;
    final canOpen = taskId != null && taskId > 0;
    final pct = it.selfEvalProgress.clamp(0, 100);
    final progColor = pct >= 100 ? green : accent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFAF9FF),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: canOpen ? () => unawaited(_openTaskDetail(taskId)) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: it.isHighlighted
                    ? const Color(0xFFDE8800).withValues(alpha: 0.45)
                    : border,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (it.isHighlighted) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: DunesColors.resolve(
                                  context,
                                  const Color(0xFFFCF3E2),
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                '高亮',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFDE8800),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              it.taskTitle.isEmpty ? '未命名任务' : it.taskTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (it.businessOutcome.isNotEmpty ||
                          (it.receivableAmount != null &&
                              it.receivableAmount! > 0)) ...[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (it.businessOutcome.isNotEmpty)
                              it.businessOutcome,
                            if (it.receivableAmount != null &&
                                it.receivableAmount! > 0)
                              '应收 ¥${it.receivableAmount!.toStringAsFixed(0)}',
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          SizedBox(
                            width: 84,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: pct / 100.0,
                                minHeight: 5,
                                backgroundColor: border,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  progColor,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '$pct%',
                            style: DunesTypography.mono(
                              context: context,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: progColor,
                            ),
                          ),
                          if (it.techProductL1.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              it.techProductL1,
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 10.5,
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (canOpen) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFFE7E1FB),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '进度与评价',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: accent,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: child,
    );
  }
}

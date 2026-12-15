import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../ai_workspace/turtle_nudge_strip.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../funding_proposal/funding_proposal_overlay.dart';
import '../proposal_intake/proposal_intake_overlay.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_detail_page.dart';
import 'weekly_hybrid_section.dart';
import 'weekly_report_api.dart';
import 'weekly_report_models.dart';
import 'weekly_text_report_section.dart';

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
    this.prefillProposalId,
    this.prefillProposalKind = '',
    this.prefillProposalTitle = '',
  });

  final AuthSession session;
  final VoidCallback? onBack;
  final int initialTab;
  final String initialPeriodType;
  final DateTime? initialDate;
  final String initialDualView;
  final String initialSector;
  final int? prefillProposalId;
  final String prefillProposalKind;
  final String prefillProposalTitle;

  @override
  State<NativeWeeklyReportPage> createState() => _NativeWeeklyReportPageState();
}

class _NativeWeeklyReportPageState extends State<NativeWeeklyReportPage> {
  late final WeeklyReportApi _api = WeeklyReportApi(widget.session);
  late String _periodType = widget.initialPeriodType; // week | month | quarter
  late DateTime _anchor =
      widget.initialDate ?? _defaultAnchorForPeriod(widget.initialPeriodType);

  static DateTime _defaultAnchorForPeriod(String periodType, [DateTime? now]) {
    final base = now ?? DateTime.now();
    // 国内按「周一 ~ 周日」为一周，周日默认前移 1 天落在刚结束的这一周，避免周日提前切到下一周空周期。
    if (periodType == 'week' && base.weekday == DateTime.sunday) {
      return base.subtract(const Duration(days: 1));
    }
    return base;
  }
  late int _tabIdx = widget.initialTab; // 0 = 我的周报, 1 = 三列双树汇总, 2 = 待我复核
  late String _dualView = widget.initialDualView; // executive | detail
  String _groupBy = 'market'; // market | tech
  late String _sectorFilter = widget.initialSector;

  bool _loading = true;
  bool _saving = false;
  bool _reviewing = false;
  bool _forwardingToIm = false;
  late bool _canViewDualTree =
      widget.initialTab == 1 ||
      widget.session.weeklyReportDualTreeAccess ||
      widget.session.mineCompanyView;
  String? _error;

  WeeklyMyBundle? _myBundle;
  WeeklyDualTreeReportModel? _dualTree;
  WeeklyHybridReportModel? _hybridReport;
  String? _hybridError;
  bool _hybridMode = true;
  bool _hybridBusy = false;
  bool _reviewHistoryMode = false;
  bool _loadingReviewedHistory = false;
  List<WeeklyReviewedHistoryItemModel> _reviewedHistory = const [];
  String _reviewHistoryQuery = '';
  String _reviewHistoryActionFilter = '';
  int _reviewHistorySearchResetEpoch = 0;
  final Set<String> _knownSectors = <String>{};
  List<WeeklyReportModel> _pendingReviews = const [];

  final _sectorCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _highlightsCtrl = TextEditingController();
  final _risksCtrl = TextEditingController();
  final _nextPlanCtrl = TextEditingController();
  String _departmentType = 'business';
  List<WeeklyReportItemModel> _draftItems = [];
  final Set<int> _collapsedIndices = <int>{};
  final Set<int> _manualAttrIndices = <int>{};
  bool _prefillApplied = false;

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
    if (_periodType == 'week' && _hybridMode &&
        (_hybridReport?.generatedBy != 'ai' ||
            _hybridReport!.projects.isEmpty ||
            _hybridReport!.markdown.trim().isEmpty)) {
      showDunesToast(context, '请先生成有效的 AI 周报再转发');
      return;
    }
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
      final textReports = _dualTree?.textReports ?? const <WeeklyTextReportModel>[];
      final payload = Map<String, dynamic>.from(res.payload);
      payload['dualTreeWeeklyReport'] = true;
      payload['periodType'] = payload['periodType'] ?? _periodType;
      payload['startDate'] = payload['startDate'] ?? _dualTree?.period.startDate ?? _fmtDate(_anchor);
      if (_sectorFilter.isNotEmpty) {
        payload['sector'] = _sectorFilter;
      }
      if (textReports.isNotEmpty) {
        payload['textReports'] = serializeWeeklyTextReports(textReports);
        final currentSubmitted = (payload['submittedCount'] as num?)?.toInt() ?? 0;
        if (currentSubmitted < textReports.length) {
          payload['submittedCount'] = _dualTree?.submittedCount ?? textReports.length;
        }
      }
      var markdown = res.markdown.trim();
      final hybrid = _hybridReport;
      if (hybrid != null) {
        payload['hybridSummary'] = {
          'period': {
            'periodType': hybrid.period.periodType,
            'startDate': hybrid.period.startDate,
            'endDate': hybrid.period.endDate,
            'label': hybrid.period.label,
          },
          'sector': hybrid.sector,
          'status': hybrid.status,
          'generatedBy': hybrid.generatedBy,
          'overview': {
            'projectCount': hybrid.overview.projectCount,
            'textReportCount': hybrid.overview.textReportCount,
            'boundItemCount': hybrid.overview.boundItemCount,
            'coordinationCount': hybrid.overview.coordinationCount,
            'pendingConfirmCount': hybrid.overview.pendingConfirmCount,
            'conflictCount': hybrid.overview.conflictCount,
            'receivableTotal': hybrid.overview.receivableTotal,
            'confirmedSectors': hybrid.overview.confirmedSectors,
            'omittedSectors': hybrid.overview.omittedSectors,
            'summaryText': hybrid.overview.summaryText,
          },
          'projects': [
            for (final p in hybrid.projects)
              {
                'projectKey': p.projectKey,
                'projectName': p.projectName,
                'sourceType': p.sourceType,
                if (p.progressPct != null) 'progressPct': p.progressPct,
                if (p.dueLabel.isNotEmpty) 'dueLabel': p.dueLabel,
                if (p.receivableTotal > 0) 'receivableTotal': p.receivableTotal,
                'marketProgress': p.marketProgress,
                'techProgress': p.techProgress,
                'businessResult': p.businessResult,
                'risks': p.risks,
                'nextStep': p.nextStep,
                'coordinations': p.coordinations,
                'hasConflict': p.hasConflict,
                'conflictNote': p.conflictNote,
                'sources': [
                  for (final s in p.sources)
                    {
                      'reportId': s.reportId,
                      'who': s.who,
                      'sector': s.sector,
                      'submittedAt': s.submittedAt,
                      'text': s.text,
                    },
                ],
              },
          ],
          'coordinations': [
            for (final c in hybrid.coordinations)
              {
                'projectName': c.projectName,
                'content': c.content,
                'owner': c.owner,
                'urgency': c.urgency,
              },
          ],
        };
        if (hybrid.markdown.trim().isNotEmpty) {
          markdown = hybrid.markdown.trim();
        }
      }
      final textMd = buildWeeklyTextReportsMarkdown(textReports);
      if (textMd.isNotEmpty) {
        if (markdown.isEmpty) {
          final periodLabel = _dualTree?.period.label ?? _fmtDate(_anchor);
          markdown = '# 市场+研发双树周报\n$periodLabel\n\n$textMd';
        } else if (!markdown.contains(textReports.first.sector.trim()) &&
            !markdown.contains('工作总结')) {
          markdown = '$markdown\n\n$textMd';
        }
      }
      if (markdown.trim().isEmpty && textReports.isEmpty) {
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
        markdown,
        payload: payload,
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
          _canViewDualTree =
              bundle.canViewDualTree ??
              (widget.session.weeklyReportDualTreeAccess ||
                  widget.session.mineCompanyView ||
                  pending.isNotEmpty);
          _pendingReviews = pending;
          _sectorCtrl.text = bundle.defaultSector.isNotEmpty
              ? bundle.defaultSector
              : ((report?.sector ?? '').trim().isNotEmpty
                    ? report!.sector
                    : bundle.candidates
                          .map((c) => c.marketSector.trim())
                          .firstWhere((s) => s.isNotEmpty, orElse: () => ''));
          _departmentType = report?.departmentType ?? 'business';
          _summaryCtrl.text = report?.summary ?? '';
          _highlightsCtrl.text = report?.highlights ?? '';
          _risksCtrl.text = report?.risks ?? '';
          _nextPlanCtrl.text = report?.nextPlan ?? '';
          _draftItems = report != null
              ? List<WeeklyReportItemModel>.from(report.items)
              : <WeeklyReportItemModel>[];
          final prefillId = widget.prefillProposalId ?? 0;
          final editable =
              report == null ||
              report.status == 'draft' ||
              report.status == 'returned';
          if (!_prefillApplied && prefillId > 0 && editable) {
            _prefillApplied = true;
            final prefillIsFunding =
                widget.prefillProposalKind.trim().toLowerCase() == 'funding';
            bool sameProposal(WeeklyReportItemModel e) {
              if (e.proposalId != prefillId) return false;
              final itemIsFunding =
                  e.proposalKind.trim().toLowerCase() == 'funding';
              return itemIsFunding == prefillIsFunding;
            }
            final exists = _draftItems.any(sameProposal);
            if (!exists) {
              final matched = bundle.candidates
                  .where(sameProposal)
                  .toList(growable: false);
              if (matched.isNotEmpty) {
                _draftItems.insert(0, matched.first);
              } else {
                _draftItems.insert(
                  0,
                  WeeklyReportItemModel(
                    proposalId: prefillId,
                    proposalKind: widget.prefillProposalKind,
                    marketSector: _sectorCtrl.text.trim(),
                    marketTagL1: prefillIsFunding ? '资金提案' : '',
                    techProductL1: prefillIsFunding ? '资金与财务' : '',
                    taskTitle: widget.prefillProposalTitle.trim().isNotEmpty
                        ? widget.prefillProposalTitle.trim()
                        : '提案 #$prefillId',
                  ),
                );
              }
            }
          }
          _collapsedIndices
            ..clear()
            ..addAll([
              if (_draftItems.length > 3)
                for (var i = 2; i < _draftItems.length; i++) i,
            ]);
          _loading = false;
        });
      } else if (_tabIdx == 1) {
        final dualFuture = _api.fetchDualTree(
          periodType: _periodType,
          date: dateStr,
          sector: _sectorFilter,
          view: _dualView,
          groupBy: _groupBy,
        );
        String? hybridErr;
        final hybridFuture = _api
            .fetchHybrid(
              periodType: _periodType,
              date: dateStr,
              sector: _sectorFilter,
            )
            .then<WeeklyHybridReportModel?>((v) => v)
            .catchError((Object e) {
              hybridErr = friendlyErrorText(e, fallback: '混合周报接口暂不可用');
              return null;
            });
        final dual = await dualFuture;
        final hybrid = await hybridFuture;
        final pending = await pendingFuture;
        if (!mounted) return;
        setState(() {
          _dualTree = dual;
          _hybridReport = hybrid;
          _hybridError = hybridErr;
          _canViewDualTree = true;
          for (final r in dual.rows) {
            final s = r.marketSector.trim();
            if (s.isNotEmpty) _knownSectors.add(s);
          }
          for (final report in dual.textReports) {
            final sector = report.sector.trim();
            if (sector.isNotEmpty) _knownSectors.add(sector);
          }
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
        if (mounted) {
          if (_tabIdx == 1 &&
              e.toString().contains('403')) {
            setState(() {
              _canViewDualTree = false;
              _tabIdx = 0;
              _periodType = 'week';
            });
            unawaited(_load());
            return;
          }
        }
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

  Future<void> _withdraw() async {
    final reportId = _myBundle?.report?.id ?? 0;
    if (_saving || reportId <= 0) return;
    setState(() => _saving = true);
    try {
      await _api.withdrawReport(reportId);
      if (!mounted) return;
      showDunesToast(context, '已撤回为草稿，可继续修改');
      await _load();
    } catch (e) {
      if (mounted) {
        showDunesToast(context, friendlyErrorText(e, fallback: '撤回失败'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = ImVisualTokens.isDark(context);
    final canvasBg = dark ? const Color(0xFF12121A) : const Color(0xFFF0EDF7);
    final accent = ImVisualTokens.accent(context);
    final period=_tabIdx==0?_myBundle?.period:_dualTree?.period;
    final periodLabel = _tabIdx == 0
        ? (_myBundle?.period.label ?? '加载中…')
        : (_dualTree?.period.label ?? '加载中…');

    final isCompactTop = MediaQuery.sizeOf(context).width < 520;
    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: isCompactTop ? 0 : null,
        leading: widget.onBack != null
            ? BackButton(onPressed: widget.onBack)
            : null,
        title: Text(
          isCompactTop ? '周报' : '周报与双树汇报',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            context: context,
            fontSize: isCompactTop ? 16.5 : 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: DunesColors.resolve(context, DunesColors.text),
          ),
        ),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TurtleAskButton(
                label: 'Turtle 深挖',
                compact: true,
                tooltip: '带入当前周期周报上下文交给 Turtle 分析',
                onTap: () {
                  if(_loading||period==null){showDunesToast(context,'请等待本期数据加载完成');return;}
                  final material=_tabIdx==0
                      ? [_summaryCtrl.text,_highlightsCtrl.text,_risksCtrl.text,_nextPlanCtrl.text,
                          for(final i in _draftItems)'${i.taskTitle}：${i.workDone}；${i.businessOutcome}']
                      : [if(_hybridReport?.period.startDate==period.startDate)_hybridReport?.markdown??'',
                          for(final row in _dualTree?.rows??const <WeeklyDualTreeRowModel>[])
                            '${row.marketSector} ${row.marketTagL1} ${row.outcomes.join("；")} ${row.relatedTechProgress.join("；")}'];
                  if(material.join().trim().isEmpty){showDunesToast(context,'本期暂无可分析的周报内容');return;}
                  final summaryBuf = StringBuffer()
                    ..writeln('【沙丘双树周报上下文】')
                    ..writeln('周期：$periodLabel')
                    ..writeln(material.join('\n'))
                    ..writeln(
                      '\n请帮我梳理本期周报的关键亮点、潜在风险和需要重点跟进的部门/事项。按项目关联科技、业务、经营，注明风险依据，不编造缺失数据。',
                    );
                  TurtleBridge.instance.ask(
                    context,
                    TurtleContextRequest(
                      source: 'weekly_report',
                      objectKey:'review:$_tabIdx:$_sectorFilter:${period.startDate}:${period.endDate}',autoSend:true,title: '周报深挖 · $periodLabel',
                      prompt: summaryBuf.toString(),
                    ),
                  );
                },
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: Icon(Icons.refresh_rounded, color: accent),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTopToolbar(periodLabel),
          if (widget.session.effectiveTurtleAccess &&
              !widget.session.isExternalUser)
            TurtleNudgeStrip(
              message: '根据本期任务和会议拟个人汇报草稿',
              actionLabel: '拟草稿',
              onAction: () {
                if(_loading||period==null){showDunesToast(context,'请等待本期数据加载完成');return;}
                TurtleBridge.instance.ask(
                  context,
                  TurtleContextRequest(
                    source: 'weekly_report',
                    objectKey:'draft:${period.startDate}:${period.endDate}',autoSend:true,
                    periodStart:period.startDate,periodEnd:period.endDate,
                    title: '拟个人汇报 · $periodLabel',
                    prompt:
                        '结合我本期（$periodLabel）的千机任务与会议列表，帮我按「本周完成 / 推进中 / 风险阻塞 / 下周计划」草拟一份可直接提交的周报。',
                  ),
                );
              },
            ),
          Expanded(
            child: _loading
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  )
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 36,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 13,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.coral,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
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
    final dark = ImVisualTokens.isDark(context);
    final isCompact = MediaQuery.sizeOf(context).width < 520;
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final slotBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFE7E2F3);
    final activeBg = ImVisualTokens.cardSurface(context);

    Widget segTab(String label, bool active, VoidCallback onTap) {
      return Expanded(
        child: ImTapScale(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(10),
          pressedScale: 0.97,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
            decoration: BoxDecoration(
              color: active ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: active ? ImVisualTokens.softCardShadow(context) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                context: context,
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active
                    ? accentText
                    : DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
        ),
      );
    }

    Widget periodPill(String code, String label) {
      final active = _periodType == code;
      return ImTapScale(
        onTap: () {
          if (active) return;
          HapticFeedback.selectionClick();
          setState(() => _periodType = code);
          unawaited(_load());
        },
        borderRadius: BorderRadius.circular(8),
        pressedScale: 0.96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 8 : 10,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: active ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.2 : 0.05),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              context: context,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? accentText
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(
        isCompact ? 12 : 16,
        isCompact ? 2 : 4,
        isCompact ? 12 : 16,
        isCompact ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF12121A) : const Color(0xFFF0EDF7),
        border: Border(bottom: BorderSide(color: border, width: 0.7)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 第一行：iOS 分段胶囊主 Tab
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: slotBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  children: [
                    segTab('我的周报', _tabIdx == 0, () {
                      if (_tabIdx == 0) return;
                      setState(() {
                        _tabIdx = 0;
                        // 填报只按周进行，月报/季报由周报自动汇总
                        _periodType = 'week';
                      });
                      unawaited(_load());
                    }),
                    segTab(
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
                    if (_canViewDualTree)
                      segTab(isCompact ? '双树汇总' : '三列双树汇总', _tabIdx == 1, () {
                        if (_tabIdx == 1) return;
                        setState(() => _tabIdx = 1);
                        unawaited(_load());
                      }),
                  ],
                ),
              ),
              SizedBox(height: isCompact ? 8 : 10),
              // 第二行：周期切换（我的周报仅按周填报；双树汇总支持周/月/季自动聚合）+ 日期翻页器
              Row(
                children: [
                  if (_tabIdx == 0)
                    Tooltip(
                      message: _canViewDualTree
                          ? '月报与季报由周报自动汇总，请在「三列双树汇总」切换查看'
                          : '个人周报仅按周填报提交',
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 8 : 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: slotBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_view_week_rounded,
                              size: 13.5,
                              color: accentText,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isCompact ? '按周' : '按周填报（月/季自动汇总）',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: slotBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          periodPill('week', isCompact ? '周' : '周报'),
                          periodPill('month', isCompact ? '月' : '月报'),
                          periodPill('quarter', isCompact ? '季' : '季报'),
                        ],
                      ),
                    ),
                  SizedBox(width: isCompact ? 6 : 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 2 : 4,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: activeBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border, width: 0.7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _shiftPeriod(-1),
                              child: Padding(
                                padding: EdgeInsets.all(isCompact ? 3 : 4),
                                child: Icon(
                                  Icons.chevron_left_rounded,
                                  size: isCompact ? 17 : 18,
                                  color: accent,
                                ),
                              ),
                            ),
                            Flexible(
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: isCompact ? 3 : 6,
                                ),
                                child: Text(
                                  periodLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: isCompact ? 11.5 : 12,
                                    fontWeight: FontWeight.w600,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _shiftPeriod(1),
                              child: Padding(
                                padding: EdgeInsets.all(isCompact ? 3 : 4),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: isCompact ? 17 : 18,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_tabIdx == 0 || _tabIdx == 1) ...[
                    SizedBox(width: isCompact ? 5 : 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _tabIdx == 0
                          ? _openMyHistorySheet
                          : _openHybridHistorySheet,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 7 : 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: activeBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border, width: 0.7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.history_rounded,
                              size: 14,
                              color: accentText,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              (isCompact || _tabIdx == 0) ? '历史' : '历史归档',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String label, {String? hint}) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final fill = dark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF6F4FB);
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: border, width: 0.8),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: fill,
      labelStyle: DunesTypography.sans(
        context: context,
        fontSize: 12.5,
        color: DunesColors.resolve(context, DunesColors.text2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: accent, width: 1.3),
      ),
    );
  }

  Widget _buildMyReportBody() {
    final tree = _myBundle?.techTree ?? const <TechProductNode>[];
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final status = _myBundle?.report?.status ?? 'draft';
    final returnedStep = status == 'returned'
        ? (_myBundle?.report?.chainSteps ?? const <WeeklyReportChainStepModel>[])
              .cast<WeeklyReportChainStepModel?>()
              .lastWhere(
                (s) => s?.action == 'returned',
                orElse: () => null,
              )
        : null;
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final (statusLabel, statusColor) = switch (status) {
      'approved' => ('已复核通过', DunesColors.resolve(context, DunesColors.green)),
      'returned' => ('已退回修改', coral),
      'submitted' || 'escalated' || 'sector_reviewed' => (
        '已提交 · 审批中',
        accentText,
      ),
      _ => ('草稿', DunesColors.resolve(context, DunesColors.text3)),
    };
    final allCollapsed =
        _draftItems.isNotEmpty &&
        _collapsedIndices.length >= _draftItems.length;
    final avgPct = _draftItems.isEmpty
        ? 0
        : (_draftItems.fold<int>(0, (s, e) => s + e.selfEvalProgress) /
                  _draftItems.length)
              .round();

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (status == 'returned') ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: coral.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: coral.withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                                color: coral,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '周报已被退回，请修改后重新提交',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: coral,
                                      ),
                                    ),
                                    if (returnedStep != null &&
                                        returnedStep.comment.trim().isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        '退回意见：${returnedStep.comment.trim()}',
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
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: ImVisualTokens.accentSoftSurface(
                                  context,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.account_tree_outlined,
                                    size: 16,
                                    color: accentText,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '上报链路：个人自评 → 板块负责人（周日汇总）→ 部门上报 → 终审',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: accentText,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      statusLabel,
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 520;
                          final lockedByDept =
                              (_myBundle?.defaultSector ?? '').trim().isNotEmpty;
                          final sectorField = TextField(
                            controller: _sectorCtrl,
                            readOnly: lockedByDept,
                            decoration: _inputDecoration(
                              lockedByDept
                                  ? '所属板块（已按组织部门锁定）'
                                  : '所属板块（由组织部门自动带出）',
                            ).copyWith(
                              prefixIcon: lockedByDept
                                  ? Icon(
                                      Icons.lock_outline_rounded,
                                      size: 16,
                                      color: accentText,
                                    )
                                  : null,
                            ),
                          );
                          final dark = ImVisualTokens.isDark(context);
                          final slotBg = dark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFE7E2F3);
                          Widget deptPill(String val, String label) {
                            final active = _departmentType == val;
                            return Expanded(
                              child: ImTapScale(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _departmentType = val);
                                },
                                borderRadius: BorderRadius.circular(9),
                                pressedScale: 0.97,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? ImVisualTokens.cardSurface(context)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                    boxShadow: active
                                        ? ImVisualTokens.softCardShadow(context)
                                        : null,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    label,
                                    style: DunesTypography.sans(
                                      context: context,
                                      fontSize: 12.5,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: active
                                          ? accentText
                                          : DunesColors.resolve(
                                              context,
                                              DunesColors.text2,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          final deptField = Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: slotBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                deptPill('business', '业务部门'),
                                deptPill('rd', '研发部门'),
                              ],
                            ),
                          );
                          if (wide) {
                            return Row(
                              children: [
                                Expanded(flex: 3, child: sectorField),
                                const SizedBox(width: 12),
                                Expanded(flex: 2, child: deptField),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sectorField,
                              const SizedBox(height: 10),
                              deptField,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    children: [
                      Container(
                        width: 3.5,
                        height: 15,
                        decoration: BoxDecoration(
                          gradient: ImVisualTokens.primaryGradient(context),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '本周任务自评 (${_draftItems.length})',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                      const Spacer(),
                      if (_draftItems.length > 1) ...[
                        ImTapScale(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (allCollapsed) {
                                _collapsedIndices.clear();
                              } else {
                                _collapsedIndices
                                  ..clear()
                                  ..addAll([
                                    for (var i = 0; i < _draftItems.length; i++)
                                      i,
                                  ]);
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Text(
                              allCollapsed ? '全部展开' : '全部收起',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      ImTapScale(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(_openCandidatePickerSheet());
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: ImVisualTokens.accentSoftSurface(context),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.add_rounded, size: 15, color: accentText),
                              const SizedBox(width: 3),
                              Text(
                                '选择任务 / 提案',
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: accentText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (_draftItems.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.playlist_add_check_rounded,
                              size: 32,
                              color: accentText,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '本周尚未添加自评任务或提案',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '点击下方按钮从你负责/协作的任务或提案中按需勾选',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                unawaited(_openCandidatePickerSheet());
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('选择任务 / 提案'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < _draftItems.length; i++)
                    _buildDraftItemCard(_draftItems[i], i, tree, border),
                const SizedBox(height: 6),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '本周总结与计划',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _summaryCtrl,
                        minLines: 2,
                        maxLines: 6,
                        decoration: _inputDecoration('本周总结（支持多行输入）'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _highlightsCtrl,
                        minLines: 2,
                        maxLines: 6,
                        decoration: _inputDecoration('核心成果 / 增长亮点'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _risksCtrl,
                        minLines: 2,
                        maxLines: 5,
                        decoration: _inputDecoration('风险与阻塞'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nextPlanCtrl,
                        minLines: 2,
                        maxLines: 5,
                        decoration: _inputDecoration('下周计划'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
        ),
        // 吸底保存 / 提交操作栏（填写长文时随时可保存）
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: ImVisualTokens.cardSurface(context),
            border: Border(top: BorderSide(color: border, width: 0.7)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 12,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已选 ${_draftItems.length} 项 · 均进度 $avgPct%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ),
                    if (status == 'submitted' ||
                        status == 'escalated' ||
                        status == 'sector_reviewed') ...[
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _withdraw,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: DunesColors.resolve(
                            context,
                            DunesColors.amber,
                          ),
                          side: BorderSide(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.amber,
                            ).withValues(alpha: 0.45),
                          ),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                        ),
                        icon: const Icon(Icons.undo_rounded, size: 15),
                        label: const Text('撤回修改'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    OutlinedButton(
                      onPressed: _saving ? null : () => _save(submit: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: accentText,
                        side: BorderSide(
                          color: accent.withValues(alpha: 0.35),
                        ),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      child: Text(_saving ? '保存中...' : '保存草稿'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _saving ? null : () => _save(submit: true),
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 15),
                      label: const Text('提交周报'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openCandidatePickerSheet() async {
    String propKey(WeeklyReportItemModel e) {
      final isFunding = e.proposalKind.trim().toLowerCase() == 'funding';
      return 'p:${isFunding ? 'funding' : 'std'}:${e.proposalId}';
    }

    final usedTaskIds = _draftItems
        .map((e) => e.taskId)
        .whereType<int>()
        .toSet();
    final usedProposalKeys = _draftItems
        .where((e) => e.taskId == null && e.proposalId != null)
        .map(propKey)
        .toSet();

    List<WeeklyReportItemModel> filterUnused(List<WeeklyReportItemModel> src) {
      return src
          .where(
            (c) =>
                (c.taskId == null || !usedTaskIds.contains(c.taskId)) &&
                (c.taskId != null ||
                    c.proposalId == null ||
                    !usedProposalKeys.contains(propKey(c))),
          )
          .toList();
    }

    var available = filterUnused(
      _myBundle?.candidates ?? const <WeeklyReportItemModel>[],
    );
    final selectedItems = <String, WeeklyReportItemModel>{};
    String itemKey(WeeklyReportItemModel c, int idx) => c.taskId != null
        ? 't:${c.taskId}'
        : (c.proposalId != null ? propKey(c) : 'i:$idx');

    var query = '';
    String? remoteMatchedQuery;
    var typeFilter = 'all'; // all | task | proposal
    var searching = false;
    var initialFetchTriggered = false;
    var searchSeq = 0;
    Timer? debounce;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final dark = ImVisualTokens.isDark(ctx);
        final accent = ImVisualTokens.accent(ctx);
        final accentText = ImVisualTokens.accentText(ctx);
        final border = ImVisualTokens.hairlineBorder(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> triggerRemoteSearch(String qText) async {
              final seq = ++searchSeq;
              final normalized = qText.trim();
              setSheetState(() => searching = true);
              try {
                final remote = await _api.searchCandidates(query: normalized);
                if (!ctx.mounted || seq != searchSeq) return;
                setSheetState(() {
                  available = filterUnused(remote);
                  remoteMatchedQuery = normalized;
                  searching = false;
                });
              } catch (_) {
                if (!ctx.mounted || seq != searchSeq) return;
                setSheetState(() => searching = false);
              }
            }

            if (!initialFetchTriggered) {
              initialFetchTriggered = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) {
                  unawaited(triggerRemoteSearch(''));
                }
              });
            }

            final qRaw = query.trim();
            final q = qRaw.toLowerCase();
            final trustRemote = remoteMatchedQuery == qRaw;
            final filtered = <int>[
              for (var i = 0; i < available.length; i++)
                if ((typeFilter == 'all' ||
                        (typeFilter == 'proposal' &&
                            available[i].taskId == null &&
                            available[i].proposalId != null) ||
                        (typeFilter == 'task' && available[i].taskId != null)) &&
                    (q.isEmpty ||
                        trustRemote ||
                        available[i].taskTitle.toLowerCase().contains(q) ||
                        available[i].marketSector.toLowerCase().contains(q) ||
                        available[i].marketTagL1.toLowerCase().contains(q) ||
                        available[i].marketChannel.toLowerCase().contains(q) ||
                        available[i].techProductL1.toLowerCase().contains(q) ||
                        available[i].techCapabilityL2.toLowerCase().contains(q) ||
                        '${available[i].taskId ?? ''}'.contains(q) ||
                        '${available[i].proposalId ?? ''}'.contains(q)))
                  i,
            ];
            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
                ),
                decoration: BoxDecoration(
                  color: ImVisualTokens.cardSurface(ctx),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          '选择本周任务 / 关联提案',
                          style: DunesTypography.sans(
                            context: ctx,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: DunesColors.resolve(ctx, DunesColors.text),
                          ),
                        ),
                        const Spacer(),
                        if (searching)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: accent,
                            ),
                          )
                        else
                          Text(
                            '${filtered.length} 项可选',
                            style: DunesTypography.sans(
                              context: ctx,
                              fontSize: 12,
                              color: DunesColors.resolve(
                                ctx,
                                DunesColors.text3,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: _inputDecoration(
                        '搜索任务或提案（标题 / 板块 / 标签 / 科技产品）',
                      ),
                      onChanged: (v) {
                        setSheetState(() => query = v);
                        debounce?.cancel();
                        debounce = Timer(
                          const Duration(milliseconds: 300),
                          () => unawaited(triggerRemoteSearch(v)),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final (code, label) in const [
                          ('all', '全部'),
                          ('task', '仅任务'),
                          ('proposal', '仅提案'),
                        ]) ...[
                          if (code != 'all') const SizedBox(width: 6),
                          ImTapScale(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setSheetState(() => typeFilter = code);
                            },
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: typeFilter == code
                                    ? ImVisualTokens.accentSoftSurface(ctx)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: typeFilter == code
                                      ? accent.withValues(alpha: 0.45)
                                      : border,
                                  width: 0.75,
                                ),
                              ),
                              child: Text(
                                label,
                                style: DunesTypography.sans(
                                  context: ctx,
                                  fontSize: 11.5,
                                  fontWeight: typeFilter == code
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: typeFilter == code
                                      ? accentText
                                      : DunesColors.resolve(
                                          ctx,
                                          DunesColors.text2,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            searching
                                ? '正在搜索任务与提案…'
                                : (q.isEmpty
                                      ? '你的进行中任务已全部加入本周自评'
                                      : '没有匹配「$query」的任务或提案'),
                            style: DunesTypography.sans(
                              context: ctx,
                              fontSize: 13,
                              color: DunesColors.resolve(
                                ctx,
                                DunesColors.text3,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, listIdx) {
                            final idx = filtered[listIdx];
                            final c = available[idx];
                            final key = itemKey(c, idx);
                            final checked = selectedItems.containsKey(key);
                            final isProposalOnly =
                                c.taskId == null && c.proposalId != null;
                            final tags = [
                              if (c.marketSector.trim().isNotEmpty)
                                c.marketSector,
                              if (c.marketTagL1.trim().isNotEmpty)
                                c.marketTagL1,
                              if (c.techProductL1.trim().isNotEmpty)
                                c.techProductL1,
                            ];
                            return ImTapScale(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setSheetState(() {
                                  if (checked) {
                                    selectedItems.remove(key);
                                  } else {
                                    selectedItems[key] = c;
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(14),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: checked
                                      ? ImVisualTokens.accentSoftSurface(ctx)
                                      : (dark
                                            ? Colors.white.withValues(
                                                alpha: 0.04,
                                              )
                                            : const Color(0xFFF6F4FB)),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: checked
                                        ? accent.withValues(alpha: 0.45)
                                        : border,
                                    width: checked ? 1.1 : 0.7,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      checked
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 20,
                                      color: checked
                                          ? accent
                                          : DunesColors.resolve(
                                              ctx,
                                              DunesColors.text3,
                                            ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 1,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: ImVisualTokens
                                                      .accentSoftSurface(ctx),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  isProposalOnly ? '提案' : '任务',
                                                  style: DunesTypography.sans(
                                                    context: ctx,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: accentText,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              if (c.sourceRole.isNotEmpty) ...[
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        c.sourceRole == 'owner'
                                                        ? DunesColors.resolve(
                                                            ctx,
                                                            DunesColors.green,
                                                          ).withValues(
                                                            alpha: 0.12,
                                                          )
                                                        : Colors.black
                                                              .withValues(
                                                                alpha: dark
                                                                    ? 0.2
                                                                    : 0.05,
                                                              ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          5,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    switch (c.sourceRole) {
                                                      'owner' => '我负责',
                                                      'co_owner' => '我协作',
                                                      'participant' => '我参与',
                                                      'proposal_checkin' =>
                                                        '提案推进',
                                                      _ => c.sourceRole,
                                                    },
                                                    style: DunesTypography.sans(
                                                      context: ctx,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          c.sourceRole ==
                                                              'owner'
                                                          ? DunesColors.resolve(
                                                              ctx,
                                                              DunesColors.green,
                                                            )
                                                          : DunesColors.resolve(
                                                              ctx,
                                                              DunesColors.text2,
                                                            ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  c.taskTitle.isEmpty
                                                      ? '未命名'
                                                      : c.taskTitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: DunesTypography.sans(
                                                    context: ctx,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: DunesColors.resolve(
                                                      ctx,
                                                      DunesColors.text,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (tags.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              tags.join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: DunesTypography.sans(
                                                context: ctx,
                                                fontSize: 11.5,
                                                color: accentText,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${c.selfEvalProgress}%',
                                      style: DunesTypography.mono(
                                        context: ctx,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: accentText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              setState(
                                () => _draftItems.add(
                                  WeeklyReportItemModel(
                                    marketSector: _sectorCtrl.text.trim(),
                                  ),
                                ),
                              );
                              Navigator.of(ctx).pop();
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: accentText,
                              side: BorderSide(color: border),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            icon: const Icon(Icons.edit_note_rounded, size: 17),
                            label: const Text('新增临时事项'),
                          ),
                        ),
                        if (selectedItems.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                setState(() {
                                  for (final c in selectedItems.values) {
                                    _draftItems.add(
                                      WeeklyReportItemModel(
                                        taskId: c.taskId,
                                        proposalId: c.proposalId,
                                        proposalKind: c.proposalKind,
                                        marketSector: c.marketSector,
                                        marketTagL1: c.marketTagL1,
                                        marketChannel: c.marketChannel,
                                        techProductL1: c.techProductL1,
                                        techCapabilityL2: c.techCapabilityL2,
                                        taskTitle: c.taskTitle,
                                        selfEvalProgress: c.selfEvalProgress,
                                        growthRelevance: c.growthRelevance,
                                      ),
                                    );
                                  }
                                });
                                Navigator.of(ctx).pop();
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 11,
                                ),
                              ),
                              icon: const Icon(Icons.check_rounded, size: 16),
                              label: Text('确认加入 (${selectedItems.length})'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    debounce?.cancel();
  }

  Widget _buildDraftItemCard(
    WeeklyReportItemModel item,
    int index,
    List<TechProductNode> tree,
    Color border,
  ) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final isLinked = item.taskId != null || item.proposalId != null;
    final isCollapsed = _collapsedIndices.contains(index);

    final inheritedTags = <String>[
      if (item.marketSector.trim().isNotEmpty) item.marketSector.trim(),
      if (item.marketTagL1.trim().isNotEmpty) item.marketTagL1.trim(),
      if (item.marketChannel.trim().isNotEmpty) item.marketChannel.trim(),
      if (item.techProductL1.trim().isNotEmpty)
        item.techCapabilityL2.trim().isNotEmpty
            ? '${item.techProductL1.trim()} · ${item.techCapabilityL2.trim()}'
            : item.techProductL1.trim(),
    ];

    final slotBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFE7E2F3);

    Widget growthPill(String code, String label) {
      final active = item.growthRelevance == code;
      return Expanded(
        child: ImTapScale(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => item.growthRelevance = code);
          },
          borderRadius: BorderRadius.circular(8),
          pressedScale: 0.96,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? ImVisualTokens.cardSurface(context)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: active ? ImVisualTokens.softCardShadow(context) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: DunesTypography.sans(
                context: context,
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active
                    ? accentText
                    : DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${index + 1}',
                    style: DunesTypography.mono(
                      context: context,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: accentText,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: isLinked || isCollapsed
                      ? InkWell(
                          onTap: () => setState(() {
                            if (isCollapsed) {
                              _collapsedIndices.remove(index);
                            } else {
                              _collapsedIndices.add(index);
                            }
                          }),
                          child: Text(
                            item.taskTitle.isEmpty ? '未命名任务' : item.taskTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                            ),
                          ),
                        )
                      : TextFormField(
                          initialValue: item.taskTitle,
                          decoration: _inputDecoration('事项 / 任务标题'),
                          onChanged: (v) => item.taskTitle = v,
                        ),
                ),
                const SizedBox(width: 4),
                if (isCollapsed) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: ImVisualTokens.accentSoftSurface(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${item.selfEvalProgress}%',
                      style: DunesTypography.mono(
                        context: context,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accentText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
                IconButton(
                  tooltip: isCollapsed ? '展开填写' : '收起',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    if (isCollapsed) {
                      _collapsedIndices.remove(index);
                    } else {
                      _collapsedIndices.add(index);
                    }
                  }),
                  icon: Icon(
                    isCollapsed
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    size: 20,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
                IconButton(
                  tooltip: '移除条目',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _collapsedIndices.remove(index);
                    _draftItems.removeAt(index);
                  }),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ],
            ),
            if (inheritedTags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in inheritedTags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: ImVisualTokens.accentSoftSurface(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tag,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: accentText,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (isCollapsed && item.businessOutcome.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.businessOutcome.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
            ],
            if (!isCollapsed && !isLinked) ...[
              const SizedBox(height: 8),
              ImTapScale(
                onTap: () => setState(() {
                  if (_manualAttrIndices.contains(index)) {
                    _manualAttrIndices.remove(index);
                  } else {
                    _manualAttrIndices.add(index);
                  }
                }),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _manualAttrIndices.contains(index)
                        ? ImVisualTokens.accentSoftSurface(context)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: border, width: 0.7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.account_tree_outlined,
                        size: 13,
                        color: accentText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _manualAttrIndices.contains(index)
                            ? '收起双树归属'
                            : '补充双树归属（选填）',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_manualAttrIndices.contains(index)) ...[
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 520;
                    const gap = 8.0;
                    final w = wide
                        ? (constraints.maxWidth - gap) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            initialValue: item.marketTagL1,
                            decoration: _inputDecoration('市场标签一（产品/项目）'),
                            onChanged: (v) => item.marketTagL1 = v,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            initialValue: item.marketChannel,
                            decoration: _inputDecoration('渠道（选填）'),
                            onChanged: (v) => item.marketChannel = v,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            initialValue: item.techProductL1,
                            decoration: _inputDecoration('科技产品（一级）'),
                            onChanged: (v) => item.techProductL1 = v,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            initialValue: item.techCapabilityL2,
                            decoration: _inputDecoration('二级能力（选填）'),
                            onChanged: (v) => item.techCapabilityL2 = v,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
            if (!isCollapsed) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: slotBg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  children: [
                    growthPill('high', '高成长'),
                    growthPill('medium', '中成长'),
                    growthPill('low', '低成长'),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: item.businessOutcome,
                minLines: 2,
                maxLines: 5,
                decoration: _inputDecoration('经营成果 / 推进结论（支持多行）'),
                onChanged: (v) => item.businessOutcome = v,
              ),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: item.workDone,
                minLines: 1,
                maxLines: 4,
                decoration: _inputDecoration('工作明细 / 补充说明（选填）'),
                onChanged: (v) => item.workDone = v,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '自评进度：${item.selfEvalProgress}%',
                    style: DunesTypography.mono(
                      context: context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: accentText,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: accent,
                        thumbColor: accent,
                        inactiveTrackColor: border,
                      ),
                      child: Slider(
                        value: item.selfEvalProgress.toDouble(),
                        min: 0,
                        max: 100,
                        divisions: 20,
                        onChanged: (v) =>
                            setState(() => item.selfEvalProgress = v.round()),
                      ),
                    ),
                  ),
                  ImTapScale(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(
                        () => item.isHighlighted = !item.isHighlighted,
                      );
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: item.isHighlighted
                            ? const Color(0xFFDE8800).withValues(alpha: 0.14)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: item.isHighlighted
                              ? const Color(0xFFDE8800).withValues(alpha: 0.5)
                              : border,
                        ),
                      ),
                      child: Text(
                        item.isHighlighted ? '★ 已高亮' : '高亮',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: item.isHighlighted
                              ? const Color(0xFFDE8800)
                              : DunesColors.resolve(context, DunesColors.text2),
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
    );
  }

  Widget _buildDualTreeBody() {
    final data = _dualTree;
    if (data == null) return const SizedBox.shrink();
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final green = DunesColors.resolve(context, DunesColors.green);
    final amber = DunesColors.resolve(context, DunesColors.amber);

    final sectors = <String>{
      ..._knownSectors,
      for (final r in data.rows)
        if (r.marketSector.trim().isNotEmpty) r.marketSector.trim(),
      if (_sectorFilter.trim().isNotEmpty) _sectorFilter.trim(),
    }.toList()..sort();

    Widget filterPill(String label, bool active, VoidCallback onTap) {
      return ImTapScale(
        onTap: () {
          if (active) return;
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(999),
        pressedScale: 0.96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? ImVisualTokens.accentSoftSurface(context)
                : ImVisualTokens.cardSurface(context),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? accent.withValues(alpha: 0.45) : border,
              width: 0.75,
            ),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              context: context,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? accentText
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ),
      );
    }

    Widget buildCol1(WeeklyDualTreeRowModel row) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _groupBy == 'tech'
                ? '科技产品 · 一级/二级能力'
                : '市场标签一 · ${row.marketSector}',
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _groupBy == 'tech'
                ? (row.techProductL1.isEmpty ? '通用科技能力' : row.techProductL1)
                : row.marketTagL1,
            style: DunesTypography.sans(
              context: context,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
            ),
          ),
          if (_groupBy == 'tech' && row.techCapabilityL2.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              '二级能力：${row.techCapabilityL2}',
              style: DunesTypography.sans(
                context: context,
                fontSize: 11.5,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
          if (_groupBy == 'tech' && row.rdTaskCount > 0) ...[
            const SizedBox(height: 4),
            Text(
              '独立研发任务：${row.rdTaskCount} 项（不绑提案）',
              style: DunesTypography.sans(
                context: context,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: accentText,
              ),
            ),
          ],
          if (_groupBy != 'tech' && row.channels.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '渠道：${row.channels.join('、')}',
              style: DunesTypography.sans(
                context: context,
                fontSize: 11.5,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
        ],
      );
    }

    Widget buildCol2(WeeklyDualTreeRowModel row) {
      final tags = _groupBy == 'tech' ? row.marketTags : row.techProducts;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _groupBy == 'tech' ? '赋能市场标签一' : '科技产品与能力',
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              if (tags.isEmpty)
                Text(
                  _groupBy == 'tech' ? '研发底座 / 通用建设' : '—',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                )
              else
                for (final tag in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ImVisualTokens.accentSoftSurface(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      tag,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: accentText,
                      ),
                    ),
                  ),
            ],
          ),
          if (_groupBy != 'tech' && row.relatedTechProgress.isNotEmpty) ...[
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.04)
                    : const Color(0xFFF6F4FB),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '关联本周研发进展：',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: accentText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  for (final rp in row.relatedTechProgress)
                    Text(
                      '• $rp',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 11,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (row.techCapabilities.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              row.techCapabilities.join(' · '),
              style: DunesTypography.sans(
                context: context,
                fontSize: 11.5,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
        ],
      );
    }

    Widget buildCol3(WeeklyDualTreeRowModel row) {
      final growthColor = row.maxGrowth == 'high' ? green : amber;
      final growthLabel = row.maxGrowth == 'high'
          ? '高成长相关'
          : row.maxGrowth == 'low'
          ? '低成长相关'
          : '中成长相关';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '经营成果 · 成长',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 11,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: growthColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  growthLabel,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: growthColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            row.outcomes.isEmpty
                ? '平均进度 ${row.avgProgress}%（${row.itemCount} 项）'
                : row.outcomes.join('；'),
            style: DunesTypography.sans(
              context: context,
              fontSize: 12.5,
              height: 1.45,
              color: DunesColors.resolve(context, DunesColors.text),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 顶部深紫高管英雄汇总卡 + 发送到 IM
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Color(0xFF1E163B),
                        Color(0xFF2F215E),
                        Color(0xFF473188),
                      ],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: const Color(0xFF341D96).withValues(alpha: 0.22),
                        blurRadius: 22,
                        spreadRadius: -6,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.account_tree_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _hybridMode
                                      ? (_periodType == 'month'
                                            ? 'AI 混合月报汇总'
                                            : (_periodType == 'quarter'
                                                  ? 'AI 混合季报汇总'
                                                  : 'AI 混合周报汇总'))
                                      : '三列双树周报汇总',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  data.period.label.isNotEmpty
                                      ? data.period.label
                                      : '${data.period.startDate} ~ ${data.period.endDate}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ImTapScale(
                            onTap: _forwardingToIm ? null : _forwardDualTreeToIm,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.26),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.reply_rounded,
                                    size: 14,
                                    textDirection: TextDirection.rtl,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    _forwardingToIm ? '发送中...' : '发送到 IM',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '已提交周报',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white.withValues(alpha: 0.72),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${data.submittedCount} 份',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    data.totalItems > 0 ? '结构化推进' : '板块文字周报',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white.withValues(alpha: 0.72),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    data.totalItems > 0
                                        ? '${data.totalItems} 项'
                                        : '${data.textReports.length} 份',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF9CF2DF),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    data.highlighted > 0 ? '重点高亮' : '覆盖板块',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white.withValues(alpha: 0.72),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    data.highlighted > 0
                                        ? '${data.highlighted} 项'
                                        : '${sectors.isEmpty ? 1 : sectors.length} 个',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFFD98A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // 清晰分组筛选栏
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          filterPill(
                            'AI 混合汇总',
                            _hybridMode,
                            () => setState(() => _hybridMode = true),
                          ),
                          filterPill(
                            '双树原表',
                            !_hybridMode,
                            () => setState(() => _hybridMode = false),
                          ),
                          if (!_hybridMode) ...[
                            Container(
                              width: 1,
                              height: 16,
                              color: border,
                            ),
                            filterPill(
                              '管理精简版',
                              _dualView == 'executive',
                              () {
                                setState(() => _dualView = 'executive');
                                unawaited(_load());
                              },
                            ),
                            filterPill(
                              '执行明细版',
                              _dualView == 'detail',
                              () {
                                setState(() => _dualView = 'detail');
                                unawaited(_load());
                              },
                            ),
                            Container(
                              width: 1,
                              height: 16,
                              color: border,
                            ),
                            filterPill(
                              '市场树视角',
                              _groupBy == 'market',
                              () {
                                setState(() => _groupBy = 'market');
                                unawaited(_load());
                              },
                            ),
                            filterPill(
                              '科技树视角',
                              _groupBy == 'tech',
                              () {
                                setState(() => _groupBy = 'tech');
                                unawaited(_load());
                              },
                            ),
                          ],
                        ],
                      ),
                      if (sectors.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            filterPill('全部板块', _sectorFilter.isEmpty, () {
                              setState(() => _sectorFilter = '');
                              unawaited(_load());
                            }),
                            for (final sec in sectors)
                              filterPill(sec, _sectorFilter == sec, () {
                                setState(() => _sectorFilter = sec);
                                unawaited(_load());
                              }),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_hybridMode) ...[
                  if (_hybridReport != null)
                    WeeklyHybridSection(
                      report: _hybridReport!,
                      busy: _hybridBusy,
                      onRegenerate: _regenerateHybrid,
                      onConfirm: _confirmHybrid,
                    )
                  else
                    _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: Color(0xFF4324C8),
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'AI 混合双树汇总暂未加载',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _hybridError != null
                                ? '加载失败：$_hybridError（若刚更新后端代码，请确认服务端 qianji-svc 已重启并执行 V50 迁移）'
                                : '当前周期尚未生成混合双树汇总，将于周日定时自动生成一次（或由管理员在后台「汇报推送规则」手动重跑），可先查看双树原表。',
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: Color(0xFF5D5D78),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: () =>
                                    setState(() => _hybridMode = false),
                                child: const Text('查看双树原表'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                ] else ...[
                if (data.textReports.isNotEmpty) ...[
                  WeeklyTextReportDeck(reports: data.textReports),
                  const SizedBox(height: 14),
                ],
                if (data.rows.isEmpty && data.textReports.isEmpty)
                  _card(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.inbox_outlined,
                              size: 32,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '本周期暂无可查看的双树或文字周报',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 13,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  for (final row in data.rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) {
                                if (constraints.maxWidth >= 700) {
                                  return IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(flex: 3, child: buildCol1(row)),
                                        VerticalDivider(
                                          width: 24,
                                          thickness: 0.7,
                                          color: border,
                                        ),
                                        Expanded(flex: 3, child: buildCol2(row)),
                                        VerticalDivider(
                                          width: 24,
                                          thickness: 0.7,
                                          color: border,
                                        ),
                                        Expanded(flex: 4, child: buildCol3(row)),
                                      ],
                                    ),
                                  );
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    buildCol1(row),
                                    Divider(
                                      height: 18,
                                      thickness: 0.7,
                                      color: border,
                                    ),
                                    buildCol2(row),
                                    Divider(
                                      height: 18,
                                      thickness: 0.7,
                                      color: border,
                                    ),
                                    buildCol3(row),
                                  ],
                                );
                              },
                            ),
                            if (_dualView == 'detail' &&
                                row.items.isNotEmpty) ...[
                              Divider(
                                height: 20,
                                thickness: 0.7,
                                color: border,
                              ),
                              for (final it in row.items)
                                _drilldownTaskTile(it),
                            ],
                          ],
                        ),
                      ),
                    ),
              ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _regenerateHybrid() async {
    if (_hybridBusy) return;
    setState(() => _hybridBusy = true);
    try {
      final res = await _api.regenerateHybrid(
        periodType: _periodType,
        date: _fmtDate(_anchor),
        sector: _sectorFilter,
      );
      if (!mounted) return;
      setState(() {
        _hybridReport = res;
        _hybridError = null;
      });
      showDunesToast(context, '已重新生成 AI 混合周报草稿');
    } catch (e) {
      if (mounted) {
        showDunesToast(context, friendlyErrorText(e, fallback: '生成失败'));
      }
    } finally {
      if (mounted) setState(() => _hybridBusy = false);
    }
  }

  Future<void> _confirmHybrid(List<String> resolvedProjectKeys) async {
    if (_hybridBusy) return;
    setState(() => _hybridBusy = true);
    try {
      final res = await _api.confirmHybrid(
        periodType: _periodType,
        date: _fmtDate(_anchor),
        sector: _sectorFilter,
        resolvedProjectKeys: resolvedProjectKeys,
      );
      if (!mounted) return;
      setState(() => _hybridReport = res);
      showDunesToast(context, '已确认本部门汇报，周日 20:00 将自动汇总推给老板');
    } catch (e) {
      if (mounted) {
        showDunesToast(context, friendlyErrorText(e, fallback: '生成失败'));
      }
    } finally {
      if (mounted) setState(() => _hybridBusy = false);
    }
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

  Future<void> _loadReviewedHistory() async {
    if (_loadingReviewedHistory) return;
    setState(() => _loadingReviewedHistory = true);
    try {
      final list = await _api.fetchReviewedHistory();
      if (!mounted) return;
      setState(() => _reviewedHistory = list);
    } catch (e) {
      if (mounted) {
        showDunesToast(context, friendlyErrorText(e, fallback: '加载历史复核失败'));
      }
    } finally {
      if (mounted) setState(() => _loadingReviewedHistory = false);
    }
  }

  Future<void> _showUnifiedReportModal({
    required Widget Function(BuildContext ctx, bool isDialog) builder,
  }) async {
    final callerTheme = Theme.of(context);
    final isDark = ImVisualTokens.isDark(context);
    final isWide = MediaQuery.sizeOf(context).width >= 640;
    if (isWide) {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: isDark ? 0.44 : 0.28),
        builder: (ctx) => Theme(
          data: callerTheme,
          child: Dialog(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 28,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 640,
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.80,
              ),
              child: builder(ctx, true),
            ),
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Theme(
        data: callerTheme,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
          ),
          child: builder(ctx, false),
        ),
      ),
    );
  }

  Widget _buildHistoryModalShell({
    required BuildContext ctx,
    required bool isDialog,
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget body,
  }) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final surface = dark ? const Color(0xFF1A1826) : Colors.white;
    final radius = isDialog
        ? BorderRadius.circular(20)
        : const BorderRadius.vertical(top: Radius.circular(22));
    return Material(
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: border, width: 0.9),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: isDialog ? 18 : 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isDialog)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.text3,
                  ).withValues(alpha: 0.32),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 18, color: accent),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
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
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: border),
          Flexible(child: body),
        ],
      ),
    );
  }

  Widget _buildUnifiedSearchField({
    required String hint,
    required String value,
    required ValueChanged<String> onChanged,
    required VoidCallback onClear,
    Key? fieldKey,
  }) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final fill = dark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF6F4FB);
    return SizedBox(
      height: 36,
      child: TextFormField(
        key: fieldKey,
        initialValue: value,
        onChanged: onChanged,
        style: DunesTypography.sans(
          context: context,
          fontSize: 12.5,
          color: DunesColors.resolve(context, DunesColors.text),
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: DunesTypography.sans(
            context: context,
            fontSize: 12,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          isDense: true,
          filled: true,
          fillColor: fill,
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 16,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 34),
          suffixIcon: value.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30),
                  onPressed: onClear,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border, width: 0.8),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border, width: 0.8),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: accent, width: 1.2),
          ),
        ),
      ),
    );
  }

  Widget _buildUnifiedFilterPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final border = ImVisualTokens.hairlineBorder(context);
    return ImTapScale(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? ImVisualTokens.accentSoftSurface(context)
              : ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.45) : border,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: DunesTypography.sans(
            context: context,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? accentText
                : DunesColors.resolve(context, DunesColors.text2),
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryStatusPill(String status) {
    final code = status.toUpperCase();
    final label = _historyStatusLabel(code);
    final Color tone = switch (code) {
      'APPROVED' || 'PUBLISHED' => DunesColors.resolve(
        context,
        DunesColors.green,
      ),
      'CONFIRMED' || 'SECTOR_REVIEWED' || 'ESCALATED' || 'SUBMITTED' =>
        ImVisualTokens.accent(context),
      'RETURNED' || 'REJECTED' => DunesColors.resolve(
        context,
        DunesColors.amber,
      ),
      _ => DunesColors.resolve(context, DunesColors.text3),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tone.withValues(alpha: 0.25), width: 0.7),
      ),
      child: Text(
        label,
        style: DunesTypography.sans(
          context: context,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: tone,
        ),
      ),
    );
  }

  Future<void> _openMyHistorySheet() async {
    List<WeeklyReportHistoryItemModel> items = const [];
    String? err;
    try {
      items = await _api.fetchMyHistory();
    } catch (e) {
      err = friendlyErrorText(e, fallback: '加载历史周报失败');
    }
    if (!mounted) return;
    var query = '';
    var statusFilter = '';
    var resetEpoch = 0;
    await _showUnifiedReportModal(
      builder: (ctx, isDialog) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = query.trim().toLowerCase();
          final filtered = items.where((it) {
            if (statusFilter.isNotEmpty &&
                it.status.toUpperCase() != statusFilter) {
              return false;
            }
            if (q.isNotEmpty) {
              final hay =
                  '${it.periodStart} ${it.periodEnd} ${it.sector} ${it.summary} ${it.highlights}'
                      .toLowerCase();
              if (!hay.contains(q)) return false;
            }
            return true;
          }).toList(growable: false);

          final border = ImVisualTokens.hairlineBorder(context);
          final cardBg = ImVisualTokens.cardSurface(context);

          return _buildHistoryModalShell(
            ctx: ctx,
            isDialog: isDialog,
            icon: Icons.history_rounded,
            title: '我提交的历史周报',
            subtitle: '共 ${items.length} 期记录 · 点击任意一期切换查看完整内容',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err == null && items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildUnifiedSearchField(
                          fieldKey: ValueKey('my_hist_search_$resetEpoch'),
                          hint: '按日期、板块或摘要关键词搜索...',
                          value: query,
                          onChanged: (v) => setModalState(() => query = v),
                          onClear: () => setModalState(() {
                            query = '';
                            resetEpoch++;
                          }),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final opt in const <(String, String)>[
                                ('', '全部'),
                                ('APPROVED', '已通过'),
                                ('SUBMITTED', '已提交'),
                                ('RETURNED', '已退回'),
                                ('DRAFT', '草稿'),
                              ]) ...[
                                _buildUnifiedFilterPill(
                                  label: opt.$2,
                                  selected: statusFilter == opt.$1,
                                  onTap: () => setModalState(
                                    () => statusFilter = opt.$1,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    child: Center(
                      child: Text(
                        err,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ),
                  )
                else if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.inbox_outlined,
                          size: 36,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '暂无历史周报记录',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '没有符合筛选条件的历史周报',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => setModalState(() {
                            query = '';
                            statusFilter = '';
                            resetEpoch++;
                          }),
                          child: const Text('重置筛选'),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final it = filtered[idx];
                        final preview = [it.summary, it.highlights].firstWhere(
                          (s) => s.trim().isNotEmpty,
                          orElse: () => '点击查看本周填报详情',
                        );
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            final d = DateTime.tryParse(it.periodStart);
                            Navigator.of(ctx).pop();
                            if (d != null) {
                              setState(() {
                                _tabIdx = 0;
                                _periodType = 'week';
                                _anchor = d;
                              });
                              unawaited(_load());
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: border, width: 0.8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${it.periodStart} ~ ${it.periodEnd}',
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.text,
                                          ),
                                        ),
                                      ),
                                    ),
                                    _buildHistoryStatusPill(it.status),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ImVisualTokens.accentSoftSurface(
                                          context,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        it.sector.isEmpty ? '未分板块' : it.sector,
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: ImVisualTokens.accentText(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '关联 ${it.itemCount} 项',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 11.5,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text3,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  preview,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 12.2,
                                    height: 1.45,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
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
          );
        },
      ),
    );
  }

  Future<void> _openHybridHistorySheet() async {
    List<WeeklyHybridHistoryItemModel> items = const [];
    String? err;
    try {
      items = await _api.fetchHybridHistory(sector: _sectorFilter);
    } catch (e) {
      err = friendlyErrorText(e, fallback: '加载历史周报/月报/季报失败');
    }
    if (!mounted) return;
    var query = '';
    var periodFilter = '';
    var resetEpoch = 0;
    await _showUnifiedReportModal(
      builder: (ctx, isDialog) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = query.trim().toLowerCase();
          final filtered = items.where((it) {
            if (periodFilter.isNotEmpty && it.periodType != periodFilter) {
              return false;
            }
            if (q.isNotEmpty) {
              final hay =
                  '${it.label} ${it.sector} ${it.summaryText} ${it.periodStart}'
                      .toLowerCase();
              if (!hay.contains(q)) return false;
            }
            return true;
          }).toList(growable: false);

          final border = ImVisualTokens.hairlineBorder(context);
          final cardBg = ImVisualTokens.cardSurface(context);

          return _buildHistoryModalShell(
            ctx: ctx,
            isDialog: isDialog,
            icon: Icons.auto_stories_rounded,
            title: '历史周报 / 月报 / 季报归档',
            subtitle: '共 ${items.length} 期 AI 混合汇总归档 · 点击直达该期双树面板',
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err == null && items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildUnifiedSearchField(
                          fieldKey: ValueKey('hyb_hist_search_$resetEpoch'),
                          hint: '按周期、板块或摘要内容搜索...',
                          value: query,
                          onChanged: (v) => setModalState(() => query = v),
                          onClear: () => setModalState(() {
                            query = '';
                            resetEpoch++;
                          }),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final opt in const <(String, String)>[
                                ('', '全部周期'),
                                ('week', '周报'),
                                ('month', '月报'),
                                ('quarter', '季报'),
                              ]) ...[
                                _buildUnifiedFilterPill(
                                  label: opt.$2,
                                  selected: periodFilter == opt.$1,
                                  onTap: () => setModalState(
                                    () => periodFilter = opt.$1,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 32,
                    ),
                    child: Center(
                      child: Text(
                        err,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ),
                  )
                else if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_stories_outlined,
                          size: 36,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '暂无历史汇总归档',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '没有符合筛选条件的历史归档',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => setModalState(() {
                            query = '';
                            periodFilter = '';
                            resetEpoch++;
                          }),
                          child: const Text('重置筛选'),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final it = filtered[idx];
                        final pTag = it.periodType == 'month'
                            ? '月报'
                            : (it.periodType == 'quarter' ? '季报' : '周报');
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            final d = DateTime.tryParse(it.periodStart);
                            Navigator.of(ctx).pop();
                            if (d != null) {
                              setState(() {
                                _tabIdx = 1;
                                _hybridMode = true;
                                _periodType = it.periodType;
                                _anchor = d;
                                _sectorFilter = it.sector;
                              });
                              unawaited(_load());
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: border, width: 0.8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ImVisualTokens.accentSoftSurface(
                                          context,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        pTag,
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: ImVisualTokens.accentText(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        '${it.label}${it.sector.isEmpty ? ' · 全公司' : ' · ${it.sector}'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.text,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _buildHistoryStatusPill(it.status),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.folder_special_outlined,
                                      size: 13.5,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '重点项目 ${it.projectCount} 个',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text2,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ],
                                ),
                                if (it.summaryText.trim().isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    it.summaryText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: DunesTypography.sans(
                                      context: context,
                                      fontSize: 12.2,
                                      height: 1.45,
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
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openReviewedHistoryDetail(
    WeeklyReviewedHistoryItemModel it,
  ) async {
    final border = ImVisualTokens.hairlineBorder(context);
    final cardBg = ImVisualTokens.cardSurface(context);
    await _showUnifiedReportModal(
      builder: (ctx, isDialog) => _buildHistoryModalShell(
        ctx: ctx,
        isDialog: isDialog,
        icon: Icons.fact_check_outlined,
        title:
            '${it.authorName.isEmpty ? '成员' : it.authorName} · ${it.sector.isEmpty ? '未分板块' : it.sector}',
        subtitle: '周期 ${it.periodStart} ~ ${it.periodEnd}',
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _buildHistoryStatusPill(it.action),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '复核时间：${it.reviewedAt}',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ),
                ],
              ),
              if (it.comment.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: ImVisualTokens.accent(
                        context,
                      ).withValues(alpha: 0.25),
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '我的复核意见',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: ImVisualTokens.accentText(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        it.comment.trim(),
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 13,
                          height: 1.5,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: border, width: 0.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '周报摘要内容',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      it.summary.trim().isEmpty
                          ? '该期未填写总结正文'
                          : it.summary.trim(),
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 13,
                        height: 1.6,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _historyStatusLabel(String status) => switch (status.toUpperCase()) {
    'APPROVED' => '已通过',
    'PUBLISHED' => '已发布',
    'CONFIRMED' => '已确认',
    'SECTOR_REVIEWED' => '部门已复核',
    'ESCALATED' => '已上报',
    'SUBMITTED' => '已提交',
    'RETURNED' => '已退回',
    _ => '草稿',
  };

  Widget _buildPendingReviewBody() {
    final dark = ImVisualTokens.isDark(context);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentText = ImVisualTokens.accentText(context);
    final slotBg = dark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFE7E2F3);
    final activeBg = ImVisualTokens.cardSurface(context);

    Widget modeTab(String label, bool active, VoidCallback onTap) {
      return Expanded(
        child: ImTapScale(
          onTap: () {
            if (active) return;
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(9),
          pressedScale: 0.97,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            decoration: BoxDecoration(
              color: active ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: active ? ImVisualTokens.softCardShadow(context) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: DunesTypography.sans(
                context: context,
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active
                    ? accentText
                    : DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: slotBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        modeTab(
                          '待我复核 (${_pendingReviews.length})',
                          !_reviewHistoryMode,
                          () => setState(() => _reviewHistoryMode = false),
                        ),
                        modeTab(
                          _reviewedHistory.isEmpty
                              ? '历史已复核'
                              : '历史已复核 (${_reviewedHistory.length})',
                          _reviewHistoryMode,
                          () {
                            setState(() => _reviewHistoryMode = true);
                            unawaited(_loadReviewedHistory());
                          },
                        ),
                      ],
                    ),
                  ),
                  if (_reviewHistoryMode) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildUnifiedSearchField(
                            fieldKey: ValueKey(
                              'rev_hist_search_$_reviewHistorySearchResetEpoch',
                            ),
                            hint: '按成员姓名、板块、摘要或审批意见搜索...',
                            value: _reviewHistoryQuery,
                            onChanged: (v) =>
                                setState(() => _reviewHistoryQuery = v),
                            onClear: () => setState(() {
                              _reviewHistoryQuery = '';
                              _reviewHistorySearchResetEpoch++;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (final opt in const <(String, String)>[
                          ('', '全部'),
                          ('APPROVED', '已通过'),
                          ('RETURNED', '已退回'),
                        ]) ...[
                          _buildUnifiedFilterPill(
                            label: opt.$2,
                            selected: _reviewHistoryActionFilter == opt.$1,
                            onTap: () => setState(
                              () => _reviewHistoryActionFilter = opt.$1,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _reviewHistoryMode
              ? _buildReviewedHistoryList()
              : _buildPendingOnlyBody(accent),
        ),
      ],
    );
  }

  Widget _buildReviewedHistoryList() {
    if (_loadingReviewedHistory) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_reviewedHistory.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.fact_check_outlined,
              size: 38,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(height: 8),
            Text(
              '暂无历史复核记录',
              style: DunesTypography.sans(
                context: context,
                fontSize: 13.5,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
          ],
        ),
      );
    }
    final q = _reviewHistoryQuery.trim().toLowerCase();
    final filtered = _reviewedHistory.where((it) {
      if (_reviewHistoryActionFilter.isNotEmpty &&
          it.action.toUpperCase() != _reviewHistoryActionFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${it.authorName} ${it.sector} ${it.comment} ${it.summary} ${it.periodStart}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList(growable: false);

    if (filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '没有符合筛选条件的复核记录',
              style: DunesTypography.sans(
                context: context,
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() {
                _reviewHistoryQuery = '';
                _reviewHistoryActionFilter = '';
                _reviewHistorySearchResetEpoch++;
              }),
              child: const Text('重置筛选'),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final it = filtered[idx];
        final name = it.authorName.isEmpty ? '成员' : it.authorName;
        final initial = name.characters.first;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => unawaited(_openReviewedHistoryDetail(it)),
              child: _card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: ImVisualTokens.accentSoftSurface(context),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: ImVisualTokens.accentText(context),
                            ),
                          ),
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
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ImVisualTokens.accentSoftSurface(
                                        context,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      it.sector.isEmpty ? '未分板块' : it.sector,
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: ImVisualTokens.accentText(
                                          context,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '周期 ${it.periodStart} ~ ${it.periodEnd} · 审批于 ${it.reviewedAt}',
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
                        const SizedBox(width: 8),
                        _buildHistoryStatusPill(it.action),
                      ],
                    ),
                    if (it.comment.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: ImVisualTokens.accentSoftSurface(context),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          '我的意见：${it.comment.trim()}',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 12.2,
                            fontWeight: FontWeight.w500,
                            color: ImVisualTokens.accentText(context),
                          ),
                        ),
                      ),
                    ],
                    if (it.summary.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        it.summary.trim(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12.5,
                          height: 1.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '查看完整详情',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: ImVisualTokens.accentText(context),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: ImVisualTokens.accentText(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPendingOnlyBody(Color accent) {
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
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final rep in _pendingReviews)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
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
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: _reviewing
                                        ? null
                                        : () => _handleReviewAction(
                                            rep,
                                            action: 'returned',
                                          ),
                                    style: OutlinedButton.styleFrom(
                                      shape: const StadiumBorder(),
                                    ),
                                    child: const Text('退回修改'),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    onPressed: _reviewing
                                        ? null
                                        : () => _handleReviewAction(
                                            rep,
                                            action: 'escalated',
                                          ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: accent,
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('通过并上报'),
                                  ),
                                ],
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

  Future<void> _openProposalDetail(
    int proposalId, {
    String proposalKind = '',
  }) async {
    if (proposalId <= 0) return;
    if (proposalKind.trim().toLowerCase() == 'funding') {
      await showFundingProposalOverlay(
        context: context,
        session: widget.session,
        proposalId: proposalId,
      );
    } else {
      await showProposalIntakeOverlay(
        context: context,
        session: widget.session,
        proposalId: proposalId,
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
    final proposalId = it.proposalId;
    final canOpenTask = taskId != null && taskId > 0;
    final canOpenProposal = proposalId != null && proposalId > 0;
    final pct = it.selfEvalProgress.clamp(0, 100);
    final progColor = pct >= 100 ? green : accent;
    final evalComment = it.latestEvalComment.trim();
    final reviewComment = it.reviewComment.trim();

    Widget actionPill({
      required String label,
      required VoidCallback onTap,
      bool isTeal = false,
    }) {
      final fg = isTeal ? green : accent;
      final bg = isTeal
          ? green.withValues(alpha: 0.12)
          : DunesColors.resolve(
              context,
              const Color(0xFFE7E1FB),
              role: DunesColorRole.surface,
            );
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 14, color: fg),
            ],
          ),
        ),
      );
    }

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
          onTap: canOpenTask
              ? () => unawaited(_openTaskDetail(taskId))
              : (canOpenProposal
                    ? () => unawaited(
                        _openProposalDetail(
                          proposalId,
                          proposalKind: it.proposalKind,
                        ),
                      )
                    : null),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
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
                              if (it.reportStatus == 'submitted') ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFFDE8800,
                                    ).withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    '待主管复核',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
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
                          if (it.businessOutcome.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              it.businessOutcome,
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
                                Flexible(
                                  child: Text(
                                    it.techProductL1,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: DunesTypography.sans(
                                      context: context,
                                      fontSize: 10.5,
                                      color: accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (canOpenTask || canOpenProposal) ...[
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (canOpenProposal)
                            actionPill(
                              label: '查看提案',
                              isTeal: true,
                              onTap: () => unawaited(
                                _openProposalDetail(
                                  proposalId,
                                  proposalKind: it.proposalKind,
                                ),
                              ),
                            ),
                          if (canOpenProposal && canOpenTask)
                            const SizedBox(height: 5),
                          if (canOpenTask)
                            actionPill(
                              label: '进度与评价',
                              onTap: () => unawaited(_openTaskDetail(taskId)),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
                if (evalComment.isNotEmpty || reviewComment.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFFF2EFFA),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (evalComment.isNotEmpty)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 12.5,
                                color: accent,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  it.latestEvalLevel.trim().isNotEmpty
                                      ? '任务评价（${it.latestEvalLevel.trim()}）：$evalComment'
                                      : '任务评论：$evalComment',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11,
                                    height: 1.38,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        if (evalComment.isNotEmpty && reviewComment.isNotEmpty)
                          const SizedBox(height: 4),
                        if (reviewComment.isNotEmpty)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.verified_outlined,
                                size: 12.5,
                                color: Color(0xFFDE8800),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '复核评语：$reviewComment',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 11,
                                    height: 1.38,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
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
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: ImVisualTokens.hairlineBorder(context),
          width: 0.75,
        ),
        boxShadow: ImVisualTokens.softCardShadow(context),
      ),
      child: child,
    );
  }
}

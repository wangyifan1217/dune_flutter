import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../compute_monitor/compute_monitor_page.dart';
import '../auth/auth_session.dart';
import '../qianji/qianji_chat_panel.dart' show QianjiChatScopeGroup;
import '../shell/dunes_main_tab_bar.dart';
import 'dunes_qianji_mcp_engine.dart';
import 'turtle_bridge.dart';
import 'turtle_entry_card.dart';
import 'turtle_inline_chat_sheet.dart';

/// 挂在「饕」一级主入口的 Turtle 快捷提问首页：
/// - 解决“员工找不到/不知道怎么用 Turtle”的问题
/// - 顶部保留「进入完整工作区」与「工具卡片页」切换，原有督查/资金/机器人/数字员工卡片 100% 保留
class TurtleQuickHubPanel extends StatefulWidget {
  const TurtleQuickHubPanel({
    super.key,
    required this.session,
    required this.onSwitchLegacy,
    this.scopeGroups = const <QianjiChatScopeGroup>[],
  });

  final AuthSession session;
  final VoidCallback onSwitchLegacy;
  final List<QianjiChatScopeGroup> scopeGroups;

  @override
  State<TurtleQuickHubPanel> createState() => _TurtleQuickHubPanelState();
}

class _TurtleQuickHubPanelState extends State<TurtleQuickHubPanel> {
  final TextEditingController _inputCtrl = TextEditingController();
  late final DunesQianjiMcpEngine _prefetchEngine = DunesQianjiMcpEngine(
    originalSession: widget.session,
  );
  bool _inInlineChat = false;
  bool _prefetching = false;
  int _chatEpoch = 0;
  String? _initialChatPrompt;
  String? _initialChatTitle;

  @override
  void dispose() {
    _prefetchEngine.close();
    _inputCtrl.dispose();
    super.dispose();
  }

  void _openInlineChat({required String title, required String prompt}) {
    setState(() {
      _inInlineChat = true;
      _chatEpoch++;
      _initialChatPrompt = prompt;
      _initialChatTitle = title;
    });
  }

  void _submitCustomPrompt() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _openInlineChat(title: text, prompt: text);
  }

  Future<void> _launchPreset({
    required String title,
    required String prompt,
    List<String> prefetchModules = const <String>[],
  }) async {
    if (_prefetching) return;
    if (prefetchModules.isEmpty) {
      _openInlineChat(title: title, prompt: prompt);
      return;
    }
    setState(() => _prefetching = true);
    var enriched = prompt;
    try {
      final fetched = await Future.wait<({String module, String data})>(
        prefetchModules.map((m) async {
          final text = await _prefetchEngine
              .fetchModuleSummary(
                m,
                args: m == 'work_profile' ? const {'scope': 'mine'} : const {},
              )
              .timeout(const Duration(seconds: 4));
          return (module: m, data: text);
        }),
      );
      final valid = fetched
          .where(
            (e) =>
                e.data.isNotEmpty &&
                !e.data.startsWith('查询失败') &&
                !e.data.startsWith('当前账号无权'),
          )
          .toList(growable: false);
      if (valid.isNotEmpty) {
        final buf = StringBuffer()
          ..writeln(prompt)
          ..writeln('\n【已并行预取的最新沙丘实时数据（请直接基于以下数据输出分析，无需重复调用相同查询工具）】');
        for (final item in valid) {
          buf
            ..writeln('\n### 模块：${item.module}')
            ..writeln(item.data);
        }
        enriched = buf.toString();
      }
    } catch (_) {
      // 预取超时或异常时平滑回退到常规工具调用
    } finally {
      if (mounted) {
        setState(() => _prefetching = false);
      }
    }
    if (!mounted) return;
    _openInlineChat(title: title, prompt: enriched);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121118) : const Color(0xFFF7F5FB);
    final surface = isDark ? const Color(0xFF1C1926) : Colors.white;
    final border = isDark ? const Color(0xFF2C273A) : const Color(0xFFEAE4F5);
    final ink = isDark ? const Color(0xFFF3F0FA) : const Color(0xFF1E192B);
    final muted = isDark ? const Color(0xFF9F98B2) : const Color(0xFF746E85);

    final greetingName = (widget.session.displayName ?? '').trim();
    final greeting = greetingName.isEmpty
        ? '今天想让 Turtle 帮你做什么？'
        : '$greetingName，今天想让 Turtle 帮你做什么？';

    final cards = <({
      IconData icon,
      Color color,
      String title,
      String subtitle,
      VoidCallback onTap,
    })>[
      (
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFF7B5CD8),
        title: '资金流向与月结分析',
        subtitle: '查询资金流入流出 KPI、趋势与本月月结要点',
        onTap: () => unawaited(
          _launchPreset(
            title: '资金流向与月结分析',
            prefetchModules: const ['cash_flow', 'monthly_bill'],
            prompt:
                '请调用 dunes_qianji_query(module="cash_flow") 和 dunes_qianji_query(module="monthly_bill")，帮我汇总近期资金流向（核心 KPI、主要流入流出）与本月月结账单概况，指出值得重点关注的资金异动或大额项。',
          ),
        ),
      ),
      (
        icon: Icons.swap_horiz_rounded,
        color: const Color(0xFF2F8F7E),
        title: '资金借调与差旅排查',
        subtitle: '梳理资金借调台账与近期差旅费用汇总',
        onTap: () => unawaited(
          _launchPreset(
            title: '资金借调与差旅排查',
            prefetchModules: const ['fund_secondments', 'travel_summary'],
            prompt:
                '请并行调用 dunes_qianji_query(module="fund_secondments") 和 dunes_qianji_query(module="travel_summary")，梳理当前资金借调主要记录及近期差旅支出汇总，标注需要跟进或核查的异常点。',
          ),
        ),
      ),
      (
        icon: Icons.badge_outlined,
        color: const Color(0xFF3B6E96),
        title: '工作情况与员工画像',
        subtitle: '查看工作画像指标与沙丘使用热力（默认本人）',
        onTap: () => unawaited(
          _launchPreset(
            title: '工作情况与员工画像',
            prefetchModules: const ['work_profile', 'app_usage'],
            prompt:
                '请调用 dunes_qianji_query(module="work_profile", scope="mine") 和 dunes_qianji_query(module="app_usage")，先帮我梳理我本人的工作情况/画像指标及沙丘活跃使用热力，给出效率与改进建议（如需看团队我再进一步指示）。',
          ),
        ),
      ),
      (
        icon: Icons.timer_outlined,
        color: const Color(0xFFDC2626),
        title: '提案时效与风控督导',
        subtitle: '排查超时提案、复核卡点与 SLA 评分表现',
        onTap: () => unawaited(
          _launchPreset(
            title: '提案时效与风控督导',
            prefetchModules: const ['proposal_sla'],
            prompt:
                '请调用 dunes_qianji_query(module="proposal_sla") 和 dunes_proposals_list，汇总当前提案时效（SLA）看板数据与可能超时的重点提案，列出最需要优先催办或复核的事项。',
          ),
        ),
      ),
      (
        icon: Icons.forum_outlined,
        color: const Color(0xFFD97706),
        title: '会话与知识库督导',
        subtitle: '统计各部门 AI/IM 会话活跃度与知识库沉淀',
        onTap: () => unawaited(
          _launchPreset(
            title: '会话与知识库督导',
            prefetchModules: const ['session_supervise', 'kb_supervise'],
            prompt:
                '请并行调用 dunes_qianji_query(module="session_supervise") 和 dunes_qianji_query(module="kb_supervise")，按部门汇总 AI/IM 会话督导与知识库沉淀统计，标出表现突出的部门及待提升方向。',
          ),
        ),
      ),
      (
        icon: Icons.manage_accounts_outlined,
        color: const Color(0xFF6D28D9),
        title: '研发账号消耗概览',
        subtitle: '查看各部门研发账号使用情况与额度消耗',
        onTap: () => unawaited(
          _launchPreset(
            title: '研发账号消耗概览',
            prefetchModules: const ['cursor_accounts'],
            prompt:
                '请调用 dunes_qianji_query(module="cursor_accounts")，按部门汇总研发账号的活跃人数与消耗统计，指出消耗偏高或异常波动的部门与优化建议。',
          ),
        ),
      ),
    ];

    final isCompact = MediaQuery.sizeOf(context).width < 520;
    final headerBg = isDark ? const Color(0xFF14131E) : const Color(0xFFFDFCFF);

    return Container(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部统一导航条（兼容 PC 宽屏与 App 窄屏）
            Container(
              height: 52,
              padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 16),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(bottom: BorderSide(color: border, width: 0.8)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF211C38) : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.34 : 0.16,
                        ),
                        width: 0.8,
                      ),
                      boxShadow: isDark
                          ? null
                          : <BoxShadow>[
                              BoxShadow(
                                color: DunesColors.brandPurple.withValues(
                                  alpha: 0.08,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: TurtleLogoMark(
                      width: 26,
                      height: 26,
                      variant: TurtleLogoVariant.inner,
                      rawOriginal: !isDark,
                      color: isDark ? Colors.white : const Color(0xFF111113),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '饕 · Turtle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isCompact ? 14.5 : 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: ink,
                            ),
                          ),
                        ),
                        if (!isCompact) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: DunesColors.brandPurple.withValues(
                                alpha: isDark ? 0.22 : 0.09,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '经营与督导分析',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.brandPurple,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.session.effectiveComputeMonitorAccess) ...[
                    Tooltip(
                      message: '实时算力监控',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () {
                          Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) =>
                                  ComputeMonitorPage(session: widget.session),
                            ),
                          );
                        },
                        child: Container(
                          height: 30,
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 8 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFFFF8A00)
                                    .withValues(alpha: 0.16)
                                : const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: const Color(0xFFFF8A00).withValues(
                                alpha: isDark ? 0.35 : 0.28,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  const Icon(
                                    Icons.bolt_rounded,
                                    size: 15,
                                    color: Color(0xFFEA580C),
                                  ),
                                  Positioned(
                                    right: -2,
                                    top: -1,
                                    child: Container(
                                      width: 5.5,
                                      height: 5.5,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF10B981),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (!isCompact) ...[
                                const SizedBox(width: 4),
                                const Text(
                                  '算力监控',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFEA580C),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (_inInlineChat)
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => setState(() => _inInlineChat = false),
                      child: Container(
                        height: 30,
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 8 : 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF4F1FA),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: border, width: 0.7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back_rounded,
                              size: 14,
                              color: ink.withValues(alpha: 0.8),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isCompact ? '返回' : '返回首页',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: ink.withValues(alpha: 0.82),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: widget.onSwitchLegacy,
                      child: Container(
                        height: 30,
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 8 : 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF4F1FA),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: border, width: 0.7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grid_view_rounded,
                              size: 14,
                              color: ink.withValues(alpha: 0.8),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isCompact ? '卡片' : '工具卡片',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: ink.withValues(alpha: 0.82),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () {
                      TurtleBridge.instance.openFullWorkspace(context);
                    },
                    child: Container(
                      height: 30,
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 9 : 11,
                      ),
                      decoration: BoxDecoration(
                        color: kTurtleBridgePurple.withValues(
                          alpha: isDark ? 0.24 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: kTurtleBridgePurple.withValues(
                            alpha: isDark ? 0.36 : 0.20,
                          ),
                          width: 0.8,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        isCompact ? '工作区' : '完整工作区',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: kTurtleBridgePurple,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
                  final chatBottomClearance = keyboard > 0
                      ? 0.0
                      : dunesAppBottomNavVisualExtent(context) +
                            MeetingRecordingChromeInset.of(context);
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: _inInlineChat
                        ? Padding(
                            key: ValueKey<String>('qianji_chat_$_chatEpoch'),
                            padding: EdgeInsets.only(
                              bottom: chatBottomClearance > 0
                                  ? chatBottomClearance + 8
                                  : 0,
                            ),
                            child: MediaQuery.removePadding(
                              context: context,
                              removeBottom: chatBottomClearance > 0,
                              child: TurtleInlineChatView(
                                session: widget.session,
                                source: 'qianji',
                                contextKey: 'qianji_hub',
                                autoSendInitialPrompt: true,
                                initialPrompt: _initialChatPrompt,
                                initialDisplayTitle: _initialChatTitle,
                              ),
                            ),
                          )
                        : Center(
                            key: const ValueKey<String>('qianji_home'),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 820),
                              child: ListView(
                                padding: EdgeInsets.fromLTRB(
                                  isCompact ? 14 : 18,
                                  isCompact ? 18 : 24,
                                  isCompact ? 14 : 18,
                                  dunesAppBottomNavContentPadding(
                                    context,
                                    fallback: 36,
                                  ),
                                ),
                            children: [
                              // 问候标题
                              Text(
                                greeting,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: isCompact ? 18 : 20,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  letterSpacing: -0.25,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '已接入资金流向、月结、资金借调、差旅、员工画像、使用热力、提案时效、督导与研发账号',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: muted,
                                ),
                              ),
                      const SizedBox(height: 18),
                      // 快捷提问输入框
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: kTurtleBridgePurple.withValues(
                              alpha: isDark ? 0.42 : 0.25,
                            ),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: kTurtleBridgePurple.withValues(
                                alpha: isDark ? 0.12 : 0.06,
                              ),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _inputCtrl,
                                minLines: 1,
                                maxLines: 4,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _submitCustomPrompt(),
                                style: TextStyle(fontSize: 14, color: ink),
                                decoration: InputDecoration(
                                  hintText: '直接提问，如：查一下本月资金流向、近期差旅汇总或提案时效…',
                                  hintStyle: TextStyle(
                                    fontSize: 13.5,
                                    color: muted.withValues(alpha: 0.72),
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: kTurtleBridgePurple,
                                minimumSize: const Size(40, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              onPressed: _submitCustomPrompt,
                              child: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: kTurtleBridgePurple,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '常用快捷指令（点一下直接开始）',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 640 ? 3 : 2;
                          final rowCount = (cards.length / cols).ceil();
                          return Column(
                            children: [
                              for (var r = 0; r < rowCount; r++) ...[
                                if (r > 0) const SizedBox(height: 10),
                                IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var c = 0; c < cols; c++) ...[
                                        if (c > 0) const SizedBox(width: 10),
                                        Expanded(
                                          child: r * cols + c < cards.length
                                              ? Builder(
                                                  builder: (_) {
                                                    final card =
                                                        cards[r * cols + c];
                                                    return InkWell(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            14,
                                                          ),
                                                      onTap: card.onTap,
                                                      child: Container(
                                                        constraints:
                                                            const BoxConstraints(
                                                              minHeight: 112,
                                                            ),
                                                        padding:
                                                            const EdgeInsets.all(
                                                              13,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: surface,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                14,
                                                              ),
                                                          border: Border.all(
                                                            color: isDark
                                                                ? border
                                                                : const Color(
                                                                    0xFFE8E2F6,
                                                                  ),
                                                            width: 0.9,
                                                          ),
                                                          boxShadow: isDark
                                                              ? null
                                                              : <BoxShadow>[
                                                                  BoxShadow(
                                                                    color: const Color(
                                                                      0xFF2B1B5E,
                                                                    ).withValues(
                                                                      alpha:
                                                                          0.035,
                                                                    ),
                                                                    blurRadius:
                                                                        10,
                                                                    offset:
                                                                        const Offset(
                                                                          0,
                                                                          2,
                                                                        ),
                                                                  ),
                                                                ],
                                                        ),
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            Container(
                                                              width: 30,
                                                              height: 30,
                                                              decoration: BoxDecoration(
                                                                color: card
                                                                    .color
                                                                    .withValues(
                                                                      alpha:
                                                                          0.12,
                                                                    ),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      9,
                                                                    ),
                                                              ),
                                                              child: Icon(
                                                                card.icon,
                                                                size: 16,
                                                                color:
                                                                    card.color,
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              height: 10,
                                                            ),
                                                            Text(
                                                              card.title,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 13.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: ink,
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                              height: 4,
                                                            ),
                                                            Text(
                                                              card.subtitle,
                                                              maxLines: 2,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 11.5,
                                                                height: 1.38,
                                                                color: muted,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      if (widget.scopeGroups.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            const Icon(
                              Icons.apps_rounded,
                              size: 14,
                              color: kTurtleBridgePurple,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '饕子模块直达（支持在上方直接提问查询）',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final group in widget.scopeGroups) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.title,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: muted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final scope in group.scopes)
                                      ActionChip(
                                        label: Text(
                                          scope.label,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: ink,
                                          ),
                                        ),
                                        backgroundColor: surface,
                                        side: BorderSide(color: border),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        onPressed: scope.onOpen,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ],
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
  }
}

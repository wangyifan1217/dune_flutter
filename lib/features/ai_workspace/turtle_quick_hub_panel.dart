import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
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
  });

  final AuthSession session;
  final VoidCallback onSwitchLegacy;

  @override
  State<TurtleQuickHubPanel> createState() => _TurtleQuickHubPanelState();
}

class _TurtleQuickHubPanelState extends State<TurtleQuickHubPanel> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _inInlineChat = false;
  int _chatEpoch = 0;
  String? _initialChatPrompt;
  String? _initialChatTitle;

  @override
  void dispose() {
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

  void _launchPreset({
    required String title,
    required String prompt,
  }) {
    _openInlineChat(title: title, prompt: prompt);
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
        icon: Icons.bolt_rounded,
        color: const Color(0xFF7045B2),
        title: '过一遍待办审批',
        subtitle: '按金额与紧急度排序，快速划重点',
        onTap: () => _launchPreset(
          title: '待办审批速览',
          prompt:
              '请调用 dunes_todos_list 帮我梳理当前所有待办审批，按紧急程度排序并标出需要重点关注的金额或事项，附带 dunes://screen/B1 跳转链接。',
        ),
      ),
      (
        icon: Icons.edit_note_rounded,
        color: const Color(0xFF2563EB),
        title: '按本周任务拟周报',
        subtitle: '自动汇总千机任务与会议纪要成稿',
        onTap: () => _launchPreset(
          title: '拟本周周报草稿',
          prompt:
              '请并行调用 dunes_tasks_list(scope="mine") 和 dunes_meetings_list，结合我本周的任务与会议，帮我按「本周完成 / 推进中 / 风险阻塞 / 下周计划」草拟一份可直接提交的周报。',
        ),
      ),
      (
        icon: Icons.radar_rounded,
        color: const Color(0xFFDC2626),
        title: '今日管理雷达',
        subtitle: '扫清超时提案、逾期任务与未落地会议',
        onTap: () => _launchPreset(
          title: '今日管理雷达',
          prompt:
              '请帮我生成今天的【沙丘管理雷达简报】：\n'
              '1. 调用 dunes_todos_list 列出我当前最紧急的待办审批；\n'
              '2. 调用 dunes_proposals_list 排查近期处于复核/审批中或可能超时的提案；\n'
              '3. 调用 dunes_tasks_list(scope="team") 排查逾期或高优先级未完成千机任务；\n'
              '4. 调用 dunes_meetings_list 查看最近 2 场会议是否有未建任务落地的行动项。\n'
              '最后给出「今天最值得先处理的 3 件事」，附带可点击的 dunes:// 跳转链接。',
        ),
      ),
      (
        icon: Icons.forum_rounded,
        color: const Color(0xFFD97706),
        title: '帮我把方案聊透',
        subtitle: '逐条追问风险与边界，输出落地清单',
        onTap: () => _launchPreset(
          title: '方案深度追问',
          prompt:
              '请使用深度追问与方案压力测试模式（读取 grill-me 技能），先问我准备讨论什么想法、需求或业务方案，然后每次只聚焦 1 个最关键的决策点追问我并给出推荐选项，直到形成可落地的共识决策清单。',
        ),
      ),
      (
        icon: Icons.mic_none_rounded,
        color: const Color(0xFF0F766E),
        title: '会议纪要拆任务',
        subtitle: '提炼行动项并批量建千机任务',
        onTap: () => _launchPreset(
          title: '会议纪要拆任务',
          prompt:
              '请先调用 dunes_meetings_list 列出我最近的 5 场会议纪要，并帮我找出最近一场有明确行动项的会议，读取详情后调用 dunes_task_batch_create_draft 生成可勾选的批量建千机任务清单。',
        ),
      ),
      (
        icon: Icons.assignment_outlined,
        color: const Color(0xFF7C3AED),
        title: '提案风控与对标',
        subtitle: '查提案进度、成本毛利与历史案例',
        onTap: () => _launchPreset(
          title: '提案风控与对标',
          prompt:
              '请调用 dunes_proposals_list 列出我近期相关的提案及状态，标出正在复核、审批中或可能超时的重点提案；我选中其中某条后，再结合沙丘知识库历史案例帮我做成本毛利与风险对标。',
        ),
      ),
    ];

    return Container(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部极简导航条
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              decoration: BoxDecoration(
                color: surface,
                border: Border(bottom: BorderSide(color: border, width: 0.8)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF241E3A) : Colors.white,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.35 : 0.16,
                        ),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: TurtleLogoMark(
                      width: 24,
                      height: 24,
                      variant: TurtleLogoVariant.inner,
                      rawOriginal: !isDark,
                      color: isDark ? Colors.white : const Color(0xFF111113),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Turtle 智能助手',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const Spacer(),
                  if (_inInlineChat)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: muted,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => setState(() => _inInlineChat = false),
                      icon: const Icon(Icons.arrow_back_rounded, size: 15),
                      label: const Text(
                        '快捷指令',
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  else
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: muted,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: widget.onSwitchLegacy,
                      icon: const Icon(Icons.grid_view_rounded, size: 15),
                      label: const Text(
                        '工具卡片',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  const SizedBox(width: 4),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: kTurtleBridgePurple.withValues(
                        alpha: isDark ? 0.26 : 0.12,
                      ),
                      foregroundColor: kTurtleBridgePurple,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 30),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      TurtleBridge.instance.openFullWorkspace(context);
                    },
                    child: const Text(
                      '完整工作区',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _inInlineChat
                  ? TurtleInlineChatView(
                      key: ValueKey<int>(_chatEpoch),
                      session: widget.session,
                      initialPrompt: _initialChatPrompt,
                      initialDisplayTitle: _initialChatTitle,
                    )
                  : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 36),
                    children: [
                      // 问候标题
                      Text(
                        greeting,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '已打通沙丘待办审批、千机任务、会议纪要、提案、微盘与知识库',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: muted),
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
                                  hintText: '直接输入问题，如：帮我查一下最近待办审批或某份提案…',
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
                          final itemWidth =
                              (constraints.maxWidth - (cols - 1) * 10) / cols;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final card in cards)
                                SizedBox(
                                  width: itemWidth,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: card.onTap,
                                    child: Container(
                                      padding: const EdgeInsets.all(13),
                                      decoration: BoxDecoration(
                                        color: surface,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: border),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 30,
                                            height: 30,
                                            decoration: BoxDecoration(
                                              color: card.color.withValues(
                                                alpha: 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Icon(
                                              card.icon,
                                              size: 16,
                                              color: card.color,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            card.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: ink,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            card.subtitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              height: 1.35,
                                              color: muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

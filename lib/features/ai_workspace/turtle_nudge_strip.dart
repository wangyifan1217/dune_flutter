import 'dart:ui';

import 'package:flutter/material.dart';

import '../auth/auth_session_coordinator.dart';
import 'turtle_bridge.dart';

/// 38px 极简克制单行轻引导条（App / PC 自适应）。
/// 严格校验 `session.effectiveTurtleAccess && !session.isExternalUser`：
/// 未开通 Turtle 权限的账号绝对不可见。
class TurtleNudgeStrip extends StatefulWidget {
  const TurtleNudgeStrip({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.margin = const EdgeInsets.fromLTRB(12, 6, 12, 4),
    this.onDismiss,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onDismiss;

  @override
  State<TurtleNudgeStrip> createState() => _TurtleNudgeStripState();
}

class _TurtleNudgeStripState extends State<TurtleNudgeStrip> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (!kEnableTurtleQuickAsk || _dismissed) return const SizedBox.shrink();
    final session = AuthSessionCoordinator.instance.session;
    if (session == null ||
        session.isExternalUser ||
        !session.effectiveTurtleAccess) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF231E33) : const Color(0xFFF6F2FC);
    final border = isDark
        ? kTurtleBridgePurple.withValues(alpha: 0.36)
        : kTurtleBridgePurple.withValues(alpha: 0.18);
    final textColor = isDark
        ? const Color(0xFFE7DFF5)
        : const Color(0xFF3E2A63);

    return Padding(
      padding: widget.margin,
      child: Container(
        height: 38,
        padding: const EdgeInsets.only(left: 10, right: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: border, width: 0.8),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.auto_awesome_rounded,
              size: 14,
              color: kTurtleBridgePurple,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                widget.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                setState(() => _dismissed = true);
                widget.onAction();
              },
              child: Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: kTurtleBridgePurple,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.actionLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() => _dismissed = true);
                widget.onDismiss?.call();
              },
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: textColor.withValues(alpha: 0.48),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 34px 极简横向胶囊建议条：用于工作台顶部与 Turtle 顶部，消除「不知道问什么」的空白页门槛。
/// 严格校验 `session.effectiveTurtleAccess && !session.isExternalUser`。
class TurtleQuickPromptStrip extends StatelessWidget {
  const TurtleQuickPromptStrip({
    super.key,
    this.prefix = 'Turtle 帮我',
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.showDismiss = false,
    this.onDismiss,
  });

  final String prefix;
  final EdgeInsetsGeometry padding;
  final bool showDismiss;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    if (!kEnableTurtlePromptStrip) return const SizedBox.shrink();
    final session = AuthSessionCoordinator.instance.session;
    if (session == null ||
        session.isExternalUser ||
        !session.effectiveTurtleAccess) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = isDark ? const Color(0xFF231F31) : Colors.white;
    final chipBorder = isDark
        ? kTurtleBridgePurple.withValues(alpha: 0.34)
        : const Color(0xFFE7DFF5);
    final isLateWeek = DateTime.now().weekday >= DateTime.thursday;

    final items = <({IconData icon, String label, VoidCallback onTap})>[
      (
        icon: Icons.bolt_rounded,
        label: '过一遍待办审批',
        onTap: () => TurtleBridge.instance.ask(
          context,
          TurtleContextRequest(
            source: 'nudge',
            title: '待办审批速览',
            prompt:
                '请调用 dunes_todos_list 帮我梳理当前所有待办审批，按紧急程度排序并标出需要重点关注的金额或事项，附带 dunes://screen/B1 跳转链接。',
          ),
        ),
      ),
      if (isLateWeek)
        (
          icon: Icons.edit_note_rounded,
          label: '拟本周周报草稿',
          onTap: () => TurtleBridge.instance.ask(
            context,
            TurtleContextRequest(
              source: 'nudge',
              title: '本周周报草稿',
              prompt:
                  '请并行调用 dunes_tasks_list(scope="mine") 和 dunes_meetings_list，结合我本周的任务与会议，帮我按「本周完成 / 推进中 / 风险阻塞 / 下周计划」草拟一份可直接提交的周报。',
            ),
          ),
        ),
      (
        icon: Icons.task_alt_rounded,
        label: '梳理紧急任务',
        onTap: () => TurtleBridge.instance.ask(
          context,
          TurtleContextRequest(
            source: 'nudge',
            title: '紧急任务梳理',
            prompt:
                '请调用 dunes_tasks_list(scope="mine") 帮我梳理目前最紧急或快到期的千机任务，给出今天的优先执行顺序建议。',
          ),
        ),
      ),
      (
        icon: Icons.forum_rounded,
        label: '帮我把方案聊透',
        onTap: () => TurtleBridge.instance.ask(
          context,
          TurtleContextRequest(
            source: 'nudge',
            title: '方案深度追问',
            prompt:
                '请使用深度追问与方案压力测试模式（读取 grill-me 技能），先问我准备讨论什么业务想法、需求或方案，然后每次聚焦 1 个关键决策点对我进行深度追问并给出推荐选项。',
          ),
        ),
      ),
      (
        icon: Icons.radar_rounded,
        label: '今日管理雷达',
        onTap: () => TurtleBridge.instance.triggerManagementRadar(context),
      ),
    ];

    return SizedBox(
      height: 34,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          scrollbars: false,
          dragDevices: const <PointerDeviceKind>{
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: padding,
          children: [
            if (prefix.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 13,
                      color: kTurtleBridgePurple,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      prefix,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: kTurtleBridgePurple.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: it.onTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: chipBorder, width: 0.9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(it.icon, size: 13, color: kTurtleBridgePurple),
                        const SizedBox(width: 4),
                        Text(
                          it.label,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (showDismiss && onDismiss != null)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.4),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

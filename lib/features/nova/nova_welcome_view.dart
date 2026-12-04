import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'nova_feedback_dialog.dart';
import 'nova_icon.dart';
import 'nova_personal_query.dart';

/// 小饕首屏快捷卡片的动作语义，避免资料类入口未选来源直接裸发导致识别跑偏。
enum NovaWelcomeAction {
  kbSearch,
  kbSummarize,
  meetingMinutes,
  tasks,
  lighthouse,
}

/// 小饕迎宾视图：拟人形象、反馈与投诉、沙丘业务推荐卡与现有能力入口。
class NovaAiPartnerWelcomeView extends StatefulWidget {
  const NovaAiPartnerWelcomeView({
    super.key,
    required this.onSelectPrompt,
    this.onSelectCapability,
    this.onSelectAction,
    this.onSubmitFeedback,
    this.name = '小饕',
    this.subtitle = '你在沙丘上的AI全能伙伴',
  });

  final ValueChanged<String> onSelectPrompt;
  final void Function(NovaPersonalCapability capability, String prompt)?
      onSelectCapability;
  final void Function(NovaWelcomeAction action, String prompt)? onSelectAction;
  final Future<void> Function(String kind, String content)? onSubmitFeedback;
  final String name;
  final String subtitle;

  @override
  State<NovaAiPartnerWelcomeView> createState() =>
      _NovaAiPartnerWelcomeViewState();
}

class _NovaAiPartnerWelcomeViewState extends State<NovaAiPartnerWelcomeView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceCtrl;

  static const List<_WelcomePromptItem> _prompts = [
    _WelcomePromptItem(
      title: '帮我在知识库里找相关资料',
      subtitle: '先选定知识库，再输入关键词精准检索',
      prompt: '帮我查一下这份资料里关于 ',
      badge: '选知识库',
      action: NovaWelcomeAction.kbSearch,
      icon: Icons.menu_book_rounded,
      iconColor: DunesColors.blue,
      iconBg: DunesColors.blueSoft,
    ),
    _WelcomePromptItem(
      title: '总结一下知识库里最近的文档',
      subtitle: '选定知识库后自动提炼核心要点',
      prompt: '总结一下选中知识库里的核心文档，提炼关键要点',
      badge: '选知识库',
      action: NovaWelcomeAction.kbSummarize,
      icon: Icons.auto_awesome_rounded,
      iconColor: DunesColors.brandPurple,
      iconBg: DunesColors.brandPurpleSoft,
    ),
    _WelcomePromptItem(
      title: '根据会议纪要列出要点',
      subtitle: '选定具体会议后，自动提炼决议与待办',
      prompt: '根据选中的会议纪要，帮我列出核心要点、决议和待办事项',
      badge: '选纪要',
      action: NovaWelcomeAction.meetingMinutes,
      icon: Icons.groups_2_rounded,
      iconColor: DunesColors.green,
      iconBg: DunesColors.greenSoft,
    ),
    _WelcomePromptItem(
      title: '管理我的任务',
      subtitle: '查看本人负责、协同、参与和创建的任务',
      prompt: '帮我看看和我相关的任务',
      badge: '直连任务',
      action: NovaWelcomeAction.tasks,
      capability: NovaPersonalCapability.tasks,
      icon: Icons.task_alt_rounded,
      iconColor: DunesColors.accent,
      iconBg: DunesColors.accentSoft,
    ),
    _WelcomePromptItem(
      title: '查询灯塔数据',
      subtitle: '直连查看今天的经营总览，只读实时',
      prompt: '今天灯塔整体怎么样？',
      badge: '直连灯塔',
      action: NovaWelcomeAction.lighthouse,
      capability: NovaPersonalCapability.lighthouse,
      icon: Icons.insights_rounded,
      iconColor: DunesColors.amber,
      iconBg: DunesColors.amberSoft,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _entranceCtrl.forward();
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    super.dispose();
  }

  Widget _buildStaggeredItem({
    required double start,
    required double end,
    required Widget child,
    double offsetY = 20.0,
  }) {
    final animation = CurvedAnimation(
      parent: _entranceCtrl,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final progress = animation.value;
        return Opacity(
          opacity: progress.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - progress) * offsetY),
            child: child,
          ),
        );
      },
    );
  }

  void _showFeedbackDialog() {
    final submit = widget.onSubmitFeedback;
    NovaFeedbackDialog.show(
      context,
      onSubmit: submit == null
          ? null
          : (kind, content) => submit(kind.name, content),
    );
  }

  void _handleItemTap(_WelcomePromptItem item) {
    if (widget.onSelectAction != null) {
      widget.onSelectAction!(item.action, item.prompt);
      return;
    }
    final capability = item.capability;
    if (capability != null && widget.onSelectCapability != null) {
      widget.onSelectCapability!(capability, item.prompt);
      return;
    }
    widget.onSelectPrompt(item.prompt);
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW > 680;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useGrid = constraints.maxWidth >= 560;
        const gap = 10.0;
        final contentMaxW = isWide ? 680.0 : double.infinity;
        final usableW = (constraints.maxWidth - (isWide ? 48 : 32)).clamp(
          260.0,
          contentMaxW,
        );
        final cardW = useGrid ? ((usableW - gap) / 2).floorToDouble() : usableW;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isWide ? 24 : 16,
            vertical: isWide ? 10 : 4,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxW),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 1. 紧凑精致头像 + 问候区，确保首屏一屏容纳全部 5 张卡片不被底部裁切
                  _buildStaggeredItem(
                    start: 0.00,
                    end: 0.42,
                    offsetY: 14.0,
                    child: Column(
                      children: [
                        SizedBox(
                          width: isWide ? 98 : 84,
                          height: isWide ? 98 : 84,
                          child: Center(
                            child: NovaBlinkingAvatar(size: isWide ? 82 : 72),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Hi，我是${widget.name}',
                          style: DunesTypography.sans(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                            letterSpacing: -0.45,
                            context: context,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            Text(
                              widget.subtitle,
                              textAlign: TextAlign.center,
                              style: DunesTypography.sans(
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                                context: context,
                              ),
                            ),
                            _FeedbackPillButton(onTap: _showFeedbackDialog),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 2. 推荐能力卡片组（宽屏 2 列 Bento 卡片，窄屏紧凑单列毛玻璃卡）
                  _buildStaggeredItem(
                    start: 0.18,
                    end: 0.80,
                    offsetY: 18.0,
                    child: useGrid
                        ? Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (var i = 0; i < _prompts.length; i++)
                                SizedBox(
                                  width: i == _prompts.length - 1 &&
                                          _prompts.length.isOdd
                                      ? usableW
                                      : cardW,
                                  child: _BentoPromptCard(
                                    item: _prompts[i],
                                    isDark: isDark,
                                    onTap: () => _handleItemTap(_prompts[i]),
                                  ),
                                ),
                            ],
                          )
                        : Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.045)
                                  : Colors.white.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFEAE5F7),
                                width: 0.9,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: isDark
                                      ? const Color(0x22000000)
                                      : const Color(0x0E583EA8),
                                  offset: const Offset(0, 6),
                                  blurRadius: 18,
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < _prompts.length; i++) ...[
                                  if (i > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 66),
                                      child: Divider(
                                        height: 0.6,
                                        thickness: 0.6,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.borderSoft,
                                          role: DunesColorRole.border,
                                        ),
                                      ),
                                    ),
                                  _PromptCard(
                                    item: _prompts[i],
                                    onTap: () => _handleItemTap(_prompts[i]),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 14),

                  _buildStaggeredItem(
                    start: 0.56,
                    end: 0.98,
                    offsetY: 12.0,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 6),
                      child: Text(
                        '内容由 AI 生成 · 资料类入口可先选知识库或会议再提问',
                        textAlign: TextAlign.center,
                        style: DunesTypography.sans(
                          fontSize: 11,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 快捷问答卡片项定义
class _WelcomePromptItem {
  const _WelcomePromptItem({
    required this.title,
    required this.subtitle,
    required this.prompt,
    required this.badge,
    required this.action,
    this.capability,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
  });

  final String title;
  final String subtitle;
  final String prompt;
  final String badge;
  final NovaWelcomeAction action;
  final NovaPersonalCapability? capability;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
}

class _FeedbackPillButton extends StatefulWidget {
  const _FeedbackPillButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_FeedbackPillButton> createState() => _FeedbackPillButtonState();
}

class _FeedbackPillButtonState extends State<_FeedbackPillButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.95 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                Colors.white,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  const Color(0xFFE5E5EA),
                  role: DunesColorRole.border,
                ),
                width: 0.8,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.edit_note_rounded,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  '反馈与投诉',
                  style: DunesTypography.sans(
                    color: DunesColors.resolve(context, DunesColors.text2),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 宽屏 Bento 卡片：带悬停紫韵高亮、语义角标与按压微动效。
class _BentoPromptCard extends StatefulWidget {
  const _BentoPromptCard({
    required this.item,
    required this.isDark,
    required this.onTap,
  });

  final _WelcomePromptItem item;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_BentoPromptCard> createState() => _BentoPromptCardState();
}

class _BentoPromptCardState extends State<_BentoPromptCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final iconColor = DunesColors.resolve(context, item.iconColor);
    final iconBg = DunesColors.resolve(
      context,
      item.iconBg,
      role: DunesColorRole.surface,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: widget.isDark
                ? Colors.white.withValues(alpha: _hovered ? 0.08 : 0.048)
                : Colors.white.withValues(alpha: _hovered ? 0.98 : 0.90),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hovered
                  ? iconColor.withValues(alpha: 0.42)
                  : widget.isDark
                  ? Colors.white.withValues(alpha: 0.09)
                  : const Color(0xFFEAE5F7),
              width: _hovered ? 1.1 : 0.85,
            ),
            boxShadow: [
              BoxShadow(
                color: _hovered
                    ? iconColor.withValues(alpha: widget.isDark ? 0.16 : 0.12)
                    : widget.isDark
                    ? const Color(0x20000000)
                    : const Color(0x0B583EA8),
                offset: Offset(0, _hovered ? 6 : 4),
                blurRadius: _hovered ? 18 : 12,
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTap();
              },
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              splashColor: iconColor.withValues(alpha: 0.07),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: iconBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(item.icon, size: 18, color: iconColor),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: iconColor.withValues(
                              alpha: widget.isDark ? 0.18 : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            item.badge,
                            style: DunesTypography.sans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: iconColor,
                              context: context,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                        letterSpacing: -0.2,
                        context: context,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 11.8,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: _hovered
                              ? iconColor
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PromptCard extends StatefulWidget {
  const _PromptCard({required this.item, required this.onTap});

  final _WelcomePromptItem item;
  final VoidCallback onTap;

  @override
  State<_PromptCard> createState() => _PromptCardState();
}

class _PromptCardState extends State<_PromptCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final iconColor = DunesColors.resolve(context, item.iconColor);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          splashColor: iconColor.withValues(alpha: 0.07),
          highlightColor: DunesColors.resolve(
            context,
            DunesColors.bgSoft,
            role: DunesColorRole.surface,
          ).withValues(alpha: 0.7),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      item.iconBg,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(item.icon, size: 19, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                                letterSpacing: -0.2,
                                context: context,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: iconColor.withValues(
                                alpha: isDark ? 0.18 : 0.10,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              item.badge,
                              style: DunesTypography.sans(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: iconColor,
                                context: context,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 小饕拟人形象：会话页和电话页固定 wink 静帧。
class NovaBlinkingAvatar extends StatelessWidget {
  const NovaBlinkingAvatar({super.key, this.size = 114});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.imSurface,
            role: DunesColorRole.border,
          ),
          width: 3.5,
        ),
        boxShadow: [
          BoxShadow(
            color: DunesColors.brandPurple.withValues(alpha: 0.16),
            blurRadius: 22,
            offset: const Offset(0, 8),
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipOval(
        child: NovaPersonAvatarImage(width: size, height: size, animate: true),
      ),
    );
  }
}

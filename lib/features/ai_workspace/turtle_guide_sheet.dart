import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../shell/dunes_toast.dart';
import 'turtle_entry_card.dart';

/// 弹出 Turtle 速查使用指南：宽屏以居中圆角弹窗展示，窄屏以底部抽屉展示。
Future<void> showTurtleGuideDialog(
  BuildContext context, {
  required bool hasLighthouseAccess,
}) {
  final callerTheme = Theme.of(context);
  final isDark = callerTheme.brightness == Brightness.dark;
  final isWide = MediaQuery.sizeOf(context).width >= 600;
  if (isWide) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.40 : 0.28),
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
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.84,
            ),
            child: _TurtleGuideSurface(
              hasLighthouseAccess: hasLighthouseAccess,
              isSheet: false,
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Theme(
      data: callerTheme,
      child: SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.88,
        child: _TurtleGuideSurface(
          hasLighthouseAccess: hasLighthouseAccess,
          isSheet: true,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

class _TurtleGuideSurface extends StatelessWidget {
  const _TurtleGuideSurface({
    required this.hasLighthouseAccess,
    required this.isSheet,
    required this.onClose,
  });

  final bool hasLighthouseAccess;
  final bool isSheet;
  final VoidCallback onClose;

  Future<void> _copyPrompt(BuildContext context, String prompt) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!context.mounted) return;
    HapticFeedback.selectionClick();
    showDunesToast(context, '已复制示例提问，直接粘贴发送即可');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF232033) : Colors.white;
    final cardBg = isDark ? const Color(0xFF2C2840) : const Color(0xFFF8F7FC);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFEAE5F6);
    final titleColor = isDark ? Colors.white : const Color(0xFF1D1B29);
    final subColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);
    final accent = isDark ? const Color(0xFFB69BFF) : DunesColors.brandPurple;
    final accentSoft = isDark
        ? DunesColors.brandPurple.withValues(alpha: 0.22)
        : DunesColors.brandPurpleSoft;

    final radius = isSheet
        ? const BorderRadius.vertical(top: Radius.circular(22))
        : BorderRadius.circular(20);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: border, width: 0.9),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: isSheet ? 0 : 18,
      child: Column(
        children: [
          if (isSheet)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: subColor.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          // 顶部标题栏
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isDark ? accentSoft : Colors.white,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: DunesColors.brandPurple.withValues(
                        alpha: isDark ? 0.28 : 0.16,
                      ),
                      width: 0.8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child: TurtleLogoMark(
                    width: 28,
                    height: 28,
                    variant: TurtleLogoVariant.inner,
                    rawOriginal: !isDark,
                    color: isDark ? Colors.white : const Color(0xFF111113),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Turtle 使用指南',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '沙丘原生 AI 工作区 · 开箱即用，与办公无缝联动',
                        style: TextStyle(
                          fontSize: 12,
                          color: subColor,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: onClose,
                  icon: Icon(Icons.close_rounded, size: 20, color: subColor),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: border),
          // 正文滚动区
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SectionHeader(
                    icon: Icons.auto_awesome_rounded,
                    title: '开箱即用的沙丘能力',
                    subtitle: '已默认绑定到助手，直接提问即可自动调用（点示例可复制）',
                    accent: accent,
                    titleColor: titleColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  _CapabilityCard(
                    icon: Icons.menu_book_rounded,
                    title: '沙丘知识库',
                    tag: '已默认接入',
                    tagColor: const Color(0xFF22A06B),
                    desc: '自动按你在沙丘的权限检索个人与团队知识库文档、制度规范。',
                    prompt: '帮我查一下公司最新的差旅报销标准',
                    onCopy: () => _copyPrompt(context, '帮我查一下公司最新的差旅报销标准'),
                    cardBg: cardBg,
                    border: border,
                    titleColor: titleColor,
                    subColor: subColor,
                    accent: accent,
                    accentSoft: accentSoft,
                  ),
                  const SizedBox(height: 8),
                  _CapabilityCard(
                    icon: Icons.groups_rounded,
                    title: '沙丘会议',
                    tag: '已默认接入',
                    tagColor: const Color(0xFF22A06B),
                    desc: '检索你参与过的会议纪要、讨论要点与历史行动项。',
                    prompt: '总结一下我本周会议里提到的待办事项',
                    onCopy: () => _copyPrompt(context, '总结一下我本周会议里提到的待办事项'),
                    cardBg: cardBg,
                    border: border,
                    titleColor: titleColor,
                    subColor: subColor,
                    accent: accent,
                    accentSoft: accentSoft,
                  ),
                  const SizedBox(height: 8),
                  _CapabilityCard(
                    icon: Icons.insights_rounded,
                    title: '沙丘灯塔',
                    tag: hasLighthouseAccess ? '已默认接入' : '需灯塔权限',
                    tagColor: hasLighthouseAccess
                        ? const Color(0xFF22A06B)
                        : subColor,
                    desc: '只读查询你有权查看的产品、供应、渠道销售额等经营数据。',
                    prompt: '查一下本月产品板块的销售额排行',
                    onCopy: () => _copyPrompt(context, '查一下本月产品板块的销售额排行'),
                    cardBg: cardBg,
                    border: border,
                    titleColor: titleColor,
                    subColor: subColor,
                    accent: accent,
                    accentSoft: accentSoft,
                  ),
                  const SizedBox(height: 20),
                  _SectionHeader(
                    icon: Icons.sync_alt_rounded,
                    title: '与沙丘双向无缝联动',
                    subtitle: '不用守在页面干等，也不用担心错过同事消息',
                    accent: accent,
                    titleColor: titleColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border, width: 0.8),
                    ),
                    child: Column(
                      children: [
                        _TipRow(
                          icon: Icons.bolt_rounded,
                          title: '后台继续干活，跑完浮岛喊你',
                          desc: '发完长任务后直接点右上角「返回沙丘」办公，Turtle 会在后台继续跑，完成后弹浮岛一键直达结果。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 12),
                        _TipRow(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: '沉浸工作不漏 IM 与审批',
                          desc: '在 Turtle 里收到私聊、群 @你 或审批提醒会弹浮岛，点一下跳去处理，回完点右下角「返回 Turtle」无缝回来。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 12),
                        _TipRow(
                          icon: Icons.notifications_off_outlined,
                          title: '投屏/专注时一键免打扰',
                          desc: '点顶栏小铃铛开启专注免打扰，不再弹浮岛打断思路，仅在「返回沙丘」按钮保留未读红点。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 12),
                        _TipRow(
                          icon: Icons.phonelink_rounded,
                          title: '切后台保活支持',
                          desc: 'PC 端最小化或收进托盘全程不断；手机端已支持切后台保活（Android 会在通知栏显示生成进度）。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _SectionHeader(
                    icon: Icons.touch_app_rounded,
                    title: '高效操作与进阶能力',
                    accent: accent,
                    titleColor: titleColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border, width: 0.8),
                    ),
                    child: Column(
                      children: [
                        _TipRow(
                          icon: Icons.content_copy_rounded,
                          title: '划词与长按操作',
                          desc: '选中或长按回复文字，可复制 Markdown、复制富文本、引用追问或划词翻译。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 12),
                        _TipRow(
                          icon: Icons.attach_file_rounded,
                          title: '多模态文件理解',
                          desc: '支持直接发送图片、PDF、音频与视频，让 Turtle 帮你读表、总结与分析。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 12),
                        _TipRow(
                          icon: Icons.tune_rounded,
                          title: '自定义助手与设置',
                          desc: '可在设置中配置专属助手角色、快捷短语、记忆、定时任务及查看用量统计。',
                          accent: accent,
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _SectionHeader(
                    icon: Icons.help_outline_rounded,
                    title: '常见问题',
                    accent: accent,
                    titleColor: titleColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border, width: 0.8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _FaqItem(
                          q: '什么是 MCP？全部关闭时怎么选？',
                          a: 'MCP 可以理解为帮 AI 连接沙丘业务系统的「扩展插件」。全部关闭时也能正常聊天；需要查知识库、会议、待办或数据时，点输入框下方的工具菜单查看每个开关的用途和推荐场景，按需打开即可，随时可关。',
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                        _FaqItem(
                          q: '为什么查不到别人的知识库或灯塔数据？',
                          a: '所有数据查询均严格沿用你在沙丘的原有权限，无权访问的数据服务端会自动拦截。',
                          titleColor: titleColor,
                          subColor: subColor,
                        ),
                        const SizedBox(height: 10),
                        _FaqItem(
                          q: '不想让某个内置工具生效怎么关闭？',
                          a: '默认全部关闭，不会自动加载。点击输入框下方的工具菜单（或进入助手设置），按需勾选对应 MCP 即可，系统会记住你的选择。',
                          titleColor: titleColor,
                          subColor: subColor,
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
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.accent,
    required this.titleColor,
    required this.subColor,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color accent;
  final Color titleColor;
  final Color subColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: accent),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 12, color: subColor, height: 1.3),
          ),
        ],
      ],
    );
  }
}

class _CapabilityCard extends StatelessWidget {
  const _CapabilityCard({
    required this.icon,
    required this.title,
    required this.tag,
    required this.tagColor,
    required this.desc,
    required this.prompt,
    required this.onCopy,
    required this.cardBg,
    required this.border,
    required this.titleColor,
    required this.subColor,
    required this.accent,
    required this.accentSoft,
  });

  final IconData icon;
  final String title;
  final String tag;
  final Color tagColor;
  final String desc;
  final String prompt;
  final VoidCallback onCopy;
  final Color cardBg;
  final Color border;
  final Color titleColor;
  final Color subColor;
  final Color accent;
  final Color accentSoft;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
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
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: titleColor,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: tagColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tag,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: tagColor,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            desc,
            style: TextStyle(fontSize: 12, color: subColor, height: 1.38),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: onCopy,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: accentSoft.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '“$prompt”',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: accent,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.copy_rounded, size: 13.5, color: accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TipRow extends StatelessWidget {
  const _TipRow({
    required this.icon,
    required this.title,
    required this.desc,
    required this.accent,
    required this.titleColor,
    required this.subColor,
  });

  final IconData icon;
  final String title;
  final String desc;
  final Color accent;
  final Color titleColor;
  final Color subColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: titleColor,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(fontSize: 12, color: subColor, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FaqItem extends StatelessWidget {
  const _FaqItem({
    required this.q,
    required this.a,
    required this.titleColor,
    required this.subColor,
  });

  final String q;
  final String a;
  final Color titleColor;
  final Color subColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Q：$q',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: titleColor,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          a,
          style: TextStyle(fontSize: 12, color: subColor, height: 1.4),
        ),
      ],
    );
  }
}

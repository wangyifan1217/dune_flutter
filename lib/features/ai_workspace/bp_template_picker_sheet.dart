import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'turtle_bridge.dart';
import 'turtle_context_sanitizer.dart';

class _BpStyleOption {
  const _BpStyleOption({
    required this.id,
    required this.title,
    required this.badge,
    required this.subtitle,
    required this.outputLabel,
    required this.accent,
    required this.palette,
    required this.recommended,
  });

  final String id;
  final String title;
  final String badge;
  final String subtitle;
  final String outputLabel;
  final Color accent;
  final List<Color> palette;
  final bool recommended;
}

class _BpAudienceOption {
  const _BpAudienceOption({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final IconData icon;
}

const List<_BpStyleOption> _kBpStyles = <_BpStyleOption>[
  _BpStyleOption(
    id: 'anthropic-editorial',
    title: 'Anthropic 人文极简风',
    badge: 'AI 巨头风 · 柔缓动画',
    subtitle: '暖米纸感 + 陶土橙 + 衬线大标题，超大留白克制高级，适合战略与董事会汇报',
    outputLabel: '16:9 交互 HTML · 柔缓淡入 · 一键导 PDF',
    accent: Color(0xFFC96442),
    palette: <Color>[Color(0xFFF5F2EB), Color(0xFF1C1917), Color(0xFFC96442)],
    recommended: true,
  ),
  _BpStyleOption(
    id: 'openai-monochrome',
    title: 'OpenAI 黑白发布会风',
    badge: 'AI 巨头风 · 巨字冲击',
    subtitle: '纯白/纯黑深浅交替 + 单一冷青点缀 + 巨幅 KPI 数字，一页一个强观点',
    outputLabel: '16:9 交互 HTML · 缩放揭晓 · 一键导 PDF',
    accent: Color(0xFF0EA5E9),
    palette: <Color>[Color(0xFF0B0B0C), Color(0xFFFFFFFF), Color(0xFF0EA5E9)],
    recommended: false,
  ),
  _BpStyleOption(
    id: 'linear-dark-launch',
    title: 'Linear 暗夜科技风',
    badge: 'AI 巨头风 · 玻璃微光',
    subtitle: '深空黑底 + 1px 玻璃描边 + 紫青光晕 + 精密 Bento 网格，适合产品与技术发布',
    outputLabel: '16:9 暗色 HTML · 微光浮入 · 一键导 PDF',
    accent: Color(0xFF8B5CF6),
    palette: <Color>[Color(0xFF08090A), Color(0xFF8B5CF6), Color(0xFF38BDF8)],
    recommended: false,
  ),
  _BpStyleOption(
    id: 'stripe-motion-deck',
    title: 'Stripe 动效交互风',
    badge: '强动效 · 数字递增',
    subtitle: '梯度光晕 + KPI 数字滚动递增 + 卡片阶梯浮入 + 悬停高亮，路演现场抓眼球',
    outputLabel: '强动效 16:9 HTML · Counter 动画 · 导 PDF',
    accent: Color(0xFF635BFF),
    palette: <Color>[Color(0xFF0A2540), Color(0xFF635BFF), Color(0xFF00D4B6)],
    recommended: true,
  ),
  _BpStyleOption(
    id: 'apple-keynote-reveal',
    title: 'Apple Keynote 揭晓风',
    badge: '演讲级动画 · 分步揭晓',
    subtitle: '电影感缓动 + 空格/方向键分步揭晓 + 演讲者备注（N 键），专为登台演讲',
    outputLabel: '演讲动效 HTML · 分步浮现 · 演讲备注',
    accent: Color(0xFF0071E3),
    palette: <Color>[Color(0xFF000000), Color(0xFFF5F5F7), Color(0xFF0071E3)],
    recommended: false,
  ),
  _BpStyleOption(
    id: 'html-roadshow',
    title: '精装路演风',
    badge: 'Bento 大屏 · 经典',
    subtitle: '商务大屏数据卡 + 硅谷极简排版，平衡信息密度与视觉质感',
    outputLabel: '16:9 交互 HTML · 一键导高清 PDF',
    accent: Color(0xFF6D28D9),
    palette: <Color>[Color(0xFF09090B), Color(0xFF6D28D9), Color(0xFF10B981)],
    recommended: false,
  ),
  _BpStyleOption(
    id: 'ppt-master',
    title: '商务投行风',
    badge: '麦肯锡版式 · PPTX',
    subtitle: '顶部结论句 + 左图右文 + 财务图表 + 底部数据溯源脚注，适合正式材料',
    outputLabel: '原生 .pptx 脚本与结构 · 方便二次改字',
    accent: Color(0xFF2563EB),
    palette: <Color>[Color(0xFF0F172A), Color(0xFF2563EB), Color(0xFF0D9488)],
    recommended: false,
  ),
  _BpStyleOption(
    id: 'baoyu-narrative',
    title: '视觉叙事信息图风',
    badge: 'SVG 图示 · 轻量动画',
    subtitle: '以 SVG 逻辑架构图与生态飞轮替代大段文字，一图看懂商业闭环',
    outputLabel: 'SVG 信息图 HTML · 可导 PDF / 嵌 PPT',
    accent: Color(0xFFEA580C),
    palette: <Color>[Color(0xFF18181B), Color(0xFF4F46E5), Color(0xFFEA580C)],
    recommended: false,
  ),
];

const List<_BpAudienceOption> _kBpAudiences = <_BpAudienceOption>[
  _BpAudienceOption(
    id: 'vc_fundraising',
    label: 'VC 融资',
    icon: Icons.trending_up_rounded,
  ),
  _BpAudienceOption(
    id: 'industry_partner',
    label: '产业合作',
    icon: Icons.handshake_rounded,
  ),
  _BpAudienceOption(
    id: 'government',
    label: '政府申报',
    icon: Icons.account_balance_rounded,
  ),
  _BpAudienceOption(
    id: 'enterprise_client',
    label: '大客户提案',
    icon: Icons.business_center_rounded,
  ),
];

/// 可视化专业 BP 模板选择弹窗（PC 居中弹框 / App 底部抽屉），
/// 选好风格、受众与主题后直接自动发起 Turtle 全量知识库调研与制作流程。
Future<void> showBpTemplatePickerSheet(
  BuildContext context, {
  bool preferDrawerOnDesktop = false,
}) async {
  final isWide = MediaQuery.sizeOf(context).width >= 720;
  final result = isWide
      ? await showDialog<_BpLaunchConfig>(
          context: context,
          builder: (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
              child: const _BpTemplatePickerBody(isDialog: true),
            ),
          ),
        )
      : await showModalBottomSheet<_BpLaunchConfig>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (ctx) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
              ),
              child: const _BpTemplatePickerBody(isDialog: false),
            ),
          ),
        );

  if (result == null || !context.mounted) return;

  final style = _kBpStyles.firstWhere(
    (s) => s.id == result.styleId,
    orElse: () => _kBpStyles.first,
  );
  final audience = _kBpAudiences.firstWhere(
    (a) => a.id == result.audienceId,
    orElse: () => _kBpAudiences.first,
  );
  final topic = result.topic.trim().isNotEmpty
      ? result.topic.trim()
      : '公司核心业务商业计划书（BP）';

  final prompt = StringBuffer()
    ..writeln('请帮我制作一份专业版商业计划书（BP）：')
    ..writeln('- **BP 主题**：$topic')
    ..writeln('- **目标受众**：${audience.label}（audience: `${audience.id}`）')
    ..writeln('- **已选定视觉模板**：${style.title}（styleId: `${style.id}`，${style.outputLabel}）')
    ..writeln('')
    ..writeln('请严格按以下专业流程执行：')
    ..writeln('1. 调用 `bp_get_style_guide(styleId: "${style.id}")` 加载该模板的 13 页蓝图与排版规范；')
    ..writeln('2. 调用 `bp_kb_deep_research(topic: "$topic")` 跨部门检索全公司全量知识库，获取真实产品、技术、标杆案例、团队与经营证据（若我有灯塔权限，请同时核对最新经营数据）；')
    ..writeln('3. 调用 `bp_redteam_checklist(audience: "${audience.id}")` 对内容做红队体检，严禁编造缺失数字，缺口以 `[待确认：xxx]` 列出清单；')
    ..writeln(
      result.outlineFirst
          ? '4. **先输出 13 页逐页结论句大纲 + 真实数据溯源 + 红队追问与缺口清单，等我确认后再调用 `bp_render_*` 服务端直出成品。**'
          : '4. 直接基于全量知识库真实证据，优先调用服务端 `bp_render_html`（或用户明确需要可编辑 PPT 时调 `bp_render_pptx`，表格调 `bp_render_xlsx`，文档调 `bp_render_docx`）直出成品，并在回复末尾原样附带工具返回的 `markdown` 链接以渲染文件卡片；若服务端未配置再回退输出带 `<!-- SLIDE 01 START/END -->` 锚点与 `:root` 变量的单文件 HTML 并调用 `dunes_drive_save_note_draft` 提示下载/存微盘。后续修改只输出改动区块，严禁无故重写全文。',
    );

  TurtleBridge.instance.ask(
    context,
    TurtleContextRequest(
      source: 'bpstudio',
      backgroundBP: result.outlineFirst ? null : {
        'topic': TurtleContextSanitizer.sanitize(topic,maxChars:500).text,
        'style': style.id,
        'audience': audience.id,
      },
      title: '专业 BP · $topic',
      prompt: prompt.toString(),
      autoSend: true,
      startNewChat: true,
      preferDrawerOnDesktop: preferDrawerOnDesktop,
    ),
    forceFullWorkspace: result.outlineFirst,
  );
}

class _BpLaunchConfig {
  const _BpLaunchConfig({
    required this.styleId,
    required this.audienceId,
    required this.topic,
    required this.outlineFirst,
  });

  final String styleId;
  final String audienceId;
  final String topic;
  final bool outlineFirst;
}

class _BpTemplatePickerBody extends StatefulWidget {
  const _BpTemplatePickerBody({required this.isDialog});

  final bool isDialog;

  @override
  State<_BpTemplatePickerBody> createState() => _BpTemplatePickerBodyState();
}

class _BpTemplatePickerBodyState extends State<_BpTemplatePickerBody> {
  String _selectedStyleId = _kBpStyles.first.id;
  String _selectedAudienceId = _kBpAudiences.first.id;
  bool _outlineFirst = false;
  final TextEditingController _topicCtrl = TextEditingController();

  @override
  void dispose() {
    _topicCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(
      _BpLaunchConfig(
        styleId: _selectedStyleId,
        audienceId: _selectedAudienceId,
        topic: _topicCtrl.text.trim(),
        outlineFirst: _outlineFirst,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = DunesColors.resolve(
      context,
      DunesColors.bgApp,
      role: DunesColorRole.surface,
    );
    final softBg = DunesColors.resolve(
      context,
      DunesColors.bgSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.border,
      role: DunesColorRole.border,
    );
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);
    final selectedStyle = _kBpStyles.firstWhere(
      (s) => s.id == _selectedStyleId,
      orElse: () => _kBpStyles.first,
    );

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: widget.isDialog
            ? BorderRadius.circular(22)
            : const BorderRadius.vertical(top: Radius.circular(22)),
        border: widget.isDialog ? Border.all(color: border) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.isDialog) ...[
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFF6D28D9), Color(0xFF2563EB)],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.slideshow_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '专业版 BP 制作工作台',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: text,
                        ),
                      ),
                      Text(
                        '跨部门全量知识库调研 · 黄金 3 套 MIT 开源视觉风格',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12,
                          color: text2,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: text2, size: 20),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: border.withValues(alpha: 0.65)),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '1. 选择视觉模板风格',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final st in _kBpStyles) ...[
                    _BpStyleCard(
                      option: st,
                      selected: st.id == _selectedStyleId,
                      isDark: isDark,
                      softBg: softBg,
                      border: border,
                      onTap: () => setState(() => _selectedStyleId = st.id),
                    ),
                    if (st != _kBpStyles.last) const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    '2. 选择目标受众（用于匹配红队拷问视角）',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final aud in _kBpAudiences)
                        _AudienceChip(
                          option: aud,
                          selected: aud.id == _selectedAudienceId,
                          accent: selectedStyle.accent,
                          softBg: softBg,
                          border: border,
                          onTap: () =>
                              setState(() => _selectedAudienceId = aud.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '3. BP 主题（选填）',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _topicCtrl,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13.5,
                      color: text,
                    ),
                    decoration: InputDecoration(
                      hintText: '例如：沙丘 AI 企业办公平台 A 轮融资 BP',
                      hintStyle: DunesTypography.sans(
                        context: context,
                        fontSize: 13,
                        color: text2.withValues(alpha: 0.75),
                      ),
                      filled: true,
                      fillColor: softBg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: selectedStyle.accent,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _outlineFirst = !_outlineFirst),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: Checkbox(
                              value: _outlineFirst,
                              activeColor: selectedStyle.accent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                              onChanged: (v) =>
                                  setState(() => _outlineFirst = v ?? true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '先出 13 页大纲 + 红队拷问与数据缺口清单，确认后再出视觉稿（不勾选则提交后台制作，可离开页面）',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12.5,
                                color: text2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: border.withValues(alpha: 0.65)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(
                  '用「${selectedStyle.title}」开始制作 BP',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: selectedStyle.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BpStyleCard extends StatelessWidget {
  const _BpStyleCard({
    required this.option,
    required this.selected,
    required this.isDark,
    required this.softBg,
    required this.border,
    required this.onTap,
  });

  final _BpStyleOption option;
  final bool selected;
  final bool isDark;
  final Color softBg;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);

    return Material(
      color: selected
          ? option.accent.withValues(alpha: isDark ? 0.16 : 0.07)
          : softBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? option.accent : border,
              width: selected ? 1.5 : 0.9,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 迷你幻灯片色卡缩略图
              Container(
                width: 54,
                height: 38,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: option.palette.first,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 24,
                      height: 4,
                      decoration: BoxDecoration(
                        color: option.palette[1],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 12,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          width: 14,
                          height: 12,
                          decoration: BoxDecoration(
                            color: option.palette[2].withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          option.title,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: text,
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (option.recommended)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: option.accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '推荐',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: option.accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      option.subtitle,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        color: text2,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      option.outputLabel,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: option.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected ? option.accent : text2.withValues(alpha: 0.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudienceChip extends StatelessWidget {
  const _AudienceChip({
    required this.option,
    required this.selected,
    required this.accent,
    required this.softBg,
    required this.border,
    required this.onTap,
  });

  final _BpAudienceOption option;
  final bool selected;
  final Color accent;
  final Color softBg;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);

    return Material(
      color: selected ? accent.withValues(alpha: 0.14) : softBg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? accent : border,
              width: selected ? 1.2 : 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(option.icon, size: 14, color: selected ? accent : text2),
              const SizedBox(width: 5),
              Text(
                option.label,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accent : text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

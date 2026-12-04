import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';

/// 小饕可选择的演示/文档技能（与后端 `GET /ai/assistant/skills` 对齐）。
class NovaSkillItem {
  const NovaSkillItem({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.category,
    required this.outputFormat,
    required this.estimatedSec,
    required this.badge,
    required this.accentHex,
    this.recommended = false,
    this.triggers = const <String>[],
  });

  final String id;
  final String name;
  final String subtitle;
  final String category;
  final String outputFormat; // "html" | "pptx"
  final int estimatedSec;
  final String badge;
  final String accentHex;
  final bool recommended;
  final List<String> triggers;

  Color get accentColor {
    final raw = accentHex.trim().replaceFirst('#', '');
    final parsed = int.tryParse(raw, radix: 16);
    if (parsed == null) return DunesColors.brandPurple;
    return Color(raw.length <= 6 ? (0xFF000000 | parsed) : parsed);
  }

  factory NovaSkillItem.fromJson(Map<String, dynamic> json) {
    return NovaSkillItem(
      id: (json['id'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      subtitle: (json['subtitle'] ?? '').toString().trim(),
      category: (json['category'] ?? 'ppt').toString().trim(),
      outputFormat: (json['outputFormat'] ?? 'html').toString().trim(),
      estimatedSec: (json['estimatedSec'] as num?)?.toInt() ?? 20,
      badge: (json['badge'] ?? '').toString().trim(),
      accentHex: (json['accentHex'] ?? '#6D28D9').toString().trim(),
      recommended: json['recommended'] == true,
      triggers: (json['triggers'] is List)
          ? (json['triggers'] as List)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const <String>[],
    );
  }

  static const List<NovaSkillItem> fallbackPptSkills = <NovaSkillItem>[
    NovaSkillItem(
      id: 'frontend-slides',
      name: '发布会动效版',
      subtitle: '16:9 沉浸式交互 HTML 幻灯片，大屏路演与高管汇报惊艳首选',
      category: 'ppt',
      outputFormat: 'html',
      estimatedSec: 20,
      badge: 'HTML 演示',
      accentHex: '#6D28D9',
      recommended: true,
    ),
    NovaSkillItem(
      id: 'fast-pptx',
      name: '极速商务版',
      subtitle: '内置极速引擎，15 秒生成原生可编辑 PowerPoint / WPS 文件',
      category: 'ppt',
      outputFormat: 'pptx',
      estimatedSec: 15,
      badge: 'PPTX 可编辑',
      accentHex: '#2563EB',
      recommended: true,
    ),
    NovaSkillItem(
      id: 'huashu-design',
      name: '杂志设计版',
      subtitle: '花叔高审美排版体系，留白克制、杂志级视觉层次与图文节奏',
      category: 'ppt',
      outputFormat: 'html',
      estimatedSec: 22,
      badge: 'HTML 设计',
      accentHex: '#DB2777',
    ),
    NovaSkillItem(
      id: 'html-ppt',
      name: '极简网页版',
      subtitle: 'Lewis 单文件 HTML 演示稿，轻量清爽、键盘/触屏丝滑翻页',
      category: 'ppt',
      outputFormat: 'html',
      estimatedSec: 18,
      badge: 'HTML 轻量',
      accentHex: '#0D9488',
    ),
    NovaSkillItem(
      id: 'ppt-master',
      name: '投行专业版',
      subtitle: '参照 PPT Master 投行 BP 骨架与严谨分页结构，输出原生 PPTX',
      category: 'ppt',
      outputFormat: 'pptx',
      estimatedSec: 25,
      badge: 'PPTX 投行',
      accentHex: '#1D4ED8',
    ),
    NovaSkillItem(
      id: 'baoyu-slide-deck',
      name: '视觉图卡版',
      subtitle: '宝玉 Slide Deck 叙事风格，信息卡片化，适合一页纸高管汇报',
      category: 'ppt',
      outputFormat: 'html',
      estimatedSec: 22,
      badge: 'HTML 图卡',
      accentHex: '#EA580C',
    ),
  ];
}

/// 输入框上方已选 PPT Skill 的轻量胶囊，支持一键切换或取消。
class NovaSelectedSkillChip extends StatelessWidget {
  const NovaSelectedSkillChip({
    super.key,
    required this.skill,
    required this.onTapChange,
    required this.onClear,
  });

  final NovaSkillItem skill;
  final VoidCallback onTapChange;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final accent = skill.accentColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: accent.withValues(alpha: isDark ? 0.20 : 0.09),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTapChange,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: accent.withValues(alpha: isDark ? 0.42 : 0.25),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.slideshow_rounded, size: 15, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    'PPT 技能：${skill.name}',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: accent,
                      context: context,
                    ),
                  ),
                  if (skill.badge.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        skill.badge,
                        style: DunesTypography.sans(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: accent,
                          context: context,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: onClear,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: accent.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final RegExp _pptChoiceIntentRe = RegExp(
  r'(?:写|做|生成|制作|输出|整理|起草|来一?[份个套]|帮我做|给我做|帮我写|帮我生成).{0,24}(?:\bpptx?\b|幻灯片|演示文稿|\bbp\b|商业计划书|路演)|\bbp\s*ppt\b',
  caseSensitive: false,
);
final RegExp _pptChoiceExcludeRe = RegExp(
  r'(?:第\s*\d+\s*页|改一下|修改第|什么是|怎么写|如何写|教程|报错|为什么|解释一下|frontend-slides|huashu|花叔|宝玉|baoyu|ppt-master|lewis|归藏|html-ppt|极速商务|发布会动效|杂志设计|投行专业|视觉图卡)',
  caseSensitive: false,
);

/// 判断用户本轮发言是否需要直接在消息下方弹出「PPT 技能点选卡」。
bool novaShouldOfferPptSkillChoice(String text) {
  final s = text.trim();
  if (s.isEmpty || _pptChoiceExcludeRe.hasMatch(s)) return false;
  return _pptChoiceIntentRe.hasMatch(s);
}

/// 用户说完做 PPT 需求后，直接紧跟在用户气泡下方秒出的轻量风格点选卡（点一下立即生成）。
class NovaInlineSkillChoiceCard extends StatelessWidget {
  const NovaInlineSkillChoiceCard({
    super.key,
    required this.skills,
    required this.onPick,
    required this.onUseDefault,
    required this.onDismiss,
    this.lastUsedSkillId = '',
    this.queryText = '',
  });

  final List<NovaSkillItem> skills;
  final ValueChanged<NovaSkillItem> onPick;
  final VoidCallback onUseDefault;
  final VoidCallback onDismiss;
  final String lastUsedSkillId;
  final String queryText;

  int _matchScore(NovaSkillItem item, String lowerQuery) {
    var score = 0;
    if (lastUsedSkillId.trim().isNotEmpty && item.id == lastUsedSkillId) {
      score += 100;
    }
    if (lowerQuery.isNotEmpty) {
      for (final t in item.triggers) {
        if (lowerQuery.contains(t.toLowerCase())) {
          score += 20;
        }
      }
      if ((lowerQuery.contains('bp') || lowerQuery.contains('商业计划书')) &&
          item.id == 'ppt-master') {
        score += 30;
      }
    }
    if (item.recommended) score += 5;
    return score;
  }

  List<NovaSkillItem> get _orderedSkills {
    final base = skills.isNotEmpty ? skills : NovaSkillItem.fallbackPptSkills;
    final lowerQuery = queryText.trim().toLowerCase();
    final list = [...base];
    list.sort(
      (a, b) => _matchScore(b, lowerQuery).compareTo(_matchScore(a, lowerQuery)),
    );
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final list = _orderedSkills;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFDFDFE),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.brandPurple.withValues(
            alpha: isDark ? 0.34 : 0.20,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: DunesColors.brandPurple.withValues(
              alpha: isDark ? 0.12 : 0.06,
            ),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: DunesColors.brandPurple,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '选择 PPT 演示技能，点一下立即生成',
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              InkWell(
                onTap: onDismiss,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 340;
              final itemWidth = twoCols
                  ? (constraints.maxWidth - 8) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: list.map((skill) {
                  final accent = skill.accentColor;
                  final isLastUsed =
                      lastUsedSkillId.isNotEmpty && skill.id == lastUsedSkillId;
                  return SizedBox(
                    width: itemWidth,
                    child: Material(
                      color: isLastUsed
                          ? accent.withValues(alpha: isDark ? 0.18 : 0.08)
                          : DunesColors.resolve(
                              context,
                              const Color(0xFFF7F8FC),
                              role: DunesColorRole.surface,
                            ),
                      borderRadius: BorderRadius.circular(11),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onPick(skill),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isLastUsed
                                  ? accent.withValues(alpha: 0.55)
                                  : DunesColors.resolve(
                                      context,
                                      DunesColors.borderSoft,
                                      role: DunesColorRole.border,
                                    ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      skill.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DunesTypography.sans(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text,
                                        ),
                                        context: context,
                                      ),
                                    ),
                                  ),
                                  if (isLastUsed)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '上次使用',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      skill.badge.isNotEmpty
                                          ? skill.badge
                                          : skill.outputFormat.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '约 ${skill.estimatedSec}s',
                                    style: DunesTypography.sans(
                                      fontSize: 10.5,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                      context: context,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onUseDefault,
              child: Text(
                '不用选风格，直接按默认生成 →',
                style: DunesTypography.sans(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 弹出 PPT 风格技能选择面板（桌面端居中对话框，移动端底部抽屉）。
Future<NovaSkillItem?> showNovaSkillPickerSheet(
  BuildContext context, {
  required List<NovaSkillItem> skills,
  NovaSkillItem? selected,
  VoidCallback? onClearSelection,
}) async {
  final list = skills.isNotEmpty ? skills : NovaSkillItem.fallbackPptSkills;
  final body = _NovaSkillPickerContent(
    skills: list,
    selected: selected,
    onClearSelection: onClearSelection,
  );
  if (isDesktopCommOnly) {
    return showDialog<NovaSkillItem>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: DunesColors.resolve(
          ctx,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
          child: body,
        ),
      ),
    );
  }
  return showModalBottomSheet<NovaSkillItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
        ),
        child: body,
      ),
    ),
  );
}

class _NovaSkillPickerContent extends StatelessWidget {
  const _NovaSkillPickerContent({
    required this.skills,
    this.selected,
    this.onClearSelection,
  });

  final List<NovaSkillItem> skills;
  final NovaSkillItem? selected;
  final VoidCallback? onClearSelection;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
          child: Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 20,
                color: DunesColors.brandPurple,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '选择 PPT 演示技能',
                      style: DunesTypography.sans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                        context: context,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '选中后可直接结合会议纪要或口述要求极速生成',
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected != null && onClearSelection != null)
                TextButton(
                  onPressed: () {
                    onClearSelection!();
                    Navigator.of(context).pop(null);
                  },
                  child: const Text('取消选用', style: TextStyle(fontSize: 12)),
                ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => Navigator.of(context).pop(null),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final twoCols = constraints.maxWidth >= 420;
                final cardWidth = twoCols
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: skills.map((skill) {
                    final active = selected?.id == skill.id;
                    final accent = skill.accentColor;
                    return SizedBox(
                      width: cardWidth,
                      child: Material(
                        color: active
                            ? accent.withValues(alpha: isDark ? 0.18 : 0.06)
                            : DunesColors.resolve(
                                context,
                                const Color(0xFFFAFAFC),
                                role: DunesColorRole.surface,
                              ),
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(skill),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active
                                    ? accent
                                    : DunesColors.resolve(
                                        context,
                                        DunesColors.borderSoft,
                                        role: DunesColorRole.border,
                                      ),
                                width: active ? 1.6 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 顶部 16:9 风格示意预览条
                                Container(
                                  height: 54,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        accent.withValues(alpha: 0.92),
                                        accent.withValues(alpha: 0.65),
                                      ],
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Container(
                                              width: 68,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(
                                                  alpha: 0.9,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Container(
                                              width: 110,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(
                                                  alpha: 0.45,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: 0.24,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          skill.badge.isNotEmpty
                                              ? skill.badge
                                              : skill.outputFormat
                                                    .toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    12,
                                    11,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              skill.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: DunesTypography.sans(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: DunesColors.resolve(
                                                  context,
                                                  DunesColors.text,
                                                ),
                                                context: context,
                                              ),
                                            ),
                                          ),
                                          if (skill.recommended)
                                            Container(
                                              margin: const EdgeInsets.only(
                                                left: 4,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: accent.withValues(
                                                  alpha: 0.12,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                '推荐',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: accent,
                                                ),
                                              ),
                                            ),
                                          if (active) ...[
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.check_circle_rounded,
                                              size: 16,
                                              color: accent,
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        skill.subtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: DunesTypography.sans(
                                          fontSize: 11.5,
                                          height: 1.4,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.text3,
                                          ),
                                          context: context,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '预计约 ${skill.estimatedSec} 秒 · ${skill.outputFormat == 'html' ? '支持端内全屏演示' : '原生可编辑文件'}',
                                        style: DunesTypography.sans(
                                          fontSize: 10.5,
                                          color: accent.withValues(alpha: 0.85),
                                          context: context,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

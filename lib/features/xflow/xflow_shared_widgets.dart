import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'proposal_upload_config.dart';
import 'xflow_approval_flow_ui.dart';
import 'xflow_form_styles.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';

/// 审批通过前的二次确认。
Future<bool> confirmApproveDecision(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('确认通过'),
      content: const Text('确认通过该审批？提交后不可撤销。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认通过'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 审批驳回前的二次确认，必须填写原因。
Future<String?> confirmRejectDecision(
  BuildContext context, {
  String title = '确认驳回',
  String message = '驳回后流程将终止，发起人需根据原因修改后重新提交。',
  String hint = '请填写驳回原因（必填）',
  String confirmLabel = '确认驳回',
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) {
      var error = '';
      return StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 2,
                maxLines: 4,
                autofocus: initial.trim().isEmpty,
                decoration: InputDecoration(
                  hintText: hint,
                  errorText: error.isEmpty ? null : error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (text.isEmpty) {
                  setLocal(() => error = '请填写原因后再确认');
                  return;
                }
                Navigator.pop(ctx, text);
              },
              child: Text(confirmLabel),
            ),
          ],
        ),
      );
    },
  );
  controller.dispose();
  final text = result?.trim() ?? '';
  if (text.isEmpty) return null;
  return text;
}

/// 提交审批前的二次确认。
Future<bool> confirmSubmitForApproval(
  BuildContext context, {
  String title = '确认提交审批',
  String? message,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message ?? '提交后将进入审批流程，请确认信息填写完整准确。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认提交'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 代发起人确认发起前的二次确认。
Future<bool> confirmInitiateProposal(BuildContext context) {
  return confirmSubmitForApproval(
    context,
    message: '确认后将进入推送人的审批流程，提案状态不可撤回。\n\n请再次核对表单内容是否完整准确。',
  );
}

/// B1 / B14 / P1 暖色汇总卡（飞书/企微风格：标题行 + 白底指标条）。
class XflowHeroStatCard extends StatelessWidget {
  const XflowHeroStatCard({
    super.key,
    required this.kicker,
    required this.badgeText,
    required this.bigValue,
    required this.bigUnit,
    required this.footItems,
    this.badgeUrge = false,
    this.warmStyle = true,
    this.colors = const <Color>[],
  });

  final String kicker;
  final String badgeText;
  final String bigValue;
  final String bigUnit;
  final List<(String label, String value, String? tone)> footItems;
  final bool badgeUrge;
  final bool warmStyle;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    if (warmStyle) return _warmHero(context);
    return _darkHero(context);
  }

  (String title, String? subtitle) _splitKicker() {
    final raw = kicker.trim();
    final parts = raw.split('·');
    if (parts.length >= 2) {
      final title = parts.first.trim();
      final rest = parts.sublist(1).join('·').trim();
      if (title.isNotEmpty && rest.isNotEmpty) {
        return (title, rest.startsWith('共') ? rest : '共 $rest');
      }
    }
    return (raw.isEmpty ? '汇总' : raw, null);
  }

  Widget _warmHero(BuildContext context) {
    final urge =
        badgeUrge || (badgeText.contains('待') && !badgeText.startsWith('无'));
    final (title, subtitle) = _splitKicker();

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFFF8F3EB),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFFEEE8F6),
              role: DunesColorRole.surface,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE4DDD0),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            // 右上柔光，避免死板色块
            Positioned(
              right: -36,
              top: -40,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DunesColors.resolveNullable(
                    context,
                    const Color(0xFFD9CFF0).withValues(alpha: 0.45),
                    role: DunesColorRole.surface,
                  ),
                ),
              ),
            ),
            Positioned(
              left: -28,
              bottom: -48,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DunesColors.resolveNullable(
                    context,
                    const Color(0xFFE8DFC8).withValues(alpha: 0.5),
                    role: DunesColorRole.surface,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 3,
                        height: 28,
                        decoration: BoxDecoration(
                          color: DunesColors.resolveNullable(
                            context,
                            DunesColors.accent,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                                height: 1.2,
                                letterSpacing: -0.2,
                                context: context,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DunesTypography.sans(
                                  fontSize: 12,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                  height: 1.2,
                                  context: context,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _StatusSoftBadge(text: badgeText, urge: urge),
                    ],
                  ),
                  if (footItems.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: DunesColors.resolveNullable(
                          context,
                          Colors.white.withValues(alpha: 0.82),
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: DunesColors.resolve(
                            context,
                            Colors.white,
                            role: DunesColorRole.border,
                          ).withValues(alpha: 0.95),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 10,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          for (var i = 0; i < footItems.length; i++) ...[
                            if (i > 0)
                              Container(
                                width: 1,
                                height: 36,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                color: DunesColors.resolveNullable(
                                  context,
                                  const Color(0xFFE8E4DA),
                                  role: DunesColorRole.surface,
                                ),
                              ),
                            Expanded(
                              child: _WarmMetricCell(item: footItems[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          bigValue,
                          style: DunesTypography.sans(
                            fontSize: 36,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                            context: context,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(
                            bigUnit,
                            style: DunesTypography.sans(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _darkHero(BuildContext context) {
    final gradientColors = colors.isNotEmpty
        ? colors
        : <Color>[
            DunesColors.resolve(context, Color(0xFF1B3A3F)),
            DunesColors.resolve(context, Color(0xFF2F5D62)),
            DunesColors.resolve(context, Color(0xFF5F8B8F)),
          ];
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  kicker,
                  style: DunesTypography.mono(
                    fontSize: 9,
                    color: DunesColors.resolve(context, Colors.white70),
                    letterSpacing: 0.06 * 9,
                    context: context,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    Colors.white.withValues(alpha: 0.16),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badgeText,
                  style: DunesTypography.mono(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, Colors.white),
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: bigValue,
                  style: DunesTypography.sans(
                    color: DunesColors.resolve(context, Colors.white),
                    fontSize: 28,
                    height: 1,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.8,
                    context: context,
                  ),
                ),
                TextSpan(
                  text: bigUnit,
                  style: DunesTypography.sans(
                    color: DunesColors.resolve(context, Colors.white70),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusSoftBadge extends StatelessWidget {
  const _StatusSoftBadge({required this.text, required this.urge});

  final String text;
  final bool urge;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: urge
            ? DunesColors.resolve(
                context,
                const Color(0xFFFFF1E8),
                role: DunesColorRole.surface,
              )
            : DunesColors.resolve(
                context,
                const Color(0xFFF3F1EA),
                role: DunesColorRole.surface,
              ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: urge
                  ? DunesColors.resolve(
                      context,
                      DunesColors.coral,
                      role: DunesColorRole.surface,
                    )
                  : DunesColors.resolve(
                      context,
                      DunesColors.text3,
                      role: DunesColorRole.surface,
                    ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: urge
                  ? DunesColors.resolve(context, const Color(0xFFC2410C))
                  : DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

class _WarmMetricCell extends StatelessWidget {
  const _WarmMetricCell({required this.item});

  final (String label, String value, String? tone) item;

  @override
  Widget build(BuildContext context) {
    Color valueColor = DunesColors.resolve(context, DunesColors.text);
    if (item.$3 == 'pos') {
      valueColor = DunesColors.resolve(context, const Color(0xFF2F7D4A));
    }
    if (item.$3 == 'urge') {
      valueColor = DunesColors.resolve(context, const Color(0xFFC2410C));
    }
    if (item.$3 == 'neg') {
      valueColor = DunesColors.resolve(context, const Color(0xFFC2410C));
    }
    final n = int.tryParse(item.$2) ?? 0;
    if (n == 0 && item.$3 == null) {
      valueColor = DunesColors.resolve(context, DunesColors.text3);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        children: [
          Text(
            item.$2,
            textAlign: TextAlign.center,
            style: DunesTypography.sans(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: valueColor,
              height: 1.05,
              letterSpacing: -0.6,
              context: context,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.$1,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

class XflowSectionLabel extends StatelessWidget {
  const XflowSectionLabel({
    super.key,
    required this.accent,
    required this.title,
    this.trailing,
  });

  final String accent;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          accent,
          style: DunesTypography.sans(
            color: DunesColors.resolve(context, DunesColors.accentDeep),
            fontSize: 10.8,
            fontWeight: FontWeight.w600,
            context: context,
          ),
        ),
        Text(
          ' · $title',
          style: DunesTypography.sans(
            color: DunesColors.resolve(context, DunesColors.text2),
            fontSize: 10.8,
            fontWeight: FontWeight.w500,
            context: context,
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Divider(
              height: 1,
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: DunesTypography.sans(
              fontSize: 9.5,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
      ],
    );
  }
}

/// cond-chip 筛选（mono 10px + 圆点）
class XflowStatusChip extends StatelessWidget {
  const XflowStatusChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.showDot = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? DunesColors.resolve(
                  context,
                  DunesColors.text,
                  role: DunesColorRole.surface,
                )
              : DunesColors.resolve(
                  context,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
          border: Border.all(
            color: active
                ? DunesColors.resolve(
                    context,
                    DunesColors.text,
                    role: DunesColorRole.border,
                  )
                : DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDot) ...[
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: active
                      ? DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        )
                      : DunesColors.resolve(
                          context,
                          DunesColors.text2,
                          role: DunesColorRole.surface,
                        ),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: DunesTypography.mono(
                fontSize: 10,
                letterSpacing: 0.02 * 10,
                fontWeight: FontWeight.w500,
                color: active
                    ? DunesColors.resolve(context, Colors.white)
                    : DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class XflowWfListSearch extends StatelessWidget {
  const XflowWfListSearch({
    super.key,
    required this.controller,
    required this.hint,
    this.fillColor,
    this.borderColor,
    this.iconColor,
  });

  final TextEditingController controller;
  final String hint;
  final Color? fillColor;
  final Color? borderColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color:
            fillColor ??
            DunesColors.resolve(
              context,
              const Color(0xFFEEEEF3),
              role: DunesColorRole.surface,
            ),
        borderRadius: BorderRadius.circular(12),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            size: 17,
            color:
                iconColor ??
                DunesColors.resolve(context, const Color(0xFF8E8E93)),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: TextField(
              controller: controller,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, const Color(0xFF1D1D1F)),
                context: context,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: DunesTypography.sans(
                  fontSize: 13,
                  color: DunesColors.resolve(context, const Color(0xFF8E8E93)),
                  context: context,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class XflowProposalListCard extends StatelessWidget {
  const XflowProposalListCard({
    super.key,
    required this.item,
    required this.onTap,
    this.mode = XflowListCardMode.b1,
    this.showTrackButton = false,
    this.onTrackTap,
    this.onDeleteDraft,
    this.onCopy,
    this.copying = false,
    this.onPrimaryAction,
    this.primaryActionLabel,
    this.onDangerAction,
    this.dangerActionLabel,
  });

  final XflowProposalItem item;
  final VoidCallback onTap;
  final XflowListCardMode mode;
  final bool showTrackButton;
  final VoidCallback? onTrackTap;
  final VoidCallback? onDeleteDraft;
  final VoidCallback? onCopy;
  final bool copying;
  final VoidCallback? onPrimaryAction;
  final String? primaryActionLabel;
  final VoidCallback? onDangerAction;
  final String? dangerActionLabel;

  @override
  Widget build(BuildContext context) {
    if (mode == XflowListCardMode.b14) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final threshold = 760 * MediaQuery.textScalerOf(context).scale(1);
          return constraints.maxWidth >= threshold
              ? _buildWideApprovalCard(context)
              : _buildCompactInitiatedCard(context);
        },
      );
    }
    if (mode == XflowListCardMode.b1 || mode == XflowListCardMode.p1) {
      return LayoutBuilder(
        builder: (context, constraints) {
          return constraints.maxWidth >=
                      760 * MediaQuery.textScalerOf(context).scale(1) &&
                  onPrimaryAction == null &&
                  onDangerAction == null
              ? _buildWideApprovalCard(context)
              : _buildCompactApprovalCard(context);
        },
      );
    }
    final prog = _progressFoot(item);
    final typePill = item.tag1 ?? item.txType ?? '';
    return Material(
      color: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 11, 11, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                DunesColors.border,
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _compactApprovalTitle(
                                  item,
                                  _compactProposalKindLabel(item),
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: DunesTypography.sans(
                                  fontSize: 13,
                                  height: 1.3,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: -0.005 * 13,
                                  context: context,
                                ),
                              ),
                            ),
                            if (typePill.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.bgSoft,
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  typePill,
                                  style: DunesTypography.mono(
                                    fontSize: 9,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                    context: context,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item.code} · ${_proposalTypeLabel(item)}',
                          style: DunesTypography.mono(
                            fontSize: 10,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                            letterSpacing: 0.04 * 10,
                            context: context,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusBadge(status: item.status),
                ],
              ),
              const SizedBox(height: 3),
              Wrap(
                spacing: 9,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (mode == XflowListCardMode.b1 &&
                      item.createdByName.isNotEmpty)
                    Text(
                      '提交人 ${item.createdByName}',
                      style: DunesTypography.sans(
                        fontSize: 10,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                  if (item.createdAt != null)
                    Text(
                      _formatShortDate(item.createdAt!),
                      style: DunesTypography.sans(
                        fontSize: 10,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                  if (item.scaleWan != null && item.scaleWan!.isNotEmpty)
                    Text(
                      '¥${item.scaleWan}万',
                      style: DunesTypography.sans(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.only(top: 7),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: prog.pct / 100,
                                minHeight: 4,
                                backgroundColor: DunesColors.resolve(
                                  context,
                                  DunesColors.bgCard,
                                  role: DunesColorRole.surface,
                                ),
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.accent,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            prog.px,
                            style: DunesTypography.mono(
                              fontSize: 9.5,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                              letterSpacing: 0.02 * 9.5,
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '→ ${prog.hint}',
                      style: DunesTypography.sans(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.accent),
                        letterSpacing: 0.02 * 9,
                        context: context,
                      ),
                    ),
                    if (showTrackButton) ...[
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: onTrackTap,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '流程追踪',
                          style: DunesTypography.sans(
                            fontSize: 9.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.accent,
                            ),
                            context: context,
                          ),
                        ),
                      ),
                    ],
                    if (onDeleteDraft != null) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: onDeleteDraft,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '删除',
                          style: DunesTypography.sans(
                            fontSize: 9.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.coral,
                            ),
                            context: context,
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
      ),
    );
  }

  String get _currentReviewerLabel {
    if (item.isPending) return item.currentApprover ?? '加载中…';
    if (['DRAFT', 'PENDING_INITIATE'].contains(item.status.toUpperCase())) {
      return '未发起';
    }
    return '—';
  }

  Widget _buildWideApprovalCard(BuildContext context) {
    final kind = _compactProposalKindLabel(item);
    final title = _compactApprovalTitle(item, kind);
    final code = item.code.trim().isEmpty ? '#${item.id}' : item.code.trim();
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final amounts = item.highlights
        .where((line) => line.label.contains('金额'))
        .toList();
    final details = item.highlights
        .where((line) => !line.label.contains('金额'))
        .toList();
    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        Text(
                          code,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        if (item.createdByName.trim().isNotEmpty)
                          Text(
                            '发起人 ${item.createdByName.trim()}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        if (kind != title)
                          Text(
                            kind,
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in details)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Tooltip(
                          message: '${line.label}  ${line.value}',
                          child: Text(
                            '${line.label}  ${line.value}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 105 * scale,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('金额', style: TextStyle(fontSize: 12, color: muted)),
                    const SizedBox(height: 5),
                    Tooltip(
                      message: amounts
                          .map((line) => '${line.label} ${line.value}')
                          .join('；'),
                      child: Text(
                        amounts.isEmpty
                            ? '—'
                            : amounts.map((line) => line.value).join(' / '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 90 * scale,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('发起时间', style: TextStyle(fontSize: 12, color: muted)),
                    const SizedBox(height: 5),
                    Text(
                      item.createdAt == null
                          ? '—'
                          : _formatShortDate(item.createdAt!),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 100 * scale,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前审核人',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      const SizedBox(height: 5),
                      Tooltip(
                        message: _currentReviewerLabel,
                        child: Text(
                          _currentReviewerLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 76 * scale,
                child: Align(
                  alignment: Alignment.center,
                  child: _StatusBadge(status: item.status),
                ),
              ),
              if (onCopy != null || onDeleteDraft != null) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: (onDeleteDraft != null ? 158 : 110) * scale,
                  child: _compactActionRow(compact: true),
                ),
              ] else
                Icon(Icons.chevron_right_rounded, size: 20, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  /// 「我发起的」列表：名称、提案种类、提案编码、提案类型、时间。
  Widget _buildCompactInitiatedCard(BuildContext context) {
    final code = item.code.trim().isEmpty ? '#${item.id}' : item.code.trim();
    final kindLabel = _compactProposalKindLabel(item);
    final typeLabel = _compactProposalTypeLabel(item, kindLabel);
    final title = _compactApprovalTitle(item, kindLabel);
    final timeText = item.createdAt != null
        ? _formatShortDate(item.createdAt!)
        : '—';
    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        hoverColor: Colors.transparent,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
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
                color: Color(0x05000000),
                blurRadius: 10,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.01 * 14,
                        context: context,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusBadge(status: item.status),
                ],
              ),
              _approvalHighlights(context),
              const SizedBox(height: 7),
              _approvalMetadata(
                context,
                kindLabel,
                typeLabel,
                code,
                timeText,
                '',
              ),
              if (onCopy != null || onDeleteDraft != null) ...[
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () {},
                  behavior: HitTestBehavior.opaque,
                  child: _compactActionRow(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 「我审批的 / 抄送」紧凑列表：含彩色提案状态。
  Widget _buildCompactApprovalCard(BuildContext context) {
    final code = item.code.trim().isEmpty ? '#${item.id}' : item.code.trim();
    final kindLabel = _compactProposalKindLabel(item);
    final typeLabel = _compactProposalTypeLabel(item, kindLabel);
    final title = _compactApprovalTitle(item, kindLabel);
    final timeText = item.createdAt != null
        ? _formatShortDate(item.createdAt!)
        : '—';
    final submitter = item.createdByName.trim();
    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        hoverColor: Colors.transparent,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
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
                color: Color(0x05000000),
                blurRadius: 10,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.01 * 14,
                        context: context,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusBadge(status: item.status),
                ],
              ),
              _approvalHighlights(context),
              const SizedBox(height: 7),
              _approvalMetadata(
                context,
                kindLabel,
                typeLabel,
                code,
                timeText,
                submitter,
              ),
              if (onPrimaryAction != null || onDangerAction != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (onDangerAction != null)
                        OutlinedButton(
                          onPressed: onDangerAction,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: DunesColors.resolve(
                              context,
                              DunesColors.coral,
                            ),
                            side: BorderSide(
                              color: DunesColors.resolve(
                                context,
                                DunesColors.coral,
                                role: DunesColorRole.border,
                              ),
                            ),
                          ),
                          child: Text(dangerActionLabel ?? '核验失败'),
                        ),
                      if (onPrimaryAction != null)
                        FilledButton(
                          onPressed: onPrimaryAction,
                          child: Text(primaryActionLabel ?? '办理'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _approvalHighlights(BuildContext context) {
    if (item.highlights.isEmpty) return const SizedBox.shrink();
    final labelColor = DunesColors.resolve(context, DunesColors.text3);
    final valueColor = DunesColors.resolve(context, DunesColors.text);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < item.highlights.length; i++) ...[
            if (i > 0) const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: item.highlights[i].label,
                    style: TextStyle(fontSize: 11.5, color: labelColor),
                  ),
                  const TextSpan(text: '  '),
                  TextSpan(
                    text: item.highlights[i].value,
                    style: TextStyle(
                      fontSize: item.highlights[i].label.contains('金额')
                          ? 14
                          : 11.5,
                      height: 1.3,
                      fontWeight: item.highlights[i].label.contains('金额')
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: valueColor,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  Widget _approvalMetadata(
    BuildContext context,
    String kind,
    String type,
    String code,
    String time,
    String submitter,
  ) {
    final muted = DunesColors.resolve(context, DunesColors.text3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.brandPurpleSoft,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                kind,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurpleDeep,
                  ),
                ),
              ),
            ),
            if (type.isNotEmpty &&
                type != kind &&
                type != _compactApprovalTitle(item, kind))
              Text(
                type,
                style: TextStyle(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
            if (submitter.isNotEmpty)
              Text(
                '发起人 $submitter',
                style: TextStyle(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
            Text(
              '审核人：$_currentReviewerLabel',
              style: TextStyle(
                fontSize: 11.5,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: Text(
                code,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ),
            const SizedBox(width: 8),
            Text(time, style: TextStyle(fontSize: 12, color: muted)),
          ],
        ),
      ],
    );
  }

  Widget _compactActionRow({bool compact = false}) {
    final isDraft = item.status.toUpperCase() == 'DRAFT';
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        if (onCopy != null)
          _CompactListActionButton(
            label: '复制发起',
            icon: Icons.copy_outlined,
            loading: copying,
            onPressed: copying ? null : onCopy,
          ),

        if (onDeleteDraft != null && compact)
          IconButton(
            tooltip: isDraft ? '删除草稿' : '删除',
            onPressed: copying ? null : onDeleteDraft,
            icon: const Icon(Icons.delete_outline, size: 18),
            color: DunesColors.coral,
          ),
        if (onDeleteDraft != null && !compact)
          _CompactListActionButton(
            label: isDraft ? '删除草稿' : '删除',
            icon: Icons.delete_outline,
            danger: true,
            onPressed: copying ? null : onDeleteDraft,
          ),
      ],
    );
  }
}

enum XflowListCardMode { b1, b14, p1 }

class _CompactListActionButton extends StatelessWidget {
  const _CompactListActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.danger = false,
    this.loading = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool danger;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final fg = danger
        ? DunesColors.resolve(context, DunesColors.coral)
        : DunesColors.resolve(context, DunesColors.accent);
    final bg = danger
        ? DunesColors.resolve(
            context,
            DunesColors.coralSoft,
            role: DunesColorRole.surface,
          )
        : DunesColors.resolve(
            context,
            DunesColors.accentSoft,
            role: DunesColorRole.surface,
          );
    return OutlinedButton.icon(
      onPressed: loading ? null : onPressed,
      icon: loading
          ? SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: fg),
            )
          : Icon(icon, size: 14),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.transparent,
        side: BorderSide(color: fg.withValues(alpha: 0.25)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        foregroundColor: fg,
        disabledBackgroundColor: bg.withValues(alpha: 0.7),
        disabledForegroundColor: fg.withValues(alpha: 0.7),
        elevation: 0,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: DunesTypography.sans(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          context: context,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final st = status.toUpperCase();
    Color bg;
    Color fg;
    if (st == 'OPEN' || st == 'PENDING') {
      bg = DunesColors.resolve(
        context,
        DunesColors.amberSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, const Color(0xFF5D3508));
    } else if (st == 'APPROVED' || st == 'DONE' || st == 'LIVE') {
      bg = DunesColors.resolve(
        context,
        DunesColors.greenSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, const Color(0xFF085041));
    } else if (st == 'REJECTED') {
      bg = DunesColors.resolve(
        context,
        DunesColors.coralSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, const Color(0xFF993C1D));
    } else if (st == 'DRAFT' || st == 'PENDING_INITIATE') {
      bg = DunesColors.resolve(
        context,
        DunesColors.blueSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, DunesColors.blue);
    } else if (st == 'VOIDED') {
      bg = DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, DunesColors.text3);
    } else if (st == 'WITHDRAWN' || st == 'CANCELLED') {
      bg = DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, DunesColors.text3);
    } else if (st == 'SUPERSEDED') {
      bg = DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, DunesColors.text2);
    } else {
      bg = DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, DunesColors.text2);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          bg,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        _statusText(st),
        style: DunesTypography.mono(
          fontSize: 9,
          fontWeight: FontWeight.w500,
          color: fg,
          letterSpacing: 0.04 * 9,
          context: context,
        ),
      ),
    );
  }
}

class XflowDsBar extends StatelessWidget {
  const XflowDsBar({
    super.key,
    required this.crumb,
    required this.title,
    required this.onBack,
    this.onMore,
    this.onForward,
    this.forwarding = false,
    this.extraAction,
  });

  final String crumb;
  final String title;
  final VoidCallback onBack;
  final VoidCallback? onMore;
  final VoidCallback? onForward;
  final bool forwarding;
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          XfProposalUi.bg,
          role: DunesColorRole.surface,
        ),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              XfProposalUi.line,
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          _CircleIconButton(onPressed: onBack, icon: Icons.chevron_left),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  crumb,
                  style: DunesTypography.mono(
                    fontSize: 9.5,
                    color: DunesColors.resolve(context, XfProposalUi.mute2),
                    letterSpacing: 0.04 * 9.5,
                    context: context,
                  ),
                ),
                Text(
                  title,
                  style: DunesTypography.sans(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, XfProposalUi.ink),
                    letterSpacing: -0.005 * 14,
                    height: 1.2,
                    context: context,
                  ),
                ),
              ],
            ),
          ),
          if (extraAction != null) ...[
            extraAction!,
            const SizedBox(width: 6),
          ],
          if (onForward != null)
            forwarding
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _CircleIconButton(
                    onPressed: onForward!,
                    icon: Icons.forward_outlined,
                    filled: false,
                  ),
          if (onMore != null)
            _CircleIconButton(
              onPressed: onMore!,
              icon: Icons.more_horiz,
              filled: false,
            ),
        ],
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.onPressed,
    required this.icon,
    this.filled = true,
  });

  final VoidCallback onPressed;
  final IconData icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled
          ? DunesColors.resolve(
              context,
              XfProposalUi.cardAlt,
              role: DunesColorRole.surface,
            )
          : Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            icon,
            size: 16,
            color: filled
                ? DunesColors.resolve(context, XfProposalUi.ink)
                : DunesColors.resolve(context, XfProposalUi.mute),
          ),
        ),
      ),
    );
  }
}

class XflowFormCard extends StatelessWidget {
  const XflowFormCard({
    super.key,
    required this.title,
    required this.child,
    this.tag,
  });

  final String title;
  final Widget child;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          XfProposalUi.card,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            XfProposalUi.lineSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, XfProposalUi.ink),
                    context: context,
                  ),
                ),
              ),
              if (tag != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.brandPurpleSoft,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.brandPurpleLine,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  child: Text(
                    tag!,
                    style: DunesTypography.mono(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(
                        context,
                        DunesColors.brandPurple,
                      ),
                      context: context,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class XflowStageList extends StatelessWidget {
  const XflowStageList({
    super.key,
    required this.stages,
    this.layout = const {},
    this.onStageHelp,
    this.userNames = const {},
  });

  final List<Map<String, dynamic>> stages;
  final Map<String, dynamic> layout;
  final Future<void> Function(int stageIndex)? onStageHelp;
  final Map<int, String> userNames;

  @override
  Widget build(BuildContext context) {
    return XflowApprovalFlowSection(
      stages: stages,
      layout: layout,
      onStageHelp: onStageHelp,
      userNames: userNames,
      topSpacing: 0,
      showHeader: false,
    );
  }
}

// Legacy stage list helpers removed — visuals live in xflow_approval_flow_ui.dart.

String ccTriggerTypeLabel(dynamic t) {
  switch ('${t ?? ''}'.toLowerCase()) {
    case 'always':
      return '始终抄送';
    case 'task_level':
      return '按任务等级';
    case 'need_advance':
      return '涉及垫资';
    case 'monthly_scale_gt':
      return '月规模超阈值';
    case 'invoice_tax':
      return '税务成本';
    default:
      final s = '$t';
      return s.isEmpty ? '条件触发' : s;
  }
}

/// 抄送规则单行 — WebView `.xf-det-cc-row` 1:1
class XfCcRuleRow extends StatelessWidget {
  const XfCcRuleRow({super.key, required this.rule, this.showDivider = true});

  final Map<String, dynamic> rule;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final who = (rule['title'] ?? rule['userName'] ?? '—').toString();
    final meta = [
      if (rule['roleLabel'] != null && rule['roleLabel'].toString().isNotEmpty)
        rule['roleLabel'].toString(),
      if (rule['deptLabel'] != null && rule['deptLabel'].toString().isNotEmpty)
        rule['deptLabel'].toString(),
    ].join(' · ');
    final trigger = ccTriggerTypeLabel(rule['triggerType']);
    final tpl = (rule['reasonTpl'] ?? '').toString();
    final reasonLine = tpl.isNotEmpty ? '$trigger · $tpl' : trigger;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            who,
            style: DunesTypography.sans(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: DunesColors.resolve(context, DunesColors.text),
              height: 1.35,
              context: context,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              [if (meta.isNotEmpty) meta, reasonLine].join(' · '),
              style: DunesTypography.sans(
                fontSize: 10,
                color: DunesColors.resolve(context, DunesColors.text3),
                height: 1.45,
                context: context,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class XflowCcRulesCard extends StatefulWidget {
  const XflowCcRulesCard({
    super.key,
    required this.rules,
    this.loading = false,
    this.error,
    this.hideWhenEmpty = true,
    this.initiallyExpanded = true,
  });

  final List<Map<String, dynamic>> rules;
  final bool loading;
  final String? error;

  /// WebView：规则加载成功且为空时隐藏整张卡片
  final bool hideWhenEmpty;

  /// 默认展开抄送规则列表。
  final bool initiallyExpanded;

  @override
  State<XflowCcRulesCard> createState() => _XflowCcRulesCardState();
}

class _XflowCcRulesCardState extends State<XflowCcRulesCard> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    if (widget.hideWhenEmpty &&
        !widget.loading &&
        widget.rules.isEmpty &&
        widget.error == null) {
      return const SizedBox.shrink();
    }
    return Container(
      // 与上方审批流拉开一点间距，避免贴在一起。
      margin: const EdgeInsets.only(top: 16, bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          XfProposalUi.card,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            XfProposalUi.lineSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '抄送规则说明',
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, XfProposalUi.ink),
                    letterSpacing: -0.005 * 13,
                    context: context,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '提交后按规则自动知会相关人员',
                    style: DunesTypography.sans(
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                      color: DunesColors.resolve(context, XfProposalUi.mute2),
                      context: context,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.expand_more,
                    size: 16,
                    color: DunesColors.resolve(context, XfProposalUi.mute2),
                  ),
                ),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 10),
            if (widget.loading)
              Text(
                '加载抄送规则…',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, XfProposalUi.mute2),
                  context: context,
                ),
              )
            else if (widget.error != null)
              Text(
                widget.error!,
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, XfProposalUi.coral),
                  context: context,
                ),
              )
            else if (widget.rules.isEmpty)
              Text(
                '暂无抄送规则配置',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, XfProposalUi.mute2),
                  context: context,
                ),
              )
            else
              for (var i = 0; i < widget.rules.length; i++)
                XfCcRuleRow(
                  rule: widget.rules[i],
                  showDivider: i < widget.rules.length - 1,
                ),
          ],
        ],
      ),
    );
  }
}

class XflowXfActionBar extends StatelessWidget {
  const XflowXfActionBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.secondaryLabel,
    this.onSecondaryPressed,
    this.secondaryDanger = false,
    this.onDisabledTap,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryPressed;
  final bool secondaryDanger;
  final VoidCallback? onDisabledTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final resolvedIcon =
        icon ??
        (label.contains('撤回') ? Icons.undo_rounded : Icons.check_rounded);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (secondaryLabel != null && onSecondaryPressed != null) ...[
            OutlinedButton(
              onPressed: loading ? null : onSecondaryPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: secondaryDanger
                    ? DunesColors.resolve(context, XfProposalUi.coral)
                    : DunesColors.resolve(context, XfProposalUi.mute),
                side: BorderSide(
                  color: secondaryDanger
                      ? DunesColors.resolve(
                          context,
                          XfProposalUi.coral,
                          role: DunesColorRole.border,
                        ).withValues(alpha: 0.45)
                      : DunesColors.resolve(
                          context,
                          XfProposalUi.line,
                          role: DunesColorRole.border,
                        ),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              child: Text(
                secondaryLabel!,
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  context: context,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Material(
            color: Colors.transparent,
            child: XflowApprovalSubmitButton(
              onPressed: onPressed,
              loading: loading,
              enabled: onPressed != null,
              label: label == '重新提交' ? '提交审批' : label,
              onDisabledTap: onDisabledTap,
              icon: resolvedIcon,
            ),
          ),
        ],
      ),
    );
  }
}

class XflowProposalHero extends StatelessWidget {
  const XflowProposalHero({super.key, required this.detail});

  final XflowProposalDetail detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFF7A5E9F),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFFB073A7),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFFC38D95),
              role: DunesColorRole.surface,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'PROPOSAL · 销售提案',
                style: DunesTypography.mono(
                  color: DunesColors.resolve(context, Colors.white70),
                  fontSize: 9.2,
                  letterSpacing: 0.2,
                  fontWeight: FontWeight.w600,
                  context: context,
                ),
              ),
              _pill(context, 'SALES'),
              _pill(context, _statusText(detail.status)),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            detail.title,
            style: DunesTypography.sans(
              color: DunesColors.resolve(context, Colors.white),
              fontSize: 14,
              height: 1.25,
              fontWeight: FontWeight.w600,
              context: context,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _metaItem(context, 'beaconId', detail.beaconId)),
              const SizedBox(width: 8),
              Expanded(child: _metaItem(context, 'owner', detail.ownerName)),
              const SizedBox(width: 8),
              Expanded(
                child: _metaItem(
                  context,
                  'amount',
                  detail.amountText.isEmpty ? '—' : detail.amountText,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pill(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          Colors.white.withValues(alpha: .18),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: DunesTypography.mono(
          color: DunesColors.resolve(context, Colors.white),
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
          context: context,
        ),
      ),
    );
  }

  Widget _metaItem(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: DunesColors.resolveNullable(
              context,
              Colors.white.withValues(alpha: .65),
            ),
            fontSize: 8,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value.isEmpty ? '—' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            color: DunesColors.resolve(context, Colors.white),
            fontSize: 11,
            fontWeight: FontWeight.w500,
            context: context,
          ),
        ),
      ],
    );
  }
}

class XflowProductCard extends StatelessWidget {
  const XflowProductCard({super.key, required this.product});

  final XflowProduct product;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.border,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                DunesColors.accentSoft,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.inventory_2_outlined,
              size: 16,
              color: DunesColors.resolve(context, DunesColors.accentDeep),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name.isEmpty ? '未命名产品' : product.name,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
                if (product.platformProductId.isNotEmpty)
                  Text(
                    'platformProductId: ${product.platformProductId}',
                    style: DunesTypography.sans(
                      fontSize: 9.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            product.ratio.isEmpty ? '—' : product.ratio,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

class XflowSlotGrid extends StatelessWidget {
  const XflowSlotGrid({super.key, required this.slots});

  final List<XflowSettlementSlot> slots;

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              DunesColors.border,
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Text(
          '暂无协议槽位',
          style: DunesTypography.sans(
            fontSize: 11,
            color: DunesColors.resolve(context, DunesColors.text3),
            context: context,
          ),
        ),
      );
    }
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: slots.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 1.38,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemBuilder: (_, index) {
        final slot = slots[index];
        return Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                DunesColors.border,
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'SEQ ${slot.seq == 0 ? index + 1 : slot.seq}',
                    style: DunesTypography.mono(
                      fontSize: 9,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      fontWeight: FontWeight.w600,
                      context: context,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    slot.slotType,
                    style: DunesTypography.mono(
                      fontSize: 8.5,
                      color: DunesColors.resolve(
                        context,
                        DunesColors.accentDeep,
                      ),
                      fontWeight: FontWeight.w600,
                      context: context,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                slot.name.isEmpty ? '未命名槽位' : slot.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  context: context,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                slot.ratio.isEmpty ? '—' : slot.ratio,
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
              const Spacer(),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final tag in slot.tags.take(2))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          DunesColors.bgSoft,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        tag,
                        style: DunesTypography.sans(
                          fontSize: 8.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProgressFoot {
  const _ProgressFoot({
    required this.pct,
    required this.px,
    required this.hint,
  });

  final int pct;
  final String px;
  final String hint;
}

_ProgressFoot _progressFoot(XflowProposalItem item) {
  final st = item.status.toUpperCase();
  var pct = 25;
  var px = st == 'PENDING_INITIATE' ? '待发起' : '草稿';
  var hint = st == 'DRAFT' ? '继续填写' : '查看详情';
  if (st == 'PENDING' && item.totalSteps > 0) {
    pct = ((item.currentStep / item.totalSteps) * 100).round().clamp(0, 95);
    px = '${item.currentStep}/${item.totalSteps} 步';
  } else if (st == 'APPROVED') {
    pct = 100;
    px = '待合同';
  } else if (st == 'LIVE') {
    pct = 100;
    px = '已上线';
  } else if (st == 'REJECTED') {
    pct = 100;
    px = '已驳回';
    hint = '查看驳回原因 · 可重新填写';
  } else if (st != 'DRAFT' && st != 'PENDING_INITIATE') {
    pct = 60;
    px = '已提交';
  }
  if (item.scaleWan != null && item.scaleWan!.isNotEmpty) {
    hint = '¥${item.scaleWan}万';
  }
  return _ProgressFoot(pct: pct, px: px, hint: hint);
}

String _compactApprovalTitle(XflowProposalItem item, String kindLabel) {
  final rawTitle = stripInitiatorTitlePrefix(item.title, [item.createdByName]);
  if (rawTitle.isNotEmpty) return rawTitle;
  return kindLabel.trim().isEmpty ? '审批单' : kindLabel.trim();
}

String _compactProposalTypeLabel(XflowProposalItem item, String kindLabel) {
  final proposalType = excelProposalTypeLabel(item.proposalType ?? item.txType);
  if (proposalType != '—') return proposalType;
  return item.businessType.toUpperCase() == 'PROPOSAL' ? '—' : kindLabel;
}

String _compactProposalKindLabel(XflowProposalItem item) {
  final documentKind = item.documentKind?.trim() ?? '';
  if (documentKind.isNotEmpty) return documentKind;

  final proposalType = item.proposalType?.trim() ?? item.txType?.trim() ?? '';
  if (proposalType.isNotEmpty) return proposalType;

  return proposalKindLabel(
    templateKey: item.templateKey,
    businessType: item.businessType,
  );
}

String _proposalTypeLabel(XflowProposalItem item) {
  if (item.proposalType != null && item.proposalType!.trim().isNotEmpty) {
    return item.proposalType!.trim();
  }
  if (item.txType != null && item.txType!.isNotEmpty) return item.txType!;
  if (item.businessType.toUpperCase() == 'CONTRACT_SEAL') return '合同用印';
  return '销售提案';
}

String _formatShortDate(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

String _statusText(String status) {
  final raw = status.toUpperCase();
  if (raw == 'OPEN' || raw == 'PENDING') return '审批中';
  if (raw == 'APPROVED') return '已通过';
  if (raw == 'DONE') return '已完成';
  if (raw == 'LIVE') return '已上线';
  if (raw == 'REJECTED') return '已驳回';
  if (raw == 'DRAFT') return '草稿';
  if (raw == 'PENDING_INITIATE') return '待发起';
  if (raw == 'VOIDED') return '已作废';
  if (raw == 'WITHDRAWN') return '已撤回';
  if (raw == 'CANCELLED') return '已取消';
  if (raw == 'SUPERSEDED') return '已替代';
  return raw.isEmpty ? '未知状态' : raw;
}

/// 推送目标（确认推送后返回）。
class XflowPushTarget {
  const XflowPushTarget({
    required this.userId,
    required this.name,
    required this.message,
  });

  final int userId;
  final String name;
  final String message;
}

/// 「推送给同事」选人弹窗：仅在运营推送白名单内选择（可本地搜索过滤）。
/// 返回所选同事与附言；用户取消则返回 null。
Future<XflowPushTarget?> showXflowPushSheet({
  required BuildContext context,
  required XflowService service,
  String subtitle = '在运营推送白名单同事中选择，对方可代为填写并确认发起',
  List<Map<String, dynamic>> suggested = const <Map<String, dynamic>>[],
}) {
  return showModalBottomSheet<XflowPushTarget>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DunesColors.resolve(
      context,
      DunesColors.bgApp,
      role: DunesColorRole.surface,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (ctx) => _XflowPushSheetBody(
      service: service,
      subtitle: subtitle,
      suggested: suggested,
    ),
  );
}

class _XflowPushSheetBody extends StatefulWidget {
  const _XflowPushSheetBody({
    required this.service,
    required this.subtitle,
    required this.suggested,
  });

  final XflowService service;
  final String subtitle;
  final List<Map<String, dynamic>> suggested;

  @override
  State<_XflowPushSheetBody> createState() => _XflowPushSheetBodyState();
}

class _XflowPushSheetBodyState extends State<_XflowPushSheetBody> {
  final _searchController = TextEditingController();
  final _messageController = TextEditingController(text: '请确认后发起');
  late final List<Map<String, dynamic>> _whitelist;
  List<Map<String, dynamic>> _results = const <Map<String, dynamic>>[];
  int _selectedId = 0;
  String _selectedName = '';

  @override
  void initState() {
    super.initState();
    final selfId = widget.service.session.userId;
    _whitelist = widget.suggested
        .map(_normalizeUser)
        .where((u) => (u['userId'] as int) > 0 && u['userId'] != selfId)
        .toList(growable: false);
    _results = _whitelist;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _normalizeUser(Map<dynamic, dynamic> raw) {
    final uid = _toInt(raw['userId'] ?? raw['id']);
    final name =
        (raw['displayName'] ?? raw['userName'] ?? raw['name'] ?? '用户#$uid')
            .toString();
    final dept =
        (raw['departmentName'] ?? raw['department'] ?? raw['dept'] ?? '')
            .toString();
    return <String, dynamic>{
      'userId': uid,
      'displayName': name,
      'departmentName': dept,
    };
  }

  int _toInt(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  void _onQueryChanged(String value) {
    final q = value.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() => _results = _whitelist);
      return;
    }
    setState(() {
      _results = _whitelist
          .where((u) {
            final name = (u['displayName'] ?? '').toString().toLowerCase();
            final dept = (u['departmentName'] ?? '').toString().toLowerCase();
            return name.contains(q) || dept.contains(q);
          })
          .toList(growable: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).padding.bottom +
            16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '推送给同事',
            style: DunesTypography.sans(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              context: context,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.subtitle,
            style: DunesTypography.sans(
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            onChanged: _onQueryChanged,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: DunesTypography.sans(
              fontSize: 12.5,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
            decoration: InputDecoration(
              hintText: '搜索白名单同事',
              hintStyle: DunesTypography.sans(
                fontSize: 12.5,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
              prefixIcon: Icon(
                Icons.search,
                size: 18,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
              isDense: true,
              filled: true,
              fillColor: DunesColors.resolve(
                context,
                DunesColors.bgSoft,
                role: DunesColorRole.surface,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.35,
            ),
            child: _buildResults(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _messageController,
            minLines: 1,
            maxLines: 3,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: DunesTypography.sans(
              fontSize: 12.5,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
            decoration: InputDecoration(
              labelText: '附言（可选）',
              labelStyle: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
              isDense: true,
              filled: true,
              fillColor: DunesColors.resolve(
                context,
                DunesColors.bgSoft,
                role: DunesColorRole.surface,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _selectedId <= 0
                ? null
                : () {
                    final msg = _messageController.text.trim();
                    Navigator.pop(
                      context,
                      XflowPushTarget(
                        userId: _selectedId,
                        name: _selectedName,
                        message: msg.isEmpty ? '请确认后发起' : msg,
                      ),
                    );
                  },
            child: Text(_selectedId <= 0 ? '请选择同事' : '确认推送给 $_selectedName'),
          ),
        ],
      ),
    );
  }

  Widget _buildResults() {
    if (_whitelist.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '运营推送白名单暂无人员，请先在管理台配置',
            style: DunesTypography.sans(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '白名单内无匹配同事',
            style: DunesTypography.sans(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      itemCount: _results.length,
      itemBuilder: (context, i) {
        final u = _results[i];
        final uid = u['userId'] as int;
        final name = (u['displayName'] ?? '').toString();
        final dept = (u['departmentName'] ?? '').toString();
        return ListTile(
          dense: true,
          selected: _selectedId == uid,
          title: Text(
            dept.isNotEmpty ? '$name · $dept' : name,
            style: DunesTypography.sans(fontSize: 12.5, context: context),
          ),
          trailing: _selectedId == uid
              ? Icon(
                  Icons.check_circle,
                  size: 18,
                  color: DunesColors.resolve(context, DunesColors.accent),
                )
              : null,
          onTap: () => setState(() {
            _selectedId = uid;
            _selectedName = name;
          }),
        );
      },
    );
  }
}

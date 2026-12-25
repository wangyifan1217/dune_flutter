import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/detail_text_format.dart';
import '../../core/util/friendly_error.dart';
import '../chat/chat_file_type_icon.dart';
import '../shell/dunes_toast.dart';
import 'xflow_approval_flow_ui.dart';
import 'xflow_bill_cascade.dart';
import 'xflow_bill_cascade_field.dart';
import 'xflow_detail_logic.dart';
import 'xflow_file_open.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';
import 'xflow_shared_widgets.dart';
import 'xflow_upload_field.dart';
import 'task_todo_fields.dart';

/// WebView `.xf-det-card` 容器
class XfDetCard extends StatelessWidget {
  const XfDetCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.marginBottom = 8,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 4),
    this.decoration,
  });

  final Widget child;
  final String? title;
  final IconData? icon;
  final double marginBottom;
  final EdgeInsets padding;
  final BoxDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: marginBottom),
      padding: padding,
      decoration:
          decoration ??
          BoxDecoration(
            color: DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                const Color(0xFFECEAF1),
                role: DunesColorRole.border,
              ),
            ),
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 27,
                      height: 27,
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFFF1EEFB),
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        icon,
                        size: 15,
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF7054D8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ] else ...[
                    Container(
                      width: 3,
                      height: 16,
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF8064E6),
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    title!,
                    style: DunesTypography.sans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// 审批详情页主信息卡片。
class XfDetHero extends StatelessWidget {
  const XfDetHero({
    super.key,
    required this.detail,
    this.showStatus = true,
    this.queueBadge,
  });

  final XflowProposalDetail detail;

  /// 可选隐藏状态角标；详情页默认同时展示状态和流程进度。
  final bool showStatus;

  /// 待审连审队列提示（如「待审 5 项」）。
  final String? queueBadge;

  @override
  Widget build(BuildContext context) {
    final raw = detail.raw;
    final tag1 = (raw['tag1'] ?? detail.formValues['tag1'] ?? '')
        .toString()
        .trim();
    final taskLevel = (raw['taskLevel'] ?? detail.formValues['taskLevel'] ?? '')
        .toString()
        .trim();
    final coverageRaw = raw['coverage'] ?? detail.formValues['provinces'];
    final coverageText = fmtList(coverageRaw).trim();
    final tone = detailStatusTone(detail.status);
    final amount = detail.amountText.trim();
    final owner = detail.ownerName.trim();
    final createdAt = fmtDetailTime(raw['createdAt']);

    final chips = <Widget>[
      if (tag1.isNotEmpty && tag1 != '—')
        _metaChip(context, Icons.sell_outlined, tag1),
      if (taskLevel.isNotEmpty)
        _metaChip(context, Icons.bar_chart_outlined, '$taskLevel 级'),
      if (coverageText.isNotEmpty && coverageText != '—')
        _metaChip(context, Icons.location_on_outlined, coverageText),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFF30235F),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFF51408F),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFF7058B6),
              role: DunesColorRole.surface,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2630235F),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Material(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(99),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: detail.code.trim().isEmpty || detail.code == '—'
                      ? null
                      : () {
                          Clipboard.setData(
                            ClipboardData(text: detail.code.trim()),
                          );
                          HapticFeedback.selectionClick();
                          showDunesToast(context, '已复制单号 ${detail.code.trim()}');
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          detail.code,
                          style: DunesTypography.mono(
                            fontSize: 10.5,
                            color: DunesColors.resolve(
                              context,
                              const Color(0xFFE5DEF8),
                            ),
                            context: context,
                          ),
                        ),
                        if (detail.code.trim().isNotEmpty &&
                            detail.code != '—') ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.copy_rounded,
                            size: 11,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (queueBadge != null && queueBadge!.trim().isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        queueBadge!,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (showStatus)
                    _StatusPill(
                      label: detailStatusLabel(detail.status),
                      tone: tone,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            detail.title.isEmpty ? '销售提案' : detail.title,
            style: DunesTypography.sans(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: DunesColors.resolve(context, Colors.white),
              context: context,
            ),
          ),
          if (amount.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    amount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, Colors.white),
                      letterSpacing: -0.8,
                      context: context,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '申请金额',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFFD5CDEB),
                      ),
                      context: context,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: chips),
          ],
          if (owner.isNotEmpty || createdAt.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              height: 1,
              color: DunesColors.resolveNullable(
                context,
                Colors.white.withValues(alpha: 0.16),
                role: DunesColorRole.surface,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (owner.isNotEmpty) ...[
                  Expanded(child: _heroMeta(context, '申请人', owner)),
                  const Spacer(),
                ],
                if (createdAt.isNotEmpty)
                  _heroMeta(
                    context,
                    '提交时间',
                    createdAt,
                    align: CrossAxisAlignment.end,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaChip(BuildContext context, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 12,
          color: DunesColors.resolveNullable(context, const Color(0xFFE2D9F8)),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: DunesTypography.sans(
            fontSize: 10,
            color: DunesColors.resolve(context, const Color(0xFFE2D9F8)),
            context: context,
          ),
        ),
      ],
    );
  }

  Widget _heroMeta(
    BuildContext context,
    String label,
    String value, {
    CrossAxisAlignment align = CrossAxisAlignment.start,
  }) {
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(
          label,
          style: DunesTypography.sans(
            fontSize: 9,
            color: DunesColors.resolve(context, const Color(0xFFBFB4DE)),
            context: context,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: DunesColors.resolve(context, Colors.white),
            context: context,
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.tone});

  final String label;
  final DetailStatusTone tone;

  @override
  Widget build(BuildContext context) {
    Color bg = DunesColors.resolve(
      context,
      DunesColors.bgSoft,
      role: DunesColorRole.surface,
    );
    Color fg = DunesColors.resolve(context, DunesColors.text2);
    switch (tone) {
      case DetailStatusTone.ok:
        bg = DunesColors.resolve(
          context,
          const Color(0xFFE6F5EC),
          role: DunesColorRole.surface,
        );
        fg = DunesColors.resolve(context, const Color(0xFF2D8A5E));
      case DetailStatusTone.warn:
        bg = DunesColors.resolve(
          context,
          const Color(0xFFFFF4E0),
          role: DunesColorRole.surface,
        );
        fg = DunesColors.resolve(context, const Color(0xFFD4A017));
      case DetailStatusTone.bad:
        bg = DunesColors.resolve(
          context,
          const Color(0xFFFDE8E4),
          role: DunesColorRole.surface,
        );
        fg = DunesColors.resolve(context, DunesColors.coral);
      case DetailStatusTone.muted:
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          bg,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: DunesTypography.sans(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
          context: context,
        ),
      ),
    );
  }
}

class XfDetClosedBanner extends StatelessWidget {
  const XfDetClosedBanner({super.key, required this.detail});

  final XflowProposalDetail detail;

  @override
  Widget build(BuildContext context) {
    if (detail.status.toLowerCase() != 'voided') return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.block,
                size: 16,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
              const SizedBox(width: 6),
              Text(
                '已作废',
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                Colors.white,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
                  width: 3,
                ),
              ),
            ),
            child: Text(
              '该单据已关闭，不可重新填写或再次提交。',
              style: DunesTypography.sans(
                fontSize: 12,
                height: 1.55,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class XfDetRejectBanner extends StatelessWidget {
  const XfDetRejectBanner({
    super.key,
    required this.detail,
    required this.info,
  });

  final XflowProposalDetail detail;
  final RejectStepInfo? info;

  @override
  Widget build(BuildContext context) {
    if (detail.status.toLowerCase() != 'rejected')
      return const SizedBox.shrink();
    final meta = info != null
        ? '第${info!.stepNo}步 · ${info!.who}${info!.at.isNotEmpty ? ' · ${fmtDetailTime(info!.at).substring(0, info!.at.length >= 16 ? 16 : info!.at.length)}' : ''}'
        : '审批未通过，请修改后重新提交';
    final comment = info?.comment ?? '请查看流程追踪了解详情';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFFFFF5F3),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFF0C4BC),
            role: DunesColorRole.border,
          ),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: DunesColors.resolve(context, DunesColors.coral),
              ),
              const SizedBox(width: 6),
              Text(
                '审批已驳回',
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.coral),
                  context: context,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            meta,
            style: DunesTypography.sans(
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                Colors.white,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  DunesColors.coral,
                  role: DunesColorRole.border,
                ).withValues(alpha: 0.12),
              ),
            ),
            child: Text(
              formatDetailPlainText(comment),
              style: DunesTypography.sans(
                fontSize: 12,
                height: 1.65,
                color: DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 终审通过后的办理进度：所有人都能看到子状态；办理人还能看到自己的待办动作。
class XfDetTaskTodoBanner extends StatelessWidget {
  const XfDetTaskTodoBanner({super.key, this.subStatus = '', this.myTask});

  final String subStatus;
  final XflowProposalItem? myTask;

  @override
  Widget build(BuildContext context) {
    final mine = myTask;
    final status = (mine?.tag1 ?? subStatus).trim();
    final action = (mine?.actionTitle ?? '').trim();
    if (status.isEmpty && mine == null) return const SizedBox.shrink();
    final title = mine != null
        ? (action.isEmpty ? '你有一条审批待办' : '你有一条审批待办：$action')
        : '当前办理进度';
    final body = mine != null
        ? (status.isEmpty
              ? '办理意见会写到下方评论区。核验失败等原因也会显示在评论里。'
              : '当前：$status。办理意见会写到下方评论区。')
        : '当前：$status。办理人可在「审批待办」或本页底部操作。';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFFF6E8),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE8D4B0),
            role: DunesColorRole.border,
          ),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.task_alt_outlined,
                size: 16,
                color: DunesColors.resolveNullable(context, Color(0xFFB26A00)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF8A5400),
                    ),
                    context: context,
                  ),
                ),
              ),
              if (status.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      Colors.white,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFFE8D4B0),
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  child: Text(
                    status,
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFF8A5400),
                      ),
                      context: context,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: DunesTypography.sans(
              fontSize: 12,
              height: 1.55,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

/// 审批详情里展示待办办理时填写的字段和上传文件。
class XfDetTaskCompletionCard extends StatelessWidget {
  const XfDetTaskCompletionCard({
    super.key,
    required this.form,
    required this.service,
    this.fields = const [],
  });

  final Map<String, dynamic> form;
  final XflowService service;
  final List<XflowField> fields;

  @override
  Widget build(BuildContext context) {
    final defs = todoDefsFromFormFields(fields);
    final texts = taskTodoCompletionTexts(form, defs: defs);
    final groups = taskTodoCompletionFileGroups(form, defs: defs);
    if (texts.isEmpty && groups.isEmpty) return const SizedBox.shrink();
    return XfDetCard(
      title: '待办办理信息',
      marginBottom: 10,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in texts) ...[
            Text(
              row.$1,
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              row.$2,
              style: DunesTypography.sans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (final group in groups) ...[
            Text(
              group.$1,
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 6),
            XfDetFileList(items: group.$2, service: service),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class XfDetPeopleCard extends StatelessWidget {
  const XfDetPeopleCard({super.key, required this.bundle});

  final XflowDetailBundle bundle;

  @override
  Widget build(BuildContext context) {
    final d = bundle.detail;
    final fv = d.formValues;
    final raw = d.raw;
    final rows = <(String, String)>[];
    final createdBy = (raw['createdBy'] ?? '').toString();
    if (createdBy.isNotEmpty) rows.add(('创建人', createdBy));
    rows.add((
      '第一责任人',
      formatUserDisplay(fv['owner1']).ifEmpty(
        (raw['owner1'] ?? d.ownerName).toString().ifEmpty(
          raw['initiator']?.toString() ?? '—',
        ),
      ),
    ));
    final o2 = owner2Line(fv, raw);
    if (o2.isNotEmpty) rows.add(('第二责任人', o2));
    for (final e in [
      ('全国负责人', formatUserDisplay(fv['respNational'])),
      ('运营负责人', formatUserDisplay(fv['respOps'])),
      ('省区负责人', formatUserDisplay(fv['respProvince'])),
      ('技术负责人', formatUserDisplay(fv['respTech'])),
    ]) {
      if (e.$2.isNotEmpty) rows.add(e);
    }
    final techRoute = (raw['techRoute'] ?? fv['techRoute'] ?? '').toString();
    if (techRoute.isNotEmpty) rows.add(('技术路由', techRoute));
    final cur = currentApproverLabel(
      bundle.trail,
      bundle.assigneeNames,
      bundle.stages,
    );
    if (cur.isNotEmpty) rows.add(('当前审批节点', cur));
    if (rows.isEmpty) return const SizedBox.shrink();

    return XfDetCard(
      title: '相关责任人',
      icon: Icons.people_outline,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: i == rows.length - 1
                  ? null
                  : BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.borderSoft,
                            role: DunesColorRole.border,
                          ).withValues(alpha: 0.8),
                          style: BorderStyle.solid,
                        ),
                      ),
                    ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.right,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: DunesColors.resolve(context, DunesColors.text),
                        context: context,
                      ),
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

class XfDetPendingHint extends StatelessWidget {
  const XfDetPendingHint({super.key, required this.bundle});

  final XflowDetailBundle bundle;

  @override
  Widget build(BuildContext context) {
    final st = bundle.detail.status.toLowerCase();
    if (st != 'pending' && st != 'pending_initiate')
      return const SizedBox.shrink();
    if (bundle.myTodo != null) return const SizedBox.shrink();
    var who = currentApproverLabel(
      bundle.trail,
      bundle.assigneeNames,
      bundle.stages,
    );
    if (who.isEmpty) {
      who = (bundle.detail.raw['currentNodeLabel'] ?? '').toString().trim();
    }
    if (who.isEmpty) who = '待分配';
    return XfDetCard(
      title: '审批进行中',
      icon: Icons.hourglass_empty,
      child: Text.rich(
        TextSpan(
          style: DunesTypography.sans(
            fontSize: 12,
            height: 1.5,
            color: DunesColors.resolve(context, DunesColors.text2),
            context: context,
          ),
          children: [
            const TextSpan(text: '当前节点：'),
            TextSpan(
              text: who,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const TextSpan(text: '。您可在「流程追踪」查看完整进度。'),
          ],
        ),
      ),
    );
  }
}

class XfDetPushContext extends StatelessWidget {
  const XfDetPushContext({super.key, required this.detail});

  final XflowProposalDetail detail;

  @override
  Widget build(BuildContext context) {
    final raw = detail.raw;
    final draftedBy = raw['draftedBy'];
    final pushMessage = (raw['pushMessage'] ?? '').toString();
    if (draftedBy == null && pushMessage.isEmpty)
      return const SizedBox.shrink();
    final by = draftedBy is Map
        ? Map<String, dynamic>.from(draftedBy)
        : <String, dynamic>{};
    // 代发起人 = 被推送、待确认发起的同事（即我选择的运营部门同事）。
    final designated = raw['designatedInitiator'];
    final to = designated is Map
        ? Map<String, dynamic>.from(designated)
        : <String, dynamic>{};
    final toName = (to['name'] ?? '').toString();
    final toDept = (to['dept'] ?? '').toString();
    return XfDetCard(
      title: '运营推送上下文',
      icon: Icons.send_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (toName.isNotEmpty) ...[
            _pushInfoRow(context, '代发起人', toName, highlight: true),
            if (toDept.isNotEmpty) _pushInfoRow(context, '代发起人部门', toDept),
            const SizedBox(height: 4),
          ],
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                DunesColors.bgSoft,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  DunesColors.borderSoft,
                  role: DunesColorRole.border,
                ),
              ),
            ),
            child: Column(
              children: [
                _pushInfoRow(context, '推送人', (by['name'] ?? '—').toString()),
                _pushInfoRow(context, '部门', (by['dept'] ?? '—').toString()),
                if ((by['at'] ?? '').toString().isNotEmpty)
                  _pushInfoRow(context, '推送时间', fmtDetailTime(by['at'])),
              ],
            ),
          ),
          if (pushMessage.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.amberSoft,
                  role: DunesColorRole.surface,
                ).withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.amber,
                    role: DunesColorRole.border,
                  ).withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '推送说明',
                    style: DunesTypography.sans(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pushMessage,
                    style: DunesTypography.sans(
                      fontSize: 12,
                      height: 1.5,
                      color: DunesColors.resolve(context, DunesColors.text2),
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

  Widget _pushInfoRow(
    BuildContext context,
    String k,
    String v, {
    bool highlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              k,
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.right,
              style: DunesTypography.sans(
                fontSize: 12,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
                color: highlight
                    ? DunesColors.resolve(context, DunesColors.accent)
                    : DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 详情填报区（历史名 TabsWrap；现已改为完整纵向展示，不再使用 Tab）。
class XfDetTabsWrap extends StatelessWidget {
  const XfDetTabsWrap({
    super.key,
    required this.bundle,
    required this.service,
    required this.showTrack,
    this.onOpenLinkedProposal,
  });

  final XflowDetailBundle bundle;
  final XflowService service;
  final bool showTrack;
  final OpenLinkedProposalCallback? onOpenLinkedProposal;

  @override
  Widget build(BuildContext context) {
    final cfg = bundle.detailConfig;
    var sections = buildSectionsByDetailConfig(
      bundle.fields,
      bundle.detail.formValues,
      cfg,
      bundle.detail,
    );
    if (sections.isEmpty) {
      sections = buildFieldSections(
        bundle.fields,
        bundle.detail.formValues,
        bundle.detail,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        XfDetCard(
          title: '填报内容',
          marginBottom: 10,
          child: XfDetFormSections(
            sections: sections,
            service: service,
            onOpenLinkedProposal: onOpenLinkedProposal,
          ),
        ),
        if (showTrack)
          XfDetCard(
            title: '审批进度',
            marginBottom: 10,
            child: XfDetTrackTimeline(bundle: bundle),
          ),
      ],
    );
  }
}

class XfDetFormSections extends StatelessWidget {
  const XfDetFormSections({
    super.key,
    required this.sections,
    required this.service,
    this.onOpenLinkedProposal,
  });

  final List<DetailSection> sections;
  final XflowService service;
  final OpenLinkedProposalCallback? onOpenLinkedProposal;

  @override
  Widget build(BuildContext context) {
    if (sections.isEmpty) {
      return Text(
        '暂无填报内容',
        style: DunesTypography.sans(
          fontSize: 12,
          color: DunesColors.resolve(context, DunesColors.text3),
          context: context,
        ),
      );
    }
    return Column(
      children: [
        for (var si = 0; si < sections.length; si++)
          _SectionBlock(
            section: sections[si],
            sectionIndex: si,
            service: service,
            onOpenLinkedProposal: onOpenLinkedProposal,
          ),
      ],
    );
  }
}

class _SectionBlock extends StatefulWidget {
  const _SectionBlock({
    required this.section,
    required this.sectionIndex,
    required this.service,
    this.onOpenLinkedProposal,
  });

  final DetailSection section;
  final int sectionIndex;
  final XflowService service;
  final OpenLinkedProposalCallback? onOpenLinkedProposal;

  @override
  State<_SectionBlock> createState() => _SectionBlockState();
}

class _SectionBlockState extends State<_SectionBlock> {
  /// 详情默认全部展开，不再折叠「展开剩余 N 项」。
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final items = widget.section.items;
    final visible = _expanded ? items : items.take(detailPreviewLimit).toList();
    final hiddenCount = _expanded ? 0 : items.length - visible.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 13,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFF8064E6),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.section.title,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF292531),
                    ),
                    context: context,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFF1EEFB),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${items.length} 项',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF7054D8),
                    ),
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final item in visible)
            item.expandable
                ? XfDetKvExpand(item: item, service: widget.service)
                : Builder(
                    builder: (context) {
                      final linkedId = item.field.type == 'proposal'
                          ? parseLinkedProposalId(item.rawValue)
                          : 0;
                      final canOpen =
                          linkedId > 0 && widget.onOpenLinkedProposal != null;
                      return XfDetKv(
                        label: item.label,
                        value: item.value,
                        linkStyle: canOpen,
                        onTap: canOpen
                            ? () => widget.onOpenLinkedProposal!(
                                linkedId,
                                parseLinkedProposalSource(item.rawValue),
                                parseLinkedProposalBusinessType(item.rawValue),
                              )
                            : null,
                      );
                    },
                  ),
          if (hiddenCount > 0)
            TextButton(
              onPressed: () => setState(() => _expanded = true),
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(vertical: 9),
                foregroundColor: DunesColors.resolve(
                  context,
                  DunesColors.accentDeep,
                ),
                backgroundColor: DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  '展开剩余 $hiddenCount 项',
                  textAlign: TextAlign.center,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

class XfDetKv extends StatelessWidget {
  const XfDetKv({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.linkStyle = false,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool linkStyle;

  @override
  Widget build(BuildContext context) {
    final text = formatDetailPlainText(value);
    final long = !linkStyle && isLongDetailPlainText(text);
    final accent = DunesColors.resolve(context, const Color(0xFF7054D8));
    final valueStyle =
        DunesTypography.sans(
          fontSize: 13,
          height: long ? 1.45 : 1.35,
          fontWeight: long ? FontWeight.w500 : FontWeight.w600,
          color: linkStyle
              ? accent
              : DunesColors.resolve(context, DunesColors.text),
          context: context,
        ).copyWith(
          decoration: linkStyle
              ? TextDecoration.underline
              : TextDecoration.none,
          decorationColor: linkStyle ? accent : null,
        );
    final labelStyle = DunesTypography.sans(
      fontSize: 12,
      color: DunesColors.resolve(context, const Color(0xFF8D879A)),
      context: context,
    );
    final body = Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(0, long ? 8 : 7, 0, long ? 10 : 7),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              const Color(0xFFF1EEF6),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: long
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(label, style: labelStyle),
                const SizedBox(height: 2),
                SelectableText(
                  text,
                  textAlign: TextAlign.left,
                  style: valueStyle,
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 72, child: Text(label, style: labelStyle)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    textAlign: TextAlign.right,
                    style: valueStyle,
                  ),
                ),
              ],
            ),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: body),
    );
  }
}

class XfDetKvExpand extends StatefulWidget {
  const XfDetKvExpand({super.key, required this.item, required this.service});

  final DetailFieldItem item;
  final XflowService service;

  @override
  State<XfDetKvExpand> createState() => _XfDetKvExpandState();
}

class _XfDetKvExpandState extends State<XfDetKvExpand> {
  /// 明细 / 附件等可展开项默认打开。
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              const Color(0xFFF1EEF6),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 72,
                    child: Text(
                      widget.item.label,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF8D879A),
                        ),
                        context: context,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.item.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: DunesTypography.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF292531),
                        ),
                        context: context,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more,
                      size: 16,
                      color: DunesColors.resolveNullable(
                        context,
                        const Color(0xFF8D879A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ExpandBody(item: widget.item, service: widget.service),
            ),
        ],
      ),
    );
  }
}

class _ExpandBody extends StatelessWidget {
  const _ExpandBody({required this.item, required this.service});

  final DetailFieldItem item;
  final XflowService service;

  @override
  Widget build(BuildContext context) {
    if (item.field.type == 'upload') {
      final files = normalizeUploadItems(
        item.rawValue,
      ).where((e) => e['status'] != 'error').toList(growable: false);
      if (xflowIsInvoiceField(item.field)) {
        return XfDetInvoiceList(items: files, service: service);
      }
      return XfDetFileList(items: files, service: service);
    }
    if (item.field.type == 'billCascade') {
      final cfg = XflowBillCascadeConfig.fromField(item.field.raw);
      return XfDetBillCascadeList(
        rows: xflowBillSelectedList(item.rawValue),
        remainingKind: cfg.remainingKind,
        billDirection: cfg.billDirection,
      );
    }
    if (item.field.isCardDynamicList) {
      return XfDetRepeatableGroups(
        field: item.field,
        rows: normalizeDynamicListValue(item.rawValue),
        service: service,
      );
    }
    return XfDetTable(
      field: item.field,
      rows: normalizeDynamicListValue(item.rawValue),
    );
  }
}

class XfDetBillCascadeList extends StatelessWidget {
  const XfDetBillCascadeList({
    super.key,
    required this.rows,
    required this.remainingKind,
    required this.billDirection,
  });

  final List<Map<String, dynamic>> rows;
  final String remainingKind;
  final String billDirection;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty && !rows.any((row) => row['_billRefreshState'] == 'unavailable'))
          Padding(padding: const EdgeInsets.only(bottom: 10), child: XflowBillAmountSummary(rows: rows, remainingKind: remainingKind, billDirection: billDirection)),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  xflowBillLabelOf(row),
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
                if (row['_billRefreshState'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    row['_billRefreshState'] == 'updated'
                        ? '账单信息已更新'
                        : '未更新，显示提交时数据',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(
                        context,
                        row['_billRefreshState'] == 'updated'
                            ? DunesColors.green
                            : DunesColors.amber,
                      ),
                      context: context,
                    ),
                  ),
                ],
                if (xflowBillTypeProjectLine(row).isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    xflowBillTypeProjectLine(row),
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                XflowBillAmountGrid(
                  row: row,
                  remainingKind: remainingKind,
                  billDirection: billDirection,
                  compact: true,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class XfDetRepeatableGroups extends StatelessWidget {
  const XfDetRepeatableGroups({
    super.key,
    required this.field,
    required this.rows,
    required this.service,
  });

  final XflowField field;
  final List<Map<String, dynamic>> rows;
  final XflowService service;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        '暂无明细',
        style: DunesTypography.sans(
          fontSize: 11,
          color: DunesColors.resolve(context, DunesColors.text3),
          context: context,
        ),
      );
    }
    final cols = field.columnsAsFields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++)
          _groupCard(
            context,
            [
              for (final col in cols)
                // 条件列被隐藏时提交会清掉值，详情不再显示一行「—」。
                if ('${col.raw['visibleWhen'] ?? ''}'.trim().isEmpty ||
                    xflowValueFilled(rows[i][col.key]))
                  col,
            ],
            rows[i],
            '${field.itemTitle}${i + 1}',
          ),
      ],
    );
  }

  Widget _groupCard(
    BuildContext context,
    List<XflowField> cols,
    Map<String, dynamic> row,
    String title,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              title,
              style: DunesTypography.sans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
          ),
          for (final col in cols)
            if (col.type == 'upload')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      col.label.isEmpty ? col.key : col.label,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                    const SizedBox(height: 6),
                    XfDetFileList(
                      items: normalizeUploadItems(row[col.key])
                          .where((e) => e['status'] != 'error')
                          .toList(growable: false),
                      service: service,
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 88,
                      child: Text(
                        col.label.isEmpty ? col.key : col.label,
                        style: DunesTypography.sans(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        formatGroupCellDisplay(col, row),
                        style: DunesTypography.sans(
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          height: 1.45,
                          context: context,
                        ),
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

class XfDetTable extends StatelessWidget {
  const XfDetTable({
    super.key,
    required this.field,
    required this.rows,
    this.nested = false,
  });

  final XflowField field;
  final List<Map<String, dynamic>> rows;
  final bool nested;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        '暂无明细',
        style: DunesTypography.sans(
          fontSize: 11,
          color: DunesColors.resolve(context, DunesColors.text3),
          context: context,
        ),
      );
    }
    final cols = inferColumns(rows, field);
    if (cols.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          border: Border.all(
            color: DunesColors.resolve(
              context,
              DunesColors.borderSoft,
              role: DunesColorRole.border,
            ),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          const JsonEncoder.withIndent('  ').convert(rows),
          style: DunesTypography.mono(
            fontSize: 11,
            height: 1.5,
            context: context,
          ),
        ),
      );
    }
    final nestedKey = (field.raw['nestedKey'] ?? 'items').toString();
    final nestedCols = field.raw['nestedColumns'] is List
        ? (field.raw['nestedColumns'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headerRow(context, cols),
        for (final row in rows) ...[
          _dataRow(context, cols, row),
          if (row[nestedKey] is List && (row[nestedKey] as List).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
              child: XfDetTable(
                nested: true,
                field: XflowField(
                  key: field.key,
                  type: 'dynamicList',
                  label: '',
                  placeholder: '',
                  required: false,
                  readonly: true,
                  options: const [],
                  children: const [],
                  raw: {'columns': nestedCols},
                ),
                rows: (row[nestedKey] as List)
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList(growable: false),
              ),
            ),
        ],
      ],
    );

    if (nested) return content;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _headerRow(BuildContext context, List<Map<String, dynamic>> cols) {
    return Container(
      color: DunesColors.resolveNullable(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final col in cols)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  (col['label'] ?? col['key'] ?? '').toString(),
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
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

  Widget _dataRow(
    BuildContext context,
    List<Map<String, dynamic>> cols,
    Map<String, dynamic> row,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              DunesColors.borderSoft.withValues(alpha: 0.7),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final col in cols)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  formatCellDisplay(row[col['key']], col, row),
                  style: DunesTypography.sans(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    height: 1.45,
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

/// 审批页面的发票：识别结果逐张列出；识别不了的（扫描件、图片版 PDF）醒目提示审批人人工核对。
class XfDetInvoiceList extends StatelessWidget {
  const XfDetInvoiceList({
    super.key,
    required this.items,
    required this.service,
  });

  final List<Map<String, dynamic>> items;
  final XflowService service;

  @override
  Widget build(BuildContext context) {
    final summary = xflowInvoiceSummary(items);
    final unrecognized = [
      for (final item in items)
        if (xflowInvoiceUnrecognized(item)) xflowAttachmentFileName(item),
    ];
    const warn = Color(0xFFB45309);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unrecognized.isNotEmpty)
          Container(
            key: const Key('xflow-invoice-unrecognized-banner'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                const Color(0xFFFFF7E6),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  const Color(0x66F59E0B),
                  role: DunesColorRole.border,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: DunesColors.resolve(context, warn),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${unrecognized.length} 张发票未能自动识别（可能是扫描件或图片版 PDF），'
                    '金额没有计入发票合计，请打开文件人工核对：${unrecognized.join('、')}',
                    style: DunesTypography.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                      color: DunesColors.resolve(context, warn),
                      context: context,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final item in items)
          if (!xflowInvoiceUnrecognized(item) &&
              xflowInvoiceLine(item).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                xflowInvoiceLine(item),
                style: DunesTypography.sans(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Text(
            '已识别 ${summary.count} 张，合计 ¥${summary.total.toStringAsFixed(2)}'
            '${summary.unrecognized > 0 ? ' · ${summary.unrecognized} 张未识别' : ''}',
            style: DunesTypography.sans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
        ),
        XfDetFileList(items: items, service: service),
      ],
    );
  }
}

class XfDetFileList extends StatelessWidget {
  const XfDetFileList({super.key, required this.items, required this.service});

  final List<Map<String, dynamic>> items;
  final XflowService service;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Text(
        '暂无文件',
        style: DunesTypography.sans(
          fontSize: 11,
          color: DunesColors.resolve(context, DunesColors.text3),
          context: context,
        ),
      );
    }
    return Column(
      children: [for (final it in items) _FileItem(item: it, service: service)],
    );
  }
}

class _FileItem extends StatefulWidget {
  const _FileItem({required this.item, required this.service});

  final Map<String, dynamic> item;
  final XflowService service;

  @override
  State<_FileItem> createState() => _FileItemState();
}

class _FileItemState extends State<_FileItem> {
  bool _busy = false;
  bool _downloaded = false;
  bool _statusChecked = false;

  Map<String, dynamic> get item => widget.item;
  XflowService get service => widget.service;

  String get _fileName => xflowAttachmentFileName(item);

  bool get _isImage => xflowItemIsImage(item, _fileName);
  bool get _isPdf => xflowItemIsPdf(item, _fileName);

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDownloaded());
  }

  @override
  void didUpdateWidget(covariant _FileItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = xflowAttachmentCacheKey(oldWidget.item);
    final nextKey = xflowAttachmentCacheKey(item);
    if (oldKey != nextKey ||
        xflowAttachmentFileName(oldWidget.item) != _fileName) {
      unawaited(_refreshDownloaded());
    }
  }

  Future<void> _refreshDownloaded() async {
    if (kIsWeb) {
      if (mounted) {
        setState(() {
          _downloaded = false;
          _statusChecked = true;
        });
      }
      return;
    }
    final ok = await isXflowAttachmentDownloaded(item);
    if (!mounted) return;
    setState(() {
      _downloaded = ok;
      _statusChecked = true;
    });
  }

  String _formatSize(dynamic bytes) {
    final n = (bytes is num) ? bytes.toInt() : int.tryParse('$bytes') ?? 0;
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _open(
    BuildContext context, {
    required bool preferPreview,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await openXflowAttachment(
        context: context,
        service: service,
        item: item,
        preferPreview: preferPreview,
      );
      await _refreshDownloaded();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(BuildContext context) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await downloadXflowAttachment(
        context: context,
        service: service,
        item: item,
        force: _downloaded,
        reveal: true,
      );
      if (path != null && path.isNotEmpty && mounted) {
        setState(() => _downloaded = true);
      } else {
        await _refreshDownloaded();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _openActionLabel {
    if (_busy) {
      return isDesktopCommOnly ? '打开中…' : '准备中…';
    }
    if (isDesktopCommOnly) return '打开';
    return '用其他应用打开';
  }

  String get _downloadActionLabel {
    if (_busy) return '处理中…';
    if (kIsWeb) return '下载';
    return _downloaded ? '重新下载' : '下载';
  }

  ButtonStyle get _fileActionStyle => TextButton.styleFrom(
    minimumSize: Size.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    final name = _fileName;
    final size = item['size'];
    final showPreview = !kIsWeb && !isDesktopCommOnly && (_isImage || _isPdf);
    final invoiceLine = xflowInvoiceLine(item);
    final metaParts = <String>[
      if (invoiceLine.isNotEmpty && invoiceLine != '正在识别发票…') invoiceLine,
      if (invoiceLine.isEmpty && item['invoiceUnrecognized'] == true) '未能识别金额',
      if (size != null) _formatSize(size),
      if (_statusChecked && _downloaded) '已下载',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              const Color(0xFFF1EEF6),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          _XflowFileThumb(item: item, service: service, fileName: name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    context: context,
                  ),
                ),
                if (metaParts.isNotEmpty)
                  Text(
                    metaParts.join(' · '),
                    style: DunesTypography.sans(
                      fontSize: 10,
                      color: _downloaded
                          ? DunesColors.resolve(
                              context,
                              const Color(0xFF3B82F6),
                            )
                          : DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
              ],
            ),
          ),
          if (showPreview)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _open(context, preferPreview: true),
              style: _fileActionStyle,
              child: const Text('预览', style: TextStyle(fontSize: 11)),
            ),
          if (!kIsWeb)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _open(context, preferPreview: false),
              style: _fileActionStyle,
              child: Text(
                _openActionLabel,
                style: const TextStyle(fontSize: 11),
              ),
            ),
          TextButton(
            onPressed: _busy ? null : () => _download(context),
            style: _fileActionStyle,
            child: Text(
              _downloadActionLabel,
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _XflowFileThumb extends StatefulWidget {
  const _XflowFileThumb({
    required this.item,
    required this.service,
    required this.fileName,
  });

  final Map<String, dynamic> item;
  final XflowService service;
  final String fileName;

  @override
  State<_XflowFileThumb> createState() => _XflowFileThumbState();
}

class _XflowFileThumbState extends State<_XflowFileThumb> {
  String? _url;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _XflowFileThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (xflowAttachmentCacheKey(oldWidget.item) !=
        xflowAttachmentCacheKey(widget.item)) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (isHrPrivateFile(widget.item) ||
        !xflowItemIsImage(widget.item, widget.fileName)) {
      return;
    }
    try {
      final url = await widget.service.resolveFileUrl(widget.item);
      if (!mounted || url.isEmpty) return;
      setState(() => _url = url);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_url != null && _url!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          _url!,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, error, stack) =>
              ChatFileTypeIcon(fileName: widget.fileName, size: 40),
        ),
      );
    }
    return ChatFileTypeIcon(fileName: widget.fileName, size: 40);
  }
}

class XfDetTrackTimeline extends StatelessWidget {
  const XfDetTrackTimeline({super.key, required this.bundle});

  final XflowDetailBundle bundle;

  @override
  Widget build(BuildContext context) {
    final detail = bundle.detail;
    final trail = bundle.trail;
    final steps = trail?.steps ?? const <XflowApprovalStep>[];
    final parallel = trail?.isParallel ?? false;
    final curStep = trail?.currentStep ?? 1;
    final curSteps = trail?.currentSteps.toSet() ?? const <int>{};
    final st = detail.status.toLowerCase();

    String assigneeName(XflowApprovalStep step) {
      if (step.assigneeId > 0 &&
          bundle.assigneeNames.containsKey(step.assigneeId)) {
        return bundle.assigneeNames[step.assigneeId]!;
      }
      if (step.assigneeName.isNotEmpty) return step.assigneeName;
      return '';
    }

    // 并行：未决步骤统一「待处理」，勿用 currentStep == 某一步单独高亮
    bool isCurrentTrackStep(XflowApprovalStep step) {
      if (parallel) return false;
      final flagged = step.isCurrent;
      if (flagged != null) return flagged;
      if (curSteps.isNotEmpty) return curSteps.contains(step.stepNo);
      return step.stepNo == curStep;
    }

    final rows = <XflowApprovalFlowTrackRowData>[
      XflowApprovalFlowTrackRowData(
        title: trailSubmitterLabel(detail, trail, bundle.assigneeNames),
        role: '提交人',
        time: fmtDetailTime(trail?.createdAtRaw ?? detail.raw['createdAt']),
        comment: trailSubmitterComment(detail),
        subComment: trailProxyInitiatorNote(detail),
        state: XflowApprovalFlowStepState.done,
      ),
    ];

    ({XflowApprovalFlowStepState state, String comment, String time}) paintStep(
      XflowApprovalStep step,
    ) {
      final decision = step.decision.toUpperCase();
      if (decision == 'APPROVED') {
        return (
          state: XflowApprovalFlowStepState.done,
          comment: step.comment.isEmpty ? '已通过' : step.comment,
          time: fmtDetailTime(step.decidedAtRaw),
        );
      }
      if (decision == 'REJECTED') {
        return (
          state: XflowApprovalFlowStepState.rejected,
          comment: step.comment.isEmpty ? '已驳回' : step.comment,
          time: fmtDetailTime(step.decidedAtRaw),
        );
      }
      if (st == 'pending' && isCurrentTrackStep(step)) {
        return (
          state: XflowApprovalFlowStepState.current,
          comment: '审批进行中',
          time: '当前处理',
        );
      }
      return (
        state: XflowApprovalFlowStepState.pending,
        comment: '待处理',
        time: '待处理',
      );
    }

    XflowApprovalFlowTrackRowData singleRow(XflowApprovalStep step) {
      final label = trailStepRole(step, bundle.stages);
      final who = assigneeName(step);
      final painted = paintStep(step);
      return XflowApprovalFlowTrackRowData(
        title: who.isNotEmpty ? who : label,
        role: who.isNotEmpty ? label : null,
        time: painted.time,
        comment: painted.comment,
        state: painted.state,
      );
    }

    var index = 0;
    while (index < steps.length) {
      final step = steps[index];
      if (step.isOrSign) {
        final group = <XflowApprovalStep>[step];
        var next = index + 1;
        while (next < steps.length &&
            steps[next].isOrSign &&
            steps[next].stepNo == step.stepNo) {
          group.add(steps[next]);
          next++;
        }
        if (group.length >= 2) {
          final peers = <XflowApprovalFlowTrackPeer>[];
          for (final member in group) {
            final painted = paintStep(member);
            final who = assigneeName(member);
            peers.add(
              XflowApprovalFlowTrackPeer(
                title: who.isNotEmpty
                    ? who
                    : trailStepRole(member, bundle.stages),
                comment: painted.comment,
                time: painted.time,
                state: painted.state,
              ),
            );
          }
          rows.add(
            XflowApprovalFlowTrackRowData(
              title: trailStepRole(step, bundle.stages),
              role: '或签',
              time: '',
              comment: '',
              state: _orSignGroupState(peers.map((peer) => peer.state)),
              peers: peers,
            ),
          );
          index = next;
          continue;
        }
      }
      rows.add(singleRow(step));
      index++;
    }

    if (st == 'approved') {
      rows.add(
        XflowApprovalFlowTrackRowData(
          title: '审批通过',
          time: fmtDetailTime(trail?.finishedAtRaw),
          comment: '全部节点已完成',
          state: XflowApprovalFlowStepState.done,
        ),
      );
    }

    return XflowApprovalFlowTrackSection(rows: rows, embedded: true);
  }
}

XflowApprovalFlowStepState _orSignGroupState(
  Iterable<XflowApprovalFlowStepState> states,
) {
  final list = states.toList(growable: false);
  final passed = list.contains(XflowApprovalFlowStepState.done);
  if (list.contains(XflowApprovalFlowStepState.rejected) && !passed) {
    return XflowApprovalFlowStepState.rejected;
  }
  if (passed) return XflowApprovalFlowStepState.done;
  if (list.contains(XflowApprovalFlowStepState.current)) {
    return XflowApprovalFlowStepState.current;
  }
  return XflowApprovalFlowStepState.pending;
}

class XfDetCcCard extends StatelessWidget {
  const XfDetCcCard({super.key, required this.ccList});

  final List<Map<String, dynamic>> ccList;

  @override
  Widget build(BuildContext context) {
    if (ccList.isEmpty) return const SizedBox.shrink();
    return XfDetCard(
      title: '知会 / 抄送 · ${ccList.length} 人',
      icon: Icons.notifications_outlined,
      child: Column(
        children: [
          for (var i = 0; i < ccList.length; i++)
            _CcRow(item: ccList[i], isLast: i == ccList.length - 1),
        ],
      ),
    );
  }
}

class _CcRow extends StatelessWidget {
  const _CcRow({required this.item, required this.isLast});

  final Map<String, dynamic> item;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '—').toString();
    final role = (item['role'] ?? '').toString();
    final dept = (item['dept'] ?? '').toString();
    final reasons = item['reasons'] is List
        ? (item['reasons'] as List)
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .join(' · ')
        : '';
    final metaParts = <String>[
      if (role.isNotEmpty) role,
      if (dept.isNotEmpty) dept,
      if (reasons.isNotEmpty) reasons,
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: isLast
          ? null
          : BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: DunesTypography.sans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              context: context,
            ),
          ),
          if (metaParts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                metaParts.join(' · '),
                style: DunesTypography.sans(
                  fontSize: 11,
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

/// 钉在列表下方、键盘上方，避免意见输入时「驳回 / 通过」被顶出屏幕。
class XfDetApproveDock extends StatelessWidget {
  const XfDetApproveDock({
    super.key,
    required this.onApprove,
    required this.onReject,
    this.onTransfer,
    this.compact = false,
  });

  final Future<void> Function(String comment) onApprove;
  final Future<void> Function(String comment) onReject;
  final Future<void> Function()? onTransfer;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ).withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              const Color(0xFFECEAF1),
              role: DunesColorRole.border,
            ).withValues(alpha: 0.9),
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 10, 14, compact ? 10 : 0),
        child: XfDetApproveCard(
          onApprove: onApprove,
          onReject: onReject,
          onTransfer: onTransfer,
          compact: compact,
        ),
      ),
    );
  }
}

class XfDetTaskDock extends StatelessWidget {
  const XfDetTaskDock({
    super.key,
    required this.item,
    required this.onComplete,
    this.busy = false,
  });

  final XflowProposalItem item;
  final Future<void> Function({bool? verifyPassed}) onComplete;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final action = (item.primaryAction ?? '').toUpperCase();
    final label = item.actionTitle ?? '办理';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgApp,
          role: DunesColorRole.surface,
        ),
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              DunesColors.borderSoft,
              role: DunesColorRole.border,
            ).withValues(alpha: 0.9),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: action == 'VERIFY_INVOICE'
            ? Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => onComplete(verifyPassed: false),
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
                      child: const Text('核验失败'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () => onComplete(verifyPassed: true),
                      child: const Text('核验通过'),
                    ),
                  ),
                ],
              )
            : SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: busy ? null : () => onComplete(),
                  child: Text(label),
                ),
              ),
      ),
    );
  }
}

class XfDetApproveCard extends StatefulWidget {
  const XfDetApproveCard({
    super.key,
    required this.onApprove,
    required this.onReject,
    this.onTransfer,
    this.compact = false,
  });

  final Future<void> Function(String comment) onApprove;
  final Future<void> Function(String comment) onReject;
  final Future<void> Function()? onTransfer;
  final bool compact;

  @override
  State<XfDetApproveCard> createState() => _XfDetApproveCardState();
}

class _XfDetApproveCardState extends State<XfDetApproveCard> {
  final _comment = TextEditingController();
  final _focusNode = FocusNode();
  bool _submitting = false;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (_focusNode.hasFocus && !_expanded) {
      setState(() => _expanded = true);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit(bool approve) async {
    if (_submitting) return;
    final text = _comment.text.trim();
    if (approve && text.isEmpty) {
      if (!_expanded) setState(() => _expanded = true);
      _focusNode.requestFocus();
      showDunesToast(context, '请填写审批意见', kind: DunesToastKind.error);
      return;
    }
    FocusScope.of(context).unfocus();
    final ok = approve ? await confirmApproveDecision(context) : true;
    if (!mounted) return;
    if (approve && !ok) return;
    var comment = text;
    if (!approve) {
      final reason = await confirmRejectDecision(context, initial: text);
      if (!mounted || reason == null) return;
      comment = reason;
    }
    setState(() => _submitting = true);
    try {
      if (approve) {
        await widget.onApprove(comment);
      } else {
        await widget.onReject(comment);
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '${approve ? '通过' : '驳回'}失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleTransfer() async {
    final fn = widget.onTransfer;
    if (fn == null || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await fn();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '转签失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _collapse() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _expanded = false);
  }

  @override
  Widget build(BuildContext context) {
    final showExpanded = _expanded || _focusNode.hasFocus;
    if (!showExpanded) {
      final hasDraft = _comment.text.trim().isNotEmpty;
      return Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _expanded = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _focusNode.requestFocus();
                });
              },
              borderRadius: BorderRadius.circular(13),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFF6F5FA),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFE4DEF5),
                      role: DunesColorRole.border,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_note_rounded,
                      size: 18,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hasDraft ? _comment.text.trim() : '填写审批意见...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12.5,
                          color: hasDraft
                              ? DunesColors.resolve(
                                  context,
                                  const Color(0xFF1A1829),
                                )
                              : DunesColors.resolve(context, DunesColors.text3),
                          context: context,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.onTransfer != null) ...[
            const SizedBox(width: 8),
            _ApvBtn(
              label: '转签',
              icon: Icons.swap_horiz_rounded,
              neutral: true,
              loading: _submitting,
              onPressed: _handleTransfer,
            ),
          ],
          const SizedBox(width: 8),
          _ApvBtn(
            label: '驳回',
            icon: Icons.close,
            reject: true,
            loading: _submitting,
            onPressed: () => _submit(false),
          ),
          const SizedBox(width: 6),
          _ApvBtn(
            label: '通过',
            icon: Icons.check,
            approve: true,
            loading: _submitting,
            onPressed: () => _submit(true),
          ),
        ],
      );
    }

    return XfDetCard(
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFAF9FD),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE4DEF5),
            role: DunesColorRole.border,
          ),
        ),
      ),
      title: '待您审批',
      icon: Icons.gavel_outlined,
      marginBottom: 0,
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(14, 10, 14, 10)
          : const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in const ['同意', '已核对通过', '请补充说明'])
                      InkWell(
                        onTap: () {
                          setState(() {
                            _comment.text = preset;
                            _comment.selection = TextSelection.collapsed(
                              offset: preset.length,
                            );
                          });
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0ECFA),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            preset,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4B3799),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              InkWell(
                onTap: _collapse,
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '收起',
                        style: DunesTypography.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text3),
                          context: context,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _comment,
            focusNode: _focusNode,
            minLines: widget.compact ? 1 : 2,
            maxLines: widget.compact ? 2 : 3,
            scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 88),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: '通过请填意见；驳回将在确认时填写原因',
              hintStyle: DunesTypography.sans(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
              filled: true,
              fillColor: DunesColors.resolve(
                context,
                Colors.white,
                role: DunesColorRole.surface,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFB4A5E8),
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: BorderSide(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFE5E1EE),
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (widget.onTransfer != null) ...[
                _ApvBtn(
                  label: '转签',
                  icon: Icons.swap_horiz_rounded,
                  neutral: true,
                  loading: _submitting,
                  onPressed: _handleTransfer,
                ),
                const SizedBox(width: 8),
              ],
              _ApvBtn(
                label: '驳回',
                icon: Icons.close,
                reject: true,
                loading: _submitting,
                onPressed: () => _submit(false),
              ),
              const SizedBox(width: 8),
              _ApvBtn(
                label: '通过',
                icon: Icons.check,
                approve: true,
                loading: _submitting,
                onPressed: () => _submit(true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApvBtn extends StatelessWidget {
  const _ApvBtn({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.approve = false,
    this.reject = false,
    this.neutral = false,
    this.loading = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool approve;
  final bool reject;
  final bool neutral;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final bg = approve
        ? DunesColors.resolve(
            context,
            const Color(0xFF7054D8),
            role: DunesColorRole.surface,
          )
        : DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          );
    final fg = approve
        ? DunesColors.resolve(context, Colors.white)
        : neutral
        ? DunesColors.resolve(context, const Color(0xFF4B3799))
        : DunesColors.resolve(context, DunesColors.coral);
    final border = approve
        ? DunesColors.resolve(
            context,
            const Color(0xFF7054D8),
            role: DunesColorRole.border,
          )
        : neutral
        ? DunesColors.resolve(
            context,
            const Color(0xFFD5CCF0),
            role: DunesColorRole.border,
          )
        : DunesColors.resolve(
            context,
            DunesColors.coral,
            role: DunesColorRole.border,
          );
    return Material(
      color: DunesColors.resolveNullable(
        context,
        bg,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: loading ? null : onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: loading
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 14,
                      color: DunesColors.resolveNullable(context, fg),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: fg,
                        context: context,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class XfDetActions extends StatelessWidget {
  const XfDetActions({
    super.key,
    required this.detail,
    required this.canReedit,
    this.canDeleteDraft = false,
    this.canWithdraw = false,
    this.onDelete,
    this.onPush,
    this.onInitiate,
    this.onReedit,
    this.onVoid,
    this.onWithdraw,
    this.onReturn,
    this.isDesignatedInitiator = false,
    this.isPusher = false,
  });

  final XflowProposalDetail detail;
  final bool canReedit;
  final bool canDeleteDraft;
  final bool canWithdraw;
  final VoidCallback? onDelete;
  final VoidCallback? onPush;
  final VoidCallback? onInitiate;
  final VoidCallback? onReedit;
  final VoidCallback? onVoid;
  final VoidCallback? onWithdraw;
  final VoidCallback? onReturn;
  final bool isDesignatedInitiator;
  final bool isPusher;

  @override
  Widget build(BuildContext context) {
    final st = detail.status.toLowerCase();
    final buttons = <Widget>[];

    // 草稿：创建人可删除 / 推送给同事。
    if (st == 'draft' && canDeleteDraft) {
      if (onDelete != null) {
        buttons.add(
          _ActBtn(
            label: '删除草稿',
            icon: Icons.delete_outline,
            danger: true,
            onPressed: onDelete!,
          ),
        );
      }
      if (onPush != null) {
        buttons.add(
          _ActBtn(
            label: '推送给业务负责人',
            icon: Icons.send_outlined,
            onPressed: onPush!,
          ),
        );
      }
    }
    // 已作废：创建人可删除（与草稿一致）。
    if (st == 'voided' && canDeleteDraft && onDelete != null) {
      buttons.add(
        _ActBtn(
          label: '删除',
          icon: Icons.delete_outline,
          danger: true,
          onPressed: onDelete!,
        ),
      );
    }
    // 待发起：仅代发起人(被推送人)可继续填写 / 提交审批 / 退回；推送人只读等待。
    if (st == 'pending_initiate' && isDesignatedInitiator) {
      if (onReedit != null) {
        buttons.add(
          _ActBtn(
            label: '继续填写',
            icon: Icons.edit_outlined,
            onPressed: onReedit!,
          ),
        );
      }
      if (onReturn != null) {
        buttons.add(
          _ActBtn(label: '退回给推送人', icon: Icons.undo, onPressed: onReturn!),
        );
      }
    }
    if (st == 'rejected' && canReedit) {
      if (onReedit != null) {
        buttons.add(
          _ActBtn(
            label: '重新填写并提交',
            icon: Icons.edit_outlined,
            primary: true,
            onPressed: onReedit!,
          ),
        );
      }
      if (onVoid != null) {
        buttons.add(
          _ActBtn(
            label: '作废',
            icon: Icons.delete_outline,
            danger: true,
            onPressed: onVoid!,
          ),
        );
      }
    }
    if (st == 'pending' && canWithdraw && onWithdraw != null) {
      buttons.add(
        _ActBtn(
          label: '撤回',
          icon: Icons.undo,
          danger: true,
          onPressed: onWithdraw!,
        ),
      );
    }

    if (buttons.isEmpty) {
      // 推送人在「待发起」阶段只读：提示等待代发起人处理。
      if (st == 'pending_initiate' && isPusher) {
        return Container(
          margin: const EdgeInsets.fromLTRB(0, 12, 0, 20),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              DunesColors.bgSoft,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Text(
            '已推送给代发起人，等待对方继续填写并提交审批；对方也可退回给你。',
            style: DunesTypography.sans(
              fontSize: 12,
              height: 1.5,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 20),
      child: Row(
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: buttons[i]),
          ],
        ],
      ),
    );
  }
}

class _ActBtn extends StatelessWidget {
  const _ActBtn({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    Color bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    Color fg = DunesColors.resolve(context, DunesColors.text);
    Color border = DunesColors.resolve(
      context,
      DunesColors.border,
      role: DunesColorRole.border,
    );
    if (primary) {
      bg = DunesColors.resolve(
        context,
        DunesColors.accent,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, Colors.white);
      border = DunesColors.resolve(
        context,
        DunesColors.accent,
        role: DunesColorRole.border,
      );
    } else if (danger) {
      bg = DunesColors.resolve(
        context,
        DunesColors.coral,
        role: DunesColorRole.surface,
      );
      fg = DunesColors.resolve(context, Colors.white);
      border = DunesColors.resolve(
        context,
        DunesColors.coral,
        role: DunesColorRole.border,
      );
    }
    return Material(
      color: DunesColors.resolveNullable(
        context,
        bg,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: DunesColors.resolveNullable(context, fg),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _StrExt on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

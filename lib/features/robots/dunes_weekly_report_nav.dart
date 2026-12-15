import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../funding_proposal/funding_proposal_overlay.dart';
import '../proposal_intake/proposal_intake_overlay.dart';
import '../tasks/native_task_detail_page.dart';

/// 从沙丘经营周报弹框跳转到关联任务或提案详情页。
Future<void> openDunesWeeklyReportLinkedDetail(
  BuildContext context, {
  required AuthSession session,
  int? taskId,
  int? proposalId,
  String proposalKind = '',
}) async {
  if (proposalId != null && proposalId > 0) {
    if (proposalKind.trim().toLowerCase() == 'funding') {
      await showFundingProposalOverlay(
        context: context,
        session: session,
        proposalId: proposalId,
      );
      return;
    }
    await showProposalIntakeOverlay(
      context: context,
      session: session,
      proposalId: proposalId,
    );
    return;
  }
  if (taskId != null && taskId > 0) {
    if (isDesktopCommOnly) {
      await showDialog<void>(
        context: context,
        builder: (dCtx) {
          final size = MediaQuery.sizeOf(dCtx);
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 36,
              vertical: 24,
            ),
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 860,
                maxHeight: size.height * 0.9,
              ),
              child: Material(
                color: DunesColors.resolve(
                  dCtx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: NativeTaskDetailView(
                  session: session,
                  taskId: taskId,
                  onBack: () => Navigator.of(dCtx).pop(),
                ),
              ),
            ),
          );
        },
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pCtx) => Scaffold(
          body: SafeArea(
            child: NativeTaskDetailView(
              session: session,
              taskId: taskId,
              onBack: () => Navigator.of(pCtx).pop(),
            ),
          ),
        ),
      ),
    );
  }
}

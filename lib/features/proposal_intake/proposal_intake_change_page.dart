import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import 'native_proposal_intake_page.dart';
import 'proposal_intake_models.dart';
import 'proposal_intake_overlay.dart';
import 'proposal_intake_service.dart';
import 'proposal_intake_ui.dart';

/// 打开提案变更。进行中的申请可编辑、复核、通知最终人；历史申请只读。
Future<void> showProposalIntakeChange({
  required BuildContext context,
  required AuthSession session,
  required int proposalId,
  ProposalIntakeService? service,
  int changeId = 0,
  bool startImmediately = false,
  ProposalIntakeRow? proposal,
  ProposalIntakeOptions? options,
  List<ProposalPerson> people = const [],
  List<ProposalContractChoice> contracts = const [],
}) {
  final resolved = service ?? ProposalIntakeService(session: session);
  final page = _ProposalChangeHost(
    session: session,
    service: resolved,
    proposalId: proposalId,
    changeId: changeId,
    startImmediately: startImmediately,
    proposal: proposal,
    options: options,
    people: people,
    contracts: contracts,
  );
  if (isDesktopCommOnly) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        final size = MediaQuery.sizeOf(ctx);
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 880,
              maxHeight: size.height * 0.9,
              minWidth: 560,
              minHeight: 420,
            ),
            child: Material(
              color: DunesColors.resolve(ctx, DunesColors.bgApp, role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: page,
            ),
          ),
        );
      },
    );
  }
  return Navigator.of(context).push<void>(
    CupertinoPageRoute<void>(
      builder: (ctx) => Material(
        color: DunesColors.resolve(ctx, DunesColors.bgApp, role: DunesColorRole.surface),
        child: SafeArea(child: page),
      ),
    ),
  );
}

class _ProposalChangeHost extends StatefulWidget {
  const _ProposalChangeHost({
    required this.session,
    required this.service,
    required this.proposalId,
    required this.changeId,
    required this.startImmediately,
    required this.proposal,
    required this.options,
    required this.people,
    required this.contracts,
  });

  final AuthSession session;
  final ProposalIntakeService service;
  final int proposalId;
  final int changeId;
  final bool startImmediately;
  final ProposalIntakeRow? proposal;
  final ProposalIntakeOptions? options;
  final List<ProposalPerson> people;
  final List<ProposalContractChoice> contracts;

  @override
  State<_ProposalChangeHost> createState() => _ProposalChangeHostState();
}

class _ProposalChangeHostState extends State<_ProposalChangeHost> {
  late int _proposalId = widget.proposalId;
  late int _changeId = widget.changeId;
  ProposalIntakeChangeList? _list;
  ProposalIntakeChange? _change;
  ProposalIntakeRow? _proposal;
  ProposalIntakeOptions? _options;
  late List<ProposalPerson> _people = widget.people;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  bool _askedStart = false;
  final Set<String> _expandedProducts = <String>{};

  int get _me => widget.session.userId;

  @override
  void initState() {
    super.initState();
    _proposal = widget.proposal;
    _options = widget.options;
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = _change == null;
      _error = null;
    });
    try {
      final list = await widget.service.fetchChanges(_proposalId);
      ProposalIntakeChange? selected;
      if (_changeId > 0) {
        selected = await widget.service.fetchChange(_changeId);
      } else {
        selected = list.active ?? (list.items.isEmpty ? null : list.items.first);
      }
      final proposal = _proposal ?? await widget.service.fetchDetail(_proposalId);
      final options = _options ?? await widget.service.fetchOptions();
      final people = _people.isEmpty ? await widget.service.fetchPeople() : _people;
      if (!mounted) return;
      setState(() {
        _list = list;
        _change = selected;
        _proposal = proposal;
        _options = options;
        _people = people;
        _loading = false;
      });
      if (widget.startImmediately && !_askedStart && selected == null && list.canStart) {
        _askedStart = true;
        await _start();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _reloadChange(ProposalIntakeChange change) async {
    if (!mounted) return;
    setState(() => _change = change);
    try {
      final list = await widget.service.fetchChanges(_proposalId);
      if (!mounted) return;
      setState(() => _list = list);
    } catch (_) {}
  }

  void _toast(String message, {bool error = false, List<String> notified = const []}) {
    final extra = notified.isEmpty ? '' : '已通知${notified.join('、')}';
    final text = [message, extra].where((e) => e.isNotEmpty).join('，');
    showProposalCenterToast(context, text, error: error);
  }

  Future<bool> _confirm(String title, String message, {String action = '确认'}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<bool> _run(Future<ProposalIntakeChange> Function() action, String done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final change = await action();
      if (!mounted) return false;
      await _reloadChange(change);
      _toast(done, notified: change.notified);
      return true;
    } catch (error) {
      if (!mounted) return false;
      _toast(friendlyErrorText(error), error: true);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final reason = await _askText(title: '发起变更', hint: '请填写变更原因', action: '发起');
    if (reason == null || reason.isEmpty || !mounted) return;
    await _run(
      () => widget.service.createChange(proposalId: _proposalId, reason: reason),
      '已发起变更，当前生效版本不变',
    );
  }

  Future<void> _saveReason() async {
    final change = _change;
    if (change == null) return;
    final reason = await _askText(
      title: '变更原因',
      hint: '请填写变更原因',
      initial: change.reason,
      action: '保存',
    );
    if (reason == null || reason.isEmpty || reason == change.reason) return;
    await _run(
      () => widget.service.saveChange(
        changeId: change.id,
        version: change.version,
        reason: reason,
      ),
      '已保存变更原因',
    );
  }

  Future<void> _editSubtitle() async {
    final change = _change;
    if (change == null || !change.canEditSubtitle) return;
    final value = await _askText(title: '填写子标题', hint: '请输入子标题（可留空）', action: '保存', initial: '${change.proposedForm['proposalSubtitle'] ?? ''}');
    if (value == null || !mounted) return;
    await _run(() => widget.service.saveChange(changeId: change.id, version: change.version, form: {'proposalSubtitle': value}), '子标题已保存到变更草稿');
  }

  Future<void> _submit() async {
    final change = _change;
    if (change == null) return;
    final ok = await _confirm(
      '提交复核',
      '只通知这次改动涉及的板块。全部通过前，现在生效的提案内容不变。',
      action: '提交',
    );
    if (!ok) return;
    await _run(() => widget.service.submitChange(change.id, change.version), '已提交复核');
  }

  Future<void> _cancel() async {
    final change = _change;
    if (change == null) return;
    final ok = await _confirm('撤销变更', '撤销后这次申请作废，生效版本不变。', action: '撤销');
    if (!ok) return;
    await _run(() => widget.service.cancelChange(change.id, change.version), '已撤销变更');
  }

  Future<void> _notifyFinal() async {
    final change = _change;
    if (change == null) return;
    final ok = await _confirm('通知最终人', '各板块已通过。通知后由最终确认人决定是否生效。');
    if (!ok) return;
    await _run(
      () => widget.service.notifyFinalChange(change.id, change.version),
      '已通知最终人',
    );
  }

  Future<void> _decide(bool approved) async {
    final change = _change;
    if (change == null) return;
    var comment = '';
    if (!approved) {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回提案变更',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    } else {
      final ok = await _confirm('确认通过', '通过后新内容立即生效，并留下一份快照。');
      if (!ok) return;
    }
    final ok = await _run(
      () => widget.service.decideChange(
        changeId: change.id,
        version: change.version,
        approved: approved,
        comment: comment,
      ),
      approved ? '提案变更已生效' : '已驳回，申请人可修改后重新提交',
    );
    if (ok && mounted) {
      await _advanceAfterFinalDecision();
    }
  }

  Future<void> _advanceAfterFinalDecision() async {
    try {
      final result = await widget.service.fetchList(
        actionable: true,
        pageSize: 100,
      );
      if (!mounted) return;
      final queue = result.items
          .where((row) => proposalIntakeStillActionableFor(row, _me))
          .toList(growable: false);
      final next = ProposalSkipTail.pick(
        items: queue,
        currentId: _proposalId,
        afterDecision: true,
      );
      if (next == null) {
        _toast('没有需要处理的提案了');
        Navigator.of(context).maybePop();
        return;
      }
      final nextChange = next.change;
      if (nextChange != null &&
          nextChange.id > 0 &&
          nextChange.myAction.trim().isNotEmpty) {
        setState(() {
          _proposalId = next.id;
          _changeId = nextChange.id;
          _proposal = null;
          _change = null;
          _list = null;
        });
        await _load();
        return;
      }
      final navigator = Navigator.of(context);
      navigator.pop();
      if (!navigator.mounted) return;
      unawaited(
        showProposalIntakeOverlay(
          context: navigator.context,
          session: widget.session,
          proposalId: next.id,
        ),
      );
    } catch (_) {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Future<void> _reviewSection(ProposalIntakeChangeSection section, bool approved) async {
    final change = _change;
    if (change == null) return;
    var comment = '';
    if (!approved) {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回${section.label}',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    }
    await _run(
      () => widget.service.reviewChange(
        changeId: change.id,
        version: change.version,
        section: section.section,
        approved: approved,
        comment: comment,
      ),
      approved ? '${section.label}已通过' : '已驳回申请人',
    );
  }

  Future<void> _reviewFinanceItems(bool approved) async {
    final change = _change;
    if (change == null) return;
    final pending = change.pendingFinanceItems;
    if (pending.isEmpty) return;
    List<String> keys = pending;
    var comment = '';
    if (approved) {
      final picked = await _pickFinanceItems(pending);
      if (picked == null || picked.isEmpty) return;
      keys = picked;
    } else {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回财务内容',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    }
    await _run(
      () => widget.service.reviewChange(
        changeId: change.id,
        version: change.version,
        section: 'financeItems',
        approved: approved,
        comment: comment,
        itemKeys: keys,
      ),
      approved ? '已通过所选财务字段' : '已驳回申请人',
    );
  }

  Future<List<String>?> _pickFinanceItems(List<String> pending) async {
    final selected = pending.toSet();
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('逐条复核财务'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final key in pending)
                    CheckboxListTile(
                      value: selected.contains(key),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(proposalIntakeChangeFieldLabel(key)),
                      onChanged: (value) => setLocal(() {
                        if (value == true) {
                          selected.add(key);
                        } else {
                          selected.remove(key);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, selected.toList()),
              child: const Text('通过所选'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _askText({
    required String title,
    required String hint,
    required String action,
    String initial = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _ReasonDialog(title: title, hint: hint, action: action, initial: initial),
    );
  }

  Future<void> _edit() async {
    final proposal = _proposal;
    final options = _options;
    var change = _change;
    if (proposal == null || options == null || change == null || !change.canEdit) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          body: ProposalIntakeForm(
            row: ProposalIntakeRow(
              id: proposal.id,
              code: proposal.code,
              title: proposal.title,
              kind: proposal.kind,
              status: 'filling',
              form: Map<String, dynamic>.from(change!.proposedForm),
              review: const {},
              createdBy: proposal.createdBy,
              createdAt: proposal.createdAt,
              updatedAt: proposal.updatedAt,
              version: proposal.version,
              stage: 'filling',
            ),
            session: widget.session,
            options: options,
            people: _people,
            contracts: widget.contracts,
            saving: false,
            service: widget.service,
            changeEdit: ProposalIntakeChangeEdit(
              change: change!,
              onSave: (form) async {
                final saved = await widget.service.saveChange(
                  changeId: change!.id,
                  version: change!.version,
                  reason: change!.reason,
                  form: form,
                );
                change = saved;
                return saved;
              },
              onSubmit: () async {
                final saved = await widget.service.submitChange(change!.id, change!.version);
                change = saved;
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              onCancel: change!.canCancel
                  ? () async {
                      final saved = await widget.service.cancelChange(change!.id, change!.version);
                      change = saved;
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    }
                  : null,
            ),
            onChanged: (_) {},
            onSaved: (_) {},
            onSubmit: (_) {},
            onError: (message) => showProposalCenterToast(ctx, message, error: true),
            onClose: () => Navigator.of(ctx).maybePop(),
          ),
        ),
      ),
    );
    if (change != null) await _reloadChange(change!);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _bar(),
        Expanded(child: _body()),
      ],
    );
  }

  Color _changeStatusColor(String status) => switch (status) {
    'approved' => DunesColors.resolve(context, DunesColors.green),
    'reviewing' || 'awaiting_submit' => DunesColors.resolve(context, DunesColors.amber),
    'pending_president' => DunesColors.resolve(context, DunesColors.brandPurple),
    'returned' => DunesColors.resolve(context, DunesColors.coral),
    _ => DunesColors.resolve(context, DunesColors.text3),
  };

  Color _sectionTagColor(String section) => switch (section) {
    'market' => DunesColors.resolve(context, DunesColors.brandPurple),
    'finance' || 'financeItems' => DunesColors.resolve(context, DunesColors.amber),
    'technology' => DunesColors.resolve(context, const Color(0xFF2B7FD9)),
    'purchaseContract' || 'salesContract' => DunesColors.resolve(context, DunesColors.green),
    _ => DunesColors.resolve(context, DunesColors.text2),
  };

  Widget _bar() {
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final code = _change?.proposalCode ?? _proposal?.code ?? '';
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface),
        border: Border(bottom: BorderSide(color: border, width: 0.8)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
          const SizedBox(width: 2),
          Text(
            '提案变更',
            style: DunesTypography.sans(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
          if (code.isNotEmpty) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: DunesColors.resolve(context, DunesColors.bgSoft, role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                code,
                style: DunesTypography.mono(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ),
          ],
          const Spacer(),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: DunesColors.resolve(context, Colors.red))),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final change = _change;
    if (change == null) return _empty();
    final visibleEvents = change.events
        .where((e) => e.event != 'saved')
        .toList(growable: false);
    final organized = proposalIntakeOrganizeDiff(change);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        _headline(change),
        const SizedBox(height: 12),
        ProposalChangeProgressStepper(
          status: change.status,
          sections: change.sections,
          affectedSections: change.affectedSections,
          reason: change.reason,
        ),
        if (_buildReviewerBanner(change) case final banner?) ...[
          const SizedBox(height: 12),
          banner,
        ],
        if (_hasActions(change)) ...[
          const SizedBox(height: 12),
          _actions(change),
        ],
        if (change.rejectRounds.isNotEmpty) ...[
          const SizedBox(height: 12),
          _rejects(change),
        ],
        const SizedBox(height: 18),
        _sectionTitle(
          '改动内容',
          icon: Icons.compare_arrows_rounded,
          badge: organized.isEmpty ? null : '${organized.totalCardCount} 项',
        ),
        if (organized.isEmpty)
          _emptySectionCard('暂无字段改动')
        else ...[
          for (final group in organized.productGroups) _productDiffCard(group),
          for (final item in organized.generalItems) _diffItem(item),
        ],
        const SizedBox(height: 16),
        _sectionTitle(
          '板块复核',
          icon: Icons.fact_check_outlined,
          badge: change.sections.isEmpty
              ? null
              : '${change.sections.where((s) => s.status == 'approved').length}/${change.sections.length}',
        ),
        if (change.sections.isEmpty)
          _emptySectionCard('提交复核后，这里将列出需要复核的板块')
        else
          _cardContainer(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < change.sections.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                    ),
                  _sectionTile(change.sections[i], change),
                ],
              ],
            ),
          ),
        if (change.myAction == 'change_review_finance') ...[
          const SizedBox(height: 10),
          _financeItemActions(change),
        ],
        if (visibleEvents.isNotEmpty) ...[
          const SizedBox(height: 18),
          _sectionTitle('变更记录', icon: Icons.history_rounded),
          _cardContainer(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              children: [
                for (var i = 0; i < visibleEvents.length; i++)
                  _eventTile(
                    visibleEvents[i],
                    isLast: i == visibleEvents.length - 1,
                  ),
              ],
            ),
          ),
        ],
        if ((_list?.items.length ?? 0) > 1) ...[
          const SizedBox(height: 18),
          _sectionTitle('其他申请', icon: Icons.layers_outlined),
          for (final item in _list!.items)
            if (item.id != change.id) _otherChangeTile(item),
        ],
      ],
    );
  }

  Widget _cardContainer({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
    Color? color,
    Color? borderColor,
  }) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color:
            color ??
            DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color:
              borderColor ??
              DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
        ),
      ),
      child: child,
    );
  }

  Widget _emptySectionCard(String text) {
    return _cardContainer(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Text(
        text,
        style: DunesTypography.sans(
          fontSize: 13,
          color: DunesColors.resolve(context, DunesColors.text3),
          context: context,
        ),
      ),
    );
  }

  Widget _otherChangeTile(ProposalIntakeChange item) {
    final statusColor = _changeStatusColor(item.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _busy
              ? null
              : () async {
                  final full = await widget.service.fetchChange(item.id);
                  if (mounted) setState(() => _change = full);
                },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  DunesColors.borderSoft,
                  role: DunesColorRole.border,
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      statusColor.withValues(alpha: 0.12),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    proposalIntakeChangeStatusLabel(item.status),
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                      context: context,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.reason.isEmpty ? '未填写原因' : item.reason,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                      ),
                      if (item.applicantName.isNotEmpty)
                        Text(
                          item.applicantName,
                          style: DunesTypography.sans(
                            fontSize: 11.5,
                            color: DunesColors.resolve(context, DunesColors.text3),
                            context: context,
                          ),
                        ),
                    ],
                  ),
                ),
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

  Widget _empty() {
    final canStart = _list?.canStart == true;
    final blocked = _list?.startBlockedReason ?? '';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.edit_note_rounded,
              size: 42,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(height: 10),
            Text(
              canStart ? '还没有变更申请' : (blocked.isEmpty ? '当前不能发起变更' : blocked),
              style: DunesTypography.sans(
                fontSize: 14,
                color: DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
            if (canStart) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: _busy ? null : _start, child: const Text('发起变更')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _headline(ProposalIntakeChange change) {
    final who = change.applicantName.isEmpty ? '申请人' : change.applicantName;
    final statusColor = _changeStatusColor(change.status);
    final isFinalized =
        change.status == 'approved' || change.status == 'cancelled';
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final amber = DunesColors.resolve(context, DunesColors.amber);

    return _cardContainer(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  change.proposalTitle.isEmpty ? '未命名提案' : change.proposalTitle,
                  style: DunesTypography.sans(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.text),
                    height: 1.35,
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    statusColor.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  proposalIntakeChangeStatusLabel(change.status),
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 6,
            children: [
              if (change.proposalCode.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tag_rounded, size: 13.5, color: muted),
                    const SizedBox(width: 4),
                    Text(
                      change.proposalCode,
                      style: DunesTypography.mono(
                        fontSize: 12,
                        color: muted,
                        context: context,
                      ),
                    ),
                  ],
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.person_outline_rounded, size: 14, color: muted),
                  const SizedBox(width: 4),
                  Text(
                    '申请人：$who',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      color: muted,
                      context: context,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                DunesColors.bgSoft,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '变更原因',
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    change.reason.isEmpty ? '未填写' : change.reason,
                    style: DunesTypography.sans(
                      fontSize: 13,
                      color: DunesColors.resolve(context, DunesColors.text),
                      height: 1.45,
                      context: context,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!isFinalized) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  amber.withValues(alpha: 0.08),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 15, color: amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '审核完成前，当前生效的仍是旧版本。',
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: amber,
                        context: context,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildReviewerBanner(ProposalIntakeChange change) {
    final action = change.myAction;
    if (action.isEmpty) return null;
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(9));

    if (action == 'change_review_finance') {
      final pending = change.pendingFinanceItems
          .map(proposalIntakeChangeFieldLabel)
          .join('、');
      return _cardContainer(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        color: DunesColors.resolveNullable(
          context,
          accent.withValues(alpha: 0.06),
          role: DunesColorRole.surface,
        ),
        borderColor: accent.withValues(alpha: 0.28),
        child: Row(
          children: [
            Icon(Icons.fact_check_outlined, size: 18, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '待你逐条复核财务变更',
                    style: DunesTypography.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                  if (pending.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '涉及：$pending',
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _busy ? null : () => _reviewFinanceItems(true),
              style: FilledButton.styleFrom(shape: shape),
              child: const Text('逐条通过'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _busy ? null : () => _reviewFinanceItems(false),
              style: OutlinedButton.styleFrom(
                shape: shape,
                foregroundColor: coral,
              ),
              child: const Text('驳回'),
            ),
          ],
        ),
      );
    }

    final reviewKey = proposalIntakeChangeReviewSection(action);
    if (reviewKey.isNotEmpty) {
      ProposalIntakeChangeSection? target;
      for (final s in change.sections) {
        if (s.section == reviewKey && s.pending) {
          target = s;
          break;
        }
      }
      final financeWaiting =
          reviewKey == 'finance' && change.pendingFinanceItems.isNotEmpty;
      if (target != null && !financeWaiting) {
        final sec = target;
        return _cardContainer(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          color: DunesColors.resolveNullable(
            context,
            accent.withValues(alpha: 0.06),
            role: DunesColorRole.surface,
          ),
          borderColor: accent.withValues(alpha: 0.28),
          child: Row(
            children: [
              Icon(Icons.fact_check_outlined, size: 18, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '待你复核「${sec.label}」变更内容',
                  style: DunesTypography.sans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _busy ? null : () => _reviewSection(sec, true),
                style: FilledButton.styleFrom(shape: shape),
                child: const Text('通过'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => _reviewSection(sec, false),
                style: OutlinedButton.styleFrom(
                  shape: shape,
                  foregroundColor: coral,
                ),
                child: const Text('驳回'),
              ),
            ],
          ),
        );
      }
    }
    return null;
  }

  bool _hasActions(ProposalIntakeChange change) =>
      change.canEdit ||
      change.canEditSubtitle ||
      change.myAction == 'change_notify_final' ||
      change.myAction == 'change_president_confirm' ||
      change.canCancel;

  Widget _actions(ProposalIntakeChange change) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final buttons = <Widget>[
      if (change.canEditSubtitle && !change.canEdit)
        OutlinedButton.icon(onPressed: _busy ? null : _editSubtitle, icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('填写子标题')),
      if (change.canEdit) ...[
        FilledButton.icon(
          onPressed: _busy ? null : _edit,
          icon: const Icon(Icons.edit_outlined, size: 16),
          label: const Text('编辑内容'),
          style: FilledButton.styleFrom(shape: shape),
        ),
        OutlinedButton(
          onPressed: _busy ? null : _saveReason,
          style: OutlinedButton.styleFrom(shape: shape),
          child: const Text('修改原因'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: const Icon(Icons.send_rounded, size: 15),
          label: const Text('提交复核'),
          style: FilledButton.styleFrom(shape: shape),
        ),
      ],
      if (change.myAction == 'change_notify_final')
        FilledButton.icon(
          onPressed: _busy ? null : _notifyFinal,
          icon: const Icon(Icons.notifications_active_outlined, size: 16),
          label: const Text('通知最终人'),
          style: FilledButton.styleFrom(shape: shape),
        ),
      if (change.myAction == 'change_president_confirm') ...[
        FilledButton.icon(
          onPressed: _busy ? null : () => _decide(true),
          icon: const Icon(Icons.check_rounded, size: 16),
          label: const Text('确认通过'),
          style: FilledButton.styleFrom(shape: shape),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => _decide(false),
          style: OutlinedButton.styleFrom(
            shape: shape,
            foregroundColor: DunesColors.resolve(context, DunesColors.coral),
          ),
          child: const Text('驳回'),
        ),
      ],
      if (change.canCancel)
        TextButton(
          onPressed: _busy ? null : _cancel,
          style: TextButton.styleFrom(
            foregroundColor: DunesColors.resolve(context, DunesColors.text3),
          ),
          child: const Text('撤销变更'),
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  Widget _rejects(ProposalIntakeChange change) {
    final coral = DunesColors.resolve(context, DunesColors.coral);
    return _cardContainer(
      padding: const EdgeInsets.all(12),
      color: DunesColors.resolveNullable(
        context,
        coral.withValues(alpha: 0.06),
        role: DunesColorRole.surface,
      ),
      borderColor: coral.withValues(alpha: 0.28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 16, color: coral),
              const SizedBox(width: 6),
              Text(
                '驳回记录',
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: coral,
                  context: context,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final round in change.rejectRounds.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                _rejectLine(round),
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  color: coral,
                  height: 1.45,
                  context: context,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _rejectLine(Map<String, dynamic> round) {
    if (round['presidentRejected'] == true) {
      final comment = '${round['presidentComment'] ?? ''}'.trim();
      return comment.isEmpty ? '最终人驳回了这一轮' : '最终人驳回：$comment';
    }
    final section = proposalIntakeChangeSectionLabel('${round['rejectSection'] ?? ''}');
    final comment = '${round['rejectComment'] ?? ''}'.trim();
    return comment.isEmpty ? '$section驳回了这一轮' : '$section驳回：$comment';
  }

  Widget _sectionTitle(String text, {IconData? icon, String? badge}) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: accent),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: DunesTypography.sans(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.brandPurpleSoft,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge,
                style: DunesTypography.sans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: accent,
                  context: context,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _productDiffCard(ProposalProductDiffGroup group) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final expanded = _expandedProducts.contains(group.productName);
    const categoryOrder = <String>['产品信息', '结算明细', '财务公式', '财务信息'];
    final byCategory = <String, List<ProposalProductDiffEntry>>{};
    for (final entry in group.entries) {
      byCategory
          .putIfAbsent(entry.category, () => <ProposalProductDiffEntry>[])
          .add(entry);
    }
    final categories = [
      for (final c in categoryOrder)
        if (byCategory.containsKey(c)) c,
      for (final c in byCategory.keys)
        if (!categoryOrder.contains(c)) c,
    ];
    final summaryText = [
      for (final c in categories) '$c ${byCategory[c]!.length} 项',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _cardContainer(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(13),
                bottom: expanded ? Radius.zero : const Radius.circular(13),
              ),
              onTap: () => setState(() {
                if (expanded) {
                  _expandedProducts.remove(group.productName);
                } else {
                  _expandedProducts.add(group.productName);
                }
              }),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    accent.withValues(alpha: expanded ? 0.06 : 0.03),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.vertical(
                    top: const Radius.circular(13),
                    bottom: expanded ? Radius.zero : const Radius.circular(13),
                  ),
                  border: expanded
                      ? Border(
                          bottom: BorderSide(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.borderSoft,
                              role: DunesColorRole.border,
                            ),
                          ),
                        )
                      : null,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 17, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.productName,
                            style: DunesTypography.sans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            summaryText,
                            style: DunesTypography.sans(
                              fontSize: 11.5,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (group.sections.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final sec in group.sections) _sectionPill(sec),
                        ],
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ],
                ),
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < categories.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      _productCategorySection(
                        category: categories[i],
                        entries: byCategory[categories[i]]!,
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

  Widget _productCategorySection({
    required String category,
    required List<ProposalProductDiffEntry> entries,
  }) {
    final icon = switch (category) {
      '结算明细' => Icons.receipt_long_outlined,
      '财务公式' => Icons.functions_rounded,
      '财务信息' => Icons.account_balance_wallet_outlined,
      _ => Icons.tune_rounded,
    };
    final muted = DunesColors.resolve(context, DunesColors.text2);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14.5, color: muted),
              const SizedBox(width: 6),
              Text(
                category,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: muted,
                  context: context,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${entries.length} 项',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Divider(
                  height: 1,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            _diffLeafRow(
              entries[i].leaf,
              parentKey: entries[i].sourceKey,
              stripGroup: false,
              overridePath: entries[i].subPath,
            ),
          ],
        ],
      ),
    );
  }

  Widget _diffItem(ProposalIntakeChangeDiffItem item) {
    final expanded = <ProposalIntakeChangeValueDiff>[
      for (final c in item.changes) ...proposalIntakeExpandDiffLeaves(c),
    ];
    final fieldLabel = proposalIntakeChangeFieldLabel(item.key);

    // 按父级路径分组，避免每一行都重复打印冗长前缀（如「产品名 · 结算明细 · 第1项」）
    final groups = <String, List<ProposalIntakeChangeValueDiff>>{};
    final groupOrder = <String>[];
    for (final leaf in expanded) {
      final sub = leaf.path.isNotEmpty && leaf.path.first == item.key
          ? leaf.path.skip(1).toList(growable: false)
          : leaf.path;
      final groupPath = sub.length > 1
          ? sub.sublist(0, sub.length - 1)
          : const <String>[];
      final groupTitle = groupPath.isEmpty
          ? ''
          : groupPath.map((seg) {
              final idx = int.tryParse(seg);
              if (idx != null) return '第${idx + 1}项';
              return proposalIntakeChangeFieldLabel(seg);
            }).join(' › ');
      if (!groups.containsKey(groupTitle)) {
        groups[groupTitle] = <ProposalIntakeChangeValueDiff>[];
        groupOrder.add(groupTitle);
      }
      groups[groupTitle]!.add(leaf);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _cardContainer(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    fieldLabel,
                    style: DunesTypography.sans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                ),
                if (item.sections.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final sec in item.sections)
                        _sectionPill(sec),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (var g = 0; g < groupOrder.length; g++) ...[
              if (g > 0) const SizedBox(height: 10),
              _diffGroupBlock(
                groupTitle: groupOrder[g],
                leaves: groups[groupOrder[g]]!,
                parentKey: item.key,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _diffGroupBlock({
    required String groupTitle,
    required List<ProposalIntakeChangeValueDiff> leaves,
    required String parentKey,
  }) {
    if (groupTitle.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < leaves.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  height: 1,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            _diffLeafRow(leaves[i], parentKey: parentKey, stripGroup: false),
          ],
        ],
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            groupTitle,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < leaves.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Divider(
                  height: 1,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
            _diffLeafRow(leaves[i], parentKey: parentKey, stripGroup: true),
          ],
        ],
      ),
    );
  }

  Widget _sectionPill(String section) {
    final color = _sectionTagColor(section);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          color.withValues(alpha: 0.10),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        proposalIntakeChangeSectionLabel(section),
        style: DunesTypography.sans(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
          context: context,
        ),
      ),
    );
  }

  Widget _diffLeafRow(
    ProposalIntakeChangeValueDiff leaf, {
    required String parentKey,
    required bool stripGroup,
    List<String>? overridePath,
  }) {
    final subPath =
        overridePath ??
        (leaf.path.isNotEmpty && leaf.path.first == parentKey
            ? leaf.path.skip(1).toList(growable: false)
            : leaf.path);
    final subLabel = subPath.isEmpty
        ? ''
        : stripGroup
        ? (() {
            final last = subPath.last;
            final idx = int.tryParse(last);
            return idx != null
                ? '第${idx + 1}项'
                : proposalIntakeChangeFieldLabel(last);
          })()
        : (() {
            // 如果唯一一段是数字索引（例如结算明细里的 0/1/2），转成「第1项」
            if (subPath.length == 1) {
              final idx = int.tryParse(subPath.first);
              if (idx != null) return '第${idx + 1}项';
            }
            return proposalIntakeChangePathLabel(subPath);
          })();
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final green = DunesColors.resolve(context, DunesColors.green);
    final catalog = _options?.resolvedFinanceFormulaCatalog;

    // 整条对象新增或删除（结算明细行优先用「我方 收/付 对方」直白卡片渲染）
    final isAddedMap = !leaf.oldExists && leaf.newValue is Map;
    final isRemovedMap = leaf.oldExists && !leaf.newExists && leaf.oldValue is Map;
    if (isAddedMap || isRemovedMap) {
      final rawMap = isAddedMap ? leaf.newValue : leaf.oldValue;
      final settlement = ProposalSettlementPlainSummary.tryParse(
        rawMap,
        formulaCatalog: catalog,
      );
      if (settlement != null) {
        return _settlementPlainCard(
          settlement,
          isAdded: isAddedMap,
          indexLabel: subLabel,
        );
      }
      final pairs = proposalIntakeMapSummaryPairs(
        rawMap,
        formulaCatalog: catalog,
      );
      if (pairs.isNotEmpty) {
        final accent = isAddedMap ? green : coral;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      accent.withValues(alpha: 0.14),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    isAddedMap ? '新增' : '删除',
                    style: DunesTypography.sans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      context: context,
                    ),
                  ),
                ),
                if (subLabel.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    subLabel,
                    style: DunesTypography.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 5,
              children: [
                for (final (k, v) in pairs)
                  RichText(
                    text: TextSpan(
                      style: DunesTypography.sans(
                        fontSize: 12.5,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                      children: [
                        TextSpan(
                          text: '$k：',
                          style: TextStyle(
                            color: DunesColors.resolve(context, DunesColors.text3),
                          ),
                        ),
                        TextSpan(
                          text: v,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: DunesColors.resolve(context, DunesColors.text),
                            decoration: isRemovedMap
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      }
    }

    final oldText = proposalIntakeChangeValueText(
      leaf.oldValue,
      exists: leaf.oldExists,
      formulaCatalog: catalog,
    );
    final newText = proposalIntakeChangeValueText(
      leaf.newValue,
      exists: leaf.newExists,
      formulaCatalog: catalog,
    );
    final isShort =
        !oldText.contains('\n') &&
        !newText.contains('\n') &&
        oldText.length <= 42 &&
        newText.length <= 42;

    if (isShort) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          if (subLabel.isNotEmpty)
            Text(
              subLabel,
              style: DunesTypography.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                coral.withValues(alpha: 0.09),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              oldText,
              style: DunesTypography.sans(
                fontSize: 12.5,
                color: coral,
                context: context,
              ).copyWith(
                decoration: oldText == '（空）'
                    ? null
                    : TextDecoration.lineThrough,
              ),
            ),
          ),
          Icon(
            Icons.arrow_forward_rounded,
            size: 14,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                green.withValues(alpha: 0.11),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              newText,
              style: DunesTypography.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: green,
                context: context,
              ),
            ),
          ),
        ],
      );
    }

    // 长文本 / 多行对比：按行标出增删差异，让复核人一眼看出改了哪一句
    final oldLines = oldText.split('\n');
    final newLines = newText.split('\n');
    final oldSet = oldLines.map((e) => e.trim()).toSet();
    final newSet = newLines.map((e) => e.trim()).toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (subLabel.isNotEmpty) ...[
          Text(
            subLabel,
            style: DunesTypography.sans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
          const SizedBox(height: 6),
        ],
        _longDiffBlock(
          tag: '变更前',
          accent: coral,
          lines: oldLines,
          isChanged: (line) => !newSet.contains(line.trim()),
          strikeChanged: false,
        ),
        const SizedBox(height: 8),
        _longDiffBlock(
          tag: '变更后',
          accent: green,
          lines: newLines,
          isChanged: (line) => !oldSet.contains(line.trim()),
          strikeChanged: false,
        ),
      ],
    );
  }

  Widget _settlementPlainCard(
    ProposalSettlementPlainSummary s, {
    required bool isAdded,
    required String indexLabel,
  }) {
    final green = DunesColors.resolve(context, DunesColors.green);
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final amber = DunesColors.resolve(context, DunesColors.amber);
    final actionAccent = isAdded ? green : coral;
    final flowColor = s.isPayable ? amber : green;
    final strike = !isAdded ? TextDecoration.lineThrough : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 5,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  actionAccent.withValues(alpha: 0.14),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                isAdded ? '新增' : '删除',
                style: DunesTypography.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: actionAccent,
                  context: context,
                ),
              ),
            ),
            if (s.ourParty.isNotEmpty)
              Text(
                s.ourParty,
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ).copyWith(decoration: strike),
              ),
            if (s.ourParty.isNotEmpty && s.counterparty.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    flowColor.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  s.directionLabel,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: flowColor,
                    context: context,
                  ),
                ),
              ),
            if (s.counterparty.isNotEmpty)
              Text(
                s.counterparty,
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ).copyWith(decoration: strike),
              ),
            if (s.billType.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.borderSoft,
                      role: DunesColorRole.border,
                    ),
                  ),
                ),
                child: Text(
                  s.billType,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    context: context,
                  ),
                ),
              ),
            if (s.ourParty.isEmpty && s.counterparty.isEmpty && indexLabel.isNotEmpty)
              Text(
                indexLabel,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
          ],
        ),
        if (s.details.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final detail in s.details)
                Text(
                  detail,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    context: context,
                  ).copyWith(decoration: strike),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _longDiffBlock({
    required String tag,
    required Color accent,
    required List<String> lines,
    required bool Function(String line) isChanged,
    required bool strikeChanged,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          accent.withValues(alpha: 0.045),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.20)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3.5, color: accent.withValues(alpha: 0.75)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 12, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tag,
                        style: DunesTypography.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final line in lines)
                        if (line.trim().isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 3),
                            padding: isChanged(line)
                                ? const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  )
                                : EdgeInsets.zero,
                            decoration: isChanged(line)
                                ? BoxDecoration(
                                    color: DunesColors.resolveNullable(
                                      context,
                                      accent.withValues(alpha: 0.11),
                                      role: DunesColorRole.surface,
                                    ),
                                    borderRadius: BorderRadius.circular(5),
                                  )
                                : null,
                            child: Text(
                              line,
                              style: DunesTypography.sans(
                                fontSize: 12.5,
                                height: 1.55,
                                fontWeight: isChanged(line)
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: isChanged(line)
                                    ? DunesColors.resolve(
                                        context,
                                        DunesColors.text,
                                      )
                                    : DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                context: context,
                              ).copyWith(
                                decoration: strikeChanged && isChanged(line)
                                    ? TextDecoration.lineThrough
                                    : null,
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
    );
  }

  Widget _sectionTile(ProposalIntakeChangeSection section, ProposalIntakeChange change) {
    final mine = section.pending && section.reviewerId == _me;
    final financeWaiting = section.section == 'finance' && change.pendingFinanceItems.isNotEmpty;
    final status = switch (section.status) {
      'approved' => '已通过',
      'rejected' => '已驳回',
      'pending' => financeWaiting ? '待财务逐条复核' : '待${section.reviewerRole.isEmpty ? '复核' : section.reviewerRole}',
      _ => '未开始',
    };
    final (icon, color) = switch (section.status) {
      'approved' => (
        Icons.check_circle_rounded,
        DunesColors.resolve(context, DunesColors.green),
      ),
      'rejected' => (
        Icons.cancel_rounded,
        DunesColors.resolve(context, DunesColors.coral),
      ),
      'pending' => (
        Icons.schedule_rounded,
        DunesColors.resolve(context, DunesColors.amber),
      ),
      _ => (
        Icons.radio_button_unchecked_rounded,
        DunesColors.resolve(context, DunesColors.text3),
      ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  section.label,
                  style: DunesTypography.sans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    color.withValues(alpha: 0.11),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          if (section.comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 25),
              child: Text(
                section.comment,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  height: 1.45,
                  context: context,
                ),
              ),
            ),
          ],
          if (mine && !financeWaiting) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 25),
              child: Row(
                children: [
                  FilledButton(
                    onPressed: _busy ? null : () => _reviewSection(section, true),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('通过'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _reviewSection(section, false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: DunesColors.resolve(context, DunesColors.coral),
                    ),
                    child: const Text('驳回'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _financeItemActions(ProposalIntakeChange change) {
    final pending = change.pendingFinanceItems.map(proposalIntakeChangeFieldLabel).join('、');
    final amber = DunesColors.resolve(context, DunesColors.amber);
    return _cardContainer(
      padding: const EdgeInsets.all(12),
      color: DunesColors.resolveNullable(
        context,
        amber.withValues(alpha: 0.06),
        role: DunesColorRole.surface,
      ),
      borderColor: amber.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '待逐条复核：$pending',
            style: DunesTypography.sans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton(
                onPressed: _busy ? null : () => _reviewFinanceItems(true),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  minimumSize: Size.zero,
                ),
                child: const Text('逐条通过'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => _reviewFinanceItems(false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  minimumSize: Size.zero,
                  foregroundColor: DunesColors.resolve(context, DunesColors.coral),
                ),
                child: const Text('驳回财务'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _eventTile(ProposalIntakeChangeEvent event, {required bool isLast}) {
    final who = event.actorName.isEmpty ? '' : event.actorName;
    final when = event.createdAt.length >= 16
        ? event.createdAt.substring(0, 16).replaceFirst('T', ' ')
        : event.createdAt;
    final label = proposalIntakeChangeEventLabel(event);
    final isReject = event.event.contains('rejected');
    final isApproved =
        event.event == 'president_approved' || event.event.contains('approved');
    final dotColor = isReject
        ? DunesColors.resolve(context, DunesColors.coral)
        : isApproved
        ? DunesColors.resolve(context, DunesColors.green)
        : DunesColors.resolve(context, DunesColors.brandPurple);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 6 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        label,
                        style: DunesTypography.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                      ),
                      if (who.isNotEmpty)
                        Text(
                          who,
                          style: DunesTypography.sans(
                            fontSize: 12,
                            color: DunesColors.resolve(context, DunesColors.text2),
                            context: context,
                          ),
                        ),
                      Text(
                        when,
                        style: DunesTypography.mono(
                          fontSize: 11,
                          color: DunesColors.resolve(context, DunesColors.text3),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                  if (event.comment.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      event.comment,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        height: 1.4,
                        context: context,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.hint,
    required this.action,
    required this.initial,
  });

  final String title;
  final String hint;
  final String action;
  final String initial;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// 提案变更 4 阶段可视化流程进度条：
/// 发起变更 → 板块复核（显示各板块审核人/状态） → 最终确认 → 变更生效。
class ProposalChangeProgressStepper extends StatelessWidget {
  const ProposalChangeProgressStepper({
    super.key,
    required this.status,
    this.sections = const [],
    this.affectedSections = const [],
    this.reason = '',
    this.compact = false,
  });

  final String status;
  final List<ProposalIntakeChangeSection> sections;
  final List<String> affectedSections;
  final String reason;
  final bool compact;

  int get _activeStep => switch (status) {
    'draft' || 'returned' => 0,
    'reviewing' => 1,
    'awaiting_submit' || 'pending_president' => 2,
    'approved' => 3,
    _ => 0,
  };

  bool get _isReturned => status == 'returned';
  bool get _isCancelled => status == 'cancelled';
  bool get _isApproved => status == 'approved';

  String _stageHint() {
    if (_isCancelled) return '本次变更申请已撤销，原提案内容未变动。';
    if (_isApproved) return '本次变更已完成终审并正式生效。';
    if (_isReturned) return '变更已被驳回，等待申请人修改后重新提交复核（当前仍执行旧版本）。';
    if (status == 'draft') return '变更处于草稿阶段，申请人提交后将流转至对应板块复核。';
    if (status == 'awaiting_submit') return '所有涉及板块已复核通过，待发起人通知最终人确认。';
    if (status == 'pending_president') return '各板块已复核通过，等待最终人确认生效（生效前仍执行旧版本）。';
    if (status == 'reviewing') {
      final pendingNames = [
        for (final s in sections)
          if (s.pending)
            s.reviewerName.trim().isNotEmpty
                ? '${s.label}（${s.reviewerName.trim()}）'
                : s.label,
      ];
      if (pendingNames.isNotEmpty) {
        return '正在等待 ${pendingNames.join('、')} 复核；变更生效前仍执行旧版本。';
      }
      if (affectedSections.isNotEmpty) {
        final names = affectedSections
            .map(proposalIntakeChangeSectionLabel)
            .join('、');
        return '正在进行板块复核（涉及：$names）；生效前仍执行旧版本。';
      }
      return '正在进行板块复核；变更生效前仍执行旧版本。';
    }
    return '变更进行中 · ${proposalIntakeChangeStatusLabel(status)}。';
  }

  @override
  Widget build(BuildContext context) {
    final green = DunesColors.resolve(context, DunesColors.green);
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    final amber = DunesColors.resolve(context, DunesColors.amber);
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final ink = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );

    final approvedSections = sections.where((s) => s.approved).length;
    final totalSections = sections.isNotEmpty
        ? sections.length
        : affectedSections.length;
    final reviewSub = totalSections > 0
        ? (sections.isNotEmpty
              ? '$approvedSections/$totalSections 已过'
              : '共 $totalSections 板块')
        : '板块确认';

    final steps = [
      (
        title: '发起变更',
        sub: _isReturned
            ? '已驳回'
            : status == 'draft'
            ? '编辑中'
            : '已提交',
      ),
      (title: '板块复核', sub: reviewSub),
      (
        title: '最终确认',
        sub: status == 'awaiting_submit'
            ? '待通知'
            : status == 'pending_president'
            ? '待审批'
            : _isApproved
            ? '已通过'
            : '待进入',
      ),
      (
        title: '变更生效',
        sub: _isApproved
            ? '已生效'
            : _isCancelled
            ? '已撤销'
            : '未生效',
      ),
    ];

    final activeIdx = _activeStep;
    final activeColor = _isCancelled
        ? muted
        : _isReturned
        ? coral
        : _isApproved
        ? green
        : purple;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isReturned
              ? coral.withValues(alpha: 0.35)
              : _isApproved
              ? green.withValues(alpha: 0.32)
              : border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timeline_rounded, size: 15, color: activeColor),
              const SizedBox(width: 6),
              Text(
                '变更流程进度',
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  context: context,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: activeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  proposalIntakeChangeStatusLabel(status),
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: activeColor,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 10 : 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: i == 0
                                ? const SizedBox.shrink()
                                : Container(
                                    height: 2,
                                    color: (!_isCancelled && i <= activeIdx)
                                        ? green.withValues(alpha: 0.7)
                                        : border,
                                  ),
                          ),
                          _stepDot(
                            index: i,
                            activeIdx: activeIdx,
                            green: green,
                            activeColor: activeColor,
                            border: border,
                            muted: muted,
                          ),
                          Expanded(
                            child: i == steps.length - 1
                                ? const SizedBox.shrink()
                                : Container(
                                    height: 2,
                                    color: (!_isCancelled && i < activeIdx)
                                        ? green.withValues(alpha: 0.7)
                                        : border,
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        steps[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 11.5,
                          fontWeight: i == activeIdx || _isApproved
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: i == activeIdx
                              ? activeColor
                              : (!_isCancelled && i < activeIdx)
                              ? ink
                              : muted,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        steps[i].sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 10.5,
                          color: i == activeIdx ? activeColor : muted,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (sections.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final sec in sections)
                  _sectionProgressChip(
                    context: context,
                    sec: sec,
                    green: green,
                    amber: amber,
                    coral: coral,
                    muted: muted,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            _stageHint(),
            style: DunesTypography.sans(
              fontSize: 11.5,
              height: 1.45,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepDot({
    required int index,
    required int activeIdx,
    required Color green,
    required Color activeColor,
    required Color border,
    required Color muted,
  }) {
    final done = !_isCancelled && (index < activeIdx || _isApproved);
    final current = !_isCancelled && !_isApproved && index == activeIdx;
    if (done) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: green, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
      );
    }
    if (current) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: activeColor.withValues(alpha: 0.14),
          shape: BoxShape.circle,
          border: Border.all(color: activeColor, width: 2),
        ),
        alignment: Alignment.center,
        child: Icon(
          _isReturned ? Icons.priority_high_rounded : Icons.circle,
          size: _isReturned ? 13 : 8,
          color: activeColor,
        ),
      );
    }
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: border.withValues(alpha: 0.4),
        shape: BoxShape.circle,
        border: Border.all(color: border, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Text(
        '${index + 1}',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: muted,
        ),
      ),
    );
  }

  Widget _sectionProgressChip({
    required BuildContext context,
    required ProposalIntakeChangeSection sec,
    required Color green,
    required Color amber,
    required Color coral,
    required Color muted,
  }) {
    final (Color fg, IconData icon, String stateText) = sec.approved
        ? (green, Icons.check_circle_rounded, '已通过')
        : sec.rejected
        ? (coral, Icons.cancel_rounded, '已驳回')
        : sec.pending
        ? (amber, Icons.schedule_rounded, '待复核')
        : (muted, Icons.radio_button_unchecked_rounded, '待进入');
    final who = sec.reviewerName.trim();
    final text = who.isEmpty
        ? '${sec.label} · $stateText'
        : '${sec.label}($who) · $stateText';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.25), width: 0.7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: fg),
          const SizedBox(width: 4),
          Text(
            text,
            style: DunesTypography.sans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fg,
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

/// 嵌入在「提案详情页」顶部的变更进度与一键审核卡片：
/// 不必再跳进变更详情页，直接在提案详情页即可看清完整流程进度并点击通过/驳回/通知最终人。
class ProposalInlineChangeCard extends StatefulWidget {
  const ProposalInlineChangeCard({
    super.key,
    required this.summary,
    required this.service,
    required this.onOpenDetail,
    required this.onChangeUpdated,
    this.onAfterFinalDecision,
    this.onError,
  });

  final ProposalIntakeChangeSummary summary;
  final ProposalIntakeService service;
  final VoidCallback onOpenDetail;
  final Future<void> Function() onChangeUpdated;
  final VoidCallback? onAfterFinalDecision;
  final ValueChanged<String>? onError;

  @override
  State<ProposalInlineChangeCard> createState() =>
      _ProposalInlineChangeCardState();
}

class _ProposalInlineChangeCardState extends State<ProposalInlineChangeCard> {
  ProposalIntakeChange? _detail;
  bool _loading = false;
  bool _busy = false;
  int _loadedId = 0;
  int _loadedVersion = 0;
  String _loadedStatus = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadDetail());
  }

  @override
  void didUpdateWidget(covariant ProposalInlineChangeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final s = widget.summary;
    if (s.id != _loadedId ||
        s.version != _loadedVersion ||
        s.status != _loadedStatus) {
      unawaited(_loadDetail());
    }
  }

  Future<void> _loadDetail() async {
    final s = widget.summary;
    if (s.id <= 0 || _loading) return;
    setState(() => _loading = true);
    try {
      final full = await widget.service.fetchChange(s.id);
      if (!mounted) return;
      setState(() {
        _detail = full;
        _loadedId = s.id;
        _loadedVersion = s.version;
        _loadedStatus = s.status;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<bool> _runAction(
    Future<ProposalIntakeChange> Function() task,
    String successToast,
  ) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final updated = await task();
      if (!mounted) return false;
      setState(() {
        _detail = updated;
        _loadedId = updated.id;
        _loadedVersion = updated.version;
        _loadedStatus = updated.status;
      });
      showProposalCenterToast(context, successToast);
      await widget.onChangeUpdated();
      return true;
    } catch (error) {
      final msg = friendlyErrorText(error);
      if (widget.onError != null) {
        widget.onError!(msg);
      } else if (mounted) {
        showProposalCenterToast(context, msg);
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDecide(bool approved) async {
    final change = _detail;
    final id = change?.id ?? widget.summary.id;
    final ver = change?.version ?? widget.summary.version;
    var comment = '';
    if (!approved) {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回提案变更',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    } else {
      final ok = await _confirm('确认通过变更', '通过后新内容将立即生效，并自动保留旧版本快照。');
      if (!ok) return;
    }
    final ok = await _runAction(
      () => widget.service.decideChange(
        changeId: id,
        version: ver,
        approved: approved,
        comment: comment,
      ),
      approved ? '提案变更已通过并生效' : '已驳回，申请人可修改后重新提交',
    );
    if (ok && mounted) {
      widget.onAfterFinalDecision?.call();
    }
  }

  Future<void> _handleReviewSection(String sectionKey, bool approved) async {
    final label = proposalIntakeChangeSectionLabel(sectionKey);
    final change = _detail;
    final id = change?.id ?? widget.summary.id;
    final ver = change?.version ?? widget.summary.version;
    var comment = '';
    if (!approved) {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回$label',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    } else {
      final ok = await _confirm('确认通过$label复核', '确认「$label」本次变更内容无误并通过？');
      if (!ok) return;
    }
    await _runAction(
      () => widget.service.reviewChange(
        changeId: id,
        version: ver,
        section: sectionKey,
        approved: approved,
        comment: comment,
      ),
      approved ? '$label复核已通过' : '已驳回申请人',
    );
  }

  Future<void> _handleReviewFinanceAll(bool approved) async {
    final change = _detail;
    if (change == null || change.pendingFinanceItems.isEmpty) {
      widget.onOpenDetail();
      return;
    }
    var comment = '';
    if (!approved) {
      final text = await showProposalRejectDialog(
        context: context,
        title: '驳回财务变更内容',
        hint: '请填写驳回意见',
      );
      if (text == null || text.trim().isEmpty) return;
      comment = text.trim();
    } else {
      final ok = await _confirm(
        '确认通过全部财务字段',
        '将一次性通过本次 ${change.pendingFinanceItems.length} 项待审财务改动；如需逐条勾选请点「查看改动明细」。',
      );
      if (!ok) return;
    }
    await _runAction(
      () => widget.service.reviewChange(
        changeId: change.id,
        version: change.version,
        section: 'financeItems',
        approved: approved,
        comment: comment,
        itemKeys: change.pendingFinanceItems,
      ),
      approved ? '已通过全部财务改动项' : '已驳回申请人',
    );
  }

  Future<void> _handleNotifyFinal() async {
    final change = _detail;
    final id = change?.id ?? widget.summary.id;
    final ver = change?.version ?? widget.summary.version;
    final ok = await _confirm('通知最终人', '将向最终审批人发送确认通知？');
    if (!ok) return;
    await _runAction(
      () => widget.service.notifyFinalChange(id, ver),
      '已通知最终人',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final detail = _detail;
    final status = detail?.status ?? s.status;
    final action = detail?.myAction ?? s.myAction;
    final reason = (detail?.reason ?? s.reason).trim();
    final diffCount = detail == null
        ? 0
        : proposalIntakeOrganizeDiff(detail).totalCardCount;
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    final coral = DunesColors.resolve(context, DunesColors.coral);
    final amber = DunesColors.resolve(context, DunesColors.amber);
    final ink = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text2);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );

    final reviewSection = proposalIntakeChangeReviewSection(action);
    final canApproveFinanceModule =
        reviewSection == 'finance' &&
        (detail == null || detail.pendingFinanceItems.isEmpty);
    final canApproveSimpleSection =
        reviewSection == 'market' ||
        reviewSection == 'technology' ||
        canApproveFinanceModule;
    final canApproveFinanceItems =
        action == 'change_review_finance' &&
        detail != null &&
        detail.pendingFinanceItems.isNotEmpty;
    final canPresidentDecide = action == 'change_president_confirm';
    final canNotifyFinal = action == 'change_notify_final';
    final hasDirectAction =
        canPresidentDecide ||
        canApproveSimpleSection ||
        canApproveFinanceItems ||
        canNotifyFinal;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            const Color(0xFFFAF8FF),
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: (hasDirectAction ? purple : amber).withValues(alpha: 0.34),
            width: 1,
          ),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (hasDirectAction ? purple : amber).withValues(
                      alpha: 0.14,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        hasDirectAction
                            ? Icons.fact_check_rounded
                            : Icons.compare_arrows_rounded,
                        size: 13,
                        color: hasDirectAction ? purple : amber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        hasDirectAction ? '待你审核变更' : '提案变更进行中',
                        style: DunesTypography.sans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: hasDirectAction ? purple : amber,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
                if (reason.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      reason,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: ink,
                        context: context,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                const SizedBox(width: 6),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                TextButton(
                  onPressed: widget.onOpenDetail,
                  style: TextButton.styleFrom(
                    foregroundColor: purple,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        diffCount > 0 ? '查看改动明细 ($diffCount项)' : '查看变更详情',
                        style: DunesTypography.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: purple,
                          context: context,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 16, color: purple),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ProposalChangeProgressStepper(
              status: status,
              sections: detail?.sections ?? const [],
              affectedSections: detail?.affectedSections ?? s.affectedSections,
              reason: reason,
              compact: true,
            ),
            if (hasDirectAction) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canPresidentDecide) ...[
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _handleDecide(true),
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: const Text('确认通过变更'),
                      style: FilledButton.styleFrom(shape: shape),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _handleDecide(false),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('驳回'),
                      style: OutlinedButton.styleFrom(
                        shape: shape,
                        foregroundColor: coral,
                      ),
                    ),
                  ] else if (canApproveSimpleSection) ...[
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _handleReviewSection(reviewSection, true),
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: Text(
                        '通过${proposalIntakeChangeSectionLabel(reviewSection)}复核',
                      ),
                      style: FilledButton.styleFrom(shape: shape),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _handleReviewSection(reviewSection, false),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('驳回'),
                      style: OutlinedButton.styleFrom(
                        shape: shape,
                        foregroundColor: coral,
                      ),
                    ),
                  ] else if (canApproveFinanceItems) ...[
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _handleReviewFinanceAll(true),
                      icon: const Icon(Icons.done_all_rounded, size: 16),
                      label: Text(
                        '全部通过财务项 (${detail.pendingFinanceItems.length})',
                      ),
                      style: FilledButton.styleFrom(shape: shape),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _handleReviewFinanceAll(false),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('驳回'),
                      style: OutlinedButton.styleFrom(
                        shape: shape,
                        foregroundColor: coral,
                      ),
                    ),
                  ] else if (canNotifyFinal) ...[
                    FilledButton.icon(
                      onPressed: _busy ? null : _handleNotifyFinal,
                      icon: const Icon(
                        Icons.notifications_active_outlined,
                        size: 16,
                      ),
                      label: const Text('通知最终人'),
                      style: FilledButton.styleFrom(shape: shape),
                    ),
                  ],
                  Text(
                    '可直接在此审核，也可点右上角核对逐字段差异',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: muted,
                      context: context,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

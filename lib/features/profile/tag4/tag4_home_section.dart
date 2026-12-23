import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_island.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../../core/widgets/dunes_month_picker.dart';
import '../../auth/auth_session.dart';
import '../../conversation/conversation_service.dart';
import '../../shell/dunes_toast.dart';
import 'tag4_dune_board.dart';
import 'tag4_models.dart';
import 'tag4_privacy_lock.dart';
import 'tag4_service.dart';
import 'tag4_view_as.dart';

/// 「我的」首页最上面的标签四沙丘图：打开就能看，不用点进标签四。
///
/// 默认显示权限内最大的视角（公司 > 团队 > 本人），金额默认打码。
/// 每组每人总表、甘特、工资条等仍在标签四页面，由 [onOpenFull] 进入。
class Tag4HomeSection extends StatefulWidget {
  const Tag4HomeSection({
    super.key,
    required this.session,
    required this.onOpenFull,
    this.refreshToken = 0,
  });

  final AuthSession session;
  final VoidCallback onOpenFull;

  /// 首页下拉刷新时加一，重新拉数据。
  final int refreshToken;

  @override
  State<Tag4HomeSection> createState() => _Tag4HomeSectionState();
}

class _Tag4HomeSectionState extends State<Tag4HomeSection>
    with WidgetsBindingObserver {
  late final Tag4Service _service = Tag4Service(widget.session);
  late final ConversationService _avatars = ConversationService(
    session: widget.session,
  );
  late final List<Tag4Perspective> _views = Tag4Service.resolveSessionAccess(
    widget.session,
  ).allowedPerspectives;
  late Tag4Perspective _view = _views.last;
  late DateTime _month;

  Tag4MonthSnapshot? _data;
  Tag4Subject? _subject;
  bool _canViewAs = false;
  bool _loading = true;
  bool _failed = false;
  int _request = 0;

  bool _unlocked = false;
  Timer? _lockTimer;

  bool get _masked =>
      !_unlocked ||
      !Tag4PrivacyLockStore.isSessionUnlocked(widget.session.userId);

  String get _monthKey =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = DateTime.now();
    // 和标签四页面一致：默认上个月，工资与绩效已归档。
    _month = DateTime(now.year, now.month - 1);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant Tag4HomeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      unawaited(_load(force: true));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _lock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lockTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final request = ++_request;
    final view = _view;
    final subject = view == Tag4Perspective.personal ? _subject : null;
    _loading = true;
    _failed = false;
    try {
      final snapshot = await _service.loadMonth(
        monthKey: _monthKey,
        perspective: view,
        viewAs: subject?.userId,
        forceRefresh: force,
      );
      if (!mounted || request != _request) return;
      // 组织接口没通时别的数据拼不出完整人数，按失败处理，不显示残缺的沙丘。
      final complete =
          view == Tag4Perspective.personal ||
          snapshot.loadedSources.contains('组织与四维证据');
      if (!snapshot.access.allows(view) || !complete) {
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }
      setState(() {
        _data = snapshot;
        _canViewAs = snapshot.access.canViewAs;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      if (subject != null) {
        showDunesToast(context, '没能打开 ${subject.name} 的视角，已回到自己');
        _switchTo(Tag4Perspective.personal);
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _switchTo(Tag4Perspective view, {Tag4Subject? subject}) {
    final target = subject?.userId == widget.session.userId ? null : subject;
    setState(() {
      _view = view;
      _subject = target;
      // 旧沙丘由沙丘组件自己留着，等新数据到了再飞过去。
      _data = null;
    });
    unawaited(_load());
  }

  void _selectView(Tag4Perspective view) {
    if (view == _view) return;
    HapticFeedback.selectionClick();
    _switchTo(view);
  }

  void _setMonth(DateTime month) {
    final now = DateTime.now();
    if (month.isAfter(DateTime(now.year, now.month)) ||
        month.isBefore(DateTime(2023)) ||
        month == _month) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _month = month;
      _data = null;
    });
    unawaited(_load());
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDunesMonthPicker(
      context: context,
      initialMonth: _month,
      firstMonth: DateTime(2023),
      lastMonth: DateTime(now.year, now.month),
      title: '选择标签四月份',
      accent: DunesColors.brandPurple,
    );
    if (picked == null || !mounted) return;
    _setMonth(DateTime(picked.year, picked.month));
  }

  Future<void> _pickSubject() async {
    final self = (widget.session.displayName ?? '').trim();
    final choice = await showTag4SubjectPicker(
      context,
      loadPeople: _service.loadSwitchablePeople,
      avatarService: _avatars,
      selfUserId: widget.session.userId,
      selfName: self.isEmpty ? '我' : self,
      currentUserId: _subject?.userId,
    );
    if (choice == null || !mounted) return;
    if (choice.subject?.userId == _subject?.userId) return;
    _switchTo(Tag4Perspective.personal, subject: choice.subject);
  }

  Future<void> _toggleMask() async {
    HapticFeedback.selectionClick();
    if (!_masked) {
      _lock();
      return;
    }
    final unlocked = await verifyOrSetupTag4PrivacyLock(
      context,
      session: widget.session,
    );
    if (!mounted || !unlocked) return;
    final remaining = Tag4PrivacyLockStore.remainingUnlockTime(
      widget.session.userId,
    );
    if (remaining == Duration.zero) return;
    _lockTimer?.cancel();
    _lockTimer = Timer(remaining, _lock);
    setState(() => _unlocked = true);
  }

  void _lock() {
    _lockTimer?.cancel();
    if (!_unlocked) return;
    Tag4PrivacyLockStore.lock(widget.session.userId);
    if (mounted) setState(() => _unlocked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(context),
        const SizedBox(height: 10),
        if (_failed) ...[_retry(context), const SizedBox(height: 8)],
        Tag4DuneBoard(
          perspective: _view,
          data: _data,
          loading: _loading,
          masked: _masked,
          embedded: true,
          selfUserId: widget.session.userId,
          avatarService: _avatars,
          loadYear: (perspective, onProgress) => _service.loadYear(
            year: _month.year,
            perspective: perspective,
            onProgress: onProgress,
          ),
          onViewAs: _canViewAs
              ? (member) => _switchTo(
                  Tag4Perspective.personal,
                  subject: Tag4Subject(
                    userId: member.userId,
                    name: member.name,
                    department: member.department,
                    title: member.role,
                    avatarPreset: member.avatarPreset,
                    avatarObjectKey: member.avatarObjectKey,
                    avatarUrl: member.avatarUrl,
                  ),
                )
              : null,
          subjectBar: _canViewAs || _subject != null
              ? Tag4SubjectBar(
                  subject: _subject,
                  onPick: () => unawaited(_pickSubject()),
                  onReset: () => _switchTo(Tag4Perspective.personal),
                )
              : null,
        ),
      ],
    );
  }

  Widget _retry(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          '标签四数据没有加载出来',
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      TextButton(
        onPressed: () {
          setState(() {
            _loading = true;
            _failed = false;
          });
          unawaited(_load(force: true));
        },
        child: const Text('重试'),
      ),
    ],
  );

  Widget _toolbar(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF5A458F);
    final fill = dark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFEEEAF7);
    final now = DateTime.now();
    final canNext = _month.isBefore(DateTime(now.year, now.month));

    Widget icon(IconData data, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(data, size: 19),
          color: ink,
          disabledColor: ink.withValues(alpha: 0.3),
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          padding: EdgeInsets.zero,
        );

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_views.length > 1)
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (final view in _views) _viewTab(view, dark)],
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon(
                Icons.chevron_left_rounded,
                '上个月',
                () => _setMonth(DateTime(_month.year, _month.month - 1)),
              ),
              TextButton(
                onPressed: () => unawaited(_pickMonth()),
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: Text(
                  _monthKey,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              icon(
                Icons.chevron_right_rounded,
                '下个月',
                canNext
                    ? () => _setMonth(DateTime(_month.year, _month.month + 1))
                    : null,
              ),
              icon(
                _masked
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                _masked ? '验证后显示金额' : '隐藏金额',
                () => unawaited(_toggleMask()),
              ),
              icon(
                Icons.open_in_full_rounded,
                '总表、甘特、工资条',
                widget.onOpenFull,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _viewTab(Tag4Perspective view, bool dark) {
    final on = view == _view;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectView(view),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            gradient: on ? kDunesIslandPillGradient : null,
            borderRadius: BorderRadius.circular(11),
            boxShadow: on ? kDunesIslandPillShadow : null,
          ),
          child: Text(
            switch (view) {
              Tag4Perspective.personal => '员工本人',
              Tag4Perspective.manager => '主管团队',
              Tag4Perspective.executive => '公司视角',
            },
            style: TextStyle(
              fontSize: 13,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on
                  ? Colors.white
                  : (dark ? Colors.white70 : const Color(0xFF5D5674)),
            ),
          ),
        ),
      ),
    );
  }
}

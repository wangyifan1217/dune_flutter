import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_island.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../../core/widgets/dunes_month_picker.dart';
import '../../auth/auth_session.dart';
import '../../contacts/contact_models.dart';
import '../../conversation/conversation_service.dart';
import '../../shell/dunes_toast.dart';
import 'tag4_dune_board.dart';
import 'tag4_finder.dart';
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

  /// 看过的视角和月份留在内存里，切回来不再等。只在这个页面活着时有效。
  static const Duration _freshFor = Duration(minutes: 5);
  static const int _maxRecent = 12;
  final Tag4Finder _finder = Tag4Finder();
  final Map<
    (Tag4Perspective, String, int?),
    ({Tag4MonthSnapshot data, DateTime at})
  >
  _recent = {};

  /// 公司视角第一次打开时先摆出来的头像。
  List<NativeContact> _preview = const [];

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
    if (_view == Tag4Perspective.executive) unawaited(_loadPreview());
  }

  /// 通讯录比算分快得多，而且和 [_load] 共用同一次请求。
  Future<void> _loadPreview() async {
    try {
      final people = await _service.loadSwitchablePeople();
      if (!mounted || _data != null || _view != Tag4Perspective.executive) {
        return;
      }
      setState(() => _preview = people);
    } catch (_) {
      // 拿不到就继续显示「正在堆沙丘」。
    }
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
    _finder.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final request = ++_request;
    final view = _view;
    final subject = view == Tag4Perspective.personal ? _subject : null;
    final key = (view, _monthKey, subject?.userId);
    if (force) _recent.clear();
    final recent = _recent[key];
    if (recent != null && DateTime.now().difference(recent.at) < _freshFor) {
      setState(() => _show(recent.data));
      unawaited(_warmOthers(request));
      return;
    }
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
      if (!_usable(snapshot, view)) {
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }
      _remember(key, snapshot);
      setState(() => _show(snapshot));
      unawaited(_warmOthers(request));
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

  // 组织接口没通时别的数据拼不出完整人数，按失败处理，不显示残缺的沙丘。
  bool _usable(Tag4MonthSnapshot snapshot, Tag4Perspective view) =>
      snapshot.access.allows(view) &&
      (view == Tag4Perspective.personal ||
          snapshot.loadedSources.contains('组织与四维证据'));

  void _show(Tag4MonthSnapshot snapshot) {
    _data = snapshot;
    _canViewAs = snapshot.access.canViewAs;
    _loading = false;
    _failed = false;
  }

  void _remember(
    (Tag4Perspective, String, int?) key,
    Tag4MonthSnapshot snapshot,
  ) {
    _recent.remove(key);
    _recent[key] = (data: snapshot, at: DateTime.now());
    while (_recent.length > _maxRecent) {
      _recent.remove(_recent.keys.first);
    }
  }

  /// 当前视角显示出来以后，趁空把同一个月的其他视角也取好，点过去直接飞。
  /// 一次只取一个；期间换了月份或视角就停。
  Future<void> _warmOthers(int request) async {
    final monthKey = _monthKey;
    for (final view in _views.reversed) {
      if (!mounted || request != _request) return;
      final key = (view, monthKey, null);
      final recent = _recent[key];
      if (recent != null && DateTime.now().difference(recent.at) < _freshFor) {
        continue;
      }
      try {
        final snapshot = await _service.loadMonth(
          monthKey: monthKey,
          perspective: view,
        );
        if (!mounted || request != _request) return;
        if (_usable(snapshot, view)) _remember(key, snapshot);
      } catch (_) {
        // 预取失败不提示，真的点过去时会重新加载。
      }
    }
  }

  void _switchTo(Tag4Perspective view, {Tag4Subject? subject}) {
    final target = subject?.userId == widget.session.userId ? null : subject;
    // 换了视角，之前搜的人和选的部门不一定还在。
    _finder.reset();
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

  /// 本人视角没有别人可找，先切到能看到最多人的视角。
  void _find() {
    if (_view == Tag4Perspective.personal) {
      _selectView(_views.last);
    } else {
      HapticFeedback.selectionClick();
    }
    _finder.show();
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _content(context, compact: constraints.maxWidth < 820),
  );

  Widget _content(BuildContext context, {required bool compact}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _finder,
          builder: (context, _) => AnimatedSwitcher(
            duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
                ? Duration.zero
                : const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _finder.open
                ? Tag4FinderBar(
                    key: const ValueKey<String>('finder'),
                    finder: _finder,
                    height: compact ? 36 : 42,
                  )
                // 切换时要占满整行，不然会往中间缩。
                : SizedBox(
                    key: const ValueKey<String>('toolbar'),
                    width: double.infinity,
                    child: _toolbar(context, compact),
                  ),
          ),
        ),
        SizedBox(height: compact ? 8 : 10),
        if (_failed) ...[_retry(context), const SizedBox(height: 8)],
        Tag4DuneBoard(
          perspective: _view,
          data: _data,
          loading: _loading,
          masked: _masked,
          embedded: true,
          finder: _finder,
          preview: _view == Tag4Perspective.executive ? _preview : const [],
          selfUserId: widget.session.userId,
          avatarService: _avatars,
          loadCards: _service.loadPersonCards,
          loadHistory: _service.loadPersonHistory,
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

  /// 手机上压成一行：视角用短名字，月份点开选，不放左右箭头。
  Widget _toolbar(BuildContext context, bool compact) {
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
          icon: Icon(data, size: compact ? 18 : 19),
          color: ink,
          disabledColor: ink.withValues(alpha: 0.3),
          constraints: BoxConstraints(
            minWidth: compact ? 34 : 40,
            minHeight: compact ? 36 : 40,
          ),
          padding: EdgeInsets.zero,
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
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
              children: [
                for (final view in _views) _viewTab(view, dark, compact),
                Container(
                  width: 1,
                  height: 16,
                  margin: const EdgeInsets.only(left: 3),
                  color: ink.withValues(alpha: 0.2),
                ),
                IconButton(
                  tooltip: '找人、选部门',
                  onPressed: _find,
                  icon: const Icon(Icons.search_rounded, size: 20),
                  color: ink,
                  constraints: BoxConstraints(
                    minWidth: compact ? 35 : 40,
                    minHeight: compact ? 30 : 36,
                  ),
                  padding: EdgeInsets.zero,
                  style: const ButtonStyle(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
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
              if (!compact)
                icon(
                  Icons.chevron_left_rounded,
                  '上个月',
                  () => _setMonth(DateTime(_month.year, _month.month - 1)),
                ),
              TextButton(
                onPressed: () => unawaited(_pickMonth()),
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: Size(0, compact ? 36 : 40),
                  padding: compact
                      ? const EdgeInsets.only(left: 12, right: 4)
                      : const EdgeInsets.symmetric(horizontal: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      !compact
                          ? _monthKey
                          : _month.year == now.year
                          ? '${_month.month} 月'
                          : '${_month.year % 100} 年 ${_month.month} 月',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (compact)
                      const Icon(Icons.arrow_drop_down_rounded, size: 20),
                  ],
                ),
              ),
              if (!compact)
                icon(
                  Icons.chevron_right_rounded,
                  '下个月',
                  canNext
                      ? () =>
                            _setMonth(DateTime(_month.year, _month.month + 1))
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

  Widget _viewTab(Tag4Perspective view, bool dark, bool compact) {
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
          constraints: BoxConstraints(minHeight: compact ? 30 : 36),
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            gradient: on ? kDunesIslandPillGradient : null,
            borderRadius: BorderRadius.circular(11),
            boxShadow: on ? kDunesIslandPillShadow : null,
          ),
          child: Text(
            switch (view) {
              Tag4Perspective.personal => compact ? '本人' : '员工本人',
              Tag4Perspective.manager => compact ? '团队' : '主管团队',
              Tag4Perspective.executive => compact ? '公司' : '公司视角',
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

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_theme.dart';
import '../../chat/user_avatar_widget.dart';
import '../../contacts/contact_models.dart';
import '../../contacts/contact_service.dart';
import '../../conversation/conversation_service.dart';
import '../work_profile_service.dart';
import 'tag4_dune_avatar.dart';
import 'tag4_dune_layout.dart';
import 'tag4_dune_people.dart';
import 'tag4_dune_stage.dart';
import '../../conversation/conversation_picker_sheet.dart';
import '../../shell/dunes_toast.dart';
import 'tag4_finder.dart';
import 'tag4_heat_table.dart';
import 'tag4_lighthouse.dart';
import 'tag4_models.dart';
import 'tag4_person_cards.dart';
import 'tag4_service.dart';
import 'tag4_versus.dart';

part 'tag4_dune_share.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];
const Color _kNightText = Color(0xFFD9D0F2);
const Color _kPurpleInk = Color(0xFF5A3FBC);
const Color _kCopperInk = Color(0xFF84591A);

/// 全年汇总的加载函数：[onProgress] 回报已完成的月份数和总月份数。
typedef Tag4YearLoader = Future<List<Tag4TeamMember>> Function(
  Tag4Perspective perspective,
  void Function(int done, int total) onProgress,
);

/// 取某个视角、某个月里所有人的灯塔情况。
typedef Tag4CardsLoader = Future<Tag4PersonCards> Function(
  Tag4Perspective perspective,
  Tag4MonthSnapshot data,
);

/// 取一个人近几个月的营收和档位。
typedef Tag4HistoryLoader = Future<List<Tag4HistoryPoint>> Function(
  int userId,
  String monthKey,
);

/// 标签四首屏：沙丘人头图 + 状态详情 / 对比 + 每组每人总表。
///
/// 三个视角共用同一个实例（页面用 GlobalKey 保住它），
/// 所以切换视角、排法、月份、员工时沙粒会从原位置飞过去，而不是整页重画。
class Tag4DuneBoard extends StatefulWidget {
  const Tag4DuneBoard({
    super.key,
    required this.perspective,
    required this.data,
    required this.loading,
    required this.masked,
    required this.selfUserId,
    required this.avatarService,
    this.loadYear,
    this.loadCards,
    this.loadHistory,
    this.onOpenMember,
    this.onViewAs,
    this.subjectBar,
    this.embedded = false,
    this.chatArrange,
    this.chatPeriod,
    this.chatScope,
    this.onArrangeChanged,
    this.preview = const [],
    this.finder,
  });

  final Tag4Perspective perspective;

  /// 正在加载时为 null，此时继续显示上一份沙丘，等数据到了再飞。
  final Tag4MonthSnapshot? data;
  final bool loading;
  final bool masked;
  final int selfUserId;
  final ConversationService avatarService;
  final Tag4YearLoader? loadYear;

  /// 实名月度卡按当前登录账号取数，匿名和全年卡不传。
  final Tag4CardsLoader? loadCards;
  final Tag4HistoryLoader? loadHistory;
  final void Function(Tag4TeamMember member, List<Tag4TeamMember> members)?
  onOpenMember;

  /// 只有被授权切换员工视角的人才传。
  final ValueChanged<Tag4TeamMember>? onViewAs;
  final Widget? subjectBar;

  /// 放在「我的」首页时为 true：不带每组每人总表；手机上点人头后，
  /// 沙丘缩小、卡片在下面原地展开。
  final bool embedded;
  final Tag4DuneArrange? chatArrange;
  final String? chatPeriod;

  /// 转发时只选了一个部门：这张卡里的「全体」就是这个部门。
  final String? chatScope;
  final ValueChanged<Tag4DuneArrange>? onArrangeChanged;
  bool get inChat => chatArrange != null;

  /// 分数还没算完时先摆出来的人（只有头像，没有分数和档位），
  /// 数据一到就从这里飞进各自的位置。
  final List<NativeContact> preview;

  /// 搜索和部门选择：首页的搜索框在工具栏上，聊天卡片的在卡片里。
  /// 不传就没有找人这一套。
  final Tag4Finder? finder;

  @override
  State<Tag4DuneBoard> createState() => _Tag4DuneBoardState();
}

class _Tag4DuneBoardState extends State<Tag4DuneBoard>
    with AutomaticKeepAliveClientMixin {
  final GlobalKey _stageKey = GlobalKey(debugLabel: 'tag4-dune-stage');
  final GlobalKey _detailKey = GlobalKey(debugLabel: 'tag4-dune-detail');

  Tag4MonthSnapshot? _data;
  Tag4Perspective _shown = Tag4Perspective.personal;

  Tag4DuneArrange _arrange = Tag4DuneArrange.score;
  Tag4DuneState? _filter;
  String? _primary;
  String? _secondary;
  bool _picking = false;

  /// 手机首页：点开的人的卡片在沙丘下面展开，沙丘同时缩小。
  bool _cardOpen = false;
  Tag4Fold? _fold;
  final GlobalKey _cardKey = GlobalKey(debugLabel: 'tag4-inline-card');

  /// 这次展开停稳后，要不要把卡片挪进屏幕。
  bool _revealCard = false;

  /// 换人的方向：1 往后、-1 往前、0 是直接点的头像。决定新卡片从哪边进来。
  int _stepFrom = 0;

  Tag4PersonCards? _cards;
  bool _cardsFailed = false;
  String? _cardsKey;
  final Map<int, List<Tag4HistoryPoint>> _history = {};
  final Set<int> _historyAsked = {};

  /// 聊天卡片里的详情面板。面板在另一个路由里，靠 [_sheetTick] 跟着刷新。
  BuildContext? _sheet;
  final ValueNotifier<int> _sheetTick = ValueNotifier<int>(0);
  bool _wide = false;

  /// 用过一次按住滑动就不再提示。
  static bool _lensLearned = false;
  int? _monthIndex;

  bool _yearMode = false;
  bool _yearLoading = false;
  String? _yearError;
  (int, int) _yearProgress = (0, 0);
  final Map<String, List<Tag4TeamMember>> _yearCache = {};
  int _yearRequest = 0;

  // 排布缓存：只有数据、排法、宽度、筛选变了才重算，选中和对比不触发重排。
  List<Tag4TeamMember> _members = const [];
  List<Tag4DuneGroup> _groups = const [];

  /// 正在搜的词和找到的人；没在搜时是空的。
  String _query = '';
  List<Tag4TeamMember> _hits = const [];
  int? _lastScope;
  Object? _sceneCacheKey;
  DuneScene? _scene;
  Object? _specksCacheKey;
  List<DuneSpeck> _specks = const [];
  int _membersVersion = 0;

  List<NativeContact>? _previewPeople;
  double _previewWidth = 0;
  List<DuneSpeck> _previewSpecks = const [];
  DuneScene? _previewScene;
  int _unit = 1;

  @override
  bool get wantKeepAlive => !widget.inChat || _sheet != null;

  @override
  void initState() {
    super.initState();
    _arrange = widget.chatArrange ?? _arrange;
    _attachFinder(widget.finder);
    _accept();
  }

  void _attachFinder(Tag4Finder? finder) {
    finder
      ?..addListener(_onFinder)
      ..onSubmit = _openFirstHit;
  }

  void _detachFinder(Tag4Finder? finder) {
    finder?.removeListener(_onFinder);
    if (finder?.onSubmit == _openFirstHit) finder?.onSubmit = null;
  }

  @override
  void didUpdateWidget(covariant Tag4DuneBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.finder, widget.finder)) {
      _detachFinder(oldWidget.finder);
      _attachFinder(widget.finder);
    }
    if (!identical(oldWidget.data, widget.data)) _accept();
    if (_sheet != null) {
      // 金额打码、换数据也要反映到面板里；这会儿正在 build，等这一帧结束。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sheetTick.value++;
      });
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sheetTick.value++;
  }

  @override
  void dispose() {
    _detachFinder(widget.finder);
    _sheetTick.dispose();
    super.dispose();
  }

  bool get _usesSheet => widget.embedded && _wide;

  /// 手机首页：卡片在沙丘下面原地展开。
  bool get _usesInline => widget.embedded && !_wide;

  /// 沙丘缩小、卡片展开的状态。个人视角没有人头可点，沙丘不缩。
  /// 选对比对象时也不变大，免得沙丘跳一下。
  bool get _shrunk => _usesInline && _cardOpen && !_personal;

  /// 正在只看哪个部门。搜索时回到全部人里找。
  Tag4DuneGroup? get _scope {
    final id = widget.finder?.groupId;
    if (id == null || _personal || _query.isNotEmpty) return null;
    for (final group in _groups) {
      if (group.id == id) return group;
    }
    return null;
  }

  /// 沙丘里现在摆着的人。对比「本组」「全公司」仍按 [_members] 全员算。
  List<Tag4TeamMember> get _visible => _scope?.members ?? _members;

  /// 匿名卡片里只有编号，搜名字没有意义，只给选部门。
  bool get _canSearch =>
      widget.finder != null &&
      (!widget.inChat ||
          _members.any((member) => member.name != '成员${member.userId}'));

  bool get _finding =>
      !_personal && (widget.finder?.open ?? false) && _query.isNotEmpty;

  void _search() {
    final finder = widget.finder;
    _query = '';
    _hits = const [];
    if (finder == null || !finder.open || _personal) return;
    bool found(String query) =>
        query.isEmpty ||
        _hits.isNotEmpty ||
        _groups.any((group) => group.name.toLowerCase().contains(query));
    _query = finder.query;
    _hits = tag4FinderHits(_members, _query);
    // 拼音还没选字，按已经确定的字找，不急着说「没有找到」。
    if (!found(_query)) {
      if (finder.settledQuery case final settled?) {
        _query = settled;
        _hits = tag4FinderHits(_members, settled);
      }
    }
  }

  void _onFinder() {
    if (!mounted) return;
    setState(() {
      _search();
      final scope = _scope;
      if (scope?.id == _lastScope) return;
      _lastScope = scope?.id;
      if (_filter != null && _countOf(_filter!) == 0) _filter = null;
      // 正在对比或选人时只换沙丘里的人，不动已经选好的。
      if (scope == null || _picking || _secondary != null) return;
      final current = _entity(_primary)?.member;
      if (current?.departmentId == scope.id) return;
      _primary = Tag4DuneEntity.personKey(scope.members.first.userId);
      _cardOpen = false;
    });
  }

  void _openFirstHit() {
    if (_finding && _hits.isNotEmpty) _pickFound(_hits.first);
  }

  /// 点搜索结果：直接打开这个人；正在选对比对象时就拿他来比。
  void _pickFound(Tag4TeamMember member) {
    final finder = widget.finder;
    if (finder?.groupId != member.departmentId) finder?.selectGroup(null);
    finder?.close();
    final key = Tag4DuneEntity.personKey(member.userId);
    if (_filter != null && member.duneState != _filter) {
      setState(() => _filter = null);
    }
    final opened =
        _cardOpen && !_picking && _secondary == null && key == _primary;
    if (!(_usesInline && opened)) _select(key);
    if (_usesSheet) unawaited(_openSheet());
  }

  bool get _hasLighthouse =>
      !_personal && !_usingYear && (_cards?.lighthouse.isNotEmpty ?? false);

  List<Tag4DuneArrange> get _arranges => [
    for (final value in Tag4DuneArrange.values)
      if (value != Tag4DuneArrange.lighthouse || _hasLighthouse) value,
  ];

  /// 实际用的排法：灯塔数据还没到或当前看全年时，先按综合分排。
  Tag4DuneArrange get _layout =>
      _arrange == Tag4DuneArrange.lighthouse && !_hasLighthouse
      ? Tag4DuneArrange.score
      : _arrange;

  int? _lighthouseScore(int userId) =>
      _cards?.lighthouse[userId]?.score?.round();

  String get _yearKey => '${_shown.name}-${_data?.monthKey.split('-').first}';

  bool get _personal => _shown == Tag4Perspective.personal;

  bool get _usingYear =>
      _yearMode && !_personal && _yearCache.containsKey(_yearKey);

  void _accept() {
    final data = widget.data;
    if (data == null) return;
    final previous = _data;
    final changedView = previous != null && _shown != widget.perspective;
    if (previous != null &&
        !changedView &&
        previous.monthKey == data.monthKey &&
        previous.windowDays == data.windowDays) {
      // 同一个月、同一个视角又来了一份新数据，说明点了刷新，全年也要重算。
      _yearCache.clear();
    }
    _data = data;
    _shown = widget.perspective;
    if (changedView) {
      _filter = null;
      _secondary = null;
      _picking = false;
      _fold = null;
      // 「看 TA 的视角」过来时接着展开；换到团队、公司先看全貌。
      if (!_personal) _cardOpen = false;
    }
    _monthIndex = null;
    _startCards();
    _rebuildMembers();
    if (_yearMode && !_personal && !_yearCache.containsKey(_yearKey)) {
      unawaited(_startYear());
    }
  }

  /// 灯塔比沙丘慢，单独取。切视角、换月、换人时清掉旧的，免得张冠李戴。
  void _startCards() {
    final load = widget.loadCards;
    final data = _data!;
    final key = '${_shown.name}-${data.monthKey}-${data.subjectUserId}';
    if (_cardsKey != key) {
      _cardsKey = key;
      _cards = null;
      _history.clear();
    }
    _cardsFailed = false;
    _historyAsked.clear();
    if (load == null) return;
    unawaited(_loadCards(load, key, data));
  }

  Future<void> _loadCards(
    Tag4CardsLoader load,
    String key,
    Tag4MonthSnapshot data,
  ) async {
    Tag4PersonCards? cards;
    try {
      cards = await load(_shown, data);
    } catch (_) {
      // 取不到时沙丘照常用，小卡上写明原因。
    }
    if (!mounted || _cardsKey != key || !identical(_data, data)) return;
    setState(() {
      _cards = cards ?? _cards;
      _cardsFailed = cards == null;
      _rebuildMembers();
    });
  }

  void _askHistory(int userId) {
    final load = widget.loadHistory;
    final data = _data;
    if (load == null || data == null || !_historyAsked.add(userId)) return;
    final key = _cardsKey;
    unawaited(() async {
      try {
        final points = await load(userId, data.monthKey);
        if (!mounted || _cardsKey != key) return;
        setState(() => _history[userId] = points);
      } catch (_) {
        // 没有走势不影响看当月；再点开时会重试。
        _historyAsked.remove(userId);
      }
    }());
  }

  /// 当月的绩效。看全年时成员是合并出来的，这里仍取单月那份。
  Tag4Performance? _performanceOf(int userId) {
    final data = _data!;
    if (_personal) {
      return data.performance ?? _cards?.performance[userId];
    }
    final month = _shown == Tag4Perspective.manager
        ? data.teamMembers
        : data.companyDirectory;
    for (final member in month) {
      if (member.userId == userId && member.performance != null) {
        return member.performance;
      }
    }
    return _cards?.performance[userId];
  }

  void _rebuildMembers() {
    final data = _data;
    if (data == null) return;
    final month = switch (_shown) {
      Tag4Perspective.personal => const <Tag4TeamMember>[],
      Tag4Perspective.manager => data.teamMembers,
      Tag4Perspective.executive => data.companyDirectory,
    };
    final extra = _cards?.performance ?? const <int, Tag4Performance>{};
    _members = [
      if (_usingYear)
        ..._yearCache[_yearKey]!
      else
        for (final member in month)
          member.performance == null && extra.containsKey(member.userId)
              ? member.withPerformance(extra[member.userId]!)
              : member,
    ]..sort(compareTag4DuneMembers);
    _groups = tag4DuneGroups(_members);
    _membersVersion++;
    if (_entity(_primary) == null) _primary = _defaultSelection();
    if (_entity(_secondary) == null) _secondary = null;
    _search();
    if (_filter != null && _countOf(_filter!) == 0) _filter = null;
  }

  String? _defaultSelection() {
    if (_members.isEmpty) return null;
    final self = _members.any((m) => m.userId == widget.selfUserId);
    return Tag4DuneEntity.personKey(
      self ? widget.selfUserId : _members.first.userId,
    );
  }

  int _countOf(Tag4DuneState state) =>
      _visible.where((m) => m.duneState == state).length;

  Tag4DuneEntity? _entity(String? key) {
    if (key == null) return null;
    if (key == Tag4DuneEntity.everyoneKey) {
      return _members.isEmpty
          ? null
          : Tag4DuneEntity.crowd(
              key: key,
              name: _everyoneLabel,
              members: _members,
            );
    }
    final id = int.tryParse(key.substring(2));
    if (key.startsWith('p:')) {
      for (final member in _members) {
        if (member.userId == id) return Tag4DuneEntity.person(member);
      }
      return null;
    }
    for (final group in _groups) {
      if (group.id == id) return group.entity;
    }
    return null;
  }

  void _select(String key) {
    HapticFeedback.selectionClick();
    final compared = _picking && key != _primary;
    // 已经选中的再点一次，就是想看详情。
    if (_usesSheet && !_picking && _secondary == null && key == _primary) {
      unawaited(_openSheet());
      return;
    }
    setState(() {
      if (widget.inChat) _fold = null;
      _stepFrom = 0;
      // 卡片已经开着时只换内容，不再滚动页面。
      _revealCard = !_cardOpen || _picking;
      if (_picking && key != _primary) {
        _secondary = key;
        _cardOpen = true;
      } else if (_usesInline &&
          _cardOpen &&
          !_picking &&
          _secondary == null &&
          key == _primary) {
        // 再点一次同一个人就收起，沙丘恢复原来大小。
        _cardOpen = false;
      } else {
        _primary = key;
        _secondary = null;
        _cardOpen = true;
      }
      _picking = false;
    });
    // 对比的两个都选好了，直接看结果。
    if (compared && _usesSheet) unawaited(_openSheet());
  }

  /// 上一个 / 下一个的顺序：选中的是组就逐组看，是人就按综合分从高到低；
  /// 正在筛选时只在筛出来的人里走。
  List<String> get _stepKeys {
    final primary = _primary;
    if (_personal || primary == null || primary == Tag4DuneEntity.everyoneKey) {
      return const [];
    }
    if (!primary.startsWith('p:')) {
      return [for (final group in _groups) group.entity.key];
    }
    final people = [
      for (final member in _visible)
        if (_filter == null || member.duneState == _filter) member,
    ];
    if (_layout == Tag4DuneArrange.lighthouse) {
      // 没有灯塔分的人排在最后，彼此仍按综合分。
      int score(Tag4TeamMember m) => _lighthouseScore(m.userId) ?? -1;
      people.sort((a, b) {
        final byScore = score(b).compareTo(score(a));
        return byScore != 0 ? byScore : compareTag4DuneMembers(a, b);
      });
    }
    return [
      for (final member in people) Tag4DuneEntity.personKey(member.userId),
    ];
  }

  void _step(int offset) {
    final keys = _stepKeys;
    if (keys.isEmpty || _secondary != null || _picking) return;
    final next = keys.indexOf(_primary!) + offset;
    if (next < 0 || next >= keys.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _primary = keys[next];
      _stepFrom = offset;
      _revealCard = false;
    });
  }

  void _swipeArrange(int offset) {
    final options = _arranges;
    final next = options.indexOf(_layout) + offset;
    if (next < 0 || next >= options.length) return;
    HapticFeedback.selectionClick();
    setState(() => _arrange = options[next]);
    widget.onArrangeChanged?.call(_arrange);
  }

  void _toggleFilter(Tag4DuneState state) {
    HapticFeedback.selectionClick();
    setState(() {
      _filter = _filter == state ? null : state;
      if (_filter == null || _secondary != null || _picking) return;
      final current = _entity(_primary)?.member;
      if (current != null && current.duneState == _filter) return;
      // 筛出来以后直接停在第一个人上，接着按箭头就能逐个看。
      final keys = [
        for (final member in _visible)
          if (member.duneState == _filter)
            Tag4DuneEntity.personKey(member.userId),
      ];
      if (keys.isNotEmpty) _primary = keys.first;
    });
  }

  void _compareWith(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      // 已经在对比时只换对手，页面不动。
      _revealCard = _secondary == null;
      _secondary = key;
      _picking = false;
    });
  }

  Future<void> _selectYear(bool year) async {
    if (_yearMode == year) return;
    HapticFeedback.selectionClick();
    setState(() {
      _yearMode = year;
      _yearError = null;
      _rebuildMembers();
    });
    if (year && !_yearCache.containsKey(_yearKey)) await _startYear();
  }

  Future<void> _startYear() async {
    final load = widget.loadYear;
    if (load == null) return;
    final key = _yearKey;
    final request = ++_yearRequest;
    void apply(VoidCallback change) {
      if (mounted && request == _yearRequest) setState(change);
    }

    // 可能在 build 阶段被触发（换视角时），推到这一帧之后再改状态。
    await Future<void>.delayed(Duration.zero);
    apply(() {
      _yearLoading = true;
      _yearError = null;
      _yearProgress = (0, 0);
    });
    try {
      final members = await load(
        _shown,
        (done, total) => apply(() => _yearProgress = (done, total)),
      );
      apply(() {
        _yearCache[key] = members;
        _yearLoading = false;
        _rebuildMembers();
      });
    } catch (_) {
      apply(() {
        _yearLoading = false;
        _yearError = '全年数据没有汇总出来';
      });
    }
  }

  void _openDetail() {
    if (!widget.embedded) {
      _showDetail();
      return;
    }
    HapticFeedback.selectionClick();
    if (_usesInline) {
      setState(() => _cardOpen = !_cardOpen);
      return;
    }
    unawaited(_openSheet());
  }

  void _toggleFold(Tag4Fold fold) {
    HapticFeedback.selectionClick();
    setState(() {
      _fold = _fold == fold ? null : fold;
      _revealCard = _fold != null;
    });
  }

  /// 展开后只滚刚好够的距离：能看到卡片底部就停，卡片顶部不会滚出屏幕，
  /// 所以沙丘能留就留。聊天中按消息列表的实际方向计算。
  void _showCard({bool fromTop = false}) {
    if (!mounted) return;
    final target = _cardKey.currentContext;
    if (target == null) return;
    final scrollable = Scrollable.maybeOf(target);
    final card = target.findRenderObject();
    final view = scrollable?.context.findRenderObject();
    if (scrollable == null ||
        card is! RenderBox ||
        view is! RenderBox ||
        !card.hasSize) {
      return;
    }
    final top = card.localToGlobal(Offset.zero, ancestor: view).dy - 10;
    // 聊天视口已扣除输入框。只有主动换人或展开详情时，才移动最近的滚动区域。
    if (widget.inChat) {
      final position = scrollable.position;
      if (!position.hasPixels ||
          !position.hasContentDimensions ||
          axisDirectionToAxis(position.axisDirection) != Axis.vertical) {
        return;
      }
      final overflow = top + card.size.height + 20 - view.size.height;
      if (!fromTop && top < 0) return;
      final delta = fromTop ? top : math.min(top, math.max(0.0, overflow));
      if (delta.abs() < 2) return;
      final offset = position.axisDirection == AxisDirection.up
          ? -delta
          : delta;
      unawaited(
        position.animateTo(
          (position.pixels + offset).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
          duration: _quick,
          curve: Curves.easeOutCubic,
        ),
      );
      return;
    }
    // 底部导航盖在列表上，多留出它的高度。
    final below = top + card.size.height + 10 - (view.size.height - 100);
    final distance = top < 0 || fromTop ? top : math.min(top, below);
    if (distance.abs() < 2 || (distance < 0 && top >= 0)) return;
    final position = scrollable.position;
    unawaited(
      position.animateTo(
        (position.pixels + distance).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// 从详情底部换人：新的人从卡片顶部开始看。
  void _stepFromFooter(int offset) {
    _step(offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showCard(fromTop: true);
    });
  }

  Future<void> _openSheet() async {
    if (_sheet != null || !mounted) return;
    // 先占住，连点两下也只弹一层。
    _sheet = context;
    if (widget.inChat) updateKeepAlive();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // 遮罩淡一点，上面的沙丘还看得见选中了谁。
      barrierColor: const Color(0x40120D22),
      builder: (sheetContext) {
        _sheet = sheetContext;
        return ValueListenableBuilder<int>(
          valueListenable: _sheetTick,
          builder: (sheetContext, _, _) => mounted && _data != null
              ? _sheetBody(sheetContext)
              : const SizedBox.shrink(),
        );
      },
    );
    _sheet = null;
    if (mounted && widget.inChat) updateKeepAlive();
  }

  /// 面板里的按钮要回到沙丘或跳走时，先把面板收掉。
  void _closeSheet() {
    final sheet = _sheet;
    if (sheet == null || sheet == context || !sheet.mounted) return;
    Navigator.of(sheet).pop();
  }

  void _showDetail() {
    final target = _detailKey.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      ),
    );
  }

  // ── 排布 ────────────────────────────────────────────────────────────────

  /// 手机上画布最高给多少：屏幕三分之一出头，标题和选中的人能一起看全。
  double get _compactStage {
    final height = MediaQuery.sizeOf(context).height;
    return widget.inChat
        ? (height * 0.29).clamp(192.0, 256.0)
        : (height * 0.36).clamp(210.0, 330.0);
  }

  /// 点开一个人后沙丘缩到多少。人多时头像本来就小，少缩一点，还能认得出来。
  double get _shrink => !_shrunk
      ? 1
      : switch (_visible.length) {
          <= 6 => 0.8,
          <= 60 => 0.7,
          _ => 0.85,
        };

  DuneScene _sceneFor(double width, bool wide) {
    final key = (
      width.round(),
      wide ? 0 : _compactStage.round(),
      _shrunk,
      _shown,
      _layout,
      _scope?.id,
      _membersVersion,
      _personal ? _data : null,
    );
    if (_sceneCacheKey == key && _scene != null) return _scene!;
    _sceneCacheKey = key;
    return _scene = _personal
        ? _monthScene(width, wide)
        : _peopleScene(width, wide);
  }

  DuneScene _peopleScene(double width, bool wide) {
    final people = _visible;
    final few = people.length <= 40;
    final grains = [
      for (final member in people)
        DuneGrain(
          id: Tag4DuneEntity.personKey(member.userId),
          score: _layout == Tag4DuneArrange.lighthouse
              ? _lighthouseScore(member.userId)
              : member.duneScore,
          grade: member.grade,
          groupId: member.departmentId,
        ),
    ];
    final maxPitch = wide
        ? (few ? 62.0 : 34.0)
        : switch (people.length) {
                <= 6 => 62.0,
                <= 16 => 52.0,
                <= 40 => 42.0,
                _ => 34.0,
              } *
              _shrink;
    // 人少就矮一点，不为了把头像撑大而占满屏幕。
    final stage =
        switch (people.length) {
          <= 16 => _compactStage * 0.72,
          <= 40 => _compactStage * 0.85,
          _ => _compactStage,
        } *
        _shrink;
    final unscoredLabel = _layout == Tag4DuneArrange.lighthouse
        ? '没有灯塔分'
        : '暂无分';
    switch (_layout) {
      case Tag4DuneArrange.score:
      case Tag4DuneArrange.lighthouse:
        if (!wide) {
          return buildCompactScoreDune(
            grains,
            width: width,
            maxSand: stage - 52,
            maxPitch: maxPitch,
            unscoredLabel: unscoredLabel,
          );
        }
        return buildScoreDune(
          grains,
          width: width,
          sandHeight: 390,
          maxPitch: maxPitch,
          unscoredLabel: unscoredLabel,
        );
      case Tag4DuneArrange.grade:
        final grades = {for (final member in people) member.grade}.toList()
          ..sort((a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)));
        final piles = [
          for (final grade in grades)
            () {
              final ids = [
                for (final grain in grains)
                  if (grain.grade == grade) grain.id,
              ];
              return DunePile(
                key: 'grade:$grade',
                title: grade,
                subtitle: '${ids.length} 人',
                grainIds: ids,
              );
            }(),
        ];
        if (!wide) {
          return buildCompactPileDune(
            piles,
            width: width,
            maxHeight: stage,
            maxPitch: maxPitch,
            minPitch: 15,
            minCellWidth: 40,
          );
        }
        return buildPileDune(
          piles,
          width: width,
          sandHeight: 380,
          maxPitch: few ? 54 : 34,
          minCellWidth: 72,
          minPitch: 20,
          singleRow: true,
        );
      case Tag4DuneArrange.group:
        final piles = [
          for (final group in _groups)
            DunePile(
              key: group.entity.key,
              title: group.name,
              subtitle: group.entity.score == null
                  ? '${group.members.length} 人'
                  : '${group.members.length} 人${wide ? '，' : ' '}'
                        '均 ${group.entity.score!.round()}',
              grainIds: [
                for (final member in group.members)
                  Tag4DuneEntity.personKey(member.userId),
              ],
            ),
        ];
        if (!wide) {
          return buildCompactPileDune(
            piles,
            width: width,
            maxHeight: stage + 30,
            maxPitch: maxPitch,
            minPitch: 15,
            minCellWidth: _groups.length > 15 ? 54 : 64,
          );
        }
        return buildPileDune(
          piles,
          width: width,
          sandHeight: 380,
          maxPitch: maxPitch,
          minCellWidth: 136,
          minPitch: 24,
        );
    }
  }

  static const _itemKinds = <(String, Color)>[
    ('完成任务', Color(0xFFA994E6)),
    ('会议', Color(0xFF6FA9D6)),
    ('会议纪要', Color(0xFF5FC2AC)),
    ('知识文档', Color(0xFFF3C677)),
  ];

  List<int> _monthCounts(WorkProfileTrendPoint point) => [
    point.taskCompleted,
    point.meetings,
    point.minutesGenerated,
    point.knowledgeDocuments,
  ];

  int _monthTotal(WorkProfileTrendPoint point) =>
      _monthCounts(point).fold(0, (sum, value) => sum + value);

  int _monthNumber(WorkProfileTrendPoint point) =>
      int.tryParse(point.month.split('-').last) ?? 0;

  /// 个人视角：近 12 个月，一粒沙一件事。
  DuneScene _monthScene(double width, bool wide) {
    final trend = _data?.trend ?? const <WorkProfileTrendPoint>[];
    final busiest = trend.fold<int>(
      0,
      (most, point) => math.max(most, _monthTotal(point)),
    );
    _unit = duneItemsPerGrain(busiest, maxGrains: wide ? 66 : 36);
    return buildPileDune(
      [
        for (final point in trend)
          DunePile(
            key: 'month:${point.month}',
            title: wide ? '${_monthNumber(point)} 月' : '${_monthNumber(point)}',
            subtitle: wide
                ? '${_monthTotal(point)} 件'
                : '${_monthTotal(point)}',
            // 堆顶是知识文档，底层是任务。
            grainIds: [
              for (final kind in const [3, 2, 1, 0])
                for (
                  var i = (_monthCounts(point)[kind] / _unit).ceil() - 1;
                  i >= 0;
                  i--
                )
                  'm:${_monthNumber(point)}:$kind:$i',
            ],
          ),
      ],
      width: width,
      sandHeight: wide ? 380 : _compactStage - 90,
      maxPitch: wide ? 24 : 14,
      minCellWidth: 1,
      minPitch: 6,
      singleRow: true,
      sky: wide ? kDuneSky : kDuneCompactSky,
      minSand: wide ? null : 84,
    );
  }

  List<DuneSpeck> _specksFor(DuneScene scene) {
    final key = (
      scene,
      _filter,
      _personal ? _monthIndex : null,
      _finding ? _query : null,
      _membersVersion,
    );
    if (_specksCacheKey == key) return _specks;
    _specksCacheKey = key;
    if (_personal) {
      final trend = _data?.trend ?? const <WorkProfileTrendPoint>[];
      final active = _monthIndex == null
          ? null
          : 'm:${_monthNumber(trend[_monthIndex!])}:';
      return _specks = [
        for (final id in scene.slots.keys)
          DuneSpeck(
            id: id,
            color: active == null || id.startsWith(active)
                ? _itemKinds[int.parse(id.split(':')[2])].$2
                : _itemKinds[int.parse(id.split(':')[2])].$2.withValues(
                    alpha: 0.5,
                  ),
          ),
      ];
    }
    final lit = _finding ? {for (final hit in _hits) hit.userId} : null;
    return _specks = [
      for (final member in _visible)
        () {
          final tone = tag4GradeTone(member.grade);
          final state = member.duneState;
          final score = member.duneScore;
          final lighthouse = _lighthouseScore(member.userId);
          final shown = _layout == Tag4DuneArrange.lighthouse
              ? lighthouse
              : score;
          return DuneSpeck(
            id: Tag4DuneEntity.personKey(member.userId),
            color: tone.fill,
            ink: tone.ink,
            label: member.name,
            compactLabel: widget.inChat && member.name == '成员${member.userId}'
                ? '${member.userId}'
                : null,
            avatar: DuneAvatar.resolve(
              service: widget.avatarService,
              preset: member.avatarPreset,
              objectKey: member.avatarObjectKey,
              url: member.avatarUrl,
            ),
            detail: shown == null ? '' : '$shown',
            note: '${member.grade}，${member.department}',
            tooltip:
                '${member.name}，${member.department}，${member.grade}，'
                '${score == null ? '暂无分' : '综合分 $score'}'
                '${lighthouse == null ? '' : '，灯塔得分 $lighthouse'}'
                '${state == Tag4DuneState.attention ? '，需关注' : ''}',
            // 搜索时只亮找到的人，其余变淡，看得出他们站在哪。
            dimmed: lit != null
                ? !lit.contains(member.userId)
                : _filter != null && _filter != state,
            hollow: member.grade == kTag4PendingGrade,
            alert: state == Tag4DuneState.attention,
          );
        }(),
    ];
  }

  Set<String> _idsOf(String? key) {
    if (key == null || _personal || key == Tag4DuneEntity.everyoneKey) {
      return const {};
    }
    if (key.startsWith('p:')) return {key};
    for (final group in _groups) {
      if (group.entity.key == key) {
        return {
          for (final member in group.members)
            Tag4DuneEntity.personKey(member.userId),
        };
      }
    }
    return const {};
  }

  // ── 界面 ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_data == null) {
      if (widget.loading && widget.preview.isNotEmpty) {
        return LayoutBuilder(
          builder: (context, constraints) => _previewHero(constraints.maxWidth),
        );
      }
      return SizedBox(
        height: 260,
        child: DecoratedBox(
          decoration: _nightDecoration,
          child: Center(
            child: Text(
              widget.loading ? '正在堆沙丘…' : '还没有可以展示的数据',
              style: const TextStyle(color: _kNightText, fontSize: 13),
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _wide = constraints.maxWidth >= 820;
        final hero = _hero(
          wide ? constraints.maxWidth - 340 - 14 : constraints.maxWidth,
          wide,
        );
        final detail = KeyedSubtree(key: _detailKey, child: _detail());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.finder != null && !widget.inChat) _finderTray(),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: hero),
                  const SizedBox(width: 14),
                  SizedBox(width: 340, child: detail),
                ],
              )
            else ...[
              hero,
              if (!widget.embedded) ...[const SizedBox(height: 12), detail],
              if (_usesInline) _inlineCard(constraints.maxWidth),
            ],
            if (!widget.embedded && !_personal && _groups.isNotEmpty) ...[
              const SizedBox(height: 14),
              _tableCard(wide),
            ],
          ],
        );
      },
    );
  }

  /// 搜索框打开时多一排部门或找到的人；聊天卡片里连搜索框一起放在标题下面。
  Widget _finderTray() {
    final finder = widget.finder!;
    final show = finder.open && !_personal && _members.isNotEmpty;
    return AnimatedSize(
      duration: _quick * 0.7,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: widget.inChat
                  ? const EdgeInsets.only(top: 6)
                  : const EdgeInsets.only(bottom: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.inChat && _canSearch) ...[
                    Tag4FinderBar(finder: finder, night: true),
                    const SizedBox(height: 8),
                  ],
                  Tag4FinderTray(
                    total: _members.length,
                    groups: _groups,
                    groupId: finder.groupId,
                    query: _query,
                    hits: _hits,
                    avatarService: widget.avatarService,
                    night: widget.inChat,
                    onGroup: (id) {
                      HapticFeedback.selectionClick();
                      finder.selectGroup(id);
                    },
                    onPerson: _pickFound,
                  ),
                ],
              ),
            ),
    );
  }

  static const BoxDecoration _nightDecoration = BoxDecoration(
    borderRadius: BorderRadius.all(Radius.circular(22)),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [kDuneNight, Color(0xFF2B2052), Color(0xFF3E2D73)],
      stops: [0, 0.58, 1],
    ),
    boxShadow: [
      BoxShadow(
        color: Color(0x3D5A458F),
        blurRadius: 24,
        spreadRadius: -6,
        offset: Offset(0, 12),
      ),
    ],
  );

  /// 分数还在算：先把人堆成一座沙丘。用同一个 [_stageKey]，
  /// 数据到了头像就从这里起飞，不会闪一下重画。
  Widget _previewHero(double full) {
    final wide = full >= 820;
    final padding = wide ? 24.0 : 12.0;
    final width = math.max(
      120.0,
      (wide ? full - 340 - 14 : full) - padding * 2,
    );
    if (!identical(_previewPeople, widget.preview) || _previewWidth != width) {
      _previewPeople = widget.preview;
      _previewWidth = width;
      _previewSpecks = [
        for (final person in widget.preview)
          DuneSpeck(
            id: Tag4DuneEntity.personKey(person.userId),
            color: const Color(0xFF6C5BA3),
            label: person.displayName,
            avatar: DuneAvatar.resolve(
              service: widget.avatarService,
              preset: person.avatarPreset,
              objectKey: person.avatarObjectKey,
            ),
          ),
      ];
      _previewScene = buildCompactPileDune(
        [
          DunePile(
            key: 'preview',
            title: '',
            subtitle: '',
            grainIds: [for (final speck in _previewSpecks) speck.id],
          ),
        ],
        width: width,
        maxHeight: wide ? 440 : _compactStage,
        maxPitch: widget.preview.length <= 40 ? 46 : 34,
        minPitch: 14,
        minCellWidth: 40,
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: wide ? full - 340 - 14 : null,
        clipBehavior: Clip.antiAlias,
        decoration: _nightDecoration,
        padding: EdgeInsets.fromLTRB(padding, wide ? 22 : 12, padding, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '正在算每个人的分…',
                    style: TextStyle(
                      fontSize: wide ? 25 : 16.5,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const _NightSpinner(),
              ],
            ),
            const SizedBox(height: 8),
            Tag4DuneStage(
              key: _stageKey,
              scene: _previewScene!,
              sceneKey: 'preview',
              specks: _previewSpecks,
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(double width, bool wide) {
    final padding = wide ? 24.0 : 12.0;
    final stageWidth = math.max(120.0, width - padding * 2);
    final scene = _sceneFor(stageWidth, wide);
    final personalTrend = _data!.trend;
    final empty = _personal ? personalTrend.isEmpty : _members.isEmpty;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 220),
      opacity: widget.loading ? 0.82 : 1,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: _nightDecoration,
        padding: wide
            ? const EdgeInsets.fromLTRB(24, 22, 24, 16)
            : const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_personal && widget.subjectBar != null) ...[
              Align(alignment: Alignment.centerLeft, child: widget.subjectBar),
              SizedBox(height: wide ? 14 : 10),
            ],
            _heroHeader(wide),
            SizedBox(height: wide ? 12 : 6),
            Tag4DuneStage(
              key: _stageKey,
              scene: scene,
              sceneKey: _sceneKey,
              specks: _specksFor(scene),
              primaryIds: _usesInline && !_cardOpen && !_picking
                  ? const {}
                  : _idsOf(_primary),
              secondaryIds: _idsOf(_secondary),
              activeLabels: _activeLabels,
              onTapSpeck: _tapSpeck,
              onSwipe: _personal ? null : _swipeArrange,
              onLens: _personal
                  ? null
                  : () {
                      if (!_lensLearned) setState(() => _lensLearned = true);
                    },
              onTapLabel: _tapLabel,
            ),
            if (empty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _personal ? '近 12 个月还没有可统计的记录' : '当前范围还没有成员',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kNightText, fontSize: 12.5),
                ),
              ),
            if (!wide && (!_personal || widget.embedded)) ...[
              if (!_usesInline || _personal) ...[
                const SizedBox(height: 8),
                _selectionBar(),
              ] else if (!_cardOpen) ...[
                const SizedBox(height: 6),
                _hintRow(),
              ],
            ],
            // 展开时下面就是这个人的卡片，图例先让位。
            if (!_shrunk) ...[SizedBox(height: wide ? 10 : 8), _legend(wide)],
          ],
        ),
      ),
    );
  }

  /// 没点人时的提示；筛选后变成入口，从第一个人开始逐个看。
  Widget _hintRow() {
    final filter = _filter;
    return Row(
      children: [
        Expanded(
          child: Text(
            widget.inChat && widget.loadCards == null
                ? '点成员查看详情 · 再点收起'
                : '点头像，看这个人的灯塔和绩效',
            style: const TextStyle(fontSize: 12, color: _kNightText),
          ),
        ),
        if (filter != null)
          TextButton(
            onPressed: () {
              final keys = _stepKeys;
              if (keys.isEmpty) return;
              HapticFeedback.selectionClick();
              setState(() {
                _primary = keys.contains(_primary) ? _primary : keys.first;
                _secondary = null;
                _stepFrom = 0;
                _cardOpen = true;
                _revealCard = true;
              });
            },
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF2B2160),
              backgroundColor: kDuneGold,
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text('逐个看 ${_countOf(filter)} 人'),
          ),
      ],
    );
  }

  String get _sceneKey => _personal
      ? 'personal-${_data!.subjectUserId}-${_data!.monthKey}'
      : '${_shown.name}-${_layout.name}-'
            '${_usingYear ? _yearKey : _data!.monthKey}'
            '${_scope == null ? '' : '-g${_scope!.id}'}';

  Set<String> get _activeLabels => {
    if (_personal && _monthIndex != null)
      'month:${_data!.trend[_monthIndex!].month}',
    if (!_personal && !(_usesInline && !_cardOpen && !_picking)) ...[
      if (_primary != null) _primary!,
      if (_secondary != null) _secondary!,
    ],
  };

  void _tapSpeck(String id) {
    if (!_personal) {
      _select(id);
      return;
    }
    final month = int.tryParse(id.split(':')[1]);
    final index = _data!.trend.indexWhere((p) => _monthNumber(p) == month);
    if (index >= 0) _pickMonth(index);
  }

  void _tapLabel(String key) {
    if (key.startsWith('month:')) {
      final month = key.substring(6);
      final index = _data!.trend.indexWhere((p) => p.month == month);
      if (index >= 0) _pickMonth(index);
      return;
    }
    // 档位只是分类，不是可对比的对象。
    if (key.startsWith('grade:')) return;
    _select(key);
  }

  void _pickMonth(int index) {
    HapticFeedback.selectionClick();
    setState(() => _monthIndex = _monthIndex == index ? null : index);
  }

  bool _sharing = false;

  /// 聊天卡片没有工具栏，放大镜放在标题右边。只有一个部门、人又少就不用找。
  Widget _chatFinderButton() {
    final finder = widget.finder;
    if (finder == null ||
        !widget.inChat ||
        _personal ||
        _shrunk ||
        (_groups.length < 2 && !(_canSearch && _members.length > 6))) {
      return const SizedBox.shrink();
    }
    if (finder.open) {
      // 能搜名字时，搜索框自己带关闭按钮。
      return _canSearch
          ? const SizedBox.shrink()
          : _barButton(Icons.close_rounded, '收起部门', finder.close);
    }
    return _canSearch
        ? _barButton(Icons.search_rounded, '找人、选部门', finder.show)
        : _barButton(Icons.filter_list_rounded, '选部门', finder.show);
  }

  /// 只看一个部门时，标题旁边可以回到全部。这时转发也只发这个部门。
  Widget _scopeButton() => TextButton(
    onPressed: () {
      HapticFeedback.selectionClick();
      widget.finder?.selectGroup(null);
    },
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      minimumSize: const Size(0, 32),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
    ),
    child: Text('看$_everyoneLabel'),
  );

  Widget _shareButton() {
    if (widget.inChat) return const SizedBox.shrink();
    if (widget.loading ||
        widget.data != _data ||
        _shown != widget.perspective ||
        (_personal
            ? _data!.trend.isEmpty
            : _members.isEmpty || (_yearMode && !_usingYear))) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: '转发到 IM',
      visualDensity: VisualDensity.compact,
      color: _kNightText,
      icon: const Icon(Icons.ios_share_rounded, size: 19),
      onPressed: _sharing ? null : _share,
    );
  }

  Future<void> _share() async {
    final data = widget.data;
    if (_sharing ||
        widget.loading ||
        data == null ||
        data != _data ||
        widget.perspective != _shown ||
        widget.inChat ||
        (_personal
            ? data.trend.isEmpty
            : _members.isEmpty || (_yearMode && !_usingYear))) {
      return;
    }
    setState(() => _sharing = true);
    try {
      await shareDuneToChat(
        context: context,
        service: widget.avatarService,
        data: data,
        view: _shown,
        // 只看一个部门时就只发这个部门，和眼前看到的一致。
        members: _visible,
        scope: _scope?.name,
        arrange: _layout,
        year: _usingYear,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Widget _heroHeader(bool wide) {
    final data = _data!;
    final scope = _scope;
    final title = switch (_shown) {
      _ when _usesInline && _picking =>
        '点一个人或组，和${_entity(_primary)?.name ?? ''}比',
      _ when _finding => '找到 ${_hits.length} 人',
      _ when scope != null => '${scope.name}，${scope.members.length} 人',
      _ when widget.chatScope != null && !_personal =>
        '${widget.chatScope}，${_members.length} 人',
      Tag4Perspective.personal =>
        '${data.userName}的近 12 个月，'
            '${data.trend.fold(0, (sum, p) => sum + _monthTotal(p))} 件事',
      Tag4Perspective.manager =>
        '${widget.inChat ? '团队' : '我的团队'}，${_members.length} 人',
      Tag4Perspective.executive => '全公司，${_members.length} 人',
    };
    if (!wide) return _compactHeader(title);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 25,
            height: 1.25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: Colors.white,
            fontFeatures: _kTnum,
          ),
        ),
        const SizedBox(height: 10),
        if (_personal) _personalStats() else _stateChips(),
      ],
    );
    final headingRow = Row(
      children: [
        Expanded(child: heading),
        if (scope != null) _scopeButton(),
        _shareButton(),
      ],
    );
    if (_personal) return headingRow;
    final controls = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _Segmented<Tag4DuneArrange>(
          values: _arranges,
          selected: _layout,
          labelOf: (value) => value.label,
          onSelect: (value) {
            HapticFeedback.selectionClick();
            setState(() => _arrange = value);
            widget.onArrangeChanged?.call(value);
          },
        ),
        if (widget.loadYear != null)
          _Segmented<bool>(
            values: const [false, true],
            selected: _yearMode,
            labelOf: (year) => year
                ? '${data.monthKey.split('-').first} 全年'
                : '${int.tryParse(data.monthKey.split('-').last) ?? ''} 月',
            onSelect: (year) => unawaited(_selectYear(year)),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        headingRow,
        const SizedBox(height: 12),
        controls,
        if (_yearMode && (_yearLoading || _yearError != null)) ...[
          const SizedBox(height: 10),
          _yearStatus(),
        ],
        if (_picking) ...[const SizedBox(height: 10), _pickingHint()],
      ],
    );
  }

  /// 手机：标题、状态、排法各占一行，其余高度都留给沙丘。
  Widget _compactHeader(String title) {
    final (done, total) = _yearProgress;
    final busy = _yearMode && _yearLoading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _shrunk && _filter != null && !_picking && !_finding
                    ? '${_filter!.label}，${_countOf(_filter!)} 人'
                    : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16.5,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: _usesInline && _picking ? kDuneGold : Colors.white,
                  fontFeatures: _kTnum,
                ),
              ),
            ),
            if ((_shrunk || _scope != null ? null : widget.chatPeriod)
                case final period?)
              Text(
                period,
                style: const TextStyle(
                  color: kDuneGold,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (busy) ...[
              const SizedBox(width: 8),
              Text(
                total == 0 ? '汇总全年' : '汇总全年 $done/$total',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: _kNightText,
                  fontFeatures: _kTnum,
                ),
              ),
            ],
            if (busy || widget.loading) ...[
              const SizedBox(width: 6),
              const _NightSpinner(),
            ],
            if (_shrunk && _filter != null && !_picking)
              _barButton(
                Icons.filter_alt_off_outlined,
                '看全部人',
                () => _toggleFilter(_filter!),
              ),
            if (_shrunk) ..._headerSteps(),
            if (_usesInline && _picking)
              TextButton(
                onPressed: () => setState(() => _picking = false),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 13.5),
                ),
                child: const Text('取消'),
              )
            else if (_scope == null) ...[
              _chatFinderButton(),
              _shareButton(),
            ] else if (_shrunk)
              _barButton(
                Icons.close_rounded,
                '看$_everyoneLabel',
                () => widget.finder?.selectGroup(null),
              )
            else ...[
              _scopeButton(),
              _chatFinderButton(),
              _shareButton(),
            ],
          ],
        ),
        if (widget.finder != null && widget.inChat) _finderTray(),
        // 展开一个人以后只收起筛选那一行；排法一直留着，
        // 开着卡片也能切换，看这个人在各种排法里站在哪。
        AnimatedSize(
          duration: _quick,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _shrunk
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: _personal
                      ? _personalStats(compact: true)
                      : _stateChips(compact: true),
                ),
        ),
        if (!_personal) _compactControls(),
      ],
    );
  }

  Duration get _quick => MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : const Duration(milliseconds: 320);

  Widget _compactControls() {
    final data = _data!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 6,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: _Segmented<Tag4DuneArrange>(
                compact: true,
                values: _arranges,
                selected: _layout,
                labelOf: (value) => value.shortLabel,
                onSelect: (value) {
                  HapticFeedback.selectionClick();
                  setState(() => _arrange = value);
                  widget.onArrangeChanged?.call(value);
                },
              ),
            ),
            if (widget.loadYear != null)
              _Segmented<bool>(
                compact: true,
                values: const [false, true],
                selected: _yearMode,
                labelOf: (year) => year
                    ? '全年'
                    : '${int.tryParse(data.monthKey.split('-').last) ?? ''} 月',
                onSelect: (year) => unawaited(_selectYear(year)),
              ),
          ],
        ),
        if (_yearMode && _yearError != null) _yearStatus(),
        // 手机首页选对比对象时，提示写在标题上，下面的卡片等着对手站上来。
        if (_picking && !_usesInline) ...[
          const SizedBox(height: 8),
          _pickingHint(),
        ],
      ],
    );
  }

  /// 卡片展开时，换人的箭头放在沙丘右上角，不用回去点小头像。
  List<Widget> _headerSteps() {
    if (_picking || _secondary != null) return const [];
    final steps = _stepKeys;
    if (steps.length < 2) return const [];
    final at = steps.indexOf(_primary!);
    return [
      _barButton(
        Icons.chevron_left_rounded,
        '上一个',
        at > 0 ? () => _step(-1) : null,
      ),
      Text(
        at < 0 ? '${steps.length} 个' : '${at + 1} / ${steps.length}',
        style: const TextStyle(
          fontSize: 12.5,
          color: _kNightText,
          fontFeatures: _kTnum,
        ),
      ),
      _barButton(
        Icons.chevron_right_rounded,
        '下一个',
        at < steps.length - 1 ? () => _step(1) : null,
      ),
    ];
  }

  Widget _yearStatus() {
    if (_yearError != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$_yearError，仍显示当月。',
            style: const TextStyle(color: _kNightText, fontSize: 12.5),
          ),
          TextButton(
            onPressed: () => unawaited(_startYear()),
            style: TextButton.styleFrom(foregroundColor: kDuneGold),
            child: const Text('重试', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      );
    }
    final (done, total) = _yearProgress;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: kDuneGold,
            value: total == 0 ? null : done / total,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          total == 0 ? '正在汇总全年…' : '正在汇总全年，$done / $total 个月',
          style: const TextStyle(
            color: _kNightText,
            fontSize: 12.5,
            fontFeatures: _kTnum,
          ),
        ),
      ],
    );
  }

  Widget _pickingHint() => Container(
    padding: const EdgeInsets.fromLTRB(13, 4, 4, 4),
    decoration: BoxDecoration(
      color: kDuneGold,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            '再点一个人或组，和${_entity(_primary)?.name ?? ''}比',
            style: const TextStyle(
              color: Color(0xFF2B2160),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        _pickingButton('取消', () => setState(() => _picking = false)),
      ],
    ),
  );

  Widget _pickingButton(String label, VoidCallback onTap) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFF2B2160),
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
    child: Text(label),
  );

  Widget _stateChips({bool compact = false}) => Wrap(
    spacing: compact ? 6 : 7,
    runSpacing: compact ? 6 : 7,
    children: [
      for (final state in Tag4DuneState.values)
        if (_countOf(state) case final count when count > 0)
          _NightChip(
            compact: compact,
            label: state.label,
            value: '$count',
            dot: state.color,
            selected: _filter == state,
            onTap: () => _toggleFilter(state),
          ),
    ],
  );

  Widget _personalStats({bool compact = false}) {
    final data = _data!;
    final entity = _personalEntity();
    return Wrap(
      spacing: compact ? 6 : 7,
      runSpacing: compact ? 6 : 7,
      children: [
        _NightChip(
          compact: compact,
          label: '档位',
          value: entity.grade == kTag4PendingGrade
              ? entity.grade
              : '${entity.grade} / ${entity.coefficient.toStringAsFixed(2)}',
        ),
        _NightChip(
          compact: compact,
          label: '按期率',
          value: data.hasTaskOnTimeData ? '${data.taskOnTimeRate}%' : '—',
        ),
        if (!widget.inChat)
          _NightChip(
            compact: compact,
            label: compact ? '实发' : '${data.monthLabel}实发',
            value: data.hasPayrollData
                ? formatTag4Currency(data.netSalary, masked: widget.masked)
                : '待导入',
          ),
        if (!widget.inChat)
          _NightChip(
            compact: compact,
            label: '奖惩',
            value: data.hasRewardSource
                ? formatTag4Currency(
                    data.rewardPenaltyNet,
                    masked: widget.masked,
                    showSign: true,
                  )
                : '待导入',
          ),
      ],
    );
  }

  /// 手机上详情在沙丘下面，这里先给出选中的是谁，点一下滚过去。
  Widget _selectionBar() {
    final entity = _personal ? _personalEntity() : _entity(_primary);
    if (entity == null) return const SizedBox.shrink();
    final other = _personal ? null : _entity(_secondary);
    final steps = other == null && !_picking ? _stepKeys : const <String>[];
    final at = steps.isEmpty ? -1 : steps.indexOf(_primary!);
    final content = InkWell(
      onTap: _openDetail,
      child: Padding(
        padding: EdgeInsets.fromLTRB(steps.isEmpty ? 12 : 2, 9, 2, 9),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: other == null
                      ? entity.name
                      : '${entity.name} 对比 ${other.name}',
                  children: [
                    if (other == null)
                      TextSpan(
                        text: '  ${entity.subtitle}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: _kNightText,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              other == null
                  ? _scoreText(entity.score)
                  : '${_scoreText(entity.score)} : ${_scoreText(other.score)}',
              style: const TextStyle(
                fontSize: 17,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFeatures: _kTnum,
              ),
            ),
            Icon(
              _usesSheet || (_usesInline && _cardOpen)
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: _kNightText,
            ),
          ],
        ),
      ),
    );
    return Material(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          if (steps.isNotEmpty)
            _barButton(
              Icons.chevron_left_rounded,
              '上一个',
              at > 0 ? () => _step(-1) : null,
            ),
          Expanded(child: content),
          if (steps.isNotEmpty)
            _barButton(
              Icons.chevron_right_rounded,
              '下一个',
              at < steps.length - 1 ? () => _step(1) : null,
            ),
          if (other != null)
            _barButton(
              Icons.close_rounded,
              '结束对比',
              () => setState(() => _secondary = null),
            ),
        ],
      ),
    );
  }

  Widget _barButton(IconData icon, String tooltip, VoidCallback? onTap) =>
      IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, size: 22),
        color: Colors.white,
        disabledColor: Colors.white.withValues(alpha: 0.25),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        style: const ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );

  Widget _legend(bool wide, {bool sharing = false}) {
    final size = wide ? 12.0 : 11.0;
    final direction = switch (_layout) {
      Tag4DuneArrange.score => '越靠右分越高',
      Tag4DuneArrange.lighthouse => '越靠右灯塔分越高',
      _ => '越靠上分越高',
    };
    final entries = _personal
        ? [for (final (label, color) in _itemKinds) (label, color)]
        : [
            for (final grade
                in {for (final member in _visible) member.grade}.toList()..sort(
                  (a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)),
                ))
              (grade, tag4GradeTone(grade).fill),
            // 手机上状态按钮已经标了颜色，不再重复一遍。
            if (wide && _countOf(Tag4DuneState.attention) > 0)
              ('需关注', Tag4DuneState.attention.color),
          ];
    return Wrap(
      spacing: wide ? 12 : 9,
      runSpacing: wide ? 6 : 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_usesInline && !_personal && !sharing) ...[
          // 手机上刻度已经写了分数，只在人多、还没用过时提示怎么找人。
          if (!_lensLearned && _visible.length > 16)
            Text(
              '按住滑动找人',
              style: TextStyle(fontSize: size, color: _kNightText),
            ),
        ] else if (!sharing)
          Text(
            wide || _personal
                ? _caption
                : '$direction'
                      '${_lensLearned || _visible.length <= 16 ? '' : '，按住滑动找人'}',
            style: TextStyle(fontSize: size, color: _kNightText),
          ),
        for (final (label, color) in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: size - 2,
                height: size - 2,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                  border: label == kTag4PendingGrade
                      ? Border.all(color: const Color(0xFF8D7FBE))
                      : null,
                ),
              ),
              SizedBox(width: wide ? 5 : 4),
              Text(
                label,
                style: TextStyle(fontSize: size, color: _kNightText),
              ),
            ],
          ),
      ],
    );
  }

  String get _caption {
    if (_personal) {
      final index = _monthIndex;
      if (index != null) {
        final point = _data!.trend[index];
        final counts = _monthCounts(point);
        return '${_monthNumber(point)} 月：'
            '${[for (var i = 0; i < 4; i++) '${_itemKinds[i].$1} ${counts[i]}'].join('，')}';
      }
      return _unit == 1 ? '一粒沙是一件事，点月份看明细' : '一粒沙约 $_unit 件事，点月份看明细';
    }
    if (_layout == Tag4DuneArrange.lighthouse) {
      return '一个头像是一个人，越靠右灯塔得分越高，边框颜色是绩效档位';
    }
    return _layout == Tag4DuneArrange.score
        ? '一个头像是一个人，越靠右综合分越高，边框颜色是档位'
        : '一个头像是一个人，越靠上综合分越高，边框颜色是档位';
  }

  static String _scoreText(double? score) =>
      score == null ? '—' : '${score.round()}';

  // ── 详情与对比 ──────────────────────────────────────────────────────────

  /// 手机首页的详情面板。最多占屏幕六成，沙丘在后面跟着换人。
  Widget _sheetBody(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final a = _personal ? _personalEntity() : _entity(_primary);
    if (a == null) return const SizedBox.shrink();
    final b = _personal ? null : _entity(_secondary);
    final sub = dark
        ? Colors.white.withValues(alpha: 0.66)
        : const Color(0xFF6B6680);
    final steps = b == null ? _stepKeys : const <String>[];
    final at = steps.isEmpty ? -1 : steps.indexOf(_primary!);
    final order = a.isPerson ? (_filter?.label ?? '按综合分') : '小组';

    Widget arrow(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          onPressed: onTap,
          tooltip: tooltip,
          icon: Icon(icon, size: 26),
          color: dark ? const Color(0xFFD2C2FF) : _kPurpleInk,
          disabledColor: sub.withValues(alpha: 0.3),
        );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: steps.isEmpty
          ? null
          : (details) {
              final speed = details.primaryVelocity ?? 0;
              if (speed.abs() >= 240) _step(speed < 0 ? 1 : -1);
            },
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF1E1B2B) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: sub.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (steps.isNotEmpty)
                  Row(
                    children: [
                      arrow(
                        Icons.chevron_left_rounded,
                        '上一个',
                        at > 0 ? () => _step(-1) : null,
                      ),
                      Expanded(
                        child: Text(
                          at < 0
                              ? '$order，共 ${steps.length}'
                              : '$order ${at + 1} / ${steps.length}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: sub,
                            fontFeatures: _kTnum,
                          ),
                        ),
                      ),
                      arrow(
                        Icons.chevron_right_rounded,
                        '下一个',
                        at < steps.length - 1 ? () => _step(1) : null,
                      ),
                    ],
                  )
                else
                  const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: b == null ? _identity(a, dark, sub) : _versus(a, b),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (b != null) ...[
                          _verdict(a, b, dark),
                          const SizedBox(height: 4),
                        ],
                        ..._dimensionBars(a, b, dark),
                        const SizedBox(height: 8),
                        if (b == null)
                          _statGrid(a, dark, sub)
                        else
                          for (final (label, read) in _stats)
                            _statRow(label, read(a), read(b), dark, sub),
                        const SizedBox(height: 10),
                        Center(
                          child: _DuneRadar(
                            primary: a.scores,
                            secondary: b?.scores,
                            dark: dark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!_personal)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: _actions(a, b, dark),
                  )
                else
                  const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 六个指标排成两行，不用往下翻就能看完。
  Widget _statGrid(Tag4DuneEntity entity, bool dark, Color sub) {
    final stats = _stats;
    Widget cell((String, String Function(Tag4DuneEntity)) stat) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stat.$1,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: sub),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              stat.$2(entity),
              maxLines: 1,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: dark ? Colors.white : const Color(0xFF1D1B29),
                fontFeatures: _kTnum,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFF7F5FC),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var row = 0; row < stats.length; row += 3) ...[
            if (row > 0) const SizedBox(height: 10),
            Row(
              children: [
                for (final stat in stats.skip(row).take(3)) ...[
                  cell(stat),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _dimensionBars(Tag4DuneEntity a, Tag4DuneEntity? b, bool dark) =>
      [
        for (var i = 0; i < 4; i++)
          if (b != null)
            Tag4VersusBar(
              name: kTag4DimensionShortNames[i],
              left: a.scores[i],
              right: b.scores[i],
              dark: dark,
            )
          else
            _DimensionBar(
              name: kTag4DimensionShortNames[i],
              color: const [
                Color(0xFF7B5CD8),
                Color(0xFF3B6E96),
                Color(0xFF2F8F7E),
                Color(0xFFB07A2B),
              ][i],
              score: a.scores[i],
              dark: dark,
            ),
      ];

  Widget _verdict(Tag4DuneEntity a, Tag4DuneEntity b, bool dark) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: dark
          ? Colors.white.withValues(alpha: 0.06)
          : const Color(0xFFF7F5FC),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      tag4CompareVerdict(a, b),
      style: TextStyle(
        fontSize: 13,
        height: 1.5,
        color: dark ? Colors.white : const Color(0xFF4A4558),
      ),
    ),
  );

  int? _userIdOf(Tag4DuneEntity entity) =>
      _personal ? _data!.subjectUserId : entity.member?.userId;

  /// 灯塔和绩效两张小卡，点开的那张在下面原地展开。小组和全公司没有。
  List<Widget> _personSection(Tag4DuneEntity entity, bool dark) {
    final userId = _userIdOf(entity);
    if (widget.loadCards == null || userId == null || userId <= 0) {
      return const [];
    }
    if (!_historyAsked.contains(userId)) {
      // 正在 build，等这一帧结束再去取。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _askHistory(userId);
      });
    }
    final lighthouse = _cards?.lighthouse[userId];
    final performance = _performanceOf(userId);
    final history = _history[userId] ?? const <Tag4HistoryPoint>[];
    final fold = switch (_fold) {
      Tag4Fold.lighthouse when lighthouse == null => null,
      Tag4Fold.performance when performance == null => null,
      final value => value,
    };
    return [
      const SizedBox(height: 12),
      Tag4SmallCards(
        performanceMonth:
            tag4PerformanceMonth(_data!.monthKey) == _data!.monthKey
            ? null
            : int.parse(tag4PerformanceMonth(_data!.monthKey).split('-').last),
        month: int.tryParse(_data!.monthKey.split('-').last) ?? 0,
        status:
            _cards?.status ??
            (_cardsFailed ? Tag4LighthouseStatus.unavailable : null),
        lighthouse: lighthouse,
        performance: performance,
        history: history,
        fold: fold,
        onFold: _toggleFold,
        dark: dark,
      ),
      if (fold == Tag4Fold.lighthouse) ...[
        const SizedBox(height: 12),
        Tag4Reveal(
          key: const ValueKey<String>('tag4-fold-lighthouse'),
          child: Tag4LighthouseDetail(data: lighthouse!, dark: dark),
        ),
      ],
      if (fold == Tag4Fold.performance) ...[
        const SizedBox(height: 12),
        Tag4Reveal(
          key: const ValueKey<String>('tag4-fold-performance'),
          child: Tag4PerformanceDetail(
            data: performance!,
            history: history,
            dark: dark,
          ),
        ),
      ],
    ];
  }

  /// 两个人都有灯塔项目时才比。
  List<Widget> _lighthouseVersus(
    Tag4DuneEntity a,
    Tag4DuneEntity b,
    bool dark,
    Color sub,
  ) {
    final left = _cards?.lighthouse[a.member?.userId];
    final right = _cards?.lighthouse[b.member?.userId];
    if (left == null || right == null) return const [];
    String score(Tag4Lighthouse x) =>
        x.score == null ? '—' : x.score!.toStringAsFixed(1);
    String money(Tag4Figure x) =>
        '${tag4CompactMoney(x.value)} ${tag4MomText(x.momPct)}'.trim();
    return [
      _statRow('灯塔得分', score(left), score(right), dark, sub),
      _statRow('灯塔营收', money(left.revenue), money(right.revenue), dark, sub),
      _statRow('灯塔利润', money(left.profit), money(right.profit), dark, sub),
    ];
  }

  /// 手机首页：沙丘下面原地展开的卡片，下面的会议、审批顺着往下排。
  Widget _inlineCard(double width) => AnimatedSize(
    duration: _quick,
    onEnd: () {
      if (!_revealCard) return;
      _revealCard = false;
      if (_cardOpen) _showCard();
    },
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: _cardOpen
        ? _inlineBody(width)
        : SizedBox(width: width, height: 0),
  );

  Widget _inlineBody(double width) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final a = _personal ? _personalEntity() : _entity(_primary);
    if (a == null) return SizedBox(width: width, height: 0);
    final b = _personal ? null : _entity(_secondary);
    final sub = dark
        ? Colors.white.withValues(alpha: 0.66)
        : const Color(0xFF6B6680);
    final fill = dark ? const Color(0xFF1E1B2B) : Colors.white;
    final border = dark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFE4DDF3);
    final facing = !_personal && (b != null || _picking);
    final section = facing ? const <Widget>[] : _personSection(a, dark);
    final reading =
        section.isNotEmpty &&
        (_fold == Tag4Fold.lighthouse || _fold == Tag4Fold.performance) &&
        section.length > 2;
    final notch = facing ? null : _notchX();
    return Padding(
      // 上面留出尖角的位置。
      padding: const EdgeInsets.only(top: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            key: _cardKey,
            width: width,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: border),
            ),
            child: _cardMotion(
              // 换对手时卡片不重来，沙丘在原地变高变矮。
              facing ? '${a.key}|vs' : a.key,
              canSwipe: !facing && !_personal,
              padding: facing ? EdgeInsets.zero : const EdgeInsets.all(13),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (facing) ...[
                    _versus(a, b),
                    Padding(
                      padding: const EdgeInsets.all(13),
                      child: b == null
                          ? _opponentButtons(a, dark)
                          : _versusBody(a, b, dark, sub),
                    ),
                  ] else
                    _inlineIdentity(a, dark, sub),
                  ...section,
                  if (facing)
                    const SizedBox.shrink()
                  else if (!reading) ...[
                    const SizedBox(height: 10),
                    _dimensionCells(a, dark, sub),
                    // 小组没有两张小卡，指标直接铺开。
                    if (section.isEmpty) ...[
                      const SizedBox(height: 8),
                      _statGrid(a, dark, sub),
                    ] else
                      _moreFold(a, dark, sub),
                    if (!_personal) ...[
                      const SizedBox(height: 12),
                      _inlineActions(a, dark),
                    ],
                  ] else if (!_personal) ...[
                    const SizedBox(height: 14),
                    _stepFooter(dark),
                  ],
                ],
              ),
            ),
          ),
          if (notch != null)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              left: (notch - 11).clamp(16.0, math.max(16.0, width - 38)),
              top: -9.5,
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(22, 11),
                  painter: Tag4CardNotch(fill, border),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 换人时新内容从对应方向滑进来，旧的淡出；卡片上左右滑也能换人。
  Widget _cardMotion(
    String key,
    Widget child, {
    required bool canSwipe,
    EdgeInsets padding = const EdgeInsets.all(13),
  }) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: canSwipe
            ? (details) {
                final speed = details.primaryVelocity ?? 0;
                if (speed.abs() < 240) return;
                final offset = speed < 0 ? 1 : -1;
                if (widget.inChat &&
                    (_fold == Tag4Fold.performance ||
                        _fold == Tag4Fold.lighthouse)) {
                  _stepFromFooter(offset);
                } else {
                  _step(offset);
                }
              }
            : null,
        child: Material(
          type: MaterialType.transparency,
          child: AnimatedSwitcher(
            duration: _quick * 0.75,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  // 旧内容原地淡出，只有新内容带方向。
                  begin: child.key == ValueKey<String>(key)
                      ? Offset(0.12 * _stepFrom, 0)
                      : Offset.zero,
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            // 高度只跟新内容走，旧内容盖在上面淡出，不会把卡片撑高一下。
            layoutBuilder: (current, previous) => Stack(
              children: [
                for (final old in previous)
                  Positioned(left: 0, top: 0, right: 0, child: old),
                ?current,
              ],
            ),
            child: Padding(
              key: ValueKey<String>(key),
              padding: padding,
              child: child,
            ),
          ),
        ),
      );

  final _detailContacts =
      <(ConversationService, int), Future<NativeContact?>>{};

  Widget _detailAvatar(
    Tag4DuneEntity entity,
    Widget Function(NativeContact?) build,
  ) {
    final id = _userIdOf(entity);
    final service = widget.avatarService;
    if (id == null ||
        id <= 0 ||
        (widget.inChat && widget.loadCards == null) ||
        (entity.member?.avatarUrl ?? '').isNotEmpty ||
        (entity.member?.avatarObjectKey ?? '').isNotEmpty)
      return build(null);
    return FutureBuilder<NativeContact?>(
      key: ValueKey((service, id)),
      future: _detailContacts.putIfAbsent((
        service,
        id,
      ), () => ContactService(session: service.session).fetchContact(id)),
      builder: (_, snapshot) =>
          build(snapshot.data?.userId == id ? snapshot.data : null),
    );
  }

  /// 头像外圈是绩效档位的颜色，和沙丘里的边框对得上；组写人数。
  Widget _facePlate(Tag4DuneEntity entity, {double box = 48}) {
    final tone = tag4GradeTone(entity.grade);
    final member = entity.member;
    final person = member != null || _personal;
    final initial = entity.name.isEmpty ? '?' : entity.name.characters.first;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: person ? tone.fill : const Color(0xFFEFEAFA),
        borderRadius: BorderRadius.circular(box * 0.29),
      ),
      child: person
          ? _detailAvatar(
              entity,
              (contact) => ImUserAvatar(
                initial: initial,
                seed: _userIdOf(entity) ?? 0,
                size: box - 6,
                borderRadius: box * 0.29 - 3,
                avatarPreset: contact?.avatarPreset ?? member?.avatarPreset,
                avatarObjectKey:
                    contact?.avatarObjectKey ?? member?.avatarObjectKey,
                avatarUrl: contact?.avatarUrl ?? member?.avatarUrl,
                avatarService: widget.avatarService,
                fallbackBackground: tone.fill,
                fallbackForeground: tone.ink,
              ),
            )
          : Text(
              person ? initial : '${entity.count}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: person ? tone.ink : _kPurpleInk,
              ),
            ),
    );
  }

  /// 卡片头：头像、名字、分数、收起。
  Widget _inlineIdentity(Tag4DuneEntity entity, bool dark, Color sub) {
    final member = entity.member;
    final score = _layout == Tag4DuneArrange.lighthouse && member != null
        ? _lighthouseScore(member.userId)?.toDouble()
        : entity.score;
    return Row(
      children: [
        _facePlate(entity),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entity.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: dark ? Colors.white : const Color(0xFF1D1B29),
                ),
              ),
              Text(
                entity.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, height: 1.45, color: sub),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _scoreText(score),
              style: TextStyle(
                fontSize: 26,
                height: 1.05,
                fontWeight: FontWeight.w700,
                color: dark ? const Color(0xFFD2C2FF) : const Color(0xFF6A4FC9),
                fontFeatures: _kTnum,
              ),
            ),
            Text(
              _layout == Tag4DuneArrange.lighthouse && member != null
                  ? '灯塔得分'
                  : '综合分',
              style: TextStyle(fontSize: 11.5, height: 1.45, color: sub),
            ),
          ],
        ),
        IconButton(
          tooltip: '收起',
          onPressed: _openDetail,
          icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 24),
          color: sub,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  /// 两个等宽的大按钮。「本组」「全公司」挪到了点对比之后的提示条里；
  /// 没有切换视角授权的人，第二个按钮直接给最常用的「比本组」。
  Widget _inlineActions(Tag4DuneEntity entity, bool dark) {
    final member = entity.member;
    final viewAs = widget.onViewAs;
    final second = member == null
        ? _action(
            '比$_everyoneLabel',
            dark,
            () => _compareWith(Tag4DuneEntity.everyoneKey),
          )
        : viewAs != null && member.userId != widget.selfUserId
        ? _action('看 TA 的视角', dark, () => viewAs(member))
        : _action(
            '比本组',
            dark,
            () => _compareWith(Tag4DuneEntity.groupKey(member.departmentId)),
          );
    return Row(
      children: [
        Expanded(
          child: _action('选人或组对比', dark, hot: true, () {
            setState(() => _picking = true);
            _backToStage();
          }),
        ),
        const SizedBox(width: 10),
        Expanded(child: second),
      ],
    );
  }

  Widget _stepFooter(bool dark) {
    final keys = _stepKeys;
    final at = keys.indexOf(_primary ?? '');
    String? nameAt(int index) => at < 0 || index < 0 || index >= keys.length
        ? null
        : _entity(keys[index])?.name;
    return Tag4StepFooter(
      previous: nameAt(at - 1),
      next: nameAt(at + 1),
      onStep: _stepFromFooter,
      dark: dark,
    );
  }

  /// 选中的人（或组名）在沙丘里的横向位置，尖角指着它。
  double? _notchX() {
    final key = _primary;
    final scene = _scene;
    if (_personal || key == null || scene == null) return null;
    final slot = scene.slots[key];
    if (slot != null) return 12 + slot.centerX;
    for (final label in scene.labels) {
      if (label.key == key) return 12 + label.x + label.width / 2;
    }
    return null;
  }

  Widget _dimensionCells(Tag4DuneEntity entity, bool dark, Color sub) => Row(
    children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 7, 6, 8),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.06)
                  : const Color(0xFFF7F5FC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    kTag4DimensionShortNames[i],
                    maxLines: 1,
                    style: TextStyle(fontSize: 11.5, color: sub),
                  ),
                ),
                Text(
                  entity.scores[i] == null ? '—' : '${entity.scores[i]}',
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: dark ? Colors.white : const Color(0xFF1D1B29),
                    fontFeatures: _kTnum,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  /// 任务、工资、奖惩和四维图原来就有，收在一行里，点开才占地方。
  Widget _moreFold(Tag4DuneEntity entity, bool dark, Color sub) {
    final open = _fold == Tag4Fold.more;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => _toggleFold(Tag4Fold.more),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.inChat ? '任务与四维图' : '任务、工资、奖惩、四维图',
                    style: TextStyle(fontSize: 12.5, color: sub),
                  ),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 20,
                  color: sub,
                ),
              ],
            ),
          ),
        ),
        if (open) ...[
          _statGrid(entity, dark, sub),
          const SizedBox(height: 8),
          Center(
            child: _DuneRadar(
              primary: entity.scores,
              secondary: null,
              dark: dark,
            ),
          ),
        ],
      ],
    );
  }

  Widget _detail() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final a = _personal ? _personalEntity() : _entity(_primary);
    if (a == null) return const SizedBox.shrink();
    final b = _personal ? null : _entity(_secondary);
    final sub = dark
        ? Colors.white.withValues(alpha: 0.66)
        : const Color(0xFF6B6680);
    final line = dark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFEEE9F7);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(dark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (b == null) _identity(a, dark, sub) else _versus(a, b),
          if (b == null) ..._personSection(a, dark),
          const SizedBox(height: 8),
          Center(
            child: _DuneRadar(
              primary: a.scores,
              secondary: b?.scores,
              dark: dark,
            ),
          ),
          const SizedBox(height: 6),
          ..._dimensionBars(a, b, dark),
          Divider(height: 18, thickness: 1, color: line),
          for (final (label, read) in _stats)
            _statRow(label, read(a), b == null ? null : read(b), dark, sub),
          if (b != null) ..._lighthouseVersus(a, b, dark, sub),
          if (b != null) ...[const SizedBox(height: 8), _verdict(a, b, dark)],
          if (!_personal) ...[const SizedBox(height: 12), _actions(a, b, dark)],
        ],
      ),
    );
  }

  static BoxDecoration _cardDecoration(bool dark) => BoxDecoration(
    color: dark ? const Color(0xFF1E1B2B) : Colors.white,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(
      color: dark
          ? Colors.white.withValues(alpha: 0.08)
          : const Color(0xFFE9E3F5),
      width: 0.85,
    ),
    boxShadow: dark
        ? null
        : const [
            BoxShadow(
              color: Color(0x0A1D1B29),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
  );

  Tag4DuneEntity _personalEntity() {
    final data = _data!;
    return Tag4DuneEntity(
      key: Tag4DuneEntity.personKey(data.subjectUserId),
      name: data.userName,
      subtitle: data.userTitle,
      scores: Tag4DuneEntity.dimensionScores(data.dimensions),
      score: tag4AverageScore(data.dimensions)?.toDouble(),
      coefficient:
          _performanceOf(data.subjectUserId)?.coefficient ?? data.coefficient,
      onTimeRate: data.hasTaskOnTimeData ? data.taskOnTimeRate : null,
      taskDone: data.taskDone,
      taskTotal: data.taskTotal,
      taskOverdue: data.taskOverdue,
      netSalary: data.hasPayrollData ? data.netSalary : null,
      rewardNet: data.rewardPenaltyNet,
      grade: (_performanceOf(data.subjectUserId)?.grade.isNotEmpty ?? false)
          ? _performanceOf(data.subjectUserId)!.grade
          : data.grade,
    );
  }

  Widget _identity(Tag4DuneEntity entity, bool dark, Color sub) {
    final tone = tag4GradeTone(entity.grade);
    final member = entity.member;
    final person = member != null || _personal;
    final initial = entity.name.isEmpty ? '?' : entity.name.characters.first;
    return Row(
      children: [
        if (person)
          _detailAvatar(
            entity,
            (contact) => ImUserAvatar(
              initial: initial,
              seed: _userIdOf(entity) ?? 0,
              size: 46,
              borderRadius: 13,
              avatarPreset: contact?.avatarPreset ?? member?.avatarPreset,
              avatarObjectKey:
                  contact?.avatarObjectKey ?? member?.avatarObjectKey,
              avatarUrl: contact?.avatarUrl ?? member?.avatarUrl,
              avatarService: widget.avatarService,
              fallbackBackground: tone.fill,
              fallbackForeground: tone.ink,
            ),
          )
        else
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: person ? tone.fill : const Color(0xFFEFEAFA),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Text(
              person ? initial : '${entity.count}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: person ? tone.ink : _kPurpleInk,
              ),
            ),
          ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entity.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: dark ? Colors.white : const Color(0xFF1D1B29),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                entity.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: sub),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _scoreText(entity.score),
              style: TextStyle(
                fontSize: 25,
                height: 1.05,
                fontWeight: FontWeight.w700,
                color: dark ? const Color(0xFFD2C2FF) : const Color(0xFF6A4FC9),
                fontFeatures: _kTnum,
              ),
            ),
            Text('综合分', style: TextStyle(fontSize: 11.5, color: sub)),
          ],
        ),
      ],
    );
  }

  Tag4VersusSide _versusSide(Tag4DuneEntity entity) => Tag4VersusSide(
    id: entity.key,
    name: entity.name,
    note: entity.member == null
        ? '${entity.subtitle}平均'
        : (entity.member!.role.isEmpty
              ? entity.member!.department
              : entity.member!.role),
    score: entity.score?.round(),
    face: entity.isPerson ? _facePlate(entity, box: 52) : _crowdFaces(entity),
  );

  /// 组和全公司站三个分最高的人。
  Widget _crowdFaces(Tag4DuneEntity entity) {
    final people = entity.key == Tag4DuneEntity.everyoneKey
        ? _members
        : [
            for (final group in _groups)
              if (group.entity.key == entity.key) ...group.members,
          ];
    const box = 32.0;
    const step = 22.0;
    final shown = people.take(3).toList();
    return SizedBox(
      width: box + step * math.max(0, shown.length - 1),
      height: box,
      child: Stack(
        children: [
          for (final (index, member) in shown.indexed)
            Positioned(
              left: step * index,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(box * 0.29),
                  border: Border.all(color: kDuneNight, width: 1),
                ),
                child: _facePlate(Tag4DuneEntity.person(member), box: box),
              ),
            ),
        ],
      ),
    );
  }

  /// 对阵图。不在手机首页的卡片里时，自己带圆角。
  Widget _versus(Tag4DuneEntity a, Tag4DuneEntity? b) {
    final band = Tag4VersusBand(
      left: _versusSide(a),
      right: b == null ? null : _versusSide(b),
    );
    return _usesInline
        ? band
        : ClipRRect(borderRadius: BorderRadius.circular(16), child: band);
  }

  String get _everyoneLabel =>
      widget.chatScope ??
      (_shown == Tag4Perspective.executive ? '全公司' : '全团队');

  /// 只转发了一个部门时，「本组」就是全体，不重复给。
  bool _offersEveryone(Tag4DuneEntity a) =>
      widget.chatScope == null || a.member == null;

  /// 还没选对手：最常比的两个直接给出来，再加一个搜名字。
  Widget _opponentButtons(Tag4DuneEntity a, bool dark) => Row(
    children: [
      if (a.member case final member?) ...[
        Expanded(
          child: _action(
            '本组',
            dark,
            () => _compareWith(Tag4DuneEntity.groupKey(member.departmentId)),
          ),
        ),
      ],
      if (_offersEveryone(a)) ...[
        if (a.member != null) const SizedBox(width: 8),
        Expanded(
          child: _action(
            _everyoneLabel,
            dark,
            () => _compareWith(Tag4DuneEntity.everyoneKey),
          ),
        ),
      ],
      if (_canSearch) ...[
        const SizedBox(width: 8),
        Expanded(
          child: _action('搜名字', dark, hot: true, widget.finder!.show),
        ),
      ],
    ],
  );

  /// 手机首页的对比内容：换对手、一句结论、四个维度、关键指标，其余折叠。
  Widget _versusBody(Tag4DuneEntity a, Tag4DuneEntity b, bool dark, Color sub) {
    final member = a.member;
    final groupKey = member == null
        ? null
        : Tag4DuneEntity.groupKey(member.departmentId);
    // 每一项对应的对手；最后一项是去沙丘里另选。
    final opponents = <(String, String?)>[
      if (groupKey != null) ('本组', groupKey),
      if (_offersEveryone(a)) (_everyoneLabel, Tag4DuneEntity.everyoneKey),
      ('选别人', null),
    ];
    final at = opponents.indexWhere((item) => item.$2 == b.key);
    final open = _fold == Tag4Fold.more;
    final other = b.member;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tag4OpponentTabs(
          labels: [for (final (label, _) in opponents) label],
          selected: at < 0 ? opponents.length - 1 : at,
          dark: dark,
          onSelect: (index) {
            final key = opponents[index].$2;
            if (key != null) {
              if (key != b.key) _compareWith(key);
              return;
            }
            HapticFeedback.selectionClick();
            setState(() {
              _secondary = null;
              _picking = true;
            });
            _backToStage();
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(1, 12, 1, 4),
          child: Text(
            tag4CompareVerdict(a, b),
            style: TextStyle(
              fontSize: 14,
              height: 1.55,
              color: dark ? Colors.white : const Color(0xFF1D1B29),
            ),
          ),
        ),
        ..._dimensionBars(a, b, dark),
        const SizedBox(height: 6),
        ..._versusRows(a, b, dark, folded: false),
        InkWell(
          onTap: () => _toggleFold(Tag4Fold.more),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.09)
                      : const Color(0xFFEEE9F7),
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.inChat ? '任务与四维图' : '任务、工资、奖惩、四维图',
                    style: TextStyle(fontSize: 12.5, color: sub),
                  ),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 20,
                  color: sub,
                ),
              ],
            ),
          ),
        ),
        if (open) ...[
          ..._versusRows(a, b, dark, folded: true),
          const SizedBox(height: 8),
          Center(
            child: _DuneRadar(
              primary: a.scores,
              secondary: b.scores,
              dark: dark,
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            if (other != null) ...[
              Expanded(
                child: _action('看${other.name}的卡片', dark, () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _primary = b.key;
                    _secondary = null;
                    _stepFrom = 1;
                  });
                }),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: _action(
                '结束对比',
                dark,
                () => setState(() => _secondary = null),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 关键指标放外面，任务明细和工资奖惩收在折叠里。
  List<Widget> _versusRows(
    Tag4DuneEntity a,
    Tag4DuneEntity b,
    bool dark, {
    required bool folded,
  }) {
    // 两边都有数才比高低，大于 0 是左边好。
    int lead(num? left, num? right) =>
        left == null || right == null ? 0 : left.compareTo(right);
    double? grade(Tag4DuneEntity e) =>
        e.isPerson && e.grade == kTag4PendingGrade ? null : e.coefficient;
    final leads = <String, int>{
      '绩效': lead(grade(a), grade(b)),
      '任务按期率': lead(a.onTimeRate, b.onTimeRate),
      // 逾期越少越好；组和公司是合计，和个人不可比。
      '逾期': a.isPerson && b.isPerson ? lead(b.taskOverdue, a.taskOverdue) : 0,
    };
    const upfront = {'绩效', '任务按期率'};
    final left = _cards?.lighthouse[a.member?.userId];
    final right = _cards?.lighthouse[b.member?.userId];
    String money(Tag4Figure x) =>
        '${tag4CompactMoney(x.value)} ${tag4MomText(x.momPct)}'.trim();
    String score(double? x) => x == null ? '—' : x.toStringAsFixed(1);
    Widget row(String label, String l, String r, int lead) => Tag4VersusRow(
      label: label,
      left: l,
      right: r,
      lead: lead,
      dark: dark,
    );
    return [
      for (final (label, read) in _stats)
        if (upfront.contains(label) != folded)
          row(label, read(a), read(b), leads[label] ?? 0),
      if (!folded && left != null && right != null) ...[
        row(
          '灯塔得分',
          score(left.score),
          score(right.score),
          lead(left.score, right.score),
        ),
        row(
          '灯塔营收',
          money(left.revenue),
          money(right.revenue),
          lead(left.revenue.value, right.revenue.value),
        ),
        row(
          '灯塔利润',
          money(left.profit),
          money(right.profit),
          lead(left.profit.value, right.profit.value),
        ),
      ],
    ];
  }

  List<(String, String Function(Tag4DuneEntity))> get _stats {
    final span = _usingYear
        ? '全年'
        : '${int.tryParse(_data!.monthKey.split('-').last) ?? ''} 月';
    return [
      (
        '绩效',
        (e) => e.isPerson || _personal
            ? (e.grade == kTag4PendingGrade
                  ? kTag4PendingGrade
                  : '${e.grade} / ${e.coefficient.toStringAsFixed(2)}')
            : '均 ${e.coefficient.toStringAsFixed(2)}',
      ),
      ('任务按期率', (e) => e.onTimeRate == null ? '—' : '${e.onTimeRate}%'),
      (
        '完成任务',
        (e) => e.taskTotal == 0 ? '—' : '${e.taskDone} / ${e.taskTotal}',
      ),
      ('逾期', (e) => '${e.taskOverdue} 项'),
      if (!widget.inChat)
        (
          '$span实发',
          (e) => e.netSalary == null
              ? '待导入'
              : '${e.isPerson || _personal || widget.masked ? '' : '人均 '}'
                    '${formatTag4Currency(e.netSalary!, masked: widget.masked)}',
        ),
      if (!widget.inChat)
        (
          '$span奖惩',
          (e) => formatTag4Currency(
            e.rewardNet,
            masked: widget.masked,
            showSign: true,
          ),
        ),
    ];
  }

  Widget _statRow(
    String label,
    String primary,
    String? secondary,
    bool dark,
    Color sub,
  ) {
    TextStyle value(Color color) => TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: color,
      fontFeatures: _kTnum,
    );
    final name = Text(label, style: TextStyle(fontSize: 12.5, color: sub));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: secondary == null
          ? Row(
              children: [
                name,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    primary,
                    textAlign: TextAlign.right,
                    style: value(dark ? Colors.white : const Color(0xFF1D1B29)),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    primary,
                    style: value(dark ? const Color(0xFFD2C2FF) : _kPurpleInk),
                  ),
                ),
                name,
                Expanded(
                  child: Text(
                    secondary,
                    textAlign: TextAlign.right,
                    style: value(dark ? kDuneGold : _kCopperInk),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _actions(Tag4DuneEntity a, Tag4DuneEntity? b, bool dark) {
    final member = a.member;
    final buttons = <Widget>[
      if (b != null) ...[
        _action('换一个对比', dark, hot: true, () {
          setState(() {
            _secondary = null;
            _picking = true;
          });
          _backToStage();
        }),
        _action('结束对比', dark, () => setState(() => _secondary = null)),
      ] else ...[
        _action('选人或组对比', dark, hot: true, () {
          setState(() => _picking = true);
          _backToStage();
        }),
        if (member != null)
          _action(
            '比本组',
            dark,
            () => _compareWith(Tag4DuneEntity.groupKey(member.departmentId)),
          ),
        _action(
          '比$_everyoneLabel',
          dark,
          () => _compareWith(Tag4DuneEntity.everyoneKey),
        ),
      ],
      if (member != null && widget.onOpenMember != null)
        _action('完整画像', dark, () {
          _closeSheet();
          widget.onOpenMember!(member, _members);
        }),
      if (member != null &&
          widget.onViewAs != null &&
          member.userId != widget.selfUserId)
        _action('看 TA 的视角', dark, () {
          _closeSheet();
          widget.onViewAs!(member);
        }),
    ];
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  /// 手机上点「选人对比」后要回到沙丘才能点人。
  void _backToStage() {
    _closeSheet();
    final target = _stageKey.currentContext;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !target.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
          alignment: 0.3,
        ),
      );
    });
  }

  Widget _action(
    String label,
    bool dark,
    VoidCallback onTap, {
    bool hot = false,
  }) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 42),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      foregroundColor: hot
          ? Colors.white
          : (dark ? const Color(0xFFD2C2FF) : _kPurpleInk),
      backgroundColor: hot
          ? const Color(0xFF6A4FC9)
          : (dark
                ? Colors.white.withValues(alpha: 0.08)
                : DunesColors.brandPurpleSoft),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
    child: Text(label),
  );

  Widget _tableCard(bool wide) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.fromLTRB(wide ? 18 : 12, 16, wide ? 18 : 12, 8),
      decoration: _cardDecoration(dark),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '每个组，每个人',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: dark ? Colors.white : const Color(0xFF1D1B29),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '点组名展开成员，点表头排序，颜色越深分越高',
              style: TextStyle(
                fontSize: 12,
                color: dark
                    ? Colors.white.withValues(alpha: 0.66)
                    : const Color(0xFF6B6680),
              ),
            ),
            const SizedBox(height: 4),
            Tag4HeatTable(
              groups: _groups,
              masked: widget.masked,
              onSelectGroup: (id) => _select(Tag4DuneEntity.groupKey(id)),
              onSelectPerson: (member) {
                _select(Tag4DuneEntity.personKey(member.userId));
                // 总表在详情下面，选完人滚回去才看得到结果。
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _showDetail();
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 夜空卡片里的小胶囊：可点的是筛选，不可点的是指标。
class _NightChip extends StatelessWidget {
  const _NightChip({
    required this.label,
    required this.value,
    this.dot,
    this.selected = false,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool compact;
  final Color? dot;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? const Color(0xFF2B2160) : Colors.white;
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: BoxConstraints(minHeight: compact ? 27 : 34),
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 9, vertical: 4)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white
                : Colors.white.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dot,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: compact ? 12 : 12.5,
                  color: selected ? ink : _kNightText,
                ),
              ),
              SizedBox(width: compact ? 4 : 6),
              Text(
                value,
                style: TextStyle(
                  fontSize: compact ? 12.5 : 13.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFeatures: _kTnum,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelect,
    this.compact = false,
  });

  final List<T> values;
  final bool compact;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final value in values)
          Semantics(
            button: true,
            selected: value == selected,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: value == selected ? null : () => onSelect(value),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                constraints: BoxConstraints(minHeight: compact ? 28 : 36),
                padding: compact
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: value == selected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  labelOf(value),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: compact ? 12.5 : 13,
                    fontWeight: value == selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: value == selected
                        ? const Color(0xFF2B2160)
                        : const Color(0xFFE4DCF8),
                    fontFeatures: _kTnum,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 单人的一条进度条；对比用 [Tag4VersusBar]。
class _DimensionBar extends StatelessWidget {
  const _DimensionBar({
    required this.name,
    required this.color,
    required this.score,
    required this.dark,
  });

  final String name;
  final Color color;
  final int? score;
  final bool dark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6.5),
    child: Row(
      children: [
        SizedBox(
          width: 62,
          child: Text(
            name,
            style: TextStyle(
              fontSize: 12.5,
              color: dark ? Colors.white70 : const Color(0xFF4A4558),
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Container(
              height: 8,
              color: color.withValues(alpha: 0.13),
              alignment: Alignment.centerLeft,
              child: AnimatedFractionallySizedBox(
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerLeft,
                widthFactor: ((score ?? 0) / 100).clamp(0.0, 1.0),
                heightFactor: 1,
                child: ColoredBox(color: color),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 26,
          child: Text(
            score == null ? '—' : '$score',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: dark ? Colors.white : const Color(0xFF1D1B29),
              fontFeatures: _kTnum,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ScoresTween extends Tween<List<double>> {
  _ScoresTween({super.end});

  @override
  List<double> lerp(double t) => [
    for (var i = 0; i < end!.length; i++) begin![i] + (end![i] - begin![i]) * t,
  ];
}

/// 四维雷达：对比时两个多边形叠在一起，换人时形状平滑变化。
class _DuneRadar extends StatelessWidget {
  const _DuneRadar({
    required this.primary,
    required this.secondary,
    required this.dark,
  });

  final List<int?> primary;
  final List<int?>? secondary;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final other = secondary;
    final values = <double>[
      for (final score in primary) (score ?? 0) / 100,
      for (var i = 0; i < 4; i++) (other?[i] ?? 0) / 100,
      other == null ? 0 : 1,
    ];
    return TweenAnimationBuilder<List<double>>(
      tween: _ScoresTween(end: values),
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) => CustomPaint(
        size: const Size(270, 184),
        painter: _DuneRadarPainter(
          values: animated,
          dark: dark,
          textStyle: DefaultTextStyle.of(context).style,
        ),
      ),
    );
  }
}

class _DuneRadarPainter extends CustomPainter {
  const _DuneRadarPainter({
    required this.values,
    required this.dark,
    required this.textStyle,
  });

  /// 前 4 个是主对象，接着 4 个是对比对象，最后一个是对比对象的显隐。
  final List<double> values;
  final bool dark;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.height / 2 - 20;
    Offset vertex(int axis, double value) => switch (axis) {
      0 => center.translate(0, -radius * value),
      1 => center.translate(radius * value, 0),
      2 => center.translate(0, radius * value),
      _ => center.translate(-radius * value, 0),
    };
    Path polygon(double Function(int axis) valueOf) => Path()
      ..addPolygon([
        for (var axis = 0; axis < 4; axis++) vertex(axis, valueOf(axis)),
      ], true);

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF7B5CD8).withValues(alpha: dark ? 0.34 : 0.18);
    for (final ring in const [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawPath(polygon((_) => ring), grid);
    }
    canvas
      ..drawLine(vertex(0, 1), vertex(2, 1), grid)
      ..drawLine(vertex(3, 1), vertex(1, 1), grid);

    void area(int offset, Color color, double opacity) {
      if (opacity <= 0.01) return;
      final path = polygon((axis) => values[offset + axis].clamp(0.0, 1.0));
      canvas
        ..drawPath(
          path,
          Paint()..color = color.withValues(alpha: 0.2 * opacity),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round
            ..color = color.withValues(alpha: opacity),
        );
    }

    area(4, const Color(0xFFB07A2B), values[8].clamp(0.0, 1.0));
    area(0, dark ? const Color(0xFFB69BFF) : const Color(0xFF6B4FD1), 1);

    for (var axis = 0; axis < 4; axis++) {
      final painter = TextPainter(
        text: TextSpan(
          text: kTag4DimensionShortNames[axis],
          style: textStyle.copyWith(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: FontWeight.w400,
            color: dark ? Colors.white70 : const Color(0xFF4A4558),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tip = vertex(axis, 1);
      painter
        ..paint(canvas, switch (axis) {
          0 => tip.translate(-painter.width / 2, -painter.height - 4),
          1 => tip.translate(7, -painter.height / 2),
          2 => tip.translate(-painter.width / 2, 4),
          _ => tip.translate(-painter.width - 7, -painter.height / 2),
        })
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _DuneRadarPainter oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.values != values;
}

/// 夜空卡片里的小转圈：数据正在更新，旧沙丘先留着。
class _NightSpinner extends StatelessWidget {
  const _NightSpinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 13,
    height: 13,
    child: CircularProgressIndicator(strokeWidth: 1.8, color: kDuneGold),
  );
}

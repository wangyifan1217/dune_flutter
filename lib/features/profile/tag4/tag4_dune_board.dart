import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_theme.dart';
import '../../chat/user_avatar_widget.dart';
import '../../conversation/conversation_service.dart';
import '../work_profile_service.dart';
import 'tag4_dune_avatar.dart';
import 'tag4_dune_layout.dart';
import 'tag4_dune_people.dart';
import 'tag4_dune_stage.dart';
import 'tag4_heat_table.dart';
import 'tag4_models.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];
const Color _kNightText = Color(0xFFD9D0F2);
const Color _kPurpleInk = Color(0xFF5A3FBC);
const Color _kCopperInk = Color(0xFF84591A);

/// 全年汇总的加载函数：[onProgress] 回报已完成的月份数和总月份数。
typedef Tag4YearLoader =
    Future<List<Tag4TeamMember>> Function(
      Tag4Perspective perspective,
      void Function(int done, int total) onProgress,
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
    this.onOpenMember,
    this.onViewAs,
    this.subjectBar,
    this.embedded = false,
  });

  final Tag4Perspective perspective;

  /// 正在加载时为 null，此时继续显示上一份沙丘，等数据到了再飞。
  final Tag4MonthSnapshot? data;
  final bool loading;
  final bool masked;
  final int selfUserId;
  final ConversationService avatarService;
  final Tag4YearLoader? loadYear;
  final void Function(Tag4TeamMember member, List<Tag4TeamMember> members)?
  onOpenMember;

  /// 只有被授权切换员工视角的人才传。
  final ValueChanged<Tag4TeamMember>? onViewAs;
  final Widget? subjectBar;

  /// 放在「我的」首页时为 true：不带每组每人总表；手机上详情先收起，
  /// 点开才展开，免得把下面的会议、审批推得太远。
  final bool embedded;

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
  bool _detailOpen = false;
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
  Object? _sceneCacheKey;
  DuneScene? _scene;
  Object? _specksCacheKey;
  List<DuneSpeck> _specks = const [];
  int _membersVersion = 0;
  int _unit = 1;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _accept();
  }

  @override
  void didUpdateWidget(covariant Tag4DuneBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) _accept();
  }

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
    }
    _monthIndex = null;
    _rebuildMembers();
    if (_yearMode && !_personal && !_yearCache.containsKey(_yearKey)) {
      unawaited(_startYear());
    }
  }

  void _rebuildMembers() {
    final data = _data;
    if (data == null) return;
    final month = switch (_shown) {
      Tag4Perspective.personal => const <Tag4TeamMember>[],
      Tag4Perspective.manager => data.teamMembers,
      Tag4Perspective.executive => data.companyDirectory,
    };
    _members = [...(_usingYear ? _yearCache[_yearKey]! : month)]
      ..sort(compareTag4DuneMembers);
    _groups = tag4DuneGroups(_members);
    _membersVersion++;
    if (_entity(_primary) == null) _primary = _defaultSelection();
    if (_entity(_secondary) == null) _secondary = null;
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
      _members.where((m) => m.duneState == state).length;

  Tag4DuneEntity? _entity(String? key) {
    if (key == null) return null;
    if (key == Tag4DuneEntity.everyoneKey) {
      return _members.isEmpty
          ? null
          : Tag4DuneEntity.crowd(
              key: key,
              name: _shown == Tag4Perspective.executive ? '全公司' : '全团队',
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
    setState(() {
      if (_picking && key != _primary) {
        _secondary = key;
      } else {
        _primary = key;
        _secondary = null;
      }
      _picking = false;
    });
  }

  void _compareWith(String key) {
    HapticFeedback.selectionClick();
    setState(() {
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
    setState(() => _detailOpen = !_detailOpen);
    if (!_detailOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showDetail();
    });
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

  DuneScene _sceneFor(double width, bool wide) {
    final key = (
      width.round(),
      wide,
      _shown,
      _arrange,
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
    final few = _members.length <= 40;
    final grains = [
      for (final member in _members)
        DuneGrain(
          id: Tag4DuneEntity.personKey(member.userId),
          score: member.duneScore,
          grade: member.grade,
          groupId: member.departmentId,
        ),
    ];
    final maxPitch = few ? (wide ? 62.0 : 46.0) : 34.0;
    switch (_arrange) {
      case Tag4DuneArrange.score:
        return buildScoreDune(
          grains,
          width: width,
          sandHeight: wide ? 390 : 340,
          maxPitch: maxPitch,
        );
      case Tag4DuneArrange.grade:
        final grades = {for (final member in _members) member.grade}.toList()
          ..sort((a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)));
        return buildPileDune(
          [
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
          ],
          width: width,
          sandHeight: wide ? 380 : 280,
          maxPitch: few ? (wide ? 54 : 44) : 34,
          minCellWidth: 72,
          minPitch: wide ? 20 : 19,
          singleRow: wide || grades.length <= 3,
        );
      case Tag4DuneArrange.group:
        return buildPileDune(
          [
            for (final group in _groups)
              DunePile(
                key: group.entity.key,
                title: group.name,
                subtitle: group.entity.score == null
                    ? '${group.members.length} 人'
                    : '${group.members.length} 人，均 ${group.entity.score!.round()}',
                grainIds: [
                  for (final member in group.members)
                    Tag4DuneEntity.personKey(member.userId),
                ],
              ),
          ],
          width: width,
          sandHeight: wide ? 380 : 300,
          maxPitch: maxPitch,
          minCellWidth: wide ? 136 : 96,
          minPitch: wide ? 24 : 22,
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
    _unit = duneItemsPerGrain(busiest, maxGrains: wide ? 66 : 48);
    return buildPileDune(
      [
        for (final point in trend)
          DunePile(
            key: 'month:${point.month}',
            title: wide ? '${_monthNumber(point)} 月' : '${_monthNumber(point)}',
            subtitle: wide ? '${_monthTotal(point)} 件' : '${_monthTotal(point)}',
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
      sandHeight: wide ? 380 : 260,
      maxPitch: wide ? 24 : 18,
      minCellWidth: 1,
      minPitch: 6,
      singleRow: true,
    );
  }

  List<DuneSpeck> _specksFor(DuneScene scene) {
    final key = (
      scene,
      _filter,
      _personal ? _monthIndex : null,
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
    return _specks = [
      for (final member in _members)
        () {
          final tone = tag4GradeTone(member.grade);
          final state = member.duneState;
          final score = member.duneScore;
          return DuneSpeck(
            id: Tag4DuneEntity.personKey(member.userId),
            color: tone.fill,
            ink: tone.ink,
            label: member.name,
            avatar: DuneAvatar.resolve(
              service: widget.avatarService,
              preset: member.avatarPreset,
              objectKey: member.avatarObjectKey,
              url: member.avatarUrl,
            ),
            detail: score == null ? '' : '$score',
            tooltip:
                '${member.name}，${member.department}，${member.grade}，'
                '${score == null ? '暂无分' : '综合分 $score'}'
                '${state == Tag4DuneState.attention ? '，需关注' : ''}',
            dimmed: _filter != null && _filter != state,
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
      return SizedBox(
        height: 320,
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
        final wide = constraints.maxWidth >= 820;
        final hero = _hero(
          wide ? constraints.maxWidth - 340 - 14 : constraints.maxWidth,
          wide,
        );
        final detail = KeyedSubtree(key: _detailKey, child: _detail());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
              if (!widget.embedded || _detailOpen) ...[
                const SizedBox(height: 12),
                detail,
              ],
            ],
            if (!widget.embedded &&
                !_personal && _groups.isNotEmpty) ...[
              const SizedBox(height: 14),
              _tableCard(wide),
            ],
          ],
        );
      },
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

  Widget _hero(double width, bool wide) {
    final padding = wide ? 24.0 : 14.0;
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
        padding: EdgeInsets.fromLTRB(padding, wide ? 22 : 16, padding, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_personal && widget.subjectBar != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: widget.subjectBar,
              ),
              const SizedBox(height: 14),
            ],
            _heroHeader(wide),
            const SizedBox(height: 12),
            Tag4DuneStage(
              key: _stageKey,
              scene: scene,
              sceneKey: _sceneKey,
              specks: _specksFor(scene),
              primaryIds: _idsOf(_primary),
              secondaryIds: _idsOf(_secondary),
              activeLabels: _activeLabels,
              onTapSpeck: _tapSpeck,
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
              const SizedBox(height: 8),
              _selectionBar(),
            ],
            const SizedBox(height: 10),
            _legend(),
          ],
        ),
      ),
    );
  }

  String get _sceneKey => _personal
      ? 'personal-${_data!.subjectUserId}-${_data!.monthKey}'
      : '${_shown.name}-${_arrange.name}-'
            '${_usingYear ? _yearKey : _data!.monthKey}';

  Set<String> get _activeLabels => {
    if (_personal && _monthIndex != null)
      'month:${_data!.trend[_monthIndex!].month}',
    if (!_personal) ...[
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

  Widget _heroHeader(bool wide) {
    final data = _data!;
    final title = switch (_shown) {
      Tag4Perspective.personal =>
        '${data.userName}的近 12 个月，'
            '${data.trend.fold(0, (sum, p) => sum + _monthTotal(p))} 件事',
      Tag4Perspective.manager => '我的团队，${_members.length} 人',
      Tag4Perspective.executive => '全公司，${_members.length} 人',
    };
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: wide ? 25 : 21,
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
    if (_personal) return heading;
    final controls = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _Segmented<Tag4DuneArrange>(
          values: Tag4DuneArrange.values,
          selected: _arrange,
          labelOf: (value) => value.label,
          onSelect: (value) {
            HapticFeedback.selectionClick();
            setState(() => _arrange = value);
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
        heading,
        const SizedBox(height: 12),
        controls,
        if (_yearMode && (_yearLoading || _yearError != null)) ...[
          const SizedBox(height: 10),
          _yearStatus(),
        ],
        if (_picking) ...[
          const SizedBox(height: 10),
          _pickingHint(),
        ],
      ],
    );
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
            '再点一个人或一个组，和${_entity(_primary)?.name ?? ''}对比',
            style: const TextStyle(
              color: Color(0xFF2B2160),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        TextButton(
          onPressed: () => setState(() => _picking = false),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF2B2160),
            minimumSize: const Size(0, 36),
          ),
          child: const Text('取消', style: TextStyle(fontSize: 13)),
        ),
      ],
    ),
  );

  Widget _stateChips() => Wrap(
    spacing: 7,
    runSpacing: 7,
    children: [
      for (final state in Tag4DuneState.values)
        if (_countOf(state) case final count when count > 0)
          _NightChip(
            label: state.label,
            value: '$count',
            dot: state.color,
            selected: _filter == state,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _filter = _filter == state ? null : state);
            },
          ),
    ],
  );

  Widget _personalStats() {
    final data = _data!;
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        _NightChip(
          label: '档位',
          value: data.grade == kTag4PendingGrade
              ? data.grade
              : '${data.grade} / ${data.coefficient.toStringAsFixed(2)}',
        ),
        _NightChip(
          label: '按期率',
          value: data.hasTaskOnTimeData ? '${data.taskOnTimeRate}%' : '—',
        ),
        _NightChip(
          label: '${data.monthLabel}实发',
          value: data.hasPayrollData
              ? formatTag4Currency(data.netSalary, masked: widget.masked)
              : '待导入',
        ),
        _NightChip(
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
    return Material(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openDetail,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      other == null
                          ? entity.name
                          : '${entity.name} 对比 ${other.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      other == null ? entity.subtitle : '点开看四维对比',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: _kNightText),
                    ),
                  ],
                ),
              ),
              Text(
                other == null
                    ? _scoreText(entity.score)
                    : '${_scoreText(entity.score)} : ${_scoreText(other.score)}',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontFeatures: _kTnum,
                ),
              ),
              Icon(
                widget.embedded && _detailOpen
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 22,
                color: _kNightText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legend() {
    final entries = _personal
        ? [for (final (label, color) in _itemKinds) (label, color)]
        : [
            for (final grade
                in {for (final member in _members) member.grade}.toList()
                  ..sort(
                    (a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)),
                  ))
              (grade, tag4GradeTone(grade).fill),
            if (_countOf(Tag4DuneState.attention) > 0)
              ('需关注', Tag4DuneState.attention.color),
          ];
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          _caption,
          style: const TextStyle(fontSize: 12, color: _kNightText),
        ),
        for (final (label, color) in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                  border: label == kTag4PendingGrade
                      ? Border.all(color: const Color(0xFF8D7FBE))
                      : null,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: _kNightText),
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
    return _arrange == Tag4DuneArrange.score
        ? '一个头像是一个人，越靠右综合分越高，边框颜色是档位'
        : '一个头像是一个人，越靠上综合分越高，边框颜色是档位';
  }

  static String _scoreText(double? score) =>
      score == null ? '—' : '${score.round()}';

  // ── 详情与对比 ──────────────────────────────────────────────────────────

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
          const SizedBox(height: 8),
          Center(
            child: _DuneRadar(
              primary: a.scores,
              secondary: b?.scores,
              dark: dark,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < 4; i++)
            _DimensionBar(
              name: kTag4DimensionShortNames[i],
              color: const [
                Color(0xFF7B5CD8),
                Color(0xFF3B6E96),
                Color(0xFF2F8F7E),
                Color(0xFFB07A2B),
              ][i],
              primary: a.scores[i],
              secondary: b?.scores[i],
              comparing: b != null,
              dark: dark,
            ),
          Divider(height: 18, thickness: 1, color: line),
          for (final (label, read) in _stats)
            _statRow(label, read(a), b == null ? null : read(b), dark, sub),
          if (b != null) ...[
            const SizedBox(height: 8),
            Container(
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
            ),
          ],
          if (!_personal) ...[
            const SizedBox(height: 12),
            _actions(a, b, dark),
          ],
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
      coefficient: data.coefficient,
      onTimeRate: data.hasTaskOnTimeData ? data.taskOnTimeRate : null,
      taskDone: data.taskDone,
      taskTotal: data.taskTotal,
      taskOverdue: data.taskOverdue,
      netSalary: data.hasPayrollData ? data.netSalary : null,
      rewardNet: data.rewardPenaltyNet,
      grade: data.grade,
    );
  }

  Widget _identity(Tag4DuneEntity entity, bool dark, Color sub) {
    final tone = tag4GradeTone(entity.grade);
    final member = entity.member;
    final person = member != null || _personal;
    final initial = entity.name.isEmpty ? '?' : entity.name.characters.first;
    return Row(
      children: [
        if (member != null)
          ImUserAvatar(
            initial: initial,
            seed: member.userId,
            size: 46,
            borderRadius: 13,
            avatarPreset: member.avatarPreset,
            avatarObjectKey: member.avatarObjectKey,
            avatarUrl: member.avatarUrl,
            avatarService: widget.avatarService,
            fallbackBackground: tone.fill,
            fallbackForeground: tone.ink,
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

  Widget _versus(Tag4DuneEntity a, Tag4DuneEntity b) {
    Widget side(Tag4DuneEntity entity, Color fill, Color ink, bool end) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: end
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Text(
                  entity.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                Text(
                  entity.isPerson ? entity.member!.role : entity.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF5D5674),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _scoreText(entity.score),
                  style: TextStyle(
                    fontSize: 25,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFeatures: _kTnum,
                  ),
                ),
              ],
            ),
          ),
        );
    return Row(
      children: [
        side(a, const Color(0xFFF3EEFA), _kPurpleInk, false),
        const SizedBox(width: 8),
        side(b, const Color(0xFFFBF3E4), _kCopperInk, true),
      ],
    );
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
      (
        '$span实发',
        (e) => e.netSalary == null
            ? '待导入'
            : '${e.isPerson || _personal || widget.masked ? '' : '人均 '}'
                  '${formatTag4Currency(e.netSalary!, masked: widget.masked)}',
      ),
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
          _shown == Tag4Perspective.executive ? '比全公司' : '比全团队',
          dark,
          () => _compareWith(Tag4DuneEntity.everyoneKey),
        ),
      ],
      if (member != null && widget.onOpenMember != null)
        _action('完整画像', dark, () => widget.onOpenMember!(member, _members)),
      if (member != null &&
          widget.onViewAs != null &&
          member.userId != widget.selfUserId)
        _action('看 TA 的视角', dark, () => widget.onViewAs!(member)),
    ];
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  /// 手机上点「选人对比」后要回到沙丘才能点人。
  void _backToStage() {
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
    this.onTap,
  });

  final String label;
  final String value;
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
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
                  fontSize: 12.5,
                  color: selected ? ink : _kNightText,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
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
  });

  final List<T> values;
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
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: value == selected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  labelOf(value),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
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

/// 单人是一条进度条；对比时左右两条从中间往外长。
class _DimensionBar extends StatelessWidget {
  const _DimensionBar({
    required this.name,
    required this.color,
    required this.primary,
    required this.secondary,
    required this.comparing,
    required this.dark,
  });

  final String name;
  final Color color;
  final int? primary;
  final int? secondary;
  final bool comparing;
  final bool dark;

  Widget _bar(int? score, Color fill, {bool fromRight = false}) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: Container(
      height: 8,
      color: fill.withValues(alpha: 0.13),
      alignment: fromRight ? Alignment.centerRight : Alignment.centerLeft,
      child: AnimatedFractionallySizedBox(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        alignment: fromRight ? Alignment.centerRight : Alignment.centerLeft,
        widthFactor: ((score ?? 0) / 100).clamp(0.0, 1.0),
        heightFactor: 1,
        child: ColoredBox(color: fill),
      ),
    ),
  );

  Widget _value(int? score, Color ink, bool strong, TextAlign align) =>
      SizedBox(
        width: 26,
        child: Text(
          score == null ? '—' : '$score',
          textAlign: align,
          style: TextStyle(
            fontSize: 13,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
            color: ink,
            fontFeatures: _kTnum,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ink = dark ? Colors.white : const Color(0xFF1D1B29);
    final label = Text(
      name,
      textAlign: comparing ? TextAlign.center : TextAlign.left,
      style: TextStyle(
        fontSize: 12.5,
        color: dark ? Colors.white70 : const Color(0xFF4A4558),
      ),
    );
    final left = primary ?? -1;
    final right = secondary ?? -1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.5),
      child: comparing
          ? Row(
              children: [
                _value(
                  primary,
                  dark ? const Color(0xFFD2C2FF) : _kPurpleInk,
                  left >= right,
                  TextAlign.left,
                ),
                Expanded(
                  child: _bar(
                    primary,
                    const Color(0xFF7B5CD8),
                    fromRight: true,
                  ),
                ),
                SizedBox(width: 66, child: label),
                Expanded(child: _bar(secondary, const Color(0xFFB07A2B))),
                _value(
                  secondary,
                  dark ? kDuneGold : _kCopperInk,
                  right >= left,
                  TextAlign.right,
                ),
              ],
            )
          : Row(
              children: [
                SizedBox(width: 62, child: label),
                Expanded(child: _bar(primary, color)),
                const SizedBox(width: 6),
                _value(primary, ink, true, TextAlign.right),
              ],
            ),
    );
  }
}

class _ScoresTween extends Tween<List<double>> {
  _ScoresTween({super.end});

  @override
  List<double> lerp(double t) => [
    for (var i = 0; i < end!.length; i++)
      begin![i] + (end![i] - begin![i]) * t,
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

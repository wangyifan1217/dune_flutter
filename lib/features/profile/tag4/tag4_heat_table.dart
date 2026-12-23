import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tag4_dune_people.dart';
import 'tag4_models.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];

/// 「每个组，每个人」：组可展开成员，点表头换排序，颜色越深分越高。
///
/// 桌面显示档位分布、按期率、奖惩；手机收成姓名 + 五列分数，不需要横向滑动。
class Tag4HeatTable extends StatefulWidget {
  const Tag4HeatTable({
    super.key,
    required this.groups,
    required this.masked,
    required this.onSelectGroup,
    required this.onSelectPerson,
  });

  final List<Tag4DuneGroup> groups;
  final bool masked;
  final ValueChanged<int> onSelectGroup;
  final ValueChanged<Tag4TeamMember> onSelectPerson;

  @override
  State<Tag4HeatTable> createState() => _Tag4HeatTableState();
}

class _Tag4HeatTableState extends State<Tag4HeatTable> {
  /// 0~3 = 四维，4 = 综合分。
  int _sort = 4;
  final Set<int> _open = <int>{};

  double _sortValue(Tag4DuneEntity entity) => _sort == 4
      ? (entity.score ?? -1)
      : (entity.scores[_sort]?.toDouble() ?? -1);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF1D1B29);
    final sub = dark
        ? Colors.white.withValues(alpha: 0.66)
        : const Color(0xFF6B6680);
    final line = dark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF1EDF8);
    final groups = [...widget.groups]
      ..sort((a, b) => _sortValue(b.entity).compareTo(_sortValue(a.entity)));

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700;
        final cells = _Columns(wide: wide, width: constraints.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(cells, sub),
            for (final group in groups) ...[
              Divider(height: 1, thickness: 1, color: line),
              _groupRow(group, cells, ink, sub, dark),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _open.contains(group.id)
                    ? _members(group, cells, ink, sub, line, dark)
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _header(_Columns cells, Color sub) {
    final style = TextStyle(fontSize: 12, color: sub);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          SizedBox(
            width: cells.name,
            child: Text('组 / 成员', style: style),
          ),
          if (cells.wide)
            SizedBox(
              width: cells.grade,
              child: Text('档位', style: style),
            ),
          for (var i = 0; i < 5; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: _sort == i,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _sort = i);
                  },
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    child: Text(
                      '${_title(i, cells.wide)}${_sort == i ? ' ↓' : ''}',
                      maxLines: 1,
                      style: style.copyWith(
                        fontSize: cells.wide ? 12 : 11.5,
                        fontWeight: _sort == i
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: _sort == i ? const Color(0xFF7B5CD8) : sub,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (cells.wide) ...[
            SizedBox(
              width: cells.onTime,
              child: Text('按期率', textAlign: TextAlign.right, style: style),
            ),
            SizedBox(
              width: cells.reward,
              child: Text('奖惩净额', textAlign: TextAlign.right, style: style),
            ),
          ],
        ],
      ),
    );
  }

  static String _title(int index, bool wide) => wide
      ? const ['任务交付', '协同响应', '知识沉淀', 'AI 提效', '综合分'][index]
      : const ['任务', '协同', '知识', 'AI', '综合'][index];

  Widget _groupRow(
    Tag4DuneGroup group,
    _Columns cells,
    Color ink,
    Color sub,
    bool dark,
  ) {
    final open = _open.contains(group.id);
    return _row(
      cells: cells,
      dark: dark,
      sub: sub,
      entity: group.entity,
      semanticsLabel: '${group.name}，${open ? '收起' : '展开'}成员',
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => open ? _open.remove(group.id) : _open.add(group.id));
        widget.onSelectGroup(group.id);
      },
      name: Row(
        children: [
          AnimatedRotation(
            turns: open ? 0.25 : 0,
            duration: const Duration(milliseconds: 180),
            child: const Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: Color(0xFF7B5CD8),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: cells.wide
                ? Row(
                    children: [
                      Flexible(child: _nameText(group.name, ink, true)),
                      const SizedBox(width: 6),
                      Text(
                        '${group.members.length} 人',
                        style: TextStyle(fontSize: 11.5, color: sub),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _nameText(group.name, ink, true),
                      Text(
                        '${group.members.length} 人',
                        style: TextStyle(fontSize: 11, color: sub),
                      ),
                    ],
                  ),
          ),
        ],
      ),
      grade: _GradeMix(members: group.members),
    );
  }

  Widget _members(
    Tag4DuneGroup group,
    _Columns cells,
    Color ink,
    Color sub,
    Color line,
    bool dark,
  ) {
    final people = [
      for (final member in group.members) Tag4DuneEntity.person(member),
    ]..sort((a, b) => _sortValue(b).compareTo(_sortValue(a)));
    return Column(
      children: [
        for (final person in people) ...[
          Divider(height: 1, thickness: 1, color: line),
          _row(
            cells: cells,
            dark: dark,
            sub: sub,
            entity: person,
            semanticsLabel: person.name,
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onSelectPerson(person.member!);
            },
            name: Padding(
              padding: EdgeInsets.only(left: cells.wide ? 19 : 8),
              child: cells.wide
                  ? Row(
                      children: [
                        _nameText(person.name, ink, false),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            person.member!.role,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: sub),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        _GradeSquare(grade: person.grade),
                        const SizedBox(width: 5),
                        Expanded(child: _nameText(person.name, ink, false)),
                      ],
                    ),
            ),
            grade: Row(
              children: [
                _GradeSquare(grade: person.grade),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${person.grade}'
                    '${person.member!.needsAttention ? '，需关注' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: ink),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _nameText(String text, Color ink, bool strong) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 13,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
      color: ink,
    ),
  );

  Widget _row({
    required _Columns cells,
    required bool dark,
    required Color sub,
    required Tag4DuneEntity entity,
    required String semanticsLabel,
    required VoidCallback onTap,
    required Widget name,
    required Widget grade,
  }) {
    final masked = widget.masked;
    final net = entity.rewardNet;
    final netColor = masked || net == 0
        ? sub
        : (net > 0 ? const Color(0xFF22A06B) : const Color(0xFFC2453A));
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(
            children: [
              SizedBox(width: cells.name, child: name),
              if (cells.wide) SizedBox(width: cells.grade, child: grade),
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: _heatCell(
                    i == 4 ? entity.score?.round() : entity.scores[i],
                    dark,
                    strong: i == 4,
                  ),
                ),
              if (cells.wide) ...[
                SizedBox(
                  width: cells.onTime,
                  child: Text(
                    entity.onTimeRate == null ? '—' : '${entity.onTimeRate}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: dark ? Colors.white70 : const Color(0xFF1D1B29),
                      fontFeatures: _kTnum,
                    ),
                  ),
                ),
                SizedBox(
                  width: cells.reward,
                  child: Text(
                    net == 0 && !masked
                        ? '无'
                        : formatTag4Currency(
                            net,
                            masked: masked,
                            showSign: true,
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: netColor,
                      fontFeatures: _kTnum,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 40 分以下只留一层底色，90 分以上最深。
  Widget _heatCell(int? score, bool dark, {required bool strong}) {
    final depth = score == null
        ? 0.0
        : 0.05 + 0.41 * math.pow(((score - 40) / 60).clamp(0.0, 1.0), 1.6);
    return Container(
      height: 32,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF7B5CD8).withValues(alpha: depth),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        score == null ? '—' : '$score',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
          color: dark ? Colors.white : const Color(0xFF1D1B29),
          fontFeatures: _kTnum,
        ),
      ),
    );
  }
}

class _Columns {
  const _Columns({required this.wide, required double width})
    : name = wide ? width * 0.21 : 92,
      grade = wide ? width * 0.17 : 0,
      onTime = 58,
      reward = 92;

  final bool wide;
  final double name;
  final double grade;
  final double onTime;
  final double reward;
}

class _GradeSquare extends StatelessWidget {
  const _GradeSquare({required this.grade});

  final String grade;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      color: tag4GradeTone(grade).fill,
      borderRadius: BorderRadius.circular(1.5),
      border: Border.all(
        color: const Color(0xFF7B5CD8).withValues(alpha: 0.28),
        width: 0.6,
      ),
    ),
  );
}

/// 一个小方块一个人，按档位从高到低排开。
class _GradeMix extends StatelessWidget {
  const _GradeMix({required this.members});

  final List<Tag4TeamMember> members;

  static const int _limit = 24;

  @override
  Widget build(BuildContext context) {
    final grades = [for (final member in members) member.grade]
      ..sort((a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final grade in grades.take(_limit)) _GradeSquare(grade: grade),
          if (grades.length > _limit)
            Text(
              ' +${grades.length - _limit}',
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF6B6680)),
            ),
        ],
      ),
    );
  }
}

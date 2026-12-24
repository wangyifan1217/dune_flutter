import 'package:flutter/material.dart';

import '../../chat/user_avatar_widget.dart';
import '../../conversation/conversation_service.dart';
import 'tag4_dune_people.dart';
import 'tag4_models.dart';

const Color _kFinderInk = Color(0xFF5A3FBC);
const Color _kFinderPurple = Color(0xFF6A4FC9);

/// 找人：搜索词和选中的部门。
///
/// 搜索框长在「本人、团队、公司」那一行，点亮和筛选发生在沙丘里，
/// 两边隔着一层组件，靠它同步。
class Tag4Finder extends ChangeNotifier {
  Tag4Finder() {
    text.addListener(_onText);
  }

  final TextEditingController text = TextEditingController();

  bool _open = false;
  int? _groupId;
  String _lastText = '';

  bool get open => _open;

  /// 只看哪个部门；null 是全部。
  int? get groupId => _groupId;

  String get query => text.text.trim().toLowerCase();

  /// 拼音还没选字时，已经确定下来的那部分。没有在输拼音就是 null。
  String? get settledQuery {
    final range = text.value.composing;
    if (!range.isValid || range.isCollapsed) return null;
    return (range.textBefore(text.text) + range.textAfter(text.text))
        .trim()
        .toLowerCase();
  }

  /// 按下键盘上的「搜索」：由沙丘打开第一个找到的人。
  VoidCallback? onSubmit;

  void _onText() {
    // 光标移动也会通知，内容没变就不用重画。
    if (_lastText == text.text) return;
    _lastText = text.text;
    notifyListeners();
  }

  void show() {
    if (_open) return;
    _open = true;
    notifyListeners();
  }

  /// 收起搜索框。选中的部门留着，沙丘标题旁边可以回到全部。
  void close() {
    if (!_open && text.text.isEmpty) return;
    _open = false;
    _lastText = '';
    text.clear();
    notifyListeners();
  }

  void selectGroup(int? id) {
    if (_groupId == id && text.text.isEmpty) return;
    _groupId = id;
    _lastText = '';
    text.clear();
    notifyListeners();
  }

  /// 换视角时全部清掉。
  void reset() {
    _groupId = null;
    _open = false;
    _lastText = '';
    text.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }
}

/// 名字、部门、岗位里都能搜；用空格隔开的几个词要同时满足。
bool tag4FinderMatches(Tag4TeamMember member, String query) {
  final haystack = '${member.name} ${member.department} ${member.role}'
      .toLowerCase();
  return query.split(RegExp(r'\s+')).every(haystack.contains);
}

/// 搜索结果的顺序：名字对上的在前，其余保持原来的排序。
List<Tag4TeamMember> tag4FinderHits(
  List<Tag4TeamMember> members,
  String query,
) {
  if (query.isEmpty) return const [];
  final byName = <Tag4TeamMember>[];
  final others = <Tag4TeamMember>[];
  for (final member in members) {
    if (!tag4FinderMatches(member, query)) continue;
    (member.name.toLowerCase().contains(query) ? byName : others).add(member);
  }
  return [...byName, ...others];
}

/// 占住「本人、团队、公司」那一行的搜索框，高度和原来一样，下面不会跳。
class Tag4FinderBar extends StatelessWidget {
  const Tag4FinderBar({
    super.key,
    required this.finder,
    this.height = 36,
    this.night = false,
  });

  final Tag4Finder finder;
  final double height;

  /// 放在夜空里（聊天卡片）时用深色，不管系统是不是深色模式。
  final bool night;

  @override
  Widget build(BuildContext context) {
    final dark = night || Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF1D1B29);
    final accent = dark ? const Color(0xFFD2C2FF) : _kFinderInk;
    const none = InputBorder.none;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1E1B2B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark ? const Color(0xFF7B66C2) : const Color(0xFFA68FE6),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 11),
          Icon(Icons.search_rounded, size: 20, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: finder.text,
              autofocus: true,
              maxLines: 1,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => finder.onSubmit?.call(),
              cursorColor: _kFinderPurple,
              style: TextStyle(fontSize: 14, height: 1.3, color: ink),
              decoration: InputDecoration(
                hintText: '搜姓名、部门、岗位',
                hintStyle: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  color: dark
                      ? Colors.white.withValues(alpha: 0.6)
                      : const Color(0xFF6F6888),
                ),
                isCollapsed: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: none,
                enabledBorder: none,
                focusedBorder: none,
              ),
            ),
          ),
          IconButton(
            tooltip: '收起搜索',
            onPressed: finder.close,
            icon: const Icon(Icons.close_rounded, size: 19),
            color: dark ? Colors.white70 : const Color(0xFF5D5674),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(minWidth: 40, minHeight: height - 3),
            style: const ButtonStyle(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }
}

/// 搜索框下面横着滑的一排：没输字是部门，输了字是找到的人。
class Tag4FinderTray extends StatelessWidget {
  const Tag4FinderTray({
    super.key,
    required this.total,
    required this.groups,
    required this.groupId,
    required this.query,
    required this.hits,
    required this.avatarService,
    required this.onGroup,
    required this.onPerson,
    this.night = false,
  });

  final int total;
  final List<Tag4DuneGroup> groups;
  final int? groupId;
  final String query;
  final List<Tag4TeamMember> hits;
  final ConversationService avatarService;
  final ValueChanged<int?> onGroup;
  final ValueChanged<Tag4TeamMember> onPerson;

  /// 放在夜空里（聊天卡片）：选中的用白底，和排法按钮一致。
  final bool night;

  /// 一次最多列这么多人，再多就该接着输字了；沙丘里会全部点亮。
  static const int _maxPeople = 24;

  @override
  Widget build(BuildContext context) {
    final dark = night || Theme.of(context).brightness == Brightness.dark;
    if (query.isEmpty) {
      return _scroller('groups', [
        _group('全部', total, groupId == null, dark, () => onGroup(null)),
        for (final group in groups)
          _group(
            group.name,
            group.members.length,
            groupId == group.id,
            dark,
            () => onGroup(groupId == group.id ? null : group.id),
          ),
      ]);
    }
    final named = [
      for (final group in groups)
        if (group.name.toLowerCase().contains(query)) group,
    ];
    if (named.isEmpty && hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(2, 7, 2, 7),
        child: Text(
          '没有找到「$query」，换个字试试',
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: dark ? Colors.white70 : const Color(0xFF5D5674),
          ),
        ),
      );
    }
    return _scroller('hits', [
      for (final group in named)
        _group(
          group.name,
          group.members.length,
          false,
          dark,
          () => onGroup(group.id),
        ),
      for (final member in hits.take(_maxPeople)) _person(member, dark),
    ]);
  }

  Widget _scroller(String key, List<Widget> children) => SingleChildScrollView(
    // 部门和结果各记各的滑动位置，输字以后从头开始看。
    key: ValueKey<String>('tag4-finder-$key'),
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 7),
          children[i],
        ],
      ],
    ),
  );

  Widget _group(
    String name,
    int count,
    bool on,
    bool dark,
    VoidCallback onTap,
  ) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on
          ? (night ? Colors.white : _kFinderPurple)
          : (dark ? Colors.white.withValues(alpha: 0.09) : Colors.white),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on && night
                      ? const Color(0xFF2B2160)
                      : (on || dark ? Colors.white : const Color(0xFF3E3853)),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  color: on
                      ? (night
                            ? const Color(0xFF5D5674)
                            : const Color(0xFFE6DEFB))
                      : (dark ? Colors.white60 : const Color(0xFF6F6888)),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _person(Tag4TeamMember member, bool dark) {
    final tone = tag4GradeTone(member.grade);
    return Semantics(
      button: true,
      child: Material(
        color: dark ? Colors.white.withValues(alpha: 0.09) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onPerson(member),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 5, 13, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: tone.fill,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ImUserAvatar(
                    initial: member.name.isEmpty
                        ? '?'
                        : member.name.characters.first,
                    seed: member.userId,
                    size: 30,
                    borderRadius: 8,
                    avatarPreset: member.avatarPreset,
                    avatarObjectKey: member.avatarObjectKey,
                    avatarUrl: member.avatarUrl,
                    avatarService: avatarService,
                    fallbackBackground: tone.fill,
                    fallbackForeground: tone.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: dark ? Colors.white : const Color(0xFF1D1B29),
                      ),
                    ),
                    Text(
                      member.department.isEmpty ? '未分配部门' : member.department,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: dark ? Colors.white70 : const Color(0xFF6F6888),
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
  }
}

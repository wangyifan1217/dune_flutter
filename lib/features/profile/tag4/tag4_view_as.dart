import 'package:flutter/material.dart';

import '../../../core/theme/dunes_theme.dart';
import '../../chat/user_avatar_widget.dart';
import '../../contacts/contact_models.dart';
import '../../conversation/conversation_service.dart';
import 'tag4_dune_stage.dart';

/// 标签四正在看谁的个人视角。null 表示看自己。
class Tag4Subject {
  const Tag4Subject({
    required this.userId,
    required this.name,
    this.department = '',
    this.title = '',
    this.avatarPreset,
    this.avatarObjectKey,
    this.avatarUrl,
  });

  factory Tag4Subject.fromContact(NativeContact contact) => Tag4Subject(
    userId: contact.userId,
    name: contact.displayName,
    department: contact.department ?? '',
    title: contact.title ?? '',
    avatarPreset: contact.avatarPreset,
    avatarObjectKey: contact.avatarObjectKey,
  );

  final int userId;
  final String name;
  final String department;
  final String title;
  final String? avatarPreset;
  final String? avatarObjectKey;
  final String? avatarUrl;
}

/// 选人的结果：回到自己，或切到某位员工。
class Tag4SubjectChoice {
  const Tag4SubjectChoice(this.subject);

  final Tag4Subject? subject;
}

/// 夜空卡片顶部的「正在看谁」。只有被授权切换的人能看到。
class Tag4SubjectBar extends StatelessWidget {
  const Tag4SubjectBar({
    super.key,
    required this.subject,
    required this.onPick,
    required this.onReset,
  });

  final Tag4Subject? subject;
  final VoidCallback onPick;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final viewing = subject;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Material(
          color: viewing == null
              ? Colors.white.withValues(alpha: 0.12)
              : kDuneGold,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPick,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.switch_account_rounded,
                    size: 17,
                    color: viewing == null
                        ? Colors.white
                        : const Color(0xFF2B2160),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      viewing == null ? '切换员工视角' : '正在看 ${viewing.name} 的视角',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: viewing == null
                            ? Colors.white
                            : const Color(0xFF2B2160),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (viewing != null)
          TextButton(
            onPressed: onReset,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('回到自己', style: TextStyle(fontSize: 13)),
          ),
      ],
    );
  }
}

/// 打开选人面板：手机从底部弹出，桌面居中弹窗。取消返回 null。
Future<Tag4SubjectChoice?> showTag4SubjectPicker(
  BuildContext context, {
  required Future<List<NativeContact>> Function() loadPeople,
  required ConversationService avatarService,
  required int selfUserId,
  required String selfName,
  required int? currentUserId,
}) {
  final panel = _SubjectPicker(
    loadPeople: loadPeople,
    avatarService: avatarService,
    selfUserId: selfUserId,
    selfName: selfName,
    currentUserId: currentUserId,
  );
  final size = MediaQuery.sizeOf(context);
  if (size.width >= 640) {
    return showDialog<Tag4SubjectChoice>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 460,
          height: size.height * 0.78,
          child: panel,
        ),
      ),
    );
  }
  return showModalBottomSheet<Tag4SubjectChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(heightFactor: 0.9, child: panel),
    ),
  );
}

class _SubjectPicker extends StatefulWidget {
  const _SubjectPicker({
    required this.loadPeople,
    required this.avatarService,
    required this.selfUserId,
    required this.selfName,
    required this.currentUserId,
  });

  final Future<List<NativeContact>> Function() loadPeople;
  final ConversationService avatarService;
  final int selfUserId;
  final String selfName;
  final int? currentUserId;

  @override
  State<_SubjectPicker> createState() => _SubjectPickerState();
}

class _SubjectPickerState extends State<_SubjectPicker> {
  final TextEditingController _search = TextEditingController();
  late Future<List<NativeContact>> _people = widget.loadPeople();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(NativeContact person, String query) {
    if (query.isEmpty) return true;
    return '${person.displayName} ${person.department ?? ''} '
            '${person.title ?? ''}'
        .toLowerCase()
        .contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF1D1B29);
    final sub = dark
        ? Colors.white.withValues(alpha: 0.66)
        : const Color(0xFF6B6680);
    return Material(
      color: dark ? const Color(0xFF1E1B2B) : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '切换员工视角',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '搜姓名、部门或岗位',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<NativeContact>>(
              future: _people,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: DunesColors.brandPurple,
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _people = widget.loadPeople();
                      }),
                      child: const Text('员工名单没有加载出来，点此重试'),
                    ),
                  );
                }
                final query = _search.text.trim().toLowerCase();
                final people = [
                  for (final person in snapshot.data ?? const <NativeContact>[])
                    if (person.userId != widget.selfUserId &&
                        _matches(person, query))
                      person,
                ];
                final showSelf =
                    query.isEmpty || widget.selfName.toLowerCase().contains(query);
                if (people.isEmpty && !showSelf) {
                  return Center(
                    child: Text(
                      '没有找到「${_search.text.trim()}」',
                      style: TextStyle(color: sub),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 20),
                  itemCount: people.length + (showSelf ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (showSelf && index == 0) {
                      return ListTile(
                        leading: const Icon(
                          Icons.person_outline_rounded,
                          color: DunesColors.brandPurple,
                        ),
                        title: Text('${widget.selfName}（自己）'),
                        trailing: widget.currentUserId == null
                            ? const _CurrentMark()
                            : null,
                        onTap: () => Navigator.of(context).pop(
                          const Tag4SubjectChoice(null),
                        ),
                      );
                    }
                    final person = people[index - (showSelf ? 1 : 0)];
                    final name = person.displayName.trim();
                    return ListTile(
                      leading: ImUserAvatar(
                        initial: name.isEmpty ? '?' : name.characters.first,
                        seed: person.userId,
                        size: 38,
                        avatarPreset: person.avatarPreset,
                        avatarObjectKey: person.avatarObjectKey,
                        avatarService: widget.avatarService,
                      ),
                      title: Text(name.isEmpty ? '成员 #${person.userId}' : name),
                      subtitle: Text(
                        [
                          person.department ?? '',
                          person.title ?? '',
                        ].where((part) => part.trim().isNotEmpty).join('，'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: sub),
                      ),
                      trailing: widget.currentUserId == person.userId
                          ? const _CurrentMark()
                          : null,
                      onTap: () => Navigator.of(context).pop(
                        Tag4SubjectChoice(Tag4Subject.fromContact(person)),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentMark extends StatelessWidget {
  const _CurrentMark();

  @override
  Widget build(BuildContext context) => const Icon(
    Icons.check_circle_rounded,
    size: 20,
    color: DunesColors.brandPurple,
  );
}

import 'package:flutter/material.dart';

import '../drive/native_drive_models.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'office_docs_service.dart';

String _error(Object e) => e.toString().replaceFirst('Exception: ', '');

Future<String?> chooseOfficeRole(
  BuildContext context,
  String title,
  String hint, {
  bool remove = false,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  builder: (ctx) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        ListTile(
          title: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
          subtitle: Text(hint),
        ),
        ListTile(
          leading: const Icon(Icons.visibility_outlined),
          title: const Text('仅查看'),
          subtitle: const Text('可阅读和下载，不能修改原文档'),
          onTap: () => Navigator.pop(ctx, 'VIEWER'),
        ),
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: const Text('可编辑'),
          subtitle: const Text('可共同编辑和保存，不能管理权限'),
          onTap: () => Navigator.pop(ctx, 'EDITOR'),
        ),
        if (remove)
          ListTile(
            leading: const Icon(Icons.person_remove_outlined),
            title: const Text('撤销单独授权'),
            subtitle: const Text('保留通过微盘空间已有的权限'),
            onTap: () => Navigator.pop(ctx, 'REMOVE'),
          ),
      ],
    ),
  ),
);

Future<bool> sendOfficeCard(
  BuildContext context,
  OfficeDocsService service,
  int itemId,
  int conversationId,
  Future<void> Function() send,
) async {
  var granted = false;
  try {
    final access = await service.manage(itemId, 'collaborators');
    if (!context.mounted) return false;
    if (access['canManage'] == true) {
      final preview = await service.manage(itemId, 'recipients', {
        'conversationId': conversationId,
      });
      if (!context.mounted) return false;
      final role = await chooseOfficeRole(
        context,
        '授权并发送给 ${preview["count"]} 位会话成员',
        '仅共享这份文档，保留已有编辑权限。授权独立于群成员身份，退群后仍有效，可在协作者中撤销。',
      );
      if (role == null || !context.mounted) return false;
      await service.manage(itemId, 'share', {
        'conversationId': conversationId,
        'role': role,
        'snapshot': preview['snapshot'],
      });
      granted = true;
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('只发送文档卡片？'),
          content: const Text('你没有授权权限。只有已经拥有文档权限的成员可以打开。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('仅发送卡片'),
            ),
          ],
        ),
      );
      if (ok != true) return false;
    }
    if (!context.mounted) return false;
    await send();
    return true;
  } catch (e) {
    if (context.mounted)
      showDunesToast(
        context,
        granted ? '已授权，卡片发送未确认。可重发或在协作者中撤销授权' : _error(e),
        kind: DunesToastKind.error,
      );
    return false;
  }
}

class OfficePeople extends StatefulWidget {
  const OfficePeople({super.key, required this.service, required this.id});
  final OfficeDocsService service;
  final int id;
  @override
  State<OfficePeople> createState() => _OfficePeopleState();
}

class _OfficePeopleState extends State<OfficePeople> {
  late final drive = NativeDriveService(session: widget.service.session);
  final search = TextEditingController();
  List users = [];
  List<DriveUser> matches = [];
  bool loading = true;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    drive.close();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (search.text.trim().isEmpty) {
        final result = await widget.service.manage(widget.id, 'collaborators');
        users = result['users'] as List;
        matches = [];
      } else {
        matches = (await drive.fetchUsers(query: search.text.trim()))
            .where((u) => u.id != widget.service.session.userId)
            .toList();
      }
    } catch (e) {
      error = _error(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit(int uid, String name) async {
    if (loading) return;
    final existing = users.any((u) => u['userId'] == uid);
    final role = await chooseOfficeRole(
      context,
      name,
      '仅设置此文档的权限',
      remove: existing,
    );
    if (role == null || !mounted) return;
    setState(() => loading = true);
    try {
      await widget.service.manage(widget.id, 'collaborators', {
        'userId': uid,
        'role': role,
      });
      if (!mounted) return;
      search.clear();
      await load();
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error = _error(e);
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('管理协作者')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: search,
              enabled: !loading,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => load(),
              decoration: InputDecoration(
                hintText: '搜索同事，添加协作者',
                prefixIcon: IconButton(
                  onPressed: load,
                  icon: const Icon(Icons.search),
                ),
                suffixIcon: IconButton(
                  onPressed: () {
                    search.clear();
                    load();
                  },
                  icon: const Icon(Icons.clear),
                ),
              ),
            ),
          ),
          if (loading) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              children: [
                if (error != null)
                  ListTile(
                    title: Text(error!),
                    trailing: TextButton(
                      onPressed: load,
                      child: const Text('重试'),
                    ),
                  )
                else if (!loading && search.text.trim().isNotEmpty) ...[
                  if (matches.isEmpty) const ListTile(title: Text('没有找到匹配的同事')),
                  for (final u in matches)
                    ListTile(
                      title: Text(u.displayName),
                      subtitle: Text(u.departmentName),
                      trailing: const Icon(Icons.person_add_alt_outlined),
                      onTap: () => edit(u.id, u.displayName),
                    ),
                ] else if (!loading) ...[
                  const ListTile(
                    subtitle: Text('以下仅列出单独授权的成员。微盘空间权限仍由空间管理者维护。'),
                  ),
                  if (users.isEmpty) const ListTile(title: Text('暂无单独授权的协作者')),
                  for (final u in users)
                    ListTile(
                      title: Text(u['name']),
                      trailing: TextButton(
                        onPressed: () => edit(u['userId'], u['name']),
                        child: Text(u['role'] == 'EDITOR' ? '可编辑 ›' : '仅查看 ›'),
                      ),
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

Future<void> showOfficeVersions(
  BuildContext context,
  OfficeDocsService docs,
  OfficeDocItem item,
) async {
  final drive = NativeDriveService(session: docs.session);
  try {
    final rows = await drive.fetchVersions(item.id);
    if (!context.mounted) return;
    final selected = await showModalBottomSheet<DriveVersion>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('历史版本'),
              subtitle: Text('恢复会生成一个新版本。请先让协作者保存并关闭文档。'),
            ),
            for (final v in rows)
              ListTile(
                leading: Icon(
                  v.current ? Icons.check_circle_outline : Icons.history,
                ),
                title: Text('版本 ${v.versionNo}${v.current ? " · 当前" : ""}'),
                subtitle: Text(
                  v.createdAt?.toLocal().toString().split('.').first ?? '',
                ),
                trailing: v.current
                    ? null
                    : TextButton(
                        onPressed: () => Navigator.pop(ctx, v),
                        child: const Text('恢复'),
                      ),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('恢复到版本 ${selected.versionNo}？'),
        content: const Text('将此版本的内容保存为最新版本。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await drive.restoreVersion(item.id, selected.id);
    if (context.mounted) showDunesToast(context, '已恢复为新版本');
  } finally {
    drive.close();
  }
}

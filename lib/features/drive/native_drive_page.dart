import 'dart:async';
import 'dart:io' show Platform;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../auth/auth_session.dart';
import '../chat/chat_file_type_icon.dart';
import '../chat/user_avatar_widget.dart';
import '../conversation/conversation_service.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_home_pane.dart';
import 'drive_download.dart';
import 'drive_file_open.dart';
import 'drive_im_push.dart';
import 'drive_kb.dart';
import 'drive_subpages.dart';
import 'drive_upload_coordinator.dart';
import 'native_drive_models.dart';
import 'native_drive_service.dart';

const _driveBlue = DunesColors.brandPurple;

/// 企业微盘：企微「微盘空间」列表式（搜索 + 我的/共享空间列表，无统计）。
class NativeDrivePage extends StatefulWidget {
  const NativeDrivePage({
    super.key,
    required this.session,
    this.onBack,
    this.embedded = false,
    this.onChromeChanged,
    this.initialItemId,
  });

  final AuthSession session;
  final VoidCallback? onBack;
  final bool embedded;
  final ValueChanged<TaskShellChrome>? onChromeChanged;
  final int? initialItemId;

  @override
  State<NativeDrivePage> createState() => _NativeDrivePageState();
}

class _NativeDrivePageState extends State<NativeDrivePage> {
  late final NativeDriveService _service = NativeDriveService(
    session: widget.session,
  );
  late final ConversationService _avatarService = ConversationService(
    session: widget.session,
  );
  final _search = TextEditingController();
  Timer? _searchDebounce;
  List<DriveSpace> _spaces = const [];
  List<DriveItem> _items = const [];
  DriveSpace? _space;
  final List<DriveItem> _folders = <DriveItem>[];
  bool _loading = true;
  bool _busy = false;
  bool _dragging = false;
  String? _error;
  final Set<String> _toastedErrorJobIds = <String>{};
  int? _pendingInitialItemId;
  bool _openingInitialItem = false;

  /// false=空间首页；true=已进入某个空间浏览文件。
  bool _inSpace = false;
  bool _gridView = false;
  String _typeFilter = 'all'; // all | folder | doc | image | other
  String _sortBy = 'default'; // default | name | size

  int? get _parentId => _folders.isEmpty ? null : _folders.last.id;

  bool get _isPersonalSpace => (_space?.kind ?? '').toLowerCase() == 'personal';

  bool get _canManageMembers => _space?.canManage == true && !_isPersonalSpace;

  bool get _supportsDesktopDrop {
    if (kIsWeb) return true;
    return !kIsWeb &&
        (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  }

  @override
  void initState() {
    super.initState();
    _pendingInitialItemId = widget.initialItemId;
    _search.addListener(_onSearchChanged);
    DriveUploadCoordinator.instance.addListener(_onUploadChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _publishChrome());
    _load();
  }

  @override
  void didUpdateWidget(covariant NativeDrivePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialItemId != oldWidget.initialItemId &&
        (widget.initialItemId ?? 0) > 0) {
      _pendingInitialItemId = widget.initialItemId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openPendingItem());
      });
    }
  }

  @override
  void dispose() {
    DriveUploadCoordinator.instance.removeListener(_onUploadChanged);
    _searchDebounce?.cancel();
    _search.dispose();
    _service.close();
    _avatarService.close();
    super.dispose();
  }

  final Set<String> _refreshedJobIds = <String>{};

  void _onUploadChanged() {
    if (!mounted) return;
    setState(() {});
    final space = _space;
    if (!_inSpace || space == null) return;
    final jobs = DriveUploadCoordinator.instance.jobsFor(
      spaceId: space.id,
      parentId: _parentId,
    );
    var needRefresh = false;
    for (final job in jobs) {
      if (job.done && job.error == null && !_refreshedJobIds.contains(job.id)) {
        _refreshedJobIds.add(job.id);
        needRefresh = true;
      }
      if (job.error != null && !_toastedErrorJobIds.contains(job.id)) {
        _toastedErrorJobIds.add(job.id);
        showDunesCenterToast(
          context,
          friendlyErrorText(job.error, fallback: '上传失败'),
          kind: DunesToastKind.error,
        );
      }
    }
    if (needRefresh) unawaited(_load());
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() {});
    });
  }

  void _publishChrome() {
    if (!widget.embedded) return;
    VoidCallback? onBack;
    if (_folders.isNotEmpty) {
      onBack = () => unawaited(_popFolder());
    } else if (_inSpace) {
      onBack = () => unawaited(_leaveSpace());
    }
    widget.onChromeChanged?.call(
      TaskShellChrome(onBack: onBack, trailing: _buildChromeTrailing()),
    );
  }

  Widget _buildChromeTrailing() {
    if (!_inSpace) {
      return IconButton(
        tooltip: '创建共享空间',
        onPressed: _createSpace,
        icon: const Icon(Icons.add_rounded, size: 24),
        color: DunesColors.resolve(context, DunesColors.text2),
      );
    }
    final canEdit = _space?.canEdit == true;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_canManageMembers)
          IconButton(
            tooltip: '成员',
            onPressed: _showMembers,
            icon: const Icon(Icons.group_outlined, size: 22),
            color: DunesColors.resolve(context, DunesColors.text2),
          ),
        if (_canManageMembers)
          IconButton(
            tooltip: '通知设置',
            onPressed: _showNotificationSettings,
            icon: const Icon(Icons.settings_outlined, size: 21),
            color: DunesColors.resolve(context, DunesColors.text2),
          ),
        if (canEdit)
          // 相对加号左移，避免贴右缘时文字被裁切。
          MenuAnchor(
            alignmentOffset: const Offset(-72, 4),
            style: MenuStyle(
              alignment: AlignmentDirectional.bottomEnd,
              backgroundColor: WidgetStatePropertyAll(
                DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
              ),
              elevation: const WidgetStatePropertyAll(8),
              shadowColor: WidgetStatePropertyAll(
                Colors.black.withValues(alpha: 0.12),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(vertical: 6),
              ),
            ),
            builder: (context, controller, _) {
              return IconButton(
                tooltip: '新建',
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
                icon: const Icon(Icons.add_rounded, size: 24),
                color: DunesColors.resolve(context, DunesColors.text2),
              );
            },
            menuChildren: [
              MenuItemButton(
                onPressed: _upload,
                leadingIcon: Icon(
                  Icons.upload_file_outlined,
                  size: 18,
                  color: DunesColors.resolveNullable(context, _driveBlue),
                ),
                child: const Text('上传文件'),
              ),
              MenuItemButton(
                onPressed: _createFolder,
                leadingIcon: Icon(
                  Icons.create_new_folder_outlined,
                  size: 18,
                  color: DunesColors.resolveNullable(context, _driveBlue),
                ),
                child: const Text('新建文件夹'),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _load({bool keepSpace = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final spaces = await _service.fetchSpaces();
      if (!_inSpace) {
        if (!mounted) return;
        setState(() {
          _spaces = spaces;
          _loading = false;
        });
        _publishChrome();
        if ((_pendingInitialItemId ?? 0) > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_openPendingItem());
          });
        }
        return;
      }

      DriveSpace? selected;
      if (keepSpace && _space != null) {
        for (final space in spaces) {
          if (space.id == _space!.id) selected = space;
        }
      }
      selected ??= spaces.isEmpty ? null : spaces.first;
      final items = selected == null
          ? const <DriveItem>[]
          : await _service.fetchItems(
              spaceId: selected.id,
              parentId: _parentId,
              query: _search.text,
            );
      if (!mounted) return;
      setState(() {
        _spaces = spaces;
        _space = selected;
        _items = items;
        _loading = false;
      });
      _publishChrome();
      if ((_pendingInitialItemId ?? 0) > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_openPendingItem());
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
      _publishChrome();
    }
  }

  Future<void> _selectSpace(DriveSpace space) async {
    _search.clear();
    setState(() {
      _space = space;
      _folders.clear();
      _inSpace = true;
    });
    _publishChrome();
    await _load();
  }

  Future<void> _openPendingItem() async {
    final itemId = _pendingInitialItemId ?? 0;
    if (itemId <= 0 || _openingInitialItem) return;
    _openingInitialItem = true;
    try {
      final location = await _service.fetchItemLocation(itemId);
      DriveSpace? targetSpace;
      for (final space in _spaces) {
        if (space.id == location.spaceId) {
          targetSpace = space;
          break;
        }
      }
      if (targetSpace == null) {
        final latestSpaces = await _service.fetchSpaces();
        for (final space in latestSpaces) {
          if (space.id == location.spaceId) {
            targetSpace = space;
            break;
          }
        }
      }
      if (targetSpace == null) throw Exception('你已无法访问该共享空间');
      _pendingInitialItemId = null;
      if (!mounted) return;
      setState(() {
        _space = targetSpace;
        _folders
          ..clear()
          ..addAll(location.folders);
        _inSpace = true;
        _search.clear();
      });
      _publishChrome();
      await _load();
      if (!mounted) return;
      await _openFile(location.item);
    } catch (e) {
      _pendingInitialItemId = null;
      _showError(friendlyErrorText(e, fallback: '无法定位该文件'));
    } finally {
      _openingInitialItem = false;
    }
  }

  Future<void> _leaveSpace() async {
    _search.clear();
    setState(() {
      _inSpace = false;
      _space = null;
      _folders.clear();
      _items = const [];
    });
    _publishChrome();
    await _load();
  }

  Future<void> _openFolder(DriveItem item) async {
    if (!item.isFolder || _space == null) return;
    _search.clear();
    setState(() => _folders.add(item));
    _publishChrome();
    await _load();
  }

  Future<void> _popFolder() async {
    if (_folders.isEmpty) return;
    _search.clear();
    setState(() => _folders.removeLast());
    _publishChrome();
    await _load();
  }

  Future<void> _goUp() async {
    if (_folders.isNotEmpty) {
      await _popFolder();
      return;
    }
    if (_inSpace) {
      await _leaveSpace();
      return;
    }
    widget.onBack?.call();
  }

  Future<void> _createFolder() async {
    final name = await pushDrivePage<String>(
      context,
      const DriveTextFormPage(title: '新建文件夹', hint: '文件夹名称'),
    );
    if (name == null || name.trim().isEmpty || _space == null) return;
    await _runBusy(() async {
      await _service.createFolder(
        spaceId: _space!.id,
        parentId: _parentId,
        name: name.trim(),
      );
      await _load();
    });
  }

  Future<void> _upload() async {
    if (_space == null || _space!.canEdit != true) return;
    List<XFile> files;
    try {
      files = await openFiles();
    } catch (_) {
      files = const <XFile>[];
    }
    if (files.isEmpty) return;
    await _enqueueUploads(files);
  }

  Future<void> _enqueueUploads(List<XFile> files) async {
    final space = _space;
    if (space == null || space.canEdit != true || files.isEmpty) return;
    await DriveUploadCoordinator.instance.enqueueMany(
      session: widget.session,
      spaceId: space.id,
      parentId: _parentId,
      files: files,
    );
  }

  Future<void> _onDesktopDrop(DropDoneDetails detail) async {
    if (_space?.canEdit != true) return;
    final files = <XFile>[];
    for (final item in detail.files) {
      if (item is DropItemDirectory) continue;
      final path = item.path;
      if (path.isEmpty) continue;
      files.add(XFile(path, name: item.name));
    }
    if (files.isEmpty) {
      _showError('请拖入文件（暂不支持文件夹）');
      return;
    }
    await _enqueueUploads(files);
  }

  Future<void> _createSpace() async {
    final result = await showDriveSheet<DriveCreateSpaceResult>(
      context,
      DriveCreateSpacePanel(session: widget.session),
    );
    if (result == null || result.name.trim().isEmpty) return;
    await _runBusy(() async {
      final created = await _service.createSpace(
        result.name.trim(),
        description: result.description.trim(),
        members: result.memberIds
            .map((id) => <String, dynamic>{'userId': id, 'role': 'VIEWER'})
            .toList(growable: false),
      );
      final spaces = await _service.fetchSpaces();
      if (!mounted) return;
      setState(() {
        _spaces = spaces;
        _space = spaces.firstWhere(
          (space) => space.id == created.id,
          orElse: () => created,
        );
        _folders.clear();
        _inSpace = true;
      });
      await _load();
    });
  }

  Future<void> _showMembers() async {
    final space = _space;
    if (space == null || !space.canManage) return;
    // 我的空间仅本人可见，不可添加成员。
    if (space.kind.toLowerCase() == 'personal') return;
    await showDriveSheet<bool>(
      context,
      DriveMembersPage(
        session: widget.session,
        service: _service,
        space: space,
      ),
    );
    if (_inSpace) await _load();
  }

  Future<void> _showNotificationSettings() async {
    final space = _space;
    if (space == null || !space.canManage || _isPersonalSpace) return;
    final changed = await pushDrivePage<bool>(
      context,
      DriveSpaceNotificationSettingsPage(service: _service, space: space),
    );
    if (changed == true && mounted) {
      final spaces = await _service.fetchSpaces();
      DriveSpace? refreshed;
      for (final entry in spaces) {
        if (entry.id == space.id) {
          refreshed = entry;
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _spaces = spaces;
        if (refreshed != null) _space = refreshed;
      });
      _publishChrome();
    }
  }

  Future<void> _showTrash() async {
    await pushDrivePage<void>(context, DriveTrashPage(service: _service));
    if (_inSpace) await _load();
  }

  Future<void> _showItemMenu(DriveItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.78,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(0, 6, 0, 12 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.canEdit)
                    ListTile(
                      leading: Icon(
                        Icons.drive_file_rename_outline,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('重命名'),
                      onTap: () => Navigator.pop(context, 'rename'),
                    ),
                  if (item.canEdit)
                    ListTile(
                      leading: Icon(
                        Icons.delete_outline,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('移入回收站'),
                      onTap: () => Navigator.pop(context, 'trash'),
                    ),
                  if (!item.isFolder && item.canEdit)
                    ListTile(
                      leading: Icon(
                        Icons.history,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('版本历史'),
                      onTap: () => Navigator.pop(context, 'versions'),
                    ),
                  if (!item.isFolder && item.canEdit)
                    ListTile(
                      leading: Icon(
                        Icons.upload_file_outlined,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('上传新版本'),
                      onTap: () => Navigator.pop(context, 'upload-version'),
                    ),
                  if (item.canEdit)
                    ListTile(
                      leading: Icon(
                        Icons.drive_file_move_outline,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('移动 / 复制'),
                      onTap: () => Navigator.pop(context, 'move'),
                    ),
                  if (!item.isFolder)
                    ListTile(
                      leading: const Icon(
                        Icons.auto_awesome_rounded,
                        color: kTurtleBridgePurple,
                      ),
                      title: const Text('交给 Turtle 分析'),
                      subtitle: const Text('带入文件上下文，提炼要点或整理结论'),
                      onTap: () => Navigator.pop(context, 'ask-turtle'),
                    ),
                  // 文件：选会话以 IM 文件消息发送。
                  if (!item.isFolder)
                    ListTile(
                      leading: Icon(
                        Icons.chat_outlined,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: const Text('发送到聊天'),
                      subtitle: const Text('选择会话，以文件消息推送'),
                      onTap: () => Navigator.pop(context, 'push-im'),
                    ),
                  // 知识库放在下载前，避免底部被裁切时看不到。
                  if (!item.isFolder && driveItemSupportsKbUpload(item))
                    ListTile(
                      leading: Icon(
                        item.kbSavedCurrent
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_upload_outlined,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: Text(
                        item.kbSavedCurrent
                            ? '再次存入知识库'
                            : (item.kbSaved ? '更新到知识库' : '存入知识库'),
                      ),
                      subtitle: item.kbSavedCurrent
                          ? const Text('已标记为存入你的知识库')
                          : null,
                      onTap: () => Navigator.pop(context, 'save-kb'),
                    ),
                  if (!item.isFolder)
                    ListTile(
                      leading: Icon(
                        item.downloadedCurrent
                            ? Icons.download_done_rounded
                            : Icons.download_outlined,
                        color: DunesColors.resolveNullable(context, _driveBlue),
                      ),
                      title: Text(
                        item.downloadedCurrent
                            ? '重新下载到本地'
                            : (item.downloaded ? '下载新版本到本地' : '下载到本地'),
                      ),
                      subtitle: item.downloadedCurrent
                          ? const Text('已标记为下载到本地')
                          : (item.downloaded ? const Text('本地有旧版本') : null),
                      onTap: () => Navigator.pop(context, 'download'),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'rename') {
      final name = await pushDrivePage<String>(
        context,
        DriveTextFormPage(title: '重命名', initial: item.name),
      );
      if (name == null || name.trim().isEmpty) return;
      await _runBusy(() async {
        await _service.rename(item.id, name.trim());
        await _load();
      });
    } else if (action == 'trash') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(item.isFolder ? '删除文件夹' : '移入回收站'),
          content: Text(
            item.isFolder
                ? '确定将文件夹「${item.name}」及其内容移入回收站吗？'
                : '确定将「${item.name}」移入回收站吗？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('移入回收站'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await _runBusy(() async {
        await _service.trash(item.id);
        await _load();
      });
    } else if (action == 'versions') {
      await _showVersions(item);
    } else if (action == 'upload-version') {
      final file = await openFile();
      if (file != null) {
        await _runBusy(() async {
          await _service.uploadVersion(itemId: item.id, file: file);
          await _load();
        });
      }
    } else if (action == 'move') {
      await _showMoveCopy(item);
    } else if (action == 'ask-turtle') {
      final spaceName = _space?.name ?? '企业微盘';
      TurtleBridge.instance.ask(
        context,
        TurtleContextRequest(
          source: 'drive',objectKey:'${item.id}',
          title: '微盘分析 · ${item.name}',
          prompt:
              '【沙丘企业微盘文件上下文】\n所在空间：$spaceName\n文件名：${item.name}\n文件 ID：${item.id}\n\n请先结合企业微盘与知识库检索与「${item.name}」相关的内容，帮我提炼核心要点、关键数据与待办事项；如我需要沉淀总结，可调用 dunes_drive_save_note_draft 生成保存到企业微盘的确认卡片。',
        ),
      );
    } else if (action == 'push-im') {
      await pushDriveItemToIm(
        context: context,
        session: widget.session,
        service: _service,
        item: item,
      );
    } else if (action == 'download') {
      final ok = await downloadDriveItemToLocal(
        context: context,
        service: _service,
        item: item,
      );
      if (ok && mounted) await _load();
    } else if (action == 'save-kb') {
      final ok = await saveDriveItemToKb(
        context: context,
        session: widget.session,
        service: _service,
        item: item,
      );
      if (ok && mounted) await _load();
    }
  }

  Future<void> _showVersions(DriveItem item) async {
    try {
      final versions = await _service.fetchVersions(item.id);
      if (!mounted) return;
      await pushDrivePage<void>(
        context,
        DriveVersionsPage(
          versions: versions,
          onRestore: (version) async {
            await _runBusy(() async {
              await _service.restoreVersion(item.id, version.id);
              await _load();
            });
          },
        ),
      );
    } catch (error) {
      _showError('$error');
    }
  }

  Future<void> _showMoveCopy(DriveItem item) async {
    if (_spaces.isEmpty) return;
    DriveSpace sourceSpace = _space ?? _spaces.first;
    for (final space in _spaces) {
      if (space.id == item.spaceId) {
        sourceSpace = space;
        break;
      }
    }
    final result = await pushDrivePage<DriveMoveCopyResult>(
      context,
      DriveMoveCopyPage(
        service: _service,
        spaces: _spaces,
        item: item,
        sourceSpace: sourceSpace,
      ),
    );
    if (result == null) return;
    await _runBusy(() async {
      if (result.mode == 'copy') {
        await _service.copy(
          id: item.id,
          spaceId: result.space.id,
          parentId: result.parentId,
        );
      } else {
        await _service.move(
          id: item.id,
          spaceId: result.space.id,
          parentId: result.parentId,
        );
      }
      await _load();
    });
  }

  Future<void> _confirmDeleteSpaceMenu(DriveSpace space) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: DunesColors.resolve(ctx, Colors.redAccent),
              ),
              title: const Text('删除共享空间'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'delete') await _deleteSharedSpace(space);
  }

  Future<void> _deleteSharedSpace(DriveSpace space) async {
    if (!space.canManage || space.kind.toLowerCase() != 'shared') return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除共享空间'),
        content: Text('确定删除「${space.name}」吗？空间内文件将进入回收站。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.resolve(ctx, Colors.redAccent),
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _runBusy(() async {
      await _service.deleteSpace(space.id);
      if (_space?.id == space.id) {
        setState(() {
          _inSpace = false;
          _space = null;
          _folders.clear();
          _items = const [];
        });
      }
      await _load(keepSpace: false);
    });
  }

  Future<void> _openFile(DriveItem item) async {
    if (!mounted) return;
    await openDriveFile(
      context: context,
      service: _service,
      item: item,
      session: widget.session,
    );
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _showError('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    showDunesCenterToast(
      context,
      friendlyErrorText(message, fallback: message),
      kind: DunesToastKind.error,
    );
  }

  String _ownerInitial(DriveSpace space) {
    final name = space.ownerDisplayName.trim();
    if (name.isEmpty) return '?';
    return String.fromCharCode(name.runes.first);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _jumpToBreadcrumb(int folderIndex) async {
    if (!_inSpace) return;
    if (folderIndex < 0) {
      if (_folders.isEmpty) return;
      setState(() => _folders.clear());
    } else {
      if (folderIndex >= _folders.length - 1) return;
      setState(() => _folders.removeRange(folderIndex + 1, _folders.length));
    }
    _publishChrome();
    await _load();
  }

  bool _matchesTypeFilter(DriveItem item) {
    if (_typeFilter == 'all') return true;
    if (_typeFilter == 'folder') return item.isFolder;
    if (item.isFolder) return false;
    final mime = item.mimeType.toLowerCase();
    final name = item.name.toLowerCase();
    final isImage = mime.startsWith('image/') ||
        name.endsWith('.png') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.webp') ||
        name.endsWith('.gif');
    if (_typeFilter == 'image') return isImage;
    final isDoc = mime.contains('pdf') ||
        mime.contains('word') ||
        mime.contains('excel') ||
        mime.contains('sheet') ||
        mime.contains('presentation') ||
        mime.contains('text') ||
        name.endsWith('.pdf') ||
        name.endsWith('.doc') ||
        name.endsWith('.docx') ||
        name.endsWith('.xls') ||
        name.endsWith('.xlsx') ||
        name.endsWith('.ppt') ||
        name.endsWith('.pptx') ||
        name.endsWith('.md') ||
        name.endsWith('.txt');
    if (_typeFilter == 'doc') return isDoc;
    return !isImage && !isDoc;
  }

  List<DriveSpace> get _visibleSpaces {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _spaces;
    return _spaces
        .where(
          (s) =>
              s.name.toLowerCase().contains(q) ||
              s.description.toLowerCase().contains(q) ||
              s.ownerDisplayName.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  List<DriveItem> get _visibleItems {
    final q = _search.text.trim().toLowerCase();
    final filtered = _items.where((item) {
      if (!_matchesTypeFilter(item)) return false;
      if (q.isNotEmpty && !item.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    if (_sortBy == 'name') {
      filtered.sort((a, b) {
        if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    } else if (_sortBy == 'size') {
      filtered.sort((a, b) {
        if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
        return b.sizeBytes.compareTo(a.sizeBytes);
      });
    }
    return filtered;
  }

  String get _headerTitle {
    if (!_inSpace) return '企业微盘';
    if (_folders.isNotEmpty) return _folders.last.name;
    return _space?.name ?? '企业微盘';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = isDark ? const Color(0xFF12111A) : const Color(0xFFF7F5FC);
    final uploadJobs = _inSpace && _space != null
        ? DriveUploadCoordinator.instance.jobsFor(
            spaceId: _space!.id,
            parentId: _parentId,
          )
        : const <DriveUploadJob>[];
    Widget scrollBody = RefreshIndicator(
      onRefresh: _load,
      color: _driveBlue,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (uploadJobs.isNotEmpty)
            _DriveUploadProgressSliver(jobs: uploadJobs),
          ..._buildBodySlivers(),
        ],
      ),
    );

    if (_inSpace && _space?.canEdit == true && _supportsDesktopDrop) {
      scrollBody = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (detail) {
          setState(() => _dragging = false);
          unawaited(_onDesktopDrop(detail));
        },
        child: Stack(
          children: [
            scrollBody,
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    margin: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _driveBlue.withValues(alpha: isDark ? 0.16 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _driveBlue, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: _driveBlue.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.cloud_upload_outlined,
                            size: 26,
                            color: _driveBlue,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '松开以上传到「$_headerTitle」',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : _driveBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final body = ColoredBox(
      color: pageBg,
      child: Stack(
        children: [
          scrollBody,
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.08),
                child: const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: _driveBlue,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchBar(),
        if (_inSpace) _buildWorkspaceControls(),
        Expanded(child: body),
      ],
    );

    if (widget.embedded) {
      return ColoredBox(color: pageBg, child: content);
    }

    return ColoredBox(
      color: pageBg,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF171522) : Colors.white,
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.07)
                        : const Color(0xFFECE8F6),
                    width: 0.8,
                  ),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _goUp,
                    icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                  Expanded(
                    child: Text(
                      _headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                  ),
                  _buildChromeTrailing(),
                ],
              ),
            ),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = isDark ? const Color(0xFF171522) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE8E3F4);
    final fill = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF6F4FB);
    final hasQuery = _search.text.trim().isNotEmpty;

    return Container(
      color: headerBg,
      padding: EdgeInsets.fromLTRB(16, 10, 16, _inSpace ? 6 : 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  if (_inSpace) unawaited(_load());
                },
                style: TextStyle(
                  fontSize: 13.5,
                  color: DunesColors.resolve(context, DunesColors.text),
                ),
                decoration: InputDecoration(
                  hintText: _inSpace ? '搜索当前空间的文件或文件夹...' : '搜索微盘空间名称或负责人...',
                  hintStyle: TextStyle(
                    color: DunesColors.resolve(context, DunesColors.text3),
                    fontSize: 13,
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: fill,
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 36),
                  suffixIcon: !hasQuery
                      ? null
                      : IconButton(
                          tooltip: '清空',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32),
                          onPressed: () {
                            _search.clear();
                            if (_inSpace) unawaited(_load());
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide(color: border, width: 0.8),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide(color: border, width: 0.8),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: const BorderSide(color: _driveBlue, width: 1.2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                ),
              ),
            ),
          ),
          if (!_inSpace) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: '回收站（保留 7 天）',
              child: OutlinedButton.icon(
                onPressed: () => unawaited(_showTrash()),
                style: OutlinedButton.styleFrom(
                  foregroundColor: DunesColors.resolve(
                    context,
                    DunesColors.text2,
                  ),
                  side: BorderSide(color: border, width: 0.9),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 0,
                  ),
                  minimumSize: const Size(0, 38),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('回收站', style: TextStyle(fontSize: 12.5)),
              ),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              onPressed: _createSpace,
              style: FilledButton.styleFrom(
                backgroundColor: _driveBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 0,
                ),
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text(
                '新建空间',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ] else if (_space?.canEdit == true) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _createFolder,
              style: OutlinedButton.styleFrom(
                foregroundColor: DunesColors.resolve(
                  context,
                  DunesColors.text2,
                ),
                side: BorderSide(color: border, width: 0.9),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 0,
                ),
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.create_new_folder_outlined, size: 16),
              label: const Text('新建文件夹', style: TextStyle(fontSize: 12.5)),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              onPressed: _upload,
              style: FilledButton.styleFrom(
                backgroundColor: _driveBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 0,
                ),
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.upload_file_rounded, size: 16),
              label: const Text(
                '上传',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkspaceControls() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = isDark ? const Color(0xFF171522) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFECE8F6);
    final accentSoft = isDark
        ? _driveBlue.withValues(alpha: 0.22)
        : const Color(0xFFF1ECFC);

    Widget crumb(String label, {required bool isCurrent, VoidCallback? onTap}) {
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: isCurrent ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
              color: isCurrent
                  ? DunesColors.resolve(context, DunesColors.text)
                  : DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
        ),
      );
    }

    Widget filterChip(String code, String label) {
      final active = _typeFilter == code;
      return InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _typeFilter = code),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: active ? accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? _driveBlue.withValues(alpha: 0.42) : border,
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active
                  ? (isDark ? const Color(0xFFCBB8FF) : _driveBlue)
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: headerBg,
        border: Border(bottom: BorderSide(color: border, width: 0.8)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 可点击面包屑路径导航
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                crumb(
                  '企业微盘',
                  isCurrent: false,
                  onTap: () => unawaited(_leaveSpace()),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
                crumb(
                  _space?.name.isEmpty ?? true ? '当前空间' : _space!.name,
                  isCurrent: _folders.isEmpty,
                  onTap: () => unawaited(_jumpToBreadcrumb(-1)),
                ),
                for (var i = 0; i < _folders.length; i++) ...[
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                  crumb(
                    _folders[i].name,
                    isCurrent: i == _folders.length - 1,
                    onTap: () => unawaited(_jumpToBreadcrumb(i)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          // 类型筛选 + 排序 + 列表/网格切换
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      filterChip('all', '全部'),
                      const SizedBox(width: 6),
                      filterChip('folder', '文件夹'),
                      const SizedBox(width: 6),
                      filterChip('doc', '文档'),
                      const SizedBox(width: 6),
                      filterChip('image', '图片'),
                      const SizedBox(width: 6),
                      filterChip('other', '其他'),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: '排序方式',
                initialValue: _sortBy,
                onSelected: (v) => setState(() => _sortBy = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'default', child: Text('默认排序')),
                  PopupMenuItem(value: 'name', child: Text('按名称 A-Z')),
                  PopupMenuItem(value: 'size', child: Text('按文件大小')),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: border, width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sort_rounded,
                        size: 14,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        _sortBy == 'name'
                            ? '名称'
                            : (_sortBy == 'size' ? '大小' : '排序'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: border, width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(7),
                      ),
                      onTap: () => setState(() => _gridView = false),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: !_gridView ? accentSoft : Colors.transparent,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(7),
                          ),
                        ),
                        child: Icon(
                          Icons.view_list_rounded,
                          size: 15,
                          color: !_gridView
                              ? (isDark ? const Color(0xFFCBB8FF) : _driveBlue)
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(7),
                      ),
                      onTap: () => setState(() => _gridView = true),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: _gridView ? accentSoft : Colors.transparent,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(7),
                          ),
                        ),
                        child: Icon(
                          Icons.grid_view_rounded,
                          size: 15,
                          color: _gridView
                              ? (isDark ? const Color(0xFFCBB8FF) : _driveBlue)
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBodySlivers() {
    if (_loading) {
      return [
        const SliverFillRemaining(
          hasScrollBody: true,
          child: DunesListSkeleton(),
        ),
      ];
    }
    if (_error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  color: DunesColors.resolve(context, Colors.redAccent),
                  size: 36,
                ),
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: DunesColors.resolve(context, Colors.redAccent),
                  ),
                ),
                TextButton(onPressed: _load, child: const Text('重试')),
              ],
            ),
          ),
        ),
      ];
    }

    if (!_inSpace) return _buildSpaceHomeSlivers();
    return _buildFileListSlivers();
  }

  List<Widget> _buildSpaceHomeSlivers() {
    final q = _search.text.trim().toLowerCase();
    final personal = _visibleSpaces
        .where((s) => s.kind.toLowerCase() == 'personal')
        .toList();
    final shared = _visibleSpaces.where((s) {
      final k = s.kind.toLowerCase();
      return k != 'personal' && k != 'default';
    }).toList();

    if (_spaces.isEmpty && q.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_outlined,
                  size: 48,
                  color: DunesColors.resolve(
                    context,
                    _driveBlue,
                  ).withValues(alpha: 0.45),
                ),
                const SizedBox(height: 12),
                Text(
                  '暂无微盘空间',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '创建一个共享空间开始使用',
                  style: TextStyle(
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: _createSpace,
                  icon: const Icon(Icons.add),
                  label: const Text('创建共享空间'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    if (q.isNotEmpty && personal.isEmpty && shared.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Text(
              '没有符合条件的空间',
              style: TextStyle(
                fontSize: 14,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        sliver: SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 960
                  ? 3
                  : (constraints.maxWidth >= 600 ? 2 : 1);
              const gap = 10.0;
              final cardW = (constraints.maxWidth - gap * (cols - 1)) / cols;

              Widget buildGrid(List<Widget> children) {
                if (cols == 1) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < children.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        children[i],
                      ],
                    ],
                  );
                }
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final c in children) SizedBox(width: cardW, child: c),
                  ],
                );
              }

              final personalCards = <Widget>[
                for (final space in personal)
                  _DriveSpaceRow(
                    title: space.name.isEmpty ? '我的空间' : space.name,
                    subtitle: '仅我本人可见 · 私有云盘',
                    badgeText: '个人',
                    icon: Icons.cloud_rounded,
                    onTap: () => unawaited(_selectSpace(space)),
                  ),
                if (q.isEmpty)
                  _DriveSpaceRow(
                    title: '回收站',
                    subtitle: '删除文件保留 7 天，可随时恢复',
                    icon: Icons.delete_outline_rounded,
                    iconColor: DunesColors.resolve(context, DunesColors.text3),
                    onTap: () => unawaited(_showTrash()),
                  ),
              ];

              final sharedCards = <Widget>[
                for (final space in shared)
                  _DriveSpaceRow(
                    title: space.name,
                    subtitle: space.description.isNotEmpty
                        ? space.description
                        : '团队共享协作空间',
                    badgeText: space.canManage
                        ? '管理者'
                        : (space.canEdit ? '可编辑' : '仅查看'),
                    icon: Icons.folder_shared_rounded,
                    iconColor: const Color(0xFF4F6AD6),
                    onTap: () => unawaited(_selectSpace(space)),
                    onLongPress:
                        space.canManage && space.kind.toLowerCase() == 'shared'
                        ? () => unawaited(_deleteSharedSpace(space))
                        : null,
                    onMore:
                        space.canManage && space.kind.toLowerCase() == 'shared'
                        ? () => unawaited(_confirmDeleteSpaceMenu(space))
                        : null,
                    ownerName: space.ownerDisplayName.isEmpty
                        ? null
                        : space.ownerDisplayName,
                    ownerAvatar: space.ownerUserId > 0
                        ? ImUserAvatar(
                            initial: _ownerInitial(space),
                            seed: space.ownerUserId,
                            size: 24,
                            avatarPreset: space.ownerAvatarPreset.isEmpty
                                ? null
                                : space.ownerAvatarPreset,
                            avatarObjectKey: space.ownerAvatarObjectKey.isEmpty
                                ? null
                                : space.ownerAvatarObjectKey,
                            avatarService: _avatarService,
                          )
                        : null,
                  ),
              ];

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (personal.isNotEmpty || q.isEmpty) ...[
                    _DriveSectionLabel('我的空间', count: personal.length),
                    if (personalCards.isEmpty)
                      const _DriveEmptyHint('暂无个人空间')
                    else
                      buildGrid(personalCards),
                  ],
                  if (shared.isNotEmpty || q.isEmpty) ...[
                    const SizedBox(height: 8),
                    _DriveSectionLabel('共享空间', count: shared.length),
                    if (sharedCards.isEmpty && q.isNotEmpty)
                      const _DriveEmptyHint('没有匹配的共享空间')
                    else if (sharedCards.isEmpty)
                      const _DriveEmptyHint('点击右上角「新建空间」开始团队共享')
                    else
                      buildGrid(sharedCards),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildFileListSlivers() {
    final items = _visibleItems;
    final searching = _search.text.trim().isNotEmpty || _typeFilter != 'all';

    if (items.isEmpty) {
      final canEdit = _space?.canEdit == true;
      final emptyHint = searching
          ? '没有符合筛选条件的文件或文件夹'
          : (canEdit && _supportsDesktopDrop
                ? '当前目录还没有文件，可点击上传或直接拖拽到此'
                : '当前目录还没有文件或文件夹');
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: _driveBlue.withValues(alpha: 0.10),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      searching
                          ? Icons.search_off_rounded
                          : Icons.folder_open_rounded,
                      size: 28,
                      color: _driveBlue,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    emptyHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: DunesColors.resolve(context, DunesColors.text2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (searching)
                    OutlinedButton(
                      onPressed: () {
                        _search.clear();
                        setState(() => _typeFilter = 'all');
                      },
                      child: const Text('重置筛选'),
                    )
                  else if (canEdit)
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _upload,
                          style: FilledButton.styleFrom(
                            backgroundColor: _driveBlue,
                          ),
                          icon: const Icon(Icons.upload_file_rounded, size: 16),
                          label: const Text('上传文件'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _createFolder,
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 16,
                          ),
                          label: const Text('新建文件夹'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    if (_gridView) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.96,
            ),
            delegate: SliverChildBuilderDelegate((context, i) {
              final item = items[i];
              return _DriveFileGridCard(
                title: item.name,
                subtitle: item.isFolder
                    ? '文件夹'
                    : '${_formatBytes(item.sizeBytes)} · v${item.version}',
                typeIcon: item.isFolder
                    ? null
                    : ChatFileTypeIcon(
                        fileName: item.name,
                        kindHint: _driveKindHint(item.mimeType),
                        size: 40,
                      ),
                isFolder: item.isFolder,
                downloaded: item.downloadedCurrent,
                kbSaved: item.kbSavedCurrent,
                onTap: item.isFolder
                    ? () => unawaited(_openFolder(item))
                    : (isDesktopCommOnly
                          ? null
                          : () => unawaited(_openFile(item))),
                onDoubleTap: !item.isFolder && isDesktopCommOnly
                    ? () => unawaited(_openFile(item))
                    : null,
                onMore: () => _showItemMenu(item),
              );
            }, childCount: items.length),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((context, i) {
            final item = items[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _DriveFileRow(
                title: item.name,
                subtitle: item.isFolder
                    ? '文件夹'
                    : '${_formatBytes(item.sizeBytes)} · v${item.version}',
                typeIcon: item.isFolder
                    ? null
                    : ChatFileTypeIcon(
                        fileName: item.name,
                        kindHint: _driveKindHint(item.mimeType),
                        size: 36,
                      ),
                icon: item.isFolder ? Icons.folder_rounded : null,
                iconColor: item.isFolder
                    ? const Color(0xFFE5A024)
                    : DunesColors.resolve(context, DunesColors.text2),
                kbSaved: item.kbSavedCurrent,
                kbOutdated: !item.kbSavedCurrent && item.kbSaved,
                downloaded: item.downloadedCurrent,
                downloadOutdated: !item.downloadedCurrent && item.downloaded,
                // PC：文件双击打开（对齐 IM）；APP：单击打开。文件夹始终单击进入。
                onTap: item.isFolder
                    ? () => unawaited(_openFolder(item))
                    : (isDesktopCommOnly
                          ? null
                          : () => unawaited(_openFile(item))),
                onDoubleTap: !item.isFolder && isDesktopCommOnly
                    ? () => unawaited(_openFile(item))
                    : null,
                // 查看者也可打开菜单（发送到聊天 / 存入知识库 / 下载等）。
                onMore: () => _showItemMenu(item),
              ),
            );
          }, childCount: items.length),
        ),
      ),
    ];
  }

  String _driveKindHint(String mime) {
    if (mime.startsWith('image/')) return 'IMAGE';
    if (mime.startsWith('video/')) return 'VIDEO';
    if (mime.startsWith('audio/')) return 'AUDIO';
    return '';
  }
}

class _DriveUploadProgressSliver extends StatelessWidget {
  const _DriveUploadProgressSliver({required this.jobs});

  final List<DriveUploadJob> jobs;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(
          children: [
            for (final job in jobs)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFF5F6F8),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          job.error != null
                              ? Icons.error_outline
                              : (job.done
                                    ? Icons.check_circle_outline
                                    : Icons.upload_file_outlined),
                          size: 18,
                          color: job.error != null
                              ? DunesColors.resolve(context, Colors.redAccent)
                              : DunesColors.resolve(context, _driveBlue),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            job.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          job.error != null
                              ? '失败'
                              : (job.done
                                    ? '完成'
                                    : '${(job.progress * 100).clamp(0, 100).toStringAsFixed(0)}%'),
                          style: TextStyle(
                            fontSize: 12,
                            color: job.error != null
                                ? DunesColors.resolve(context, Colors.redAccent)
                                : DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: job.error != null
                            ? 1
                            : job.progress.clamp(0.0, 1.0),
                        minHeight: 4,
                        backgroundColor: DunesColors.resolve(
                          context,
                          const Color(0xFFE5E7EB),
                          role: DunesColorRole.surface,
                        ),
                        color: job.error != null
                            ? DunesColors.resolve(context, Colors.redAccent)
                            : DunesColors.resolve(context, _driveBlue),
                      ),
                    ),
                    if (job.error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        job.error!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: DunesColors.resolve(context, Colors.redAccent),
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
}

class _DriveSectionLabel extends StatelessWidget {
  const _DriveSectionLabel(this.text, {this.count});
  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
          if (count != null && count! > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: _driveBlue.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _driveBlue,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DriveEmptyHint extends StatelessWidget {
  const _DriveEmptyHint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: DunesColors.resolve(context, DunesColors.text3),
        ),
      ),
    );
  }
}

class _DriveSpaceRow extends StatefulWidget {
  const _DriveSpaceRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.ownerName,
    this.ownerAvatar,
    this.badgeText,
    this.iconColor = _driveBlue,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;
  final String? ownerName;
  final Widget? ownerAvatar;
  final String? badgeText;

  @override
  State<_DriveSpaceRow> createState() => _DriveSpaceRowState();
}

class _DriveSpaceRowState extends State<_DriveSpaceRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1B1926) : Colors.white;
    final borderColor = _hovered
        ? _driveBlue.withValues(alpha: isDark ? 0.50 : 0.38)
        : (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFEAE5F6));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.9),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: _driveBlue.withValues(alpha: isDark ? 0.16 : 0.08),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: widget.iconColor.withValues(
                        alpha: isDark ? 0.20 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(widget.icon, color: widget.iconColor, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text,
                                  ),
                                ),
                              ),
                            ),
                            if (widget.badgeText != null &&
                                widget.badgeText!.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: _driveBlue.withValues(
                                    alpha: isDark ? 0.22 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  widget.badgeText!,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? const Color(0xFFCBB8FF)
                                        : _driveBlue,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.ownerAvatar != null ||
                      (widget.ownerName != null &&
                          widget.ownerName!.isNotEmpty)) ...[
                    const SizedBox(width: 8),
                    if (widget.ownerAvatar != null) widget.ownerAvatar!,
                    if (widget.ownerName != null &&
                        widget.ownerName!.isNotEmpty) ...[
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 68),
                        child: Text(
                          widget.ownerName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (widget.onMore != null)
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '更多',
                        onPressed: widget.onMore,
                        icon: const Icon(Icons.more_horiz_rounded, size: 19),
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DriveFileRow extends StatefulWidget {
  const _DriveFileRow({
    required this.title,
    required this.subtitle,
    this.icon,
    this.typeIcon,
    this.onTap,
    this.onDoubleTap,
    this.onMore,
    this.iconColor = _driveBlue,
    this.kbSaved = false,
    this.kbOutdated = false,
    this.downloaded = false,
    this.downloadOutdated = false,
  });

  final String title;
  final String subtitle;
  final IconData? icon;
  final Widget? typeIcon;
  final Color iconColor;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onMore;
  final bool kbSaved;
  final bool kbOutdated;
  final bool downloaded;
  final bool downloadOutdated;

  @override
  State<_DriveFileRow> createState() => _DriveFileRowState();
}

class _DriveFileRowState extends State<_DriveFileRow> {
  bool _hovered = false;

  Widget _statusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1B1926) : Colors.white;
    final borderColor = _hovered
        ? _driveBlue.withValues(alpha: isDark ? 0.45 : 0.35)
        : (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFEAE5F6));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: borderColor, width: 0.85),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onDoubleTap: widget.onDoubleTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 38,
                    height: 38,
                    child:
                        widget.typeIcon ??
                        Container(
                          decoration: BoxDecoration(
                            color: widget.iconColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            widget.icon,
                            color: widget.iconColor,
                            size: 24,
                          ),
                        ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              widget.subtitle,
                              style: TextStyle(
                                fontSize: 12,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                            if (widget.downloaded)
                              _statusPill(
                                '已下载',
                                DunesColors.resolve(context, DunesColors.green),
                              )
                            else if (widget.downloadOutdated)
                              _statusPill(
                                '有新版',
                                DunesColors.resolve(context, DunesColors.amber),
                              ),
                            if (widget.kbSaved)
                              _statusPill('已入库', _driveBlue)
                            else if (widget.kbOutdated)
                              _statusPill(
                                '知识库旧版',
                                DunesColors.resolve(context, DunesColors.amber),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (widget.onMore != null)
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '更多操作',
                        onPressed: widget.onMore,
                        icon: const Icon(Icons.more_horiz_rounded, size: 20),
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DriveFileGridCard extends StatefulWidget {
  const _DriveFileGridCard({
    required this.title,
    required this.subtitle,
    required this.isFolder,
    this.typeIcon,
    this.downloaded = false,
    this.kbSaved = false,
    this.onTap,
    this.onDoubleTap,
    this.onMore,
  });

  final String title;
  final String subtitle;
  final bool isFolder;
  final Widget? typeIcon;
  final bool downloaded;
  final bool kbSaved;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onMore;

  @override
  State<_DriveFileGridCard> createState() => _DriveFileGridCardState();
}

class _DriveFileGridCardState extends State<_DriveFileGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1B1926) : Colors.white;
    final borderColor = _hovered
        ? _driveBlue.withValues(alpha: isDark ? 0.48 : 0.38)
        : (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFEAE5F6));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.85),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: _driveBlue.withValues(alpha: isDark ? 0.14 : 0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onDoubleTap: widget.onDoubleTap,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 48,
                        height: 48,
                        child:
                            widget.typeIcon ??
                            Container(
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFE5A024,
                                ).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: const Icon(
                                Icons.folder_rounded,
                                size: 30,
                                color: Color(0xFFE5A024),
                              ),
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.title,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.downloaded || widget.kbSaved)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.downloaded)
                          Icon(
                            Icons.download_done_rounded,
                            size: 14,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.green,
                            ),
                          ),
                        if (widget.kbSaved) ...[
                          const SizedBox(width: 3),
                          const Icon(
                            Icons.cloud_done_outlined,
                            size: 14,
                            color: _driveBlue,
                          ),
                        ],
                      ],
                    ),
                  ),
                if (widget.onMore != null)
                  Positioned(
                    right: 2,
                    top: 2,
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '更多操作',
                        onPressed: widget.onMore,
                        icon: const Icon(Icons.more_horiz_rounded, size: 17),
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

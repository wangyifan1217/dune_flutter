import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../../core/widgets/org_folder_bar.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../auth/auth_session.dart';
import '../chat/chat_file_preview_page.dart';
import '../chat/chat_pdf_preview.dart';
import '../chat/file_download.dart' as file_dl;
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../drive/chat_save_to_drive.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'kb_chat_share.dart';
import 'kb_document_coordinator.dart';
import 'kb_document_preview_modal.dart';
import 'kb_list_cache.dart';
import 'kb_upload_coordinator.dart';
import 'native_kb_models.dart';
import 'native_kb_service.dart';

const _driveBlue = Color(0xFF3B82F6);
const _driveBlueSoft = Color(0xFFEFF6FF);
const _kbAccent = Color(0xFF7B5CD8);

/// 知识库每次上传后都会解析入库，一次过多容易排队过久；5 个够一批相关文档。
const _maxKbUploadBatch = 5;

class NativeKbHomePage extends StatefulWidget {
  const NativeKbHomePage({
    super.key,
    required this.session,
    required this.navigation,
    required this.onBack,
    required this.onOpenChat,
    required this.onOpenDoc,
  });

  final AuthSession session;
  final DunesNavigationController navigation;
  final VoidCallback onBack;
  final VoidCallback onOpenChat;
  final void Function(NativeKbDocument doc) onOpenDoc;

  @override
  State<NativeKbHomePage> createState() => _NativeKbHomePageState();
}

class _NativeKbHomePageState extends State<NativeKbHomePage> {
  late final NativeKbService _service;
  late final ConversationService _chatService;
  NativeKbSummary? _summary;
  final List<NativeKbDocument> _pageDocs = <NativeKbDocument>[];
  bool _loading = true;
  bool _syncing = false;
  bool _dragging = false;
  String? _forwardingDocId;
  String? _savingDriveDocId;
  final Set<String> _driveSavedDocKeys = <String>{};
  String? _error;
  String _syncStatus = '打开页面自动读本地库 · 后台同步 RAGFlow · 可手动刷新';
  Timer? _parsePollTimer;
  final TextEditingController _search = TextEditingController();
  Timer? _searchDebounce;
  bool _searching = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  int _listTotal = 0;
  static const int _pageSize = 20;
  final ScrollController _scroll = ScrollController();
  List<OrgFolderItem> _folders = const [];
  OrgFolderFilter _folderFilter = const OrgFolderFilter.all();
  bool _selecting = false;
  final Set<String> _selectedDocIds = <String>{};

  bool get _uploading => KbUploadCoordinator.instance.isUploading;
  String? get _uploadProgress {
    final text = KbUploadCoordinator.instance.progressText.trim();
    return text.isEmpty ? null : text;
  }

  @override
  void initState() {
    super.initState();
    _service = NativeKbService(session: widget.session);
    _chatService = ConversationService(session: widget.session);
    KbUploadCoordinator.instance.addListener(_onKbUploadChanged);
    _scroll.addListener(_onScroll);
    final cached = KbListCache.instance.peek(widget.session.userId);
    if (cached != null) {
      _folderFilter = cached.folderFilter;
      _folders = cached.folders;
      if (cached.keyword.isNotEmpty) {
        _search.text = cached.keyword;
      }
      if (cached.summary != null) _summary = cached.summary;
      if (cached.docs.isNotEmpty) {
        _pageDocs
          ..clear()
          ..addAll(cached.docs);
        _page = cached.page;
        _hasMore = cached.hasMore;
        _listTotal = cached.total > 0 ? cached.total : cached.docs.length;
        _loading = false;
        _scheduleScrollRestore();
      }
    }
    unawaited(_load(silent: cached != null && cached.docs.isNotEmpty));
  }

  @override
  void dispose() {
    _persistListSnapshot();
    KbUploadCoordinator.instance.removeListener(_onKbUploadChanged);
    _parsePollTimer?.cancel();
    _searchDebounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _persistListSnapshot() {
    if (_scroll.hasClients) {
      KbListCache.instance.saveScrollOffset(
        userId: widget.session.userId,
        offset: _scroll.offset,
      );
    }
    KbListCache.instance.put(
      userId: widget.session.userId,
      docs: List<NativeKbDocument>.from(_pageDocs),
      page: _page,
      hasMore: _hasMore,
      total: _listTotal,
      keyword: _search.text,
      folderFilter: _folderFilter,
      folders: _folders,
      summary: _summary,
    );
  }

  void _scheduleScrollRestore() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = KbListCache.instance.peekScrollOffset(
        widget.session.userId,
      );
      if (target <= 0) return;
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(target.clamp(0.0, max));
    });
  }

  void _onKbUploadChanged() {
    if (!mounted) return;
    setState(() {});
    final toast = KbUploadCoordinator.instance.takeToast();
    if (toast != null) {
      _toast(toast.message, error: toast.error);
      unawaited(_load(silent: true));
    }
  }

  Future<void> _load({
    bool silent = false,
    bool reset = true,
    bool refreshSummary = true,
  }) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (reset && _pageDocs.isNotEmpty) {
      setState(() => _searching = _search.text.trim().isNotEmpty);
    }
    Object? summaryError;
    Object? listError;
    NativeKbSummary? summary = refreshSummary ? null : _summary;
    NativeKbDocumentPage? listPage;
    if (refreshSummary) {
      try {
        summary = await _service.fetchSummary();
      } catch (e) {
        summaryError = e;
      }
    }
    try {
      listPage = await _service.listDocuments(
        keyword: _search.text.trim(),
        page: 0,
        size: _pageSize,
        folderId: _folderFilter.queryValue,
      );
    } catch (e) {
      listError = e;
    }
    try {
      _folders = await _service.listFolders();
    } catch (_) {}
    if (listPage == null && summary != null) {
      listPage = _pageFromNovaDocs(
        summary.documents,
        keyword: _search.text.trim(),
        page: 0,
      );
    }
    if (!mounted) return;
    if (summary == null && listPage == null) {
      if (!silent) {
        setState(() {
          _error = friendlyErrorText(
            summaryError ?? listError,
            fallback: '知识库加载失败',
          );
          _loading = false;
          _searching = false;
          _loadingMore = false;
        });
      }
      return;
    }
    final pageDocs = listPage?.items ?? const <NativeKbDocument>[];
    final listTotal = listPage?.total ?? pageDocs.length;
    setState(() {
      if (summary != null) _summary = summary;
      _pageDocs
        ..clear()
        ..addAll(pageDocs);
      _listTotal = listTotal;
      _page = 0;
      _hasMore = pageDocs.length >= _pageSize && pageDocs.length < listTotal;
      if (!silent) _loading = false;
      _searching = false;
      _loadingMore = false;
    });
    _syncParsePoll(pageDocs);
    unawaited(_refreshDriveSavedStatus(pageDocs, replace: true));
    if (!silent) {
      unawaited(_healLocalMirror());
    }
    _scheduleLoadMoreIfShort();
    _persistListSnapshot();
  }

  void _onScroll() {
    if (_scroll.hasClients) {
      KbListCache.instance.saveScrollOffset(
        userId: widget.session.userId,
        offset: _scroll.offset,
      );
    }
    if (!_scroll.hasClients ||
        _loading ||
        _searching ||
        _loadingMore ||
        !_hasMore) {
      return;
    }
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      unawaited(_loadMore());
    }
  }

  void _scheduleLoadMoreIfShort() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hasMore || _loadingMore || _loading) return;
      if (!_scroll.hasClients) return;
      if (_scroll.position.maxScrollExtent <= 80) {
        unawaited(_loadMore());
      }
    });
  }

  Future<void> _loadMore() async {
    if (_loading || _searching || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final nextPage = _page + 1;
    NativeKbDocumentPage? listPage;
    try {
      listPage = await _service.listDocuments(
        keyword: _search.text.trim(),
        page: nextPage,
        size: _pageSize,
        folderId: _folderFilter.queryValue,
      );
    } catch (_) {
      final fallbackDocs = _summary?.documents ?? const <NativeKbDocument>[];
      if (fallbackDocs.isNotEmpty) {
        listPage = _pageFromNovaDocs(
          fallbackDocs,
          keyword: _search.text.trim(),
          page: nextPage,
        );
      }
    }
    if (!mounted) return;
    if (listPage == null) {
      setState(() => _loadingMore = false);
      return;
    }
    final existing = _pageDocs.map((d) => d.id).toSet();
    final appended = listPage.items
        .where((d) => !existing.contains(d.id))
        .toList(growable: false);
    final nextTotal = listPage.total;
    final fetchedCount = listPage.items.length;
    setState(() {
      _pageDocs.addAll(appended);
      _page = nextPage;
      _listTotal = nextTotal;
      _hasMore = fetchedCount >= _pageSize && _pageDocs.length < _listTotal;
      _loadingMore = false;
    });
    _syncParsePoll(_pageDocs);
    unawaited(_refreshDriveSavedStatus(appended, replace: false));
    _scheduleLoadMoreIfShort();
    _persistListSnapshot();
  }

  NativeKbDocumentPage _pageFromNovaDocs(
    List<NativeKbDocument> docs, {
    required String keyword,
    required int page,
  }) {
    final q = keyword.trim().toLowerCase();
    final filtered = q.isEmpty
        ? docs
        : docs
              .where((doc) {
                return doc.title.toLowerCase().contains(q) ||
                    doc.fileName.toLowerCase().contains(q) ||
                    doc.fileExtension.toLowerCase().contains(q);
              })
              .toList(growable: false);
    final start = page <= 0 ? 0 : page * _pageSize;
    if (start >= filtered.length) {
      return NativeKbDocumentPage(
        items: const <NativeKbDocument>[],
        page: page,
        size: _pageSize,
        total: filtered.length,
      );
    }
    final end = start + _pageSize > filtered.length
        ? filtered.length
        : start + _pageSize;
    return NativeKbDocumentPage(
      items: filtered.sublist(start, end),
      page: page,
      size: _pageSize,
      total: filtered.length,
    );
  }

  Future<void> _healLocalMirror() async {
    try {
      await _service.syncRagflow();
      if (mounted) await _load(silent: true);
    } catch (_) {}
  }

  String _driveSourceKeyForDoc(NativeKbDocument doc) {
    final share = KbChatDocShare.fromDocument(doc);
    final id = share.openDocId.trim().isNotEmpty
        ? share.openDocId.trim()
        : doc.id.trim();
    return id.isEmpty ? '' : 'kb-doc-$id';
  }

  Future<void> _refreshDriveSavedStatus(
    List<NativeKbDocument> docs, {
    bool replace = true,
  }) async {
    final keys = docs
        .map(_driveSourceKeyForDoc)
        .where((k) => k.isNotEmpty)
        .toList(growable: false);
    if (keys.isEmpty) return;
    final drive = NativeDriveService(session: widget.session);
    try {
      final saved = await drive.fetchChatSavedKeys(keys);
      if (!mounted) return;
      setState(() {
        if (replace) _driveSavedDocKeys.clear();
        _driveSavedDocKeys.addAll(saved);
      });
    } catch (_) {
      // 标记查询失败不影响列表。
    } finally {
      drive.close();
    }
  }

  void _syncParsePoll(List<NativeKbDocument> docs) {
    _parsePollTimer?.cancel();
    _parsePollTimer = null;
    if (!nativeKbHasPendingParse(docs)) return;
    _parsePollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_refreshVisibleDocStatus());
    });
  }

  Future<void> _refreshVisibleDocStatus() async {
    if (_pageDocs.isEmpty) return;
    try {
      final size = _pageDocs.length > 100 ? 100 : _pageDocs.length;
      final page = await _service.listDocuments(
        keyword: _search.text.trim(),
        page: 0,
        size: size < 1 ? _pageSize : size,
        folderId: _folderFilter.queryValue,
      );
      if (!mounted) return;
      final byId = <String, NativeKbDocument>{
        for (final doc in page.items) doc.id: doc,
      };
      setState(() {
        for (var i = 0; i < _pageDocs.length; i++) {
          final fresh = byId[_pageDocs[i].id];
          if (fresh == null) continue;
          _pageDocs[i] = _pageDocs[i].copyWith(
            ingestionStatus: fresh.ingestionStatus,
            indexed: fresh.indexed,
            runStatus: fresh.runStatus,
            fileObjectKey: fresh.fileObjectKey.isNotEmpty
                ? fresh.fileObjectKey
                : _pageDocs[i].fileObjectKey,
            localDocId: fresh.localDocId.isNotEmpty
                ? fresh.localDocId
                : _pageDocs[i].localDocId,
            folderId: fresh.folderId ?? _pageDocs[i].folderId,
          );
        }
        _listTotal = page.total;
      });
      _syncParsePoll(_pageDocs);
    } catch (_) {}
  }

  Future<void> _sync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _syncStatus = '正在同步 RAGFlow 文件夹与文件…';
    });
    try {
      try {
        await _service.syncRagflow();
      } catch (e) {
        if (!mounted) return;
        setState(
          () => _syncStatus = friendlyErrorText(
            e,
            fallback: 'RAGFlow 同步未完成，已刷新本地列表',
          ),
        );
      }
      await _load(silent: true);
      if (!mounted) return;
      if (!_syncStatus.contains('未完成') && !_syncStatus.contains('失败')) {
        setState(() => _syncStatus = '同步完成，已更新知识库状态');
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _syncStatus = friendlyErrorText(e, fallback: '同步失败，请稍后重试'),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  bool get _supportsDesktopDrop => isDesktopCommOnly;

  Future<void> _pickAndUpload() async {
    final summary = _summary;
    if (summary == null || !summary.ready) {
      _toast('Nova 知识库未就绪，请稍后重试', error: true);
      return;
    }
    if (_uploading) return;
    final types = <XTypeGroup>[
      XTypeGroup(
        label: 'kb-upload',
        extensions: kChatKbUploadExtensions.toList(growable: false),
      ),
    ];
    final List<XFile> files;
    if (_supportsDesktopDrop) {
      files = await _openDocumentFilesWithFallback(types);
    } else {
      final file = await _openDocumentFileWithFallback(types);
      files = file == null ? const <XFile>[] : <XFile>[file];
    }
    if (files.isEmpty) return;
    await _ingestKbFiles(files);
  }

  Future<void> _onDesktopDrop(DropDoneDetails detail) async {
    if (_uploading) return;
    final summary = _summary;
    if (summary == null || !summary.ready) {
      _toast('Nova 知识库未就绪，请稍后重试', error: true);
      return;
    }
    if (mounted) setState(() => _dragging = false);
    final files = <XFile>[];
    for (final item in detail.files) {
      if (item is DropItemDirectory) continue;
      if (item.path.isEmpty) continue;
      files.add(XFile(item.path, name: item.name));
    }
    if (files.isEmpty) {
      _toast('请拖入文件（不支持文件夹）', error: true);
      return;
    }
    await _ingestKbFiles(files);
  }

  Future<void> _ingestKbFiles(List<XFile> picked) async {
    if (_uploading || picked.isEmpty) return;
    final accepted = <XFile>[];
    var skippedType = 0;
    for (final file in picked) {
      if (chatFileSupportsKbUpload(file.name)) {
        accepted.add(file);
      } else {
        skippedType++;
      }
    }
    if (accepted.isEmpty) {
      _toast('仅支持 $kChatKbUploadSupportLabel', error: true);
      return;
    }
    if (skippedType > 0) {
      _toast('已忽略 $skippedType 个不支持的文件类型');
    }
    var files = accepted;
    if (files.length > _maxKbUploadBatch) {
      files = files.take(_maxKbUploadBatch).toList(growable: false);
      _toast('一次最多 $_maxKbUploadBatch 个，已取前 $_maxKbUploadBatch 个');
    }
    if (!mounted) return;
    final confirmed = await _confirmKbUpload(files);
    if (confirmed != true || !mounted) return;

    unawaited(
      KbUploadCoordinator.instance.enqueue(
        session: widget.session,
        files: files,
        folderId: _folderFilter.uploadFolderId,
      ),
    );
  }

  Future<bool?> _confirmKbUpload(List<XFile> files) {
    final names = files.map((f) => f.name).toList(growable: false);
    final content = files.length == 1
        ? '将把「${names.first}」上传到你的知识库，上传后可检索引用。\n\n是否继续？'
        : '将把以下 ${files.length} 个文件上传到你的知识库，上传后可检索引用。\n\n'
              '${names.map((n) => '· $n').join('\n')}\n\n是否继续？';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('上传到知识库'),
        content: Text(
          content,
          style: DunesTypography.sans(fontSize: 14, height: 1.55, context: ctx),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认上传'),
          ),
        ],
      ),
    );
  }

  Future<List<XFile>> _openDocumentFilesWithFallback(
    List<XTypeGroup> types,
  ) async {
    try {
      return await openFiles(acceptedTypeGroups: types);
    } catch (_) {
      try {
        return await openFiles();
      } catch (_) {
        final file = await _openDocumentFileWithFallback(types);
        return file == null ? const <XFile>[] : <XFile>[file];
      }
    }
  }

  Future<XFile?> _openDocumentFileWithFallback(List<XTypeGroup> types) async {
    try {
      return await openFile(acceptedTypeGroups: types);
    } catch (_) {
      // iOS 某些系统版本在带类型过滤时不会弹起选择器，降级后再尝试一次。
      return openFile();
    }
  }

  Future<void> _deleteDoc(NativeKbDocument doc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除文档'),
        content: Text('确定删除「${doc.title}」？将从知识库中移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final previousSummary = _summary;
    final previousPage = List<NativeKbDocument>.from(_pageDocs);
    final previousTotal = _listTotal;
    setState(() {
      _pageDocs.removeWhere((d) => d.id == doc.id);
      if (_listTotal > 0) _listTotal -= 1;
      if (previousSummary != null) {
        final nextDocs = previousSummary.documents
            .where((d) => d.id != doc.id)
            .toList(growable: false);
        _summary = NativeKbSummary(
          documentCount: nextDocs.length,
          categoryCount: previousSummary.categoryCount,
          unreadCount: previousSummary.unreadCount,
          ready: previousSummary.ready,
          documents: nextDocs,
          folderId: previousSummary.folderId,
          message: previousSummary.message,
        );
      }
    });
    _syncParsePoll(_pageDocs);
    try {
      await _service.deleteDocument(
        doc.novaDocumentId,
        folderId: _summary?.folderId,
        doc: doc,
      );
      KbDocumentCoordinator.instance.notifyChanged();
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (previousSummary != null) _summary = previousSummary;
        _pageDocs
          ..clear()
          ..addAll(previousPage);
        _listTotal = previousTotal;
      });
      _syncParsePoll(previousPage);
      _toast('删除失败：${friendlyErrorText(e)}', error: true);
    }
  }

  bool _isMarkdownDoc(NativeKbDocument doc, String fileName) {
    final ext = doc.fileExtension.trim().toLowerCase();
    if (ext == 'md' || ext == 'markdown') return true;
    final name = fileName.trim().toLowerCase();
    return name.endsWith('.md') || name.endsWith('.markdown');
  }

  static const int _inAppPdfMaxBytes = 8 * 1024 * 1024;

  Future<T?> _withOpenProgress<T>(Future<T> Function() action) async {
    if (!mounted) return null;
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (_) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      ),
    );
    nav.push(route);
    try {
      return await action();
    } finally {
      if (route.isActive) {
        nav.removeRoute(route);
      }
    }
  }

  bool _useSystemAppToOpen(String fileName, int byteLength) {
    final name = fileName.trim().toLowerCase();
    final isPdf = name.endsWith('.pdf') || chatPayloadIsPdf(null, fileName);
    if (isPdf && (isDesktopCommOnly || byteLength > _inAppPdfMaxBytes)) {
      return true;
    }
    if (!isDesktopCommOnly) return false;
    return name.endsWith('.xlsx') ||
        name.endsWith('.xls') ||
        name.endsWith('.docx') ||
        name.endsWith('.doc') ||
        name.endsWith('.pptx') ||
        name.endsWith('.ppt');
  }

  Future<void> _toggleSelectAllDocs() async {
    final current = _pageDocs.map((d) => d.id).toList(growable: false);
    final allSelected =
        current.isNotEmpty && current.every(_selectedDocIds.contains);
    if (allSelected) {
      setState(() => _selectedDocIds.clear());
      return;
    }
    var guard = 0;
    while (mounted && _hasMore && !_loadingMore && guard < 20) {
      guard++;
      await _loadMore();
    }
    if (!mounted) return;
    setState(() {
      _selecting = true;
      _selectedDocIds
        ..clear()
        ..addAll(_pageDocs.map((d) => d.id));
    });
  }

  void _toggleDocSelected(NativeKbDocument doc) {
    setState(() {
      if (_selectedDocIds.contains(doc.id)) {
        _selectedDocIds.remove(doc.id);
      } else {
        _selectedDocIds.add(doc.id);
      }
      if (_selectedDocIds.isEmpty) _selecting = false;
    });
  }

  Future<void> _createFolder() async {
    final name = await showOrgFolderNameDialog(context, title: '新建文件夹');
    if (name == null) return;
    try {
      final folder = await _service.createFolder(name);
      if (!mounted) return;
      setState(() => _folders = [..._folders, folder]);
      _toast('已创建文件夹');
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '创建文件夹失败'), error: true);
    }
  }

  Future<void> _renameFolder(OrgFolderItem folder) async {
    final name = await showOrgFolderNameDialog(
      context,
      title: '重命名文件夹',
      initial: folder.name,
    );
    if (name == null) return;
    try {
      final updated = await _service.renameFolder(folder.id, name);
      if (!mounted) return;
      setState(() {
        _folders = _folders
            .map((e) => e.id == folder.id ? updated : e)
            .toList(growable: false);
      });
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '重命名失败'), error: true);
    }
  }

  Future<void> _deleteFolder(OrgFolderItem folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除文件夹'),
        content: Text('删除「${folder.name}」后，里面的文件会回到未分类，文件本身不会删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteFolder(folder.id);
      if (!mounted) return;
      setState(() {
        _folders = _folders.where((e) => e.id != folder.id).toList();
        if (_folderFilter.folderId == folder.id) {
          _folderFilter = const OrgFolderFilter.uncategorized();
        }
      });
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '删除文件夹失败'), error: true);
    }
  }

  Future<void> _moveSelectedDocs() async {
    final picked = await showOrgFolderPickDialog(context, folders: _folders);
    if (picked == null) return;
    final selected = _pageDocs
        .where((d) => _selectedDocIds.contains(d.id))
        .toList(growable: false);
    try {
      await _service.moveDocuments(
        documentIds: selected.map((d) => d.dunesDocumentId).toList(),
        ragflowDocIds: selected.map((d) => d.ragflowDocId).toList(),
        folderId: picked.id > 0 ? picked.id : null,
      );
      if (!mounted) return;
      setState(() {
        _selecting = false;
        _selectedDocIds.clear();
      });
      _toast('已移入${picked.id > 0 ? picked.name : '未分类'}');
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '移动失败'), error: true);
    }
  }

  Future<void> _openDoc(NativeKbDocument doc) async {
    if (_selecting) {
      _toggleDocSelected(doc);
      return;
    }
    final share = KbChatDocShare.fromDocument(doc);
    final openId = share.openDocId;
    if (openId.isEmpty) {
      _toast('文档无效，无法打开', error: true);
      return;
    }
    final displayName = doc.fileName.trim().isNotEmpty
        ? doc.fileName.trim()
        : (doc.title.trim().isNotEmpty ? doc.title.trim() : '文档');

    // Markdown 仍走知识库内预览页（可读性更好）。
    if (_isMarkdownDoc(doc, displayName)) {
      _persistListSnapshot();
      widget.onOpenDoc(doc);
      return;
    }

    try {
      final downloaded = await _withOpenProgress(
        () => _service.downloadDocumentBytes(docId: openId, hint: doc),
      );
      if (downloaded == null || !mounted) return;
      final fileName = downloaded.fileName.trim().isNotEmpty
          ? downloaded.fileName.trim()
          : displayName;
      final localPath = await file_dl.saveBytesAsCachedFile(
        downloaded.bytes,
        'kb-home-$openId',
        fileName,
      );
      if (!mounted) return;
      if (localPath == null || localPath.isEmpty) {
        _toast('保存文件失败', error: true);
        return;
      }

      final isPdf = chatPayloadIsPdf(null, fileName);
      if (_useSystemAppToOpen(fileName, downloaded.bytes.length)) {
        await file_dl.openLocalFile(localPath);
        if (!mounted) return;
        _toast(
          isPdf && downloaded.bytes.length > _inAppPdfMaxBytes
              ? '文件较大，已用系统应用打开'
              : '已用系统应用打开',
        );
        return;
      }

      if (isPdf) {
        try {
          await showChatPdfPreview(
            context: context,
            service: _chatService,
            payload: <String, dynamic>{
              'fileName': fileName,
              'mimeType': 'application/pdf',
              'size': downloaded.bytes.length,
              'objectKey': 'kb-home-$openId',
            },
            fileName: fileName,
            initialBytes: downloaded.bytes,
            saveToKbSession: widget.session,
            saveToDriveSession: widget.session,
          );
          return;
        } catch (_) {
          await file_dl.openLocalFile(localPath);
          if (mounted) _toast('应用内预览失败，已用系统应用打开');
          return;
        }
      }

      await showChatFilePreview(
        context: context,
        service: _chatService,
        payload: <String, dynamic>{
          'fileName': fileName,
          'mimeType': lookupMimeType(fileName) ?? 'application/octet-stream',
          'size': downloaded.bytes.length,
          'objectKey': 'kb-home-$openId',
        },
        fileName: fileName,
        initialLocalPath: localPath,
        saveToKbSession: widget.session,
        saveToDriveSession: widget.session,
      );
    } catch (e, st) {
      debugPrint('[KB] openDoc failed: $e\n$st');
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _toast(friendlyErrorText(e, fallback: '打开失败，请稍后重试'), error: true);
      });
    }
  }

  Future<void> _forwardDoc(NativeKbDocument doc) async {
    if (_forwardingDocId != null || _savingDriveDocId != null) return;
    final share = KbChatDocShare.fromDocument(doc);
    if (share.openDocId.isEmpty) {
      _toast('文档无效，暂无法转发', error: true);
      return;
    }
    final conversationId = await showConversationPickerSheet(
      context: context,
      service: _chatService,
      title: '转发至',
    );
    if (conversationId == null || conversationId <= 0 || !mounted) return;

    setState(() => _forwardingDocId = doc.id);
    try {
      final downloaded = await _service.downloadDocumentBytes(
        docId: share.openDocId,
        hint: doc,
      );
      final fileName = downloaded.fileName.trim().isNotEmpty
          ? downloaded.fileName.trim()
          : (doc.fileName.trim().isNotEmpty
                ? doc.fileName.trim()
                : share.title);
      final mimeType =
          lookupMimeType(fileName) ??
          lookupMimeType('file.${doc.fileExtension}') ??
          'application/octet-stream';
      await _chatService.sendFile(
        conversationId: conversationId,
        bytes: downloaded.bytes,
        fileName: fileName,
        mimeType: mimeType,
        extraPayload: share.toMessagePayload(),
      );
      if (!mounted) return;
      _toast('已转发到会话');
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '转发失败，请稍后重试'), error: true);
    } finally {
      if (mounted) setState(() => _forwardingDocId = null);
    }
  }

  Future<void> _saveDocToDrive(NativeKbDocument doc) async {
    if (_savingDriveDocId != null || _forwardingDocId != null) return;
    final share = KbChatDocShare.fromDocument(doc);
    if (share.openDocId.isEmpty) {
      _toast('文档无效，暂无法存入微盘', error: true);
      return;
    }
    setState(() => _savingDriveDocId = doc.id);
    try {
      final downloaded = await _service.downloadDocumentBytes(
        docId: share.openDocId,
        hint: doc,
      );
      if (!mounted) return;
      final fileName = downloaded.fileName.trim().isNotEmpty
          ? downloaded.fileName.trim()
          : (doc.fileName.trim().isNotEmpty
                ? doc.fileName.trim()
                : share.title);
      final mimeType =
          lookupMimeType(fileName) ??
          lookupMimeType('file.${doc.fileExtension}') ??
          'application/octet-stream';
      final sourceKey = _driveSourceKeyForDoc(doc);
      final ok = await saveBytesToDrive(
        context: context,
        session: widget.session,
        bytes: downloaded.bytes,
        fileName: fileName,
        mimeType: mimeType,
        sourceKey: sourceKey,
      );
      if (ok && sourceKey.isNotEmpty && mounted) {
        setState(() => _driveSavedDocKeys.add(sourceKey));
      }
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorText(e, fallback: '存入微盘失败，请稍后重试'), error: true);
    } finally {
      if (mounted) setState(() => _savingDriveDocId = null);
    }
  }

  void _toast(String msg, {bool error = false}) {
    if (!mounted) return;
    showDunesToast(
      context,
      msg,
      kind: error || dunesToastLooksLikeError(msg)
          ? DunesToastKind.error
          : DunesToastKind.normal,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ColoredBox(
            color: DunesColors.resolve(
              context,
              DunesColors.bgApp,
              role: DunesColorRole.surface,
            ),
            child: SafeArea(
              child: _loading
                  ? const DunesListSkeleton()
                  : _error != null
                  ? _buildError()
                  : RefreshIndicator(
                      onRefresh: () => _load(silent: true),
                      child: ListView(
                        controller: _scroll,
                        padding: EdgeInsets.zero,
                        children: [
                          _buildHero(),
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1080),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  14,
                                  16,
                                  24,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildUploadPanel(),
                                    const SizedBox(height: 16),
                                    _buildDocsToolbar(),
                                    const SizedBox(height: 10),
                                    OrgFolderBar(
                                      folders: _folders,
                                      selected: _folderFilter,
                                      onSelected: (filter) {
                                        if (_folderFilter.cacheKey ==
                                            filter.cacheKey) {
                                          return;
                                        }
                                        setState(() {
                                          _folderFilter = filter;
                                          _selecting = false;
                                          _selectedDocIds.clear();
                                        });
                                        unawaited(_load(silent: true));
                                      },
                                      onCreate: () =>
                                          unawaited(_createFolder()),
                                      onRename: (folder) =>
                                          unawaited(_renameFolder(folder)),
                                      onDelete: (folder) =>
                                          unawaited(_deleteFolder(folder)),
                                    ),
                                    const SizedBox(height: 10),
                                    _buildDocList(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
        if (_selecting)
          OrgFolderSelectBar(
            count: _selectedDocIds.length,
            total: _pageDocs.length,
            onCancel: () => setState(() {
              _selecting = false;
              _selectedDocIds.clear();
            }),
            onMove: () => unawaited(_moveSelectedDocs()),
            onToggleSelectAll: () => unawaited(_toggleSelectAllDocs()),
          ),
      ],
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('知识库加载失败', style: TextStyle(fontSize: 15)),
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildHero() {
    final s = _summary;
    final ready = s?.ready ?? false;
    final accent = DunesColors.resolve(context, _kbAccent);
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final ink = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final unread = s?.unreadCount ?? 0;

    final wide = MediaQuery.sizeOf(context).width >= 640;
    final leftBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '返回',
          onPressed: widget.onBack,
          icon: Icon(Icons.chevron_left_rounded, size: 22, color: ink),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        const SizedBox(width: 4),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: 0.92),
                const Color(0xFF5B3FB0),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.menu_book_rounded,
            size: 17,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '知识库',
                    style: TextStyle(
                      color: ink,
                      fontSize: 16,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _heroStat('$_displayDocumentCount 文档'),
                  const SizedBox(width: 6),
                  _heroStat('${s?.categoryCount ?? 0} 分类'),
                  if (unread > 0) ...[
                    const SizedBox(width: 6),
                    _heroStat('$unread 未读', highlight: true),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '公司制度、流程与项目文档，上传即自动解析索引',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ],
          ),
        ),
      ],
    );
    final rightActions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TurtleAskButton(
            label: 'Turtle 研读',
            tooltip: '结合当前知识库目录交给 Turtle 深度检索、跨文档对比或沉淀新文档',
            onTap: () {
              const scopeHint = '当前知识库';
              TurtleBridge.instance.ask(
                context,
                TurtleContextRequest(
                  source: 'kb',
                  title: '知识库研读 · $scopeHint',
                  prompt:
                      '【沙丘知识库上下文】\n当前范围：$scopeHint（共 $_displayDocumentCount 篇文档）\n\n请准备基于沙丘知识库（优先调用 dunes_kb_retrieve / dunes_kb_search_documents / dunes_kb_read_document）帮我做深度检索、跨文档对比或制度条款核查；如有新产出的分析结论，可调用 dunes_kb_save_document_draft 沉淀回知识库。\n\n请先问我想查什么主题，或直接告诉我这个目录下最核心的文档清单。',
                ),
              );
            },
          ),
        ),
        Tooltip(
          message: _syncStatus.isEmpty
              ? '手动同步知识库索引'
              : _syncStatus.replaceAll('RAGFlow', '知识库'),
          child: SizedBox(
            height: 34,
            child: OutlinedButton.icon(
              onPressed: _syncing ? null : _sync,
              style: OutlinedButton.styleFrom(
                foregroundColor: ink,
                side: BorderSide(color: border, width: 0.9),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              icon: _syncing
                  ? SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(Icons.sync_rounded, size: 15, color: muted),
              label: Text(
                _syncing ? '同步中' : '同步',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 34,
          child: FilledButton.icon(
            onPressed: ready && !_uploading ? _pickAndUpload : null,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            icon: const Icon(Icons.upload_rounded, size: 15),
            label: const Text(
              '上传文档',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border, width: 0.8)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 16, 11),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: leftBlock),
                        const SizedBox(width: 16),
                        rightActions,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leftBlock,
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: rightActions,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroStat(String label, {bool highlight = false}) {
    final accent = DunesColors.resolve(context, _kbAccent);
    final muted = DunesColors.resolve(context, DunesColors.text2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: 0.12)
            : DunesColors.resolve(
                context,
                DunesColors.bgApp,
                role: DunesColorRole.surface,
              ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: highlight ? accent : muted,
        ),
      ),
    );
  }

  Widget _buildDocsToolbar() {
    final accent = DunesColors.resolve(context, _kbAccent);
    final ink = DunesColors.resolve(context, DunesColors.text);
    final wide = MediaQuery.sizeOf(context).width >= 680;
    final titleRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '我的文档',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$_listTotal',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ),
      ],
    );
    final multiBtn = _pageDocs.isEmpty
        ? null
        : OrgFolderMultiSelectButton(
            selecting: _selecting,
            onPressed: () {
              setState(() {
                if (_selecting) {
                  _selecting = false;
                  _selectedDocIds.clear();
                } else {
                  _selecting = true;
                }
              });
            },
          );

    if (wide) {
      return Row(
        children: [
          titleRow,
          const Spacer(),
          SizedBox(width: 300, child: _buildDocumentSearch()),
          if (multiBtn != null) ...[
            const SizedBox(width: 10),
            multiBtn,
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            titleRow,
            const Spacer(),
            if (multiBtn != null) multiBtn,
          ],
        ),
        const SizedBox(height: 10),
        _buildDocumentSearch(),
      ],
    );
  }

  Widget _buildUploadPanel() {
    final ready = _summary?.ready ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_supportsDesktopDrop)
          DropTarget(
            enable: ready && !_uploading,
            onDragEntered: (_) {
              if (!_dragging) setState(() => _dragging = true);
            },
            onDragExited: (_) {
              if (_dragging) setState(() => _dragging = false);
            },
            onDragDone: (d) => unawaited(_onDesktopDrop(d)),
            child: _buildUploadZone(ready),
          )
        else
          _buildUploadZone(ready),
        if (_uploading) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 3,
              value: KbUploadCoordinator.instance.progress,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            _uploadProgress ?? '正在上传并解析…',
            style: TextStyle(
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildUploadZone(bool ready) {
    final highlight = _dragging && ready && !_uploading;
    final accent = DunesColors.resolve(context, _kbAccent);
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    return InkWell(
      onTap: ready && !_uploading ? _pickAndUpload : null,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        decoration: BoxDecoration(
          color: highlight ? accent.withValues(alpha: 0.08) : surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: highlight ? accent : border,
            width: highlight ? 1.4 : 0.9,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: ready
                    ? accent.withValues(alpha: 0.1)
                    : DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.surface,
                      ),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.cloud_upload_outlined,
                color: ready
                    ? accent
                    : DunesColors.resolve(context, DunesColors.text3),
                size: 18,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _supportsDesktopDrop
                          ? (highlight
                                ? '松开以上传文件（一次最多 $_maxKbUploadBatch 个）'
                                : '拖拽文件到此处，或点击上传')
                          : '点击上传文档 / 图片 / 语音',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: highlight
                            ? accent
                            : DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                    TextSpan(
                      text: ready
                          ? '  ·  支持 $kChatKbUploadSupportLabel'
                          : '  ·  知识库初始化中，请稍后重试',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  int get _displayDocumentCount {
    final fromSummary = _summary?.documentCount ?? 0;
    if (_search.text.trim().isNotEmpty) return _listTotal;
    return fromSummary > _listTotal ? fromSummary : _listTotal;
  }

  Widget _buildDocList() {
    final docs = _pageDocs;
    if (docs.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              DunesColors.border,
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 16,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                _search.text.trim().isEmpty ? '暂无文档，请先上传' : '未找到匹配的文档',
                style: TextStyle(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (final doc in docs)
          Material(
            color: DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                if (_selecting || desktopMultiSelectModifierHeld()) {
                  if (!_selecting) {
                    setState(() => _selecting = true);
                  }
                  _toggleDocSelected(doc);
                  return;
                }
                unawaited(_openDoc(doc));
              },
              onSecondaryTap: () {
                setState(() {
                  _selecting = true;
                  _selectedDocIds.add(doc.id);
                });
              },
              onLongPress: () {
                setState(() {
                  _selecting = true;
                  _selectedDocIds.add(doc.id);
                });
              },
              child: Builder(
                builder: (context) {
                  final selected = _selectedDocIds.contains(doc.id);
                  final accent = DunesColors.resolve(context, _kbAccent);
                  final fStyle = kbFileTypeStyle(context, doc.fileExtension);
                  final statusText = doc.statusLabel;
                  final statusColor = statusText.contains('失败')
                      ? DunesColors.resolve(context, DunesColors.coral)
                      : (statusText.contains('解析中') ||
                                statusText.contains('处理中') ||
                                statusText.contains('排队')
                            ? const Color(0xFFD97706)
                            : const Color(0xFF059669));
                  return AnimatedContainer(
                    key: ValueKey(doc.id),
                    duration: const Duration(milliseconds: 140),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? accent.withValues(alpha: 0.06)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? accent.withValues(alpha: 0.45)
                            : DunesColors.resolve(
                                context,
                                DunesColors.border,
                                role: DunesColorRole.border,
                              ),
                        width: selected ? 1.2 : 0.9,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (_selecting) ...[
                          Icon(
                            selected
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: selected
                                ? accent
                                : DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                            size: 21,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: fStyle.bg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(fStyle.icon, size: 19, color: fStyle.fg),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                doc.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: fStyle.bg,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      (doc.fileExtension.isEmpty
                                              ? 'DOC'
                                              : doc.fileExtension)
                                          .toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: fStyle.fg,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 5,
                                          height: 5,
                                          decoration: BoxDecoration(
                                            color: statusColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          statusText,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: statusColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: OrgFolderBadge(
                                      label: orgFolderDisplayName(
                                        doc.folderId,
                                        _folders,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Builder(
                          builder: (context) {
                            final driveKey = _driveSourceKeyForDoc(doc);
                            final driveSaved =
                                driveKey.isNotEmpty &&
                                _driveSavedDocKeys.contains(driveKey);
                            return Tooltip(
                              message: driveSaved ? '再次存入微盘' : '存入微盘',
                              child: Material(
                                color: DunesColors.resolveNullable(
                                  context,
                                  _driveBlueSoft,
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap:
                                      _savingDriveDocId == doc.id ||
                                          _forwardingDocId != null
                                      ? null
                                      : () => unawaited(_saveDocToDrive(doc)),
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: _savingDriveDocId == doc.id
                                        ? const Padding(
                                            padding: EdgeInsets.all(7),
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: _driveBlue,
                                            ),
                                          )
                                        : Icon(
                                            driveSaved
                                                ? Icons.folder_copy_outlined
                                                : Icons.folder_shared_outlined,
                                            size: 15,
                                            color: DunesColors.resolveNullable(
                                              context,
                                              _driveBlue,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '转发给同事',
                          child: Material(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.brandPurpleSoft,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              onTap:
                                  _forwardingDocId == doc.id ||
                                      _savingDriveDocId != null
                                  ? null
                                  : () => unawaited(_forwardDoc(doc)),
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 30,
                                height: 30,
                                child: _forwardingDocId == doc.id
                                    ? Padding(
                                        padding: const EdgeInsets.all(7),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.brandPurple,
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        Icons.ios_share_rounded,
                                        size: 15,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.brandPurple,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: '删除文档',
                          child: Material(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.coralSoft,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              onTap: () => _deleteDoc(doc),
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 30,
                                height: 30,
                                child: Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.coral,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        if (_loadingMore) ...[
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ] else if (_hasMore && _pageDocs.length >= _pageSize) ...[
          const SizedBox(height: 8),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              '下滑加载更多',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _onKeywordChanged(String value) {
    _searchDebounce?.cancel();
    final keyword = value.trim();
    setState(() => _searching = keyword.isNotEmpty);
    _searchDebounce = Timer(const Duration(milliseconds: 320), () {
      unawaited(_load(silent: true));
    });
  }

  Widget _buildDocumentSearch() {
    final accent = DunesColors.resolve(context, _kbAccent);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final muted = DunesColors.resolve(context, DunesColors.text3);
    return SizedBox(
      height: 36,
      child: TextField(
        controller: _search,
        onChanged: _onKeywordChanged,
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜索文档名称、文件类型…',
          hintStyle: TextStyle(fontSize: 12.5, color: muted),
          prefixIcon: Icon(Icons.search_rounded, size: 17, color: muted),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 36,
          ),
          suffixIcon: _searching
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  ),
                )
              : _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清除搜索',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(Icons.close_rounded, size: 16, color: muted),
                  onPressed: () {
                    _search.clear();
                    _onKeywordChanged('');
                  },
                ),
          filled: true,
          fillColor: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border, width: 0.9),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border, width: 0.9),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: accent, width: 1.2),
          ),
        ),
      ),
    );
  }
}

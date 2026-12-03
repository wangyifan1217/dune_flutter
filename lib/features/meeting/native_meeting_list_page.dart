import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../../core/widgets/org_folder_bar.dart';
import '../auth/auth_session.dart';
import '../tasks/task_link_api.dart';
import 'meeting_direction_summary.dart';
import 'meeting_list_cache.dart';
import 'meeting_upload_coordinator.dart';
import 'meeting_upload_storage.dart';
import 'native_meeting_models.dart';
import 'native_meeting_service.dart';

import '../shell/dunes_toast.dart';

enum _MeetingStatusFilter { all, needsFollowup, generated, processing }

enum _MeetingCardMenuAction { retryUpload, delete }

class NativeMeetingListPage extends StatefulWidget {
  const NativeMeetingListPage({
    super.key,
    required this.session,
    required this.onBack,
    required this.onOpenDetail,
    this.onCreate,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final VoidCallback? onCreate;
  final ValueChanged<int> onOpenDetail;

  @override
  State<NativeMeetingListPage> createState() => _NativeMeetingListPageState();
}

class _NativeMeetingListPageState extends State<NativeMeetingListPage> {
  late final NativeMeetingService _service = NativeMeetingService(
    session: widget.session,
  );
  late final TaskLinkApi _taskLinkApi = TaskLinkApi(widget.session);
  Map<int, MeetingFollowupBadge> _followupBadges = const {};
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _search = TextEditingController();
  List<NativeMeetingSummary> _rows = const [];
  bool _loading = true;
  bool _searching = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  int _totalCount = 0;
  static const int _pageSize = 20;
  String? _error;
  List<OrgFolderItem> _folders = const [];
  OrgFolderFilter _folderFilter = const OrgFolderFilter.all();
  _MeetingStatusFilter _statusFilter = _MeetingStatusFilter.all;
  bool _selecting = false;
  final Set<int> _selectedMeetingIds = <int>{};
  Timer? _scrollRestoreRetry;
  Timer? _searchDebounce;
  final Set<int> _seenLocalJobIds = <int>{};

  /// 新建等已 invalidate 时，dispose 勿再 put 旧快照把缓存「复活」。
  bool _suppressPersistOnDispose = false;

  @override
  void initState() {
    super.initState();
    MeetingUploadCoordinator.instance.attach(widget.session);
    MeetingUploadCoordinator.instance.addListener(_onUploadUpdate);
    unawaited(MeetingUploadCoordinator.instance.resumePending());
    _scrollController.addListener(_onScroll);
    final cached = MeetingListCache.instance.peek(widget.session.userId);
    if (cached != null) {
      _folderFilter = cached.folderFilter;
      _folders = cached.folders;
      if (cached.keyword.isNotEmpty) {
        _search.text = cached.keyword;
      }
      if (!MeetingListCache.instance.isStale && cached.rows.isNotEmpty) {
        _rows = cached.rows;
        _page = cached.page;
        _hasMore = cached.hasMore;
        _totalCount = cached.totalCount > 0
            ? cached.totalCount
            : cached.rows.length;
        _loading = false;
        _scheduleScrollRestore();
        _scheduleLoadMoreIfShort();
        unawaited(_refreshFolders());
        unawaited(_refreshFollowupBadges(cached.rows));
      } else {
        unawaited(_load(reset: true));
      }
    } else {
      unawaited(_load(reset: true));
    }
  }

  @override
  void dispose() {
    if (!_suppressPersistOnDispose) {
      _persistScrollNow();
      _persistListSnapshot();
    }
    _scrollRestoreRetry?.cancel();
    _searchDebounce?.cancel();
    MeetingUploadCoordinator.instance.removeListener(_onUploadUpdate);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onUploadUpdate() {
    final now = MeetingUploadCoordinator.instance.jobs
        .where((job) => job.meetingId < 0)
        .map((job) => job.meetingId)
        .toSet();
    final promoted = _seenLocalJobIds.difference(now);
    _seenLocalJobIds
      ..clear()
      ..addAll(now);
    if (!mounted) return;
    setState(() {});
    if (promoted.isNotEmpty) {
      unawaited(_load(reset: true, silent: true));
    }
  }

  void _persistScrollNow() {
    if (!_scrollController.hasClients) return;
    MeetingListCache.instance.saveScrollOffset(
      userId: widget.session.userId,
      offset: _scrollController.offset,
    );
  }

  void _persistListSnapshot() {
    MeetingListCache.instance.put(
      userId: widget.session.userId,
      rows: _rows,
      page: _page,
      hasMore: _hasMore,
      totalCount: _totalCount,
      keyword: _search.text,
      folderFilter: _folderFilter,
      folders: _folders,
    );
  }

  void _scheduleScrollRestore() {
    _scrollRestoreRetry?.cancel();
    void attempt() {
      if (!mounted) return;
      _applySavedScroll();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
    // 覆盖「返回后布局完成」竞态，连续多帧回写偏移。
    _scrollRestoreRetry = Timer.periodic(const Duration(milliseconds: 48), (t) {
      if (!mounted || t.tick > 12) {
        t.cancel();
        return;
      }
      attempt();
    });
  }

  void _applySavedScroll() {
    if (!mounted) return;
    final target = MeetingListCache.instance.peekScrollOffset(
      widget.session.userId,
    );
    if (target <= 0 || !_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final next = target.clamp(0.0, max);
    if ((_scrollController.offset - next).abs() < 0.5) return;
    _scrollController.jumpTo(next);
  }

  void _openDetail(int meetingId) {
    _persistScrollNow();
    _persistListSnapshot();
    widget.onOpenDetail(meetingId);
  }

  void _onCreatePressed() {
    // 新建后列表应重新拉取；suppress 防止 dispose 把旧快照写回。
    _suppressPersistOnDispose = true;
    MeetingListCache.instance.invalidate();
    widget.onCreate?.call();
  }

  void _onScroll() {
    _persistScrollNow();
    if (!_scrollController.hasClients ||
        _loading ||
        _searching ||
        _loadingMore ||
        !_hasMore) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 220) {
      unawaited(_loadMore());
    }
  }

  void _scheduleLoadMoreIfShort({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hasMore || _loadingMore || _loading || _searching) {
        return;
      }
      if (!_scrollController.hasClients) {
        if (attempt < 8) _scheduleLoadMoreIfShort(attempt: attempt + 1);
        return;
      }
      if (_scrollController.position.maxScrollExtent <= 80) {
        unawaited(_loadMore());
      }
    });
  }

  Future<void> _refreshFolders({bool updateState = true}) async {
    try {
      final folders = await _service.listFolders();
      if (!mounted) return;
      if (updateState) {
        setState(() => _folders = folders);
      } else {
        _folders = folders;
      }
    } catch (_) {}
  }

  void _onKeywordChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 320), () {
      if (mounted) unawaited(_load(reset: true, silent: true));
    });
  }

  Future<void> _load({required bool reset, bool silent = false}) async {
    final keyword = _search.text.trim();
    if (reset) {
      setState(() {
        if (!silent && _rows.isEmpty) {
          _loading = true;
        } else {
          _searching = true;
        }
        _error = null;
      });
    }
    try {
      final result = await _service.fetchListPage(
        page: 0,
        size: _pageSize,
        keyword: keyword,
        folderId: _folderFilter.queryValue,
      );
      await _refreshFolders(updateState: false);
      if (!mounted) return;
      if (keyword != _search.text.trim()) return;
      final rows = result.items;
      setState(() {
        _rows = rows;
        _page = 0;
        _totalCount = result.totalCount < rows.length
            ? rows.length
            : result.totalCount;
        _hasMore = _rows.length < _totalCount;
      });
      _persistListSnapshot();
      _scheduleLoadMoreIfShort();
      unawaited(_refreshFollowupBadges(rows));
    } catch (e) {
      if (!mounted) return;
      if (keyword != _search.text.trim()) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted && keyword == _search.text.trim()) {
        setState(() {
          _loading = false;
          _searching = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _searching || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final result = await _service.fetchListPage(
        page: nextPage,
        size: _pageSize,
        keyword: _search.text.trim(),
        folderId: _folderFilter.queryValue,
      );
      if (!mounted) return;
      final existing = _rows.map((e) => e.meetingId).toSet();
      final appended = result.items
          .where((e) => !existing.contains(e.meetingId))
          .toList(growable: false);
      setState(() {
        _rows = <NativeMeetingSummary>[..._rows, ...appended];
        _page = nextPage;
        if (result.totalCount > _totalCount) {
          _totalCount = result.totalCount;
        } else if (_totalCount < _rows.length) {
          _totalCount = _rows.length;
        }
        _hasMore =
            appended.isNotEmpty &&
            result.items.length >= _pageSize &&
            _rows.length < _totalCount;
      });
      _persistListSnapshot();
      _scheduleLoadMoreIfShort();
      unawaited(_refreshFollowupBadges(appended, merge: true));
    } catch (_) {
      // Keep silent on auto load more to avoid frequent interruptions.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _deleteMeeting(NativeMeetingSummary row) async {
    if (row.meetingId < 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('删除本机录音'),
          content: Text(
            '「${row.title.isEmpty ? '未命名会议' : row.title}」还没上传。删除后本机录音无法恢复。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: DunesColors.resolve(
                  ctx,
                  DunesColors.coral,
                  role: DunesColorRole.surface,
                ),
              ),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await MeetingUploadCoordinator.instance.discardOfflineDraft(
        row.meetingId,
      );
      if (mounted) setState(() {});
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除会议纪要'),
        content: Text(
          '确定删除「${row.title.isEmpty ? '未命名会议' : row.title}」吗？此操作不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.resolve(
                ctx,
                DunesColors.coral,
                role: DunesColorRole.surface,
              ),
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.deleteMeeting(row.meetingId);
      if (!mounted) return;
      setState(
        () => _rows = _rows.where((e) => e.meetingId != row.meetingId).toList(),
      );
      _persistListSnapshot();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '删除失败，请稍后重试'));
    }
  }

  Future<void> _createFolder() async {
    final name = await showOrgFolderNameDialog(context, title: '新建文件夹');
    if (name == null) return;
    try {
      final folder = await _service.createFolder(name);
      if (!mounted) return;
      setState(() => _folders = [..._folders, folder]);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '创建文件夹失败'));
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
      showDunesToast(context, friendlyErrorText(e, fallback: '重命名失败'));
    }
  }

  Future<void> _deleteFolder(OrgFolderItem folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除文件夹'),
        content: Text('删除「${folder.name}」后，里面的会议会回到未分类，会议本身不会删除。'),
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
      await _load(reset: true, silent: true);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '删除文件夹失败'));
    }
  }

  Future<void> _moveSelectedMeetings() async {
    final picked = await showOrgFolderPickDialog(context, folders: _folders);
    if (picked == null) return;
    try {
      await _service.moveMeetings(
        meetingIds: _selectedMeetingIds.toList(),
        folderId: picked.id > 0 ? picked.id : null,
      );
      if (!mounted) return;
      setState(() {
        _selecting = false;
        _selectedMeetingIds.clear();
      });
      await _load(reset: true, silent: true);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '移动失败'));
    }
  }

  List<int> get _selectableMeetingIds => _filteredRows
      .where((e) => e.meetingId > 0)
      .map((e) => e.meetingId)
      .toList(growable: false);

  bool _isRowProcessing(NativeMeetingSummary row) {
    final uploadJob = MeetingUploadCoordinator.instance.jobForMeeting(
      row.meetingId,
    );
    if (uploadJob != null &&
        (uploadJob.phase == MeetingUploadPhase.uploading ||
            uploadJob.phase == MeetingUploadPhase.attaching ||
            (uploadJob.phase == MeetingUploadPhase.pending &&
                row.meetingId > 0))) {
      return true;
    }
    final s = row.status.toUpperCase();
    return s == 'TRANSCRIBING' || s == 'GENERATING';
  }

  int get _processingCount =>
      _visibleRows.where(_isRowProcessing).length;

  Future<void> _refreshFollowupBadges(
    List<NativeMeetingSummary> rows, {
    bool merge = false,
  }) async {
    final ids = rows
        .where(
          (r) =>
              r.meetingId > 0 &&
              r.status.toUpperCase() == 'GENERATED' &&
              (r.organizerUserId == null ||
                  r.organizerUserId == widget.session.userId),
        )
        .map((r) => r.meetingId)
        .toList(growable: false);
    if (ids.isEmpty) return;
    try {
      final fetched = await _taskLinkApi.fetchMeetingsFollowupStatus(ids);
      if (!mounted || fetched.isEmpty) return;
      setState(() {
        _followupBadges = merge
            ? <int, MeetingFollowupBadge>{..._followupBadges, ...fetched}
            : fetched;
      });
    } catch (_) {}
  }

  ({int pendingSuggestions, int unconfirmedDirs, int totalDirs, bool hasData})
  _followupStateOf(NativeMeetingSummary row) {
    final badge = _followupBadges[row.meetingId];
    final dirCount = parseMeetingDirectionSummary(row.summary ?? '').length;
    final pendingSuggestions = badge?.pendingSuggestions ?? 0;
    final confirmed = badge?.confirmedDirections ?? 0;
    final unconfirmedDirs = dirCount > 0
        ? (dirCount - confirmed).clamp(0, dirCount)
        : (badge?.pendingDirections ?? 0);
    return (
      pendingSuggestions: pendingSuggestions,
      unconfirmedDirs: unconfirmedDirs,
      totalDirs: dirCount,
      hasData: badge != null || dirCount > 0,
    );
  }

  bool _rowNeedsFollowup(NativeMeetingSummary row) {
    if (row.meetingId <= 0 || row.status.toUpperCase() != 'GENERATED') {
      return false;
    }
    final state = _followupStateOf(row);
    return state.pendingSuggestions > 0 || state.unconfirmedDirs > 0;
  }

  List<NativeMeetingSummary> get _filteredRows {
    final all = _visibleRows;
    return switch (_statusFilter) {
      _MeetingStatusFilter.all => all,
      _MeetingStatusFilter.needsFollowup =>
        all.where(_rowNeedsFollowup).toList(growable: false),
      _MeetingStatusFilter.generated =>
        all
            .where(
              (row) =>
                  !_isRowProcessing(row) &&
                  row.status.toUpperCase() == 'GENERATED',
            )
            .toList(growable: false),
      _MeetingStatusFilter.processing =>
        all.where(_isRowProcessing).toList(growable: false),
    };
  }

  String _summaryPreview(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final cleaned = raw
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*[-*+•]\s+', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*>\s*', multiLine: true), '')
        .replaceAll(RegExp(r'[*_`~]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length <= 140) return cleaned;
    return '${cleaned.substring(0, 140)}…';
  }

  Future<void> _toggleSelectAllMeetings() async {
    final current = _selectableMeetingIds;
    final allSelected =
        current.isNotEmpty && current.every(_selectedMeetingIds.contains);
    if (allSelected) {
      setState(() => _selectedMeetingIds.clear());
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
      _selectedMeetingIds
        ..clear()
        ..addAll(_selectableMeetingIds);
    });
  }

  void _toggleMeetingSelected(int meetingId) {
    if (meetingId <= 0) return;
    setState(() {
      if (_selectedMeetingIds.contains(meetingId)) {
        _selectedMeetingIds.remove(meetingId);
      } else {
        _selectedMeetingIds.add(meetingId);
      }
      if (_selectedMeetingIds.isEmpty) _selecting = false;
    });
  }

  String _statusLabel(String status) {
    return switch (status.toUpperCase()) {
      'GENERATED' => '已生成',
      'TRANSCRIBING' => '转写中',
      'GENERATING' => '生成中',
      'FAILED' => '失败',
      'DRAFT' => '草稿',
      _ => status.isEmpty ? '未知' : status,
    };
  }

  List<NativeMeetingSummary> get _visibleRows {
    final locals = _folderFilter.isAll
        ? _localDraftRows()
        : const <NativeMeetingSummary>[];
    if (locals.isEmpty) return _rows;
    final localIds = locals.map((row) => row.meetingId).toSet();
    return <NativeMeetingSummary>[
      ...locals,
      ..._rows.where((row) => !localIds.contains(row.meetingId)),
    ];
  }

  List<NativeMeetingSummary> _localDraftRows() {
    final keyword = _search.text.trim();
    final userId = widget.session.userId;
    final rows = <NativeMeetingSummary>[];
    for (final job in MeetingUploadCoordinator.instance.jobs) {
      if (job.meetingId >= 0) continue;
      if (job.userId > 0 && userId > 0 && job.userId != userId) continue;
      if (keyword.isNotEmpty && !job.title.contains(keyword)) continue;
      final created = DateTime.fromMillisecondsSinceEpoch(job.createdAtMs);
      rows.add(
        NativeMeetingSummary(
          meetingId: job.meetingId,
          title: job.title,
          meetingDate: job.meetingDate,
          createdAt: created.toIso8601String(),
          updatedAt: created.toIso8601String(),
          status: 'DRAFT',
          asrProgress: 0,
        ),
      );
    }
    return rows;
  }

  Future<void> _openLocalDraft(NativeMeetingSummary row) async {
    final retry = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(row.title.isEmpty ? '未命名会议' : row.title),
        content: const Text('录音已保存在本机。联网后会自动上传，也可以现在重试。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('立即重试'),
          ),
        ],
      ),
    );
    if (retry != true || !mounted) return;
    await MeetingUploadCoordinator.instance.retry(row.meetingId);
  }

  Widget _buildSearchField() {
    final borderColor = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final focusColor = DunesColors.resolve(
      context,
      DunesColors.brandPurple,
      role: DunesColorRole.border,
    );
    return SizedBox(
      height: 42,
      child: TextField(
        controller: _search,
        onChanged: _onKeywordChanged,
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        style: DunesTypography.sans(
          fontSize: 13.5,
          color: DunesColors.resolve(context, DunesColors.text),
          context: context,
        ),
        decoration: InputDecoration(
          hintText: '搜索会议标题、摘要、组织人…',
          hintStyle: DunesTypography.sans(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text3),
            context: context,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: 19,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          suffixIcon: _searching
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清除搜索',
                  icon: const Icon(Icons.close_rounded, size: 17),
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
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: focusColor, width: 1.2),
          ),
        ),
      ),
    );
  }

  String _uploadStatusLabel(MeetingUploadJob job) {
    return switch (job.phase) {
      MeetingUploadPhase.pending =>
        job.meetingId < 0
            ? '已保存在本机'
            : job.error != null && job.error!.isNotEmpty
            ? '上传重试中'
            : '准备上传中',
      MeetingUploadPhase.uploading =>
        job.uploadProgressPercent <= 0
            ? '正在准备上传'
            : '录音上传中 ${job.uploadProgressPercent}%',
      MeetingUploadPhase.attaching => '正在保存',
      MeetingUploadPhase.failed => '上传失败',
      MeetingUploadPhase.done => '草稿',
    };
  }

  Color _uploadStatusColor(MeetingUploadJob job) {
    return switch (job.phase) {
      MeetingUploadPhase.failed => DunesColors.resolve(
        context,
        DunesColors.coral,
      ),
      MeetingUploadPhase.attaching => DunesColors.resolve(
        context,
        DunesColors.amber,
      ),
      _ => DunesColors.resolve(context, DunesColors.brandPurple),
    };
  }

  Color _statusColor(String status) {
    return switch (status.toUpperCase()) {
      'GENERATED' => DunesColors.resolve(context, DunesColors.green),
      'TRANSCRIBING' ||
      'GENERATING' => DunesColors.resolve(context, DunesColors.amber),
      'FAILED' => DunesColors.resolve(context, DunesColors.coral),
      _ => DunesColors.resolve(context, DunesColors.text3),
    };
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = widget.onCreate != null;
    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        title: const Text('会议纪要'),
        actions: [
          if (_visibleRows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: OrgFolderMultiSelectButton(
                selecting: _selecting,
                onPressed: () {
                  setState(() {
                    if (_selecting) {
                      _selecting = false;
                      _selectedMeetingIds.clear();
                    } else {
                      _selecting = true;
                    }
                  });
                },
              ),
            ),
          if (canCreate)
            IconButton(
              onPressed: _onCreatePressed,
              icon: const Icon(Icons.add_rounded),
              tooltip: isDesktopCommOnly ? '上传会议纪要' : '新建会议',
            ),
        ],
      ),
      floatingActionButton: canCreate && !_selecting && !isDesktopCommOnly
          ? FloatingActionButton(
              onPressed: _onCreatePressed,
              backgroundColor: DunesColors.resolve(
                context,
                DunesColors.brandPurple,
                role: DunesColorRole.surface,
              ),
              foregroundColor: DunesColors.resolve(context, Colors.white),
              elevation: 3,
              child: const Icon(Icons.mic_rounded),
            )
          : null,
      bottomNavigationBar: _selecting
          ? OrgFolderSelectBar(
              count: _selectedMeetingIds.length,
              total: _selectableMeetingIds.length,
              onCancel: () => setState(() {
                _selecting = false;
                _selectedMeetingIds.clear();
              }),
              onMove: () => unawaited(_moveSelectedMeetings()),
              onToggleSelectAll: () => unawaited(_toggleSelectAllMeetings()),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true, silent: true),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth > 960
                ? (constraints.maxWidth - 920) / 2
                : 16.0;
            return Scrollbar(
              controller: _scrollController,
              thumbVisibility: isDesktopCommOnly,
              child: _buildBody(
                canCreate: canCreate,
                horizontalPad: horizontalPad,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody({
    required bool canCreate,
    required double horizontalPad,
  }) {
    final searching = _search.text.trim().isNotEmpty;
    final rows = _filteredRows;
    return ListView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        horizontalPad,
        12,
        horizontalPad,
        isDesktopCommOnly ? 48 : 96,
      ),
      children: [
        _buildOverviewHeader(canCreate: canCreate, searching: searching),
        const SizedBox(height: 12),
        _buildSearchAndFilterRow(),
        const SizedBox(height: 10),
        OrgFolderBar(
          folders: _folders,
          selected: _folderFilter,
          onSelected: (filter) {
            if (_folderFilter.cacheKey == filter.cacheKey) return;
            setState(() {
              _folderFilter = filter;
              _selecting = false;
              _selectedMeetingIds.clear();
              _rows = const [];
              _loading = true;
            });
            unawaited(_load(reset: true));
          },
          onCreate: () => unawaited(_createFolder()),
          onRename: (folder) => unawaited(_renameFolder(folder)),
          onDelete: (folder) => unawaited(_deleteFolder(folder)),
        ),
        const SizedBox(height: 14),
        if (_loading && _visibleRows.isEmpty)
          const SizedBox(
            height: 460,
            child: DunesListSkeleton(itemCount: 4),
          )
        else if (_error != null && _visibleRows.isEmpty)
          _buildMessageCard(
            icon: Icons.error_outline,
            title: '加载失败',
            message: _error!,
            actionLabel: '重试',
            onAction: () => _load(reset: true),
          )
        else if (rows.isEmpty)
          _buildMessageCard(
            icon: searching || _statusFilter != _MeetingStatusFilter.all
                ? Icons.search_off_rounded
                : Icons.history_rounded,
            title: searching
                ? '未找到匹配会议'
                : _statusFilter != _MeetingStatusFilter.all
                ? '当前筛选下暂无会议'
                : '暂无会议记录',
            message: searching
                ? '换一个关键词试试，支持搜索会议标题和摘要。'
                : _statusFilter != _MeetingStatusFilter.all
                ? '切换为「全部」可查看所有会议记录。'
                : (canCreate
                      ? (isDesktopCommOnly
                            ? '点击上方「上传录音」按钮，开始 AI 转写与纪要生成'
                            : '点击下方麦克风按钮，开始录音并自动生成 AI 纪要')
                      : '暂无会议纪要，请在手机端录制或上传后查看'),
            actionLabel: _statusFilter != _MeetingStatusFilter.all
                ? '查看全部'
                : (!searching && canCreate
                      ? (isDesktopCommOnly ? '上传录音' : '新建会议')
                      : null),
            onAction: _statusFilter != _MeetingStatusFilter.all
                ? () => setState(() => _statusFilter = _MeetingStatusFilter.all)
                : (!searching && canCreate ? _onCreatePressed : null),
          )
        else ...[
          ...rows.map(_buildMeetingCard),
          if (_loadingMore)
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 8),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_hasMore)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: Text(
                  isDesktopCommOnly ? '滚动加载更多' : '下滑加载更多',
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ),
            ),
          if (!_hasMore && _rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: Text(
                  '已加载全部会议记录',
                  style: DunesTypography.sans(
                    fontSize: 11.5,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildOverviewHeader({
    required bool canCreate,
    required bool searching,
  }) {
    final total = _totalCount > _visibleRows.length
        ? _totalCount
        : _visibleRows.length;
    final processing = _processingCount;
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final amber = DunesColors.resolve(context, DunesColors.amber);

    return Row(
      children: [
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                searching
                    ? '搜索结果 · ${_filteredRows.length}${_totalCount > _visibleRows.length ? ' / $_totalCount' : ''} 场'
                    : '我的会议 · $total 场',
                style: DunesTypography.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
              if (processing > 0)
                GestureDetector(
                  onTap: () => setState(() {
                    _statusFilter =
                        _statusFilter == _MeetingStatusFilter.processing
                        ? _MeetingStatusFilter.all
                        : _MeetingStatusFilter.processing;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolveNullable(
                        context,
                        amber.withValues(alpha: 0.12),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: amber,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '处理中 $processing',
                          style: DunesTypography.sans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: amber,
                            context: context,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (canCreate && isDesktopCommOnly)
          FilledButton.icon(
            onPressed: _onCreatePressed,
            icon: const Icon(Icons.upload_file_rounded, size: 17),
            label: const Text('上传录音'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: DunesColors.resolve(context, Colors.white),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              textStyle: DunesTypography.sans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                context: context,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSearchAndFilterRow() {
    final pills = <(_MeetingStatusFilter, String)>[
      (_MeetingStatusFilter.all, '全部'),
      (_MeetingStatusFilter.needsFollowup, '待跟进'),
      (_MeetingStatusFilter.generated, '已生成'),
      (_MeetingStatusFilter.processing, '处理中'),
    ];
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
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
    final muted = DunesColors.resolve(context, DunesColors.text2);

    Widget filterPills() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < pills.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              if (_statusFilter == pills[i].$1) return;
              setState(() => _statusFilter = pills[i].$1);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: _statusFilter == pills[i].$1 ? accentSoft : surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _statusFilter == pills[i].$1
                      ? accent.withValues(alpha: 0.35)
                      : border,
                ),
              ),
              child: Text(
                pills[i].$2,
                style: DunesTypography.sans(
                  fontSize: 12,
                  fontWeight: _statusFilter == pills[i].$1
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: _statusFilter == pills[i].$1 ? accent : muted,
                  context: context,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    if (isDesktopCommOnly) {
      return Row(
        children: [
          Expanded(child: _buildSearchField()),
          const SizedBox(width: 10),
          filterPills(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSearchField(),
        const SizedBox(height: 8),
        filterPills(),
      ],
    );
  }

  Widget _buildMessageCard({
    required IconData icon,
    required String title,
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            size: 36,
            color: DunesColors.resolve(context, DunesColors.brandPurple),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: DunesTypography.sans(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: DunesTypography.sans(
              fontSize: 13,
              color: DunesColors.resolve(context, DunesColors.text2),
              height: 1.5,
              context: context,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: DunesColors.resolve(
                  context,
                  DunesColors.brandPurple,
                  role: DunesColorRole.surface,
                ),
                foregroundColor: DunesColors.resolve(context, Colors.white),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(actionLabel),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMeetingCard(NativeMeetingSummary row) {
    final uploadJob = MeetingUploadCoordinator.instance.jobForMeeting(
      row.meetingId,
    );
    final upperStatus = row.status.toUpperCase();
    final isProcessingStatus =
        upperStatus == 'TRANSCRIBING' || upperStatus == 'GENERATING';
    final status = uploadJob != null
        ? _uploadStatusLabel(uploadJob)
        : (isProcessingStatus && row.asrProgress > 0 && row.asrProgress < 100
              ? '${_statusLabel(row.status)} ${row.asrProgress}%'
              : _statusLabel(row.status));
    final statusColor = uploadJob != null
        ? _uploadStatusColor(uploadJob)
        : _statusColor(row.status);
    final isLocalDraft = row.meetingId < 0;
    final enabled = row.meetingId != 0;
    final selected = _selectedMeetingIds.contains(row.meetingId);
    final showUploadProgressBar =
        uploadJob != null &&
        uploadJob.phase == MeetingUploadPhase.uploading &&
        uploadJob.uploadProgressPercent < 100;
    final showAsrProgressBar =
        uploadJob == null &&
        isProcessingStatus &&
        row.asrProgress > 0 &&
        row.asrProgress < 100;
    final deletingDisabled =
        !isLocalDraft &&
        uploadJob != null &&
        (uploadJob.phase == MeetingUploadPhase.pending ||
            uploadJob.phase == MeetingUploadPhase.uploading ||
            uploadJob.phase == MeetingUploadPhase.attaching);
    final preview = _summaryPreview(row.summary);
    final hasKb = row.kbDocumentId != null && row.kbDocumentId! > 0;
    final followup = upperStatus == 'GENERATED' ? _followupStateOf(row) : null;
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final amber = DunesColors.resolve(context, DunesColors.amber);
    final green = DunesColors.resolve(context, DunesColors.green);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          hoverColor: DunesColors.resolveNullable(
            context,
            accent.withValues(alpha: 0.04),
            role: DunesColorRole.surface,
          ),
          onTap: enabled
              ? () {
                  if (isLocalDraft) {
                    unawaited(_openLocalDraft(row));
                    return;
                  }
                  if (_selecting || desktopMultiSelectModifierHeld()) {
                    if (!_selecting) {
                      setState(() => _selecting = true);
                    }
                    _toggleMeetingSelected(row.meetingId);
                    return;
                  }
                  _openDetail(row.meetingId);
                }
              : null,
          onSecondaryTap: enabled && !isLocalDraft
              ? () => setState(() {
                  _selecting = true;
                  _selectedMeetingIds.add(row.meetingId);
                })
              : null,
          onLongPress: enabled && !isLocalDraft
              ? () => setState(() {
                  _selecting = true;
                  _selectedMeetingIds.add(row.meetingId);
                })
              : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? accent
                    : DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                width: selected ? 1.4 : 1.0,
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_selecting) ...[
                    Center(
                      child: Icon(
                        selected ? Icons.check_circle : Icons.circle_outlined,
                        size: 21,
                        color: selected
                            ? accent
                            : DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ] else ...[
                    Container(
                      width: 3.5,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Text(
                                  row.title.isEmpty ? '未命名会议' : row.title,
                                  maxLines: isDesktopCommOnly ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: DunesTypography.sans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text,
                                    ),
                                    height: 1.35,
                                    context: context,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: DunesColors.resolveNullable(
                                  context,
                                  statusColor.withValues(alpha: 0.12),
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                status,
                                style: DunesTypography.sans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                  context: context,
                                ),
                              ),
                            ),
                            if (enabled)
                              PopupMenuButton<_MeetingCardMenuAction>(
                                tooltip: '更多操作',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                icon: Icon(
                                  Icons.more_horiz_rounded,
                                  size: 19,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                                onSelected: (action) {
                                  switch (action) {
                                    case _MeetingCardMenuAction.retryUpload:
                                      unawaited(
                                        MeetingUploadCoordinator.instance.retry(
                                          row.meetingId,
                                        ),
                                      );
                                    case _MeetingCardMenuAction.delete:
                                      unawaited(_deleteMeeting(row));
                                  }
                                },
                                itemBuilder: (ctx) => [
                                  if (isLocalDraft ||
                                      uploadJob?.phase ==
                                          MeetingUploadPhase.failed)
                                    const PopupMenuItem(
                                      value: _MeetingCardMenuAction.retryUpload,
                                      child: Row(
                                        children: [
                                          Icon(Icons.refresh_rounded, size: 18),
                                          SizedBox(width: 8),
                                          Text('重试上传'),
                                        ],
                                      ),
                                    ),
                                  PopupMenuItem(
                                    value: _MeetingCardMenuAction.delete,
                                    enabled: !deletingDisabled,
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.delete_outline_rounded,
                                          size: 18,
                                          color: deletingDisabled
                                              ? DunesColors.resolve(
                                                  ctx,
                                                  DunesColors.text3,
                                                )
                                              : DunesColors.resolve(
                                                  ctx,
                                                  DunesColors.coral,
                                                ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          deletingDisabled
                                              ? '上传中暂不可删除'
                                              : '删除',
                                          style: TextStyle(
                                            color: deletingDisabled
                                                ? DunesColors.resolve(
                                                    ctx,
                                                    DunesColors.text3,
                                                  )
                                                : DunesColors.resolve(
                                                    ctx,
                                                    DunesColors.coral,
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
                        if (preview.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 12.5,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text2,
                              ),
                              height: 1.48,
                              context: context,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.schedule_rounded,
                                  size: 13,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  row.displayTime,
                                  style: DunesTypography.sans(
                                    fontSize: 11.5,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    ),
                                    context: context,
                                  ),
                                ),
                              ],
                            ),
                            OrgFolderBadge(
                              label: orgFolderDisplayName(
                                row.folderId,
                                _folders,
                              ),
                            ),
                            if (hasKb)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolveNullable(
                                    context,
                                    DunesColors.resolve(
                                      context,
                                      DunesColors.readReceipt,
                                    ).withValues(alpha: 0.10),
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.cloud_done_outlined,
                                      size: 12,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.readReceipt,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '知识库',
                                      style: DunesTypography.sans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.readReceipt,
                                        ),
                                        context: context,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (followup != null &&
                                followup.pendingSuggestions > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolveNullable(
                                    context,
                                    accent.withValues(alpha: 0.11),
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.task_alt_outlined,
                                      size: 11.5,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '待建任务 ${followup.pendingSuggestions}',
                                      style: DunesTypography.sans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                        context: context,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (followup != null &&
                                followup.unconfirmedDirs > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolveNullable(
                                    context,
                                    amber.withValues(alpha: 0.12),
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.explore_outlined,
                                      size: 11.5,
                                      color: amber,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '待确认方向 ${followup.unconfirmedDirs}',
                                      style: DunesTypography.sans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: amber,
                                        context: context,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (followup != null &&
                                followup.hasData &&
                                followup.pendingSuggestions == 0 &&
                                followup.totalDirs > 0 &&
                                followup.unconfirmedDirs == 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolveNullable(
                                    context,
                                    green.withValues(alpha: 0.10),
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 11.5,
                                      color: green,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '已跟进',
                                      style: DunesTypography.sans(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: green,
                                        context: context,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (showUploadProgressBar || showAsrProgressBar) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: showUploadProgressBar
                                  ? uploadJob.uploadProgressPercent / 100
                                  : row.asrProgress / 100,
                              minHeight: 4,
                              backgroundColor: DunesColors.resolve(
                                context,
                                DunesColors.borderSoft,
                                role: DunesColorRole.surface,
                              ),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                statusColor,
                              ),
                            ),
                          ),
                        ],
                      ],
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

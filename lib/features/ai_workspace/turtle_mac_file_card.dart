import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../shell/dunes_toast.dart';
import 'turtle_mac_file_actions.dart';

/// Polished attachment card rendered below Turtle assistant replies when
/// isolated runner tasks generate deliverable files (HTML, PDF, PPTX, etc.).
class TurtleGeneratedFilesCard extends StatefulWidget {
  const TurtleGeneratedFilesCard({
    super.key,
    required this.session,
    required this.files,
  });

  final AuthSession session;
  final List<TurtleMacFileRef> files;

  static Widget? maybeBuild(
    BuildContext context, {
    required AuthSession session,
    required String rawMessageContent,
  }) {
    final files = parseTurtleMacFilesFromMessage(rawMessageContent);
    if (files.isEmpty) return null;
    return TurtleGeneratedFilesCard(session: session, files: files);
  }

  @override
  State<TurtleGeneratedFilesCard> createState() =>
      _TurtleGeneratedFilesCardState();
}

class _TurtleGeneratedFilesCardState extends State<TurtleGeneratedFilesCard>
    with WidgetsBindingObserver {
  final Set<String> _busyKeys = <String>{};
  final Set<String> _savedLocalKeys = <String>{};
  final Set<String> _savedDriveKeys = <String>{};
  final Map<String, TurtleMacFileRef> _resolvedJobs =
      <String, TurtleMacFileRef>{};
  final Map<String, String> _failedJobErrors = <String, String>{};
  final Map<String, String> _jobStatusLabels = <String, String>{};
  Timer? _pollTimer;
  final _retryable = <String>{};
  final _changing = <String>{};
  final _misses = <String, int>{};
  final _revision = <String, int>{};
  bool _polling = false;
  bool _paused = false;
  int _round = 0;
  int _epoch = 0;
  String? _hoveredKey;
  bool _batchBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensurePollingIfNeeded();
  }

  @override
  void didUpdateWidget(covariant TurtleGeneratedFilesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.userId != widget.session.userId ||
        oldWidget.session.apiBase != widget.session.apiBase) {
      _epoch++;
      _resolvedJobs.clear();
      _failedJobErrors.clear();
      _jobStatusLabels.clear();
      _retryable.clear();
      _changing.clear();
      _misses.clear();
      _revision.clear();
      _savedLocalKeys.clear();
      _savedDriveKeys.clear();
      _busyKeys.clear();
    }
    _ensurePollingIfNeeded();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      _ensurePollingIfNeeded(immediatePoll: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _paused = true;
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  List<TurtleMacFileRef> get _effectiveFiles => widget.files
      .map((f) {
        final jid = f.pendingJobId;
        if (jid != null && _resolvedJobs.containsKey(jid)) {
          return _resolvedJobs[jid]!;
        }
        return f;
      })
      .toList(growable: false);

  void _ensurePollingIfNeeded({bool immediatePoll = false}) {
    final hasActive = widget.files.any((f) {
      final jid = f.pendingJobId;
      return jid != null &&
          !_resolvedJobs.containsKey(jid) &&
          !_failedJobErrors.containsKey(jid);
    });
    if (!hasActive) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    if (_paused || _polling) return;
    if (immediatePoll) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _round = 0;
    }
    if (_pollTimer == null) unawaited(_pollJobsOnce());
  }

  Future<void> _pollJobsOnce() async {
    if (_polling || _paused || !mounted) return;
    _polling = true;
    try {
      await _fetchJobs(_epoch);
    } finally {
      _polling = false;
      if (mounted &&
          !_paused &&
          widget.files.any(
            (f) =>
                f.pendingJobId != null &&
                !_resolvedJobs.containsKey(f.pendingJobId) &&
                !_failedJobErrors.containsKey(f.pendingJobId),
          )) {
        _round++;
        final secs = _misses.isNotEmpty
            ? 8
            : (_round <= 5 ? 2 : (_round < 15 ? 4 : 8));
        _pollTimer = Timer(Duration(seconds: secs), () {
          _pollTimer = null;
          _ensurePollingIfNeeded();
        });
      }
    }
  }

  Future<void> _fetchJobs(int epoch) async {
    final pending = widget.files
        .where((f) {
          final jid = f.pendingJobId;
          return jid != null &&
              !_resolvedJobs.containsKey(jid) &&
              !_failedJobErrors.containsKey(jid);
        })
        .toList(growable: false);
    if (pending.isEmpty) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    for (final f in pending) {
      final jid = f.pendingJobId!;
      if (!mounted || _paused || _epoch != epoch) return;
      if (_changing.contains(jid)) continue;
      final revision = _revision[jid];
      try {
        final data = await fetchBpRenderJobStatus(
          widget.session,
          jid,
          isDocRender: f.isDocRender,
        );
        if (!mounted || epoch != _epoch) return;
        if (revision != _revision[jid] || _changing.contains(jid)) continue;
        final status = (data['status'] ?? '').toString().toLowerCase();
        if (!const {
          'completed',
          'pending',
          'running',
          'failed',
          'cancelled',
        }.contains(status)) {
          throw const FormatException();
        }
        _misses.remove(jid);
        if (status == 'completed') {
          final fileId = (data['fileId'] ?? '').toString().trim();
          if (fileId.isEmpty) {
            setState(() => _failedJobErrors[jid] = '未取得文件编号，请刷新状态');
            continue;
          }
          final fileName = (data['fileName'] ?? f.name).toString().trim();
          final sizeBytes = (data['sizeBytes'] as num?)?.toInt() ?? 0;
          final ver = (data['version'] as num?)?.toInt() ?? f.version;
          final sizeLabel = sizeBytes >= 1024 * 1024
              ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB'
              : (sizeBytes > 0
                    ? '${(sizeBytes / 1024).toStringAsFixed(1)} KB'
                    : '');
          setState(() {
            _resolvedJobs[jid] = TurtleMacFileRef(
              taskId: fileId,
              name: fileName,
              sizeLabel: sizeLabel,
              isBpStudio: f.isBpStudio,
              isDocRender: f.isDocRender,
              version: ver,
            );
          });
        } else if (status == 'failed' || status == 'cancelled') {
          setState(() {
            if (status == 'failed' && data['canRetry'] == true) {
              _retryable.add(jid);
            }
            _failedJobErrors[jid] =
                (data['error'] ?? (status == 'cancelled' ? '任务已取消' : '渲染失败'))
                    .toString();
          });
        } else {
          setState(() {
            _jobStatusLabels[jid] = status == 'pending' ? '排队中…' : '正在生成…';
          });
        }
      } catch (e) {
        if (!mounted || epoch != _epoch) return;
        if (revision != _revision[jid] || _changing.contains(jid)) continue;
        final misses = _misses[jid] = (_misses[jid] ?? 0) + 1;
        setState(() {
          if (e is RenderStatusError &&
              const {401, 403, 410}.contains(e.status)) {
            _failedJobErrors[jid] = e.message;
          } else if (misses >= 5) {
            _failedJobErrors[jid] = e is RenderStatusError
                ? e.message
                : '暂时无法确认进度，请刷新状态';
          } else {
            _jobStatusLabels[jid] = '等待重连（$misses/5）…';
          }
        });
      }
    }
  }

  Future<void> _changeJob(TurtleMacFileRef ref, {bool cancel = false}) async {
    final id = ref.pendingJobId!;
    if (!_changing.add(id)) return;
    final epoch = _epoch;
    _revision[id] = (_revision[id] ?? 0) + 1;
    setState(() {});
    try {
      if (cancel) {
        final status = await cancelBpRenderJob(
          widget.session,
          id,
          isDocRender: ref.isDocRender,
        );
        if (!mounted || epoch != _epoch) return;
        if (status == 'cancelled') {
          setState(() => _failedJobErrors[id] = '已取消生成');
          return;
        }
      } else if (_retryable.contains(id)) {
        await retryRenderJob(widget.session, id, isDocRender: ref.isDocRender);
      }
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _misses.remove(id);
        _retryable.remove(id);
        _failedJobErrors.remove(id);
        _jobStatusLabels[id] = '正在查询进度…';
      });
    } catch (e) {
      if (!mounted || epoch != _epoch) return;
      showDunesToast(context, cancel ? '未确认取消，正在核对状态' : '未确认重试，正在核对状态');
      _retryable.remove(id);
      _failedJobErrors.remove(id);
    } finally {
      if (mounted && epoch == _epoch) {
        setState(() => _changing.remove(id));
        _ensurePollingIfNeeded(immediatePoll: true);
      }
    }
  }

  String _keyOf(TurtleMacFileRef f) => '${f.taskId}/${f.name}';

  Future<void> _runForFile(
    TurtleMacFileRef file,
    Future<bool> Function() action, {
    bool markLocal = false,
    bool markDrive = false,
  }) async {
    final key = _keyOf(file);
    if (_busyKeys.contains(key)) return;
    setState(() => _busyKeys.add(key));
    try {
      final ok = await action();
      if (ok && mounted) {
        setState(() {
          if (markLocal) _savedLocalKeys.add(key);
          if (markDrive) _savedDriveKeys.add(key);
        });
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(key));
    }
  }

  Future<void> _runBatch(
    Future<bool> Function() action, {
    bool markLocal = false,
    bool markDrive = false,
  }) async {
    if (_batchBusy) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await action();
      if (ok && mounted) {
        setState(() {
          for (final f in _effectiveFiles.where((f) => !f.isPendingJob)) {
            final k = _keyOf(f);
            if (markLocal) _savedLocalKeys.add(k);
            if (markDrive) _savedDriveKeys.add(k);
          }
        });
      }
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final cardBg = isDark
        ? cs.surfaceContainerHigh.withValues(alpha: 0.72)
        : cs.surface;
    final headerBg = isDark
        ? cs.surfaceContainerHighest.withValues(alpha: 0.42)
        : cs.primary.withValues(alpha: 0.035);
    final borderColor = cs.outlineVariant.withValues(
      alpha: isDark ? 0.34 : 0.62,
    );
    final files = _effectiveFiles;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 0.9),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: headerBg,
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    Icons.folder_special_outlined,
                    size: 13.5,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    files.length == 1 ? '已生成交付文件' : '已生成 ${files.length} 个交付文件',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
                if (files.where((f) => !f.isPendingJob).length > 1) ...[
                  _MiniHeaderButton(
                    icon: Icons.download_rounded,
                    label: '全部下载',
                    busy: _batchBusy,
                    onTap: () => unawaited(
                      _runBatch(
                        () => saveTurtleMacFilesLocally(
                          context,
                          widget.session,
                          files
                              .where((f) => !f.isPendingJob)
                              .toList(growable: false),
                        ),
                        markLocal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _MiniHeaderButton(
                    icon: Icons.drive_folder_upload_rounded,
                    label: '全部存微盘',
                    busy: _batchBusy,
                    onTap: () => unawaited(
                      _runBatch(
                        () => saveTurtleMacFilesToDrive(
                          context,
                          widget.session,
                          files
                              .where((f) => !f.isPendingJob)
                              .toList(growable: false),
                        ),
                        markDrive: true,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: borderColor.withValues(alpha: 0.7),
          ),
          for (var i = 0; i < files.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 64,
                thickness: 0.5,
                color: borderColor.withValues(alpha: 0.55),
              ),
            _buildFileRow(context, files[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildFileRow(BuildContext context, TurtleMacFileRef file) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final badge = _fileBadgeStyle(file.ext, cs);

    if (file.isPendingJob) {
      final jid = file.pendingJobId!;
      final err = _failedJobErrors[jid];
      final statusLabel = _jobStatusLabels[jid] ?? '后台生成中…';
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: badge.bgColor,
                borderRadius: BorderRadius.circular(11),
              ),
              child: err != null
                  ? Icon(Icons.error_outline_rounded, size: 20, color: cs.error)
                  : Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: badge.fgColor,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    err ?? '${file.typeLabel} · $statusLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: err != null ? cs.error : cs.onSurface,
                    ),
                  ),
                  if (err == null) ...[
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        color: badge.fgColor,
                        backgroundColor: badge.bgColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (err != null)
              TextButton(
                onPressed: _changing.contains(jid)
                    ? null
                    : () => _changeJob(file),
                child: Text(_retryable.contains(jid) ? "重试生成" : "刷新状态"),
              ),
            if (err == null) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _changing.contains(jid)
                    ? null
                    : () => _changeJob(file, cancel: true),
                child: const Text('取消', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
      );
    }

    final key = _keyOf(file);
    final busy = _busyKeys.contains(key);
    final savedLocal = _savedLocalKeys.contains(key);
    final savedDrive = _savedDriveKeys.contains(key);
    final hovered = _hoveredKey == key;

    void handlePrimaryTap() {
      if (file.isHtml) {
        unawaited(previewTurtleMacHtmlFile(context, widget.session, file));
      } else {
        unawaited(
          _runForFile(
            file,
            () => saveTurtleMacFilesLocally(
              context,
              widget.session,
              <TurtleMacFileRef>[file],
            ),
            markLocal: true,
          ),
        );
      }
    }

    return MouseRegion(
      cursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) {
        if (_hoveredKey != key) setState(() => _hoveredKey = key);
      },
      onExit: (_) {
        if (_hoveredKey == key) setState(() => _hoveredKey = null);
      },
      child: InkWell(
        onTap: busy ? null : handlePrimaryTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          color: hovered
              ? cs.primary.withValues(alpha: isDark ? 0.08 : 0.04)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // 42x42 squircle file-type badge
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: badge.bgColor,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: badge.fgColor.withValues(alpha: 0.22),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(badge.icon, size: 18, color: badge.fgColor),
                    const SizedBox(height: 1),
                    Text(
                      file.shortTag,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        color: badge.fgColor,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            file.baseName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        if (file.version != null && file.version! > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'v${file.version}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          file.sizeLabel.isNotEmpty
                              ? '${file.typeLabel} · ${file.sizeLabel}'
                              : file.typeLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (savedDrive)
                          const _DoneBadge(label: '已存微盘')
                        else if (savedLocal)
                          const _DoneBadge(label: '已下载'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (file.isHtml)
                      _PrimaryFileButton(
                        icon: Icons.visibility_outlined,
                        label: '预览',
                        accentColor: badge.fgColor,
                        onTap: handlePrimaryTap,
                      )
                    else
                      _PrimaryFileButton(
                        icon: Icons.open_in_new_rounded,
                        label: '打开',
                        accentColor: cs.primary,
                        onTap: handlePrimaryTap,
                      ),
                    const SizedBox(width: 4),
                    if (file.isHtml) ...[
                      _IconActionButton(
                        icon: Icons.open_in_browser_rounded,
                        tooltip: '用浏览器打开',
                        onTap: () => unawaited(
                          _runForFile(
                            file,
                            () => saveTurtleMacFilesLocally(
                              context,
                              widget.session,
                              <TurtleMacFileRef>[file],
                              openAfterSave: true,
                            ),
                            markLocal: true,
                          ),
                        ),
                      ),
                      _IconActionButton(
                        icon: Icons.download_rounded,
                        tooltip: '仅下载到本地',
                        onTap: () => unawaited(
                          _runForFile(
                            file,
                            () => saveTurtleMacFilesLocally(
                              context,
                              widget.session,
                              <TurtleMacFileRef>[file],
                              openAfterSave: false,
                            ),
                            markLocal: true,
                          ),
                        ),
                      ),
                    ],
                    _IconActionButton(
                      icon: savedDrive
                          ? Icons.cloud_done_rounded
                          : Icons.drive_folder_upload_rounded,
                      tooltip: savedDrive ? '已存入微盘（点击重新上传）' : '存入微盘',
                      iconColor: savedDrive ? const Color(0xFF16A34A) : null,
                      onTap: () => unawaited(
                        _runForFile(
                          file,
                          () => saveTurtleMacFilesToDrive(
                            context,
                            widget.session,
                            <TurtleMacFileRef>[file],
                          ),
                          markDrive: true,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

({IconData icon, Color fgColor, Color bgColor}) _fileBadgeStyle(
  String ext,
  ColorScheme cs,
) {
  switch (ext) {
    case 'html':
    case 'htm':
      return (
        icon: Icons.language_rounded,
        fgColor: const Color(0xFF4F46E5),
        bgColor: const Color(0xFF4F46E5).withValues(alpha: 0.10),
      );
    case 'pdf':
      return (
        icon: Icons.picture_as_pdf_rounded,
        fgColor: const Color(0xFFDC2626),
        bgColor: const Color(0xFFDC2626).withValues(alpha: 0.10),
      );
    case 'pptx':
    case 'ppt':
      return (
        icon: Icons.slideshow_rounded,
        fgColor: const Color(0xFFEA580C),
        bgColor: const Color(0xFFEA580C).withValues(alpha: 0.10),
      );
    case 'xlsx':
    case 'xls':
    case 'csv':
      return (
        icon: Icons.table_chart_rounded,
        fgColor: const Color(0xFF16A34A),
        bgColor: const Color(0xFF16A34A).withValues(alpha: 0.10),
      );
    case 'docx':
    case 'doc':
      return (
        icon: Icons.description_rounded,
        fgColor: const Color(0xFF2563EB),
        bgColor: const Color(0xFF2563EB).withValues(alpha: 0.10),
      );
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
    case 'gif':
    case 'svg':
      return (
        icon: Icons.image_outlined,
        fgColor: const Color(0xFF9333EA),
        bgColor: const Color(0xFF9333EA).withValues(alpha: 0.10),
      );
    case 'zip':
    case 'tar':
    case 'gz':
      return (
        icon: Icons.folder_zip_outlined,
        fgColor: const Color(0xFFD97706),
        bgColor: const Color(0xFFD97706).withValues(alpha: 0.10),
      );
    case 'md':
    case 'markdown':
    case 'json':
    case 'txt':
      return (
        icon: Icons.article_outlined,
        fgColor: const Color(0xFF0D9488),
        bgColor: const Color(0xFF0D9488).withValues(alpha: 0.10),
      );
    default:
      return (
        icon: Icons.insert_drive_file_outlined,
        fgColor: cs.primary,
        bgColor: cs.primary.withValues(alpha: 0.10),
      );
  }
}

class _DoneBadge extends StatelessWidget {
  const _DoneBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFF16A34A).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 11, color: Color(0xFF16A34A)),
          const SizedBox(width: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF16A34A),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryFileButton extends StatelessWidget {
  const _PrimaryFileButton({
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accentColor.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: accentColor),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconActionButton extends StatelessWidget {
  const _IconActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6.5),
          child: Icon(icon, size: 17, color: iconColor ?? cs.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _MiniHeaderButton extends StatelessWidget {
  const _MiniHeaderButton({
    required this.icon,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: cs.primary),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showRecentTurtleFiles(BuildContext context, AuthSession session) =>
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
          child: _RecentTurtleFiles(session: session),
        ),
      ),
    );

class _RecentTurtleFiles extends StatefulWidget {
  const _RecentTurtleFiles({required this.session});
  final AuthSession session;
  @override
  State<_RecentTurtleFiles> createState() => _RecentTurtleFilesState();
}

class _RecentTurtleFilesState extends State<_RecentTurtleFiles> {
  final _rows = <RecentTurtleFile>[];
  bool _busy = false;
  final _errors = <String>[];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors.clear();
    });
    final rows = <RecentTurtleFile>[];
    await Future.wait([
      for (final doc in [
        true,
        if (widget.session.effectiveBpStudioMcpAccess) false,
      ])
        () async {
          try {
            rows.addAll(await recentTurtleFiles(widget.session, doc));
          } catch (_) {
            _errors.add(doc ? '文档' : 'BP');
          }
        }(),
    ]);
    if (!mounted) return;
    rows.sort((a, b) => b.updated.compareTo(a.updated));
    setState(() {
      _rows
        ..clear()
        ..addAll(rows);
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: AuthSessionCoordinator.instance,
    builder: (context, _) {
      final current = AuthSessionCoordinator.instance.session;
      if (current == null ||
          current.userId != widget.session.userId ||
          current.apiBase != widget.session.apiBase ||
          !current.effectiveTurtleAccess) {
        return const Center(child: Text('账号已变更，请重新打开'));
      }
      final rows = _rows
          .where(
            (r) => !r.file.isBpStudio || current.effectiveBpStudioMcpAccess,
          )
          .toList();
      return Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 18),
              Expanded(
                child: Text(
                  '最近生成',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const CloseButton(),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('文件保留 7 天，每类最多展示最近 50 项。重要文件请存入微盘。'),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_errors.isNotEmpty) Text('${_errors.join('、')}任务加载失败，请刷新重试'),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      _busy
                          ? '正在加载…'
                          : _errors.isEmpty
                          ? '暂无生成记录'
                          : '未取得记录',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      return Column(
                        key: ValueKey(
                          '${row.file.serverApiPrefix}/${row.file.taskId}',
                        ),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 4),
                            child: Text(
                              row.updated.toString().substring(0, 16),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TurtleGeneratedFilesCard(
                            session: current,
                            files: [row.file],
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
}

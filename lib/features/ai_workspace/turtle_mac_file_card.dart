import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import '../shell/dunes_toast.dart';
import 'turtle_mac_file_actions.dart';
import 'turtle_ppt_jobs_api.dart';
import 'turtle_pro_mode_inline.dart';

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

Future<void> showRecentTurtleFiles(
  BuildContext context,
  AuthSession session, {
  TurtleProModeController? proModeController,
}) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (dialogContext) {
        final cs = Theme.of(dialogContext).colorScheme;
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        return Dialog(
          elevation: 0,
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 720,
              maxHeight: 660,
              minHeight: 420,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isDark ? cs.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.6),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
                    blurRadius: 32,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Material(
                  color: Colors.transparent,
                  child: _RecentTurtleFiles(
                    session: session,
                    proModeController: proModeController,
                    onCloseDialog: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

enum _RecentFileCategory { all, ppt, html, doc, sheet }

typedef _RecentEntry = ({
  DateTime updated,
  RecentTurtleFile? fileRow,
  TurtlePptJob? proJob,
});

class _RecentTurtleFiles extends StatefulWidget {
  const _RecentTurtleFiles({
    required this.session,
    this.proModeController,
    this.onCloseDialog,
  });
  final AuthSession session;
  final TurtleProModeController? proModeController;
  final VoidCallback? onCloseDialog;
  @override
  State<_RecentTurtleFiles> createState() => _RecentTurtleFilesState();
}

class _RecentTurtleFilesState extends State<_RecentTurtleFiles> {
  final _rows = <_RecentEntry>[];
  final _searchController = TextEditingController();
  Set<String> _hiddenKeys = <String>{};
  final Set<String> _deletingKeys = <String>{};
  bool _busy = false;
  final _errors = <String>[];
  _RecentFileCategory _category = _RecentFileCategory.all;
  String _query = '';

  String get _hiddenPrefsKey =>
      'turtle_recent_hidden_v1_${widget.session.userId}';

  static String _entryKey(_RecentEntry row) => row.proJob != null
      ? 'pro/${row.proJob!.jobId}'
      : '${row.fileRow!.file.serverApiPrefix}/${row.fileRow!.file.taskId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors.clear();
    });
    final prefs = await SharedPreferences.getInstance();
    final hidden = (prefs.getStringList(_hiddenPrefsKey) ?? const <String>[])
        .toSet();
    final rows = <_RecentEntry>[];
    await Future.wait([
      for (final doc in [
        true,
        if (widget.session.effectiveBpStudioMcpAccess) false,
      ])
        () async {
          try {
            final list = await recentTurtleFiles(widget.session, doc);
            for (final item in list) {
              rows.add((updated: item.updated, fileRow: item, proJob: null));
            }
          } catch (_) {
            _errors.add(doc ? '文档' : 'BP');
          }
        }(),
      if (widget.session.canUseTurtleProMode)
        () async {
          try {
            final jobs = await TurtlePptJobsApi(widget.session).listJobs(
              limit: 30,
            );
            for (final j in jobs) {
              if (j.status == 'cancelled') continue;
              final parsedTime =
                  DateTime.tryParse(j.createdAt)?.toLocal() ?? DateTime.now();
              rows.add((updated: parsedTime, fileRow: null, proJob: j));
            }
          } catch (_) {
            _errors.add('专业模式');
          }
        }(),
    ]);
    if (!mounted) return;
    rows.sort((a, b) => b.updated.compareTo(a.updated));
    setState(() {
      _hiddenKeys = hidden;
      _rows
        ..clear()
        ..addAll(rows.where((r) => !hidden.contains(_entryKey(r))));
      _busy = false;
    });
  }

  Future<void> _deleteEntry(AuthSession current, _RecentEntry row) async {
    final key = _entryKey(row);
    if (_deletingKeys.contains(key)) return;
    final displayName = row.proJob != null
        ? (row.proJob!.fileName.isNotEmpty
              ? row.proJob!.fileName
              : 'PPT 制作与精修')
        : row.fileRow!.file.baseName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定从「最近生成」中删除「$displayName」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingKeys.add(key));
    try {
      if (row.proJob != null) {
        try {
          await TurtlePptJobsApi(current).deleteJob(row.proJob!.jobId);
        } catch (_) {
          // Best-effort server delete; always hide locally even if server
          // runner hasn't been updated with DELETE support yet.
        }
      }
      final nextHidden = {..._hiddenKeys, key};
      final prefs = await SharedPreferences.getInstance();
      final list = nextHidden.toList(growable: false);
      await prefs.setStringList(
        _hiddenPrefsKey,
        list.length > 200 ? list.sublist(list.length - 200) : list,
      );
      if (!mounted) return;
      setState(() {
        _hiddenKeys = nextHidden;
        _rows.removeWhere((r) => _entryKey(r) == key);
      });
      showDunesToast(context, '已删除');
    } finally {
      if (mounted) {
        setState(() => _deletingKeys.remove(key));
      }
    }
  }

  static String _extOf(String name) {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  static bool _matchesCategory(
    _RecentEntry entry,
    _RecentFileCategory category,
  ) {
    if (category == _RecentFileCategory.all) return true;
    if (entry.proJob != null) {
      return category == _RecentFileCategory.ppt;
    }
    final ext = _extOf(entry.fileRow!.file.name);
    return switch (category) {
      _RecentFileCategory.all => true,
      _RecentFileCategory.ppt => ext == 'pptx' || ext == 'ppt',
      _RecentFileCategory.html => ext == 'html' || ext == 'htm',
      _RecentFileCategory.doc => ext == 'docx' || ext == 'doc' || ext == 'pdf' || ext == 'md',
      _RecentFileCategory.sheet => ext == 'xlsx' || ext == 'xls' || ext == 'csv',
    };
  }

  static String _categoryLabel(_RecentFileCategory category) =>
      switch (category) {
        _RecentFileCategory.all => '全部',
        _RecentFileCategory.ppt => 'PPT',
        _RecentFileCategory.html => 'HTML',
        _RecentFileCategory.doc => '文档/PDF',
        _RecentFileCategory.sheet => '表格',
      };

  static String _dayGroupLabel(DateTime dt, DateTime now) {
    final local = dt.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(target).inDays;
    if (diffDays <= 0) return '今天';
    if (diffDays == 1) return '昨天';
    return '更早';
  }

  static String _friendlyTime(DateTime dt, DateTime now) {
    final local = dt.toLocal();
    final diff = now.difference(local);
    if (!diff.isNegative) {
      if (diff.inMinutes < 1) return '刚刚';
      if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    }
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(local.hour)}:${two(local.minute)}';
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(target).inDays;
    if (diffDays == 0) return '今天 $hm';
    if (diffDays == 1) return '昨天 $hm';
    return '${two(local.month)}-${two(local.day)} $hm';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: AuthSessionCoordinator.instance,
    builder: (context, _) {
      final cs = Theme.of(context).colorScheme;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final brandPurple = const Color(0xFF6C4CE6);
      final current = AuthSessionCoordinator.instance.session;
      if (current == null ||
          current.userId != widget.session.userId ||
          current.apiBase != widget.session.apiBase ||
          !current.effectiveTurtleAccess) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_off_outlined,
                size: 36,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                '账号已变更，请重新打开',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      }
      final allRows = _rows
          .where((r) {
            if (r.proJob != null) return current.canUseTurtleProMode;
            final file = r.fileRow!.file;
            return !file.isBpStudio || current.effectiveBpStudioMcpAccess;
          })
          .toList(growable: false);
      final q = _query.trim().toLowerCase();
      final filtered = allRows
          .where((r) {
            if (!_matchesCategory(r, _category)) return false;
            if (q.isNotEmpty) {
              if (r.proJob != null) {
                final j = r.proJob!;
                final hay = '${j.fileName} ${j.instruction} ${j.sourceFileName}'
                    .toLowerCase();
                if (!hay.contains(q)) return false;
              } else if (!r.fileRow!.file.name.toLowerCase().contains(q)) {
                return false;
              }
            }
            return true;
          })
          .toList(growable: false);

      return Column(
        children: [
          // ── 顶部标题栏 ──
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
            decoration: BoxDecoration(
              color: isDark
                  ? cs.surfaceContainer
                  : const Color(0xFFFAF9FE),
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                  width: 0.7,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            brandPurple.withValues(alpha: isDark ? 0.28 : 0.14),
                            brandPurple.withValues(alpha: isDark ? 0.14 : 0.06),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: brandPurple.withValues(alpha: 0.18),
                          width: 0.8,
                        ),
                      ),
                      child: Icon(
                        Icons.folder_special_rounded,
                        size: 19,
                        color: brandPurple,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            '最近生成',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                  letterSpacing: -0.2,
                                ),
                          ),
                          if (allRows.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: brandPurple.withValues(
                                  alpha: isDark ? 0.24 : 0.10,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${allRows.length}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: brandPurple,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _HeaderIconButton(
                      tooltip: '刷新列表',
                      icon: Icons.refresh_rounded,
                      onPressed: _busy ? null : _load,
                    ),
                    const SizedBox(width: 6),
                    _HeaderIconButton(
                      tooltip: '关闭',
                      icon: Icons.close_rounded,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
                if (allRows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _searchController,
                            onChanged: (v) => setState(() => _query = v),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: '搜索文件名或格式…',
                              hintStyle: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: cs.onSurfaceVariant,
                              ),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: isDark
                                  ? cs.surfaceContainerHighest.withValues(
                                      alpha: 0.55,
                                    )
                                  : Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: cs.outlineVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: cs.outlineVariant.withValues(
                                    alpha: 0.55,
                                  ),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: brandPurple.withValues(alpha: 0.7),
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final cat in _RecentFileCategory.values) ...[
                          _buildFilterChip(
                            context,
                            category: cat,
                            count: allRows
                                .where((r) => _matchesCategory(r, cat))
                                .length,
                            selected: _category == cat,
                            brandPurple: brandPurple,
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // ── 顶部细进度条 ──
          if (_busy)
            LinearProgressIndicator(
              minHeight: 2,
              color: brandPurple,
              backgroundColor: brandPurple.withValues(alpha: 0.12),
            ),

          // ── 局部加载失败提示条 ──
          if (_errors.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7E6),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFFFD591),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 17,
                    color: Color(0xFFD46B08),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_errors.join('、')}记录加载失败，请刷新重试',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF874D00),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _load,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: const Color(0xFFD46B08),
                    ),
                    child: const Text('重试', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),

          // ── 主内容区 ──
          Expanded(
            child: _buildBody(
              context,
              current: current,
              allRows: allRows,
              filtered: filtered,
              brandPurple: brandPurple,
            ),
          ),

          // ── 底部保留说明条 ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? cs.surfaceContainer
                  : const Color(0xFFFAF9FE),
              border: Border(
                top: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                  width: 0.7,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '生成文件保留 7 天，每类最多展示最近 50 项 · 重要文件请及时存入微盘',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.82),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _buildFilterChip(
    BuildContext context, {
    required _RecentFileCategory category,
    required int count,
    required bool selected,
    required Color brandPurple,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => setState(() => _category = category),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? brandPurple
              : (isDark
                    ? cs.surfaceContainerHighest.withValues(alpha: 0.5)
                    : Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? brandPurple
                : cs.outlineVariant.withValues(alpha: 0.6),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _categoryLabel(category),
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? Colors.white : cs.onSurface,
              ),
            ),
            if (category != _RecentFileCategory.all && count > 0) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.85)
                      : cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required AuthSession current,
    required List<_RecentEntry> allRows,
    required List<_RecentEntry> filtered,
    required Color brandPurple,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_busy && allRows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: brandPurple,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '正在同步最近生成的文件…',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    if (allRows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      brandPurple.withValues(alpha: isDark ? 0.24 : 0.12),
                      brandPurple.withValues(alpha: isDark ? 0.08 : 0.04),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: brandPurple.withValues(alpha: 0.16),
                    width: 1,
                  ),
                ),
                child: Icon(
                  _errors.isEmpty
                      ? Icons.auto_awesome_mosaic_outlined
                      : Icons.cloud_off_rounded,
                  size: 32,
                  color: brandPurple,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _errors.isEmpty ? '还没有生成记录' : '暂时未能获取文件列表',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errors.isEmpty
                    ? '在 Turtle 对话中直接说「帮我做一份 PPT / 报表 / 网页」，\n生成的成品会自动汇总在这里，支持随时预览、下载或存入微盘。'
                    : '请检查网络连接后点击下方按钮重新加载。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.8,
                  height: 1.55,
                  color: cs.onSurfaceVariant,
                ),
              ),
              if (_errors.isEmpty) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final badge in const [
                      ('PPTX', Color(0xFFD9534F)),
                      ('HTML', Color(0xFF6C4CE6)),
                      ('DOCX', Color(0xFF2B6CB0)),
                      ('XLSX', Color(0xFF2F855A)),
                      ('PDF', Color(0xFFC53030)),
                    ])
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: badge.$2.withValues(
                            alpha: isDark ? 0.20 : 0.08,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge.$1,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: badge.$2,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: brandPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                  label: const Text(
                    '去对话生成文件',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('重新加载'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 38,
              color: cs.onSurfaceVariant.withValues(alpha: 0.65),
            ),
            const SizedBox(height: 10),
            Text(
              '没有匹配的文件',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _query = '';
                  _category = _RecentFileCategory.all;
                });
              },
              child: const Text('清空筛选条件'),
            ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: filtered.length,
      itemBuilder: (context, i) {
        final row = filtered[i];
        final group = _dayGroupLabel(row.updated, now);
        final prevGroup = i > 0
            ? _dayGroupLabel(filtered[i - 1].updated, now)
            : null;
        final showGroupHeader = group != prevGroup;
        final isPro = row.proJob != null;
        final isBp = !isPro && row.fileRow!.file.isBpStudio;
        final sourceTag = isPro
            ? '专业模式 · DSH'
            : (isBp ? 'BP 工作室' : '文档直出');
        final tagColor = isPro
            ? kTurtleProAccent
            : (isBp ? brandPurple : const Color(0xFF0E7490));
        final itemKey = isPro
            ? 'pro/${row.proJob!.jobId}'
            : '${row.fileRow!.file.serverApiPrefix}/${row.fileRow!.file.taskId}';
        return Column(
          key: ValueKey(itemKey),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showGroupHeader)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 2 : 14, bottom: 8),
                child: Row(
                  children: [
                    Text(
                      group,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Divider(
                        height: 1,
                        thickness: 0.6,
                        color: cs.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 4, top: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 12,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _friendlyTime(row.updated, now),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: tagColor.withValues(alpha: isDark ? 0.22 : 0.09),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      sourceTag,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: tagColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (_deletingKeys.contains(itemKey))
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    )
                  else
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _deleteEntry(current, row),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 14,
                              color: cs.onSurfaceVariant.withValues(
                                alpha: 0.75,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '删除',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isPro)
              TurtleProJobMessageCard(
                session: current,
                jobId: row.proJob!.jobId,
                title: row.proJob!.fileName.isNotEmpty
                    ? row.proJob!.fileName
                    : 'PPT 制作与精修',
                initialJob: row.proJob,
                controller: widget.proModeController,
                onAfterContinueSelected: widget.onCloseDialog,
              )
            else
              TurtleGeneratedFilesCard(
                session: current,
                files: [row.fileRow!.file],
              ),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onPressed,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: isDark
                ? cs.surfaceContainerHighest.withValues(alpha: 0.55)
                : Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
          child: Icon(
            icon,
            size: 17,
            color: onPressed == null
                ? cs.onSurfaceVariant.withValues(alpha: 0.4)
                : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

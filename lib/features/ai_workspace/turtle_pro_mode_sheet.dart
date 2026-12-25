import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../auth/auth_session.dart';
import '../chat/file_download.dart';
import '../drive/native_drive_models.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_ppt_jobs_api.dart';

/// Lightweight global background monitor so the Turtle top-bar "专业模式" pill
/// shows live running / completed badges on both PC and App even when the
/// drawer/sheet is closed. Polls ONLY while at least one job is active.
class TurtleProJobMonitor {
  TurtleProJobMonitor._();
  static final TurtleProJobMonitor instance = TurtleProJobMonitor._();

  final ValueNotifier<({int running, bool hasNewDone})> state =
      ValueNotifier<({int running, bool hasNewDone})>(
        (running: 0, hasNewDone: false),
      );

  /// Fires whenever a tracked Pro job transitions to succeeded in background.
  final ValueNotifier<({String jobId, String conversationId, String title})?>
  completedEvent =
      ValueNotifier<({String jobId, String conversationId, String title})?>(
        null,
      );

  final Set<String> _trackedJobIds = <String>{};
  final Map<String, String> _jobConversationIds = <String, String>{};
  final Map<String, String> _jobTitles = <String, String>{};
  final Map<String, ValueNotifier<TurtlePptJob?>> _jobNotifiers =
      <String, ValueNotifier<TurtlePptJob?>>{};
  String? _latestConversationId;
  String? _latestTitle;
  Timer? _bgTimer;
  bool _pollInFlight = false;
  int _consecutiveErrors = 0;
  AuthSession? _session;
  String? _ownerKey;
  int _sessionEpoch = 0;
  bool _sheetOpen = false;

  ValueNotifier<TurtlePptJob?> jobNotifier(String jobId) =>
      _jobNotifiers.putIfAbsent(jobId, () => ValueNotifier<TurtlePptJob?>(null));

  void publishJob(TurtlePptJob job) {
    final n = _jobNotifiers[job.jobId];
    if (n != null) {
      n.value = job;
    }
  }

  static String _ownerKeyFor(AuthSession session) =>
      '${session.apiBase.trim()}|${session.userId}';

  String? get latestConversationId => _latestConversationId;

  String? get latestTitle => _latestTitle;

  String? conversationIdForJob(String jobId) => _jobConversationIds[jobId];

  void resetForSession(AuthSession? next) {
    _sessionEpoch++;
    _bgTimer?.cancel();
    _bgTimer = null;
    _pollInFlight = false;
    _consecutiveErrors = 0;
    _trackedJobIds.clear();
    _jobConversationIds.clear();
    _jobTitles.clear();
    for (final n in _jobNotifiers.values) {
      n.value = null;
    }
    _jobNotifiers.clear();
    _latestConversationId = null;
    _latestTitle = null;
    _session = next;
    _ownerKey = next == null ? null : _ownerKeyFor(next);
    state.value = (running: 0, hasNewDone: false);
    completedEvent.value = null;
  }

  void updateSession(AuthSession next) {
    final nextKey = _ownerKeyFor(next);
    if (_ownerKey != null && _ownerKey != nextKey) {
      resetForSession(next);
      return;
    }
    _session = next;
    _ownerKey = nextKey;
  }

  void clearNewDoneBadge() {
    if (state.value.hasNewDone) {
      state.value = (running: state.value.running, hasNewDone: false);
    }
  }

  void setSheetOpen(bool open) {
    _sheetOpen = open;
    if (open && state.value.hasNewDone) {
      state.value = (running: state.value.running, hasNewDone: false);
    }
  }

  void track(
    AuthSession session,
    String jobId, {
    String? conversationId,
    String? title,
  }) {
    if (jobId.isEmpty) return;
    final nextKey = _ownerKeyFor(session);
    if (_ownerKey != null && _ownerKey != nextKey) {
      resetForSession(session);
    }
    _session = session;
    _ownerKey = nextKey;
    _trackedJobIds.add(jobId);
    if (conversationId != null && conversationId.trim().isNotEmpty) {
      _jobConversationIds[jobId] = conversationId.trim();
      _latestConversationId = conversationId.trim();
    }
    if (title != null && title.trim().isNotEmpty) {
      _jobTitles[jobId] = title.trim();
      _latestTitle = title.trim();
    }
    state.value = (running: _trackedJobIds.length, hasNewDone: false);
    _ensureTimer();
  }

  void untrack(String jobId) {
    if (!_trackedJobIds.remove(jobId)) return;
    state.value = (
      running: _trackedJobIds.length,
      hasNewDone: state.value.hasNewDone,
    );
    if (_trackedJobIds.isEmpty) {
      _bgTimer?.cancel();
      _bgTimer = null;
    }
  }

  void syncFromJobs(AuthSession session, List<TurtlePptJob> jobs) {
    final nextKey = _ownerKeyFor(session);
    if (_ownerKey != null && _ownerKey != nextKey) {
      resetForSession(session);
    }
    _session = session;
    _ownerKey = nextKey;
    final active = jobs.where((j) => !j.isTerminal).map((j) => j.jobId).toSet();
    _trackedJobIds
      ..clear()
      ..addAll(active);
    state.value = (
      running: _trackedJobIds.length,
      hasNewDone: _sheetOpen ? false : state.value.hasNewDone,
    );
    if (_trackedJobIds.isNotEmpty) {
      _ensureTimer();
    } else {
      _bgTimer?.cancel();
      _bgTimer = null;
    }
  }

  void _ensureTimer() {
    if (_bgTimer != null || _pollInFlight || _trackedJobIds.isEmpty) return;
    final delaySec = _consecutiveErrors <= 0
        ? 3
        : (3 * (1 << _consecutiveErrors.clamp(0, 3))).clamp(3, 24);
    _bgTimer = Timer(Duration(seconds: delaySec), _runPollTick);
  }

  Future<void> _runPollTick() async {
    _bgTimer = null;
    final epoch = _sessionEpoch;
    final session = _session;
    if (session == null || _trackedJobIds.isEmpty) {
      return;
    }
    _pollInFlight = true;
    var hadError = false;
    try {
      final api = TurtlePptJobsApi(session);
      final doneNow = <String>[];
      final succeededNow = <String>[];
      for (final id in _trackedJobIds.toList(growable: false)) {
        if (_sessionEpoch != epoch) return;
        try {
          final j = await api.getJob(id);
          if (_sessionEpoch != epoch) return;
          publishJob(j);
          if (j.isTerminal) {
            doneNow.add(id);
            if (j.isSucceeded) succeededNow.add(id);
          }
        } catch (_) {
          hadError = true;
        }
      }
      if (_sessionEpoch != epoch) return;
      _consecutiveErrors = hadError ? (_consecutiveErrors + 1).clamp(0, 4) : 0;
      if (doneNow.isNotEmpty) {
        _trackedJobIds.removeAll(doneNow);
        state.value = (
          running: _trackedJobIds.length,
          hasNewDone:
              !_sheetOpen && (succeededNow.isNotEmpty || state.value.hasNewDone),
        );
        for (final id in succeededNow) {
          completedEvent.value = (
            jobId: id,
            conversationId: _jobConversationIds[id] ?? '',
            title: _jobTitles[id] ?? '专业模式 PPT',
          );
        }
      }
    } finally {
      _pollInFlight = false;
      if (_sessionEpoch == epoch && _trackedJobIds.isNotEmpty) {
        _ensureTimer();
      }
    }
  }
}

String mimeTypeForProDeliverable(String fileName) {
  final lower = fileName.trim().toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.html') || lower.endsWith('.htm')) {
    return 'text/html; charset=utf-8';
  }
  return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
}

String _driveSpaceScopeLabel(DriveSpace space) {
  final kind = space.kind.trim().toLowerCase();
  if (kind == 'personal') return '个人空间';
  if (kind == 'team' || kind == 'department' || kind == 'dept') {
    return '团队共享空间';
  }
  if (kind == 'company' || kind == 'public' || kind == 'org') {
    return '全员共享空间';
  }
  return '共享空间';
}

/// Resolves the target Drive space for saving a Pro deliverable.
/// - Uses writable personal space directly when available.
/// - Never silently falls back to a shared/team space: prompts the user to
///   explicitly pick a target space (with shared scope clearly labeled).
/// - Returns null if no writable space exists or the user cancels.
Future<DriveSpace?> pickWritableDriveSpaceForProSave(
  BuildContext context,
  List<DriveSpace> spaces,
) async {
  final editable = spaces.where((s) => s.canEdit).toList(growable: false);
  if (editable.isEmpty) return null;
  for (final s in editable) {
    if (s.kind.trim().toLowerCase() == 'personal') {
      return s;
    }
  }
  if (!context.mounted) return null;
  return showDialog<DriveSpace>(
    context: context,
    barrierDismissible: true,
    builder: (dialogCtx) {
      return AlertDialog(
        title: const Text('选择保存到的微盘空间'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '当前账号没有可写入的个人微盘空间。为避免误存至共享目录，请手动选择目标空间（取消则不会上传）：',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: editable.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final s = editable[idx];
                    final scopeLabel = _driveSpaceScopeLabel(s);
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      leading: const Icon(Icons.folder_shared_outlined),
                      title: Text(
                        s.name.isNotEmpty ? s.name : '未命名空间 #${s.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        s.description.isNotEmpty
                            ? '$scopeLabel · ${s.description}'
                            : scopeLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(dialogCtx).pop(s),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(null),
            child: const Text('取消'),
          ),
        ],
      );
    },
  );
}

/// Opens the Turtle Pro Mode (DSH) workspace as a side drawer on desktop or
/// a rounded modal bottom sheet on mobile.
Future<void> showTurtleProModeSheet(
  BuildContext context, {
  required AuthSession session,
  bool preferDrawerOnDesktop = false,
}) async {
  final isWide = MediaQuery.sizeOf(context).width >= 760;
  if (isWide && preferDrawerOnDesktop) {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭专业模式',
      barrierColor: Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogCtx, _, __) => Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: 520,
            height: double.infinity,
            child: _TurtleProModeSheet(
              session: session,
              asDrawer: true,
              onClose: () => Navigator.of(dialogCtx).pop(),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
      ),
      child: FractionallySizedBox(
        heightFactor: isWide ? 0.88 : 0.92,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _TurtleProModeSheet(
              session: session,
              asDrawer: false,
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TurtleProModeSheet extends StatefulWidget {
  const _TurtleProModeSheet({
    required this.session,
    required this.asDrawer,
    required this.onClose,
  });

  final AuthSession session;
  final bool asDrawer;
  final VoidCallback onClose;

  @override
  State<_TurtleProModeSheet> createState() => _TurtleProModeSheetState();
}

class _TurtleProModeSheetState extends State<_TurtleProModeSheet> {
  static const List<({String id, String label})> _kSteps = [
    (id: 'queued', label: '排队'),
    (id: 'inspecting', label: '读原稿'),
    (id: 'planning_with_dsh', label: 'DSH规划'),
    (id: 'applying_edits', label: '改写'),
    (id: 'verifying_structure', label: '校验'),
    (id: 'done', label: '完成'),
  ];

  static const List<String> _kQuickPrompts = [
    '结合知识库帮我做一份 10 页能源板块专业 BP，含商业模式与实施路线图',
    '把第 8 页的「渠道侧 N」改成「供给侧 N」，其他数字和页面不变',
    '在第 10 页右上角插入我附带的图片，不改动其他页',
  ];

  late final TurtlePptJobsApi _api = TurtlePptJobsApi(widget.session);

  TurtleProCatalog? _catalog;
  bool _loadingCatalog = true;
  String? _catalogError;

  String _selectedCapability = 'ppt_edit';
  String _selectedKbScope = 'authorized';
  bool _useKbEvidence = true;
  String _selectedSkill = 'auto';

  String? _pickedFileName;
  Uint8List? _pickedBytes;
  TurtlePptJob? _parentJob;
  final List<({String name, Uint8List bytes})> _pickedAssets = [];

  final TextEditingController _kbQueryController = TextEditingController();
  final TextEditingController _pagesController = TextEditingController();
  final TextEditingController _instructionController = TextEditingController();

  bool _submitting = false;
  bool _retrying = false;
  bool _downloading = false;
  bool _savingToDrive = false;
  bool _showHistory = false;
  bool _loadingHistory = false;
  bool _showAdvanced = false;
  int _pollFailures = 0;
  List<TurtlePptJob> _recentJobs = const [];

  TurtlePptJob? _activeJob;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    TurtleProJobMonitor.instance.setSheetOpen(true);
    _loadInitialData();
  }

  @override
  void dispose() {
    TurtleProJobMonitor.instance.setSheetOpen(false);
    _pollTimer?.cancel();
    _kbQueryController.dispose();
    _pagesController.dispose();
    _instructionController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _loadingCatalog = true;
      _catalogError = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _api.fetchProCatalog(),
        _api.listJobs(limit: 12).catchError((_) => const <TurtlePptJob>[]),
      ]);
      if (!mounted) return;
      final cat = results[0] as TurtleProCatalog;
      final jobs = results[1] as List<TurtlePptJob>;
      final running = jobs.where((j) => !j.isTerminal).toList(growable: false);

      setState(() {
        _catalog = cat;
        _recentJobs = jobs;
        _loadingCatalog = false;
        if (cat.capabilities.isNotEmpty) {
          final firstEnabled = cat.capabilities.where((c) => c.enabled);
          _selectedCapability = firstEnabled.isNotEmpty
              ? firstEnabled.first.id
              : cat.capabilities.first.id;
        }
        if (cat.skills.isNotEmpty &&
            !cat.skills.any((s) => s.id == _selectedSkill)) {
          _selectedSkill = cat.skills.first.id;
        }
        if (running.isNotEmpty) {
          _activeJob = running.first;
        }
      });
      if (running.isNotEmpty) {
        _startPolling(running.first.jobId);
      }
      TurtleProJobMonitor.instance.syncFromJobs(widget.session, jobs);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _catalogError = e.toString();
        _loadingCatalog = false;
      });
    }
  }

  Future<void> _refreshHistory() async {
    setState(() => _loadingHistory = true);
    try {
      final jobs = await _api.listJobs(limit: 20);
      if (!mounted) return;
      setState(() {
        _recentJobs = jobs;
        _loadingHistory = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _pickPptx() async {
    try {
      const typeGroup = XTypeGroup(label: 'PowerPoint', extensions: ['pptx']);
      final file = await openFile(acceptedTypeGroups: [typeGroup]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (mounted) showDunesToast(context, '文件内容为空', kind: DunesToastKind.error);
        return;
      }
      if (bytes.length > 50 * 1024 * 1024) {
        if (mounted) {
          showDunesToast(context, '文件超过 50MB 试点上限', kind: DunesToastKind.error);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _parentJob = null;
        _pickedFileName = file.name;
        _pickedBytes = bytes;
      });
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '选择文件失败：$e', kind: DunesToastKind.error);
      }
    }
  }

  Future<void> _pickAssets() async {
    try {
      const imgGroup = XTypeGroup(
        label: '图片素材',
        extensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      final files = await openFiles(acceptedTypeGroups: [imgGroup]);
      if (files.isEmpty) return;
      final added = <({String name, Uint8List bytes})>[];
      for (final f in files) {
        if (_pickedAssets.length + added.length >= 10) {
          if (mounted) showDunesToast(context, '单次最多附带 10 张图片素材');
          break;
        }
        final b = await f.readAsBytes();
        if (b.isEmpty) continue;
        if (b.length > 20 * 1024 * 1024) {
          if (mounted) {
            showDunesToast(
              context,
              '${f.name} 超过 20MB 限制已跳过',
              kind: DunesToastKind.error,
            );
          }
          continue;
        }
        added.add((name: f.name, bytes: b));
      }
      if (!mounted || added.isEmpty) return;
      setState(() => _pickedAssets.addAll(added));
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '选择图片失败：$e', kind: DunesToastKind.error);
      }
    }
  }

  List<int> _parseScopePages() {
    final raw = _pagesController.text.trim();
    if (raw.isEmpty) return const [];
    final out = <int>{};
    for (final part in raw.split(RegExp(r'[,，\s]+'))) {
      final n = int.tryParse(part.trim());
      if (n != null && n > 0 && n <= 200) out.add(n);
    }
    return out.toList()..sort();
  }

  void _startContinueFromJob(TurtlePptJob job) {
    _pollTimer?.cancel();
    setState(() {
      _activeJob = null;
      _showHistory = false;
      _selectedCapability = 'ppt_edit';
      _parentJob = job;
      _pickedFileName = null;
      _pickedBytes = null;
      if (job.skill.isNotEmpty) _selectedSkill = job.skill;
      if (job.kbScope.isNotEmpty) _selectedKbScope = job.kbScope;
      _instructionController.clear();
    });
    showDunesToast(context, '已基于 v${job.version} 创建续改草稿，无需重新上传原稿');
  }

  Future<void> _submitPptEdit() async {
    final parent = _parentJob;
    final bytes = _pickedBytes;
    final name = _pickedFileName;
    final instruction = _instructionController.text.trim();
    if (instruction.isEmpty) {
      showDunesToast(context, '请先输入需求（做什么 PPT 或怎么修改）', kind: DunesToastKind.error);
      return;
    }
    final isCreate = parent == null && (bytes == null || name == null);
    setState(() => _submitting = true);
    try {
      final keySeed = parent != null
          ? 'parent_${parent.jobId}'
          : isCreate
          ? 'create_${instruction.hashCode}'
          : '${name}_${bytes!.length}';
      final job = await _api.submitJob(
        sourceFileName: isCreate || parent != null ? null : name,
        sourceBytes: isCreate || parent != null ? null : bytes,
        parentJobId: parent?.jobId ?? '',
        instruction: instruction,
        capability: isCreate ? 'ppt_create' : 'ppt_edit',
        skill: _selectedSkill,
        kbScope: _selectedKbScope,
        useKbEvidence: _useKbEvidence,
        kbQuery: _kbQueryController.text.trim(),
        scopePages: isCreate ? const [] : _parseScopePages(),
        assets: _pickedAssets,
        idempotencyKey:
            '${keySeed}_${DateTime.now().millisecondsSinceEpoch ~/ 5000}',
      );
      if (!mounted) return;
      setState(() {
        _activeJob = job;
        _showHistory = false;
        _submitting = false;
        _recentJobs = [
          job,
          ..._recentJobs.where((j) => j.jobId != job.jobId),
        ];
      });
      TurtleProJobMonitor.instance.track(widget.session, job.jobId);
      _startPolling(job.jobId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showDunesToast(context, '提交失败：$e', kind: DunesToastKind.error);
    }
  }

  void _startPolling(String jobId) {
    _pollTimer?.cancel();
    _pollFailures = 0;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) async {
      try {
        final job = await _api.getJob(jobId);
        if (!mounted) {
          _pollTimer?.cancel();
          return;
        }
        setState(() {
          _pollFailures = 0;
          if (_activeJob?.jobId == jobId) {
            _activeJob = job;
          }
          _recentJobs = [
            job,
            ..._recentJobs.where((j) => j.jobId != job.jobId),
          ];
        });
        if (job.isTerminal) {
          _pollTimer?.cancel();
        }
      } catch (_) {
        if (mounted) {
          setState(() => _pollFailures++);
        }
      }
    });
  }

  Future<void> _retryJob(TurtlePptJob job) async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final restarted = await _api.retryJob(job.jobId);
      if (!mounted) return;
      setState(() {
        _retrying = false;
        _activeJob = restarted;
        _showHistory = false;
        _recentJobs = [
          restarted,
          ..._recentJobs.where((j) => j.jobId != restarted.jobId),
        ];
      });
      showDunesToast(context, '已免重传原稿，重新进入 DSH 队列执行');
      TurtleProJobMonitor.instance.track(widget.session, restarted.jobId);
      _startPolling(restarted.jobId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _retrying = false);
      showDunesToast(context, '重试失败：$e', kind: DunesToastKind.error);
    }
  }

  void _handleClose() {
    final hasRunning =
        (_activeJob != null && !_activeJob!.isTerminal) ||
        _recentJobs.any((j) => !j.isTerminal);
    if (hasRunning && mounted) {
      showDunesToast(context, '任务仍在服务端后台运行，关闭或重启 App 不受影响');
    }
    widget.onClose();
  }

  Future<void> _cancelJob() async {
    final job = _activeJob;
    if (job == null) return;
    try {
      final updated = await _api.cancelJob(job.jobId);
      _pollTimer?.cancel();
      if (mounted) {
        setState(() {
          _activeJob = updated;
          _recentJobs = [
            updated,
            ..._recentJobs.where((j) => j.jobId != updated.jobId),
          ];
        });
        showDunesToast(context, '已取消任务');
      }
    } catch (e) {
      if (mounted) showDunesToast(context, '取消失败：$e', kind: DunesToastKind.error);
    }
  }

  Future<void> _openJobPreview(TurtlePptJob job) async {
    if (!job.hasPreview) return;
    final title = job.fileName.isNotEmpty ? job.fileName : 'PPT 在线预览';
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    final previewWidget = _TurtleProHtmlPreviewPage(
      title: title,
      loadHtml: () async {
        final bytes = await _api.downloadFile(
          jobId: job.jobId,
          storedName: job.previewName,
        );
        return utf8.decode(bytes, allowMalformed: true);
      },
      onDownloadPptx: () => _downloadJobResult(job),
      onSaveToDrive: () => _saveJobToDrive(job),
      isDialog: isWide,
    );
    if (isWide) {
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: true,
        builder: (dialogCtx) {
          final size = MediaQuery.sizeOf(dialogCtx);
          return Dialog(
            insetPadding: const EdgeInsets.all(24),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: SizedBox(
              width: (size.width * 0.84).clamp(640.0, 1180.0),
              height: (size.height * 0.86).clamp(480.0, 880.0),
              child: previewWidget,
            ),
          );
        },
      );
      return;
    }
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => previewWidget,
      ),
    );
  }

  Future<void> _downloadJobResult(TurtlePptJob job) async {
    if (!job.isSucceeded || _downloading) return;
    setState(() => _downloading = true);
    try {
      final bytes = await _api.downloadFile(
        jobId: job.jobId,
        storedName: job.storedName,
      );
      final fileName = job.fileName.isNotEmpty ? job.fileName : 'edited.pptx';
      final saved = await saveBytesAsFile(bytes, fileName);
      if (!mounted) return;
      if (saved != null && saved.isNotEmpty) {
        showDunesToast(context, '已保存 $fileName');
        try {
          await openLocalFile(saved);
        } catch (_) {}
      } else {
        showDunesToast(context, '已开始下载');
      }
    } catch (e) {
      if (mounted) showDunesToast(context, '下载失败：$e', kind: DunesToastKind.error);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _saveJobToDrive(TurtlePptJob job) async {
    if (!job.isSucceeded || _savingToDrive) return;
    setState(() => _savingToDrive = true);
    final drive = NativeDriveService(session: widget.session);
    try {
      final spaces = await drive.fetchSpaces();
      final hasAnyWritable = spaces.any((s) => s.canEdit);
      if (!hasAnyWritable) {
        if (mounted) {
          showDunesToast(context, '未找到可写入的微盘空间', kind: DunesToastKind.error);
        }
        return;
      }
      if (!mounted) return;
      final target = await pickWritableDriveSpaceForProSave(context, spaces);
      if (target == null || !target.canEdit) {
        return;
      }
      if (mounted) {
        showDunesToast(context, '正在上传到微盘「${target.name}」…');
      }
      final bytes = await _api.downloadFile(
        jobId: job.jobId,
        storedName: job.storedName,
      );
      final fileName = job.fileName.isNotEmpty ? job.fileName : 'edited.pptx';
      await drive.uploadBytes(
        spaceId: target.id,
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeTypeForProDeliverable(fileName),
      );
      if (mounted) {
        showDunesToast(context, '已存入微盘「${target.name}」：$fileName');
      }
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '存入微盘失败：$e', kind: DunesToastKind.error);
      }
    } finally {
      if (mounted) setState(() => _savingToDrive = false);
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatElapsed(int ms) {
    final sec = (ms / 1000).floor();
    if (sec < 60) return '${sec}s';
    final min = sec ~/ 60;
    final rem = sec % 60;
    return '${min}m ${rem.toString().padLeft(2, '0')}s';
  }

  int _stepIndexForJob(TurtlePptJob job) {
    if (job.isSucceeded) return _kSteps.length - 1;
    if (job.step == 'repairing_with_dsh') return 3;
    final idx = _kSteps.indexWhere((s) => s.id == job.step);
    return idx >= 0 ? idx : 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF12141A) : const Color(0xFFFAFBFD);
    final cardBg = isDark ? const Color(0xFF1B1F29) : Colors.white;
    final border = isDark ? const Color(0xFF2B3140) : const Color(0xFFE6EAF2);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final textPrimary = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    const accent = Color(0xFF4F46E5);

    final runningCount = _recentJobs.where((j) => !j.isTerminal).length;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: widget.asDrawer
            ? const BorderRadius.horizontal(left: Radius.circular(20))
            : const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 28,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          if (!widget.asDrawer)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          _buildHeader(textPrimary, muted, accent, border, runningCount),
          Expanded(
            child: _loadingCatalog
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _catalogError != null
                ? _buildErrorState(muted, accent)
                : _showHistory
                ? _buildHistoryView(
                    cardBg: cardBg,
                    border: border,
                    muted: muted,
                    textPrimary: textPrimary,
                    accent: accent,
                    isDark: isDark,
                  )
                : _activeJob != null
                ? _buildJobProgressView(
                    cardBg: cardBg,
                    border: border,
                    muted: muted,
                    textPrimary: textPrimary,
                    accent: accent,
                    isDark: isDark,
                  )
                : _buildWorkspaceView(
                    cardBg: cardBg,
                    border: border,
                    muted: muted,
                    textPrimary: textPrimary,
                    accent: accent,
                    isDark: isDark,
                  ),
          ),
          if (!_showHistory &&
              _activeJob == null &&
              _catalog != null &&
              !_loadingCatalog)
            _buildBottomBar(border, accent, muted),
        ],
      ),
    );
  }

  Widget _buildHeader(
    Color textPrimary,
    Color muted,
    Color accent,
    Color border,
    int runningCount,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4F46E5), Color(0xFF0EA5E9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '专业模式',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'DSH',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '隔离沙箱执行 · 原稿只读保护 · 自动结构校验',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: () {
              final next = !_showHistory;
              setState(() => _showHistory = next);
              if (next) _refreshHistory();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _showHistory
                    ? accent.withValues(alpha: 0.14)
                    : border.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: _showHistory ? accent : border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _showHistory ? Icons.edit_note_rounded : Icons.history_rounded,
                    size: 15,
                    color: _showHistory ? accent : textPrimary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _showHistory
                        ? '工作台'
                        : runningCount > 0
                        ? '任务($runningCount)'
                        : '历史(${_recentJobs.length})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _showHistory ? accent : textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: _handleClose,
            icon: Icon(Icons.close_rounded, color: muted, size: 20),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(Color muted, Color accent) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: muted),
            const SizedBox(height: 12),
            Text(
              '加载专业模式配置失败',
              style: TextStyle(fontSize: 14, color: muted),
            ),
            const SizedBox(height: 6),
            Text(
              _catalogError ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loadInitialData,
              style: FilledButton.styleFrom(backgroundColor: accent),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(
    String title,
    String? subtitle,
    Color textPrimary,
    Color muted,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkspaceView({
    required Color cardBg,
    required Color border,
    required Color muted,
    required Color textPrimary,
    required Color accent,
    required bool isDark,
  }) {
    final cat = _catalog!;
    final runningJobs = _recentJobs.where((j) => !j.isTerminal).toList();
    final selectedSkillTitle = cat.skills
            .where((s) => s.id == _selectedSkill)
            .map((s) => s.title.split('（').first)
            .firstOrNull ??
        'PPT Master';
    final selectedScopeTitle = cat.kbScopes
            .where((s) => s.id == _selectedKbScope)
            .map((s) => s.title)
            .firstOrNull ??
        '默认授权范围';
    final pageHint = _pagesController.text.trim().isEmpty
        ? '自动定位页码'
        : '锁定第 ${_pagesController.text.trim()} 页';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      children: [
        if (runningJobs.isNotEmpty) ...[
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              final j = runningJobs.first;
              setState(() => _activeJob = j);
              _startPolling(j.jobId);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.18 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '有 ${runningJobs.length} 个后台任务正在执行 · 点击查看实时进度',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: accent, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        _buildSectionTitle('1. 原稿与配图（均为可选）', '不传原稿 = 从零新建 PPT；传原稿 = 局部精修', textPrimary, muted),
        if (_parentJob != null)
          _buildParentJobBanner(cardBg, border, muted, textPrimary, accent, isDark)
        else
          _buildFilePickerCard(cardBg, border, muted, textPrimary, accent, isDark),
        const SizedBox(height: 10),
        _buildAssetPickerCard(cardBg, border, muted, textPrimary, accent, isDark),
        const SizedBox(height: 18),
        _buildSectionTitle('2. 告诉我做什么或怎么改', '直接说人话，DSH 自动匹配 Skill 并校验', textPrimary, muted),
        TextField(
          controller: _instructionController,
          maxLines: 4,
          minLines: 3,
          style: TextStyle(fontSize: 13.5, color: textPrimary, height: 1.45),
          decoration: InputDecoration(
            hintText: '例如：把第 8 页的「渠道侧 N」改成「供给侧 N」，并在第 10 页右上角插入我附带的图片，其他页不动…',
            hintStyle: TextStyle(fontSize: 12.5, color: muted),
            filled: true,
            fillColor: cardBg,
            contentPadding: const EdgeInsets.all(14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: accent, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final q in _kQuickPrompts)
              ActionChip(
                label: Text(
                  q,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: muted),
                ),
                backgroundColor: cardBg,
                side: BorderSide(color: border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                onPressed: () {
                  _instructionController.text = q;
                  setState(() {});
                },
              ),
          ],
        ),
        const SizedBox(height: 18),
        // Collapsible Advanced Settings (collapsed by default for zero-friction UX)
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _showAdvanced ? accent.withValues(alpha: 0.45) : border,
            ),
          ),
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 17,
                        color: _showAdvanced ? accent : muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '高级设置',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Text(
                                    '已自动配置',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$selectedSkillTitle · $selectedScopeTitle · ${_useKbEvidence ? "自动查知识库" : "不查知识库"} · $pageHint',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _showAdvanced
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showAdvanced)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Divider(height: 1, color: border),
                      const SizedBox(height: 14),
                      _buildSectionTitle('锁定页码（可选）', '留空由 DSH 自动定位；填写则强制锁定其他页', textPrimary, muted),
                      TextField(
                        controller: _pagesController,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(fontSize: 13, color: textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '例如：8, 12, 18',
                          hintStyle: TextStyle(fontSize: 12, color: muted),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: accent, width: 1.3),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildSectionTitle('知识库范围与证据', '复用统一 MCP 权限体系', textPrimary, muted),
                      Row(
                        children: [
                          for (int i = 0; i < cat.kbScopes.length; i++) ...[
                            if (i > 0) const SizedBox(width: 10),
                            Expanded(
                              child: _buildScopeChip(
                                scope: cat.kbScopes[i],
                                selected: _selectedKbScope == cat.kbScopes[i].id,
                                cardBg: cardBg,
                                border: border,
                                muted: muted,
                                textPrimary: textPrimary,
                                accent: accent,
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.auto_stories_outlined, size: 15, color: accent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '提交时自动检索并附带知识库证据',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: textPrimary,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: _useKbEvidence,
                            activeTrackColor: accent,
                            onChanged: (v) => setState(() => _useKbEvidence = v),
                          ),
                        ],
                      ),
                      if (_useKbEvidence) ...[
                        const SizedBox(height: 6),
                        TextField(
                          controller: _kbQueryController,
                          style: TextStyle(fontSize: 12, color: textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: '可选：自定义知识库检索关键词（留空默认用修改要求）',
                            hintStyle: TextStyle(fontSize: 11.5, color: muted),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: accent, width: 1.3),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      _buildSectionTitle('专业 Skill', '默认 PPT Master，可按需切换视觉风格', textPrimary, muted),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final sk in cat.skills)
                            ChoiceChip(
                              selected: _selectedSkill == sk.id,
                              onSelected: (_) => setState(() => _selectedSkill = sk.id),
                              label: Text(sk.title),
                              labelStyle: TextStyle(
                                fontSize: 11.5,
                                fontWeight: _selectedSkill == sk.id
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: _selectedSkill == sk.id ? accent : textPrimary,
                              ),
                              selectedColor: accent.withValues(alpha: isDark ? 0.22 : 0.1),
                              backgroundColor: cardBg,
                              side: BorderSide(
                                color: _selectedSkill == sk.id ? accent : border,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                              showCheckmark: false,
                            ),
                        ],
                      ),
                      if (cat.capabilities.length > 1) ...[
                        const SizedBox(height: 14),
                        _buildSectionTitle('任务场景', '按权限动态扩展', textPrimary, muted),
                        ...cat.capabilities.map((cap) {
                          final selected = _selectedCapability == cap.id;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: cap.enabled
                                  ? () => setState(() => _selectedCapability = cap.id)
                                  : null,
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? accent.withValues(alpha: isDark ? 0.14 : 0.06)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected ? accent : border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            cap.title,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: cap.enabled ? textPrimary : muted,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            cap.description,
                                            style: TextStyle(fontSize: 11, color: muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      cap.comingSoon
                                          ? Icons.schedule_rounded
                                          : selected
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 18,
                                      color: selected ? accent : muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildParentJobBanner(
    Color cardBg,
    Color border,
    Color muted,
    Color textPrimary,
    Color accent,
    bool isDark,
  ) {
    final parent = _parentJob!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent, width: 1.4),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.account_tree_rounded, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '基于 v${parent.version} 继续修改（将生成 v${parent.version + 1}）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${parent.fileName.isNotEmpty ? parent.fileName : parent.sourceFileName} · 服务端直接复用成品，无需重复上传',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '改为上传新原稿',
            onPressed: () => setState(() => _parentJob = null),
            icon: Icon(Icons.close_rounded, size: 18, color: muted),
          ),
        ],
      ),
    );
  }

  Widget _buildScopeChip({
    required TurtleProKBScope scope,
    required bool selected,
    required Color cardBg,
    required Color border,
    required Color muted,
    required Color textPrimary,
    required Color accent,
    required bool isDark,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: scope.available
          ? () => setState(() => _selectedKbScope = scope.id)
          : () => showDunesToast(context, '需在管理后台开通全量知识库权限'),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: isDark ? 0.16 : 0.06) : cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  scope.id == 'all_kb'
                      ? (scope.available
                          ? Icons.library_books_rounded
                          : Icons.lock_outline_rounded)
                      : Icons.verified_user_outlined,
                  size: 16,
                  color: selected ? accent : muted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    scope.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scope.available ? textPrimary : muted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              scope.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: muted, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilePickerCard(
    Color cardBg,
    Color border,
    Color muted,
    Color textPrimary,
    Color accent,
    bool isDark,
  ) {
    final hasFile = _pickedBytes != null && _pickedFileName != null;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _pickPptx,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: hasFile ? accent.withValues(alpha: isDark ? 0.14 : 0.05) : cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasFile ? accent : border,
            width: hasFile ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: (hasFile ? accent : const Color(0xFFEA580C))
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                hasFile ? Icons.description_rounded : Icons.upload_file_rounded,
                color: hasFile ? accent : const Color(0xFFEA580C),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasFile ? _pickedFileName! : '上传 .pptx 原稿（可选 · 留空则从零新建）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hasFile
                        ? '${_formatSize(_pickedBytes!.length)} · 原件只读，点击可更换'
                        : '不上传将由 DSH 从零生成；上传则仅修改指定页（≤ 50MB）',
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ],
              ),
            ),
            if (hasFile)
              IconButton(
                onPressed: () => setState(() {
                  _pickedFileName = null;
                  _pickedBytes = null;
                }),
                icon: Icon(Icons.close_rounded, size: 18, color: muted),
              )
            else
              Icon(Icons.chevron_right_rounded, color: muted),
          ],
        ),
      ),
    );
  }

  Widget _buildAssetPickerCard(
    Color cardBg,
    Color border,
    Color muted,
    Color textPrimary,
    Color accent,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.add_photo_alternate_outlined, size: 17, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _pickedAssets.isEmpty
                      ? '附带图片素材（可选，供替换或插入）'
                      : '已附带 ${_pickedAssets.length} 张图片素材',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _pickAssets,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: accent,
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('添加图片', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_pickedAssets.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < _pickedAssets.length; i++)
                  Container(
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF232836)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.memory(
                            _pickedAssets[i].bytes,
                            width: 24,
                            height: 24,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                Icon(Icons.image_outlined, size: 18, color: muted),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 130),
                          child: Text(
                            _pickedAssets[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: textPrimary),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setState(() => _pickedAssets.removeAt(i)),
                          child: Icon(Icons.close_rounded, size: 14, color: muted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildJobProgressView({
    required Color cardBg,
    required Color border,
    required Color muted,
    required Color textPrimary,
    required Color accent,
    required bool isDark,
  }) {
    final job = _activeJob!;
    final effectiveIdx = _stepIndexForJob(job);
    const successColor = Color(0xFF10B981);
    const errorColor = Color(0xFFEF4444);
    const warnColor = Color(0xFFF59E0B);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      children: [
        Row(
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _activeJob = null),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                foregroundColor: muted,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('返回工作台（任务后台继续）', style: TextStyle(fontSize: 12)),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'v${job.version}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!job.isTerminal)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: accent,
                      ),
                    )
                  else
                    Icon(
                      job.isSucceeded
                          ? Icons.check_circle_rounded
                          : Icons.error_rounded,
                      color: job.isSucceeded ? successColor : errorColor,
                      size: 20,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      job.isSucceeded
                          ? '修改完成并通过结构校验'
                          : job.status == 'failed'
                          ? '执行失败'
                          : job.status == 'cancelled'
                          ? '任务已取消'
                          : job.status == 'queued' && job.queuePosition > 0
                          ? '排队中（第 ${job.queuePosition} 位）…'
                          : job.step == 'repairing_with_dsh'
                          ? 'DSH 自动修复重试中…'
                          : 'DSH 正在隔离执行…',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  if (job.elapsedMs > 0)
                    Text(
                      _formatElapsed(job.elapsedMs),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '任务 ID：${job.jobId}${job.sourceFileName.isNotEmpty ? ' · ${job.sourceFileName}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
              if (!job.isTerminal && _pollFailures >= 2) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: warnColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wifi_off_rounded, size: 14, color: warnColor),
                      SizedBox(width: 6),
                      Text(
                        '网络波动，正在自动重连（服务端仍在执行）…',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: warnColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (job.step == 'repairing_with_dsh' || job.repairRound > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: warnColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_fix_high_rounded,
                          size: 14, color: warnColor),
                      const SizedBox(width: 6),
                      Text(
                        '自动修复第 ${job.repairRound > 0 ? job.repairRound : 1} 轮（结构校验触发）',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: warnColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  for (int i = 0; i < _kSteps.length; i++) ...[
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: i <= effectiveIdx
                                  ? (job.status == 'failed' && i == effectiveIdx
                                      ? errorColor
                                      : job.isSucceeded
                                      ? successColor
                                      : accent)
                                  : border,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _kSteps[i].label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: i == effectiveIdx
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: i <= effectiveIdx ? textPrimary : muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i < _kSteps.length - 1) const SizedBox(width: 4),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (job.isSucceeded) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: successColor.withValues(alpha: isDark ? 0.12 : 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: successColor.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.verified_rounded,
                        color: successColor, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      '原稿 SHA256 未变 · 仅修改指定页',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '成品文件：${job.fileName}（${_formatSize(job.size)}）',
                  style: TextStyle(fontSize: 12.5, color: textPrimary),
                ),
                if (job.touchedPages.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '已改动页码：第 ${job.touchedPages.join('、')} 页',
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                ],
                if (job.evidenceCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '知识库证据：已注入 ${job.evidenceCount} 条授权片段',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (job.hasPreview) ...[
            SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton.icon(
                onPressed: () => _openJobPreview(job),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.visibility_rounded, size: 19),
                label: const Text('在线预览（手机 / PC 自适应）'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            height: 46,
            child: job.hasPreview
                ? OutlinedButton.icon(
                    onPressed:
                        _downloading ? null : () => _downloadJobResult(job),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      side: BorderSide(color: accent.withValues(alpha: 0.6)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _downloading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 19),
                    label: Text(_downloading ? '正在下载…' : '下载原生 .pptx'),
                  )
                : FilledButton.icon(
                    onPressed:
                        _downloading ? null : () => _downloadJobResult(job),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _downloading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded, size: 19),
                    label: Text(_downloading ? '正在下载…' : '下载新版本 .pptx'),
                  ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _savingToDrive ? null : () => _saveJobToDrive(job),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  icon: _savingToDrive
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.drive_folder_upload_rounded, size: 17),
                  label: Text(_savingToDrive ? '上传中…' : '存入微盘'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _startContinueFromJob(job),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withValues(alpha: 0.6)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  icon: const Icon(Icons.account_tree_rounded, size: 17),
                  label: const Text('基于此版本继续改'),
                ),
              ),
            ],
          ),
        ],
        if (job.status == 'failed' && job.error.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: errorColor.withValues(alpha: isDark ? 0.14 : 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: errorColor.withValues(alpha: 0.35)),
            ),
            child: Text(
              job.error,
              style: TextStyle(fontSize: 12.5, color: textPrimary, height: 1.4),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            if (!job.isTerminal)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _cancelJob,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('取消任务'),
                ),
              )
            else ...[
              if (job.canRetry) ...[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _retrying ? null : () => _retryJob(job),
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: _retrying
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(_retrying ? '正在重试…' : '一键重试（免重传）'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() {
                    _activeJob = null;
                    _parentJob = null;
                  }),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('新建任务'),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildHistoryView({
    required Color cardBg,
    required Color border,
    required Color muted,
    required Color textPrimary,
    required Color accent,
    required bool isDark,
  }) {
    if (_loadingHistory) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_recentJobs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history_toggle_off_rounded, size: 40, color: muted),
              const SizedBox(height: 10),
              Text('暂无历史任务', style: TextStyle(fontSize: 14, color: muted)),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => setState(() => _showHistory = false),
                style: FilledButton.styleFrom(backgroundColor: accent),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('发起第一个 DSH 任务'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshHistory,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        itemCount: _recentJobs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, idx) {
          final job = _recentJobs[idx];
          final statusColor = job.isSucceeded
              ? const Color(0xFF10B981)
              : job.status == 'failed'
              ? const Color(0xFFEF4444)
              : job.status == 'cancelled'
              ? muted
              : accent;
          final statusLabel = job.isSucceeded
              ? '已完成'
              : job.status == 'failed'
              ? '失败'
              : job.status == 'cancelled'
              ? '已取消'
              : job.status == 'queued'
              ? '排队中'
              : '执行中';
          final title = job.fileName.isNotEmpty
              ? job.fileName
              : (job.sourceFileName.isNotEmpty ? job.sourceFileName : job.jobId);

          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              setState(() {
                _activeJob = job;
                _showHistory = false;
              });
              if (!job.isTerminal) _startPolling(job.jobId);
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: !job.isTerminal
                      ? accent.withValues(alpha: 0.5)
                      : border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: border.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'v${job.version}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      if (job.elapsedMs > 0)
                        Text(
                          _formatElapsed(job.elapsedMs),
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                    ],
                  ),
                  if (job.instruction.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      job.instruction,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted, height: 1.35),
                    ),
                  ],
                  if (job.canRetry) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _retrying ? null : () => _retryJob(job),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: accent,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('一键重试（免重传）', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                  if (job.isSucceeded) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (job.hasPreview)
                          TextButton.icon(
                            onPressed: () => _openJobPreview(job),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: accent,
                            ),
                            icon: const Icon(Icons.visibility_rounded, size: 15),
                            label: const Text('预览', style: TextStyle(fontSize: 12)),
                          ),
                        TextButton.icon(
                          onPressed: () => _downloadJobResult(job),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: accent,
                          ),
                          icon: const Icon(Icons.download_rounded, size: 15),
                          label: const Text('下载', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed: () => _saveJobToDrive(job),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: textPrimary,
                          ),
                          icon: const Icon(Icons.drive_folder_upload_rounded,
                              size: 15),
                          label: const Text('微盘', style: TextStyle(fontSize: 12)),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _startContinueFromJob(job),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: accent,
                          ),
                          icon: const Icon(Icons.account_tree_rounded, size: 15),
                          label: const Text('继续改', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomBar(Color border, Color accent, Color muted) {
    final hasSource =
        _parentJob != null || (_pickedBytes != null && _pickedFileName != null);
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 46,
        child: FilledButton.icon(
          onPressed: _submitting ? null : _submitPptEdit,
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  hasSource
                      ? Icons.rocket_launch_rounded
                      : Icons.auto_awesome_rounded,
                  size: 18,
                ),
          label: Text(
            _submitting
                ? '正在提交…'
                : _parentJob != null
                ? '基于 v${_parentJob!.version} 提交到 DSH 续改'
                : hasSource
                ? '提交到 DSH 局部精修'
                : '由 DSH 从零生成 PPT',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _TurtleProHtmlPreviewPage extends StatefulWidget {
  const _TurtleProHtmlPreviewPage({
    required this.title,
    required this.loadHtml,
    required this.onDownloadPptx,
    required this.onSaveToDrive,
    this.isDialog = false,
  });

  final String title;
  final Future<String> Function() loadHtml;
  final VoidCallback onDownloadPptx;
  final VoidCallback onSaveToDrive;
  final bool isDialog;

  @override
  State<_TurtleProHtmlPreviewPage> createState() =>
      _TurtleProHtmlPreviewPageState();
}

class _TurtleProHtmlPreviewPageState extends State<_TurtleProHtmlPreviewPage> {
  String? _html;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final h = await widget.loadHtml();
      if (!mounted) return;
      setState(() {
        _html = h;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isDialog,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: '下载原生 .pptx',
            icon: const Icon(Icons.download_rounded, size: 19),
            onPressed: widget.onDownloadPptx,
          ),
          IconButton(
            tooltip: '存入微盘',
            icon: const Icon(Icons.drive_folder_upload_rounded, size: 19),
            onPressed: widget.onSaveToDrive,
          ),
          if (widget.isDialog)
            IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('加载预览失败：$_error'),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const Text('重试')),
                ],
              ),
            )
          : kIsWeb
          ? const Center(child: Text('请点击右上角下载原生 .pptx 查看'))
          : InAppWebView(
              initialData: InAppWebViewInitialData(data: _html ?? ''),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: false,
                transparentBackground: false,
              ),
            ),
    );
  }
}

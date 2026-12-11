import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../auth/auth_session.dart';
import '../chat/native_audio_recorder.dart';

import 'meeting_audio_converter.dart';
import 'meeting_upload_storage.dart';
import 'native_meeting_models.dart';
import 'native_meeting_service.dart';

bool meetingUploadAccepted(MeetingUploadJob job, NativeMeetingDetail detail) {
  if (detail.meetingId != job.meetingId ||
      detail.audioObjectKey.trim().isEmpty) {
    return false;
  }
  final status = detail.status.trim().toUpperCase();
  if (job.generate) {
    return const {
      'TRANSCRIBING',
      'GENERATING',
      'GENERATED',
      'COMPLETED',
      'DONE',
      'SUCCESS',
      'FAILED',
    }.contains(status);
  }
  return const {
    'DRAFT',
    'TRANSCRIBING',
    'GENERATING',
    'GENERATED',
    'COMPLETED',
    'DONE',
    'SUCCESS',
    'FAILED',
  }.contains(status);
}

@visibleForTesting
bool meetingShouldCheckServerAcceptance(MeetingUploadJob job) =>
    job.meetingId > 0 &&
    (job.phase == MeetingUploadPhase.uploading ||
        job.phase == MeetingUploadPhase.attaching);

/// The global island represents a running transfer, not a queued/offline job.
@visibleForTesting
bool meetingHasRunningUploads(
  Iterable<MeetingUploadJob> jobs,
  Set<int> runningMeetingIds,
  int userId,
) => jobs.any(
  (job) =>
      (job.userId == userId || job.userId <= 0) &&
      runningMeetingIds.contains(job.meetingId) &&
      (job.phase == MeetingUploadPhase.uploading ||
          job.phase == MeetingUploadPhase.attaching),
);

/// 创建会议或上传因断网失败时，录音应留在本机等待重试。
bool meetingSaveFailureIsOffline(Object error) {
  if (error is SocketException ||
      error is http.ClientException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('connection refused') ||
      text.contains('connection reset') ||
      text.contains('connection abort') ||
      text.contains('connection closed') ||
      text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('network error');
}

/// 会议录音后台上传：先落盘本地录音，再创建会议记录并后台上传绑定 draft/upload。
/// 没网时保留本地文件和离线草稿，联网后自动创建会议并上传。
class MeetingUploadCoordinator extends ChangeNotifier {
  MeetingUploadCoordinator._();

  static final MeetingUploadCoordinator instance = MeetingUploadCoordinator._();

  static const int _maxRetries = 8;
  static const Duration _pendingWatchdogDelay = Duration(seconds: 15);
  static const MethodChannel _androidUploadChannel = MethodChannel(
    'dunes/meeting_audio',
  );

  AuthSession? _session;
  NativeMeetingService? _service;
  List<MeetingUploadJob> _jobs = const [];
  final Set<int> _runningMeetingIds = <int>{};
  bool _androidFgRunning = false;
  int _lastFgProgress = -2;
  String _lastFgTitle = '';

  @override
  void notifyListeners() {
    super.notifyListeners();
    _syncAndroidForegroundUploadService();
  }

  void _syncAndroidForegroundUploadService() {
    if (kIsWeb || !Platform.isAndroid) return;
    final active = _jobs
        .where(
          (job) =>
              job.phase == MeetingUploadPhase.uploading ||
              job.phase == MeetingUploadPhase.attaching,
        )
        .toList(growable: false);
    if (active.isEmpty) {
      if (!_androidFgRunning) return;
      _androidFgRunning = false;
      _lastFgProgress = -2;
      _lastFgTitle = '';
      unawaited(
        _androidUploadChannel
            .invokeMethod<void>('stopUploadForeground')
            .catchError((_) {}),
      );
      return;
    }
    final primary = active.first;
    final title = active.length > 1
        ? '正在后台上传 ${active.length} 条会议录音'
        : (primary.title.trim().isNotEmpty
              ? '上传会议录音：${primary.title.trim()}'
              : '正在上传会议录音');
    final progress = primary.phase == MeetingUploadPhase.attaching
        ? 100
        : primary.uploadProgressPercent;
    if (_androidFgRunning &&
        _lastFgTitle == title &&
        (progress - _lastFgProgress).abs() < 2 &&
        progress < 100) {
      return;
    }
    _androidFgRunning = true;
    _lastFgTitle = title;
    _lastFgProgress = progress;
    unawaited(
      _androidUploadChannel
          .invokeMethod<void>('startUploadForeground', <String, dynamic>{
            'title': title,
            'progress': progress,
          })
          .catchError((_) {}),
    );
  }

  /// 已上传完、已丢弃或离线草稿转正前的旧 id。读盘拿到的旧数据不能把它们复活。
  final Set<int> _retiredMeetingIds = <int>{};
  Timer? _retryTimer;

  List<MeetingUploadJob> get jobs => List.unmodifiable(_jobs);

  void attach(AuthSession session) {
    final resolved = _resolveSessionUserId(session);
    final previousUserId = _session?.userId ?? 0;
    _session = resolved;
    _service = NativeMeetingService(session: resolved);
    if (previousUserId != resolved.userId) {
      unawaited(_reloadJobs().then((_) => _drainUploadWorker()));
      return;
    }
    unawaited(_ensureWorkerStarted());
  }

  Future<void> _ensureWorkerStarted() async {
    if (_jobs.isEmpty) {
      await _reloadJobs();
    }
    await _drainUploadWorker();
  }

  AuthSession _resolveSessionUserId(AuthSession session) {
    if (session.userId > 0) return session;
    final reparsed = AuthSession.fromJwt(
      phone: session.phone,
      userId: 0,
      token: session.token,
      apiBase: session.apiBase,
    );
    if (reparsed.userId <= 0) return session;
    return session.copyWith(userId: reparsed.userId);
  }

  int _effectiveUserId(int userId) {
    if (userId > 0) return userId;
    final session = _session;
    if (session == null) return userId;
    return _resolveSessionUserId(session).userId;
  }

  MeetingUploadJob? jobForMeeting(int meetingId) {
    if (meetingId == 0) return null;
    final idx = _indexOfJob(meetingId);
    if (idx < 0) return null;
    return _jobs[idx];
  }

  bool isUploadingMeeting(int meetingId) {
    final job = jobForMeeting(meetingId);
    return job?.isActive ?? false;
  }

  bool get hasActiveUploads => meetingHasRunningUploads(
    _jobs,
    _runningMeetingIds,
    _effectiveUserId(_session?.userId ?? 0),
  );

  Future<void> resumePending() async {
    await _reloadJobs();
    await _drainUploadWorker();
  }

  Future<int> enqueue({
    required AuthSession session,
    required String title,
    required String meetingDate,
    required String sourceFilePath,
    required bool generate,
    int recordingDurationSeconds = 0,
  }) async {
    attach(session);
    final svc = _service!;
    final userId = _effectiveUserId(session.userId);
    final trimmedTitle = title.trim().isEmpty ? '未命名会议' : title.trim();
    final src = sourceFilePath.trim();
    if (src.isEmpty) {
      throw Exception('录音文件不存在');
    }
    final srcFile = File(src);
    if (!await srcFile.exists()) {
      debugPrint('MeetingUpload enqueue missing source path=$src');
      throw Exception('录音文件不存在');
    }
    debugPrint(
      'MeetingUpload enqueue source=$src bytes=${await srcFile.length()}',
    );

    // 先落盘到 Documents，再创建服务端记录，避免「有草稿无录音」。
    // 使用 copy 保留源文件：创建失败时可重试，且不破坏创建页持有的路径。
    final stagingPath = await _persistLocalCopy(
      meetingId: 0,
      sourcePath: src,
      move: false,
    );

    var meetingId = 0;
    var destPath = stagingPath;
    var jobQueued = false;
    try {
      meetingId = await svc.createMeeting(
        title: trimmedTitle,
        meetingDate: meetingDate,
      );
      if (meetingId <= 0) {
        throw Exception('创建会议记录失败，请重试');
      }

      destPath = await _renamePersistedCopy(
        stagingPath: stagingPath,
        meetingId: meetingId,
      );

      final job = MeetingUploadJob(
        meetingId: meetingId,
        userId: userId,
        localFilePath: destPath,
        sourceFilePath: src,
        title: trimmedTitle,
        meetingDate: meetingDate,
        generate: generate,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        phase: MeetingUploadPhase.uploading,
        recordingDurationSeconds: recordingDurationSeconds.clamp(
          0,
          24 * 60 * 60,
        ),
      );
      _jobs = <MeetingUploadJob>[..._jobs, job];
      _runningMeetingIds.add(meetingId);
      await MeetingUploadStorage.save(userId, _jobs);
      jobQueued = true;
      await NativeAudioRecorder.instance.acknowledgeSavedRecording(src);
      _schedulePendingWatchdog(meetingId);
      unawaited(_startJob(meetingId, alreadyClaimed: true));
      notifyListeners();
      return meetingId;
    } catch (e) {
      if (!jobQueued && meetingId <= 0 && meetingSaveFailureIsOffline(e)) {
        final localId = _allocateLocalMeetingId();
        final job = MeetingUploadJob(
          meetingId: localId,
          userId: userId,
          localFilePath: stagingPath,
          sourceFilePath: src,
          title: trimmedTitle,
          meetingDate: meetingDate,
          generate: generate,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          phase: MeetingUploadPhase.pending,
          recordingDurationSeconds: recordingDurationSeconds.clamp(
            0,
            24 * 60 * 60,
          ),
          error: '网络不可用，已保存在本机',
        );
        _jobs = <MeetingUploadJob>[..._jobs, job];
        await MeetingUploadStorage.save(userId, _jobs);
        await NativeAudioRecorder.instance.acknowledgeSavedRecording(src);
        notifyListeners();
        _scheduleRetryTimer();
        return localId;
      }
      if (!jobQueued) {
        _runningMeetingIds.remove(meetingId);
        await _deleteLocalFile(stagingPath);
        if (destPath != stagingPath) {
          await _deleteLocalFile(destPath);
        }
        if (meetingId > 0) {
          _retiredMeetingIds.add(meetingId);
          _jobs = _jobs
              .where((job) => job.meetingId != meetingId)
              .toList(growable: false);
          try {
            await MeetingUploadStorage.save(userId, _jobs);
          } catch (_) {}
          try {
            await svc.deleteMeeting(meetingId);
          } catch (_) {}
          notifyListeners();
        }
      }
      rethrow;
    }
  }

  Future<void> _startJob(int meetingId, {bool alreadyClaimed = false}) async {
    if (alreadyClaimed) {
      _runningMeetingIds.add(meetingId);
    } else if (!_runningMeetingIds.add(meetingId)) {
      return;
    }
    try {
      final idx = _indexOfJob(meetingId);
      if (idx < 0) return;
      final job = _jobs[idx];
      if (!job.isActive) return;
      if (job.phase != MeetingUploadPhase.pending &&
          job.phase != MeetingUploadPhase.uploading) {
        return;
      }
      await _runJob(
        idx,
        onMeetingIdChanged: (nextId) {
          _runningMeetingIds.remove(meetingId);
          meetingId = nextId;
          _runningMeetingIds.add(meetingId);
        },
      );
    } finally {
      _runningMeetingIds.remove(meetingId);
      _scheduleRetryTimer();
      notifyListeners();
    }
  }

  /// 丢掉尚未上传的本机草稿，并删除本地录音文件。
  Future<void> discardOfflineDraft(int meetingId) async {
    if (meetingId >= 0) return;
    final idx = _indexOfJob(meetingId);
    if (idx < 0) return;
    final job = _jobs[idx];
    _runningMeetingIds.remove(meetingId);
    _retiredMeetingIds.add(meetingId);
    await _deleteLocalFile(job.localFilePath);
    _jobs = List<MeetingUploadJob>.from(_jobs)..removeAt(idx);
    await _persistJobs();
    notifyListeners();
  }

  Future<void> retry(int meetingId) async {
    final idx = _indexOfJob(meetingId);
    if (idx < 0) return;
    final job = _jobs[idx];
    _jobs = List<MeetingUploadJob>.from(_jobs)
      ..[idx] = job.copyWith(
        phase: MeetingUploadPhase.pending,
        uploadProgressPercent: 0,
        retryCount: 0,
        clearError: true,
      );
    await _persistJobs();
    notifyListeners();
    await _drainUploadWorker();
  }

  Future<void> _reloadJobs() async {
    final userId = _effectiveUserId(_session?.userId ?? 0);
    if (userId <= 0) {
      _jobs = const [];
      return;
    }
    final loaded = await MeetingUploadStorage.load(userId);
    // 读盘期间内存里的任务可能已经更新（换了文件路径、离线草稿已转正、已上传完）。
    // 同一任务以内存为准；已退役的 id 不能被读到的旧数据复活。
    final memoryById = <int, MeetingUploadJob>{
      for (final job in _jobs)
        if (_jobBelongsToUser(job, userId)) job.meetingId: job,
    };
    final loadedIds = loaded.map((job) => job.meetingId).toSet();
    final memoryExtra = _jobs
        .where(
          (job) =>
              _jobBelongsToUser(job, userId) &&
              job.phase != MeetingUploadPhase.done &&
              !loadedIds.contains(job.meetingId),
        )
        .toList(growable: false);
    _jobs = <MeetingUploadJob>[
      ...loaded
          .where((job) => !_retiredMeetingIds.contains(job.meetingId))
          .map((job) => memoryById[job.meetingId] ?? job)
          .where((job) => job.phase != MeetingUploadPhase.done)
          .map((job) => _normalizeJobUserId(job, userId)),
      ...memoryExtra
          .where((job) => !_retiredMeetingIds.contains(job.meetingId))
          .map((job) => _normalizeJobUserId(job, userId)),
    ];
    for (var i = 0; i < _jobs.length; i++) {
      final job = _jobs[i];
      if (_runningMeetingIds.contains(job.meetingId)) continue;
      if (job.phase == MeetingUploadPhase.uploading ||
          job.phase == MeetingUploadPhase.attaching) {
        _jobs = List<MeetingUploadJob>.from(_jobs)
          ..[i] = job.copyWith(phase: MeetingUploadPhase.pending);
      }
    }
    await _persistJobs();
    notifyListeners();
  }

  Future<void> _drainUploadWorker() async {
    if (_service == null || _session == null) return;
    final userId = _effectiveUserId(_session?.userId ?? 0);
    final ids = _jobs
        .where(
          (job) =>
              _jobBelongsToUser(job, userId) &&
              job.isActive &&
              !_runningMeetingIds.contains(job.meetingId) &&
              (job.phase == MeetingUploadPhase.pending ||
                  job.phase == MeetingUploadPhase.uploading),
        )
        .map((job) => job.meetingId)
        .toList(growable: false);
    for (final id in ids) {
      unawaited(_startJob(id));
    }
    _scheduleRetryTimer();
  }

  int _indexOfJob(int meetingId) {
    return _jobs.indexWhere((job) => job.meetingId == meetingId);
  }

  bool _jobBelongsToUser(MeetingUploadJob job, int userId) {
    if (userId <= 0) return job.userId <= 0;
    return job.userId == userId || job.userId <= 0;
  }

  MeetingUploadJob _normalizeJobUserId(MeetingUploadJob job, int userId) {
    if (userId <= 0 || job.userId == userId) return job;
    if (job.userId <= 0) {
      return job.copyWith(userId: userId);
    }
    return job;
  }

  int _allocateLocalMeetingId() {
    var id = -DateTime.now().millisecondsSinceEpoch;
    if (id == 0) id = -1;
    while (_jobs.any((job) => job.meetingId == id)) {
      id -= 1;
    }
    return id;
  }

  Future<void> _runJob(
    int index, {
    void Function(int meetingId)? onMeetingIdChanged,
  }) async {
    if (index < 0 || index >= _jobs.length) return;
    var job = _jobs[index];
    final svc = _service!;
    if (job.meetingId < 0) {
      try {
        final promoted = await _promoteOfflineDraft(index, svc);
        index = promoted.index;
        job = promoted.job;
        onMeetingIdChanged?.call(job.meetingId);
      } catch (e) {
        if (meetingSaveFailureIsOffline(e)) {
          await _markWaitingForNetwork(index, job);
          return;
        }
        await _markFailed(index, job, _stripError(e), permanent: false);
        return;
      }
    }
    if (await _retireIfAccepted(job, svc)) return;
    index = _indexOfJob(job.meetingId);
    if (index < 0 || _service != svc) return;
    job = _jobs[index];
    if (!await File(job.localFilePath).exists()) {
      final recovered = await _locateLocalAudio(job);
      debugPrint(
        'MeetingUpload missing file meetingId=${job.meetingId} '
        'path=${job.localFilePath} source=${job.sourceFilePath} '
        'recovered=$recovered',
      );
      if (recovered == null) {
        await _markFailed(index, job, '本地录音文件已丢失，请重新录制', permanent: true);
        return;
      }
      final recoveredIdx = _indexOfJob(job.meetingId);
      if (recoveredIdx < 0) return;
      index = recoveredIdx;
      job = _jobs[recoveredIdx].copyWith(localFilePath: recovered);
      _jobs = List<MeetingUploadJob>.from(_jobs)..[recoveredIdx] = job;
      await _persistJobs();
    }

    debugPrint(
      'MeetingUpload start meetingId=${job.meetingId} file=${job.localFilePath}',
    );

    try {
      job = job.copyWith(phase: MeetingUploadPhase.uploading, clearError: true);
      _jobs = List<MeetingUploadJob>.from(_jobs)..[index] = job;
      await _persistJobs();
      notifyListeners();
      // The server may have accepted a previous attempt even if its response
      // was lost. Reconcile while the current transfer is still in progress too.
      _scheduleServerAcceptanceCheck(job.meetingId, svc);

      final uploadPath = await _prepareJobUploadPath(index, job);
      final latestIdx = _indexOfJob(job.meetingId);
      if (latestIdx < 0) return;
      job = _jobs[latestIdx];

      final fileName = svc.filenameFromPath(uploadPath);
      final upload = await svc.uploadAudioFile(
        filePath: uploadPath,
        fileName: fileName,
        initialCheckpoint: job.multipartCheckpoint,
        onCheckpointChanged: (cp) => _saveMultipartCheckpoint(job.meetingId, cp),
        onCheckpointInvalidated: () => _clearMultipartCheckpoint(job.meetingId),
        onProgress: (progress) {
          _updateProgress(job.meetingId, progress);
        },
      );
      final audioObjectKey = (upload['objectKey'] ?? '').toString().trim();
      if (audioObjectKey.isEmpty) {
        throw Exception('录音上传失败，未获得文件标识');
      }
      final audioUrl = svc.readUploadUrlForAttach(upload, audioObjectKey);
      final contentType = svc.contentTypeForPath(uploadPath);
      final durationSeconds = await _resolveUploadDurationSeconds(
        svc: svc,
        uploadPath: uploadPath,
        recordingDurationSeconds: job.recordingDurationSeconds,
      );

      final attachIdx = _indexOfJob(job.meetingId);
      if (attachIdx < 0) return;
      job = _jobs[attachIdx].copyWith(
        phase: MeetingUploadPhase.attaching,
        uploadProgressPercent: 100,
        clearMultipartCheckpoint: true,
      );
      _jobs = List<MeetingUploadJob>.from(_jobs)..[attachIdx] = job;
      await _persistJobs();
      notifyListeners();

      if (job.generate) {
        await svc
            .confirmUpload(
              meetingId: job.meetingId,
              audioObjectKey: audioObjectKey,
              audioUrl: audioUrl,
              contentType: contentType,
              durationSeconds: durationSeconds,
            )
            .timeout(const Duration(seconds: 45));
      } else {
        await svc
            .saveDraftAudio(
              meetingId: job.meetingId,
              audioObjectKey: audioObjectKey,
              audioUrl: audioUrl,
              contentType: contentType,
              durationSeconds: durationSeconds,
            )
            .timeout(const Duration(seconds: 45));
      }

      // 上传成功后保留 App 本地录音，仅清掉后台上传任务。
      await _retireJob(job.meetingId);
    } catch (e) {
      if (await _retireIfAccepted(job, svc)) return;
      final latestIdx = _indexOfJob(job.meetingId);
      if (latestIdx < 0) return;
      final latest = _jobs[latestIdx];
      final message = _stripError(e);
      final permanent = latest.retryCount + 1 >= _maxRetries;
      await _markFailed(latestIdx, latest, message, permanent: permanent);
    }
  }

  Future<void> _saveMultipartCheckpoint(
    int meetingId,
    MeetingMultipartCheckpoint checkpoint,
  ) async {
    final index = _indexOfJob(meetingId);
    if (index < 0) return;
    _jobs = List<MeetingUploadJob>.from(_jobs)
      ..[index] = _jobs[index].copyWith(multipartCheckpoint: checkpoint);
    await _persistJobs();
  }

  Future<void> _clearMultipartCheckpoint(int meetingId) async {
    final index = _indexOfJob(meetingId);
    if (index < 0) return;
    _jobs = List<MeetingUploadJob>.from(_jobs)
      ..[index] = _jobs[index].copyWith(clearMultipartCheckpoint: true);
    await _persistJobs();
  }

  Future<void> _retireJob(int meetingId) async {
    final index = _indexOfJob(meetingId);
    if (index < 0) return;
    _retiredMeetingIds.add(meetingId);
    _jobs = List<MeetingUploadJob>.from(_jobs)..removeAt(index);
    notifyListeners();
    await _persistJobs();
  }

  Future<bool> _retireIfAccepted(
    MeetingUploadJob job,
    NativeMeetingService service,
  ) async {
    if (job.meetingId <= 0) return false;
    try {
      final detail = await service
          .fetchDetail(job.meetingId)
          .timeout(const Duration(seconds: 10));
      if (!meetingUploadAccepted(job, detail)) return false;
      if (_session?.userId != job.userId && job.userId > 0) return false;
      await _retireJob(job.meetingId);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _scheduleServerAcceptanceCheck(
    int meetingId,
    NativeMeetingService service,
  ) {
    Future<void>.delayed(const Duration(seconds: 10), () async {
      final index = _indexOfJob(meetingId);
      if (index < 0 || _service != service) return;
      final job = _jobs[index];
      if (!meetingShouldCheckServerAcceptance(job)) return;
      if (!await _retireIfAccepted(job, service)) {
        _scheduleServerAcceptanceCheck(meetingId, service);
      }
    });
  }

  Future<({int index, MeetingUploadJob job})> _promoteOfflineDraft(
    int index,
    NativeMeetingService svc,
  ) async {
    final current = _jobs[index];
    final oldId = current.meetingId;
    var stagingPath = current.localFilePath;
    if (!await File(stagingPath).exists()) {
      final recovered = await _locateLocalAudio(current);
      if (recovered == null) {
        throw Exception('本地录音文件已丢失，请重新录制');
      }
      stagingPath = recovered;
    }
    final meetingId = await svc.createMeeting(
      title: current.title,
      meetingDate: current.meetingDate,
    );
    if (meetingId <= 0) {
      throw Exception('创建会议记录失败，请重试');
    }
    final destPath = await _renamePersistedCopy(
      stagingPath: stagingPath,
      meetingId: meetingId,
    );
    // createMeeting 期间任务列表可能被重新读盘或追加，原来的下标不可靠。
    final latestIdx = _indexOfJob(oldId);
    final base = latestIdx >= 0 ? _jobs[latestIdx] : current;
    final promoted = base.copyWith(
      meetingId: meetingId,
      localFilePath: destPath,
      phase: MeetingUploadPhase.uploading,
      uploadProgressPercent: 0,
      clearError: true,
    );
    _retiredMeetingIds.add(oldId);
    _jobs = latestIdx >= 0
        ? (List<MeetingUploadJob>.from(_jobs)..[latestIdx] = promoted)
        : <MeetingUploadJob>[..._jobs, promoted];
    await _persistJobs();
    notifyListeners();
    return (index: _indexOfJob(meetingId), job: promoted);
  }

  Future<void> _markWaitingForNetwork(int index, MeetingUploadJob job) async {
    if (index < 0 || index >= _jobs.length) return;
    final next = job.copyWith(
      phase: MeetingUploadPhase.pending,
      uploadProgressPercent: 0,
      retryCount: 0,
      error: '网络不可用，已保存在本机',
    );
    _jobs = List<MeetingUploadJob>.from(_jobs)..[index] = next;
    await _persistJobs();
    notifyListeners();
    _scheduleRetryTimer();
  }

  Future<void> _markFailed(
    int index,
    MeetingUploadJob job,
    String message, {
    required bool permanent,
  }) async {
    if (index < 0 || index >= _jobs.length) return;
    final next = job.copyWith(
      phase: permanent ? MeetingUploadPhase.failed : MeetingUploadPhase.pending,
      uploadProgressPercent: permanent
          ? job.uploadProgressPercent
          : job.uploadProgressPercent,
      retryCount: job.retryCount + 1,
      error: message,
    );
    _jobs = List<MeetingUploadJob>.from(_jobs)..[index] = next;
    await _persistJobs();
    notifyListeners();
    debugPrint(
      'MeetingUpload failed meetingId=${job.meetingId} retry=${next.retryCount} permanent=$permanent error=$message',
    );
  }

  Future<int> _resolveUploadDurationSeconds({
    required NativeMeetingService svc,
    required String uploadPath,
    required int recordingDurationSeconds,
  }) async {
    final probed = await svc.resolveDurationSeconds(uploadPath);
    if (recordingDurationSeconds <= 0) return probed;
    if (probed <= 0) return recordingDurationSeconds;
    // 元数据时长优先；与录音计时偏差过大时取较小值，避免 inflated 估算。
    final delta = (probed - recordingDurationSeconds).abs();
    final tolerance = math.max(30, recordingDurationSeconds ~/ 10);
    if (delta <= tolerance) return probed;
    if (probed > recordingDurationSeconds * 2) {
      return recordingDurationSeconds;
    }
    return probed;
  }

  Future<String> _prepareJobUploadPath(int index, MeetingUploadJob job) async {
    final src = job.localFilePath.trim();
    if (src.isEmpty) return src;

    final normalized = src.replaceAll('\\', '/');
    final dot = normalized.lastIndexOf('.');
    final ext = dot >= 0 ? normalized.substring(dot).toLowerCase() : '';
    final destPath = ext == '.wav'
        ? '${normalized.substring(0, dot)}.m4a'.replaceAll(
            '/',
            Platform.pathSeparator,
          )
        : '${normalized}_compressed.m4a'.replaceAll(
            '/',
            Platform.pathSeparator,
          );

    final prepared = await MeetingAudioConverter.prepareForUpload(
      src,
      outputPath: destPath,
    );
    if (prepared == src) return src;

    if (prepared != destPath) {
      await _moveFile(prepared, destPath);
    }

    final latestIdx = _indexOfJob(job.meetingId);
    if (latestIdx >= 0) {
      final updated = _jobs[latestIdx].copyWith(localFilePath: destPath);
      _jobs = List<MeetingUploadJob>.from(_jobs)..[latestIdx] = updated;
      await _persistJobs();
      notifyListeners();
    }
    debugPrint(
      'MeetingUpload compressed meetingId=${job.meetingId} '
      '$src -> $destPath',
    );
    return destPath;
  }

  Future<String> _persistLocalCopy({
    required int meetingId,
    required String sourcePath,
    bool move = true,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/meeting_uploads');
    await dir.create(recursive: true);
    final normalized = sourcePath.replaceAll('\\', '/');
    final dot = normalized.lastIndexOf('.');
    final ext = dot >= 0 ? normalized.substring(dot) : '.wav';
    final idPart = meetingId > 0 ? '$meetingId' : 'pending';
    final destPath =
        '${dir.path}/meeting_${idPart}_${DateTime.now().millisecondsSinceEpoch}$ext';
    if (move) {
      await _moveFile(sourcePath, destPath);
    } else {
      await _copyFile(sourcePath, destPath);
    }
    return destPath;
  }

  Future<String> _renamePersistedCopy({
    required String stagingPath,
    required int meetingId,
  }) async {
    final normalized = stagingPath.replaceAll('\\', '/');
    final fileName = normalized.split('/').last;
    if (fileName.startsWith('meeting_${meetingId}_')) {
      return stagingPath;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/meeting_uploads');
    await dir.create(recursive: true);
    final dot = normalized.lastIndexOf('.');
    final ext = dot >= 0 ? normalized.substring(dot) : '.wav';
    final destPath =
        '${dir.path}/meeting_${meetingId}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await _moveFile(stagingPath, destPath);
    return destPath;
  }

  Future<void> _copyFile(String sourcePath, String destPath) async {
    if (sourcePath == destPath) return;
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw Exception('录音文件不存在');
    }
    final dest = File(destPath);
    if (await dest.exists()) {
      await dest.delete();
    }
    final raf = await src.open();
    final sink = dest.openWrite();
    try {
      const chunkSize = 64 * 1024;
      while (true) {
        final chunk = await raf.read(chunkSize);
        if (chunk.isEmpty) break;
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
      await raf.close();
    }
    final srcLen = await src.length();
    final destLen = await dest.exists() ? await dest.length() : -1;
    if (destLen != srcLen) {
      debugPrint(
        'MeetingUpload copy size mismatch $sourcePath($srcLen) -> $destPath($destLen)',
      );
      throw Exception('录音保存到本机不完整，请重试');
    }
  }

  /// 任务记录的文件不在时，按顺序找回：同名 m4a/wav、同一会议的其它拷贝、原生原始文件。
  Future<String?> _locateLocalAudio(MeetingUploadJob job) async {
    Future<bool> usable(String path) async {
      if (path.trim().isEmpty) return false;
      final f = File(path);
      return await f.exists() && await f.length() > 0;
    }

    final path = job.localFilePath.trim().replaceAll('\\', '/');
    if (path.isNotEmpty) {
      final dot = path.lastIndexOf('.');
      final slash = path.lastIndexOf('/');
      final candidates = <String>[
        if (dot > slash) '${path.substring(0, dot)}.m4a',
        if (dot > slash) '${path.substring(0, dot)}.wav',
        '${path}_compressed.m4a',
      ];
      for (final candidate in candidates) {
        if (candidate != path && await usable(candidate)) return candidate;
      }
    }

    if (job.meetingId > 0) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final dir = Directory('${docs.path}/meeting_uploads');
        if (await dir.exists()) {
          String? best;
          var bestSize = 0;
          await for (final entity in dir.list(followLinks: false)) {
            if (entity is! File) continue;
            final name = entity.path.replaceAll('\\', '/').split('/').last;
            if (!name.startsWith('meeting_${job.meetingId}_')) continue;
            final size = await entity.length();
            if (size > bestSize) {
              best = entity.path;
              bestSize = size;
            }
          }
          if (best != null) return best;
        }
      } catch (_) {}
    }

    final source = job.sourceFilePath.trim();
    if (await usable(source)) {
      try {
        return await _persistLocalCopy(
          meetingId: job.meetingId > 0 ? job.meetingId : 0,
          sourcePath: source,
          move: false,
        );
      } catch (_) {
        return source;
      }
    }
    return null;
  }

  Future<void> _moveFile(String sourcePath, String destPath) async {
    if (sourcePath == destPath) return;
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw Exception('录音文件不存在');
    }
    final dest = File(destPath);
    if (await dest.exists()) {
      await dest.delete();
    }
    try {
      await src.rename(destPath);
    } catch (_) {
      await src.copy(destPath);
      await src.delete();
    }
  }

  Future<void> _deleteLocalFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _persistJobs() async {
    final userId = _effectiveUserId(_session?.userId ?? 0);
    if (userId <= 0) return;
    await MeetingUploadStorage.save(userId, _jobs);
  }

  void _schedulePendingWatchdog(int meetingId) {
    Future<void>.delayed(_pendingWatchdogDelay, () async {
      final idx = _indexOfJob(meetingId);
      if (idx < 0) return;
      final job = _jobs[idx];
      if (!job.isActive) return;
      if (job.phase != MeetingUploadPhase.pending &&
          job.phase != MeetingUploadPhase.uploading) {
        return;
      }
      if (_runningMeetingIds.contains(meetingId)) return;
      debugPrint(
        'MeetingUpload watchdog re-kick meetingId=$meetingId retry=${job.retryCount}',
      );
      await _drainUploadWorker();
    });
  }

  void _scheduleRetryTimer() {
    _retryTimer?.cancel();
    final userId = _effectiveUserId(_session?.userId ?? 0);
    final hasPending = _jobs.any(
      (job) =>
          job.phase == MeetingUploadPhase.pending &&
          _jobBelongsToUser(job, userId),
    );
    if (!hasPending) return;
    final maxRetryCount = _jobs
        .where(
          (job) =>
              job.phase == MeetingUploadPhase.pending &&
              _jobBelongsToUser(job, userId),
        )
        .fold<int>(0, (prev, job) => math.max(prev, job.retryCount));
    final delaySeconds = maxRetryCount > 0 ? 20 + maxRetryCount * 5 : 30;
    final jitterMs = math.Random().nextInt(12000);
    _retryTimer = Timer(
      Duration(seconds: delaySeconds, milliseconds: jitterMs),
      () {
        unawaited(_drainUploadWorker());
      },
    );
  }

  String _stripError(Object e) {
    return e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  }

  void _updateProgress(int meetingId, double progress) {
    final idx = _indexOfJob(meetingId);
    if (idx < 0) return;
    final current = _jobs[idx];
    if (current.phase != MeetingUploadPhase.uploading) return;
    var nextPercent = (progress * 100).round().clamp(0, 100);
    if (progress > 0 && nextPercent == 0) {
      nextPercent = 1;
    }
    if (nextPercent == current.uploadProgressPercent) return;
    _jobs = List<MeetingUploadJob>.from(_jobs)
      ..[idx] = current.copyWith(uploadProgressPercent: nextPercent);
    notifyListeners();
    if (nextPercent % 5 == 0 || nextPercent >= 95) {
      unawaited(_persistJobs());
    }
  }
}

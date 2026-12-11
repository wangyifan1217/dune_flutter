import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum MeetingUploadPhase { pending, uploading, attaching, done, failed }

/// 分片上传断点记录：持久化 uploadId、objectKey 与已完成分片的 ETag，
/// 避免安卓切网/切后台后重置为 0% 从头重传。
class MeetingMultipartCheckpoint {
  const MeetingMultipartCheckpoint({
    required this.uploadId,
    required this.objectKey,
    required this.partSize,
    required this.fileSize,
    required this.filePath,
    this.uploadedParts = const <int, String>{},
  });

  final String uploadId;
  final String objectKey;
  final int partSize;
  final int fileSize;
  final String filePath;
  final Map<int, String> uploadedParts;

  bool matches({required String filePath, required int fileSize}) {
    return uploadId.trim().isNotEmpty &&
        objectKey.trim().isNotEmpty &&
        partSize > 0 &&
        this.filePath == filePath &&
        this.fileSize == fileSize;
  }

  MeetingMultipartCheckpoint copyWithPart(int partNumber, String etag) {
    return MeetingMultipartCheckpoint(
      uploadId: uploadId,
      objectKey: objectKey,
      partSize: partSize,
      fileSize: fileSize,
      filePath: filePath,
      uploadedParts: <int, String>{...uploadedParts, partNumber: etag},
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'uploadId': uploadId,
    'objectKey': objectKey,
    'partSize': partSize,
    'fileSize': fileSize,
    'filePath': filePath,
    'uploadedParts': <String, String>{
      for (final e in uploadedParts.entries) '${e.key}': e.value,
    },
  };

  static MeetingMultipartCheckpoint? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final uploadId = '${raw['uploadId'] ?? ''}'.trim();
    final objectKey = '${raw['objectKey'] ?? ''}'.trim();
    final partSize = (raw['partSize'] as num?)?.toInt() ?? 0;
    final fileSize = (raw['fileSize'] as num?)?.toInt() ?? 0;
    final filePath = '${raw['filePath'] ?? ''}'.trim();
    if (uploadId.isEmpty ||
        objectKey.isEmpty ||
        partSize <= 0 ||
        fileSize <= 0 ||
        filePath.isEmpty) {
      return null;
    }
    final parts = <int, String>{};
    final rawParts = raw['uploadedParts'];
    if (rawParts is Map) {
      for (final entry in rawParts.entries) {
        final numPart = int.tryParse('${entry.key}');
        final etag = '${entry.value ?? ''}'.trim();
        if (numPart != null && numPart > 0 && etag.isNotEmpty) {
          parts[numPart] = etag;
        }
      }
    }
    return MeetingMultipartCheckpoint(
      uploadId: uploadId,
      objectKey: objectKey,
      partSize: partSize,
      fileSize: fileSize,
      filePath: filePath,
      uploadedParts: parts,
    );
  }
}

class MeetingUploadJob {
  const MeetingUploadJob({
    required this.meetingId,
    required this.userId,
    required this.localFilePath,
    required this.title,
    required this.meetingDate,
    required this.generate,
    required this.createdAtMs,
    this.phase = MeetingUploadPhase.pending,
    this.uploadProgressPercent = 0,
    this.retryCount = 0,
    this.error,
    this.recordingDurationSeconds = 0,
    this.sourceFilePath = '',
    this.multipartCheckpoint,
  });

  final int meetingId;
  final int userId;
  final String localFilePath;
  final String title;
  final String meetingDate;
  final bool generate;
  final int createdAtMs;
  final MeetingUploadPhase phase;
  final int uploadProgressPercent;
  final int retryCount;
  final String? error;
  final int recordingDurationSeconds;

  /// 录音结束时原生层交出的原始文件。拷贝丢失时用它兜底，不参与上传。
  final String sourceFilePath;

  /// 大文件分片上传断点状态（完成后清空）。
  final MeetingMultipartCheckpoint? multipartCheckpoint;

  bool get isActive =>
      phase == MeetingUploadPhase.pending ||
      phase == MeetingUploadPhase.uploading ||
      phase == MeetingUploadPhase.attaching;

  MeetingUploadJob copyWith({
    int? meetingId,
    int? userId,
    MeetingUploadPhase? phase,
    int? uploadProgressPercent,
    int? retryCount,
    String? error,
    String? localFilePath,
    int? recordingDurationSeconds,
    String? sourceFilePath,
    MeetingMultipartCheckpoint? multipartCheckpoint,
    bool clearError = false,
    bool clearMultipartCheckpoint = false,
  }) {
    return MeetingUploadJob(
      meetingId: meetingId ?? this.meetingId,
      userId: userId ?? this.userId,
      localFilePath: localFilePath ?? this.localFilePath,
      title: title,
      meetingDate: meetingDate,
      generate: generate,
      createdAtMs: createdAtMs,
      phase: phase ?? this.phase,
      uploadProgressPercent: _clampPercent(
        uploadProgressPercent ?? this.uploadProgressPercent,
      ),
      retryCount: retryCount ?? this.retryCount,
      error: clearError ? null : (error ?? this.error),
      recordingDurationSeconds:
          recordingDurationSeconds ?? this.recordingDurationSeconds,
      sourceFilePath: sourceFilePath ?? this.sourceFilePath,
      multipartCheckpoint: clearMultipartCheckpoint
          ? null
          : (multipartCheckpoint ?? this.multipartCheckpoint),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'meetingId': meetingId,
    'userId': userId,
    'localFilePath': localFilePath,
    'title': title,
    'meetingDate': meetingDate,
    'generate': generate,
    'createdAtMs': createdAtMs,
    'phase': phase.name,
    'uploadProgressPercent': uploadProgressPercent,
    'retryCount': retryCount,
    'recordingDurationSeconds': recordingDurationSeconds,
    if (sourceFilePath.isNotEmpty) 'sourceFilePath': sourceFilePath,
    if (error != null && error!.isNotEmpty) 'error': error,
    if (multipartCheckpoint != null)
      'multipartCheckpoint': multipartCheckpoint!.toJson(),
  };

  factory MeetingUploadJob.fromJson(Map<String, dynamic> json) {
    final phaseRaw = (json['phase'] ?? 'pending').toString();
    return MeetingUploadJob(
      meetingId: (json['meetingId'] as num?)?.toInt() ?? 0,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      localFilePath: (json['localFilePath'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      meetingDate: (json['meetingDate'] ?? '').toString(),
      generate: json['generate'] == true,
      createdAtMs:
          (json['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      phase: MeetingUploadPhase.values.firstWhere(
        (e) => e.name == phaseRaw,
        orElse: () => MeetingUploadPhase.pending,
      ),
      uploadProgressPercent: _clampPercent(
        (json['uploadProgressPercent'] as num?)?.toInt() ?? 0,
      ),
      retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
      recordingDurationSeconds:
          (json['recordingDurationSeconds'] as num?)?.toInt() ?? 0,
      sourceFilePath: (json['sourceFilePath'] ?? '').toString(),
      error: (json['error'] ?? '').toString().trim().isEmpty
          ? null
          : (json['error'] ?? '').toString(),
      multipartCheckpoint: MeetingMultipartCheckpoint.fromJson(
        json['multipartCheckpoint'],
      ),
    );
  }

  static int _clampPercent(int value) {
    if (value < 0) return 0;
    if (value > 100) return 100;
    return value;
  }
}

/// 已创建的会议，或尚未创建、只存在本机的离线草稿（meetingId 为负数）。
bool meetingUploadJobIsPersistable(MeetingUploadJob job) {
  return job.meetingId != 0 && job.localFilePath.trim().isNotEmpty;
}

abstract final class MeetingUploadStorage {
  static const _keyPrefix = 'meeting_upload_queue_v1_';

  static String _key(int userId) => '$_keyPrefix$userId';

  static Future<List<MeetingUploadJob>> load(int userId) async {
    if (userId <= 0) return const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => MeetingUploadJob.fromJson(Map<String, dynamic>.from(e)))
          .where(meetingUploadJobIsPersistable)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(int userId, List<MeetingUploadJob> jobs) async {
    if (userId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    final payload = jobs.map((e) => e.toJson()).toList(growable: false);
    await prefs.setString(_key(userId), jsonEncode(payload));
  }
}

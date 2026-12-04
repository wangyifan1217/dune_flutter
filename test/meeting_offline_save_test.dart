import 'dart:io';

import 'package:dunes_app/features/meeting/meeting_upload_coordinator.dart';
import 'package:dunes_app/features/meeting/meeting_upload_storage.dart';
import 'package:dunes_app/features/meeting/native_meeting_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('上传确认丢失时根据服务端状态结束队列', () {
    const job = MeetingUploadJob(
      meetingId: 12,
      userId: 7,
      localFilePath: 'recording.m4a',
      title: '会议',
      meetingDate: '2026-11-30',
      generate: true,
      createdAtMs: 1,
    );
    NativeMeetingDetail detail(
      String status, {
      String key = 'audio/12.m4a',
      int id = 12,
    }) => NativeMeetingDetail(
      meetingId: id,
      title: '会议',
      meetingDate: '2026-11-30',
      createdAt: '',
      updatedAt: '',
      status: status,
      asrProgress: 100,
      audioDurationSeconds: 10,
      audioPlayUrl: '',
      audioObjectKey: key,
      summary: '',
      actionItems: const [],
      transcriptSegments: const [],
    );
    expect(meetingUploadAccepted(job, detail('GENERATED')), isTrue);
    expect(meetingUploadAccepted(job, detail('GENERATING')), isTrue);
    expect(meetingUploadAccepted(job, detail('FAILED')), isTrue);
    expect(meetingUploadAccepted(job, detail('DRAFT')), isFalse);
    expect(meetingUploadAccepted(job, detail('GENERATED', key: '')), isFalse);
    expect(meetingUploadAccepted(job, detail('GENERATED', id: 13)), isFalse);
    const draft = MeetingUploadJob(
      meetingId: 12,
      userId: 7,
      localFilePath: 'recording.m4a',
      title: '会议',
      meetingDate: '2026-11-30',
      generate: false,
      createdAtMs: 1,
    );
    expect(meetingUploadAccepted(draft, detail('DRAFT')), isTrue);
    expect(
      meetingShouldCheckServerAcceptance(
        job.copyWith(phase: MeetingUploadPhase.uploading),
      ),
      isTrue,
    );
    expect(
      meetingShouldCheckServerAcceptance(
        job.copyWith(phase: MeetingUploadPhase.attaching),
      ),
      isTrue,
    );
    expect(
      meetingShouldCheckServerAcceptance(
        job.copyWith(phase: MeetingUploadPhase.pending),
      ),
      isFalse,
    );
    expect(
      meetingShouldCheckServerAcceptance(
        job.copyWith(meetingId: -1, phase: MeetingUploadPhase.uploading),
      ),
      isFalse,
    );
  });
  test('offline failures keep a local meeting draft', () {
    expect(
      meetingSaveFailureIsOffline(const SocketException('Failed host lookup')),
      isTrue,
    );
    expect(
      meetingSaveFailureIsOffline(
        http.ClientException('Connection closed while receiving data'),
      ),
      isTrue,
    );
    expect(meetingSaveFailureIsOffline(Exception('请求失败(400)')), isFalse);
    expect(meetingSaveFailureIsOffline(Exception('创建会议记录失败，请重试')), isFalse);
  });

  test('offline drafts survive the upload queue', () {
    const job = MeetingUploadJob(
      meetingId: -42,
      userId: 7,
      localFilePath: '/tmp/meeting.m4a',
      title: '没网会议',
      meetingDate: '2026-10-25',
      generate: false,
      createdAtMs: 1,
      error: '网络不可用，已保存在本机',
    );

    expect(meetingUploadJobIsPersistable(job), isTrue);
    expect(
      meetingUploadJobIsPersistable(job.copyWith(localFilePath: '  ')),
      isFalse,
    );
    expect(meetingUploadJobIsPersistable(job.copyWith(meetingId: 0)), isFalse);

    final restored = MeetingUploadJob.fromJson(job.toJson());
    expect(restored.meetingId, -42);
    expect(restored.title, '没网会议');
    expect(restored.error, '网络不可用，已保存在本机');
    expect(restored.copyWith(meetingId: 9).meetingId, 9);
  });

  test('original recording path survives the upload queue', () {
    const job = MeetingUploadJob(
      meetingId: 12,
      userId: 0,
      localFilePath: '/docs/meeting_uploads/meeting_12_1.m4a',
      sourceFilePath: '/files/voice_recordings/voice-1.m4a',
      title: '周会',
      meetingDate: '2026-11-04',
      generate: true,
      createdAtMs: 1,
      recordingDurationSeconds: 60,
    );

    final restored = MeetingUploadJob.fromJson(job.toJson());
    expect(restored.sourceFilePath, '/files/voice_recordings/voice-1.m4a');
    final owned = restored.copyWith(userId: 7);
    expect(owned.userId, 7);
    expect(owned.sourceFilePath, '/files/voice_recordings/voice-1.m4a');
    expect(owned.recordingDurationSeconds, 60);
  });
}

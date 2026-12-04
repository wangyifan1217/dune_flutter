import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/meeting/meeting_upload_coordinator.dart';
import 'package:dunes_app/features/meeting/meeting_upload_storage.dart';

void main() {
  MeetingUploadJob job(MeetingUploadPhase phase, {int userId = 7}) =>
      MeetingUploadJob(
        meetingId: 12,
        userId: userId,
        localFilePath: '/recording.m4a',
        title: '会议',
        meetingDate: '2026-12-04',
        generate: false,
        createdAtMs: 1,
        phase: phase,
      );

  test('离线排队、失败或已完成都不显示正在上传', () {
    for (final phase in [
      MeetingUploadPhase.pending,
      MeetingUploadPhase.failed,
      MeetingUploadPhase.done,
    ]) {
      expect(meetingHasRunningUploads([job(phase)], {12}, 7), isFalse);
    }
  });
  test('只有当前用户实际运行中的上传或绑定才显示', () {
    expect(
      meetingHasRunningUploads([job(MeetingUploadPhase.uploading)], {12}, 7),
      isTrue,
    );
    expect(
      meetingHasRunningUploads([job(MeetingUploadPhase.attaching)], {12}, 7),
      isTrue,
    );
    expect(
      meetingHasRunningUploads([job(MeetingUploadPhase.uploading)], {}, 7),
      isFalse,
    );
    expect(
      meetingHasRunningUploads(
        [job(MeetingUploadPhase.uploading, userId: 8)],
        {12},
        7,
      ),
      isFalse,
    );
  });
}

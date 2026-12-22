import 'package:flutter/widgets.dart';

import '../auth/auth_session.dart';
import '../chat/file_download.dart';
import '../drive/native_drive_models.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_mac_model_api.dart';

class TurtleMacFileRef {
  const TurtleMacFileRef({required this.taskId, required this.name});

  final String taskId;
  final String name;

  String get baseName => name.split('/').last;
}

final RegExp _turtleMacFileUriRe = RegExp(
  r'dunes://turtle-mac-file/download\?([^\s\)]+)',
);

/// Extracts unique generated file references embedded in an assistant message.
List<TurtleMacFileRef> parseTurtleMacFilesFromMessage(String messageText) {
  final out = <TurtleMacFileRef>[];
  final seen = <String>{};
  for (final match in _turtleMacFileUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final taskId = (params['taskId'] ?? '').trim();
    final name = (params['name'] ?? '').trim();
    if (taskId.isEmpty || name.isEmpty) continue;
    final key = '$taskId/$name';
    if (seen.add(key)) {
      out.add(TurtleMacFileRef(taskId: taskId, name: name));
    }
  }
  return out;
}

/// Handles tapping a `dunes://turtle-mac-file/(download|drive)` link inside chat.
bool handleTurtleMacFileUri(
  BuildContext context,
  AuthSession session,
  Uri uri,
) {
  if (!uri.isScheme('dunes') || uri.host != 'turtle-mac-file') {
    return false;
  }
  final taskId = (uri.queryParameters['taskId'] ?? '').trim();
  final name = (uri.queryParameters['name'] ?? '').trim();
  if (taskId.isEmpty || name.isEmpty) return true;
  final ref = TurtleMacFileRef(taskId: taskId, name: name);
  final action = uri.path.replaceFirst(RegExp(r'^/+'), '');
  if (action == 'download') {
    saveTurtleMacFilesLocally(context, session, <TurtleMacFileRef>[ref]);
  } else if (action == 'drive') {
    saveTurtleMacFilesToDrive(context, session, <TurtleMacFileRef>[ref]);
  }
  return true;
}

/// Cross-platform download (iOS / Android / macOS / Windows / Web) via Dunes
/// shared file_download pipeline.
Future<void> saveTurtleMacFilesLocally(
  BuildContext context,
  AuthSession session,
  List<TurtleMacFileRef> files,
) async {
  if (files.isEmpty) return;
  final api = TurtleMacModelApi(session);
  try {
    showDunesToast(
      context,
      files.length == 1
          ? '正在下载 ${files.first.baseName}…'
          : '正在下载 ${files.length} 个文件…',
    );
    final savedPaths = <String>[];
    for (final f in files) {
      final downloaded = await api.downloadTaskFile(
        taskId: f.taskId,
        name: f.name,
      );
      final savedPath = await saveBytesAsFile(downloaded.bytes, f.baseName);
      if (savedPath != null && savedPath.isNotEmpty) {
        savedPaths.add(savedPath);
      }
    }
    if (!context.mounted) return;
    if (savedPaths.length == 1) {
      showDunesToast(context, '已保存 ${files.first.baseName}');
      try {
        await openLocalFile(savedPaths.first);
      } catch (_) {
        // Opening with system viewer is best-effort; file is already saved.
      }
    } else if (savedPaths.isNotEmpty) {
      showDunesToast(context, '已保存 ${savedPaths.length} 个文件到沙丘文件目录');
    } else {
      showDunesToast(context, '已开始下载');
    }
  } catch (e) {
    if (!context.mounted) return;
    showDunesToast(context, '下载失败：$e');
  }
}

Future<void> saveTurtleMacFilesToDrive(
  BuildContext context,
  AuthSession session,
  List<TurtleMacFileRef> files,
) async {
  if (files.isEmpty) return;
  final api = TurtleMacModelApi(session);
  final drive = NativeDriveService(session: session);
  try {
    showDunesToast(context, '正在上传到沙丘微盘…');
    final spaces = await drive.fetchSpaces();
    DriveSpace? target;
    for (final s in spaces) {
      if (s.kind.toLowerCase() == 'personal' && s.canEdit) {
        target = s;
        break;
      }
    }
    target ??= spaces
        .where((s) => s.canEdit)
        .cast<DriveSpace?>()
        .firstWhere((s) => s != null, orElse: () => null);
    if (target == null) {
      if (!context.mounted) return;
      showDunesToast(context, '未找到可写入的微盘空间');
      return;
    }

    var uploaded = 0;
    for (final f in files) {
      final downloaded = await api.downloadTaskFile(
        taskId: f.taskId,
        name: f.name,
      );
      await drive.uploadBytes(
        spaceId: target.id,
        bytes: downloaded.bytes,
        fileName: f.baseName,
        mimeType: downloaded.contentType,
      );
      uploaded++;
    }
    if (!context.mounted) return;
    final label = uploaded == 1 ? files.first.baseName : '$uploaded 个文件';
    showDunesToast(context, '已存入微盘「${target.name}」：$label');
  } catch (e) {
    if (!context.mounted) return;
    showDunesToast(context, '存入微盘失败：$e');
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../chat/file_download.dart';
import '../drive/native_drive_models.dart';
import '../drive/native_drive_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_mac_model_api.dart';

/// Shared writable WebView2 environment on Windows so `InAppWebView` never fails
/// due to read-only install directories or missing profile initialization.
Future<WebViewEnvironment?>? _windowsWebViewEnvFuture;

Future<WebViewEnvironment?> _ensureWindowsWebViewEnvironment() {
  if (kIsWeb || !Platform.isWindows) return Future<WebViewEnvironment?>.value();
  return _windowsWebViewEnvFuture ??= _createWindowsWebViewEnvironment();
}

Future<WebViewEnvironment?> _createWindowsWebViewEnvironment() async {
  try {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(
      '${support.path}${Platform.pathSeparator}dunes_webview2',
    );
    await dir.create(recursive: true);
    return await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(userDataFolder: dir.path),
    );
  } catch (_) {
    _windowsWebViewEnvFuture = null;
    return null;
  }
}

class TurtleMacFileRef {
  const TurtleMacFileRef({
    required this.taskId,
    required this.name,
    this.sizeLabel = '',
    this.isBpStudio = false,
    this.isDocRender = false,
    this.version,
    this.pendingJobId,
  });

  /// For `turtle-mac-file` this is `taskId`; for `bp-file` / `doc-file` this
  /// is `fileId` (or `jobId` while [isPendingJob] is true).
  final String taskId;
  final String name;
  final String sizeLabel;
  final bool isBpStudio;
  final bool isDocRender;
  final int? version;
  final String? pendingJobId;

  bool get isServerRendered => isBpStudio || isDocRender;

  String get serverApiPrefix =>
      isDocRender ? '/qianji/docrender' : '/qianji/bpstudio';

  bool get isPendingJob =>
      pendingJobId != null && pendingJobId!.trim().isNotEmpty;

  String get baseName => name.split('/').last;

  String get ext {
    final base = baseName;
    final dot = base.lastIndexOf('.');
    if (dot <= 0 || dot >= base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  bool get isHtml => ext == 'html' || ext == 'htm';

  bool get isImage =>
      const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp', 'svg'}.contains(ext);

  String get shortTag {
    switch (ext) {
      case 'html':
      case 'htm':
        return 'HTML';
      case 'pdf':
        return 'PDF';
      case 'pptx':
      case 'ppt':
        return 'PPT';
      case 'xlsx':
      case 'xls':
        return 'XLS';
      case 'csv':
        return 'CSV';
      case 'docx':
      case 'doc':
        return 'DOC';
      case 'md':
      case 'markdown':
        return 'MD';
      case 'json':
        return 'JSON';
      case 'zip':
      case 'tar':
      case 'gz':
        return 'ZIP';
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'gif':
      case 'svg':
        return 'IMG';
      default:
        return ext.isEmpty
            ? 'FILE'
            : (ext.length <= 4
                  ? ext.toUpperCase()
                  : ext.substring(0, 4).toUpperCase());
    }
  }

  String get typeLabel {
    switch (ext) {
      case 'html':
      case 'htm':
        return 'HTML 交互页面';
      case 'pdf':
        return 'PDF 文档';
      case 'pptx':
      case 'ppt':
        return 'PPT 演示文稿';
      case 'xlsx':
      case 'xls':
      case 'csv':
        return '表格文件';
      case 'docx':
      case 'doc':
        return 'Word 文档';
      case 'md':
      case 'markdown':
        return 'Markdown 文档';
      case 'json':
        return 'JSON 数据';
      case 'zip':
      case 'tar':
      case 'gz':
        return '压缩包';
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'gif':
      case 'svg':
        return '图片';
      case 'txt':
        return '文本文件';
      default:
        return ext.isEmpty ? '生成文件' : '${ext.toUpperCase()} 文件';
    }
  }
}

final RegExp _turtleMacFileLineRe = RegExp(
  r'-\s+`[^`]+`(?:（([^）]+)）)?[^\r\n]*dunes://turtle-mac-file/download\?([^\s\)]+)',
);

final RegExp _turtleMacFileUriRe = RegExp(
  r'dunes://turtle-mac-file/download\?([^\s\)]+)',
);

final RegExp _bpFileUriRe = RegExp(r'dunes://bp-file/download\?([^\s\)]+)');

final RegExp _bpJobUriRe = RegExp(r'dunes://bp-file/job\?([^\s\)]+)');

final RegExp _docFileUriRe = RegExp(r'dunes://doc-file/download\?([^\s\)]+)');

final RegExp _docJobUriRe = RegExp(r'dunes://doc-file/job\?([^\s\)]+)');

class RenderStatusError implements Exception {
  const RenderStatusError(this.status);
  final int status;
  String get message => switch (status) {
    401 => '登录已过期，请重新登录',
    403 => '当前账号无权访问这个文件',
    404 || 410 => '未找到任务或文件已过期，请重新生成',
    _ => '查询进度失败（HTTP $status）',
  };
}

Future<void> retryRenderJob(
  AuthSession session,
  String jobId, {
  required bool isDocRender,
}) async {
  final prefix = isDocRender ? '/qianji/docrender' : '/qianji/bpstudio';
  final response = await dunesHttpPost(
    session,
    '$prefix/jobs/${Uri.encodeComponent(jobId)}',
  ).timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) throw RenderStatusError(response.statusCode);
}

/// Polls a background BP/DocRender job status.
Future<Map<String, dynamic>> fetchBpRenderJobStatus(
  AuthSession session,
  String jobId, {
  bool isDocRender = false,
}) async {
  final prefix = isDocRender ? '/qianji/docrender' : '/qianji/bpstudio';
  final resp = await dunesHttpGet(
    session,
    '$prefix/jobs/${Uri.encodeComponent(jobId)}',
  ).timeout(const Duration(seconds: 15));
  if (resp.statusCode != 200) {
    throw RenderStatusError(resp.statusCode);
  }
  final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
  if (decoded is Map<String, dynamic>) {
    final data = decoded['data'];
    if (data is Map<String, dynamic>) return data;
    return decoded;
  }
  return const <String, dynamic>{};
}

/// Cancels a pending or running background BP/DocRender job.
Future<String> cancelBpRenderJob(
  AuthSession session,
  String jobId, {
  bool isDocRender = false,
}) async {
  final prefix = isDocRender ? '/qianji/docrender' : '/qianji/bpstudio';
  final response = await dunesHttpDelete(
    session,
    '$prefix/jobs/${Uri.encodeComponent(jobId)}',
  ).timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) throw RenderStatusError(response.statusCode);
  final json = jsonDecode(utf8.decode(response.bodyBytes));
  return ((json['data'] ?? json)['status'] ?? '').toString();
}

Future<({Uint8List bytes, String contentType})> _downloadGeneratedFile(
  AuthSession session,
  TurtleMacFileRef ref,
) async {
  if (ref.isServerRendered) {
    final resp = await dunesHttpGet(
      session,
      '${ref.serverApiPrefix}/files/${Uri.encodeComponent(ref.taskId)}',
    ).timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      throw Exception('下载失败（HTTP ${resp.statusCode}）');
    }
    final ct = (resp.headers['content-type'] ?? 'application/octet-stream')
        .trim();
    return (bytes: resp.bodyBytes, contentType: ct);
  }
  final downloaded = await TurtleMacModelApi(session)
      .downloadTaskFile(taskId: ref.taskId, name: ref.name);
  return (bytes: downloaded.bytes, contentType: downloaded.contentType);
}

/// Extracts unique generated file references embedded in an assistant message,
/// supporting both `dunes://turtle-mac-file/...` and `dunes://bp-file/...`.
List<TurtleMacFileRef> parseTurtleMacFilesFromMessage(String messageText) {
  final sizeByKey = <String, String>{};
  for (final match in _turtleMacFileLineRe.allMatches(messageText)) {
    final size = (match.group(1) ?? '').trim();
    final query = match.group(2) ?? '';
    if (size.isEmpty) continue;
    final params = Uri.splitQueryString(query);
    final taskId = (params['taskId'] ?? '').trim();
    final name = (params['name'] ?? '').trim();
    if (taskId.isNotEmpty && name.isNotEmpty) {
      sizeByKey['$taskId/$name'] = size;
    }
  }

  final out = <TurtleMacFileRef>[];
  final seen = <String>{};
  for (final match in _turtleMacFileUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final taskId = (params['taskId'] ?? '').trim();
    final name = (params['name'] ?? '').trim();
    if (taskId.isEmpty || name.isEmpty) continue;
    final key = 'mac:$taskId/$name';
    if (seen.add(key)) {
      out.add(
        TurtleMacFileRef(
          taskId: taskId,
          name: name,
          sizeLabel: sizeByKey['$taskId/$name'] ?? '',
        ),
      );
    }
  }
  for (final match in _bpFileUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final fileId = (params['fileId'] ?? '').trim();
    final name = (params['name'] ?? '').trim();
    final size = (params['size'] ?? '').trim();
    if (fileId.isEmpty || name.isEmpty) continue;
    final key = 'bp:$fileId/$name';
    if (seen.add(key)) {
      out.add(
        TurtleMacFileRef(
          taskId: fileId,
          name: name,
          sizeLabel: size,
          isBpStudio: true,
        ),
      );
    }
  }
  for (final match in _bpJobUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final jobId = (params['jobId'] ?? '').trim();
    final format = (params['format'] ?? 'pptx').trim().toLowerCase();
    if (jobId.isEmpty) continue;
    final key = 'bpjob:$jobId';
    if (seen.add(key)) {
      out.add(
        TurtleMacFileRef(
          taskId: jobId,
          name: '生成中.$format',
          isBpStudio: true,
          pendingJobId: jobId,
        ),
      );
    }
  }
  for (final match in _docFileUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final fileId = (params['fileId'] ?? '').trim();
    final name = (params['name'] ?? '').trim();
    final size = (params['size'] ?? '').trim();
    final ver = int.tryParse((params['v'] ?? '').trim());
    if (fileId.isEmpty || name.isEmpty) continue;
    final key = 'doc:$fileId/$name';
    if (seen.add(key)) {
      out.add(
        TurtleMacFileRef(
          taskId: fileId,
          name: name,
          sizeLabel: size,
          isDocRender: true,
          version: ver,
        ),
      );
    }
  }
  for (final match in _docJobUriRe.allMatches(messageText)) {
    final query = match.group(1) ?? '';
    final params = Uri.splitQueryString(query);
    final jobId = (params['jobId'] ?? '').trim();
    final format = (params['format'] ?? 'pptx').trim().toLowerCase();
    final ver = int.tryParse((params['v'] ?? '').trim());
    if (jobId.isEmpty) continue;
    final key = 'docjob:$jobId';
    if (seen.add(key)) {
      out.add(
        TurtleMacFileRef(
          taskId: jobId,
          name: '生成中.$format',
          isDocRender: true,
          version: ver,
          pendingJobId: jobId,
        ),
      );
    }
  }
  return out;
}

/// Handles tapping a `dunes://turtle-mac-file/...`, `dunes://bp-file/...`,
/// or `dunes://doc-file/...` link.
bool handleTurtleMacFileUri(
  BuildContext context,
  AuthSession session,
  Uri uri,
) {
  if (!uri.isScheme('dunes')) return false;
  final isBp = uri.host == 'bp-file';
  final isDoc = uri.host == 'doc-file';
  if (!isBp && !isDoc && uri.host != 'turtle-mac-file') {
    return false;
  }
  final taskId =
      (((isBp || isDoc)
                  ? uri.queryParameters['fileId']
                  : uri.queryParameters['taskId']) ??
              '')
          .trim();
  final name = (uri.queryParameters['name'] ?? '').trim();
  if (taskId.isEmpty || name.isEmpty) return true;
  final size = (uri.queryParameters['size'] ?? '').trim();
  final ver = int.tryParse((uri.queryParameters['v'] ?? '').trim());
  final ref = TurtleMacFileRef(
    taskId: taskId,
    name: name,
    sizeLabel: size,
    isBpStudio: isBp,
    isDocRender: isDoc,
    version: ver,
  );
  final action = uri.path.replaceFirst(RegExp(r'^/+'), '');
  if (action == 'preview' || (action == 'download' && ref.isHtml)) {
    unawaited(previewTurtleMacHtmlFile(context, session, ref));
  } else if (action == 'download') {
    unawaited(
      saveTurtleMacFilesLocally(context, session, <TurtleMacFileRef>[ref]),
    );
  } else if (action == 'drive') {
    unawaited(
      saveTurtleMacFilesToDrive(context, session, <TurtleMacFileRef>[ref]),
    );
  }
  return true;
}

/// Opens an HTML file generated by Turtle in an in-app WebView (centered modal
/// dialog on desktop, full-screen page on mobile), with toolbar actions to open
/// in system browser, save locally, or upload to Dunes Drive.
Future<void> previewTurtleMacHtmlFile(
  BuildContext context,
  AuthSession session,
  TurtleMacFileRef file,
) async {
  if (kIsWeb) {
    await saveTurtleMacFilesLocally(context, session, <TurtleMacFileRef>[file]);
    return;
  }
  final isDesktop =
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  if (isDesktop) {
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
            width: (size.width * 0.88).clamp(640.0, 1280.0),
            height: (size.height * 0.86).clamp(480.0, 900.0),
            child: TurtleHtmlPreviewPage(
              session: session,
              file: file,
              isDialog: true,
            ),
          ),
        );
      },
    );
    return;
  }
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => TurtleHtmlPreviewPage(session: session, file: file),
    ),
  );
}

/// Cross-platform download (iOS / Android / macOS / Windows / Web) via Dunes
/// shared file_download pipeline. Returns `true` on success.
Future<bool> saveTurtleMacFilesLocally(
  BuildContext context,
  AuthSession session,
  List<TurtleMacFileRef> files, {
  bool openAfterSave = true,
}) async {
  if (files.isEmpty) return false;
  try {
    showDunesToast(
      context,
      files.length == 1
          ? '正在下载 ${files.first.baseName}…'
          : '正在下载 ${files.length} 个文件…',
    );
    final savedPaths = <String>[];
    for (final f in files) {
      final downloaded = await _downloadGeneratedFile(session, f);
      final savedPath = await saveBytesAsFile(downloaded.bytes, f.baseName);
      if (savedPath != null && savedPath.isNotEmpty) {
        savedPaths.add(savedPath);
      }
    }
    if (!context.mounted) return true;
    if (savedPaths.length == 1) {
      showDunesToast(context, '已保存 ${files.first.baseName}');
      if (openAfterSave) {
        try {
          await openLocalFile(savedPaths.first);
        } catch (_) {
          if (context.mounted && files.first.isHtml) {
            await previewTurtleMacHtmlFile(context, session, files.first);
          }
        }
      }
    } else if (savedPaths.isNotEmpty) {
      showDunesToast(context, '已保存 ${savedPaths.length} 个文件到沙丘文件目录');
    } else {
      showDunesToast(context, '已开始下载');
    }
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    showDunesToast(context, '下载失败：$e');
    return false;
  }
}

/// Uploads generated file(s) to Dunes Drive. Returns `true` on success.
Future<bool> saveTurtleMacFilesToDrive(
  BuildContext context,
  AuthSession session,
  List<TurtleMacFileRef> files,
) async {
  if (files.isEmpty) return false;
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
      if (!context.mounted) return false;
      showDunesToast(context, '未找到可写入的微盘空间');
      return false;
    }

    var uploaded = 0;
    for (final f in files) {
      final downloaded = await _downloadGeneratedFile(session, f);
      final mime = f.isHtml
          ? 'text/html; charset=utf-8'
          : downloaded.contentType;
      await drive.uploadBytes(
        spaceId: target.id,
        bytes: downloaded.bytes,
        fileName: f.baseName,
        mimeType: mime,
      );
      uploaded++;
    }
    if (!context.mounted) return true;
    final label = uploaded == 1 ? files.first.baseName : '$uploaded 个文件';
    showDunesToast(context, '已存入微盘「${target.name}」：$label');
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    showDunesToast(context, '存入微盘失败：$e');
    return false;
  }
}

/// In-app HTML previewer powered by `InAppWebView`.
///
/// On Windows, writes the downloaded HTML to a temp `.html` file and loads it
/// via a shared writable `WebViewEnvironment` + `file://` URI to avoid WebView2
/// `NavigateToString` size limits and read-only userDataFolder failures.
class TurtleHtmlPreviewPage extends StatefulWidget {
  const TurtleHtmlPreviewPage({
    super.key,
    required this.session,
    required this.file,
    this.isDialog = false,
  });

  final AuthSession session;
  final TurtleMacFileRef file;
  final bool isDialog;

  @override
  State<TurtleHtmlPreviewPage> createState() => _TurtleHtmlPreviewPageState();
}

class _TurtleHtmlPreviewPageState extends State<TurtleHtmlPreviewPage> {
  String? _html;
  String? _tempHtmlPath;
  WebViewEnvironment? _windowsEnv;
  Uint8List? _rawBytes;
  String? _error;
  bool _loading = true;
  bool _busyAction = false;
  int _reloadGen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    final path = _tempHtmlPath;
    if (path != null) {
      unawaited(File(path).delete().catchError((_) => File(path)));
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final downloaded = await _downloadGeneratedFile(
        widget.session,
        widget.file,
      );
      final decoded = utf8.decode(downloaded.bytes, allowMalformed: true);
      WebViewEnvironment? winEnv;
      String? tempPath;
      if (!kIsWeb && Platform.isWindows) {
        winEnv = await _ensureWindowsWebViewEnvironment();
        final tmpDir = await getTemporaryDirectory();
        final fileName =
            'turtle_html_${DateTime.now().millisecondsSinceEpoch}.html';
        final tmpFile = File(
          '${tmpDir.path}${Platform.pathSeparator}$fileName',
        );
        await tmpFile.writeAsBytes(downloaded.bytes, flush: true);
        tempPath = tmpFile.path;
        final prev = _tempHtmlPath;
        if (prev != null && prev != tempPath) {
          unawaited(File(prev).delete().catchError((_) => File(prev)));
        }
      }
      if (!mounted) return;
      setState(() {
        _rawBytes = downloaded.bytes;
        _html = decoded;
        _windowsEnv = winEnv;
        _tempHtmlPath = tempPath;
        _reloadGen++;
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

  Future<void> _saveAndOpenExternal({required bool openInBrowser}) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      final bytes =
          _rawBytes ??
          (await _downloadGeneratedFile(widget.session, widget.file)).bytes;
      final savedPath = await saveBytesAsFile(bytes, widget.file.baseName);
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        showDunesToast(context, '已保存 ${widget.file.baseName}');
        if (openInBrowser) {
          try {
            await openLocalFile(savedPath);
          } catch (e) {
            if (mounted) {
              showDunesToast(context, '已保存到本地，但系统浏览器打开失败：$e');
            }
          }
        }
      }
    } catch (e) {
      if (mounted) showDunesToast(context, '保存失败：$e');
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _saveToDrive() async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      await saveTurtleMacFilesToDrive(
        context,
        widget.session,
        <TurtleMacFileRef>[widget.file],
      );
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isDialog,
        titleSpacing: widget.isDialog ? 16 : 0,
        title: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.language_rounded,
                size: 16,
                color: Color(0xFF4F46E5),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.file.baseName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    widget.file.sizeLabel.isNotEmpty
                        ? 'HTML 交互预览 · ${widget.file.sizeLabel}'
                        : 'HTML 交互预览',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新预览',
            icon: const Icon(Icons.refresh_rounded, size: 19),
            onPressed: _loading ? null : _load,
          ),
          IconButton(
            tooltip: '用浏览器打开',
            icon: const Icon(Icons.open_in_browser_rounded, size: 19),
            onPressed: _busyAction
                ? null
                : () => _saveAndOpenExternal(openInBrowser: true),
          ),
          IconButton(
            tooltip: '下载到本地',
            icon: const Icon(Icons.download_rounded, size: 19),
            onPressed: _busyAction
                ? null
                : () => _saveAndOpenExternal(openInBrowser: false),
          ),
          IconButton(
            tooltip: '存入微盘',
            icon: const Icon(Icons.drive_folder_upload_rounded, size: 19),
            onPressed: _busyAction ? null : _saveToDrive,
          ),
          if (widget.isDialog)
            IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2.5),
            SizedBox(height: 12),
            Text('正在加载 HTML 页面…'),
          ],
        ),
      );
    }
    if (_error != null || _html == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text('加载 HTML 失败', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                _error ?? '文件内容为空',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重试'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _saveAndOpenExternal(openInBrowser: true),
                    icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                    label: const Text('用浏览器打开'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final useFileUrl = !kIsWeb && Platform.isWindows && _tempHtmlPath != null;
    return InAppWebView(
      key: ValueKey('turtle-html-$_reloadGen'),
      webViewEnvironment: _windowsEnv,
      initialUrlRequest: useFileUrl
          ? URLRequest(url: WebUri.uri(Uri.file(_tempHtmlPath!)))
          : null,
      initialData: useFileUrl
          ? null
          : InAppWebViewInitialData(
              data: _html!,
              mimeType: 'text/html',
              encoding: 'utf-8',
            ),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        allowFileAccess: true,
        allowFileAccessFromFileURLs: true,
        allowUniversalAccessFromFileURLs: true,
        supportZoom: true,
        builtInZoomControls: true,
        displayZoomControls: false,
        useHybridComposition: true,
        allowsInlineMediaPlayback: true,
        mediaPlaybackRequiresUserGesture: false,
      ),
    );
  }
}

typedef RecentTurtleFile = ({DateTime updated, TurtleMacFileRef file});

Future<List<RecentTurtleFile>> recentTurtleFiles(
  AuthSession session,
  bool doc,
) async {
  final service = doc ? 'docrender' : 'bpstudio';
  final response = await dunesHttpGet(
    session,
    '/qianji/$service/jobs/recent',
  ).timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) throw RenderStatusError(response.statusCode);
  final json = jsonDecode(utf8.decode(response.bodyBytes));
  final items = (json['data'] ?? json)['items'] as List;
  return items
      .whereType<Map>()
      .map((item) {
        final job = (item['jobId'] ?? '').toString().trim();
        final id = (item['fileId'] ?? '').toString().trim();
        final ready = item['status'] == 'completed' && id.isNotEmpty;
        final name = (item['fileName'] ?? '').toString().trim();
        final format = (item['format'] ?? '').toString().toUpperCase();
        return (
          updated: DateTime.parse(item['updatedAt'] as String).toLocal(),
          file: TurtleMacFileRef(
            name: name.isNotEmpty ? name : '${doc ? '文档' : 'BP'}.$format',
            taskId: ready ? id : job,
            pendingJobId: ready ? null : job,
            isDocRender: doc,
            isBpStudio: !doc,
            version: item['version'] as int?,
          ),
        );
      })
      .where((e) => e.file.taskId.isNotEmpty)
      .toList();
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/platform/desktop_features.dart';
import '../auth/auth_session.dart';
import '../chat/chat_file_preview_page.dart';
import '../chat/chat_voice_player.dart';
import '../chat/cors_safe_image.dart';
import '../chat/file_download.dart';
import '../chat/gallery_save.dart' as gallery;
import '../conversation/conversation_service.dart';
import 'native_nova_service.dart';
import 'nova_deliverable.dart';
import 'nova_file_utils.dart';
import 'nova_html_preview.dart';
import 'nova_markdown_preview.dart';

import '../shell/dunes_toast.dart';

void _novaToast(BuildContext context, String message, {bool error = false}) {
  showDunesToast(
    context,
    message,
    kind: error ? DunesToastKind.error : DunesToastKind.normal,
  );
}

bool _novaDownloadInFlight = false;

String _formatNovaSavedPath(String? path) {
  if (path == null || path.isEmpty) return '';
  return path.replaceFirst('/storage/emulated/0', '内部存储');
}

Future<String?> _downloadHttpToFile(
  String url,
  String fileName, {
  Map<String, String>? headers,
  required void Function(double progress) onProgress,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null) throw Exception('下载链接无效');
  final client = http.Client();
  try {
    final req = http.Request('GET', uri);
    if (headers != null) req.headers.addAll(headers);
    final resp = await client.send(req);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('下载失败（HTTP ${resp.statusCode}）');
    }
    final contentType = resp.headers['content-type'] ?? '';
    final total = resp.contentLength ?? 0;
    var received = 0;
    final chunks = <int>[];
    await for (final chunk in resp.stream) {
      chunks.addAll(chunk);
      received += chunk.length;
      if (total > 0) {
        onProgress((received / total).clamp(0.0, 1.0));
      }
    }
    onProgress(1.0);
    final bytes = Uint8List.fromList(chunks);
    if (bytes.isEmpty) {
      throw Exception('文件为空（0 字节），请让 Nova 重新生成');
    }
    if (isNovaFilesApiErrorBody(bytes, contentType: contentType)) {
      throw Exception('文件不可访问');
    }
    return saveBytesAsNovaFile(bytes, fileName);
  } finally {
    client.close();
  }
}

String _resolveNovaAbsoluteUrl(String url, String novaBase) {
  final trimmed = url.trim();
  if (RegExp(r'^https?:', caseSensitive: false).hasMatch(trimmed)) {
    return trimmed;
  }
  final base = novaBase.replaceAll(RegExp(r'/$'), '');
  if (trimmed.startsWith('/')) return '$base$trimmed';
  return '$base/$trimmed';
}

final Map<String, String> _novaLocalFileCache = <String, String>{};

Future<void> _novaDownloadWithProgress(
  BuildContext context, {
  required String fileName,
  required Future<String?> Function(void Function(double progress) onProgress)
  download,
  AuthSession? openWithSession,
  String cacheKey = '',
}) async {
  // 点击直接打开时，若本会话已下载过且本地文件仍存在，直接秒开避免重复下载产生 (1)/(2) 副本。
  final effectiveKey = cacheKey.trim().isNotEmpty ? cacheKey.trim() : fileName;
  if (openWithSession != null && !kIsWeb && effectiveKey.isNotEmpty) {
    final cachedPath = _novaLocalFileCache[effectiveKey];
    if (cachedPath != null && cachedPath.isNotEmpty) {
      try {
        await openLocalFile(cachedPath);
        return;
      } catch (_) {
        _novaLocalFileCache.remove(effectiveKey);
        if (!context.mounted) return;
      }
    }
  }
  if (_novaDownloadInFlight) {
    _novaToast(context, '正在下载，请稍候…');
    return;
  }
  _novaDownloadInFlight = true;
  try {
    final savedPath = await showDialog<String?>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _NovaDownloadProgressDialog(
        label: '下载 $fileName',
        download: download,
      ),
    );
    if (!context.mounted) return;
    if (savedPath != null && savedPath.isNotEmpty) {
      if (effectiveKey.isNotEmpty) {
        _novaLocalFileCache[effectiveKey] = savedPath;
      }
      final display = _formatNovaSavedPath(savedPath);
      _novaToast(
        context,
        display.isNotEmpty ? '已保存到 $display' : '已保存 $fileName',
      );
      if (openWithSession != null && !kIsWeb) {
        try {
          await openLocalFile(savedPath);
        } catch (_) {
          if (!isDesktopCommOnly && context.mounted) {
            await showChatFilePreview(
              context: context,
              service: ConversationService(session: openWithSession),
              payload: null,
              fileName: fileName,
              initialLocalPath: savedPath,
            );
          } else if (context.mounted) {
            _novaToast(context, '未找到可打开此文件的应用，已保存到本地', error: true);
          }
        }
      }
    }
  } finally {
    _novaDownloadInFlight = false;
  }
}

class _NovaDownloadProgressDialog extends StatefulWidget {
  const _NovaDownloadProgressDialog({
    required this.label,
    required this.download,
  });

  final String label;
  final Future<String?> Function(void Function(double progress) onProgress)
  download;

  @override
  State<_NovaDownloadProgressDialog> createState() =>
      _NovaDownloadProgressDialogState();
}

class _NovaDownloadProgressDialogState
    extends State<_NovaDownloadProgressDialog> {
  double _progress = 0;
  bool _indeterminate = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final path = await widget.download((progress) {
        if (!mounted) return;
        setState(() {
          _indeterminate = progress <= 0;
          _progress = progress.clamp(0.0, 1.0);
        });
      });
      if (!mounted) return;
      Navigator.of(context).pop(path);
    } catch (e) {
      if (!mounted) return;
      _novaToast(context, '下载失败：${friendlyErrorText(e)}', error: true);
      Navigator.of(context).pop('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_progress * 100).round();
    return Dialog(
      backgroundColor: DunesColors.resolve(
        context,
        const Color(0xE61F2421),
        role: DunesColorRole.surface,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _indeterminate ? '${widget.label}…' : '${widget.label}  $pct%',
              textAlign: TextAlign.center,
              style: DunesTypography.sans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, Colors.white),
                context: context,
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _indeterminate ? null : _progress,
                minHeight: 6,
                backgroundColor: DunesColors.resolve(
                  context,
                  Colors.white24,
                  role: DunesColorRole.surface,
                ),
                valueColor: AlwaysStoppedAnimation<Color>(
                  DunesColors.resolve(context, DunesColors.accentLine),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text('取消', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }
}

class NovaMediaResolver {
  NovaMediaResolver(this.session, {NativeNovaService? service})
    : _service = service ?? NativeNovaService(session: session);

  final AuthSession session;
  final NativeNovaService _service;
  final Map<String, String> _cache = <String, String>{};
  final Map<String, Uint8List> _imageBytesCache = <String, Uint8List>{};
  static const int _maxImageCacheEntries = 48;

  Uint8List? _getCachedImageBytes(String key) {
    final hit = _imageBytesCache.remove(key);
    if (hit != null) {
      _imageBytesCache[key] = hit;
    }
    return hit;
  }

  void _putCachedImageBytes(String key, Uint8List bytes) {
    if (key.isEmpty || bytes.isEmpty) return;
    _imageBytesCache.remove(key);
    _imageBytesCache[key] = bytes;
    while (_imageBytesCache.length > _maxImageCacheEntries) {
      _imageBytesCache.remove(_imageBytesCache.keys.first);
    }
  }

  Future<String> resolve(
    String source, {
    String bucket = 'im-attachments',
  }) async {
    final trimmed = source.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final key = '$bucket::$trimmed';
    if (_cache.containsKey(key)) return _cache[key]!;
    final url = await _service.resolveMediaUrl(trimmed, bucket: bucket);
    _cache[key] = url;
    return url;
  }

  String get novaBase => _service.novaBase;

  Map<String, String> novaDownloadHeaders() {
    final h = _service.novaHeaders(<String, String>{'Accept': '*/*'});
    final sessionId = _service.novaProfileSessionId.trim();
    if (sessionId.isNotEmpty) h['X-Nova-Chat-Session-Id'] = sessionId;
    return h;
  }

  /// 公网 URL 直用；否则走 storage 签名。
  Future<String> resolveAttachmentAccessUrl({
    required String url,
    required String objectKey,
    String bucket = 'im-attachments',
  }) async {
    final source = pickNovaMediaSource(url: url, objectKey: objectKey);
    if (source.isEmpty) {
      throw Exception('文件地址无效');
    }
    if (isDirectHttpUrl(source)) return source;
    return resolve(source, bucket: bucket);
  }

  Future<String> fetchTextViaStorageProxy(
    String objectKey, {
    String bucket = 'im-attachments',
  }) => _service.fetchTextViaStorageProxy(objectKey, bucket: bucket);

  /// NOVA agent 生成文件（如 PRD.md）兜底读取。
  Future<String> fetchAgentFileText({
    required String fileName,
    String agentPath = '',
    List<String> agentPathCandidates = const <String>[],
  }) async {
    final base = novaBase.replaceAll(RegExp(r'/$'), '');
    final paths = <String>[];
    void addPath(String p) {
      final s = p.trim();
      if (s.isNotEmpty && !paths.contains(s)) paths.add(s);
    }

    addPath(agentPath);
    for (final p in agentPathCandidates) {
      addPath(p);
    }
    if (fileName.trim().isNotEmpty) {
      for (final p in guessNovaAgentPaths(fileName)) {
        addPath(p);
      }
    }
    Object? lastError;
    for (final p in paths) {
      final u = '$base/v1/files/download?path=${Uri.encodeComponent(p)}';
      try {
        final resp = await http.get(
          Uri.parse(u),
          headers: novaDownloadHeaders(),
        );
        if (resp.statusCode >= 200 &&
            resp.statusCode < 300 &&
            resp.body.isNotEmpty &&
            !isNovaFilesApiErrorBody(
              resp.bodyBytes,
              contentType: resp.headers['content-type'] ?? '',
            )) {
          return decodeHttpResponseText(
            resp.bodyBytes,
            contentType: resp.headers['content-type'] ?? '',
          );
        }
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('无法读取文档内容');
  }

  /// 用户上传附件缩略图：优先内存缓存，其次公网直取，失败则走 dunes storage 代理（带 Bearer）。
  Future<Uint8List?> loadAttachmentImageBytes({
    required String url,
    required String objectKey,
    String bucket = 'im-attachments',
  }) async {
    final cacheKey = 'att|$bucket|${url.trim()}|${objectKey.trim()}';
    final cached = _getCachedImageBytes(cacheKey);
    if (cached != null) return cached;
    final tried = <String>{};

    Future<Uint8List?> tryGet(String u, {Map<String, String>? headers}) async {
      final trimmed = u.trim();
      if (trimmed.isEmpty || !tried.add(trimmed)) return null;
      if (!RegExp(r'^https?:', caseSensitive: false).hasMatch(trimmed)) {
        return null;
      }
      try {
        final resp = await http.get(
          Uri.parse(trimmed),
          headers: headers ?? const <String, String>{'Accept': 'image/*,*/*'},
        );
        if (resp.statusCode >= 200 &&
            resp.statusCode < 300 &&
            resp.bodyBytes.isNotEmpty) {
          _putCachedImageBytes(cacheKey, resp.bodyBytes);
          return resp.bodyBytes;
        }
      } catch (_) {}
      return null;
    }

    final source = pickNovaMediaSource(url: url, objectKey: objectKey);
    if (source.isNotEmpty && isDirectHttpUrl(source)) {
      final bytes = await tryGet(source);
      if (bytes != null) return bytes;
    }

    final key = objectKey.trim().isNotEmpty
        ? objectKey.trim()
        : (isDirectHttpUrl(source) ? '' : source);
    if (key.isNotEmpty) {
      final proxy = _service.mediaProxyUrl(key, bucket: bucket);
      final bytes = await tryGet(
        proxy,
        headers: <String, String>{
          'Authorization': 'Bearer ${session.token}',
          'Accept': 'image/*,*/*',
        },
      );
      if (bytes != null) return bytes;
      try {
        final resolved = await resolve(key, bucket: bucket);
        final viaResolved = await tryGet(resolved);
        if (viaResolved != null) return viaResolved;
      } catch (_) {}
    }

    if (source.isNotEmpty && !isDirectHttpUrl(source)) {
      try {
        final resolved = await resolve(source, bucket: bucket);
        final bytes = await tryGet(resolved);
        if (bytes != null) return bytes;
      } catch (_) {}
    }
    return null;
  }

  /// Nova 绘图等返回的 `/v1/files/download` 需带 Bearer，不能直接用 Image.network。
  Future<Uint8List?> loadNovaImageBytes({
    required String url,
    String agentPath = '',
    List<String> agentPathCandidates = const <String>[],
    String fileName = '',
  }) async {
    final cacheKey =
        'nova|${url.trim()}|${agentPath.trim()}|${fileName.trim()}';
    final cached = _getCachedImageBytes(cacheKey);
    if (cached != null) return cached;
    final candidates = <String>[];
    final direct = url.trim();
    if (direct.isNotEmpty &&
        RegExp(r'^https?:', caseSensitive: false).hasMatch(direct)) {
      candidates.add(direct);
    } else if (direct.isNotEmpty) {
      try {
        candidates.add(await resolve(direct));
      } catch (_) {}
    }
    final base = novaBase.replaceAll(RegExp(r'/$'), '');
    void addAgentPath(String p) {
      if (p.isEmpty) return;
      final u = '$base/v1/files/download?path=${Uri.encodeComponent(p)}';
      if (!candidates.contains(u)) candidates.add(u);
    }

    addAgentPath(agentPath);
    for (final p in agentPathCandidates) {
      addAgentPath(p);
    }
    if (candidates.every((u) => !novaImageUrlNeedsAuthFetch(u)) &&
        fileName.isNotEmpty) {
      for (final p in guessNovaAgentPaths(fileName)) {
        addAgentPath(p);
      }
    }
    for (final u in candidates) {
      try {
        final headers = novaImageUrlNeedsAuthFetch(u) || u.startsWith(base)
            ? novaDownloadHeaders()
            : const <String, String>{'Accept': 'image/*,*/*'};
        final resp = await http.get(Uri.parse(u), headers: headers);
        if (resp.statusCode >= 200 &&
            resp.statusCode < 300 &&
            resp.bodyBytes.isNotEmpty &&
            !isNovaFilesApiErrorBody(
              resp.bodyBytes,
              contentType: resp.headers['content-type'] ?? '',
            )) {
          _putCachedImageBytes(cacheKey, resp.bodyBytes);
          return resp.bodyBytes;
        }
      } catch (_) {}
    }
    return null;
  }

  /// 对齐 WebView `fetchNovaAgentFile`：按 Nova 下载 URL / agent path 候选依次尝试。
  Future<void> downloadAgentFile(
    BuildContext context, {
    required String fileName,
    String agentPath = '',
    List<String> agentPathCandidates = const <String>[],
    String novaDownloadUrl = '',
    bool openAfterDownload = false,
  }) async {
    final paths = <String>[];
    void addPath(String p) {
      final s = p.trim();
      if (s.isNotEmpty && !paths.contains(s)) paths.add(s);
    }

    final directNovaUrl = novaDownloadUrl.trim();
    if (directNovaUrl.isNotEmpty) {
      final uri = Uri.tryParse(
        _resolveNovaAbsoluteUrl(directNovaUrl, novaBase),
      );
      addPath(uri?.queryParameters['path'] ?? '');
    }

    addPath(agentPath);
    for (final p in agentPathCandidates) {
      addPath(p);
    }
    if (fileName.isNotEmpty) {
      for (final p in guessNovaAgentPaths(fileName)) {
        addPath(p);
      }
    }

    final base = novaBase.replaceAll(RegExp(r'/$'), '');
    final urls = <String>[];
    if (directNovaUrl.isNotEmpty &&
        RegExp(
          r'/v1/files/download',
          caseSensitive: false,
        ).hasMatch(directNovaUrl)) {
      urls.add(_resolveNovaAbsoluteUrl(directNovaUrl, base));
    }
    for (final p in paths) {
      final u = '$base/v1/files/download?path=${Uri.encodeComponent(p)}';
      if (!urls.contains(u)) urls.add(u);
    }

    await _novaDownloadWithProgress(
      context,
      fileName: fileName,
      openWithSession: openAfterDownload ? session : null,
      cacheKey: urls.isNotEmpty ? urls.first : fileName,
      download: (onProgress) async {
        Object? lastError;
        for (final u in urls) {
          try {
            final saved = await _downloadHttpToFile(
              u,
              fileName,
              headers: novaDownloadHeaders(),
              onProgress: onProgress,
            );
            if (saved != null && saved.isNotEmpty) return saved;
          } catch (e) {
            lastError = e;
          }
        }
        throw lastError ?? Exception('NOVA未返回有效下载链接');
      },
    );
  }
}

String _ensureNovaFileExt(String name, String ext) {
  final clean = sanitizeNovaDeliverableName(name);
  final e = ext.trim().replaceFirst(RegExp(r'^\.'), '').toLowerCase();
  if (e.isEmpty) return clean;
  if (clean.toLowerCase().endsWith('.$e')) return clean;
  return '$clean.$e';
}

/// 仅下载 Nova 交付物（不进入 Markdown 预览页）。
Future<void> openNovaDeliverableDownloadOnly(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required NovaDeliverableItem file,
  bool openAfterDownload = false,
}) async {
  final url = file.url.trim();
  final resolvedExt = file.ext.isNotEmpty
      ? file.ext
      : (novaFileExt(file.name).isNotEmpty
            ? novaFileExt(file.name)
            : novaFileExt(url.split('?').first));
  final saveName = _ensureNovaFileExt(file.name, resolvedExt);
  if (RegExp(r'^/ai/assistant/artifacts/\d+$').hasMatch(url)) {
    await _openDownloadUrl(
      context,
      url,
      saveName,
      resolver: resolver,
      openAfterDownload: openAfterDownload,
    );
    return;
  }
  final isPublicHttp =
      isDirectHttpUrl(url) &&
      !RegExp(r'/v1/files/download', caseSensitive: false).hasMatch(url) &&
      isUrlLikelyDeviceReachable(url);
  if (isPublicHttp) {
    await _openDownloadUrl(
      context,
      url,
      saveName,
      resolver: resolver,
      openAfterDownload: openAfterDownload,
    );
    return;
  }

  final paths = <String>[];
  final agent = file.effectiveAgentPath.trim();
  if (agent.isNotEmpty) paths.add(agent);
  for (final p in file.agentPathCandidates) {
    final s = p.trim();
    if (s.isNotEmpty && !paths.contains(s)) paths.add(s);
  }

  await resolver.downloadAgentFile(
    context,
    fileName: saveName,
    agentPath: paths.isNotEmpty ? paths.first : '',
    agentPathCandidates: paths,
    novaDownloadUrl:
        RegExp(r'/v1/files/download', caseSensitive: false).hasMatch(url)
        ? url
        : '',
    openAfterDownload: openAfterDownload,
  );
}

/// 仅预览（当前仅支持 Markdown）。
Future<void> openNovaDeliverablePreview(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required NovaDeliverableItem file,
}) async {
  if (!novaIsPreviewableDocument(file.name)) {
    _novaToast(context, '暂不支持预览此格式，请使用下载', error: true);
    return;
  }
  await openNovaMarkdownPreview(
    context,
    resolver: resolver,
    fileName: sanitizeNovaDeliverableName(file.name),
    url: file.url,
    objectKey: file.effectiveAgentPath,
    agentPathCandidates: file.agentPathCandidates.isNotEmpty
        ? file.agentPathCandidates
        : guessNovaAgentPaths(file.name),
  );
}

/// 对齐 WebView `openNovaFileDownload` / `openNovaDeliverableDownload`。
Future<void> openNovaDeliverableDownload(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required NovaDeliverableItem file,
}) async {
  if (novaIsHtmlPresentationFile(file.name, ext: file.ext)) {
    await openNovaHtmlSlidePreview(context, resolver: resolver, file: file);
    return;
  }
  if (novaIsPreviewableDocument(file.name)) {
    await openNovaDeliverablePreview(context, resolver: resolver, file: file);
    return;
  }
  await openNovaDeliverableDownloadOnly(
    context,
    resolver: resolver,
    file: file,
    openAfterDownload: true,
  );
}

/// 对齐 WebView `openNovaImagePreview` / `__dunesOpenImageViewer`。
Future<void> showNovaImagePreview(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required String url,
  required String objectKey,
  String fileName = 'image.jpg',
  String bucket = 'im-attachments',
  Uint8List? previewBytes,
}) async {
  final name = sanitizeNovaDeliverableName(fileName);
  if (previewBytes != null && previewBytes.isNotEmpty) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => _NovaImagePreviewDialog(
        imageUrl: '',
        fileName: name,
        memoryBytes: previewBytes,
        onDownload: () => saveBytesAsNovaFile(previewBytes, name),
      ),
    );
    return;
  }
  // 公网 URL 优先；仅有 objectKey 时才走 storage 签名。
  final source = pickNovaMediaSource(url: url, objectKey: objectKey);
  if (source.isEmpty) {
    _novaToast(context, '图片加载中，请稍后再试');
    return;
  }
  if (novaImageUrlNeedsAuthFetch(source) || novaImageUrlNeedsAuthFetch(url)) {
    final bytes = await resolver.loadNovaImageBytes(
      url: source,
      fileName: name,
    );
    if (!context.mounted) return;
    if (bytes != null && bytes.isNotEmpty) {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black87,
        builder: (ctx) => _NovaImagePreviewDialog(
          imageUrl: '',
          fileName: name,
          memoryBytes: bytes,
          onDownload: () => saveBytesAsNovaFile(bytes, name),
        ),
      );
      return;
    }
    if (context.mounted) _novaToast(context, '图片预览失败', error: true);
    return;
  }
  if (RegExp(r'^https?:', caseSensitive: false).hasMatch(source)) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => _NovaImagePreviewDialog(
        imageUrl: source,
        fileName: name,
        onDownload: () =>
            _openDownloadUrl(ctx, source, name, resolver: resolver),
      ),
    );
    return;
  }
  try {
    final resolved = await resolver.resolve(source, bucket: bucket);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => _NovaImagePreviewDialog(
        imageUrl: resolved,
        fileName: name,
        onDownload: () =>
            _openDownloadUrl(ctx, resolved, name, resolver: resolver),
      ),
    );
  } catch (e) {
    if (context.mounted) _novaToast(context, '图片预览失败', error: true);
  }
}

Future<void> openNovaFileDownload(
  BuildContext context, {
  required NovaMediaResolver resolver,
  required String url,
  required String objectKey,
  required String fileName,
  String bucket = 'im-attachments',
  List<String> agentPathCandidates = const <String>[],
  Uint8List? previewBytes,
}) async {
  if (previewBytes != null && previewBytes.isNotEmpty) {
    await _novaDownloadWithProgress(
      context,
      fileName: fileName,
      openWithSession: resolver.session,
      download: (onProgress) async {
        onProgress(0.35);
        final saved = await saveBytesAsNovaFile(previewBytes, fileName);
        onProgress(1.0);
        return saved;
      },
    );
    return;
  }
  final urlTrim = url.trim();
  final keyTrim = objectKey.trim();
  final isNovaDownload = RegExp(
    r'/v1/files/download',
    caseSensitive: false,
  ).hasMatch(urlTrim);
  final isPublicHttp =
      isDirectHttpUrl(urlTrim) &&
      !isNovaDownload &&
      isUrlLikelyDeviceReachable(urlTrim);

  if (isPublicHttp) {
    await _openDownloadUrl(
      context,
      urlTrim,
      fileName,
      resolver: resolver,
      openAfterDownload: true,
    );
    return;
  }

  if (shouldUseNovaAgentFileDownload(
    url: urlTrim,
    objectKey: keyTrim,
    agentPathCandidates: agentPathCandidates,
    fileName: fileName,
  )) {
    await resolver.downloadAgentFile(
      context,
      fileName: fileName,
      agentPath: keyTrim,
      agentPathCandidates: agentPathCandidates.isNotEmpty
          ? agentPathCandidates
          : guessNovaAgentPaths(fileName),
      novaDownloadUrl: isNovaDownload ? urlTrim : '',
      openAfterDownload: true,
    );
    return;
  }

  final source = pickNovaMediaSource(url: url, objectKey: objectKey);
  if (source.isEmpty) {
    _novaToast(context, '文件地址无效', error: true);
    return;
  }
  try {
    final resolved = await resolver.resolveAttachmentAccessUrl(
      url: url,
      objectKey: objectKey,
      bucket: bucket,
    );
    if (!context.mounted) return;
    await _openDownloadUrl(
      context,
      resolved,
      fileName,
      resolver: resolver,
      openAfterDownload: true,
    );
  } catch (e) {
    if (context.mounted) {
      _novaToast(context, '文件打开失败', error: true);
    }
  }
}

Future<void> _openDownloadUrl(
  BuildContext context,
  String url,
  String fileName, {
  NovaMediaResolver? resolver,
  bool openAfterDownload = false,
}) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) {
    _novaToast(context, '下载链接无效', error: true);
    return;
  }
  final isPrivateArtifact = RegExp(
    r'^/ai/assistant/artifacts/\d+$',
  ).hasMatch(trimmed);
  final absolute = isPrivateArtifact && resolver != null
      ? '${resolver.session.apiBase.replaceAll(RegExp(r"/$"), "")}$trimmed'
      : resolver != null
      ? _resolveNovaAbsoluteUrl(trimmed, resolver.novaBase)
      : trimmed;
  final isNovaApiDownload =
      novaImageUrlNeedsAuthFetch(absolute) ||
      RegExp(r'/v1/files/download', caseSensitive: false).hasMatch(absolute);
  final isStorageProxy = RegExp(
    r'/storage/download',
    caseSensitive: false,
  ).hasMatch(absolute);
  Map<String, String>? headers;
  if (resolver != null) {
    if (isPrivateArtifact && resolver.session.token.isNotEmpty) {
      headers = <String, String>{
        'Authorization': 'Bearer ${resolver.session.token}',
      };
    } else if (isNovaApiDownload) {
      headers = resolver.novaDownloadHeaders();
    } else if (isStorageProxy && resolver.session.token.isNotEmpty) {
      headers = <String, String>{
        'Authorization': 'Bearer ${resolver.session.token}',
      };
    }
  }
  await _novaDownloadWithProgress(
    context,
    fileName: fileName,
    openWithSession: openAfterDownload ? resolver?.session : null,
    cacheKey: absolute,
    download: (onProgress) async {
      return _downloadHttpToFile(
        absolute,
        fileName,
        headers: headers,
        onProgress: onProgress,
      );
    },
  );
}

class _NovaImagePreviewDialog extends StatelessWidget {
  const _NovaImagePreviewDialog({
    required this.imageUrl,
    required this.fileName,
    required this.onDownload,
    this.memoryBytes,
  });

  final String imageUrl;
  final String fileName;
  final VoidCallback onDownload;
  final Uint8List? memoryBytes;

  @override
  Widget build(BuildContext context) {
    final Widget image;
    if (memoryBytes != null && memoryBytes!.isNotEmpty) {
      image = Image.memory(memoryBytes!, fit: BoxFit.contain);
    } else if (imageUrl.isNotEmpty && kIsWeb) {
      image = buildCorsSafeImage(
        url: imageUrl,
        width: 800,
        height: 600,
        fit: BoxFit.contain,
      );
    } else {
      image = Image.network(
        imageUrl,
        fit: BoxFit.contain,
        loadingBuilder: (_, child, progress) {
          if (progress == null) return child;
          return SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: DunesColors.resolve(context, Colors.white70),
            ),
          );
        },
        errorBuilder: (_, _, _) => Icon(
          Icons.broken_image_outlined,
          color: DunesColors.resolve(context, Colors.white54),
          size: 48,
        ),
      );
    }
    return SafeArea(
      child: Stack(
        children: [
          Center(
            child: InteractiveViewer(minScale: 0.5, maxScale: 4, child: image),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(
                Icons.close_rounded,
                color: DunesColors.resolve(context, Colors.white),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            child: IconButton(
              onPressed: () => _saveImage(context),
              tooltip: '保存图片',
              icon: Icon(
                Icons.download_rounded,
                color: DunesColors.resolve(context, Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveImage(BuildContext context) async {
    // 有内存字节（含 NOVA 生成图、鉴权拉取图）时直接用；否则尝试从 URL 拉取字节，
    // 这样公共/预签名 http 链接（如 NOVA 生成图）也能存到相册，而不是只触发浏览器下载。
    var bytes = memoryBytes;
    if ((bytes == null || bytes.isEmpty) &&
        imageUrl.isNotEmpty &&
        RegExp(r'^https?:', caseSensitive: false).hasMatch(imageUrl)) {
      try {
        final resp = await http.get(Uri.parse(imageUrl));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          bytes = resp.bodyBytes;
        }
      } catch (_) {}
    }
    if (bytes != null && bytes.isNotEmpty) {
      try {
        await gallery.saveImageToGallery(bytes, fileName);
        if (context.mounted) _novaToast(context, '已保存到相册');
      } catch (_) {
        try {
          await saveBytesAsNovaFile(bytes, fileName);
          if (context.mounted) _novaToast(context, '已保存');
        } catch (e) {
          if (context.mounted)
            _novaToast(context, '保存失败：${friendlyErrorText(e)}', error: true);
        }
      }
      return;
    }
    onDownload();
  }
}

/// 对齐 WebView `.dunes-nova-image-card`：缩略图 + 底部文件名 + 放大 / 下载。
class NovaC4ImageCard extends StatefulWidget {
  const NovaC4ImageCard({
    super.key,
    required this.resolver,
    required this.url,
    required this.fileName,
    this.agentPath = '',
    this.agentPathCandidates = const <String>[],
    this.bucket = 'im-attachments',
  });

  final NovaMediaResolver resolver;
  final String url;
  final String fileName;
  final String agentPath;
  final List<String> agentPathCandidates;
  final String bucket;

  @override
  State<NovaC4ImageCard> createState() => _NovaC4ImageCardState();
}

class _NovaC4ImageCardState extends State<NovaC4ImageCard> {
  late Future<_NovaResolvedImage> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = _resolveImage();
  }

  @override
  void didUpdateWidget(NovaC4ImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.agentPath != widget.agentPath) {
      setState(() {
        _loadFuture = _resolveImage();
      });
    }
  }

  String get _displayName => sanitizeNovaDeliverableName(widget.fileName);

  Future<_NovaResolvedImage> _resolveImage() async {
    final url = widget.url.trim();
    final needsAuth =
        url.isEmpty ||
        novaImageUrlNeedsAuthFetch(url) ||
        widget.agentPath.isNotEmpty ||
        !RegExp(r'^https?:', caseSensitive: false).hasMatch(url);
    if (needsAuth) {
      final bytes = await widget.resolver.loadNovaImageBytes(
        url: url,
        agentPath: widget.agentPath,
        agentPathCandidates: widget.agentPathCandidates,
        fileName: _displayName,
      );
      if (bytes != null && bytes.isNotEmpty) {
        return _NovaResolvedImage.bytes(bytes);
      }
    }
    if (url.isNotEmpty &&
        RegExp(r'^https?:', caseSensitive: false).hasMatch(url)) {
      return _NovaResolvedImage.publicUrl(url);
    }
    try {
      final resolved = await widget.resolver.resolve(
        url,
        bucket: widget.bucket,
      );
      if (resolved.isNotEmpty) return _NovaResolvedImage.publicUrl(resolved);
    } catch (_) {}
    return const _NovaResolvedImage.failed();
  }

  void _preview(_NovaResolvedImage image) {
    showNovaImagePreview(
      context,
      resolver: widget.resolver,
      url: image.publicUrl ?? widget.url,
      objectKey: novaImageUrlNeedsAuthFetch(widget.url) ? '' : widget.url,
      fileName: _displayName,
      bucket: widget.bucket,
      previewBytes: image.bytes,
    );
  }

  Future<void> _download(_NovaResolvedImage image) async {
    // 优先取到图片字节后保存到系统相册（与图片放大预览一致），拿不到字节再回退下载。
    Uint8List? bytes = image.bytes;
    final u = image.publicUrl ?? widget.url;
    if (bytes == null || bytes.isEmpty) {
      if (u.isNotEmpty && novaImageUrlNeedsAuthFetch(u)) {
        bytes = await widget.resolver.loadNovaImageBytes(
          url: u,
          agentPath: widget.agentPath,
          agentPathCandidates: widget.agentPathCandidates,
          fileName: _displayName,
        );
      } else if (u.isNotEmpty &&
          RegExp(r'^https?:', caseSensitive: false).hasMatch(u)) {
        try {
          final resp = await http.get(Uri.parse(u));
          if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
            bytes = resp.bodyBytes;
          }
        } catch (_) {}
      }
    }
    if (bytes != null && bytes.isNotEmpty) {
      try {
        await gallery.saveImageToGallery(bytes, _displayName);
        if (mounted) _novaToast(context, '已保存到相册');
      } catch (_) {
        // 桌面/Web 等不支持相册的平台回退为普通文件保存/下载。
        try {
          await saveBytesAsNovaFile(bytes, _displayName);
          if (mounted) _novaToast(context, '已保存');
        } catch (e) {
          if (mounted)
            _novaToast(context, '保存失败：${friendlyErrorText(e)}', error: true);
        }
      }
      return;
    }
    if (u.isNotEmpty) {
      await _openDownloadUrl(
        context,
        u,
        _displayName,
        resolver: widget.resolver,
      );
    }
  }

  Widget _imageBody(_NovaResolvedImage image) {
    if (image.bytes != null && image.bytes!.isNotEmpty) {
      return Image.memory(image.bytes!, fit: BoxFit.contain);
    }
    final publicUrl = image.publicUrl ?? '';
    if (publicUrl.isEmpty) {
      return SizedBox(
        height: 96,
        child: Icon(
          Icons.broken_image_outlined,
          color: DunesColors.resolve(context, DunesColors.text3),
        ),
      );
    }
    if (kIsWeb) {
      return buildCorsSafeImage(
        url: publicUrl,
        width: 280,
        height: 220,
        fit: BoxFit.contain,
      );
    }
    return Image.network(
      publicUrl,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => SizedBox(
        height: 96,
        child: Icon(
          Icons.broken_image_outlined,
          color: DunesColors.resolve(context, DunesColors.text3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_NovaResolvedImage>(
      future: _loadFuture,
      builder: (context, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final image = snap.data ?? const _NovaResolvedImage.failed();
        return Material(
          color: DunesColors.resolve(
            context,
            DunesColors.bgSoft,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: loading || image.failed ? null : () => _preview(image),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              decoration: BoxDecoration(
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFF4F4F6),
                      role: DunesColorRole.surface,
                    ),
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: loading
                        ? const SizedBox(
                            height: 120,
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : _imageBody(image),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.borderSoft,
                            role: DunesColorRole.border,
                          ),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          tooltip: '查看大图',
                          onPressed: loading || image.failed
                              ? null
                              : () => _preview(image),
                          icon: Icon(
                            Icons.zoom_in_rounded,
                            size: 18,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          tooltip: '下载图片',
                          onPressed: loading || image.failed
                              ? null
                              : () => _download(image),
                          icon: Icon(
                            Icons.download_rounded,
                            size: 18,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NovaResolvedImage {
  const _NovaResolvedImage._({this.bytes, this.publicUrl, this.failed = false});

  const _NovaResolvedImage.failed() : this._(failed: true);
  const _NovaResolvedImage.bytes(Uint8List data) : this._(bytes: data);
  const _NovaResolvedImage.publicUrl(String url) : this._(publicUrl: url);

  final Uint8List? bytes;
  final String? publicUrl;
  final bool failed;
}

({Color fg, Color bg, IconData icon, String label}) _novaFileBadgeStyle(
  String ext,
  BuildContext context,
) {
  final e = ext.trim().toLowerCase();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  Color tint(Color c) => c.withValues(alpha: isDark ? 0.18 : 0.10);
  if (e == 'doc' || e == 'docx') {
    const c = Color(0xFF2563EB);
    return (fg: c, bg: tint(c), icon: Icons.description_rounded, label: 'WORD');
  }
  if (e == 'xls' || e == 'xlsx' || e == 'csv') {
    const c = Color(0xFF16A34A);
    return (
      fg: c,
      bg: tint(c),
      icon: Icons.table_chart_rounded,
      label: e.toUpperCase(),
    );
  }
  if (e == 'pdf') {
    const c = Color(0xFFDC2626);
    return (
      fg: c,
      bg: tint(c),
      icon: Icons.picture_as_pdf_rounded,
      label: 'PDF',
    );
  }
  if (e == 'ppt' || e == 'pptx') {
    const c = Color(0xFFEA580C);
    return (fg: c, bg: tint(c), icon: Icons.slideshow_rounded, label: 'PPT');
  }
  if (e == 'zip' || e == 'rar' || e == '7z') {
    const c = Color(0xFFD97706);
    return (
      fg: c,
      bg: tint(c),
      icon: Icons.folder_zip_rounded,
      label: e.toUpperCase(),
    );
  }
  if (e == 'md' ||
      e == 'txt' ||
      e == 'html' ||
      e == 'htm' ||
      e == 'json' ||
      e == 'xml' ||
      e == 'yaml' ||
      e == 'yml') {
    const c = Color(0xFF4F46E5);
    return (
      fg: c,
      bg: tint(c),
      icon: novaFileIconData(e),
      label: e.toUpperCase(),
    );
  }
  final fallback = DunesColors.resolve(context, DunesColors.accentDeep);
  return (
    fg: fallback,
    bg: tint(fallback),
    icon: novaFileIconData(e),
    label: e.isNotEmpty ? e.toUpperCase() : 'FILE',
  );
}

/// 对齐 WebView `.dunes-nova-file-card`：彩色类型图标 + 文件名 + 直接打开/用其他应用打开 + 继续修改 + 保存本地。
class NovaC4DeliverableFileCard extends StatelessWidget {
  const NovaC4DeliverableFileCard({
    super.key,
    required this.resolver,
    required this.file,
    this.onContinueEdit,
  });

  final NovaMediaResolver resolver;
  final NovaDeliverableItem file;
  final VoidCallback? onContinueEdit;

  @override
  Widget build(BuildContext context) {
    final ext = file.ext.isNotEmpty ? file.ext : novaFileExt(file.name);
    final badge = _novaFileBadgeStyle(ext, context);
    final isHtml = novaIsHtmlPresentationFile(file.name, ext: ext);
    final canPreview = !isHtml && novaIsPreviewableDocument(file.name);
    final subtitle = isHtml
        ? (isDesktopCommOnly
              ? 'HTML 演示 · 点击浏览器全屏演示'
              : 'HTML 演示 · 点击端内全屏演示')
        : canPreview
        ? '${badge.label} · 点击预览正文'
        : kIsWeb
        ? '${badge.label} · 点击下载'
        : isDesktopCommOnly
        ? '${badge.label} · 点击用默认应用打开'
        : '${badge.label} · 点击用其他应用打开';
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Material(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFDFDFE),
          role: DunesColorRole.surface,
        ),
        child: InkWell(
          onTap: () => openNovaDeliverableDownload(
            context,
            resolver: resolver,
            file: file,
          ),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: DunesColors.resolve(
                  context,
                  DunesColors.borderSoft,
                  role: DunesColorRole.border,
                ),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D0F172A),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: badge.bg,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: badge.fg.withValues(alpha: 0.20),
                          ),
                        ),
                        child: Icon(badge.icon, size: 22, color: badge.fg),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                                context: context,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(width: 6),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor: badge.bg,
                            foregroundColor: badge.fg,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => openNovaDeliverableDownload(
                            context,
                            resolver: resolver,
                            file: file,
                          ),
                          icon: Icon(
                            isHtml
                                ? Icons.slideshow_rounded
                                : canPreview
                                ? Icons.visibility_outlined
                                : Icons.open_in_new_rounded,
                            size: 14,
                          ),
                          label: Text(
                            isHtml
                                ? '演示'
                                : canPreview
                                ? '预览'
                                : '打开',
                            style: DunesTypography.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: badge.fg,
                              context: context,
                            ),
                          ),
                        ),
                      ],
                      if (onContinueEdit != null) ...[
                        const SizedBox(width: 2),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: '继续修改此文件',
                          onPressed: onContinueEdit,
                          icon: Icon(
                            Icons.edit_note_rounded,
                            size: 19,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 2),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        tooltip: '保存到本地',
                        onPressed: () => openNovaDeliverableDownloadOnly(
                          context,
                          resolver: resolver,
                          file: file,
                        ),
                        icon: Icon(
                          Icons.download_rounded,
                          size: 18,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (canPreview) ...[
                    const SizedBox(height: 10),
                    NovaInlineDocumentGlass(resolver: resolver, file: file),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NovaC4ImageThumb extends StatefulWidget {
  const NovaC4ImageThumb({
    super.key,
    required this.resolver,
    required this.url,
    required this.objectKey,
    this.fileName = 'image.jpg',
    this.maxWidth = 170,
    this.bucket = 'im-attachments',
    this.previewBytes,
  });

  final NovaMediaResolver resolver;
  final String url;
  final String objectKey;
  final String fileName;
  final double maxWidth;
  final String bucket;
  final Uint8List? previewBytes;

  @override
  State<NovaC4ImageThumb> createState() => _NovaC4ImageThumbState();
}

class _NovaC4ImageThumbState extends State<NovaC4ImageThumb> {
  late Future<_NovaResolvedImage> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = _resolve();
  }

  @override
  void didUpdateWidget(NovaC4ImageThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.objectKey != widget.objectKey ||
        oldWidget.previewBytes != widget.previewBytes) {
      setState(() {
        _loadFuture = _resolve();
      });
    }
  }

  Future<_NovaResolvedImage> _resolve() async {
    final local = widget.previewBytes;
    if (local != null && local.isNotEmpty) {
      return _NovaResolvedImage.bytes(local);
    }
    final bytes = await widget.resolver.loadAttachmentImageBytes(
      url: widget.url,
      objectKey: widget.objectKey,
      bucket: widget.bucket,
    );
    if (bytes != null && bytes.isNotEmpty) {
      return _NovaResolvedImage.bytes(bytes);
    }
    try {
      final resolved = await widget.resolver.resolveAttachmentAccessUrl(
        url: widget.url,
        objectKey: widget.objectKey,
        bucket: widget.bucket,
      );
      if (resolved.startsWith('http')) {
        return _NovaResolvedImage.publicUrl(resolved);
      }
    } catch (_) {}
    return const _NovaResolvedImage.failed();
  }

  Widget _imageWidget(Widget image) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(width: widget.maxWidth, child: image),
    );
  }

  Widget _broken() {
    return SizedBox(
      width: widget.maxWidth,
      height: 96,
      child: Icon(
        Icons.broken_image_outlined,
        color: DunesColors.resolve(
          context,
          DunesColors.text3,
        ).withValues(alpha: 0.9),
      ),
    );
  }

  Widget _body(_NovaResolvedImage image) {
    if (image.bytes != null && image.bytes!.isNotEmpty) {
      return Image.memory(
        image.bytes!,
        width: widget.maxWidth,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _broken(),
      );
    }
    final publicUrl = image.publicUrl ?? '';
    if (publicUrl.isEmpty) return _broken();
    if (kIsWeb) {
      return buildCorsSafeImage(
        url: publicUrl,
        width: widget.maxWidth,
        height: 120,
        fit: BoxFit.cover,
      );
    }
    return Image.network(
      publicUrl,
      width: widget.maxWidth,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _broken(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_NovaResolvedImage>(
      future: _loadFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return SizedBox(
            width: widget.maxWidth,
            height: 96,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final image = snap.data ?? const _NovaResolvedImage.failed();
        if (image.failed) return _broken();
        return GestureDetector(
          onTap: () => showNovaImagePreview(
            context,
            resolver: widget.resolver,
            url: image.publicUrl ?? widget.url,
            objectKey: widget.objectKey,
            fileName: widget.fileName,
            bucket: widget.bucket,
            previewBytes: image.bytes ?? widget.previewBytes,
          ),
          child: _imageWidget(_body(image)),
        );
      },
    );
  }
}

class NovaC4VoiceBubble extends StatefulWidget {
  const NovaC4VoiceBubble({
    super.key,
    required this.resolver,
    required this.url,
    required this.objectKey,
    required this.durationSec,
    required this.messageKey,
  });

  final NovaMediaResolver resolver;
  final String url;
  final String objectKey;
  final int durationSec;
  final String messageKey;

  @override
  State<NovaC4VoiceBubble> createState() => _NovaC4VoiceBubbleState();
}

class _NovaC4VoiceBubbleState extends State<NovaC4VoiceBubble> {
  @override
  void initState() {
    super.initState();
    ChatVoicePlayer.instance.addListener(_onVoice);
  }

  @override
  void dispose() {
    ChatVoicePlayer.instance.removeListener(_onVoice);
    super.dispose();
  }

  void _onVoice() => setState(() {});

  Future<void> _play() async {
    final source = widget.url.isNotEmpty ? widget.url : widget.objectKey;
    if (source.isEmpty) return;
    final resolved = await widget.resolver.resolve(source);
    await ChatVoicePlayer.instance.toggle(widget.messageKey, resolved);
  }

  @override
  Widget build(BuildContext context) {
    final playing = ChatVoicePlayer.instance.playingKey == widget.messageKey;
    return InkWell(
      onTap: _play,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: playing
              ? DunesColors.resolve(
                  context,
                  DunesColors.accentSoft,
                  role: DunesColorRole.surface,
                )
              : DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "${widget.durationSec}'",
              style: DunesTypography.mono(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              playing ? Icons.pause_rounded : Icons.volume_up_rounded,
              size: 16,
              color: DunesColors.resolve(context, DunesColors.accentDeep),
            ),
          ],
        ),
      ),
    );
  }
}

class NovaC4FileLink extends StatelessWidget {
  const NovaC4FileLink({
    super.key,
    required this.resolver,
    required this.url,
    required this.objectKey,
    required this.fileName,
    this.previewBytes,
    this.onDarkBubble = true,
    this.bucket = 'im-attachments',
    this.onTap,
  });

  final NovaMediaResolver resolver;
  final String url;
  final String objectKey;
  final String fileName;
  final Uint8List? previewBytes;
  final bool onDarkBubble;
  final String bucket;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iconColor = onDarkBubble
        ? DunesColors.resolve(context, Colors.white70)
        : DunesColors.resolve(context, DunesColors.accentDeep);
    final textColor = onDarkBubble
        ? DunesColors.resolve(context, Colors.white)
        : DunesColors.resolve(context, DunesColors.text);
    return InkWell(
      onTap:
          onTap ??
          () => openNovaFileDownload(
            context,
            resolver: resolver,
            url: url,
            objectKey: objectKey,
            fileName: fileName,
            bucket: bucket,
            previewBytes: previewBytes,
          ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.attach_file,
            size: 16,
            color: DunesColors.resolveNullable(context, iconColor),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              fileName,
              style: DunesTypography.sans(
                fontSize: 13,
                color: textColor,
                context: context,
              ).copyWith(decoration: TextDecoration.underline),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';

/// 从微信等外部应用传入沙丘的单个文件。
class SharedIncomingFile {
  const SharedIncomingFile({
    required this.path,
    required this.name,
    required this.mimeType,
    required this.size,
  });

  final String path;
  final String name;
  final String mimeType;
  final int size;

  bool get isImage {
    final m = mimeType.toLowerCase();
    if (m.startsWith('image/')) return true;
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.heic');
  }

  bool get isTextLike {
    final m = mimeType.toLowerCase();
    if (m.startsWith('text/') || m == 'application/json') return true;
    final lower = name.toLowerCase();
    return lower.endsWith('.txt') ||
        lower.endsWith('.md') ||
        lower.endsWith('.json') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.log');
  }

  String get formattedSize {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory SharedIncomingFile.fromMap(Map<Object?, Object?> raw) {
    final path = (raw['path'] ?? '').toString().trim();
    final name = (raw['name'] ?? '').toString().trim();
    final mime = (raw['mimeType'] ?? '').toString().trim();
    final sizeNum = raw['size'];
    final size = sizeNum is num ? sizeNum.toInt() : 0;
    final fallbackName = path.split(RegExp(r'[/\\]')).last;
    final resolvedName = name.isNotEmpty ? name : fallbackName;
    final resolvedMime = mime.isNotEmpty
        ? mime
        : (lookupMimeType(resolvedName) ?? 'application/octet-stream');
    return SharedIncomingFile(
      path: path,
      name: resolvedName.isEmpty ? '外部文件' : resolvedName,
      mimeType: resolvedMime,
      size: size,
    );
  }
}

/// 从外部应用传入沙丘的一次分享批次。
class SharedIncomingPayload {
  const SharedIncomingPayload({
    this.files = const <SharedIncomingFile>[],
    this.text = '',
    this.subject = '',
  });

  final List<SharedIncomingFile> files;
  final String text;
  final String subject;

  bool get isEmpty => files.isEmpty && text.trim().isEmpty;

  factory SharedIncomingPayload.fromMap(Map<Object?, Object?> raw) {
    final rawFiles = raw['files'];
    final files = <SharedIncomingFile>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        if (item is Map) {
          final f = SharedIncomingFile.fromMap(item);
          if (f.path.isNotEmpty) files.add(f);
        }
      }
    }
    final text = (raw['text'] ?? '').toString().trim();
    final subject = (raw['subject'] ?? '').toString().trim();
    return SharedIncomingPayload(
      files: List<SharedIncomingFile>.unmodifiable(files),
      text: text,
      subject: subject,
    );
  }
}

/// 沙丘双向系统分享桥接（dunes/share）：
/// - 外发：调起 Android / iOS 系统分享面板（支持一键转发到微信好友/群）。
/// - 接收：监听来自微信等外部应用的「用其他应用打开 / 系统分享」文件与文本。
class ExternalShareService {
  ExternalShareService._();

  static final ExternalShareService instance = ExternalShareService._();
  static const MethodChannel _channel = MethodChannel('dunes/share');

  final StreamController<SharedIncomingPayload> _incomingController =
      StreamController<SharedIncomingPayload>.broadcast();
  bool _handlerInstalled = false;

  bool get isMobileSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Stream<SharedIncomingPayload> get incomingStream =>
      _incomingController.stream;

  /// 注册原生回调并取出冷启动期间暂存的外部文件（如有）。
  Future<SharedIncomingPayload?> ensureListeningAndConsumePending() async {
    if (!isMobileSupported) return null;
    if (!_handlerInstalled) {
      _handlerInstalled = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onSharedIncoming' && call.arguments is Map) {
          final raw = SharedIncomingPayload.fromMap(
            call.arguments as Map<Object?, Object?>,
          );
          if (!raw.isEmpty) {
            final normalized = await normalizeIncomingPayload(raw);
            if (!normalized.isEmpty) {
              _incomingController.add(normalized);
            }
          }
        }
      });
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('consumePendingShared');
      if (raw is Map) {
        final payload = SharedIncomingPayload.fromMap(raw);
        if (!payload.isEmpty) {
          return await normalizeIncomingPayload(payload);
        }
      }
    } catch (_) {
      // 平台未注册或热重载期间静默忽略。
    }
    return null;
  }

  /// 对外部传入载荷做自动规范化：
  /// 识别微信多选/转发导出的 `聊天记录_xxx.zip`（内含 `聊天记录.txt` 与
  /// `聊天记录内的图片、视频和文件/`），自动拆包还原为真实的图片/GIF/文档与有效聊天文本；
  /// 普通 `.zip` 压缩包保持原样不动。
  @visibleForTesting
  static Future<SharedIncomingPayload> normalizeIncomingPayload(
    SharedIncomingPayload payload, {
    Directory? extractBaseDir,
  }) async {
    if (payload.files.isEmpty) return payload;
    final outFiles = <SharedIncomingFile>[];
    final extraTexts = <String>[];
    var changed = false;

    for (final f in payload.files) {
      final unpacked = await _tryUnpackWeChatExportZip(
        f,
        extractBaseDir: extractBaseDir,
      );
      if (unpacked == null) {
        outFiles.add(f);
      } else {
        changed = true;
        outFiles.addAll(unpacked.files);
        if (unpacked.text.isNotEmpty) {
          extraTexts.add(unpacked.text);
        }
      }
    }

    final fileNames = outFiles.map((f) => f.name).toList(growable: false);
    final filteredDirectText = _filterWeChatPlaceholderText(
      payload.text,
      hasExtractedFiles: outFiles.isNotEmpty,
      fileNames: fileNames,
    );
    final mergedText = <String>[
      if (filteredDirectText.isNotEmpty) filteredDirectText,
      ...extraTexts,
    ].join('\n\n').trim();

    if (!changed && mergedText == payload.text) return payload;
    return SharedIncomingPayload(
      files: List<SharedIncomingFile>.unmodifiable(outFiles),
      text: mergedText,
      subject: payload.subject,
    );
  }

  static Future<({List<SharedIncomingFile> files, String text})?>
  _tryUnpackWeChatExportZip(
    SharedIncomingFile file, {
    Directory? extractBaseDir,
  }) async {
    final lowerName = file.name.toLowerCase();
    if (!lowerName.endsWith('.zip') &&
        file.mimeType.toLowerCase() != 'application/zip') {
      return null;
    }
    final diskFile = File(file.path);
    if (!await diskFile.exists()) return null;

    Archive archive;
    try {
      final bytes = await diskFile.readAsBytes();
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      return null;
    }

    // 仅当 ZIP 符合微信「聊天记录」导出包特征时才自动拆包，普通压缩包绝不误拆。
    var hasChatTxt = false;
    var hasMediaDir = false;
    for (final entry in archive) {
      final norm = entry.name.replaceAll('\\', '/');
      if (norm == '聊天记录.txt' || norm.endsWith('/聊天记录.txt')) {
        hasChatTxt = true;
      }
      if (norm.contains('聊天记录内的图片、视频和文件/')) {
        hasMediaDir = true;
      }
    }
    if (!hasChatTxt && !hasMediaDir) return null;

    final baseDir = extractBaseDir ?? await getTemporaryDirectory();
    final outDir = Directory(
      '${baseDir.path}${Platform.pathSeparator}wechat_unpack_${DateTime.now().microsecondsSinceEpoch}',
    );
    await outDir.create(recursive: true);

    final extractedFiles = <SharedIncomingFile>[];
    String chatLogRaw = '';
    var idx = 0;

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final norm = entry.name.replaceAll('\\', '/');
      if (norm.startsWith('__MACOSX/') ||
          norm.contains('/.DS_Store') ||
          norm.endsWith('.DS_Store')) {
        continue;
      }
      final rawBytes = entry.content;
      if (rawBytes is! List<int> || rawBytes.isEmpty) continue;
      final data = rawBytes is Uint8List
          ? rawBytes
          : Uint8List.fromList(rawBytes);

      if (norm == '聊天记录.txt' || norm.endsWith('/聊天记录.txt')) {
        chatLogRaw = utf8.decode(data, allowMalformed: true).trim();
        continue;
      }

      idx++;
      final rawLeaf = norm.split('/').last.trim();
      var safeName = rawLeaf
          .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_')
          .trim();
      if (safeName.isEmpty || safeName == '.' || safeName == '..') {
        safeName = 'wechat_file_$idx';
      }
      // 若压缩包内文件无扩展名，按魔数补齐真实后缀（GIF/PNG/JPG/WEBP/PDF 等）。
      if (!safeName.contains('.')) {
        final ext = _guessExtFromMagic(data);
        if (ext != null) safeName = '$safeName.$ext';
      }
      var dest = File('${outDir.path}${Platform.pathSeparator}$safeName');
      if (await dest.exists()) {
        dest = File('${outDir.path}${Platform.pathSeparator}${idx}_$safeName');
      }
      await dest.writeAsBytes(data, flush: true);
      final mime = lookupMimeType(safeName) ?? 'application/octet-stream';
      extractedFiles.add(
        SharedIncomingFile(
          path: dest.path,
          name: safeName,
          mimeType: mime,
          size: data.length,
        ),
      );
    }

    // 如果已提取出真实媒体/文件，且 聊天记录.txt 里只有 “[图片] / [动画表情] / [文件]” 等占位符，
    // 则不再附带无意义的纯占位文本。
    final effectiveText = _filterWeChatPlaceholderText(
      chatLogRaw,
      hasExtractedFiles: extractedFiles.isNotEmpty,
      fileNames: extractedFiles.map((f) => f.name),
    );

    if (extractedFiles.isEmpty && effectiveText.isEmpty) {
      return null;
    }
    return (files: extractedFiles, text: effectiveText);
  }

  static String _filterWeChatPlaceholderText(
    String raw, {
    required bool hasExtractedFiles,
    Iterable<String> fileNames = const <String>[],
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!hasExtractedFiles) return trimmed;

    final knownNames = fileNames
        .map((n) => n.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toSet();

    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    // 匹配微信/系统转发自动附带的占位文本：
    // - 纯占位标签："[图片]" / "[文件]" / "[动画表情]" / "[表情]" / "[视频]" / "[语音]"
    // - 微信转发附带的带文件名占位："·[图片] 微信图片_xxx.jpg" / "·[文件] xxx.html" / "[文件] xxx.pdf"
    // - 分隔线或纯日期时间行
    final purePlaceholderRe = RegExp(
      r'^(?:[·•\-\*\s]*\[?(?:图片|动画表情|表情|视频|文件|语音)\]?|[-—_\s]*|\d{4}[-/]\d{1,2}[-/]\d{1,2}.*)$',
    );
    final taggedWithSuffixRe = RegExp(
      r'^([·•])?\s*\[(?:图片|动画表情|表情|视频|文件|语音)\]\s*(.+)$',
    );
    final fileExtRe = RegExp(r'\.[a-zA-Z0-9]{1,8}$');

    bool isPlaceholderLine(String line) {
      // 去掉 "姓名 2026-12-21 20:00:00:" 前缀后检查正文
      final body = line.replaceFirst(RegExp(r'^.+[:：]\s*'), '').trim();
      if (body.isEmpty) return true;
      if (purePlaceholderRe.hasMatch(body)) return true;

      final tagged = taggedWithSuffixRe.firstMatch(body);
      if (tagged != null) {
        final hasWeChatDot = tagged.group(1) != null;
        final suffix = (tagged.group(2) ?? '').trim();
        if (hasWeChatDot ||
            fileExtRe.hasMatch(suffix) ||
            knownNames.contains(suffix.toLowerCase())) {
          return true;
        }
      }

      final bare = body
          .replaceFirst(RegExp(r'^[·•\-\*\s]+'), '')
          .trim()
          .toLowerCase();
      if (knownNames.contains(bare)) return true;
      return false;
    }

    final hasMeaningful = lines.any((line) => !isPlaceholderLine(line));
    return hasMeaningful ? trimmed : '';
  }

  static String? _guessExtFromMagic(Uint8List b) {
    if (b.length < 4) return null;
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) {
      return 'gif';
    }
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return 'png';
    }
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpg';
    if (b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) {
      return 'pdf';
    }
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  /// 调起系统分享发送纯文本（可选微信好友/群等）。
  Future<bool> shareText(String text, {String? subject}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    if (!isMobileSupported) return false;
    final ok = await _channel.invokeMethod<bool>('shareText', <String, dynamic>{
      'text': trimmed,
      if (subject != null && subject.trim().isNotEmpty)
        'subject': subject.trim(),
    });
    return ok == true;
  }

  /// 调起系统分享发送本地文件（可选微信好友/群等）。
  Future<bool> shareFiles(
    List<String> paths, {
    String? mimeType,
    String? text,
    String? subject,
  }) async {
    final valid = paths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (valid.isEmpty || !isMobileSupported) return false;
    final ok = await _channel.invokeMethod<bool>('shareFiles', <String, dynamic>{
      'paths': valid,
      if (mimeType != null && mimeType.trim().isNotEmpty)
        'mimeType': mimeType.trim(),
      if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
      if (subject != null && subject.trim().isNotEmpty)
        'subject': subject.trim(),
    });
    return ok == true;
  }

  /// 将内存字节写入临时分享目录并调起系统分享（支持微信转发）。
  Future<bool> shareBytes({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    String? text,
  }) async {
    if (bytes.isEmpty || !isMobileSupported) return false;
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}${Platform.pathSeparator}outgoing_share');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeName = fileName
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_')
        .trim();
    final resolvedName = safeName.isEmpty ? 'shared_file' : safeName;
    final file = File('${dir.path}${Platform.pathSeparator}$resolvedName');
    await file.writeAsBytes(bytes, flush: true);
    final resolvedMime = (mimeType ?? '').trim().isNotEmpty
        ? mimeType!.trim()
        : (lookupMimeType(resolvedName) ?? 'application/octet-stream');
    return shareFiles(
      <String>[file.path],
      mimeType: resolvedMime,
      text: text,
    );
  }
}

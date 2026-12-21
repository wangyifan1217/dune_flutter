import 'dart:async';
import 'dart:io';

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
          final payload = SharedIncomingPayload.fromMap(
            call.arguments as Map<Object?, Object?>,
          );
          if (!payload.isEmpty) {
            _incomingController.add(payload);
          }
        }
      });
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('consumePendingShared');
      if (raw is Map) {
        final payload = SharedIncomingPayload.fromMap(raw);
        if (!payload.isEmpty) return payload;
      }
    } catch (_) {
      // 平台未注册或热重载期间静默忽略。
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

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/platform/desktop_features.dart';

const _kChannel = MethodChannel('nova.dunes/desktop_file_drag');

/// 当前从会话气泡拖出的本地文件（用于忽略拖回当前会话的误投放）。
class ChatDesktopFileDragSession {
  ChatDesktopFileDragSession._();

  static List<String> paths = const [];
  static DateTime? endedAt;

  static bool shouldIgnoreChatDrop(Iterable<String> droppedPaths) {
    final srcs = paths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (srcs.isEmpty) return false;
    final dropped = droppedPaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (dropped.length != srcs.length) return false;
    final normalizedSrcs = srcs.map(_normalize).toSet();
    final normalizedDropped = dropped.map(_normalize).toSet();
    if (normalizedDropped.length != normalizedSrcs.length ||
        !normalizedSrcs.containsAll(normalizedDropped)) {
      return false;
    }
    final ended = endedAt;
    if (ended == null) return true;
    return DateTime.now().difference(ended) < const Duration(milliseconds: 800);
  }

  static String _normalize(String value) =>
      value.replaceAll('/', '\\').toLowerCase();
}

/// 把会话里已落盘的文件/图片（支持单文件或多文件）拖到资源管理器或 Finder。
///
/// 仅 Windows / macOS 生效；操作为复制，不会挪走应用内缓存。
class ChatDesktopFileDrag extends StatefulWidget {
  const ChatDesktopFileDrag({
    super.key,
    required this.fileName,
    this.resolveLocalPath,
    this.resolveLocalPaths,
    required this.child,
    this.enabled = true,
  }) : assert(resolveLocalPath != null || resolveLocalPaths != null);

  final String fileName;
  final Future<String?> Function()? resolveLocalPath;
  final Future<List<String>> Function()? resolveLocalPaths;
  final Widget child;
  final bool enabled;

  @override
  State<ChatDesktopFileDrag> createState() => _ChatDesktopFileDragState();
}

class _ChatDesktopFileDragState extends State<ChatDesktopFileDrag> {
  var _starting = false;
  Future<List<String>>? _warmPaths;

  Future<List<String>> _resolveAll() async {
    if (widget.resolveLocalPaths != null) {
      final list = await widget.resolveLocalPaths!();
      return list
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList(growable: false);
    }
    final single = ((await widget.resolveLocalPath?.call()) ?? '').trim();
    return single.isEmpty ? const <String>[] : <String>[single];
  }

  void _warm() {
    _warmPaths ??= _resolveAll();
  }

  Future<void> _beginDrag() async {
    if (_starting || !widget.enabled || !isDesktopCommOnly) return;
    _starting = true;
    _warm();
    try {
      final resolved = await _warmPaths;
      _warmPaths = null;
      final paths = (resolved ?? const <String>[])
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList(growable: false);
      if (!mounted || paths.isEmpty) return;
      ChatDesktopFileDragSession.paths = paths;
      ChatDesktopFileDragSession.endedAt = null;
      try {
        await _kChannel.invokeMethod<void>('start', <String, dynamic>{
          'paths': paths,
          'fileName': widget.fileName,
        });
      } finally {
        ChatDesktopFileDragSession.endedAt = DateTime.now();
      }
    } on MissingPluginException {
      // 旧包未带原生通道时静默忽略。
    } catch (_) {
    } finally {
      _starting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || !isDesktopCommOnly) return widget.child;
    return Listener(
      onPointerDown: (_) => _warm(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) {
          unawaited(_beginDrag());
        },
        child: widget.child,
      ),
    );
  }
}

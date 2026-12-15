import 'package:flutter/widgets.dart';

/// Web / 非 IO 平台：不支持拖出到本地，原样展示子组件。
class ChatDesktopFileDragSession {
  ChatDesktopFileDragSession._();

  static bool shouldIgnoreChatDrop(Iterable<String> droppedPaths) => false;
}

class ChatDesktopFileDrag extends StatelessWidget {
  const ChatDesktopFileDrag({
    super.key,
    required this.fileName,
    this.resolveLocalPath,
    this.resolveLocalPaths,
    required this.child,
    this.enabled = true,
  });

  final String fileName;
  final Future<String?> Function()? resolveLocalPath;
  final Future<List<String>> Function()? resolveLocalPaths;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => child;
}

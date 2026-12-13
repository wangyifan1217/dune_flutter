/// A host-initiated request to open a new (or active) Turtle chat with context.
final class HostAskRequest {
  const HostAskRequest({
    required this.requestId,
    required this.title,
    required this.contextText,
    this.prompt,
    this.autoSend = false,
    this.imagePaths = const <String>[],
    this.filePaths = const <String>[],
    this.sourceType,
    this.sourceId,
  });

  final String requestId;
  final String title;
  final String contextText;
  final String? prompt;
  final bool autoSend;
  final List<String> imagePaths;
  final List<String> filePaths;
  final String? sourceType;
  final String? sourceId;

  String buildComposerText() {
    final ctx = contextText.trim();
    final p = (prompt ?? '').trim();
    if (ctx.isEmpty) return p;
    if (p.isEmpty) return '$ctx\n\n';
    return '$ctx\n\n$p';
  }
}

/// 工作台助手的轻量只读摘要，供宿主轻副驾驶切换并复用其人设 Prompt。
final class HostWorkspaceAssistant {
  const HostWorkspaceAssistant({
    required this.id,
    required this.name,
    required this.systemPrompt,
  });

  final String id;
  final String name;
  final String systemPrompt;
}

/// 从宿主轻副驾驶自动同步到工作台左侧「话题」明细的会话数据。
final class HostSyncedSession {
  const HostSyncedSession({
    required this.sessionId,
    required this.title,
    required this.messages,
    this.assistantId,
  });

  final String sessionId;
  final String title;
  final String? assistantId;
  final List<({String id, String role, String content, int createdAtMs})>
  messages;
}

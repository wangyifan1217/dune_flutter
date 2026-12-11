import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../auth/auth_session.dart';

bool turtleSessionMatches(AuthSession original, AuthSession? current) {
  if (current == null ||
      current.token.trim().isEmpty ||
      current.isExternalUser) {
    return false;
  }
  return original.userId == current.userId &&
      original.apiBase == current.apiBase;
}

class KelivoHostPage extends StatelessWidget {
  const KelivoHostPage({
    super.key,
    required this.session,
    this.onReturn,
    this.launchToken = 0,
    this.unreadBadgeCount = 0,
    this.focusMuted = false,
    this.onToggleFocusMuted,
    this.onWorkingStateChanged,
    this.onTaskCompleted,
    this.focusConversationRequest,
    this.isDrawer = false,
    this.onToggleExpandDrawer,
  });

  final AuthSession session;
  final VoidCallback? onReturn;
  final int launchToken;
  final int unreadBadgeCount;
  final bool focusMuted;
  final VoidCallback? onToggleFocusMuted;
  final void Function(bool working, String? activeTitle)? onWorkingStateChanged;
  final void Function(String conversationId, String title)? onTaskCompleted;
  final ValueListenable<String?>? focusConversationRequest;
  final bool isDrawer;
  final VoidCallback? onToggleExpandDrawer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: onReturn == null
            ? null
            : BackButton(onPressed: onReturn),
        title: const Text('Turtle AI 工作区'),
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Turtle AI 工作区暂不支持 Web 端，请在桌面端或移动端使用。'),
            if (onReturn != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onReturn,
                child: const Text('返回沙丘'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TurtleQuickReturnPill extends StatelessWidget {
  const TurtleQuickReturnPill({
    super.key,
    required this.onReturnToTurtle,
    required this.onDismiss,
    this.isWorking = false,
    this.workingTitle,
  });

  final VoidCallback onReturnToTurtle;
  final VoidCallback onDismiss;
  final bool isWorking;
  final String? workingTitle;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

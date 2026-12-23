import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Host-originated prompt request forwarded into embedded Kelivo chat.
class EmbeddedPromptPayload {
  const EmbeddedPromptPayload({
    required this.id,
    required this.prompt,
    this.autoSend = true,
    this.startNewChat = true,
  });

  final String id;
  final String prompt;
  final bool autoSend;
  final bool startNewChat;
}

/// Exposes the host's return action without making Kelivo depend on the host.
class EmbeddedNavigationScope extends InheritedWidget {
  const EmbeddedNavigationScope({
    super.key,
    required this.onReturn,
    required this.returnLabel,
    this.avatarBuilder,
    this.onHostUriTap,
    this.promptRequest,
    this.onPromptConsumed,
    this.assistantFooterActionsBuilder,
    this.assistantAttachmentsBuilder,
    this.emptyHomeTopBuilder,
    required super.child,
  });

  final VoidCallback onReturn;
  final String returnLabel;
  final Widget Function(BuildContext context, double size)? avatarBuilder;
  final bool Function(Uri uri)? onHostUriTap;
  final ValueListenable<EmbeddedPromptPayload?>? promptRequest;
  final ValueChanged<String>? onPromptConsumed;
  final List<Widget> Function(BuildContext context, String messageText)?
  assistantFooterActionsBuilder;
  final Widget? Function(BuildContext context, String rawMessageContent)?
  assistantAttachmentsBuilder;
  final Widget? Function(
    BuildContext context,
    ValueChanged<String> onSelectPrompt,
  )?
  emptyHomeTopBuilder;

  static EmbeddedNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EmbeddedNavigationScope>();

  /// Non-listening lookup safe to call from async callbacks and ValueNotifier listeners.
  static EmbeddedNavigationScope? readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EmbeddedNavigationScope>();

  @override
  bool updateShouldNotify(EmbeddedNavigationScope oldWidget) =>
      oldWidget.onReturn != onReturn ||
      oldWidget.returnLabel != returnLabel ||
      oldWidget.avatarBuilder != avatarBuilder ||
      oldWidget.onHostUriTap != onHostUriTap ||
      oldWidget.promptRequest != promptRequest ||
      oldWidget.onPromptConsumed != onPromptConsumed ||
      oldWidget.assistantFooterActionsBuilder !=
          assistantFooterActionsBuilder ||
      oldWidget.assistantAttachmentsBuilder != assistantAttachmentsBuilder ||
      oldWidget.emptyHomeTopBuilder != emptyHomeTopBuilder;
}

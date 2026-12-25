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

/// Document attachment passed to the host when intercepting composer sends.
class EmbeddedComposerDocument {
  const EmbeddedComposerDocument({
    required this.path,
    required this.fileName,
    required this.mime,
  });

  final String path;
  final String fileName;
  final String mime;
}

/// Payload passed to the host when a custom composer mode (e.g. Pro Mode)
/// intercepts a user send inside the chat stream.
class EmbeddedEffectiveContextMessage {
  const EmbeddedEffectiveContextMessage({
    required this.role,
    required this.content,
    this.isCompressionSummary = false,
    this.isOpaqueNativeCompaction = false,
  });

  final String role;
  final String content;
  final bool isCompressionSummary;
  final bool isOpaqueNativeCompaction;
}

class EmbeddedComposerSendRequest {
  const EmbeddedComposerSendRequest({
    required this.conversationId,
    required this.text,
    required this.imagePaths,
    required this.documents,
    this.recentUserPrompts = const <String>[],
    this.effectiveContextMessages = const <EmbeddedEffectiveContextMessage>[],
    this.contextVersion = '',
    required this.appendMessages,
    required this.updateAssistantMessage,
  });

  final String conversationId;
  final String text;
  final List<String> imagePaths;
  final List<EmbeddedComposerDocument> documents;

  /// Up to the last few effective user message texts in this conversation
  /// (derived from loadSelectedContextMessages, never raw getMessages).
  final List<String> recentUserPrompts;

  /// Effective local context messages resolved via the same pipeline as normal
  /// chat (loadSelectedContextMessages / ContextHistory), honoring clears,
  /// compression summaries, undo, branches, and version selections.
  final List<EmbeddedEffectiveContextMessage> effectiveContextMessages;

  /// Deterministic fingerprint of the effective context snapshot used for this
  /// send so the backend control plane can bind the task to this context version.
  final String contextVersion;

  /// Appends a user+assistant message pair and returns the assistant message ID
  /// so async work can update that assistant bubble in-place.
  final Future<String> Function({
    required String userContent,
    required String assistantContent,
    String? conversationTitle,
  })
  appendMessages;

  /// Updates an existing assistant message in-place and refreshes the chat view.
  final Future<void> Function(String messageId, String content)
  updateAssistantMessage;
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
    this.composerLeadingActionBuilder,
    this.composerBannerBuilder,
    this.composerHintBuilder,
    this.shouldInterceptSend,
    this.onInterceptSend,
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
  final Widget? Function(BuildContext context, String? conversationId)?
  composerLeadingActionBuilder;
  final Widget? Function(BuildContext context, String? conversationId)?
  composerBannerBuilder;
  final String? Function(BuildContext context, String? conversationId)?
  composerHintBuilder;
  final bool Function(String? conversationId)? shouldInterceptSend;
  final Future<bool> Function(
    BuildContext context,
    EmbeddedComposerSendRequest request,
  )?
  onInterceptSend;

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
      oldWidget.emptyHomeTopBuilder != emptyHomeTopBuilder ||
      oldWidget.composerLeadingActionBuilder != composerLeadingActionBuilder ||
      oldWidget.composerBannerBuilder != composerBannerBuilder ||
      oldWidget.composerHintBuilder != composerHintBuilder ||
      oldWidget.shouldInterceptSend != shouldInterceptSend ||
      oldWidget.onInterceptSend != onInterceptSend;
}

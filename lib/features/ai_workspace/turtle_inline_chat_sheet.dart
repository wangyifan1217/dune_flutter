import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'turtle_action_dock.dart';
import 'turtle_bridge.dart';
import 'turtle_entry_card.dart';
import 'turtle_inline_chat_service.dart';

/// 嵌入式原地 Turtle 对话视图：
/// 可直接嵌在「饕」主页内，也可在任意沙丘业务页作为半屏/侧栏轻浮层弹出，无需跳出到重型工作区。
class TurtleInlineChatView extends StatefulWidget {
  const TurtleInlineChatView({
    super.key,
    required this.session,
    this.initialPrompt,
    this.initialDisplayTitle,
    this.onFillBack,
    this.onAfterFillBack,
  });

  final AuthSession session;
  final String? initialPrompt;
  final String? initialDisplayTitle;
  final ValueChanged<String>? onFillBack;
  final VoidCallback? onAfterFillBack;

  @override
  State<TurtleInlineChatView> createState() => TurtleInlineChatViewState();
}

class TurtleInlineChatViewState extends State<TurtleInlineChatView> {
  late final TurtleInlineChatService _service = TurtleInlineChatService(
    session: widget.session,
  );
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  final List<TurtleInlineMessage> _messages = <TurtleInlineMessage>[];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final initial = (widget.initialPrompt ?? '').trim();
    if (initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            sendPrompt(
              initial,
              displayUserText: widget.initialDisplayTitle,
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _service.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void clearConversation() {
    if (_sending) return;
    _service.reset();
    setState(() => _messages.clear());
  }

  Future<void> sendPrompt(
    String prompt, {
    String? displayUserText,
  }) async {
    final text = prompt.trim();
    if (text.isEmpty || _sending) return;

    final userMsg = TurtleInlineMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      role: 'user',
      content: (displayUserText ?? '').trim().isNotEmpty
          ? displayUserText!.trim()
          : text,
    );
    final assistantId = 'a_${DateTime.now().microsecondsSinceEpoch}';
    final assistantMsg = TurtleInlineMessage(
      id: assistantId,
      role: 'assistant',
      content: '',
      statusText: 'Turtle 正在思考…',
      isStreaming: true,
    );

    setState(() {
      _sending = true;
      _messages.add(userMsg);
      _messages.add(assistantMsg);
    });
    _scrollToBottom();

    try {
      final finalAnswer = await _service.send(
        userText: text,
        onDelta: (accumulated, status) {
          if (!mounted) return;
          final idx = _messages.indexWhere((m) => m.id == assistantId);
          if (idx < 0) return;
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              content: accumulated,
              statusText: status,
              isStreaming: true,
            );
          });
          _scrollToBottom();
        },
      );
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            content: finalAnswer.trim().isEmpty
                ? '（已完成操作，请查看下方确认卡片）'
                : finalAnswer,
            statusText: '',
            isStreaming: false,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      final errText = e.toString().replaceFirst('Exception: ', '');
      if (idx >= 0) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            content: '请求失败：$errText',
            statusText: '',
            isStreaming: false,
            isError: true,
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _handleInputSubmit() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    _inputCtrl.clear();
    unawaited(sendPrompt(text));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF14121B) : const Color(0xFFF7F5FB);
    final surface = isDark ? const Color(0xFF1E1B29) : Colors.white;
    final border = isDark ? const Color(0xFF2E293D) : const Color(0xFFE9E3F4);
    final ink = isDark ? const Color(0xFFF2EFFA) : const Color(0xFF1E192B);
    final muted = isDark ? const Color(0xFF9F98B2) : const Color(0xFF746E85);

    return ColoredBox(
      color: bg,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ListView.separated(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  itemCount: _messages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final msg = _messages[index];
                    if (msg.role == 'user') {
                      return Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 420),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: kTurtleBridgePurple,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(14),
                              topRight: Radius.circular(14),
                              bottomLeft: Radius.circular(14),
                              bottomRight: Radius.circular(4),
                            ),
                          ),
                          child: Text(
                            msg.content,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      );
                    }

                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 680),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(4),
                            topRight: Radius.circular(14),
                            bottomLeft: Radius.circular(14),
                            bottomRight: Radius.circular(14),
                          ),
                          border: Border.all(
                            color: msg.isError
                                ? const Color(0xFFDC2626).withValues(alpha: 0.4)
                                : border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (msg.statusText.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: msg.content.isNotEmpty ? 8 : 0,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                        color: kTurtleBridgePurple,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Flexible(
                                      child: Text(
                                        msg.statusText,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (msg.content.isNotEmpty)
                              SelectableText(
                                msg.content,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.55,
                                  color: msg.isError
                                      ? const Color(0xFFDC2626)
                                      : ink,
                                ),
                              ),
                            if (!msg.isStreaming &&
                                !msg.isError &&
                                msg.content.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  if (widget.onFillBack != null)
                                    _InlineActionPill(
                                      icon: Icons.reply_rounded,
                                      label: '回填沙丘',
                                      primary: true,
                                      onTap: () {
                                        widget.onFillBack!(msg.content.trim());
                                        showDunesToast(context, '已回填到沙丘输入框');
                                        widget.onAfterFillBack?.call();
                                      },
                                    ),
                                  _InlineActionPill(
                                    icon: Icons.copy_rounded,
                                    label: '复制',
                                    onTap: () {
                                      Clipboard.setData(
                                        ClipboardData(text: msg.content.trim()),
                                      );
                                      showDunesToast(context, '已复制回答');
                                    },
                                  ),
                                  _InlineActionPill(
                                    icon: Icons.menu_book_outlined,
                                    label: '存知识库',
                                    onTap: () => TurtleBridge.instance
                                        .queueSaveReplyToKb(msg.content),
                                  ),
                                  _InlineActionPill(
                                    icon: Icons.cloud_upload_outlined,
                                    label: '存微盘',
                                    onTap: () => TurtleBridge.instance
                                        .queueSaveReplyToDrive(msg.content),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const TurtlePendingActionDock(),
              ],
            ),
          ),
          // 底部多轮追问输入框
          Container(
            padding: EdgeInsets.fromLTRB(
              12,
              8,
              12,
              10 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              color: surface,
              border: Border(top: BorderSide(color: border, width: 0.8)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 3,
                    enabled: !_sending,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleInputSubmit(),
                    style: TextStyle(fontSize: 13.5, color: ink),
                    decoration: InputDecoration(
                      hintText: _sending ? 'Turtle 正在回复中…' : '继续追问 Turtle…',
                      hintStyle: TextStyle(fontSize: 13, color: muted),
                      isDense: true,
                      filled: true,
                      fillColor: bg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: kTurtleBridgePurple,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: kTurtleBridgePurple,
                    minimumSize: const Size(38, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: _sending ? null : _handleInputSubmit,
                  child: const Icon(
                    Icons.arrow_upward_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineActionPill extends StatelessWidget {
  const _InlineActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: primary
              ? kTurtleBridgePurple
              : kTurtleBridgePurple.withValues(alpha: isDark ? 0.2 : 0.09),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: primary ? Colors.white : kTurtleBridgePurple,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: primary ? Colors.white : kTurtleBridgePurple,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 在沙丘当前页面原地弹出 Turtle 轻答浮层（移动端底部 80% 弹层 / PC 端右侧 460px 抽屉），
/// 无需跳出到重型工作区，点右上角可随时切进完整 Turtle 工作区。
Future<void> showTurtleInlineSheet({
  required BuildContext context,
  required AuthSession session,
  required TurtleContextRequest request,
}) async {
  final wide = MediaQuery.sizeOf(context).width >= 900;

  Widget buildSheetBody(BuildContext sheetCtx) {
    final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
    final headerBg = isDark ? const Color(0xFF1C1926) : Colors.white;
    final border = isDark ? const Color(0xFF2E293D) : const Color(0xFFE9E3F4);
    final ink = isDark ? const Color(0xFFF2EFFA) : const Color(0xFF1E192B);

    return Material(
      color: headerBg,
      borderRadius: wide
          ? const BorderRadius.horizontal(left: Radius.circular(16))
          : const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (!wide)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: border, width: 0.8)),
            ),
            child: Row(
              children: [
                TurtleLogoMark(
                  width: 22,
                  height: 22,
                  variant: TurtleLogoVariant.inner,
                  rawOriginal: !isDark,
                  color: isDark ? Colors.white : const Color(0xFF111113),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    request.title.isNotEmpty ? request.title : 'Turtle 轻问答',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: kTurtleBridgePurple,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    TurtleBridge.instance.openFullWorkspace(
                      context,
                      request: request,
                    );
                  },
                  child: const Text(
                    '完整工作区',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  icon: const Icon(Icons.close_rounded, size: 19),
                  tooltip: '关闭',
                ),
              ],
            ),
          ),
          Expanded(
            child: TurtleInlineChatView(
              session: session,
              initialPrompt: request.prompt,
              initialDisplayTitle: request.title,
              onFillBack: request.onFillBack,
              onAfterFillBack: () {
                if (Navigator.of(sheetCtx).canPop()) {
                  Navigator.of(sheetCtx).pop();
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  if (wide) {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭 Turtle 轻问答',
      barrierColor: Colors.black.withValues(alpha: 0.24),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 460,
          height: MediaQuery.sizeOf(ctx).height,
          child: buildSheetBody(ctx),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic));
        return SlideTransition(position: offset, child: child);
      },
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.80,
      child: buildSheetBody(ctx),
    ),
  );
}

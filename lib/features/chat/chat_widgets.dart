import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout/chat_layout.dart';
import '../../core/platform/desktop_features.dart';
import '../../core/widgets/desktop_feedback_surface.dart';
import '../../core/widgets/dunes_text_selection_toolbar.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import 'chat_file_type_icon.dart';
import 'chat_quote.dart';
import '../conversation/conversation_models.dart';
import '../conversation/im_user_status.dart';
import '../conversation/inbox_format.dart';
import 'chat_voice_player.dart';
import 'im_ui_kit.dart';
import 'voice_asr_store.dart';

class ChatConvHeader extends StatelessWidget {
  const ChatConvHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onBack,
    this.onTapTitle,
    this.actions = const <Widget>[],
    this.leadingAvatar,
    this.showOnlineDot = false,
    this.showBackButton = true,
    this.imStatus,
    this.imStatusText,
    this.imStatusIcon,
    this.imStatusColor,
    this.showBottomBorder = true,
    this.titleOnly = false,
    this.titleDetail,
    this.titleBadge,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  /// 关掉后由外层按滚动位置自行画分割线。
  final bool showBottomBorder;
  final bool titleOnly;
  final String? titleDetail;
  final Widget? titleBadge;
  final VoidCallback? onTapTitle;
  final List<Widget> actions;
  final Widget? leadingAvatar;
  final bool showOnlineDot;
  final bool showBackButton;
  final String? imStatus;
  final String? imStatusText;
  final String? imStatusIcon;
  final String? imStatusColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: isDesktopCommOnly
          ? const BoxConstraints(minHeight: 68)
          : null,
      padding: isDesktopCommOnly
          ? EdgeInsets.fromLTRB(showBackButton ? 8 : 20, 11, 16, 11)
          : EdgeInsets.fromLTRB(
              showBackButton ? 4 : 12,
              titleOnly ? 2 : 8,
              8,
              titleOnly ? 2 : 10,
            ),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        border: Border(
          bottom: showBottomBorder
              ? BorderSide(
                  width: (1 / MediaQuery.devicePixelRatioOf(context))
                      .clamp(0.33, 0.5),
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.05),
                )
              : BorderSide.none,
        ),
      ),
      child: Row(
        children: [
          if (showBackButton)
            IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.chevron_left_rounded, size: 28),
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          if (!titleOnly && leadingAvatar != null) ...[
            GestureDetector(
              onTap: onTapTitle,
              child: isDesktopCommOnly && showOnlineDot
                  ? Stack(
                      clipBehavior: Clip.none,
                      children: [
                        leadingAvatar!,
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              color: DunesColors.resolve(
                                context,
                                DunesColors.green,
                                role: DunesColorRole.surface,
                              ),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.bgApp,
                                  role: DunesColorRole.surface,
                                ),
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : leadingAvatar!,
            ),
            SizedBox(width: isDesktopCommOnly ? 12 : 8),
          ],
          Expanded(
            child: GestureDetector(
              onTap: onTapTitle,
              behavior: HitTestBehavior.opaque,
              child: LayoutBuilder(
                builder: (context, headerBox) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: isDesktopCommOnly ? 16 : 15.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.01 * 15.5,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                        if (titleBadge case final badge?) ...[
                          const SizedBox(width: 6),
                          badge,
                        ],
                        if (titleDetail case final detail?) ...[
                          const SizedBox(width: 4),
                          Text(
                            detail,
                            maxLines: 1,
                            style: DunesTypography.sans(
                              fontSize: 12,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ],
                        if (!titleOnly &&
                            ImUserStatusCatalog.showsBadge(imStatus)) ...[
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: headerBox.maxWidth * 0.58,
                            ),
                            child: ImStatusBadge(
                              status: imStatus!,
                              text: imStatusText ?? '',
                              iconKey: imStatusIcon ?? '',
                              color: imStatusColor ?? '',
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (!titleOnly) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (showOnlineDot && !isDesktopCommOnly) ...[
                            Container(
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.only(right: 5),
                              decoration: BoxDecoration(
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.green,
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ],
                          Expanded(
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                fontSize: isDesktopCommOnly ? 12 : 11.5,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                                context: context,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (isDesktopCommOnly) const SizedBox(width: 12),
          ...actions.map(
            (action) => isDesktopCommOnly
                ? Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: action,
                  )
                : action,
          ),
        ],
      ),
    );
  }
}

class ChatQuickActions extends StatelessWidget {
  const ChatQuickActions({
    super.key,
    required this.onCamera,
    required this.onAlbum,
    required this.onFile,
    required this.onApproval,
    this.onCameraLongPress,
    this.onScreenshot,
    this.onAt,
    this.onEmoji,
    this.onVideo,
    this.showAt = false,
    this.showVideo = false,
    this.onHeightDrag,
    this.onCreateTask,
    this.onAssignTask,
    this.onCloudDoc,
    this.onQuickReply,
  });

  /// PC：拖动工具栏上沿调整输入区高度（deltaDy>0 为向下拖）。
  final ValueChanged<double>? onHeightDrag;
  final VoidCallback? onCreateTask;
  final VoidCallback? onAssignTask;
  final VoidCallback? onCloudDoc;
  final VoidCallback? onQuickReply;

  final VoidCallback onCamera;
  final VoidCallback onAlbum;
  final VoidCallback onFile;
  final VoidCallback onApproval;

  /// 长按拍照：录制小视频（微信式）。
  final VoidCallback? onCameraLongPress;

  /// PC：微信式区域截图（截完可预览编辑后发送）。
  final VoidCallback? onScreenshot;
  final VoidCallback? onAt;
  final VoidCallback? onEmoji;
  final VoidCallback? onVideo;
  final bool showAt;
  final bool showVideo;

  @override
  Widget build(BuildContext context) {
    final wide = isWideChatLayout(context);
    // PC 宽屏：图片 + 视频 + 截图 + 文件；APP：微信式宫格（相册 / 拍照长按拍视频 / 文件）。
    final cells = <_QaCell>[
      if (wide) ...[
        _QaCell(icon: Icons.photo_outlined, label: '图片', onTap: onAlbum),
        if (showVideo && onVideo != null)
          _QaCell(icon: Icons.videocam_outlined, label: '视频', onTap: onVideo!),
        if (onScreenshot != null)
          _QaCell(
            icon: Icons.crop_free_rounded,
            label: '截图',
            hint: 'Ctrl+Alt+A',
            onTap: onScreenshot!,
          ),
        _QaCell(icon: Icons.attach_file, label: '文件', onTap: onFile),
      ] else ...[
        _QaCell(icon: Icons.photo_outlined, label: '相册', onTap: onAlbum),
        _QaCell(
          icon: Icons.photo_camera_outlined,
          label: '拍照',
          onTap: onCamera,
          onLongPress: onCameraLongPress,
          hint: onCameraLongPress == null ? null : '长按拍视频',
        ),
        if (showVideo && onVideo != null)
          _QaCell(icon: Icons.videocam_outlined, label: '视频', onTap: onVideo!),
        _QaCell(icon: Icons.folder_outlined, label: '文件', onTap: onFile),
      ],
      _QaCell(
        icon: Icons.assignment_outlined,
        label: '转发审批',
        onTap: onApproval,
      ),
      if (onCloudDoc != null)
        _QaCell(
          icon: Icons.description_outlined,
          label: '云文档',
          onTap: onCloudDoc!,
        ),
      if (onCreateTask != null)
        _QaCell(icon: Icons.group_add_outlined, label: '协同任务', onTap: onCreateTask!),
      if (onAssignTask != null)
        _QaCell(icon: Icons.assignment_ind_outlined, label: '指派任务', onTap: onAssignTask!),
      if (showAt && onAt != null)
        _QaCell(
          icon: Icons.alternate_email,
          label: isDesktopCommOnly ? '@ 提及成员' : '@',
          onTap: onAt!,
        ),
      if (wide && onEmoji != null)
        _QaCell(
          icon: Icons.emoji_emotions_outlined,
          label: '表情',
          onTap: onEmoji!,
        ),
      if (onQuickReply != null)
        _QaCell(
          icon: Icons.bolt_rounded,
          label: '常用语',
          hint: wide ? '输入 / 唤起' : null,
          onTap: onQuickReply!,
        ),
    ];
    if (wide) {
      // PC：桌面 IM 的紧凑图标栏，靠左排列，名称和快捷键放在悬停提示里；
      // 上沿兼作输入区高度拖动条，透明融入 PC 悬浮圆角输入卡。
      final heightDrag = onHeightDrag;
      return SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heightDrag != null)
              MouseRegion(
                cursor: SystemMouseCursors.resizeUpDown,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) =>
                      heightDrag(details.delta.dy),
                  child: const SizedBox(height: 6),
                ),
              )
            else
              const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
              child: Wrap(
                spacing: 2,
                children: [
                  for (final c in cells)
                    Tooltip(
                      message: (c.hint ?? '').isNotEmpty
                          ? '${c.label}（${c.hint}）'
                          : c.label,
                      waitDuration: const Duration(milliseconds: 300),
                      child: Semantics(
                        button: true,
                        label: c.label,
                        child: DesktopFeedbackSurface(
                          borderRadius: BorderRadius.circular(8),
                          onTap: c.onTap,
                          // 触屏宽屏（iPad / Web）没有悬停提示，保留文字和手指可点的尺寸。
                          child: isDesktopCommOnly
                              ? SizedBox(
                                  width: 34,
                                  height: 32,
                                  child: Center(
                                    child: Icon(
                                      c.icon,
                                      size: 20,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text2,
                                      ),
                                    ),
                                  ),
                                )
                              : SizedBox(
                                  width: 60,
                                  height: 48,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        c.icon,
                                        size: 20,
                                        color: DunesColors.resolve(
                                          context,
                                          DunesColors.text2,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        c.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: DunesTypography.sans(
                                          fontSize: 10.5,
                                          color: DunesColors.text3,
                                          context: context,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    // APP：微信式宫格，每行最多 4 个。
    const cols = 4;
    final rows = <List<_QaCell>>[];
    for (var i = 0; i < cells.length; i += cols) {
      rows.add(
        cells.sublist(i, i + cols > cells.length ? cells.length : i + cols),
      );
    }
    return Container(
      width: double.infinity,
      color: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < cols; c++)
                  Expanded(
                    child: c < rows[r].length
                        ? _WeChatToolTile(cell: rows[r][c])
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WeChatToolTile extends StatelessWidget {
  const _WeChatToolTile({required this.cell});

  final _QaCell cell;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    return ImTapScale(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        HapticFeedback.selectionClick();
        cell.onTap();
      },
      onLongPress: cell.onLongPress,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ImVisualTokens.cardSurface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: ImVisualTokens.hairlineBorder(context),
                width: 0.7,
              ),
              boxShadow: ImVisualTokens.softCardShadow(context),
            ),
            child: Icon(
              cell.icon,
              size: 25,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            cell.label,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
          if ((cell.hint ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              cell.hint!,
              style: DunesTypography.sans(
                fontSize: 9.5,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QaCell {
  const _QaCell({
    required this.icon,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.hint,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? hint;
}

class ChatInputBar extends StatelessWidget {
  const ChatInputBar({
    super.key,
    required this.controller,
    required this.voiceMode,
    this.voiceEnabled = true,
    required this.sending,
    required this.onToggleVoice,
    required this.onSend,
    this.onPlus,
    this.plusOpen = false,
    this.onEmoji,
    this.onQuickReply,
    this.emojiPicker,
    this.secondaryIcon,
    this.onStop,
    this.onVoiceHoldStart,
    this.onVoiceHoldMove,
    this.onVoiceHoldEnd,
    this.onVoiceHoldCancel,
    this.recording = false,
    this.recordWillCancel = false,
    this.recordWillTranscribe = false,
    this.recordDurationMs = 0,
    this.enabled = true,
    this.hintText,
    this.focusNode,
    this.onInputFocused,
    this.onTapOutside,
    this.shouldKeepFocusAfterSend,
    this.showMobilePlusButton = true,
    this.backgroundColor,
    this.onAttemptPasteImage,
    this.inputHeight,
    this.onInputHeightDrag,
    this.showTopBorder = true,
    this.includeBottomSafeArea = true,
    this.onKeyIntercept,
  });

  final TextEditingController controller;
  final bool voiceMode;
  final bool voiceEnabled;
  final bool sending;
  final VoidCallback onToggleVoice;
  final VoidCallback onSend;

  /// 右侧「+」：展开/收起工具面板；有输入文字时改为「发送」按钮
  ///（荣耀等中文 IME 在多行输入下常只显示「换行」，不能只靠键盘发送）。
  final VoidCallback? onPlus;
  final bool plusOpen;
  final VoidCallback? onEmoji;
  final VoidCallback? onQuickReply;
  final Widget? emojiPicker;
  final IconData? secondaryIcon;
  final VoidCallback? onStop;
  final GestureLongPressStartCallback? onVoiceHoldStart;
  final GestureLongPressMoveUpdateCallback? onVoiceHoldMove;
  final GestureLongPressEndCallback? onVoiceHoldEnd;
  final VoidCallback? onVoiceHoldCancel;
  final bool recording;
  final bool recordWillCancel;
  final bool recordWillTranscribe;
  final int recordDurationMs;
  final bool enabled;
  final String? hintText;
  final FocusNode? focusNode;
  final VoidCallback? onInputFocused;

  /// 点输入框以外区域时回调（消息列表等）。移动端系统默认不会收起键盘。
  final VoidCallback? onTapOutside;

  /// 键盘「发送」会在 onSubmitted 后 unfocus；返回 false 时不要再抢回焦点。
  final bool Function()? shouldKeepFocusAfterSend;

  /// 个别纯文本会话（如机器人追问）不需要移动端「+」工具入口。
  final bool showMobilePlusButton;
  final Color? backgroundColor;

  /// 返回 true 表示已处理图片粘贴；false 则回退插入剪贴板文本。
  final Future<bool> Function()? onAttemptPasteImage;

  /// PC：固定输入框高度；为 null 时按 min/maxLines 自动增高。
  final double? inputHeight;

  /// PC：拖拽输入框上沿调整高度（deltaDy>0 为向下拖）。
  final ValueChanged<double>? onInputHeightDrag;

  /// 上方已有引用条时去掉顶部分割线，和输入区连成一块。
  final bool showTopBorder;

  /// 是否由输入栏自行承接底部系统安全区（IM 聊天页已由 `_ChatKeyboardSpacer`
  /// 统一承接安全区与键盘高度，传 false 避免双重叠加导致输入栏高悬）。
  final bool includeBottomSafeArea;

  /// 先于「Enter 发送」处理按键（如 @ 浮层的上下选择 / 回车确认）；IME 组字中不会调用。
  final KeyEventResult Function(KeyEvent event)? onKeyIntercept;

  @override
  Widget build(BuildContext context) {
    final wide = isWideChatLayout(context);
    final bottomInset = includeBottomSafeArea
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;
    final canResize = wide && onInputHeightDrag != null && inputHeight != null;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final showStop = sending && onStop != null;
        final interactionLocked = !enabled || (sending && !showStop);
        final effectiveVoiceMode = voiceEnabled && voiceMode;
        final showEmojiControl =
            !wide && (emojiPicker != null || onEmoji != null);
        final minLines = wide ? 3 : 1;
        final maxLines = wide ? 8 : 4;
        final fieldPadV = wide ? 14.0 : 10.0;
        final hasText = controller.text.trim().isNotEmpty;
        // 有字时展示「发送」；无字时展示「+」（若允许）。
        final showMobileTrailing =
            !effectiveVoiceMode &&
            !wide &&
            (showStop || hasText || showMobilePlusButton);
        final floatingCardMode = wide && backgroundColor == Colors.transparent;
        return TextFieldTapRegion(
          child: Container(
            padding: floatingCardMode
                ? const EdgeInsets.fromLTRB(4, 0, 4, 4)
                : EdgeInsets.fromLTRB(
                    wide ? 12 : 6,
                    canResize
                        ? 0
                        : (showTopBorder ? (wide ? 10 : 8) : (wide ? 6 : 4)),
                    wide ? 12 : 6,
                    bottomInset > 0
                        ? bottomInset + (wide ? 6 : 4)
                        : (wide ? 12.0 : 6.0),
                  ),
            decoration: BoxDecoration(
              color:
                  backgroundColor ??
                  DunesColors.resolve(
                    context,
                    DunesColors.imSurface,
                    role: DunesColorRole.surface,
                  ),
              border: showTopBorder
                  ? Border(
                      top: BorderSide(
                        color: DunesColors.resolve(
                          context,
                          DunesColors.borderSoft,
                          role: DunesColorRole.border,
                        ),
                      ),
                    )
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canResize)
                  _ComposerResizeHandle(onDrag: onInputHeightDrag!),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (voiceEnabled) ...[
                      if (wide)
                        _RoundIconBtn(
                          icon: effectiveVoiceMode
                              ? Icons.keyboard_outlined
                              : Icons.mic_none_rounded,
                          onTap: interactionLocked ? null : onToggleVoice,
                        )
                      else
                        Padding(
                          padding: _kMobileComposerButtonPad,
                          child: _WeChatCircleIconBtn(
                            icon: effectiveVoiceMode
                                ? Icons.keyboard_alt_outlined
                                : Icons.mic_none_rounded,
                            onTap: interactionLocked ? null : onToggleVoice,
                          ),
                        ),
                      SizedBox(width: wide ? 8 : 4),
                    ],
                    Expanded(
                      child: effectiveVoiceMode
                          ? GestureDetector(
                              onLongPressStart: interactionLocked
                                  ? null
                                  : onVoiceHoldStart,
                              onLongPressMoveUpdate: interactionLocked
                                  ? null
                                  : onVoiceHoldMove,
                              onLongPressEnd: interactionLocked
                                  ? null
                                  : onVoiceHoldEnd,
                              onLongPressCancel: interactionLocked
                                  ? null
                                  : onVoiceHoldCancel,
                              child: AnimatedContainer(
                                duration: ImVisualTokens.fastAnim,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: recording
                                      ? (recordWillCancel
                                            ? DunesColors.resolve(
                                                context,
                                                DunesColors.coral,
                                                role: DunesColorRole.surface,
                                              )
                                            : (recordWillTranscribe
                                                  ? const Color(0xFF4F6CE6)
                                                  : ImVisualTokens.purple))
                                      : ImVisualTokens.cardSurface(context),
                                  borderRadius: BorderRadius.circular(
                                    wide ? 10 : 12,
                                  ),
                                  border: recording
                                      ? null
                                      : Border.all(
                                          color: ImVisualTokens.hairlineBorder(
                                            context,
                                          ),
                                          width: 0.8,
                                        ),
                                  boxShadow: recording
                                      ? [
                                          BoxShadow(
                                            color:
                                                (recordWillCancel
                                                        ? DunesColors.coral
                                                        : ImVisualTokens.purple)
                                                    .withValues(alpha: 0.25),
                                            blurRadius: 12,
                                            offset: const Offset(0, 3),
                                          ),
                                        ]
                                      : const [],
                                ),
                                child: Text(
                                  recording
                                      ? (recordWillCancel
                                            ? '松开取消'
                                            : recordWillTranscribe
                                            ? '松开转文字 ${(recordDurationMs / 1000).toStringAsFixed(1)}s'
                                            : '松开发送 ${(recordDurationMs / 1000).toStringAsFixed(1)}s')
                                      : '按住 说话',
                                  style: DunesTypography.sans(
                                    fontSize: wide ? 13.5 : 15,
                                    fontWeight: FontWeight.w500,
                                    color: recording
                                        ? DunesColors.resolve(
                                            context,
                                            Colors.white,
                                          )
                                        : DunesColors.resolve(
                                            context,
                                            DunesColors.text2,
                                          ),
                                    context: context,
                                  ),
                                ),
                              ),
                            )
                          : wide
                          ? _PcComposerBox(
                              height: inputHeight ?? 108,
                              seamless: floatingCardMode,
                              controller: controller,
                              focusNode: focusNode,
                              enabled: enabled && !showStop,
                              // 框内另有发送行占高，垂直 padding 略收，避免拖矮后首行被裁切。
                              fieldPadV: 10,
                              hintText: hintText,
                              onInputFocused: onInputFocused,
                              onTapOutside: onTapOutside,
                              shouldKeepFocusAfterSend:
                                  shouldKeepFocusAfterSend,
                              onSend: interactionLocked ? null : onSend,
                              onAttemptPasteImage: interactionLocked
                                  ? null
                                  : onAttemptPasteImage,
                              onKeyIntercept: onKeyIntercept,
                              showStop: showStop,
                              sending: sending,
                              interactionLocked: interactionLocked,
                              onStop: onStop,
                            )
                          : _ChatTextField(
                              controller: controller,
                              focusNode: focusNode,
                              enabled: enabled && !showStop,
                              minLines: minLines,
                              maxLines: maxLines,
                              fixedHeight: inputHeight,
                              wide: wide,
                              fieldPadV: fieldPadV,
                              hintText: hintText,
                              onInputFocused: onInputFocused,
                              onTapOutside: onTapOutside,
                              shouldKeepFocusAfterSend:
                                  shouldKeepFocusAfterSend,
                              onSend: interactionLocked ? null : onSend,
                              onAttemptPasteImage: interactionLocked
                                  ? null
                                  : onAttemptPasteImage,
                              onKeyIntercept: onKeyIntercept,
                            ),
                    ),
                    if (showMobileTrailing) ...[
                      if (onQuickReply != null) ...[
                        const SizedBox(width: 2),
                        Padding(
                          padding: _kMobileComposerButtonPad,
                          child: _WeChatCircleIconBtn(
                            icon: Icons.bolt_rounded,
                            iconSize: 28,
                            onTap: interactionLocked ? null : onQuickReply,
                          ),
                        ),
                      ],
                      if (showEmojiControl) ...[
                        const SizedBox(width: 2),
                        if (emojiPicker != null)
                          emojiPicker!
                        else if (onEmoji != null)
                          Padding(
                            padding: _kMobileComposerButtonPad,
                            child: _WeChatCircleIconBtn(
                              icon:
                                  secondaryIcon ??
                                  Icons.emoji_emotions_outlined,
                              iconSize: 32,
                              onTap: interactionLocked ? null : onEmoji,
                            ),
                          ),
                      ],
                      const SizedBox(width: 2),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.centerRight,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeIn,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.7,
                                    end: 1,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          layoutBuilder: (current, previous) => Padding(
                            padding: _kMobileComposerButtonPad,
                            child: SizedBox(
                              height: _kMobileComposerButtonBox,
                              child: Stack(
                                alignment: Alignment.centerRight,
                                children: [...previous, ?current],
                              ),
                            ),
                          ),
                          child: showStop
                              ? _WeChatPlusBtn(
                                  key: const ValueKey('stop'),
                                  showStop: true,
                                  sending: sending,
                                  locked: false,
                                  plusOpen: false,
                                  onTap: onStop,
                                )
                              : hasText
                              ? _WeChatSendBtn(
                                  key: const ValueKey('send'),
                                  sending: sending,
                                  locked: interactionLocked,
                                  onTap: interactionLocked
                                      ? null
                                      : () {
                                          HapticFeedback.lightImpact();
                                          onSend();
                                        },
                                )
                              : _WeChatPlusBtn(
                                  key: const ValueKey('plus'),
                                  showStop: false,
                                  sending: sending,
                                  locked: interactionLocked,
                                  plusOpen: plusOpen,
                                  onTap: interactionLocked
                                      ? null
                                      : (onPlus ?? onSend),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// PC：输入框外壳，发送按钮落在框内右下角。
class _PcComposerBox extends StatelessWidget {
  const _PcComposerBox({
    required this.height,
    this.seamless = false,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.fieldPadV,
    required this.hintText,
    required this.onInputFocused,
    this.onTapOutside,
    this.shouldKeepFocusAfterSend,
    required this.onSend,
    required this.onAttemptPasteImage,
    this.onKeyIntercept,
    required this.showStop,
    required this.sending,
    required this.interactionLocked,
    required this.onStop,
  });

  final double height;
  final bool seamless;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final double fieldPadV;
  final String? hintText;
  final VoidCallback? onInputFocused;
  final VoidCallback? onTapOutside;
  final bool Function()? shouldKeepFocusAfterSend;
  final VoidCallback? onSend;
  final Future<bool> Function()? onAttemptPasteImage;
  final KeyEventResult Function(KeyEvent event)? onKeyIntercept;
  final bool showStop;
  final bool sending;
  final bool interactionLocked;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _ChatTextField(
            controller: controller,
            focusNode: focusNode,
            enabled: enabled,
            minLines: 1,
            maxLines: null,
            fillParent: true,
            showOutline: false,
            wide: true,
            fieldPadV: fieldPadV,
            hintText: hintText,
            onInputFocused: onInputFocused,
            onTapOutside: onTapOutside,
            shouldKeepFocusAfterSend: shouldKeepFocusAfterSend,
            onSend: onSend,
            onAttemptPasteImage: onAttemptPasteImage,
            onKeyIntercept: onKeyIntercept,
          ),
        ),
        Padding(
          padding: isDesktopCommOnly
              ? const EdgeInsets.fromLTRB(12, 0, 12, 8)
              : const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Align(
            alignment: Alignment.centerRight,
            child: ImTapScale(
              borderRadius: BorderRadius.circular(9),
              pressedScale: 0.94,
              onTap: showStop
                  ? onStop
                      : (interactionLocked ? null : onSend),
                  child: AnimatedContainer(
                      duration: ImVisualTokens.fastAnim,
                      width: isDesktopCommOnly ? 68 : 60,
                      height: isDesktopCommOnly
                          ? 32 +
                                (MediaQuery.textScalerOf(context).scale(13) -
                                        13)
                                    .clamp(0, 20)
                          : 32,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        gradient: !showStop && !interactionLocked
                            ? ImVisualTokens.primaryGradient(context)
                            : null,
                        color: showStop
                            ? DunesColors.resolve(
                                context,
                                const Color(0xFFB65252),
                                role: DunesColorRole.surface,
                              )
                            : interactionLocked
                            ? DunesColors.resolve(
                                context,
                                const Color(0xFFC9BEDD),
                                role: DunesColorRole.surface,
                              )
                            : null,
                        boxShadow: !showStop && !interactionLocked
                            ? [
                                BoxShadow(
                                  color: ImVisualTokens.purple.withValues(
                                    alpha: 0.24,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : const [],
                      ),
                      child: Center(
                        child: showStop
                            ? Icon(
                                Icons.stop_rounded,
                                size: 18,
                                color: DunesColors.resolve(
                                  context,
                                  Colors.white,
                                ),
                              )
                            : sending
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: DunesColors.resolve(
                                    context,
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Text(
                                '发送',
                                style: TextStyle(
                                  color: DunesColors.resolve(
                                    context,
                                    Colors.white,
                                  ),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
      ],
    );
    return SizedBox(
      height: height,
      child: seamless ? inner : _ComposerChrome(child: inner),
    );
  }
}

/// Observe descendant focus without replacing the text field's focus node.
class _ComposerChrome extends StatefulWidget {
  const _ComposerChrome({required this.child});
  final Widget child;

  @override
  State<_ComposerChrome> createState() => _ComposerChromeState();
}

class _ComposerChromeState extends State<_ComposerChrome> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopCommOnly;
    final accent = ImVisualTokens.accent(context);
    final border = ImVisualTokens.hairlineBorder(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (value) {
        if (_focused != value) setState(() => _focused = value);
      },
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ImVisualTokens.fastAnim,
        curve: ImVisualTokens.iosCurve,
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(desktop ? 13 : 14),
          border: Border.all(
            color: _focused ? accent.withValues(alpha: .52) : border,
            width: _focused ? 1.1 : 0.8,
          ),
          boxShadow: _focused
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: .10),
                    blurRadius: 12,
                    spreadRadius: 0,
                    offset: const Offset(0, 2),
                  ),
                ]
              : ImVisualTokens.softCardShadow(context),
        ),
        child: widget.child,
      ),
    );
  }
}

/// PC：输入框上沿拖拽条，向上拖升高输入区并托起消息列表。
class _ComposerResizeHandle extends StatelessWidget {
  const _ComposerResizeHandle({required this.onDrag});

  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (details) => onDrag(details.delta.dy),
        child: SizedBox(
          height: 14,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 36,
              height: 3,
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  const Color(0xFFC9C2D6),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// PC 桌面端圆形图标按钮（语音等）。
class _RoundIconBtn extends StatelessWidget {
  const _RoundIconBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            icon,
            size: 23,
            color: DunesColors.resolve(context, DunesColors.text2),
          ),
        ),
      ),
    );
  }
}

/// APP 输入栏按钮的点击区边长（语音 / 表情 / 「+」一致）。
const double _kMobileComposerButtonBox = 34;

/// APP「+」实心圆直径；表情图标的外圈与它目测等大。
const double _kMobileComposerDiscSize = 27;

/// 输入栏底部对齐，按钮比单行输入框矮，垫起后单行时上下居中。
const EdgeInsets _kMobileComposerButtonPad = EdgeInsets.only(bottom: 4);

/// 微信风格圆形图标按钮（语音 / 表情）。
class _WeChatCircleIconBtn extends StatelessWidget {
  const _WeChatCircleIconBtn({
    required this.icon,
    required this.onTap,
    this.iconSize = 26,
  });

  final IconData icon;
  final VoidCallback? onTap;

  /// Material 线框圆形图标的外圈约为字号的 5/6，表情传 32 才和「+」实心圆一样大。
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: SizedBox(
          width: _kMobileComposerButtonBox,
          height: _kMobileComposerButtonBox,
          child: Icon(
            icon,
            size: iconSize,
            color: DunesColors.resolve(context, const Color(0xFF1A1A1A)),
          ),
        ),
      ),
    );
  }
}

/// 微信风格圆形「+」按钮（主题紫）。
class _WeChatPlusBtn extends StatelessWidget {
  const _WeChatPlusBtn({
    super.key,
    required this.showStop,
    required this.sending,
    required this.locked,
    required this.plusOpen,
    required this.onTap,
  });

  final bool showStop;
  final bool sending;
  final bool locked;
  final bool plusOpen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = showStop
        ? DunesColors.resolve(
            context,
            const Color(0xFFB65252),
            role: DunesColorRole.surface,
          )
        : locked
        ? DunesColors.resolve(
            context,
            const Color(0xFFC9BEDD),
            role: DunesColorRole.surface,
          )
        : (plusOpen
              ? DunesColors.resolve(
                  context,
                  const Color(0xFF553B96),
                  role: DunesColorRole.surface,
                )
              : DunesColors.resolve(
                  context,
                  const Color(0xFF7E64BD),
                  role: DunesColorRole.surface,
                ));
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Ink(
          width: _kMobileComposerDiscSize,
          height: _kMobileComposerDiscSize,
          decoration: BoxDecoration(
            gradient: !showStop && !locked
                ? ImVisualTokens.primaryGradient(context)
                : null,
            color: showStop || locked
                ? DunesColors.resolveNullable(
                    context,
                    bg,
                    role: DunesColorRole.surface,
                  )
                : null,
            shape: BoxShape.circle,
            boxShadow: !showStop && !locked
                ? [
                    BoxShadow(
                      color: ImVisualTokens.purple.withValues(alpha: 0.24),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [],
          ),
          child: Center(
            child: showStop
                ? Icon(
                    Icons.stop_rounded,
                    size: 15,
                    color: DunesColors.resolve(context, Colors.white),
                  )
                : sending
                ? SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DunesColors.resolve(context, Colors.white),
                    ),
                  )
                : AnimatedRotation(
                    turns: plusOpen ? 0.125 : 0,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutBack,
                    child: Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: DunesColors.resolve(context, Colors.white),
                    ),
                  ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: _kMobileComposerButtonBox,
      height: _kMobileComposerButtonBox,
      child: Center(child: button),
    );
  }
}

/// 手机端有输入内容时替换「+」的发送按钮（对齐微信；不依赖 IME 右下角）。
class _WeChatSendBtn extends StatelessWidget {
  const _WeChatSendBtn({
    super.key,
    required this.sending,
    required this.locked,
    required this.onTap,
  });

  final bool sending;
  final bool locked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = locked
        ? DunesColors.resolve(
            context,
            const Color(0xFFC9BEDD),
            role: DunesColorRole.surface,
          )
        : DunesColors.resolve(
            context,
            const Color(0xFF7E64BD),
            role: DunesColorRole.surface,
          );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Ink(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            gradient: !locked ? ImVisualTokens.primaryGradient(context) : null,
            color: locked
                ? DunesColors.resolveNullable(
                    context,
                    bg,
                    role: DunesColorRole.surface,
                  )
                : null,
            borderRadius: BorderRadius.circular(16),
            boxShadow: !locked
                ? [
                    BoxShadow(
                      color: ImVisualTokens.purple.withValues(alpha: 0.26),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [],
          ),
          child: Center(
            child: sending
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DunesColors.resolve(context, Colors.white),
                    ),
                  )
                : Text(
                    '发送',
                    style: TextStyle(
                      color: DunesColors.resolve(context, Colors.white),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _ChatTextField extends StatefulWidget {
  const _ChatTextField({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.minLines,
    required this.maxLines,
    required this.wide,
    required this.fieldPadV,
    required this.hintText,
    required this.onInputFocused,
    this.onTapOutside,
    this.shouldKeepFocusAfterSend,
    required this.onSend,
    required this.onAttemptPasteImage,
    this.onKeyIntercept,
    this.fixedHeight,
    this.fillParent = false,
    this.showOutline = true,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final int minLines;
  final int? maxLines;
  final double? fixedHeight;
  final bool fillParent;
  final bool showOutline;
  final bool wide;
  final double fieldPadV;
  final String? hintText;
  final VoidCallback? onInputFocused;
  final VoidCallback? onTapOutside;
  final bool Function()? shouldKeepFocusAfterSend;
  final VoidCallback? onSend;
  final Future<bool> Function()? onAttemptPasteImage;
  final KeyEventResult Function(KeyEvent event)? onKeyIntercept;

  @override
  State<_ChatTextField> createState() => _ChatTextFieldState();
}

class _ChatTextFieldState extends State<_ChatTextField> {
  bool _handlingPaste = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// PC 拖拽改变输入区高度后，EditableText 常残留 scrollOffset，
  /// 导致首行被顶边裁切；在内容已能完整展示时复位到顶部。
  void _clampScrollAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      final max = pos.maxScrollExtent;
      final target = max <= 0 ? 0.0 : pos.pixels.clamp(0.0, max);
      if ((pos.pixels - target).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    });
  }

  bool _isPasteKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyV) return false;
    return HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
  }

  bool _isSendKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return false;
    }
    // 宽屏：Enter 发送，Shift+Enter 换行（对齐微信 PC / admin-web）。
    return widget.wide && !HardwareKeyboard.instance.isShiftPressed;
  }

  /// 输入法组字/选词中：Enter 应交还给 IME，不能直接发送。
  bool _isImeComposing() {
    final composing = widget.controller.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  /// Shift / Ctrl+Space 等是 Windows 中文输入法的中英切换，必须放行。
  bool _isImeToggleOrModifierKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.meta ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.capsLock) {
      return true;
    }
    // Ctrl+Space：微软拼音等常见中/英切换。Ctrl+V 贴图不走这里。
    return key == LogicalKeyboardKey.space &&
        HardwareKeyboard.instance.isControlPressed;
  }

  /// 旧版复制图片/文件会写入占位文案，粘贴时不再插入。
  bool _isAttachmentPlaceholderText(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    return t == '[图片]' ||
        t == '图片' ||
        t == '发送了一张图片' ||
        t == '[文件]' ||
        t == '文件' ||
        t.startsWith('[文件]') ||
        t.startsWith('[附件]');
  }

  Future<void> _insertClipboardText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    if (_isAttachmentPlaceholderText(text)) return;
    if (!mounted) return;
    final value = widget.controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final next = value.text.replaceRange(start, end, text);
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _handlePasteAttempt() async {
    if (_handlingPaste) return;
    _handlingPaste = true;
    try {
      if (widget.onAttemptPasteImage != null) {
        final handled = await widget.onAttemptPasteImage!();
        if (handled || !mounted) return;
      }
      await _insertClipboardText();
    } finally {
      _handlingPaste = false;
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    // 组字中、中英切换键一律交给 IME；只拦「已上屏后的 Enter 发送 / Ctrl+V 贴图」。
    if (_isImeComposing() || _isImeToggleOrModifierKey(event)) {
      return KeyEventResult.ignored;
    }
    final intercepted = widget.onKeyIntercept?.call(event);
    if (intercepted == KeyEventResult.handled) return intercepted!;
    if (_isSendKey(event)) {
      widget.onSend?.call();
      return KeyEventResult.handled;
    }
    if (!_isPasteKey(event) || widget.onAttemptPasteImage == null) {
      return KeyEventResult.ignored;
    }
    unawaited(_handlePasteAttempt());
    return KeyEventResult.handled;
  }

  List<ContextMenuButtonItem> _pasteAwareButtonItems(
    EditableTextState editableTextState,
  ) {
    final items = editableTextState.contextMenuButtonItems;
    if (widget.onAttemptPasteImage == null) return items;
    return items
        .map((item) {
          if (item.type != ContextMenuButtonType.paste) return item;
          return ContextMenuButtonItem(
            label: item.label,
            type: ContextMenuButtonType.paste,
            onPressed: () {
              editableTextState.hideToolbar();
              unawaited(_handlePasteAttempt());
            },
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final fixed = widget.fixedHeight;
    final useFixedHeight = fixed != null && fixed > 0;
    final expands = useFixedHeight || widget.fillParent;
    final outline = widget.showOutline;
    final field = TextField(
      key: const ValueKey<String>('dunes-chat-composer-field'),
      controller: widget.controller,
      focusNode: widget.focusNode,
      scrollController: expands ? _scrollController : null,
      enabled: widget.enabled,
      minLines: expands ? null : widget.minLines,
      maxLines: expands ? null : widget.maxLines,
      expands: expands,
      textAlignVertical: expands
          ? TextAlignVertical.top
          : TextAlignVertical.center,
      enableInteractiveSelection: true,
      // PC：newline + Enter 发送；APP：尽量要 IME「发送」（多行时荣耀等常仍显示换行，
      // 此时靠输入栏「发送」按钮；上下文菜单仍可插入换行）。
      textInputAction: widget.wide
          ? TextInputAction.newline
          : TextInputAction.send,
      onSubmitted: widget.wide || widget.onSend == null
          ? null
          : (_) {
              widget.onSend!();
              // TextInputAction.send 会在 onSubmitted 之后主动 unfocus；
              // 发送后立刻抢回焦点，保持键盘不收起（对齐微信连发）。
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!context.mounted) return;
                if (widget.shouldKeepFocusAfterSend?.call() == false) return;
                widget.focusNode?.requestFocus();
              });
            },
      onTap: widget.onInputFocused,
      onTapOutside: (_) {
        widget.onTapOutside?.call();
        // 移动端 TextField 默认点空白不收键盘；IM 需点消息区即可折叠。
        widget.focusNode?.unfocus();
      },
      contextMenuBuilder: (context, editableTextState) {
        final buttonItems = _pasteAwareButtonItems(editableTextState);
        if (widget.wide) {
          return DunesTextSelectionToolbar.buttonItems(
            anchors: editableTextState.contextMenuAnchors,
            buttonItems: buttonItems,
          );
        }
        final value = editableTextState.textEditingValue;
        final selection = value.selection;
        final canInsertNewline = widget.enabled && selection.isValid;
        return DunesTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: <ContextMenuButtonItem>[
            if (canInsertNewline)
              ContextMenuButtonItem(
                label: '换行',
                onPressed: () {
                  final start = selection.start;
                  final end = selection.end;
                  final next = value.text.replaceRange(start, end, '\n');
                  widget.controller.value = TextEditingValue(
                    text: next,
                    selection: TextSelection.collapsed(offset: start + 1),
                  );
                  editableTextState.hideToolbar();
                },
              ),
            ...buttonItems,
          ],
        );
      },
      // APP 锁定行高：占位提示、中文、emoji、@ 成员混排时单行高度都不跳。
      strutStyle: widget.wide
          ? null
          : const StrutStyle(
              fontSize: 16,
              height: 1.35,
              forceStrutHeight: true,
            ),
      style: DunesTypography.sans(
        fontSize: widget.wide ? 15 : 16,
        height: widget.wide ? 1.55 : 1.35,
        fontWeight: widget.wide ? FontWeight.w500 : null,
        color: widget.wide
            ? DunesColors.resolve(context, const Color(0xFF111111))
            : DunesColors.resolve(context, DunesColors.text),
        context: context,
      ),
      decoration: InputDecoration(
        hintText: widget.hintText ?? '输入消息…',
        // 群聊提示较长，窄屏折成两行会把输入框撑高。
        hintMaxLines: widget.wide ? null : 1,
        hintStyle: DunesTypography.sans(
          fontSize: widget.wide ? 15 : 16,
          height: widget.wide ? null : 1.35,
          color: widget.wide
              ? DunesColors.resolve(context, const Color(0xFF6F6E66))
              : DunesColors.resolve(context, const Color(0xFFB0B0B0)),
          context: context,
        ),
        filled: outline,
        fillColor: outline
            ? (widget.wide
                  ? DunesColors.resolve(
                      context,
                      const Color(0xFFFFFEFF),
                      role: DunesColorRole.surface,
                    )
                  : DunesColors.resolve(
                      context,
                      Colors.white,
                      role: DunesColorRole.surface,
                    ))
            : null,
        border: outline
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.wide ? 7 : 8),
                borderSide: widget.wide
                    ? BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFE3DCEE),
                          role: DunesColorRole.border,
                        ),
                      )
                    : BorderSide.none,
              )
            : InputBorder.none,
        enabledBorder: outline
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.wide ? 7 : 8),
                borderSide: widget.wide
                    ? BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFE3DCEE),
                          role: DunesColorRole.border,
                        ),
                      )
                    : BorderSide.none,
              )
            : InputBorder.none,
        focusedBorder: outline
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(widget.wide ? 7 : 8),
                borderSide: widget.wide
                    ? BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFF9A82C5),
                          role: DunesColorRole.border,
                        ),
                      )
                    : BorderSide.none,
              )
            : InputBorder.none,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: widget.fieldPadV,
        ),
        isDense: !widget.wide,
      ),
    );

    final wrapped = expands
        ? NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _clampScrollAfterLayout();
              return false;
            },
            child: SizeChangedLayoutNotifier(child: field),
          )
        : field;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _onKeyEvent,
      child: useFixedHeight ? SizedBox(height: fixed, child: wrapped) : wrapped,
    );
  }
}

const double desktopChatRowAvatarSize = 34;

class ChatMessageRow extends StatefulWidget {
  const ChatMessageRow({
    super.key,
    required this.message,
    required this.mine,
    required this.showSenderMeta,
    required this.readLabel,
    required this.content,
    this.onLongPress,
    this.onLongPressStart,
    this.onSecondaryTapDown,
    this.onReadTap,
    this.readTapLabel,
    this.unreadCount,
    this.groupedWithPrev = false,
    this.groupedWithNext = false,
    this.hoverActions,
    this.avatar,
    this.trailingAvatar,
    this.timeLabel,
    this.showTimeForMine = false,
    this.compactDesktop = false,
  });

  final NativeChatMessage message;
  final bool mine;

  /// 是否在时间旁显示发送人名字（私聊里对方是谁已经很清楚，传 false）。
  final bool showSenderMeta;
  final String? readLabel;
  final Widget content;
  final VoidCallback? onLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureTapDownCallback? onSecondaryTapDown;
  final VoidCallback? onReadTap;
  final String? readTapLabel;

  /// KakaoTalk 风格极简未读数角标（>0 显示品牌紫数字，0 淡出消失；null 回退原有文案）。
  final int? unreadCount;

  /// 同发件人 2 分钟内连发聚合：收起重复头像与昵称、压缩气泡间距。
  final bool groupedWithPrev;
  final bool groupedWithNext;

  /// PC 端鼠标悬停气泡时外侧浮出的快捷操作胶囊。
  final Widget? hoverActions;

  final Widget? avatar;
  final Widget? trailingAvatar;
  final String? timeLabel;
  final bool showTimeForMine;
  final bool compactDesktop;

  @override
  State<ChatMessageRow> createState() => _ChatMessageRowState();
}

class _ChatMessageRowState extends State<ChatMessageRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final time = (widget.timeLabel ?? '').trim();
    final groupedPrev = widget.groupedWithPrev;
    final groupedNext = widget.groupedWithNext;
    final showName = widget.showSenderMeta && !widget.mine && !groupedPrev;
    final showTime =
        time.isNotEmpty &&
        (!widget.mine || widget.showTimeForMine) &&
        !groupedPrev;
    final showMeta = showName || showTime;
    final metaStyle = DunesTypography.sans(
      fontSize: 11,
      height: 1.2,
      color: DunesColors.resolve(context, DunesColors.text3),
      context: context,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final avatarWidth = widget.compactDesktop
        ? desktopChatRowAvatarSize
        : chatMessageAvatarSize;
    final avatarSlot = SizedBox(width: avatarWidth);
    final rawAvatar = groupedPrev
        ? avatarSlot
        : ((widget.mine ? widget.trailingAvatar ?? widget.avatar : widget.avatar) ??
              avatarSlot);
    final alignedAvatar = widget.compactDesktop && showMeta
        ? Padding(padding: const EdgeInsets.only(top: 16), child: rawAvatar)
        : rawAvatar;

    final kakaoUnread = widget.unreadCount;
    final showKakaoBadge = widget.mine && kakaoUnread != null;
    final accent = ImVisualTokens.accent(context);

    Widget? sideUnreadBadge;
    if (showKakaoBadge) {
      final hasUnread = kakaoUnread > 0;
      sideUnreadBadge = AnimatedOpacity(
        opacity: hasUnread ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: hasUnread
            ? GestureDetector(
                onTap: widget.onReadTap,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 6, 2),
                  child: Text(
                    '$kakaoUnread',
                    style: metaStyle.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink(),
      );
    }

    final hoverPill = widget.hoverActions != null
        ? AnimatedOpacity(
            opacity: _hovered ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: IgnorePointer(
              ignoring: !_hovered,
              child: Padding(
                padding: EdgeInsets.only(
                  left: widget.mine ? 0 : 6,
                  right: widget.mine ? 6 : 0,
                  bottom: 2,
                ),
                child: widget.hoverActions!,
              ),
            ),
          )
        : null;

    final bubbleWithSides = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (widget.mine && hoverPill != null) hoverPill,
        if (widget.mine && sideUnreadBadge != null) sideUnreadBadge,
        Flexible(child: widget.content),
        if (!widget.mine && hoverPill != null) hoverPill,
      ],
    );

    final rowBody = Padding(
      padding: EdgeInsets.only(bottom: groupedNext ? 4 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: widget.mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!widget.mine) ...[alignedAvatar, const SizedBox(width: 8)],
          Flexible(
            child: GestureDetector(
              onLongPress: widget.onLongPress,
              onLongPressStart: widget.onLongPressStart,
              onSecondaryTapDown: widget.onSecondaryTapDown,
              child: Column(
                crossAxisAlignment: widget.mine
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  if (showMeta)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: 3,
                        left: 2,
                        right: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showName)
                            Flexible(
                              child: Text(
                                widget.message.senderName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: metaStyle.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text2,
                                  ),
                                ),
                              ),
                            ),
                          if (showName && showTime) const SizedBox(width: 6),
                          if (showTime) Text(time, style: metaStyle),
                        ],
                      ),
                    ),
                  bubbleWithSides,
                  if (!showKakaoBadge && widget.readLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 4),
                      child: Text(
                        widget.readLabel!,
                        style: metaStyle.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: widget.readLabel == '已读'
                              ? DunesColors.resolve(
                                  context,
                                  DunesColors.readReceipt,
                                )
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                    )
                  else if (!showKakaoBadge && widget.onReadTap != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 4),
                      child: GestureDetector(
                        onTap: widget.onReadTap,
                        child: Text(
                          (widget.readTapLabel ?? '查看已读').trim(),
                          style: metaStyle.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: (widget.readTapLabel ?? '').trim() != '未读'
                                ? DunesColors.resolve(
                                    context,
                                    DunesColors.readReceipt,
                                  )
                                : DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (widget.mine) ...[const SizedBox(width: 8), alignedAvatar],
        ],
      ),
    );

    if (widget.hoverActions == null) return rowBody;
    return MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: rowBody,
    );
  }
}

/// APP 长按文字菜单：复制跟当前选区；其余动作一次铺开，不再藏进「更多」。
/// iOS / Android 都走 [AdaptiveTextSelectionToolbar]，超出一屏时用系统翻页箭头。
List<ContextMenuButtonItem> chatTextContextMenuButtonItems({
  required VoidCallback onCopy,
  required VoidCallback onSelectAll,
  VoidCallback? onQuote,
  VoidCallback? onForward,
  VoidCallback? onFavorite,
  VoidCallback? onPin,
  bool isPinned = false,
  VoidCallback? onMulti,
  VoidCallback? onRecall,
  bool includeCopyAndSelectAll = true,
}) {
  return <ContextMenuButtonItem>[
    if (includeCopyAndSelectAll) ...[
      ContextMenuButtonItem(label: '复制', onPressed: onCopy),
      ContextMenuButtonItem(label: '全选', onPressed: onSelectAll),
    ],
    if (onQuote != null) ContextMenuButtonItem(label: '引用', onPressed: onQuote),
    if (onForward != null)
      ContextMenuButtonItem(label: '转发', onPressed: onForward),
    if (onFavorite != null)
      ContextMenuButtonItem(label: '收藏', onPressed: onFavorite),
    if (onPin != null)
      ContextMenuButtonItem(label: isPinned ? '取消置顶' : '置顶', onPressed: onPin),
    if (onMulti != null) ContextMenuButtonItem(label: '多选', onPressed: onMulti),
    if (onRecall != null)
      ContextMenuButtonItem(label: '撤回', onPressed: onRecall),
  ];
}

class ChatTextBubble extends StatelessWidget {
  const ChatTextBubble({
    super.key,
    required this.text,
    required this.mine,
    this.quote,
    this.onQuoteTap,
    this.onSelectionQuote,
    this.onSelectionForward,
    this.onSelectionFavorite,
    this.onSelectionMulti,
    this.onSelectionRecall,
    this.onActionsMenu,
    this.onTextMenuAction,
    this.showFavorite = false,
    this.showPin = false,
    this.isPinned = false,
    this.showMulti = false,
    this.showRecall = false,
    this.onUrlTap,
    this.enableSelection = true,
    this.selectAllOnLongPress = false,
    this.preferPartialTextCopy = false,
    this.compactDesktop = false,
  });

  final String text;
  final bool mine;
  final ChatMessageQuote? quote;
  final VoidCallback? onQuoteTap;
  final ValueChanged<String>? onSelectionQuote;
  final ValueChanged<String>? onSelectionForward;
  final VoidCallback? onSelectionFavorite;
  final ValueChanged<String>? onSelectionMulti;
  final VoidCallback? onSelectionRecall;

  /// 与文件消息一致的操作菜单（深色图标宫格）。
  /// 桌面仍拦截系统选区工具条；APP 在 [preferPartialTextCopy] 时出完整文字菜单。
  final void Function(Offset anchor, String selectedText)? onActionsMenu;

  /// APP 文字长按菜单动作：`quote` / `forward` / `favorite` / `pin` / `unpin` / `multi_msg` / `recall`。
  final ValueChanged<String>? onTextMenuAction;
  final bool showFavorite;
  final bool showPin;
  final bool isPinned;
  final bool showMulti;
  final bool showRecall;
  final Future<void> Function(Uri uri)? onUrlTap;
  final bool enableSelection;
  final bool selectAllOnLongPress;
  final bool compactDesktop;

  /// APP：长按先出选区手柄并默认全选；拖动手柄可截取。复制跟当前选区；其余功能直接列出。
  final bool preferPartialTextCopy;

  TextSpan _buildMentionTextSpan(BuildContext context) {
    final baseStyle = DunesTypography.sans(
      fontSize: compactDesktop ? 13.5 : 14.5,
      height: 1.48,
      fontWeight: FontWeight.w400,
      color: mine
          ? Colors.white
          : DunesColors.resolve(context, const Color(0xFF16151D)),
      context: context,
    );
    final mentionStyle = baseStyle.copyWith(
      color: mine
          ? const Color(0xFFF3ECFF)
          : ImVisualTokens.accentText(context),
      fontWeight: FontWeight.w600,
    );
    final linkStyle = baseStyle.copyWith(
      color: mine
          ? const Color(0xFFE8DEFF)
          : ImVisualTokens.accentText(context),
      decoration: TextDecoration.underline,
      decorationColor: mine
          ? const Color(0xFFE8DEFF)
          : ImVisualTokens.accentText(context),
    );
    final spans = <InlineSpan>[];
    // URL 优先于 @mention，避免把链接里的 @ 误高亮。
    final tokenRe = RegExp(
      r'(https?:\/\/\S+)|(@[^@\s]+)',
      caseSensitive: false,
    );
    var start = 0;
    for (final match in tokenRe.allMatches(text)) {
      if (match.start > start) {
        spans.add(
          TextSpan(text: text.substring(start, match.start), style: baseStyle),
        );
      }
      final url = match.group(1);
      final mention = match.group(2);
      if (url != null && url.isNotEmpty) {
        // 去掉尾部常见标点，避免把句号/逗号带进链接。
        var href = url;
        var trailing = '';
        while (href.isNotEmpty &&
            '.,;:!?)]》」』、'.contains(href[href.length - 1])) {
          trailing = href[href.length - 1] + trailing;
          href = href.substring(0, href.length - 1);
        }
        spans.add(
          TextSpan(
            text: href,
            style: linkStyle,
            recognizer: TapGestureRecognizer()
              ..onTap = () {
                final uri = Uri.tryParse(href);
                if (uri == null) return;
                unawaited(() async {
                  if (onUrlTap != null) {
                    await onUrlTap!(uri);
                    return;
                  }
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }());
              },
          ),
        );
        if (trailing.isNotEmpty) {
          spans.add(TextSpan(text: trailing, style: baseStyle));
        }
      } else if (mention != null) {
        spans.add(TextSpan(text: mention, style: mentionStyle));
      }
      start = match.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: text, style: baseStyle));
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final dark = ImVisualTokens.isDark(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = chatBubbleMaxWidth(constraints.maxWidth);
        return Container(
          constraints: BoxConstraints(maxWidth: maxW),
          padding: compactDesktop
              ? const EdgeInsets.symmetric(horizontal: 13, vertical: 9)
              : const EdgeInsets.symmetric(horizontal: 14.5, vertical: 10),
          decoration: BoxDecoration(
            gradient: mine
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [
                            Color(0xFF9071EB),
                            Color(0xFF7756D6),
                            Color(0xFF6343BF),
                          ]
                        : const [
                            Color(0xFF9172EC),
                            Color(0xFF7B5CD8),
                            Color(0xFF6848C6),
                          ],
                  )
                : null,
            color: mine ? null : ImVisualTokens.cardSurface(context),
            border: mine
                ? Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 0.6,
                  )
                : Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFE6E0F2),
                    width: 0.75,
                  ),
            boxShadow: mine
                ? [
                    BoxShadow(
                      color: ImVisualTokens.purple.withValues(
                        alpha: dark ? 0.30 : 0.22,
                      ),
                      blurRadius: 16,
                      spreadRadius: -4,
                      offset: const Offset(0, 6),
                    ),
                    BoxShadow(
                      color: ImVisualTokens.purpleDeep.withValues(alpha: 0.08),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : ImVisualTokens.softCardShadow(context),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(mine ? 18 : 6),
              topRight: Radius.circular(mine ? 6 : 18),
              bottomLeft: const Radius.circular(18),
              bottomRight: const Radius.circular(18),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (enableSelection)
                _ChatSelectableRichText(
                  textSpan: _buildMentionTextSpan(context),
                  text: text,
                  mine: mine,
                  selectAllOnLongPress: selectAllOnLongPress,
                  preferPartialTextCopy: preferPartialTextCopy,
                  onActionsMenu: onActionsMenu,
                  onTextMenuAction: onTextMenuAction,
                  showFavorite: showFavorite,
                  showPin: showPin,
                  isPinned: isPinned,
                  showMulti: showMulti,
                  showRecall: showRecall,
                  onSelectionQuote: onSelectionQuote,
                  onSelectionForward: onSelectionForward,
                  onSelectionFavorite: onSelectionFavorite,
                  onSelectionMulti: onSelectionMulti,
                  onSelectionRecall: onSelectionRecall,
                )
              else
                RichText(text: _buildMentionTextSpan(context)),
              if (quote != null && !quote!.isEmpty) ...[
                const SizedBox(height: 6),
                ChatQuoteBlock(quote: quote!, mine: mine, onTap: onQuoteTap),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 可选择正文：长按只全选一次，之后拖动手柄截取不会被重新拉回整段。
class _ChatSelectableRichText extends StatefulWidget {
  const _ChatSelectableRichText({
    required this.textSpan,
    required this.text,
    required this.mine,
    required this.selectAllOnLongPress,
    required this.preferPartialTextCopy,
    this.onActionsMenu,
    this.onTextMenuAction,
    this.showFavorite = false,
    this.showPin = false,
    this.isPinned = false,
    this.showMulti = false,
    this.showRecall = false,
    this.onSelectionQuote,
    this.onSelectionForward,
    this.onSelectionFavorite,
    this.onSelectionMulti,
    this.onSelectionRecall,
  });

  final TextSpan textSpan;
  final String text;
  final bool mine;
  final bool selectAllOnLongPress;
  final bool preferPartialTextCopy;
  final void Function(Offset anchor, String selectedText)? onActionsMenu;
  final ValueChanged<String>? onTextMenuAction;
  final bool showFavorite;
  final bool showPin;
  final bool isPinned;
  final bool showMulti;
  final bool showRecall;
  final ValueChanged<String>? onSelectionQuote;
  final ValueChanged<String>? onSelectionForward;
  final VoidCallback? onSelectionFavorite;
  final ValueChanged<String>? onSelectionMulti;
  final VoidCallback? onSelectionRecall;

  @override
  State<_ChatSelectableRichText> createState() =>
      _ChatSelectableRichTextState();
}

class _ChatSelectableRichTextState extends State<_ChatSelectableRichText> {
  EditableTextState? _editable;
  bool _didInitialSelectAll = false;

  String _copyText(EditableTextState state) {
    final value = state.textEditingValue;
    final selected = value.selection.textInside(value.text).trim();
    if (selected.isNotEmpty) return selected;
    return widget.text.trim();
  }

  bool _isFullSelection(TextSelection selection) {
    return selection.isValid &&
        selection.start == 0 &&
        selection.end == widget.text.length;
  }

  EditableTextState? _findEditable() {
    if (_editable != null && _editable!.mounted) return _editable;
    EditableTextState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  void _scheduleSelectAll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = _findEditable();
      if (state == null || !state.mounted) return;
      if (_isFullSelection(state.textEditingValue.selection)) return;
      state.selectAll(SelectionChangedCause.toolbar);
    });
  }

  void _onSelectionChanged(
    TextSelection selection,
    SelectionChangedCause? cause,
  ) {
    if (!widget.selectAllOnLongPress) return;
    if (!selection.isValid || selection.isCollapsed) {
      _didInitialSelectAll = false;
      return;
    }
    if (_didInitialSelectAll) return;
    if (_isFullSelection(selection)) {
      _didInitialSelectAll = true;
      return;
    }
    // 拖动手柄 / 工具条改选区：保持用户截取，不再拉回整段。
    if (cause == SelectionChangedCause.drag ||
        cause == SelectionChangedCause.toolbar ||
        cause == SelectionChangedCause.keyboard) {
      _didInitialSelectAll = true;
      return;
    }
    _didInitialSelectAll = true;
    _scheduleSelectAll();
  }

  @override
  Widget build(BuildContext context) {
    final selectable = SelectableText.rich(
      widget.textSpan,
      onSelectionChanged: _onSelectionChanged,
      contextMenuBuilder: (context, editableTextState) {
        _editable = editableTextState;
        final menuSelection = editableTextState.textEditingValue.selection;
        if (widget.selectAllOnLongPress &&
            !_didInitialSelectAll &&
            menuSelection.isValid &&
            !menuSelection.isCollapsed &&
            !_isFullSelection(menuSelection)) {
          _didInitialSelectAll = true;
          _scheduleSelectAll();
        }
        // APP：复制跟当前选区；引用/转发等一次列出，不再经过「更多」。
        if (widget.preferPartialTextCopy) {
          VoidCallback? bindAction(String id, VoidCallback? fallback) {
            if (widget.onTextMenuAction != null) {
              return () {
                editableTextState.hideToolbar();
                widget.onTextMenuAction!(id);
              };
            }
            if (fallback == null) return null;
            return () {
              editableTextState.hideToolbar();
              fallback();
            };
          }

          return DunesTextSelectionToolbar.buttonItems(
            anchors: editableTextState.contextMenuAnchors,
            buttonItems: chatTextContextMenuButtonItems(
              onCopy: () async {
                final value = _copyText(editableTextState);
                if (value.isNotEmpty) {
                  await Clipboard.setData(ClipboardData(text: value));
                }
                editableTextState.hideToolbar();
              },
              onSelectAll: () {
                editableTextState.selectAll(SelectionChangedCause.toolbar);
              },
              onQuote: bindAction(
                'quote',
                widget.onSelectionQuote == null
                    ? null
                    : () => widget.onSelectionQuote!(widget.text.trim()),
              ),
              onForward: bindAction(
                'forward',
                widget.onSelectionForward == null
                    ? null
                    : () => widget.onSelectionForward!(widget.text.trim()),
              ),
              onFavorite:
                  widget.showFavorite || widget.onSelectionFavorite != null
                  ? bindAction('favorite', widget.onSelectionFavorite)
                  : null,
              onPin: widget.showPin
                  ? bindAction(widget.isPinned ? 'unpin' : 'pin', null)
                  : null,
              isPinned: widget.isPinned,
              onMulti: widget.showMulti || widget.onSelectionMulti != null
                  ? bindAction(
                      'multi_msg',
                      widget.onSelectionMulti == null
                          ? null
                          : () => widget.onSelectionMulti!(''),
                    )
                  : null,
              onRecall: widget.showRecall || widget.onSelectionRecall != null
                  ? bindAction('recall', widget.onSelectionRecall)
                  : null,
            ),
          );
        }
        // 与文件消息共用深色宫格菜单：拦截系统选区工具条。
        // 复制/引用/转发/多选按整条消息，不跟长按选区走。
        if (widget.onActionsMenu != null) {
          final anchor = editableTextState.contextMenuAnchors.primaryAnchor;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            editableTextState.hideToolbar();
            widget.onActionsMenu!(anchor, '');
          });
          return const SizedBox.shrink();
        }
        return DunesTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: <ContextMenuButtonItem>[
            ContextMenuButtonItem(
              label: '复制',
              onPressed: () async {
                final value = _copyText(editableTextState);
                if (value.isNotEmpty) {
                  await Clipboard.setData(ClipboardData(text: value));
                }
                editableTextState.hideToolbar();
              },
            ),
            ContextMenuButtonItem(
              label: '引用',
              onPressed: () {
                widget.onSelectionQuote?.call(widget.text.trim());
                editableTextState.hideToolbar();
              },
            ),
            ContextMenuButtonItem(
              label: '转发',
              onPressed: () {
                widget.onSelectionForward?.call(widget.text.trim());
                editableTextState.hideToolbar();
              },
            ),
            if (widget.onSelectionFavorite != null)
              ContextMenuButtonItem(
                label: '收藏',
                onPressed: () {
                  widget.onSelectionFavorite!();
                  editableTextState.hideToolbar();
                },
              ),
            ContextMenuButtonItem(
              label: '多选',
              onPressed: () {
                widget.onSelectionMulti?.call('');
                editableTextState.hideToolbar();
              },
            ),
            ContextMenuButtonItem(
              label: '全选',
              onPressed: () {
                editableTextState.selectAll(SelectionChangedCause.toolbar);
              },
            ),
            if (widget.onSelectionRecall != null)
              ContextMenuButtonItem(
                label: '撤回',
                onPressed: () {
                  widget.onSelectionRecall?.call();
                  editableTextState.hideToolbar();
                },
              ),
          ],
        );
      },
    );
    if (!widget.mine) return selectable;
    // 己方紫底气泡上默认的主色选区几乎看不见，改用白色半透明高亮。
    return TextSelectionTheme(
      data: TextSelectionTheme.of(
        context,
      ).copyWith(selectionColor: Colors.white.withValues(alpha: 0.38)),
      child: selectable,
    );
  }
}

/// 引用条（气泡内 / 输入框上方预览共用样式）。
class ChatQuoteBlock extends StatelessWidget {
  const ChatQuoteBlock({
    super.key,
    required this.quote,
    required this.mine,
    this.onTap,
    this.compact = false,
  });

  final ChatMessageQuote quote;
  final bool mine;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return _buildPreviewBar(context);
    }
    return _buildBelowText(context);
  }

  Widget _buildPreviewBar(BuildContext context) {
    final child = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border(
          left: BorderSide(
            color: DunesColors.resolve(
              context,
              DunesColors.accent,
              role: DunesColorRole.border,
            ),
            width: 2.5,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            quote.senderName.isEmpty ? '消息' : quote.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            quote.preview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              fontSize: 11,
              height: 1.35,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(6),
        child: child,
      ),
    );
  }

  Widget _buildBelowText(BuildContext context) {
    final accent = mine
        ? Colors.white.withValues(alpha: 0.94)
        : ImVisualTokens.accentText(context);
    final textColor = mine
        ? Colors.white.withValues(alpha: 0.78)
        : DunesColors.resolve(context, DunesColors.text2);
    final pillBg = mine
        ? Colors.white.withValues(alpha: 0.14)
        : ImVisualTokens.accentSoftSurface(context).withValues(alpha: 0.75);
    final barColor = mine
        ? Colors.white.withValues(alpha: 0.65)
        : ImVisualTokens.accent(context);

    final child = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 2.5,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    quote.senderName.isEmpty ? '消息' : quote.senderName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                      context: context,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    quote.preview,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: compact ? 11 : 11.5,
                      height: 1.35,
                      color: textColor,
                      context: context,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(9),
        child: child,
      ),
    );
  }
}

/// 输入框上方：当前待发送的引用预览（微信式）。
class ChatQuotePreviewBar extends StatelessWidget {
  const ChatQuotePreviewBar({
    super.key,
    required this.quote,
    required this.onCancel,
  });

  final ChatMessageQuote quote;
  final VoidCallback onCancel;

  static const _accent = Color(0xFF7E64BD);

  @override
  Widget build(BuildContext context) {
    final wide = isWideChatLayout(context);
    final name = quote.senderName.trim().isEmpty
        ? '消息'
        : quote.senderName.trim();
    final preview = quote.preview.trim();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(wide ? 12 : 10, 8, 4, 2),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardElevated(context),
        border: Border(
          top: BorderSide(
            color: ImVisualTokens.hairlineBorder(context),
            width: 0.7,
          ),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              margin: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  _accent,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: _accent,
                        context: context,
                      ),
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12,
                          height: 1.35,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF8A8490),
                          ),
                          context: context,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              tooltip: '取消引用',
              onPressed: onCancel,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: DunesColors.resolveNullable(context, Color(0xFFB0AAB6)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatDateDivider extends StatelessWidget {
  const ChatDateDivider({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = ImVisualTokens.isDark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3.5),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFEDEAF4).withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
        ),
      ),
    );
  }
}

class ChatSystemPill extends StatelessWidget {
  const ChatSystemPill({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    // 不加底色：和日期胶囊区分开，也不抢消息的视线。
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: DunesTypography.sans(
            fontSize: 11.5,
            color: DunesColors.resolve(
              context,
              DunesColors.text3,
            ).withValues(alpha: 0.8),
            context: context,
          ),
        ),
      ),
    );
  }
}

/// 会话置顶条：默认展示最新一条，可向下展开多条；点击定位原消息。
class ChatPinnedMessagesBar extends StatelessWidget {
  const ChatPinnedMessagesBar({
    super.key,
    required this.items,
    required this.expanded,
    required this.onToggleExpand,
    required this.onTapItem,
    this.onUnpinItem,
  });

  final List<NativePinnedMessage> items;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final ValueChanged<NativePinnedMessage> onTapItem;
  final ValueChanged<NativePinnedMessage>? onUnpinItem;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final latest = items.first;
    final canExpand = items.length > 1;
    final accent = ImVisualTokens.accent(context);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: ImVisualTokens.cardElevated(context),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: ImVisualTokens.hairlineBorder(context),
              width: 0.7,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: expanded && canExpand
                  ? onToggleExpand
                  : () => onTapItem(latest),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 18,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.push_pin_rounded,
                      size: 14,
                      color: accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: expanded && canExpand
                          ? Text(
                              '置顶消息 · ${items.length}',
                              style: DunesTypography.sans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                                context: context,
                              ),
                            )
                          : _PinnedMessageText(item: latest, singleLine: true),
                    ),
                    if (canExpand)
                      IconButton(
                        tooltip: expanded ? '收起' : '展开全部置顶',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: onToggleExpand,
                        icon: AnimatedRotation(
                          turns: expanded ? 0.5 : 0,
                          duration: disableAnim
                              ? Duration.zero
                              : ImVisualTokens.fastAnim,
                          curve: ImVisualTokens.iosCurve,
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      )
                    else if (onUnpinItem != null)
                      IconButton(
                        tooltip: '取消置顶',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () => onUnpinItem!(latest),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: disableAnim
                  ? Duration.zero
                  : ImVisualTokens.smoothAnim,
              curve: ImVisualTokens.iosCurve,
              alignment: Alignment.topCenter,
              child: expanded && canExpand
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: items.indexed.map((entry) {
                        final item = entry.$2;
                        return InkWell(
                          onTap: () => onTapItem(item),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                  color: ImVisualTokens.hairlineBorder(context),
                                  width: 0.6,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(34, 10, 8, 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(child: _PinnedMessageText(item: item)),
                                if (onUnpinItem != null) ...[
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: '取消置顶',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 30,
                                      minHeight: 30,
                                    ),
                                    onPressed: () => onUnpinItem!(item),
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinnedMessageText extends StatelessWidget {
  const _PinnedMessageText({required this.item, this.singleLine = false});

  final NativePinnedMessage item;

  /// 收起状态只占一行：内容本身已带发送人，谁置顶的放进悬停提示。
  final bool singleLine;

  @override
  Widget build(BuildContext context) {
    if (singleLine) {
      return Tooltip(
        message: item.pinnedActionLabel,
        waitDuration: const Duration(milliseconds: 400),
        child: SizedBox(
          height: 32,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              item.contentLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.pinnedActionLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            fontSize: 12,
            color: DunesColors.resolve(context, DunesColors.text3),
            height: 1.35,
            context: context,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          item.contentLabel,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DunesTypography.sans(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text2),
            height: 1.4,
            context: context,
          ),
        ),
      ],
    );
  }
}

class ChatVoiceBubble extends StatefulWidget {
  const ChatVoiceBubble({
    super.key,
    required this.playKey,
    required this.durationSec,
    required this.mine,
    required this.resolveUrl,
    this.asrKey,
    this.onPlayError,
  });

  final String playKey;
  final int durationSec;
  final bool mine;
  final Future<String> Function() resolveUrl;

  /// 本地转写缓存 key；有值时在气泡下方展示转写结果。
  final String? asrKey;
  final ValueChanged<String>? onPlayError;

  @override
  State<ChatVoiceBubble> createState() => _ChatVoiceBubbleState();
}

class _ChatVoiceBubbleState extends State<ChatVoiceBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );

  @override
  void initState() {
    super.initState();
    ChatVoicePlayer.instance.addListener(_onPlayerChanged);
    VoiceAsrStore.instance.addListener(_onAsrChanged);
    unawaited(VoiceAsrStore.instance.ensureLoaded());
    _syncWave();
  }

  @override
  void dispose() {
    ChatVoicePlayer.instance.removeListener(_onPlayerChanged);
    VoiceAsrStore.instance.removeListener(_onAsrChanged);
    _waveCtrl.dispose();
    super.dispose();
  }

  void _syncWave() {
    final playing = ChatVoicePlayer.instance.playingKey == widget.playKey;
    if (playing && !_waveCtrl.isAnimating) {
      _waveCtrl.repeat(reverse: true);
    } else if (!playing && _waveCtrl.isAnimating) {
      _waveCtrl.stop();
      _waveCtrl.value = 0;
    }
  }

  void _onPlayerChanged() {
    _syncWave();
    setState(() {});
  }

  void _onAsrChanged() => setState(() {});

  Future<void> _toggle() async {
    try {
      final url = await widget.resolveUrl();
      if (url.trim().isEmpty) {
        widget.onPlayError?.call('语音地址为空');
        return;
      }
      await ChatVoicePlayer.instance.toggle(widget.playKey, url);
    } catch (e) {
      widget.onPlayError?.call('播放失败：${friendlyErrorText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = ChatVoicePlayer.instance.playingKey == widget.playKey;
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final asrKey = (widget.asrKey ?? '').trim();
    final transcript = asrKey.isEmpty
        ? null
        : VoiceAsrStore.instance.textFor(asrKey);
    final transcribing =
        asrKey.isNotEmpty && VoiceAsrStore.instance.isLoading(asrKey);

    return Column(
      crossAxisAlignment: widget.mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ImTapScale(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(widget.mine ? 18 : 6),
            topRight: Radius.circular(widget.mine ? 6 : 18),
            bottomLeft: const Radius.circular(18),
            bottomRight: const Radius.circular(18),
          ),
          onTap: () => unawaited(_toggle()),
          child: Container(
            constraints: BoxConstraints(
              minWidth: 92 + (widget.durationSec * 4).clamp(0, 88).toDouble(),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              gradient: widget.mine
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: dark
                          ? const [Color(0xFF9071EB), Color(0xFF6343BF)]
                          : const [Color(0xFF9172EC), Color(0xFF6848C6)],
                    )
                  : null,
              color: widget.mine ? null : ImVisualTokens.cardSurface(context),
              border: widget.mine
                  ? Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                      width: 0.6,
                    )
                  : Border.all(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0xFFE6E0F2),
                      width: 0.75,
                    ),
              boxShadow: widget.mine
                  ? [
                      BoxShadow(
                        color: ImVisualTokens.purple.withValues(
                          alpha: dark ? 0.30 : 0.22,
                        ),
                        blurRadius: 14,
                        spreadRadius: -3,
                        offset: const Offset(0, 5),
                      ),
                    ]
                  : ImVisualTokens.softCardShadow(context),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(widget.mine ? 18 : 6),
                topRight: Radius.circular(widget.mine ? 6 : 18),
                bottomLeft: const Radius.circular(18),
                bottomRight: const Radius.circular(18),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 19,
                  color: widget.mine ? Colors.white : accent,
                ),
                const SizedBox(width: 6),
                AnimatedBuilder(
                  animation: _waveCtrl,
                  builder: (context, _) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(5, (i) {
                        final phase = (_waveCtrl.value + i * 0.22) % 1.0;
                        final pulse = playing
                            ? (0.45 + 0.55 * (1 - (phase * 2 - 1).abs()))
                            : 0.0;
                        final baseH = [6.0, 10.0, 14.0, 9.0, 7.0][i];
                        final h = playing ? 5.0 + 11.0 * pulse : baseH;
                        return Container(
                          width: 2.8,
                          height: h,
                          margin: const EdgeInsets.symmetric(horizontal: 1.2),
                          decoration: BoxDecoration(
                            color: (widget.mine ? Colors.white : accent)
                                .withValues(alpha: playing ? 0.92 : 0.7),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        );
                      }),
                    );
                  },
                ),
                const SizedBox(width: 8),
                Text(
                  '${widget.durationSec}"',
                  style: DunesTypography.mono(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: widget.mine
                        ? Colors.white.withValues(alpha: 0.85)
                        : DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (transcribing) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              ),
              const SizedBox(width: 6),
              Text(
                '转写中…',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ],
          ),
        ],
        if (transcript != null && transcript.isNotEmpty) ...[
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = shouldExpandChatBubbles
                  ? chatBubbleMaxWidth(constraints.maxWidth)
                  : 260.0;
              return ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxW),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.bgApp,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  child: Text(
                    transcript,
                    style: DunesTypography.sans(
                      fontSize: 13,
                      color: DunesColors.resolve(context, DunesColors.text2),
                      height: 1.45,
                      context: context,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class ChatFileAttach extends StatelessWidget {
  const ChatFileAttach({
    super.key,
    required this.fileName,
    required this.mine,
    required this.onTap,
    this.onSecondaryTapDown,
    this.fileSizeBytes,
    this.downloaded = false,
    this.uploadProgress,
    this.downloadProgress,
    this.onCancelUpload,
    this.onCancelDownload,
  });

  final String fileName;
  final bool mine;
  final VoidCallback onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  /// 文件字节数；空闲时在文件名下方展示格式化大小。
  final int? fileSizeBytes;

  /// 本地已缓存时在气泡右侧显示勾。
  final bool downloaded;

  /// 0~1；非空时在图标上展示圆形上传进度。
  final double? uploadProgress;

  /// 0~1；非空时在图标上展示圆形下载进度（与上传互斥优先上传）。
  final double? downloadProgress;

  /// 上传中点击取消。
  final VoidCallback? onCancelUpload;

  /// 下载中点击取消。
  final VoidCallback? onCancelDownload;

  @override
  Widget build(BuildContext context) {
    final upload = uploadProgress;
    final download = downloadProgress;
    final busyProgress = upload ?? download;
    final uploading = upload != null;
    final downloading = !uploading && download != null;
    final busy = busyProgress != null;
    String? statusLabel;
    if (uploading) {
      final p = upload;
      statusLabel = p > 0 ? '上传中 ${(p * 100).round()}%' : '上传中…';
    } else if (downloading) {
      final p = download;
      statusLabel = p > 0 ? '下载中 ${(p * 100).round()}%' : '下载中…';
    }
    final sizeLabel = _formatFileSize(fileSizeBytes);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = chatBubbleMaxWidth(constraints.maxWidth);
        // 固定卡片宽度：否则会撑满气泡最大宽度，右侧的状态勾离文件名很远。
        final cardW = maxW < 300.0 ? maxW : 300.0;
        return MouseRegion(
          cursor: busy ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            onTap: busy ? null : onTap,
            onSecondaryTapDown: busy ? null : onSecondaryTapDown,
            child: Container(
              width: cardW,
              padding: const EdgeInsets.fromLTRB(13, 11, 12, 11),
              decoration: BoxDecoration(
                color: ImVisualTokens.cardSurface(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: ImVisualTokens.hairlineBorder(context),
                  width: 0.8,
                ),
                boxShadow: ImVisualTokens.softCardShadow(context),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        ChatFileTypeIcon(fileName: fileName, size: 40),
                        if (busy)
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: CircularProgressIndicator(
                              value: busyProgress > 0 && busyProgress < 1
                                  ? busyProgress
                                  : null,
                              strokeWidth: 2.5,
                              color: DunesColors.resolve(
                                context,
                                const Color(0xFF7E64BD),
                              ),
                              backgroundColor: DunesColors.resolve(
                                context,
                                Colors.white54,
                                role: DunesColorRole.surface,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DunesTypography.sans(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                            context: context,
                          ),
                        ),
                        if (statusLabel != null || sizeLabel != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            statusLabel ?? sizeLabel!,
                            style: DunesTypography.sans(
                              fontSize: 11,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (uploading && onCancelUpload != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '取消上传',
                      onPressed: onCancelUpload,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ] else if (downloading && onCancelDownload != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: '取消下载',
                      onPressed: onCancelDownload,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ] else if (downloaded && !busy) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '已下载到本地',
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: ImVisualTokens.accent(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String? _formatFileSize(int? bytes) {
  if (bytes == null || bytes <= 0) return null;
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// 知识库文档转发卡片（会话内展示）。
class ChatKbDocCard extends StatelessWidget {
  const ChatKbDocCard({
    super.key,
    required this.title,
    required this.typeLabel,
    required this.onTap,
    this.sizeLabel = '',
    this.onSecondaryTapDown,
  });

  final String title;
  final String typeLabel;
  final String sizeLabel;
  final VoidCallback onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    final meta = <String>[
      if (typeLabel.trim().isNotEmpty) typeLabel.trim().toUpperCase(),
      '知识库',
      if (sizeLabel.trim().isNotEmpty) sizeLabel.trim(),
    ].join(' · ');
    return GestureDetector(
      onTap: onTap,
      onSecondaryTapDown: onSecondaryTapDown,
      child: Container(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 290),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ImVisualTokens.accent(context).withValues(alpha: 0.24),
            width: 0.8,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.brandPurpleSoft,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.menu_book_outlined,
                    size: 18,
                    color: DunesColors.resolve(
                      context,
                      DunesColors.brandPurple,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          height: 1.25,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 10.5,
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
              ],
            ),
            const SizedBox(height: 9),
            Divider(
              height: 1,
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  '沙丘知识库',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(
                      context,
                      DunesColors.brandPurpleDeep,
                    ),
                    fontWeight: FontWeight.w500,
                    context: context,
                  ),
                ),
                const Spacer(),
                Text(
                  '打开 · 可存知识库',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 会议纪要转发卡片（会话内展示）。
class ChatMeetingMinutesCard extends StatelessWidget {
  const ChatMeetingMinutesCard({
    super.key,
    required this.title,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTapDown,
  });

  final String title;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTapDown: onSecondaryTapDown,
      child: Container(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 290),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ImVisualTokens.hairlineBorder(context),
            width: 0.8,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.article_outlined,
                    size: 18,
                    color: ImVisualTokens.accent(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          height: 1.25,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '会议纪要 · 摘要',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 10.5,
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
              ],
            ),
            const SizedBox(height: 9),
            Divider(
              height: 1,
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  '沙丘会议',
                  style: DunesTypography.sans(
                    fontSize: 10.5,
                    color: ImVisualTokens.accentText(context),
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
                const Spacer(),
                Text(
                  '查看 · 可存知识库',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 审批转发卡片（会话内展示）。
class ChatApprovalCard extends StatelessWidget {
  const ChatApprovalCard({
    super.key,
    required this.title,
    required this.onTap,
    this.statusLabel = '',
    this.subtitle = '审批单据',
    this.brandLabel = '沙丘审批',
    this.subtitleMaxLines = 1,
    this.onSecondaryTapDown,
  });

  final String title;
  final String statusLabel;
  final String subtitle;
  final String brandLabel;
  final int subtitleMaxLines;
  final VoidCallback onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onSecondaryTapDown: onSecondaryTapDown,
      child: Container(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 290),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ImVisualTokens.hairlineBorder(context),
            width: 0.8,
          ),
          boxShadow: ImVisualTokens.softCardShadow(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.assignment_outlined,
                    size: 18,
                    color: ImVisualTokens.accent(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          height: 1.25,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          subtitle,
                          if (statusLabel.trim().isNotEmpty) statusLabel.trim(),
                        ].join(' · '),
                        maxLines: subtitleMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 10.5,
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
              ],
            ),
            const SizedBox(height: 9),
            Divider(
              height: 1,
              color: DunesColors.resolve(
                context,
                DunesColors.borderSoft,
                role: DunesColorRole.border,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  brandLabel,
                  style: DunesTypography.sans(
                    fontSize: 10.5,
                    color: ImVisualTokens.accentText(context),
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
                const Spacer(),
                Text(
                  '查看详情',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ChatPersonAvatar extends StatelessWidget {
  const ChatPersonAvatar({
    super.key,
    required this.initial,
    required this.seed,
    this.size = 32,
    this.showOnline = false,
  });

  final String initial;
  final int seed;
  final double size;
  final bool showOnline;

  @override
  Widget build(BuildContext context) {
    final style = InboxFormat.personStyle(seed);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: DunesColors.resolveNullable(
              context,
              style.gradient.first,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(size * 0.18),
          ),
          child: Text(
            initial.isEmpty ? '?' : initial,
            style: TextStyle(
              color: DunesColors.resolveNullable(context, style.textColor),
              fontSize: size * 0.38,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (showOnline)
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.green,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.bgApp,
                    role: DunesColorRole.border,
                  ),
                  width: 1.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ChatEmojiPanel extends StatelessWidget {
  const ChatEmojiPanel({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  static const _emojis = <String>[
    '😀',
    '😁',
    '😂',
    '🤣',
    '😊',
    '😍',
    '😘',
    '😎',
    '🙂',
    '😉',
    '😢',
    '😭',
    '😡',
    '👍',
    '👏',
    '🙏',
    '❤️',
    '🔥',
    '✅',
    '❌',
    '💯',
    '🎉',
    '🤔',
    '😅',
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgApp,
          role: DunesColorRole.surface,
        ),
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
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
        ),
        itemCount: _emojis.length,
        itemBuilder: (_, i) => InkWell(
          onTap: () => onPick(_emojis[i]),
          child: Center(
            child: Text(_emojis[i], style: const TextStyle(fontSize: 22)),
          ),
        ),
      ),
    );
  }
}

class CommBackScaffold extends StatelessWidget {
  const CommBackScaffold({
    super.key,
    required this.crumb,
    required this.title,
    required this.onBack,
    required this.body,
    this.trailing,
  });

  final String crumb;
  final String title;
  final VoidCallback onBack;
  final Widget body;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ImVisualTokens.groupedBackground(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 10),
              decoration: BoxDecoration(
                color: ImVisualTokens.cardSurface(context),
                border: Border(
                  bottom: BorderSide(
                    color: ImVisualTokens.hairlineBorder(context),
                    width: 0.7,
                  ),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: onBack,
                    icon: const Icon(Icons.chevron_left_rounded, size: 28),
                    color: DunesColors.resolve(context, DunesColors.text),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (crumb.trim().isNotEmpty && crumb.trim() != title.trim())
                          Text(
                            crumb,
                            style: DunesTypography.sans(
                              fontSize: 11,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        Text(
                          title,
                          style: DunesTypography.sans(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                            context: context,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class NotiCard extends StatelessWidget {
  const NotiCard({
    super.key,
    required this.title,
    required this.body,
    required this.timeLabel,
    this.tag,
    this.unread = false,
    this.onTap,
    this.read = false,
    this.showReadMark = false,
  });

  final String title;
  final String body;
  final String timeLabel;
  final String? tag;
  final bool unread;

  /// 点击回调；非空时整张卡片可点。
  final VoidCallback? onTap;

  /// 是否已读（用于显示勾选标记与淡化样式）。
  final bool read;

  /// 是否展示右侧"已读/点击已读"勾选标记。
  final bool showReadMark;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final card = Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (!read && unread)
              ? accent.withValues(alpha: 0.36)
              : ImVisualTokens.hairlineBorder(context),
          width: (!read && unread) ? 1.0 : 0.7,
        ),
        boxShadow: ImVisualTokens.softCardShadow(context),
      ),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (unread && !read) ...[
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 7),
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: DunesTypography.sans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                ),
                if (timeLabel.isNotEmpty)
                  Text(
                    timeLabel,
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                if (showReadMark) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: ImSelectCircle(selected: read, size: 18),
                    ),
                  ),
                ],
              ],
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                body,
                style: DunesTypography.sans(
                  fontSize: 13,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  height: 1.48,
                  context: context,
                ),
              ),
            ],
            if (tag != null && tag!.isNotEmpty) ...[
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ImVisualTokens.accentSoftSurface(context),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  tag!,
                  style: DunesTypography.sans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: ImVisualTokens.accentText(context),
                    context: context,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    // 有已读勾选时由勾选区触发 onTap；否则整卡可点（仍可选中正文）。
    if (onTap == null || showReadMark) return card;
    return ImTapScale(
      borderRadius: BorderRadius.circular(16),
      pressedScale: 0.985,
      onTap: onTap,
      child: card,
    );
  }
}

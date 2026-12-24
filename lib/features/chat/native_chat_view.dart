import 'desktop_message_menu.dart';
import 'desktop_message_window.dart';
import 'desktop_attachment_feedback.dart';
import 'chat_file_upload_source.dart';
import '../../core/widgets/dunes_text_selection_toolbar.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:http/http.dart' as http;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderBox, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/layout/chat_layout.dart';
import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/util/native_permissions.dart';
import '../../core/widgets/cached_network_image.dart';
import '../am_sso/am_sso_service.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../ai_workspace/turtle_nudge_strip.dart';
import '../auth/auth_session.dart';
import '../contacts/contact_service.dart';
import '../meeting/meeting_live_controller.dart';
import '../conversation/chat_message_cache.dart';
import '../conversation/conversation_inbox_realtime.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_realtime_hub.dart';
import '../conversation/conversation_realtime_service.dart';
import '../conversation/conversation_service.dart';
import '../conversation/im_user_status.dart';
import '../share/external_share_service.dart';
import '../conversation/inbox_format.dart';
import '../conversation/inbox_widgets.dart' show WorkgroupTag;
import '../desktop/windows_desktop_tray.dart';
import '../drive/chat_save_to_drive.dart';
import '../docs/native_docs_page.dart';
import '../docs/native_office_editor_page.dart';
import '../docs/office_doc_chat_share.dart';
import '../kb/kb_chat_share.dart';
import '../kb/kb_document_coordinator.dart';
import '../kb/native_kb_service.dart';
import '../meeting/meeting_minutes_chat_share.dart';
import '../meeting/native_meeting_detail_page.dart';
import '../meeting/native_meeting_service.dart';
import '../payroll/payroll_report_share_card.dart';
import '../profile/work_profile_chat_share.dart';
import '../profile/tag4/tag4_dune_board.dart' show DuneChatCard, DuneShare;
import '../kpi/kpi_score_summary_card.dart';
import '../hr_performance/hr_performance_chat_card.dart';
import '../kpi/kpi_summary_person_sheet.dart';
import '../ai_workspace/turtle_im_share_card.dart';
import '../robots/dunes_weekly_report_card.dart';
import '../robots/dunes_weekly_report_nav.dart';
import '../weekly_report/dual_tree_weekly_report_card.dart';
import '../robots/robot_markdown.dart';
import '../shell/dunes_toast.dart';
import '../weekly_summary/native_weekly_summary_page.dart';
import '../weekly_summary/weekly_summary_card.dart';
import '../weekly_summary/weekly_summary_models.dart';
import '../xflow/approval_chat_share.dart';
import '../xflow/proposal_intake_share_card.dart';
import '../tasks/task_chat_share.dart';
import '../tasks/task_chat_share_card.dart';
import '../tasks/task_chat_share_bundle_card.dart';
import '../tasks/task_api.dart';
import '../tasks/native_task_form.dart';
import '../tasks/native_task_detail_page.dart';
import '../qianji/qianji_group_reply_person_card.dart';
import '../qianji/native_qianji_daily_report_supervise_page.dart';
import '../xflow/approval_picker_sheet.dart';
import '../xflow/xflow_detail_logic.dart';
import 'chat_emoji_gif_panel.dart';
import 'im_celebration.dart';
import 'im_ui_kit.dart';
import 'chat_foreground_sync.dart';
import 'desktop_composer_focus.dart';
import 'chat_image_batch_preview.dart';
import 'chat_file_clipboard.dart';
import 'chat_image_clipboard.dart';
import 'chat_image_editor.dart';
import 'chat_image_utils.dart';
import 'chat_file_preview_page.dart';
import 'chat_file_type_icon.dart';
import 'chat_file_upload_coordinator.dart';
import 'chat_lighthouse_card.dart';
import '../reconciliation/reconciliation_share_card.dart';
import '../lighthouse/lighthouse_shared_card_data.dart';
import 'chat_markdown_preview.dart';
import 'chat_pdf_preview.dart';
import 'chat_media_widgets.dart';
import 'chat_desktop_file_drag_stub.dart'
    if (dart.library.io) 'chat_desktop_file_drag.dart';
import 'chat_quote.dart';
import '../conversation/reply_sla_models.dart';
import 'chat_video_utils.dart';
import 'chat_video_widgets.dart';
import 'chat_voice_player.dart';
import 'voice_asr_store.dart';
import 'chat_compose_draft_store.dart';
import 'voice_recording_overlay.dart';
import 'voice_transcript_panel.dart';
import 'chat_widgets.dart';
import 'quick_reply_panel.dart';
import 'quick_reply_store.dart';
import 'desktop_composer_pending.dart';
import 'desktop_screenshot.dart';
import 'file_download.dart' as file_dl;
import 'im_cached_file_names.dart';
import 'user_avatar_widget.dart';
import 'native_audio_recorder.dart';

enum NativeChatKind { private, group }

/// 纯文本行高约；图片/语音消息实际更高，估算时略保守。
const double _kChatMessageRowHeight = 76;

/// 会话列表滚动/分页参数，按列表可视高度自适应（Android / iOS、大小屏通用）。
/// 独立承接键盘高度与底部安全区的占位条：
/// 键盘收起时对 iOS（34px）和全面屏手势条适度收敛留白，让输入框贴合底部又不遮挡 Home Indicator；
/// 键盘弹起时单调平滑跟手，且把 MediaQuery 订阅隔离在本叶节点内避免整页重建。
class _ChatKeyboardSpacer extends StatelessWidget {
  const _ChatKeyboardSpacer();

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    // iOS Home Indicator 实际仅占底部 ~13px，加上输入栏自身 6px padding，
    // 收敛到 safeBottom - 14（约 20px，总计 26px）既不碰指示条又不再高悬。
    final restingBottom = safeBottom > 14 ? safeBottom - 14.0 : safeBottom;
    final height = inset > restingBottom ? inset : restingBottom;
    if (height <= 0) return const SizedBox.shrink();
    return ColoredBox(
      color: DunesColors.resolve(
        context,
        DunesColors.imSurface,
        role: DunesColorRole.surface,
      ),
      child: SizedBox(width: double.infinity, height: height),
    );
  }
}

class _ChatScrollMetrics {
  const _ChatScrollMetrics({required this.listViewportHeight});

  final double listViewportHeight;

  /// 顶栏 + 输入区大约占用（首屏尚未 layout 时 fallback）。
  static const double _screenChromeHeight = 168;

  /// 一屏大约能看到的消息条数（6~14）。
  int get visibleMessageEstimate =>
      (listViewportHeight / _kChatMessageRowHeight).ceil().clamp(6, 14);

  /// 首屏：约 1.8 屏，15~24 条。
  int get initialPageSize =>
      (visibleMessageEstimate * 1.8).round().clamp(15, 24);

  /// 上滑/下拉分页：约 2.5 屏，20~30 条；一页要明显高于 [prefetchLead]，
  /// 否则 prepend 后仍在预拉区内会连续触发。
  int get batchPageSize => (visibleMessageEstimate * 2.5).round().clamp(20, 30);

  /// 距顶部剩余多少时预拉下一批（约 1 屏），用户滑到顶前数据已就位。
  double get prefetchLead => listViewportHeight;

  /// 列表预渲染范围（约 0.85 屏）。
  double get cacheExtent => listViewportHeight * 0.85;

  /// 惯性初速上限：大屏略高、小屏略低。
  double get maxFlingVelocity => listViewportHeight * 2.5;

  /// iOS 系统滚动本身更「跟手」，阻尼略小；Android 略加强分段感。
  double get dragDamping {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return 0.91;
      default:
        return 0.88;
    }
  }

  factory _ChatScrollMetrics.fromListViewport(double listViewportHeight) {
    return _ChatScrollMetrics(
      listViewportHeight: math.max(240, listViewportHeight),
    );
  }

  factory _ChatScrollMetrics.fromScreenHeight(double screenHeight) {
    return _ChatScrollMetrics(
      listViewportHeight: math.max(240, screenHeight - _screenChromeHeight),
    );
  }
}

class _ChatListEntry {
  const _ChatListEntry.divider(this.dividerLabel)
    : message = null,
      showSenderMeta = false,
      groupedWithPrev = false,
      groupedWithNext = false,
      imageGroup = const [];

  const _ChatListEntry.message(
    this.message, {
    this.showSenderMeta = false,
    this.groupedWithPrev = false,
    this.groupedWithNext = false,
    this.imageGroup = const [],
  }) : dividerLabel = null;

  final String? dividerLabel;
  final NativeChatMessage? message;
  final bool showSenderMeta;
  final bool groupedWithPrev;
  final bool groupedWithNext;
  final List<NativeChatMessage> imageGroup;
}

class _ChatImageGroupContent extends StatefulWidget {
  const _ChatImageGroupContent({
    required this.messages,
    required this.service,
    required this.mine,
    required this.conversationId,
    required this.onOpenImage,
    required this.onLongPressStart,
    this.wrapSingleDrag,
    this.wrapGroupDrag,
  });

  final List<NativeChatMessage> messages;
  final ConversationService service;
  final bool mine;
  final int? conversationId;
  final ValueChanged<NativeChatMessage> onOpenImage;
  final GestureLongPressStartCallback? onLongPressStart;
  final Widget Function(NativeChatMessage message, Widget child)? wrapSingleDrag;
  final Widget Function(List<NativeChatMessage> messages, Widget child)?
  wrapGroupDrag;

  @override
  State<_ChatImageGroupContent> createState() => _ChatImageGroupContentState();
}

class _ChatImageGroupContentState extends State<_ChatImageGroupContent> {
  bool _expanded = false;
  bool _hovered = false;
  int _frontIndex = 0;
  double _dragOffsetX = 0;
  double _lastLongPressOffsetX = 0;
  LongPressStartDetails? _longPressStartDetails;
  bool _promotedDuringLongPress = false;
  bool _isStackDragging = false;
  int _stackTransitionGeneration = 0;

  void _beginStackDrag() {
    _stackTransitionGeneration++;
    _dragOffsetX = 0;
    _isStackDragging = true;
  }

  void _updateStackDrag(double deltaX) {
    setState(() => _dragOffsetX += deltaX);
  }

  void _finishStackDrag({required int imageCount, required double cardWidth}) {
    final dragOffset = _dragOffsetX;
    final threshold = math.max(36.0, cardWidth * 0.2);
    final shouldChangeImage = imageCount > 1 && dragOffset.abs() >= threshold;
    final transitionGeneration = ++_stackTransitionGeneration;
    setState(() => _isStackDragging = false);
    if (!shouldChangeImage) {
      setState(() => _dragOffsetX = 0);
      return;
    }

    final direction = dragOffset.isNegative ? 1 : -1;
    HapticFeedback.selectionClick();
    setState(
      () => _dragOffsetX = dragOffset.isNegative ? -cardWidth : cardWidth,
    );
    Future<void>.delayed(const Duration(milliseconds: 190), () {
      if (!mounted || transitionGeneration != _stackTransitionGeneration) {
        return;
      }
      setState(() {
        _frontIndex = (_frontIndex + direction + imageCount) % imageCount;
        _dragOffsetX = 0;
      });
    });
  }

  void _cancelStackDrag() {
    _stackTransitionGeneration++;
    setState(() {
      _isStackDragging = false;
      _dragOffsetX = 0;
    });
  }

  Widget _image(
    NativeChatMessage message, {
    required VoidCallback onTap,
    bool allowLongPress = true,
  }) => ChatAuthImageBubble(
    service: widget.service,
    payload: message.payload,
    mine: widget.mine,
    conversationId: widget.conversationId,
    onTap: onTap,
    onLongPressStart: allowLongPress ? widget.onLongPressStart : null,
  );

  Widget _photoCard(
    NativeChatMessage message, {
    required double width,
    required double height,
    required VoidCallback onTap,
    bool fillCard = false,
    bool allowLongPress = true,
  }) {
    final payload = message.payload ?? const <String, dynamic>{};
    final rawWidth = payload['width'] ?? payload['image_width'];
    final rawHeight = payload['height'] ?? payload['image_height'];
    final imageWidth = rawWidth is num ? rawWidth.toDouble() : null;
    final imageHeight = rawHeight is num ? rawHeight.toDouble() : null;
    final imageAspect =
        imageWidth != null && imageHeight != null && imageHeight > 0
        ? imageWidth / imageHeight
        : null;
    Widget image = _image(
      message,
      onTap: onTap,
      allowLongPress: allowLongPress,
    );
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A172235),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: FittedBox(
            fit: !fillCard && imageAspect != null && imageAspect < 0.9
                ? BoxFit.contain
                : BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: image,
          ),
        ),
      ),
    );
  }

  Widget _expandButton(int imageCount, double height) => SizedBox(
    width: 72,
    height: math.max(36, height),
    child: Center(
      child: Tooltip(
        message: _expanded ? '收起图片' : '展开 $imageCount 张图片',
        child: TextButton(
          onPressed: () => setState(() => _expanded = !_expanded),
          style: TextButton.styleFrom(
            foregroundColor: DunesColors.text2,
            backgroundColor: DunesColors.bgSoft,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            minimumSize: const Size(44, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            shape: const StadiumBorder(),
            side: BorderSide(color: DunesColors.borderSoft),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _expanded ? '收起' : '展开',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.text2,
                  context: context,
                ),
              ),
              const SizedBox(width: 4),
              Container(
                constraints: const BoxConstraints(minWidth: 22),
                height: 18,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(context, DunesColors.bgApp),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '$imageCount张',
                  style: DunesTypography.sans(
                    fontSize: 9,
                    color: DunesColors.text2,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final images = widget.messages;
    if (images.isEmpty) return const SizedBox.shrink();
    final frontIndex = _frontIndex % images.length;
    final front = images[frontIndex];
    final middle = images.length > 1
        ? images[(frontIndex + 1) % images.length]
        : null;
    final back = images.length > 2
        ? images[(frontIndex + 2) % images.length]
        : images.last;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final frontPayload = front.payload ?? const <String, dynamic>{};
    final rawWidth = frontPayload['width'] ?? frontPayload['image_width'];
    final rawHeight = frontPayload['height'] ?? frontPayload['image_height'];
    final sourceWidth = rawWidth is num ? rawWidth.toDouble() : 0.0;
    final sourceHeight = rawHeight is num ? rawHeight.toDouble() : 0.0;
    final sourceAspect = sourceWidth > 0 && sourceHeight > 0
        ? sourceWidth / sourceHeight
        : 1.18;
    final maxCardWidth = screenWidth < 600 ? 180.0 : 220.0;
    final maxCardHeight = screenWidth < 600 ? 176.0 : 190.0;
    final cardWidth = math.min(maxCardWidth, maxCardHeight * sourceAspect);
    final cardHeight = cardWidth / sourceAspect;
    final photoHeight = cardHeight;
    final mobileSwipe =
        !isDesktopCommOnly &&
        (!kIsWeb || screenWidth < kWideChatLayoutBreakpoint);
    return Column(
      crossAxisAlignment: widget.mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.mine) _expandButton(images.length, cardHeight),
              if (!_expanded)
                MouseRegion(
                  onEnter: (_) => setState(() => _hovered = true),
                  onExit: (_) => setState(() => _hovered = false),
                  child: GestureDetector(
                    onHorizontalDragStart: mobileSwipe
                        ? (_) => _beginStackDrag()
                        : null,
                    onHorizontalDragUpdate: mobileSwipe
                        ? (details) => _updateStackDrag(details.delta.dx)
                        : null,
                    onHorizontalDragEnd: mobileSwipe
                        ? (_) => _finishStackDrag(
                            imageCount: images.length,
                            cardWidth: cardWidth,
                          )
                        : null,
                    onHorizontalDragCancel: mobileSwipe
                        ? _cancelStackDrag
                        : null,
                    onLongPressStart: mobileSwipe
                        ? (details) {
                            _longPressStartDetails = details;
                            _lastLongPressOffsetX = 0;
                            _promotedDuringLongPress = false;
                            _beginStackDrag();
                          }
                        : null,
                    onLongPressMoveUpdate: mobileSwipe
                        ? (details) {
                            final offsetX = details.offsetFromOrigin.dx;
                            final deltaX = offsetX - _lastLongPressOffsetX;
                            _lastLongPressOffsetX = offsetX;
                            _updateStackDrag(deltaX);
                            _promotedDuringLongPress =
                                _dragOffsetX.abs() >=
                                math.max(36, cardWidth * 0.2);
                          }
                        : null,
                    onLongPressEnd: mobileSwipe
                        ? (_) {
                            final start = _longPressStartDetails;
                            if (_promotedDuringLongPress) {
                              _finishStackDrag(
                                imageCount: images.length,
                                cardWidth: cardWidth,
                              );
                            } else {
                              _cancelStackDrag();
                            }
                            if (!_promotedDuringLongPress && start != null) {
                              widget.onLongPressStart?.call(start);
                            }
                            _longPressStartDetails = null;
                          }
                        : null,
                    onLongPressCancel: mobileSwipe
                        ? () => _longPressStartDetails = null
                        : null,
                    child: SizedBox(
                      width: cardWidth,
                      height: cardHeight,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (images.length > 2)
                            Positioned(
                              top: 4,
                              left: 7,
                              right: 7,
                              bottom: 4,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOut,
                                transform: Matrix4.translationValues(
                                  _hovered ? 10 : 7,
                                  _hovered ? -7 : -4,
                                  0,
                                ),
                                child: IgnorePointer(
                                  child: AnimatedRotation(
                                    turns: (_hovered ? 1.2 : 0.7) / 360,
                                    duration: const Duration(milliseconds: 240),
                                    child: _photoCard(
                                      back,
                                      width: cardWidth - 14,
                                      height: cardHeight - 8,
                                      onTap: () {},
                                      fillCard: true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            top: 4,
                            left: 7,
                            right: 7,
                            bottom: 4,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOut,
                              transform: Matrix4.translationValues(
                                _hovered ? 5 : 3,
                                _hovered ? -4 : -2,
                                0,
                              ),
                              child: IgnorePointer(
                                child: AnimatedRotation(
                                  turns: (_hovered ? 0.6 : 0.35) / 360,
                                  duration: const Duration(milliseconds: 240),
                                  child: _photoCard(
                                    middle ?? back,
                                    width: cardWidth - 14,
                                    height: cardHeight - 8,
                                    onTap: () {},
                                    fillCard: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            left: 7,
                            right: 7,
                            bottom: 4,
                            child: AnimatedScale(
                              scale: _hovered ? 1.015 : 1,
                              duration: const Duration(milliseconds: 200),
                              child: AnimatedContainer(
                                duration: _isStackDragging
                                    ? Duration.zero
                                    : const Duration(milliseconds: 190),
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.translationValues(
                                  _dragOffsetX,
                                  _dragOffsetX.abs() * -0.025,
                                  0,
                                ),
                                child: widget.wrapGroupDrag != null
                                    ? widget.wrapGroupDrag!(
                                        images,
                                        _photoCard(
                                          front,
                                          width: cardWidth - 14,
                                          height: cardHeight - 8,
                                          onTap: () =>
                                              widget.onOpenImage(front),
                                          fillCard: true,
                                          allowLongPress: !mobileSwipe,
                                        ),
                                      )
                                    : _photoCard(
                                        front,
                                        width: cardWidth - 14,
                                        height: cardHeight - 8,
                                        onTap: () => widget.onOpenImage(front),
                                        fillCard: true,
                                        allowLongPress: !mobileSwipe,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final message in images)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: widget.wrapSingleDrag != null
                              ? widget.wrapSingleDrag!(
                                  message,
                                  _photoCard(
                                    message,
                                    width: cardWidth,
                                    height: photoHeight,
                                    onTap: () => widget.onOpenImage(message),
                                  ),
                                )
                              : _photoCard(
                                  message,
                                  width: cardWidth,
                                  height: photoHeight,
                                  onTap: () => widget.onOpenImage(message),
                                ),
                        ),
                    ],
                  ),
                ),
              if (!widget.mine) _expandButton(images.length, cardHeight),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageQuickAction {
  const _MessageQuickAction({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final IconData icon;
}

typedef _ForwardUnit = ({
  String senderName,
  String timeLabel,
  String text,
  String kind,
  Map<String, dynamic>? payload,
  String? avatarPreset,
  String? avatarObjectKey,
});

class _ForwardBundle {
  const _ForwardBundle({required this.title, required this.entries});

  final String title;
  final List<_ForwardEntry> entries;
}

class _ForwardEntry {
  const _ForwardEntry({
    required this.senderName,
    required this.timeLabel,
    required this.text,
    required this.kind,
    this.payload,
    this.avatarPreset,
    this.avatarObjectKey,
  });

  final String senderName;
  final String timeLabel;
  final String text;
  final String kind;
  final Map<String, dynamic>? payload;
  final String? avatarPreset;
  final String? avatarObjectKey;
}

/// PC 输入框中尚未发送的附件。仅保存在当前聊天页内，不改变服务端消息结构。
class _DesktopComposerAttachment {
  const _DesktopComposerAttachment({
    required this.bytes,
    this.uploadSource,
    required this.fileName,
    required this.mimeType,
    required this.isImage,
    required this.sourceLabel,
  });

  final Uint8List bytes;
  final ChatFileUploadSource? uploadSource;
  final String fileName;
  final String mimeType;
  final bool isImage;
  final String sourceLabel;
}

class NativeChatView extends StatefulWidget {
  const NativeChatView({
    super.key,
    required this.session,
    required this.kind,
    this.conversationHint,
    this.peerUserIdHint,
    this.focusMessageId,
    this.focusMessageHint,
    required this.onBack,
    this.onOpenProfile,
    this.onOpenUser,
    this.onOpenGroupInfo,
    this.onOpenSearch,
    this.onOpenMedia,
    this.onOpenCall,
    this.onOpenAiSummary,
    this.onOpenApprovalShare,
    this.onOpenTaskShare,
    this.onConversationRead,
    this.onClearFocusMessage,
    this.autoMarkRead = false,
    this.showBackButton = true,
  });

  final AuthSession session;
  final NativeChatKind kind;
  final NativeConversation? conversationHint;
  final int? peerUserIdHint;
  final int? focusMessageId;
  final NativeChatMessage? focusMessageHint;
  final VoidCallback onBack;
  final VoidCallback? onOpenProfile;

  /// 点击消息头像进入用户详情（群聊/私聊）。
  final void Function(int userId, String displayName)? onOpenUser;
  final VoidCallback? onOpenGroupInfo;
  final ValueChanged<int>? onOpenSearch;
  final ValueChanged<int>? onOpenMedia;
  final VoidCallback? onOpenCall;

  /// 对本会话发起智能总结（回调参数为当前 conversationId）。
  final ValueChanged<int>? onOpenAiSummary;

  /// 打开转发的审批卡片详情（与「我审批的」同一套 B10 / XFS）。
  final ValueChanged<ApprovalChatShare>? onOpenApprovalShare;
  final ValueChanged<TaskChatShare>? onOpenTaskShare;
  final ValueChanged<int>? onConversationRead;

  /// 「回到最新」时清掉上层 focus，避免后续静默刷新又跳回定位消息。
  final VoidCallback? onClearFocusMessage;
  final bool autoMarkRead;

  /// 双栏布局下列表已可见时隐藏返回按钮。
  final bool showBackButton;

  @override
  State<NativeChatView> createState() => _NativeChatViewState();
}

class _NativeChatViewState extends State<NativeChatView>
    with WidgetsBindingObserver {
  late final ConversationService _service;
  late final ConversationRealtimeService _realtime;
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _inputController = TextEditingController();
  int? _turtleEntryNewest;
  late int _turtleEntryUnreadCount = widget.conversationHint?.unreadCount ?? 0;
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  StreamSubscription<ConversationRealtimeEvent>? _rtSub;
  StreamSubscription<Set<int>>? _onlineSub;
  Timer? _rtRefreshDebounce;
  Timer? _recordTicker;

  bool _loading = true;
  bool _bootstrapped = false;
  bool _locating = false;

  /// 会话内置顶消息（最新在前）。
  List<NativePinnedMessage> _pinnedMessages = const <NativePinnedMessage>[];
  bool _pinnedExpanded = false;

  /// 文本发送中（不阻塞媒体上传）。
  bool _sending = false;

  /// 滚动中收到实时消息时只改内存，松手后再画。
  bool _realtimePaintDeferred = false;

  List<_ChatListEntry>? _cachedListEntries;
  List<NativeChatMessage>? _cachedListEntriesSource;
  int _cachedListEntriesLen = 0;
  int _cachedListEntriesLastId = 0;
  bool _cachedListEntriesMultiSelect = false;

  /// 媒体/文件上传中（不阻塞文本继续发送）。
  bool _uploading = false;
  bool _showingBackgroundFileUpload = false;

  /// 当前可取消的媒体上传令牌（文件后台任务另见 ChatFileUploadCoordinator）。
  ChatUploadCancelToken? _activeUploadCancel;

  /// 当前可取消的附件下载令牌。
  ChatUploadCancelToken? _activeDownloadCancel;

  /// PC 拖入文件/图片时的悬停高亮。
  bool _fileDropHovering = false;
  String? _uploadLabel;
  String? _desktopAttachmentNotice;
  bool _desktopAttachmentFailed = false;
  double _uploadProgress = 0;
  bool _recording = false;

  /// 当前正在下载的附件 cacheKey；非空时仅该文件气泡转圈。
  String? _downloadingFileKey;
  double _downloadProgress = 0;
  final Stopwatch _downloadProgressClock = Stopwatch();
  int _lastDownloadProgressUpdate = -200;

  /// 本地已缓存的文件 cacheKey（或 fileName 兜底），用于气泡勾选。
  final Set<String> _downloadedFileKeys = <String>{};

  /// 已存入微盘的 IM 附件 sourceKey（objectKey / url）。
  final Set<String> _driveSavedFileKeys = <String>{};
  VoiceHoldAction _recordHoldAction = VoiceHoldAction.none;
  Offset? _recordFocalPoint;

  bool get _recordWillCancel => _recordHoldAction == VoiceHoldAction.cancel;
  bool get _recordWillTranscribe =>
      _recordHoldAction == VoiceHoldAction.transcribe;
  bool _loadingOlder = false;

  /// 切会话 / 重新加载时递增，作废在途的历史页请求。
  int _olderLoadSeq = 0;

  /// 上次拉历史失败：顶部改为「点击重试」，自动预拉退避一段时间。
  bool _olderLoadFailed = false;

  /// 历史页刚 prepend、新布局尚未完成，避免仍按旧 maxScrollExtent 连续拉完全部历史。
  bool _olderScrollRestorePending = false;
  int _olderLoadCooldownUntilMs = 0;
  int _newerLoadCooldownUntilMs = 0;
  int? _scrollRestoreAnchorId;
  final Map<int, GlobalKey> _scrollRestoreKeys = <int, GlobalKey>{};

  /// 最小化期间收到新消息但贴底失败时，恢复前台后再滚一次。
  /// 也会在「最小化前贴在最新端」时置位，避免还原窗口把列表拽去历史方向。
  bool _pendingStickBottomAfterForeground = false;
  bool _foregroundSyncRunning = false;
  DateTime? _lastForegroundSyncAt;

  /// 窗口收起/还原时 reverse 列表会乱跳，这段时间不要把像素变化当成用户上滑。
  bool _backgroundLayoutActive = false;

  /// 本次失焦是否把窗口收起/夹扁。仅切软件时为 false，恢复后不要重载列表。
  bool _foregroundPauseWasObscured = false;
  DateTime? _foregroundRestoredAt;
  DateTime? _lastPointerSignalScrollAt;
  bool _loadingNewer = false;
  bool _locatedMode = false;
  bool _forceLatestMode = false;

  /// 历史定位正在对准目标：禁止自动补历史/补更新，避免和 ensureVisible 抢滚动。
  bool _messageLocateSettling = false;

  /// 用户已点「回到最新」后忽略的 focusMessageId，防止父级未清掉时再次定位。
  int _suppressedFocusMessageId = 0;

  /// 递增后作废仍在排队的定位滚动，避免「回到最新」被旧 ensureVisible 拉回去。
  int _messageScrollGen = 0;

  /// 递增后忽略过期的 `_load` 结果，避免快速切会话时旧请求回写空白/错误态。
  int _loadGeneration = 0;

  /// 进入会话后需持续尝试滚到底，直到成功或用户手动滚动（解决 ListView/图片懒加载竞态）。
  bool _enterStickBottomPending = true;
  int _scrollBottomGen = 0;
  int _bottomAnchorMessageId = 0;
  int _pendingNewMessageCount = 0;
  int _lastMarkedReadNewestId = 0;
  bool _wasNearBottom = true;

  /// 用户已上滑离开最新消息端，显示「回到最新」入口。
  bool _awayFromLatest = false;

  /// 视口稳定时「正在看历史」的快照。PC 最小化会把 reverse 列表
  /// pixels 夹到 0，不能用当时像素判断，否则恢复前台会被当成贴底。
  bool _stableAwayFromLatest = false;
  double _stableHistoryPixels = 0;
  int _stableHistoryAnchorId = 0;
  bool _historyViewportFrozen = false;
  bool _userInteractedWithScroll = false;
  bool _userScrollActive = false;
  DateTime? _lastUserScrollTowardLatestAt;

  /// 进入会话时捕获的未读（微信式右上角「N 条未读」）。
  int _sessionUnreadCount = 0;
  int _firstUnreadMessageId = 0;
  bool _unreadJumpDismissed = false;
  bool _unreadMessageVisible = false;
  bool _unreadVisibilityCheckPending = false;
  bool _unreadVisibilityKeyRetryUsed = false;

  /// 当前 firstUnread 是否只是「已加载窗口最旧一条」占位（未读数尚未被历史覆盖）。
  bool _firstUnreadTruncated = false;
  bool _hasMore = false;
  bool _hasNewer = false;
  int? _highlightMessageId;

  /// APP 自己刚发出的消息首次出现的时间，用于只播一次入场动画；
  /// 行被回收后重建时按已过去的时间直接落到终态，不会重播。
  final Map<int, DateTime> _sendEnterStartedAt = {};

  /// APP 标题栏分割线：只有消息滚到标题栏下面时才显示。
  final ValueNotifier<bool> _headerDividerVisible = ValueNotifier(false);
  int _peerLastReadMessageId = 0;
  Timer? _highlightTimer;
  bool _voiceMode = false;
  bool _emojiOpen = false;
  bool _toolsOpen = false;
  bool _quickReplyOpen = false;
  String _quickReplyCategory = '全部';
  String _quickReplyQuery = '';
  int _quickReplyHighlightIndex = 0;
  bool _quickReplyTriggeredBySlash = false;
  final OverlayPortalController _desktopQuickReplyPortal =
      OverlayPortalController();
  QuickReplyStore get _quickReplyStore =>
      QuickReplyStore.instanceFor(widget.session.userId);

  /// 移动端发送后保持键盘；用户点消息区空白后置 false，避免发送回调再抢回焦点。
  bool _composerKeepFocus = false;

  /// PC：输入框可拖拽高度（托起消息列表）。
  /// 下限需容纳一行字高 + 上下 padding + 发送按钮行，否则会裁切首行。
  double _pcInputHeight = 108;
  static const double _pcInputHeightMin = 100;
  static const double _pcInputHeightMax = 320;
  final List<_DesktopComposerAttachment> _desktopComposerAttachments =
      <_DesktopComposerAttachment>[];
  static const int _maxDesktopComposerAttachments = 20;
  bool _peerOnline = false;
  int _recordDurationMs = 0;
  String? _error;
  String? _selfAvatarPreset;
  String? _selfAvatarObjectKey;
  String? _selfAvatarUrl;

  /// 上传中气泡预览（微信式圆形进度）。
  Uint8List? _pendingUploadBytes;
  String _pendingUploadKind = '';
  String _pendingUploadName = '';
  int _pendingVideoDurationSec = 0;
  int? _pendingVideoWidth;
  int? _pendingVideoHeight;
  NativeConversation? _conversation;
  List<NativeChatMessage> _messages = const <NativeChatMessage>[];
  List<Map<String, dynamic>> _groupMembers = const <Map<String, dynamic>>[];
  bool _atSheetOpen = false;
  bool _atSheetOpening = false;
  ValueNotifier<String>? _atFilterNotifier;
  bool _syncingAtFilter = false;
  bool _insertingAtMentions = false;

  /// PC：输入框上方的 @ 浮层，输入焦点始终留在输入框；null 表示未打开。
  String? _desktopAtFilter;

  /// 浮层候选成员（已排除自己）；null 表示仍在加载。
  List<Map<String, dynamic>>? _desktopAtMembers;
  int _desktopAtIndex = 0;
  int _desktopAtLoadSeq = 0;
  final OverlayPortalController _desktopAtPortal = OverlayPortalController();
  final LayerLink _composerLayerLink = LayerLink();
  final ScrollController _desktopAtScroll = ScrollController();

  /// 浮层内容变化只重建浮层，不 setState 整个聊天页。
  final ValueNotifier<int> _desktopAtRevision = ValueNotifier<int>(0);
  String _lastComposeText = '';
  Map<int, int> _groupReadMap = const <int, int>{};
  final Map<String, Future<String>> _mediaUrlCache = <String, Future<String>>{};
  ChatMessageQuote? _quoteDraft;

  // 工作群已读不回：与我相关的回复义务（仅 reply_sla 工作群有数据）。
  ReplySlaSnapshot _replySla = ReplySlaSnapshot.empty;
  Timer? _replySlaReloadDebounce;
  Timer? _replySlaTicker;
  int _replySlaLoadSeq = 0;
  // 「去回复」：最早一条未关义务是否在视口内（在则隐藏按钮）。
  // 默认按「已在屏内」藏住，视口量准且确认离开后才出现，避免和 @ 消息同屏时先闪出来。
  // 对应消息发出超过 24 小时后不再作为目标，见 ReplySlaItem.jumpButtonMaxAge。
  bool _replySlaTargetVisible = true;
  int _replySlaTrackedJumpTarget = 0;
  bool _replySlaVisibilityCheckPending = false;
  bool _replySlaVisibilityKeyRetryUsed = false;
  bool _messageMultiSelectMode = false;
  bool _messageActionsMenuOpen = false;
  final Set<int> _multiSelectedMessageIds = <int>{};
  double _lastKeyboardInset = 0;
  String? _composeDraftKey;
  bool _restoringComposeDraft = false;

  bool get _isPrivate => widget.kind == NativeChatKind.private;

  bool get _useDesktopAttachmentStaging =>
      isDesktopCommOnly && isWideChatLayout(context);

  String? _draftKeyFor({
    NativeConversation? conversation,
    int? peerUserId,
    int? conversationId,
  }) {
    final id =
        conversationId ?? conversation?.id ?? widget.conversationHint?.id ?? 0;
    if (id > 0) return ChatComposeDraftStore.keyFor(conversationId: id);
    final peer =
        peerUserId ?? conversation?.peerUserId ?? widget.peerUserIdHint ?? 0;
    if (_isPrivate && peer > 0) {
      return ChatComposeDraftStore.keyFor(peerUserId: peer);
    }
    return null;
  }

  void _persistComposeDraft({bool flush = false}) {
    final key = _composeDraftKey ?? _draftKeyFor(conversation: _conversation);
    if (key == null) return;
    ChatComposeDraftStore.instance.save(
      key,
      _inputController.text,
      flush: flush,
    );
  }

  Future<void> _restoreComposeDraft({NativeConversation? conversation}) async {
    await ChatComposeDraftStore.instance.ensureLoaded();
    if (!mounted) return;
    final key = _draftKeyFor(conversation: conversation ?? _conversation);
    _composeDraftKey = key;
    final draft = ChatComposeDraftStore.instance.textFor(key);
    if (draft == null || draft.isEmpty) return;
    if (_inputController.text.isNotEmpty) return;
    _restoringComposeDraft = true;
    _inputController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    _lastComposeText = draft;
    _restoringComposeDraft = false;
  }

  void _clearComposeDraft() {
    final key = _composeDraftKey ?? _draftKeyFor(conversation: _conversation);
    ChatComposeDraftStore.instance.clear(key);
    _composeDraftKey = key;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChatForegroundSync.addListener(_onChatForegroundResumed);
    ChatForegroundSync.addPauseListener(_onChatForegroundPaused);
    _service = ConversationService(session: widget.session);
    if (_supportsMobileEggs) unawaited(_ensureEggSettings());
    ChatFileUploadCoordinator.instance.addListener(_onFileUploadUpdate);
    _realtime = ConversationRealtimeHub.instance.of(widget.session);
    _scrollController.addListener(_onScroll);
    _inputController.addListener(_onComposeInputChanged);
    _inputFocusNode.addListener(_onInputFocusChanged);
    if (widget.conversationHint != null) {
      _conversation = widget.conversationHint;
      _sessionUnreadCount = widget.conversationHint!.unreadCount;
      final cached = ChatMessageCache.instance.peek(
        widget.conversationHint!.id,
      );
      if (cached != null && cached.isNotEmpty) {
        _messages = cached;
        _loading = false;
        _bootstrapped = true;
        if (_sessionUnreadCount > 0) {
          _captureSessionUnread(widget.conversationHint!, cached);
        }
      }
    }
    _syncBackgroundFileUpload();
    // _load 会按 MediaQuery 计算首屏消息数量；initState 阶段尚不能读取
    // inherited widget，等首帧完成后再启动首次加载。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(silent: _bootstrapped));
    });
    _bootRealtime();
    unawaited(VoiceAsrStore.instance.ensureLoaded());
    unawaited(
      ChatComposeDraftStore.instance.ensureLoaded().then((_) {
        if (mounted) unawaited(_restoreComposeDraft());
      }),
    );
    unawaited(_loadSelfAvatar());
    userAvatarRefresh.addListener(_onSelfAvatarUpdated);
    MeetingLiveController.instance.active.addListener(
      _onMeetingLiveActiveChanged,
    );
    if (isDesktopCommOnly) {
      // 热键全局只注册一次；切会话只更新回调，避免 native unregister abort。
      unawaited(registerDesktopScreenshotHotkey(_onWindowsHotkeyPressed));
      DesktopComposerFocus.addListener(_focusDesktopComposerIfActive);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusDesktopComposerIfActive();
      });
    }
  }

  void _focusDesktopComposerIfActive() {
    if (!isDesktopCommOnly || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!TickerMode.valuesOf(context).enabled) return;
      if (_conversation?.dissolved == true) return;
      if (_voiceMode || _messageMultiSelectMode) return;
      // 历史定位过程中不要抢焦点：requestFocus 会走「回到最新」，把定位冲掉。
      if (_locatedMode || _effectiveFocusMessageId > 0) return;
      _consumePendingComposerDrop();
      _inputFocusNode.requestFocus();
    });
  }

  void _consumePendingComposerDrop() {
    if (!isDesktopCommOnly || !mounted) return;
    if (!TickerMode.valuesOf(context).enabled) return;
    if (_conversation?.dissolved == true) return;
    final convId = _conversation?.id ?? widget.conversationHint?.id ?? 0;
    final peerId = widget.peerUserIdHint ?? _conversation?.peerUserId ?? 0;
    final pending = DesktopComposerPending.take(
      conversationId: convId,
      peerUserId: peerId,
    );
    if (pending == null || pending.isEmpty) return;
    for (final file in pending) {
      _stageDesktopAttachment(
        bytes: file.bytes,
        uploadSource: file.uploadSource,
        fileName: file.fileName,
        mimeType: file.mimeType,
        isImage: file.isImage,
        sourceLabel: file.sourceLabel,
      );
    }
  }

  void _onWindowsHotkeyPressed() {
    unawaited(_desktopScreenshotAndSend());
  }

  void _onFileUploadUpdate() {
    _syncBackgroundFileUpload();
  }

  void _syncBackgroundFileUpload() {
    if (!mounted) return;
    final conversationId =
        _conversation?.id ?? widget.conversationHint?.id ?? 0;
    final job = ChatFileUploadCoordinator.instance.jobForConversation(
      conversationId,
    );
    if (job != null) {
      setState(() {
        _showingBackgroundFileUpload = true;
        _uploading = true;
        _uploadLabel = job.progress >= 0.99 ? '正在完成发送' : '上传文件';
        _uploadProgress = job.progress;
        _pendingUploadBytes = null;
        _pendingUploadKind = 'FILE';
        _pendingUploadName = job.fileName;
      });
      return;
    }
    if (!_showingBackgroundFileUpload) return;
    setState(() {
      _showingBackgroundFileUpload = false;
      _uploading = false;
      _uploadLabel = null;
      _uploadProgress = 0;
      _pendingUploadBytes = null;
      _pendingUploadKind = '';
      _pendingUploadName = '';
    });
    unawaited(_load(silent: true));
  }

  void _onMeetingLiveActiveChanged() {
    if (!MeetingLiveController.instance.isActive || !_voiceMode || !mounted) {
      return;
    }
    setState(() => _voiceMode = false);
  }

  void _onSelfAvatarUpdated() {
    final snap = userAvatarRefresh.snapshotFor(widget.session.userId);
    if (snap == null || !mounted) return;
    setState(() {
      _selfAvatarPreset = snap.avatarPreset.isEmpty ? null : snap.avatarPreset;
      _selfAvatarObjectKey = snap.avatarObjectKey.isEmpty
          ? null
          : snap.avatarObjectKey;
      _selfAvatarUrl = snap.avatarUrl.isEmpty ? null : snap.avatarUrl;
      if (_messages.isNotEmpty) {
        _messages = _enrichMessages(_messages);
      }
    });
  }

  void _toggleEmojiPicker() {
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _emojiOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_emojiOpen || _shouldAnchorMessagesAtTop) return;
      _scrollBottom(force: true, animated: true, gentle: false);
    });
  }

  Future<void> _loadSelfAvatar() async {
    final cached = userAvatarRefresh.snapshotFor(widget.session.userId);
    if (cached != null && mounted) {
      setState(() {
        _selfAvatarPreset = cached.avatarPreset.isEmpty
            ? null
            : cached.avatarPreset;
        _selfAvatarObjectKey = cached.avatarObjectKey.isEmpty
            ? null
            : cached.avatarObjectKey;
        _selfAvatarUrl = cached.avatarUrl.isEmpty ? null : cached.avatarUrl;
      });
      // 已有进程内缓存则不再打 /users/me（资料不会每秒变，勿当心跳）。
      return;
    }
    try {
      final resp = await http.get(
        Uri.parse('${widget.session.apiBase}/users/me'),
        headers: <String, String>{
          'Authorization': 'Bearer ${widget.session.token}',
          'Content-Type': 'application/json',
        },
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300 || !mounted) return;
      final body = jsonDecode(resp.body);
      final data = body is Map<String, dynamic>
          ? (body['data'] is Map<String, dynamic>
                ? body['data'] as Map<String, dynamic>
                : body)
          : const <String, dynamic>{};
      final preset = (data['avatarPreset'] ?? '').toString().trim();
      final objectKey = (data['avatarObjectKey'] ?? '').toString().trim();
      var avatarUrl = (data['avatarUrl'] ?? '').toString().trim();
      if (avatarUrl.isEmpty && objectKey.isNotEmpty) {
        avatarUrl = _service.mediaProxyUrl(objectKey, bucket: 'user-avatars');
      }
      final snapshot = UserAvatarSnapshot(
        userId: widget.session.userId,
        avatarPreset: preset,
        avatarObjectKey: objectKey,
        avatarUrl: avatarUrl,
      );
      userAvatarRefresh.remember(snapshot);
      if (!mounted) return;
      setState(() {
        _selfAvatarPreset = preset.isEmpty ? null : preset;
        _selfAvatarObjectKey = objectKey.isEmpty ? null : objectKey;
        _selfAvatarUrl = avatarUrl.isEmpty ? null : avatarUrl;
        if (_messages.isNotEmpty) {
          _messages = _enrichMessages(_messages);
        }
      });
    } catch (_) {}
  }

  @override
  void didUpdateWidget(NativeChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newFocus = widget.focusMessageId ?? 0;
    final oldFocus = oldWidget.focusMessageId ?? 0;
    final oldConvId = oldWidget.conversationHint?.id ?? 0;
    final newConvId = widget.conversationHint?.id ?? 0;
    final oldPeer = oldWidget.peerUserIdHint ?? 0;
    final newPeer = widget.peerUserIdHint ?? 0;
    final conversationSwitched =
        (newConvId > 0 && newConvId != oldConvId) ||
        (newConvId <= 0 && newPeer > 0 && newPeer != oldPeer);
    if (conversationSwitched) {
      // 同一 State 复用时立即作废旧加载；有缓存则先展示，避免整页转圈。
      _persistComposeDraft(flush: true);
      _loadGeneration++;
      _olderLoadSeq++;
      _loadingOlder = false;
      _olderLoadFailed = false;
      _olderScrollRestorePending = false;
      _olderLoadCooldownUntilMs = 0;
      _closeDesktopAtPopover();
      _desktopAtMembers = null;
      _enterStickBottomPending = true;
      _userInteractedWithScroll = false;
      _locatedMode = false;
      _forceLatestMode = true;
      _suppressedFocusMessageId = 0;
      _pendingStickBottomAfterForeground = false;
      final cachedId = newConvId > 0
          ? newConvId
          : (widget.conversationHint?.id ?? 0);
      final cached = ChatMessageCache.instance.peek(cachedId);
      final hasCache = cached != null && cached.isNotEmpty;
      final hintUnread = widget.conversationHint?.unreadCount ?? 0;
      _restoringComposeDraft = true;
      _inputController.clear();
      _lastComposeText = '';
      _restoringComposeDraft = false;
      _quoteDraft = null;
      _desktopComposerAttachments.clear();
      _desktopAttachmentNotice = null;
      _desktopAttachmentFailed = false;
      setState(() {
        _conversation = widget.conversationHint;
        _messages = hasCache ? cached : const <NativeChatMessage>[];
        _groupMembers = const <Map<String, dynamic>>[];
        _bootstrapped = hasCache;
        _loading = !hasCache;
        _locating = false;
        _error = null;
        _hasMore = false;
        _hasNewer = false;
        _awayFromLatest = false;
        _clearPendingNewMessages();
        _lastMarkedReadNewestId = 0;
        // 进会话立刻用列表未读数种子，避免后续 silent/缓存加载漏捕获。
        _sessionUnreadCount = hintUnread;
        _turtleEntryUnreadCount=hintUnread; _turtleEntryNewest=null;
        _firstUnreadMessageId = 0;
        _unreadJumpDismissed = false;
        _unreadMessageVisible = false;
        _unreadVisibilityKeyRetryUsed = false;
        _firstUnreadTruncated = false;
        _replySla = ReplySlaSnapshot.empty;
        _replySlaTargetVisible = true;
        _replySlaVisibilityKeyRetryUsed = false;
        _replySlaTrackedJumpTarget = 0;
        _replySlaLoadSeq++;
      });
      if (hasCache && hintUnread > 0 && cached != null) {
        _captureSessionUnread(widget.conversationHint!, cached);
      }
      unawaited(_restoreComposeDraft(conversation: widget.conversationHint));
      unawaited(_load(silent: hasCache));
      _focusDesktopComposerIfActive();
      return;
    }
    final hint = widget.conversationHint;
    final current = _conversation;
    if (hint != null &&
        current != null &&
        hint.id == current.id &&
        (hint.kind != current.kind || hint.replySla != current.replySla)) {
      setState(() {
        _conversation = ConversationInboxRealtime.copyConversation(
          current,
          kind: hint.kind,
          replySla: hint.replySla,
          muted: hint.muted,
        );
      });
      _scheduleReplySlaReload();
    }
    if (newFocus > 0 && newFocus != oldFocus) {
      _forceLatestMode = false;
      _suppressedFocusMessageId = 0;
      _enterStickBottomPending = false;
      unawaited(_load(silent: _bootstrapped));
    }
    if (!oldWidget.autoMarkRead && widget.autoMarkRead) {
      // 恢复已读权限时不要清滚动交互态，否则最小化再回来会误跳到底。
      // 前台补拉由 ChatForegroundSync / lifecycle 统一触发，这里不再二次调用。
      if (widget.autoMarkRead && _isNearBottom && !_isScrolledAwayFromLatest) {
        unawaited(_markReadIfNeeded());
      }
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    if (!_hasStableChatViewport || windowsTrayIsWindowObscured()) {
      _backgroundLayoutActive = true;
      _foregroundPauseWasObscured = true;
      _freezeHistoryViewportForBackground();
    }
    if (_isBrowsingHistory || _locatedMode) return;
    final inset = View.of(context).viewInsets.bottom;
    final keyboardOpening =
        _inputFocusNode.hasFocus && inset > _lastKeyboardInset + 1;
    _lastKeyboardInset = inset;
    if (keyboardOpening && !_shouldAnchorMessagesAtTop) {
      // 列表已在最新端（offset≈0）时不要每帧重复触发 jumpTo(0)，避免键盘弹出动画掉帧。
      final needScroll =
          _scrollController.hasClients && _scrollController.offset > 0.5;
      if (needScroll) {
        _scrollBottom(force: true, gentle: true);
      }
    } else if (_emojiOpen && !_shouldAnchorMessagesAtTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _emojiOpen && !_isBrowsingHistory) {
          _scrollBottom(force: true, animated: true, gentle: false);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final desktopVisible =
        isDesktopCommOnly && !windowsTrayIsWindowObscured();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _onChatForegroundPaused(viewportCollapsed: true);
      return;
    }
    if (state == AppLifecycleState.inactive) {
      if (desktopVisible) return;
      _onChatForegroundPaused();
      return;
    }
    if (state == AppLifecycleState.resumed) {
      if (desktopVisible && !_backgroundLayoutActive) return;
      _onChatForegroundResumed();
    }
  }

  void _onChatForegroundPaused({bool viewportCollapsed = false}) {
    // 先快照再标后台，否则 capture 会被 backgroundLayoutActive 跳过。
    // Windows 收起窗口时 reverse 列表可能已经跳到历史方向，
    // 不能用跳变后的 pixels 覆盖「贴底」快照，否则还原后会被当成在看历史并往上拽。
    if (_hasStableChatViewport && !_looksLikeUnsolicitedHistoryJump) {
      _captureStableHistoryViewport(ignoreNoise: true);
    }
    final collapsed =
        viewportCollapsed ||
        windowsTrayIsWindowObscured() ||
        !_hasStableChatViewport;
    _backgroundLayoutActive = true;
    if (collapsed) {
      _foregroundPauseWasObscured = true;
    }
    _freezeHistoryViewportForBackground();
    if (collapsed && !_historyViewportFrozen && !_locatedMode) {
      _pendingStickBottomAfterForeground = true;
    }
  }

  void _onChatForegroundResumed() {
    _foregroundRestoredAt = DateTime.now();
    final needsRepair = chatForegroundNeedsListRepair(
      windowObscured: _foregroundPauseWasObscured,
      viewportCollapsed: !_hasStableChatViewport,
    );
    _foregroundPauseWasObscured = false;
    if (_looksLikeUnsolicitedHistoryJump && !_locatedMode) {
      // 缩小/还原把 reverse 列表拽去历史：贴回最新端，不要 ensureVisible 往上拉。
      _pendingStickBottomAfterForeground = true;
      _scrollBottom(force: true, gentle: false);
    } else if (_isBrowsingHistory) {
      if (!needsRepair && _historyViewportUnchangedSinceSnapshot) {
        // 仅切软件：列表位置没被动过，再按估算锚点 ensureVisible 会每次往上挪一截。
        if (!_olderScrollRestorePending &&
            _scrollRestoreAnchorId == _stableHistoryAnchorId) {
          _scrollRestoreAnchorId = null;
        }
        _finishHistoryViewportRestore();
      } else {
        _restoreHistoryViewportAfterForeground();
      }
    } else if (!_locatedMode && needsRepair) {
      // 最小化/托盘还原：Windows 会把 reverse 列表夹到 0 或拽去历史。
      _pendingStickBottomAfterForeground = true;
      _scrollBottom(force: true, gentle: false);
    } else if (!_locatedMode &&
        (_pendingStickBottomAfterForeground || !_rawPixelsNearLatest)) {
      // 切软件时列表可能漂离最新端；失焦期间来的新消息也只需贴一次底。
      _scrollBottom(force: true, gentle: true);
      _pendingStickBottomAfterForeground = false;
    }
    if (needsRepair) {
      unawaited(_syncLatestOnForeground());
    } else {
      unawaited(_reconnectRealtimeOnForeground());
    }
    // 等视口重新铺开后再允许把滚动当用户操作；过长会卡住滚轮加载历史。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (!mounted) return;
        if (_hasStableChatViewport && !windowsTrayIsWindowInactive()) {
          _backgroundLayoutActive = false;
        }
      });
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        if (!windowsTrayIsWindowInactive()) {
          _backgroundLayoutActive = false;
        }
      });
    });
  }

  /// 从最小化/失焦恢复后：重连 realtime、REST 补最新消息。
  /// 用户正在上滑看历史时只补数据，不强制跳到最新。
  Future<void> _syncLatestOnForeground() async {
    if (!mounted || !_bootstrapped || _loading || _sending || _uploading) {
      return;
    }
    final now = DateTime.now();
    if (_lastForegroundSyncAt != null &&
        now.difference(_lastForegroundSyncAt!) <
            const Duration(milliseconds: 800)) {
      return;
    }
    if (_foregroundSyncRunning) return;
    _lastForegroundSyncAt = now;
    _foregroundSyncRunning = true;
    // 不要用还原后的像素重新冻结：Windows 还原窗口时 reverse 列表会先跳到
    // 历史方向，再冻就会把「贴底」误判成「在看历史」，会话被往上拽。
    final locating = _locatedMode || _effectiveFocusMessageId > 0;
    final browsingHistory = _isBrowsingHistory;
    final nearBottom =
        !browsingHistory &&
        !locating &&
        _hasStableChatViewport &&
        _rawPixelsNearLatest;
    final shouldStick =
        !locating &&
        !browsingHistory &&
        (_pendingStickBottomAfterForeground || nearBottom);
    try {
      await _realtime.connect();
      if (!mounted) return;
      if (shouldStick) {
        _clearStableHistoryViewport();
        _forceLatestMode = true;
        _enterStickBottomPending = true;
      } else if (browsingHistory) {
        _historyViewportFrozen = true;
        _stableAwayFromLatest = true;
        _pendingStickBottomAfterForeground = false;
      }
      await _load(silent: true);
      if (!mounted) return;
      if (shouldStick && !_shouldAnchorMessagesAtTop) {
        _pendingStickBottomAfterForeground = false;
        _scrollBottom(force: true, gentle: false);
      } else {
        // 看历史时清掉误挂起的贴底标记，避免后续仍被拉到底。
        _pendingStickBottomAfterForeground = false;
        if (browsingHistory) {
          _restoreHistoryViewportAfterForeground();
        }
      }
      if (widget.autoMarkRead && shouldStick) {
        unawaited(_markReadIfNeeded());
      }
      if (_isPrivate) {
        unawaited(_refreshPeerReadFromServer());
      }
    } catch (_) {
      // 补同步失败不打断会话；下次前台/实时事件仍可重试。
    } finally {
      _foregroundSyncRunning = false;
    }
  }

  Future<void> _reconnectRealtimeOnForeground() async {
    try {
      await _realtime.connect();
    } catch (_) {}
  }

  @override
  void dispose() {
    _loadGeneration++;
    _replySlaReloadDebounce?.cancel();
    _replySlaTicker?.cancel();
    if (isDesktopCommOnly) {
      clearDesktopScreenshotHotkey(_onWindowsHotkeyPressed);
    }
    WidgetsBinding.instance.removeObserver(this);
    ChatForegroundSync.removeListener(_onChatForegroundResumed);
    ChatForegroundSync.removePauseListener(_onChatForegroundPaused);
    DesktopComposerFocus.removeListener(_focusDesktopComposerIfActive);
    ChatFileUploadCoordinator.instance.removeListener(_onFileUploadUpdate);
    userAvatarRefresh.removeListener(_onSelfAvatarUpdated);
    MeetingLiveController.instance.active.removeListener(
      _onMeetingLiveActiveChanged,
    );
    _rtRefreshDebounce?.cancel();
    _rtSub?.cancel();
    _onlineSub?.cancel();
    _recordTicker?.cancel();
    _highlightTimer?.cancel();
    _inputController.removeListener(_onComposeInputChanged);
    _inputFocusNode.removeListener(_onInputFocusChanged);
    _persistComposeDraft(flush: true);
    _inputFocusNode.dispose();
    _atFilterNotifier?.dispose();
    _desktopAtScroll.dispose();
    _desktopAtRevision.dispose();
    if (_recording) {
      unawaited(NativeAudioRecorder.instance.cancel());
    }
    unawaited(ChatVoicePlayer.instance.stop());
    _inputController.dispose();
    _scrollController.dispose();
    _headerDividerVisible.dispose();
    // 关闭本页 HTTP client，打断未完成请求并释放连接，减轻频繁切会话时的连接压力。
    _service.close();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    _scheduleUnreadVisibilityCheck();
    _scheduleReplySlaVisibilityCheck();
    if (_isBackgroundLayoutNoise) {
      // 最小化/视口被夹扁才冻滚动；仅切软件失焦时的 pixels 抖动不要当成在看历史。
      if (_foregroundPauseWasObscured || !_hasStableChatViewport) {
        if (!_historyViewportFrozen && !_locatedMode) {
          _freezeHistoryViewportForBackground();
        }
        if (_pendingStickBottomAfterForeground &&
            !_historyViewportFrozen &&
            !_rawPixelsNearLatest) {
          _scrollBottom(force: true, gentle: true);
        }
      }
      return;
    }
    if (_historyViewportFrozen) {
      // 只有用户真的在滚，才解除冻结；还原窗口造成的 pixels 变化不能解冻。
      if (_userScrollActive && !_rawPixelsNearLatest) {
        _historyViewportFrozen = false;
      } else {
        return;
      }
    }
    final viewportUnstable = pos.viewportDimension <= 80;
    final jumpedAway = _looksLikeUnsolicitedHistoryJump;
    if (viewportUnstable || _looksLikeBackgroundScrollClamp || jumpedAway) {
      if (_enterStickBottomPending || _forceLatestMode) {
        return;
      }
      _freezeHistoryViewportForBackground();
      if (jumpedAway && !_historyViewportFrozen && !_locatedMode) {
        _pendingStickBottomAfterForeground = true;
        _scrollBottom(force: true, gentle: true);
      }
      return;
    }
    // 定位动画期间不要补历史、不要改贴底状态，否则会和 ensureVisible 对拉。
    if (_messageLocateSettling) {
      if (pos.pixels > 72) {
        _enterStickBottomPending = false;
      }
      return;
    }
    // 用户已上滑离开最新端时，清掉进会话贴底标记，避免后续补历史被拽回底部。
    if (pos.pixels > 72) {
      _enterStickBottomPending = false;
      _captureStableHistoryViewport();
    }
    // reverse 列表：scroll≈0 为最新消息（靠近输入框），maxScrollExtent 为历史方向。
    // PC 宽屏 shrinkWrap 时，消息未撑满视口会出现 maxScrollExtent≈0，
    // 此时仍应自动拉更早消息，不能只依赖「滑到顶」。
    // 注意：加载历史时不要 return，否则定位模式下无法继续触发「加载更新」。
    if (!_loadingOlder &&
        !_olderScrollRestorePending &&
        _shouldAutoloadOlder(pos)) {
      unawaited(_loadOlder());
    }
    if (_shouldAutoloadNewer(pos)) {
      unawaited(_loadNewer());
    }
    // 手指拖动或惯性滑动期间不刷新 UI，避免滚动中 setState 导致卡顿。
    if (!_userScrollActive) {
      _updateStickBottomState();
    }
  }

  /// 定位模式下滑向更新端时自动续拉（需用户已滚动，避免定位落地后连拉到最新）。
  bool _shouldAutoloadNewer(ScrollPosition pos) {
    if (!_locatedMode || !_hasNewer || _loadingNewer) return false;
    if (_messageLocateSettling || !_userInteractedWithScroll) return false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs < _newerLoadCooldownUntilMs) return false;
    return pos.pixels <= 72;
  }

  /// 是否应自动加载更早消息（含：已顶到历史端 / 列表尚未撑满视口）。
  bool _shouldAutoloadOlder(ScrollPosition pos) {
    if (!_hasMore ||
        _loadingOlder ||
        _olderScrollRestorePending ||
        !_hasStableChatViewport ||
        _historyViewportFrozen ||
        _messageLocateSettling) {
      return false;
    }
    // 还原窗口时的程序化滚动不要去补历史（ensureVisible 会把会话往上拽）。
    // 最小化前贴底时仍允许续拉填满视口，且走贴底分支。
    if (_isBackgroundLayoutNoise && !_pendingStickBottomAfterForeground) {
      return false;
    }
    if (_looksLikeUnsolicitedHistoryJump) return false;
    // 定位落地后未动手滚动前不要自动补历史，否则 prepend 会把视口拽来拽去。
    if (_locatedMode && !_userInteractedWithScroll) return false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs < _olderLoadCooldownUntilMs) return false;
    // 内容撑不满：无法靠「滑到顶」触发，直接续拉。
    if (pos.maxScrollExtent <= 24) return true;
    final edge = _ChatScrollMetrics.fromListViewport(
      pos.viewportDimension,
    ).prefetchLead;
    return pos.pixels >= pos.maxScrollExtent - edge;
  }

  void _scheduleAutoloadOlderToFill({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || attempt > 12) return;
      if (!_scrollController.hasClients) {
        _scheduleAutoloadOlderToFill(attempt: attempt + 1);
        return;
      }
      if (!_shouldAutoloadOlder(_scrollController.position)) return;
      unawaited(
        _loadOlder().whenComplete(() {
          if (!mounted) return;
          _scheduleAutoloadOlderToFill();
        }),
      );
    });
  }

  /// 鼠标滚轮 / 触控板：上滑加载历史，下滑（定位模式）加载更新消息。
  void _onMessageListPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_scrollController.hasClients) return;
    _lastPointerSignalScrollAt = DateTime.now();
    _userInteractedWithScroll = true;
    _enterStickBottomPending = false;
    final pos = _scrollController.position;
    // reverse 列表：dy<0 朝历史；dy>0 朝更新。
    if (event.scrollDelta.dy < 0) {
      _lastUserScrollTowardLatestAt = null;
      if (!_hasMore || _loadingOlder || _olderScrollRestorePending) return;
      if (DateTime.now().millisecondsSinceEpoch < _olderLoadCooldownUntilMs) {
        return;
      }
      final edge = _ChatScrollMetrics.fromListViewport(
        pos.viewportDimension,
      ).prefetchLead;
      if (pos.maxScrollExtent <= 24 ||
          pos.pixels >= pos.maxScrollExtent - edge) {
        unawaited(_loadOlder());
      }
      return;
    }
    if (event.scrollDelta.dy > 0) {
      _lastUserScrollTowardLatestAt = DateTime.now();
    }
    if (event.scrollDelta.dy > 0 && _shouldAutoloadNewer(pos)) {
      unawaited(_loadNewer());
    }
  }

  int get _newestMessageId {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final id = _messages[i].id;
      if (id > 0) return id;
    }
    return 0;
  }

  void _updateStickBottomState() {
    if (_locatedMode) {
      if (_pendingNewMessageCount != 0 || _awayFromLatest) {
        setState(() {
          _pendingNewMessageCount = 0;
          _awayFromLatest = false;
        });
      }
      return;
    }
    if (!_hasStableChatViewport) {
      _freezeHistoryViewportForBackground();
      return;
    }
    if (_isBackgroundLayoutNoise) return;
    if (_looksLikeUnsolicitedHistoryJump) {
      _pendingStickBottomAfterForeground = true;
      return;
    }
    if (_historyViewportFrozen) return;
    if (_looksLikeBackgroundScrollClamp) {
      _freezeHistoryViewportForBackground();
      return;
    }
    _captureStableHistoryViewport();
    final near = _isNearBottom;
    final away = _isScrolledAwayFromLatest;
    var nextPending = _pendingNewMessageCount;
    if (near) {
      _bottomAnchorMessageId = _newestMessageId;
      nextPending = 0;
    } else {
      if (_wasNearBottom) {
        _bottomAnchorMessageId = _newestMessageId;
      }
      final anchor = _bottomAnchorMessageId;
      if (anchor > 0) {
        nextPending = _messages.where((m) => m.id > anchor).length;
      }
    }
    _wasNearBottom = near;
    if (_awayFromLatest != away || _pendingNewMessageCount != nextPending) {
      setState(() {
        _awayFromLatest = away;
        _pendingNewMessageCount = nextPending;
      });
    }
  }

  void _recountPendingNewMessages() {
    if (_locatedMode || _isNearBottom) return;
    final anchor = _bottomAnchorMessageId;
    if (anchor <= 0) return;
    final count = _messages.where((m) => m.id > anchor).length;
    if (count == _pendingNewMessageCount && _awayFromLatest) return;
    setState(() {
      _pendingNewMessageCount = count;
      _awayFromLatest = true;
    });
  }

  void _clearPendingNewMessages() {
    _bottomAnchorMessageId = _newestMessageId;
    _pendingNewMessageCount = 0;
    _awayFromLatest = false;
    _wasNearBottom = true;
    _clearStableHistoryViewport();
  }

  void _rememberCachedMessages() {
    final id = _conversation?.id ?? 0;
    if (id <= 0 || _messages.isEmpty) return;
    ChatMessageCache.instance.put(id, _messages);
  }

  void _flushDeferredRealtimePaint() {
    if (!_realtimePaintDeferred) return;
    _realtimePaintDeferred = false;
    if (!mounted) return;
    setState(() {});
    if (_isBrowsingHistory || !_isNearBottom) return;
    if (windowsTrayIsWindowInactive()) {
      _pendingStickBottomAfterForeground = true;
    } else {
      _scrollToPreferredAnchor(gentle: true);
    }
    unawaited(_markReadIfNeeded());
  }

  Future<void> _jumpToPendingMessages() async {
    if (_locatedMode) {
      await _jumpToLatest();
      return;
    }
    setState(_clearPendingNewMessages);
    _scrollBottom(animated: true, force: true);
    _userInteractedWithScroll = true;
    unawaited(_markReadIfNeeded());
  }

  Future<void> _bootRealtime() async {
    try {
      await _realtime.connect();
      if (_isPrivate) {
        _onlineSub = _realtime.trackOnlineUsers((ids) {
          final peerId = _conversation?.peerUserId ?? 0;
          final online = peerId > 0 && ids.contains(peerId);
          if (!mounted || _peerOnline == online) return;
          setState(() => _peerOnline = online);
          if (online) unawaited(_refreshPeerReadFromServer());
        });
        unawaited(_realtime.refreshOnlinePresence());
      }
      _rtSub = _realtime.events.listen(_onRealtimeEvent);
    } catch (_) {}
  }

  void _onRealtimeEvent(ConversationRealtimeEvent event) {
    if (event.type == 'im_status') {
      _applyPeerImStatusEvent(event);
      return;
    }
    final convId = _conversation?.id ?? 0;
    if (convId <= 0) return;
    if (event.conversationId != null && event.conversationId != convId) return;
    if (event.type == 'reply_sla_changed') {
      _scheduleReplySlaReload();
      return;
    }
    if (event.type == 'conversation_updated' &&
        event.raw['groupTypeChanged'] == true) {
      unawaited(_refreshConversationKind());
      return;
    }

    var handled = false;

    if (event.type == 'message' || event.type == 'system_flow') {
      handled = _appendRealtimeMessage(event);
    } else if (event.type == 'message_recalled') {
      handled = _patchRecalledMessage(event);
    } else if (event.type == 'message_updated') {
      handled = _patchUpdatedMessage(event);
    } else if (event.type == 'message_deleted') {
      handled = _removeDeletedMessage(event);
    } else if (event.type == 'message_pinned' ||
        event.type == 'message_unpinned') {
      handled = _applyPinnedMessagesEvent(event);
    } else if (event.type == 'read') {
      handled = _handleReadEvent(event);
    }

    if (!handled) {
      _scheduleRealtimeRefresh();
    }
  }

  Future<void> _refreshConversationKind() async {
    final id = _conversation?.id ?? 0;
    if (id <= 0) return;
    try {
      final fresh = await _service.fetchConversation(id);
      if (fresh == null || !mounted || (_conversation?.id ?? 0) != id) return;
      setState(() {
        final current = _conversation;
        if (current == null) return;
        _conversation = ConversationInboxRealtime.copyConversation(
          current,
          kind: fresh.kind,
          replySla: fresh.replySla,
          muted: fresh.muted,
        );
      });
      _scheduleReplySlaReload();
    } catch (_) {}
  }

  void _applyPeerImStatusEvent(ConversationRealtimeEvent event) {
    if (!_isPrivate || !mounted) return;
    final conv = _conversation;
    if (conv == null || conv.isSelfMemo) return;
    final userId = (event.raw['userId'] as num?)?.toInt() ?? 0;
    final peerId = conv.peerUserId ?? 0;
    if (userId <= 0 || peerId <= 0 || userId != peerId) return;
    final parsed = ImUserStatusCatalog.parse(
      status: event.raw['status']?.toString(),
      text: event.raw['text']?.toString(),
      icon: event.raw['icon']?.toString(),
      color: event.raw['color']?.toString(),
    );
    if (parsed.key == conv.peerImStatus &&
        parsed.text == conv.peerImStatusText &&
        parsed.icon == conv.peerImStatusIcon &&
        parsed.color == conv.peerImStatusColor) {
      return;
    }
    setState(() {
      _conversation = ConversationInboxRealtime.copyConversation(
        conv,
        peerImStatus: parsed.key,
        peerImStatusText: parsed.text,
        peerImStatusIcon: parsed.icon,
        peerImStatusColor: parsed.color,
      );
    });
  }

  bool _applyPinnedMessagesEvent(ConversationRealtimeEvent event) {
    final rawItems = event.raw['items'];
    if (rawItems is! List) {
      unawaited(_refreshPinnedMessages());
      return true;
    }
    final items = rawItems
        .whereType<Map>()
        .map((e) => _service.mapPinnedMessage(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    if (!mounted) return true;
    setState(() {
      _pinnedMessages = items;
      if (items.length <= 1) _pinnedExpanded = false;
    });
    return true;
  }

  void _insertLiveMessage(NativeChatMessage msg) {
    if (!isDesktopCommOnly || (_messages.isNotEmpty && msg.id <= _messages.last.id)) {
      _messages = _mergeMessages(_messages, [msg]);
      return;
    }
    final oldLength = _messages.length;
    _messages = appendDesktopMessage(
      _messages,
      msg,
      canRoll: oldLength >= desktopMessageHighWater &&
          !_locatedMode && !_locating && !_hasNewer &&
          !_loadingOlder && !_loadingNewer && !_olderScrollRestorePending &&
          !_messageMultiSelectMode && !_userScrollActive &&
          _highlightMessageId == null && _scrollRestoreAnchorId == null &&
          (_sessionUnreadCount == 0 || _unreadJumpDismissed) &&
          _hasStableChatViewport && !_isBrowsingHistory && _isNearBottom,
    );
    if (_messages.length < oldLength) {
      _hasMore = true;
      _scrollRestoreKeys.removeWhere((id, _) => id < _messages.first.id);
    }
  }

  bool _appendRealtimeMessage(ConversationRealtimeEvent event) {
    final raw = event.raw['message'];
    if (raw is! Map<String, dynamic>) return false;
    final msg = _service.mapMessage(raw);
    if (msg.id <= 0) return false;
    if ((!isDesktopCommOnly || _messages.isEmpty || msg.id <= _messages.last.id) &&
        _messages.any((m) => m.id == msg.id)) {
      return true;
    }

    final stickBottom = !_isBrowsingHistory && _isNearBottom;
    final prevNewestId = _newestMessageId;
    void apply() {
      _insertLiveMessage(msg);
      if (stickBottom) {
        _clearPendingNewMessages();
      } else {
        if (_bottomAnchorMessageId <= 0) {
          _bottomAnchorMessageId = prevNewestId;
        }
        _pendingNewMessageCount = _messages
            .where((m) => m.id > _bottomAnchorMessageId)
            .length;
      }
    }

    if (_userScrollActive) {
      apply();
      _realtimePaintDeferred = true;
      _rememberCachedMessages();
    } else {
      setState(apply);
      _rememberCachedMessages();
    }
    if (_userScrollActive) {
      if (_isPrivate && msg.senderUserId != widget.session.userId) {
        unawaited(_refreshPeerReadFromServer());
      }
      _maybePlayIncomingEgg(msg);
      return true;
    }
    if (stickBottom) {
      // 最小化/失焦时 gentle 贴底常空跑；记下来等恢复前台再强制滚到底。
      if (windowsTrayIsWindowInactive()) {
        _pendingStickBottomAfterForeground = true;
      } else {
        _scrollToPreferredAnchor(gentle: true);
      }
      // 只有正在看本会话且贴在最新端时才标已读；看历史/后台 keep-alive 不标。
      unawaited(_markReadIfNeeded());
    }
    if (_isPrivate && msg.senderUserId != widget.session.userId) {
      unawaited(_refreshPeerReadFromServer());
    }
    _maybePlayIncomingEgg(msg);
    return true;
  }

  Future<void> _maybePlayIncomingEgg(NativeChatMessage message) async {
    if (!_supportsMobileEggs ||
        message.senderUserId == widget.session.userId ||
        message.kind.toUpperCase() != 'TEXT' ||
        !_canPlayChatEffect) {
      return;
    }
    final effectOverlay = Overlay.maybeOf(context, rootOverlay: true);
    if (effectOverlay == null) return;
    await _ensureEggSettings();
    if (!ImEggSettings.instance.activeReceiverEnabled) return;
    final effect = matchImEggEffect(message.bodyText);
    if (effect == null) return;
    final conversationId = _conversation?.id ?? 0;
    if (!ImEggPlaybackStore.allowEffect(
      userId: widget.session.userId,
      conversationId: conversationId,
      maxPer10Minutes: ImEggSettings.instance.maxPer10Minutes,
    )) {
      return;
    }
    final shouldPlay = await ImEggPlaybackStore.markPlayed(
      userId: widget.session.userId,
      conversationId: conversationId,
      messageId: message.id,
    );
    if (!shouldPlay || _conversation?.id != conversationId) {
      return;
    }
    if (!effectOverlay.mounted || !_canPlayChatEffect) return;
    showImEggEffectOnOverlay(effectOverlay, effect, seed: message.id);
  }

  bool get _canPlayChatEffect =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  bool get _supportsMobileEggs =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  Future<void> _ensureEggSettings() => ImEggSettings.instance.ensureLoaded(
    apiBase: widget.session.apiBase,
    token: widget.session.token,
  );

  Future<void> _replayLatestUnreadEgg(
    List<NativeChatMessage> messages,
    int conversationId,
  ) async {
    if (!_supportsMobileEggs) return;
    final effectOverlay = Overlay.maybeOf(context, rootOverlay: true);
    if (effectOverlay == null) return;
    await _ensureEggSettings();
    if (!ImEggSettings.instance.replayLatestOnOpen ||
        !ImEggSettings.instance.activeReceiverEnabled) {
      return;
    }
    if (_sessionUnreadCount <= 0 || _firstUnreadMessageId <= 0) return;
    final candidates = messages
        .where(
          (message) =>
              message.id >= _firstUnreadMessageId &&
              message.senderUserId != widget.session.userId &&
              message.kind.toUpperCase() == 'TEXT' &&
              matchImEggEffect(message.bodyText) != null,
        )
        .toList(growable: false);
    if (candidates.isEmpty) return;
    final latest = candidates.last;
    final lastPlayed = await ImEggPlaybackStore.lastPlayedId(
      widget.session.userId,
      conversationId,
    );
    if (latest.id <= lastPlayed ||
        !mounted ||
        _conversation?.id != conversationId) {
      return;
    }
    if (!_canPlayChatEffect ||
        !ImEggPlaybackStore.allowEffect(
          userId: widget.session.userId,
          conversationId: conversationId,
          maxPer10Minutes: ImEggSettings.instance.maxPer10Minutes,
        )) {
      return;
    }
    final effect = matchImEggEffect(latest.bodyText);
    if (effect == null) return;
    final shouldPlay = await ImEggPlaybackStore.markPlayed(
      userId: widget.session.userId,
      conversationId: conversationId,
      messageId: latest.id,
    );
    if (!shouldPlay || _conversation?.id != conversationId) {
      return;
    }
    if (!effectOverlay.mounted || !_canPlayChatEffect) return;
    showImEggEffectOnOverlay(effectOverlay, effect, seed: latest.id);
  }

  bool _patchRecalledMessage(ConversationRealtimeEvent event) {
    final recallId =
        (event.raw['messageId'] as num?)?.toInt() ??
        ((event.raw['message'] is Map<String, dynamic>)
            ? ((event.raw['message'] as Map<String, dynamic>)['id'] as num?)
                  ?.toInt()
            : null);
    if (recallId == null || recallId <= 0) return false;
    final index = _messages.indexWhere((m) => m.id == recallId);
    if (index < 0) return false;
    final preview = (event.raw['preview'] ?? '').toString();
    final recalledByName =
        (event.raw['recalledByDisplayName'] ??
                event.raw['recalledByName'] ??
                '')
            .toString()
            .trim();
    final old = _messages[index];
    final mine = old.senderUserId == widget.session.userId;
    final who = mine
        ? '你'
        : (recalledByName.isNotEmpty ? recalledByName : old.senderName);
    final text = preview.contains('撤回')
        ? preview
        : '${who.isEmpty ? '对方' : who}撤回了一条消息';
    setState(() {
      final next = List<NativeChatMessage>.from(_messages);
      next[index] = NativeChatMessage(
        id: old.id,
        senderUserId: old.senderUserId,
        senderName: old.senderName,
        kind: 'SYSTEM',
        bodyText: text,
        createdAt: old.createdAt,
        payload: old.payload,
        peerRead: old.peerRead,
      );
      _messages = next;
    });
    return true;
  }

  bool _patchUpdatedMessage(ConversationRealtimeEvent event) {
    final raw = event.raw['message'];
    if (raw is! Map<String, dynamic>) return false;
    final msg = _service.mapMessage(raw);
    if (msg.id <= 0) return false;
    final index = _messages.indexWhere((m) => m.id == msg.id);
    if (index < 0) return false;
    setState(() {
      final next = List<NativeChatMessage>.from(_messages);
      next[index] = msg;
      _messages = next;
    });
    return true;
  }

  bool _removeDeletedMessage(ConversationRealtimeEvent event) {
    final mid =
        (event.raw['messageId'] as num?)?.toInt() ??
        ((event.raw['message'] is Map<String, dynamic>)
            ? ((event.raw['message'] as Map<String, dynamic>)['id'] as num?)
                  ?.toInt()
            : null);
    if (mid == null || mid <= 0) return false;
    if (!_messages.any((m) => m.id == mid)) return false;
    setState(() => _messages = _messages.where((m) => m.id != mid).toList());
    return true;
  }

  bool _handleReadEvent(ConversationRealtimeEvent event) {
    final userId = _realtimeInt(event.raw['userId']);
    if (userId <= 0 || userId == widget.session.userId) return true;
    final lastRead = _realtimeInt(
      event.raw['lastReadMessageId'] ??
          event.raw['readMessageId'] ??
          event.raw['messageId'],
    );
    if (lastRead <= 0) {
      // 实时包缺字段时回源校验，避免一直停在「未读」。
      unawaited(_refreshPeerReadFromServer());
      return true;
    }
    _applyPeerLastRead(lastRead);
    return true;
  }

  /// 实时/JSON 字段兼容 num / 数字字符串。
  int _realtimeInt(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    return 0;
  }

  /// 仅依据服务端返回的 peerLastReadMessageId 推进「已读」状态。
  /// 不再因为对方仅仅在线（presence）就假设其已读，避免对方尚未进入会话
  /// 却在发送方界面显示「已读」的 bug。
  void _applyPeerLastRead(int lastRead) {
    if (lastRead <= _peerLastReadMessageId) return;
    setState(() {
      _peerLastReadMessageId = lastRead;
      _messages = _messages
          .map(
            (m) => NativeChatMessage(
              id: m.id,
              senderUserId: m.senderUserId,
              senderName: m.senderName,
              kind: m.kind,
              bodyText: m.bodyText,
              createdAt: m.createdAt,
              payload: m.payload,
              peerRead: m.id <= _peerLastReadMessageId || m.peerRead,
              senderAvatarPreset: m.senderAvatarPreset,
              senderAvatarObjectKey: m.senderAvatarObjectKey,
            ),
          )
          .toList(growable: false);
    });
  }

  Future<void> _refreshPeerReadFromServer() async {
    final conv = _conversation;
    if (conv == null || !_isPrivate) return;
    try {
      final page = await _service.fetchMessagePage(conv.id, size: 1);
      final lastRead = page.peerLastReadMessageId ?? 0;
      if (!mounted || lastRead <= 0) return;
      _applyPeerLastRead(lastRead);
    } catch (_) {}
  }

  Future<void> _openChatVideo(Map<String, dynamic>? payload) async {
    // 点开视频即视为已读会话（避免定位进会话 / 未贴底时漏报已读，发送方一直「未读」）。
    unawaited(_markReadIfNeeded());
    if (!mounted) return;
    await showChatVideoPlayer(context, service: _service, payload: payload);
  }

  Future<void> _markReadIfNeeded() async {
    if (!_canMarkReadNow) return;
    // PC 最小化/失焦/托盘时禁止已读上报，保持未读并驱动托盘闪烁。
    if (windowsTrayIsWindowInactive()) return;
    final conv = _conversation;
    if (conv == null) return;
    final newest = _newestMessageId;
    if (newest <= 0 || newest <= _lastMarkedReadNewestId) return;
    print(
      '[ChatRead] mark conv=${conv.id} newest=$newest '
      'auto=${widget.autoMarkRead} scroll=$_userInteractedWithScroll',
    );
    await _service.markConversationRead(conv.id);
    _lastMarkedReadNewestId = newest;
    widget.onConversationRead?.call(conv.id);
  }

  /// 仅当前真正正在看该会话（autoMarkRead=true）时才允许标已读。
  /// 不能用 `_userInteractedWithScroll` 放行：双栏 keep-alive 的后台会话
  /// 若曾滚过，会在用户已回列表时仍把新消息标成已读。
  bool get _canMarkReadNow =>
      !windowsTrayIsWindowInactive() && widget.autoMarkRead;

  bool get _mediaBusy => _uploading;

  bool get _supportsDesktopFileDrop => isDesktopCommOnly || kIsWeb;

  /// 列表是 reverse 的：离最旧一端还有距离，说明有消息滚到了标题栏下面。
  void _syncHeaderDivider(ScrollMetrics metrics) {
    if (isDesktopCommOnly || metrics.axis != Axis.vertical) return;
    _headerDividerVisible.value = metrics.maxScrollExtent - metrics.pixels > 4;
  }

  Widget _buildScrollAwareHeaderDivider() {
    return ValueListenableBuilder<bool>(
      valueListenable: _headerDividerVisible,
      builder: (context, visible, _) => AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Container(
          height: 1,
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
    );
  }

  bool _onMessageListScroll(ScrollNotification notification) {
    if (notification.depth == 0) _syncHeaderDivider(notification.metrics);
    // 手指拖动 / 惯性：记为用户交互，并取消进会话贴底。
    if (notification is UserScrollNotification ||
        (notification is ScrollUpdateNotification &&
            notification.dragDetails != null)) {
      _userInteractedWithScroll = true;
      _enterStickBottomPending = false;
    }
    // PC 滚轮常无 dragDetails；必须有最近的 PointerScroll，才能当成用户滚动。
    // 否则 Windows 最小化/还原时 reverse 列表的程序化 delta 会被误判成上滑。
    if (isDesktopCommOnly &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails == null &&
        (notification.scrollDelta ?? 0).abs() > 0.5 &&
        _hasRecentPointerScroll) {
      _userInteractedWithScroll = true;
      _enterStickBottomPending = false;
    }
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      final scrollDelta = notification.scrollDelta ?? 0;
      // ScrollPosition 的 delta<0 表示 reverse 列表朝 pixels=0（最新端）移动。
      // 无 dragDetails 的 PC 滚轮方向已由 PointerSignal 记录，避免把最小化
      // 造成的程序化 clamp 误认成用户主动回到底部。
      if (scrollDelta < -0.5) {
        _lastUserScrollTowardLatestAt = DateTime.now();
      } else if (scrollDelta > 0.5) {
        _lastUserScrollTowardLatestAt = null;
      }
    }
    // 鼠标滚轮 / 触控板：用通知兜底触发历史/更新消息加载（不依赖 dragDetails）。
    if (notification is ScrollUpdateNotification ||
        notification is OverscrollNotification) {
      if (_scrollController.hasClients) {
        final pos = _scrollController.position;
        if (_shouldAutoloadOlder(pos)) {
          unawaited(_loadOlder());
        }
        if (_shouldAutoloadNewer(pos)) {
          unawaited(_loadNewer());
        }
      }
    }
    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      _scheduleUnreadVisibilityCheck();
    }
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _userScrollActive = true;
      }
    } else if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails != null) {
        _userScrollActive = true;
      }
    } else if (notification is UserScrollNotification) {
      if (notification.direction != ScrollDirection.idle) {
        _userScrollActive = true;
      }
    } else if (notification is ScrollEndNotification) {
      _userScrollActive = false;
      _flushDeferredRealtimePaint();
      if (!_isBackgroundLayoutNoise && !_looksLikeUnsolicitedHistoryJump) {
        _updateStickBottomState();
      }
      if (_canMarkReadNow && _isNearBottom) {
        unawaited(_markReadIfNeeded());
      }
    }
    return false;
  }

  bool get _hasRecentUserScrollTowardLatest {
    final at = _lastUserScrollTowardLatestAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < const Duration(milliseconds: 480);
  }

  bool get _hasRecentPointerScroll {
    final at = _lastPointerSignalScrollAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < const Duration(milliseconds: 480);
  }

  bool get _isForegroundSettling {
    final at = _foregroundRestoredAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < const Duration(milliseconds: 900);
  }

  /// 最小化收起、还原窗口、视口尚未铺开时的程序化滚动，不能当成用户上滑。
  bool get _isBackgroundLayoutNoise {
    if (windowsTrayIsWindowInactive()) return true;
    if (_backgroundLayoutActive) return true;
    if (_scrollController.hasClients &&
        _scrollController.position.viewportDimension <= 80) {
      return true;
    }
    return _isForegroundSettling &&
        !_userScrollActive &&
        !_hasRecentPointerScroll;
  }

  /// 贴在最新端时，缩小/还原窗口会把 reverse 列表一次性拽去历史。
  /// 没有滚轮/拖动就不能记成用户上滑，否则会补历史并把会话往上拽。
  bool get _looksLikeUnsolicitedHistoryJump {
    if (_locatedMode || _historyViewportFrozen) return false;
    if (!_scrollController.hasClients) return false;
    return chatForegroundJumpedAwayFromLatest(
      userScrolling: _userScrollActive || _hasRecentPointerScroll,
      wasAwayFromLatest: _stableAwayFromLatest,
      pixelsAwayFromLatest: _scrollController.position.pixels > 140,
    );
  }

  /// 最小化等后台场景会把 reverse 列表一下子夹到 0；用户自己滑回底部、
  /// 或点「回到最新」则不要当成夹死。
  bool get _looksLikeBackgroundScrollClamp {
    if (!_rawPixelsNearLatest) return false;
    if (_hasRecentUserScrollTowardLatest) return false;
    if (_enterStickBottomPending || _forceLatestMode) return false;
    return _stableAwayFromLatest || _stableHistoryPixels > 140;
  }

  bool get _rawPixelsNearLatest {
    if (!_scrollController.hasClients) return true;
    return _scrollController.position.pixels <= 72;
  }

  bool get _isNearBottom {
    // 冻结看历史时 pixels 可能已被夹到 0，不能当成贴底。
    if (_historyViewportFrozen) return false;
    // 最小化前贴在最新端：还原窗口时 pixels 会先跳到历史方向。
    if (_pendingStickBottomAfterForeground && !_stableAwayFromLatest) {
      return true;
    }
    return _rawPixelsNearLatest;
  }

  /// 上滑超过该阈值才显示「回到最新」，避免轻微滚动闪一下。
  bool get _isScrolledAwayFromLatest {
    if (_historyViewportFrozen) return true;
    if (!_scrollController.hasClients) return false;
    return _scrollController.position.pixels > 140;
  }

  bool get _hasStableChatViewport {
    if (!_scrollController.hasClients) return false;
    return _scrollController.position.viewportDimension > 80;
  }

  /// 用户正在看历史。最小化后 pixels 会被夹到 0，必须优先用冻结快照。
  bool get _isBrowsingHistory {
    if (_locatedMode) return false;
    // 最小化前贴在最新端：还原时列表会往上跳，不能当成在看历史。
    if (_pendingStickBottomAfterForeground && !_historyViewportFrozen) {
      return false;
    }
    if (_looksLikeUnsolicitedHistoryJump) return false;
    if (_historyViewportFrozen || _stableAwayFromLatest) return true;
    if (!_hasStableChatViewport) return false;
    return !_rawPixelsNearLatest &&
        (_isScrolledAwayFromLatest || _userInteractedWithScroll);
  }

  void _captureStableHistoryViewport({bool ignoreNoise = false}) {
    if (_historyViewportFrozen) return;
    if (!ignoreNoise && _isBackgroundLayoutNoise) return;
    if (!ignoreNoise && _looksLikeUnsolicitedHistoryJump) return;
    if (!_hasStableChatViewport) return;
    final away =
        !_rawPixelsNearLatest &&
        (_scrollController.position.pixels > 140 || _userInteractedWithScroll);
    _stableAwayFromLatest = away;
    if (!away) {
      _stableHistoryPixels = 0;
      _stableHistoryAnchorId = 0;
      return;
    }
    _stableHistoryPixels = _scrollController.position.pixels;
    _stableHistoryAnchorId =
        _topVisibleMessageId() ?? _bottomVisibleMessageId() ?? 0;
  }

  void _freezeHistoryViewportForBackground() {
    if (_locatedMode || _historyViewportFrozen) return;
    // 窗口正在收起时 pixels 已不可信，只用上一帧稳定快照。
    if (_hasStableChatViewport &&
        !windowsTrayIsWindowInactive() &&
        !_backgroundLayoutActive) {
      _captureStableHistoryViewport();
    }
    if (_stableAwayFromLatest ||
        _awayFromLatest ||
        _stableHistoryPixels > 140) {
      _historyViewportFrozen = true;
      _stableAwayFromLatest = true;
      _pendingStickBottomAfterForeground = false;
      if (_stableHistoryAnchorId > 0 && !_olderScrollRestorePending) {
        _scrollRestoreAnchorId = _stableHistoryAnchorId;
      }
    }
  }

  bool get _historyViewportUnchangedSinceSnapshot {
    if (!_hasStableChatViewport) return false;
    final saved = _stableHistoryPixels;
    if (saved <= 72) return false;
    return (_scrollController.position.pixels - saved).abs() <= 2.0;
  }

  void _clearStableHistoryViewport() {
    _stableAwayFromLatest = false;
    _stableHistoryPixels = 0;
    _stableHistoryAnchorId = 0;
    _historyViewportFrozen = false;
  }

  void _restoreHistoryViewportAfterForeground({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_stableAwayFromLatest && !_historyViewportFrozen) return;
      if (!_scrollController.hasClients || !_hasStableChatViewport) {
        if (attempt < 16) {
          _restoreHistoryViewportAfterForeground(attempt: attempt + 1);
        }
        return;
      }
      final anchorId = _stableHistoryAnchorId;
      if (anchorId > 0) {
        final ctx = _scrollRestoreKeys[anchorId]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.08,
            duration: Duration.zero,
          );
          _finishHistoryViewportRestore();
          return;
        }
        final entries = _buildListEntries();
        final listIndex = _listIndexForMessageId(anchorId, entries);
        if (listIndex != null) {
          _scrollToListIndex(listIndex, entries);
          _finishHistoryViewportRestore();
          return;
        }
      }
      final pixels = _stableHistoryPixels;
      if (pixels > 72) {
        final max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(pixels.clamp(0.0, max));
        _finishHistoryViewportRestore();
        return;
      }
      if (attempt < 16) {
        _restoreHistoryViewportAfterForeground(attempt: attempt + 1);
        return;
      }
      // 视口始终没落地也不要贴底；保持冻结直到用户自己滚动。
    });
  }

  void _finishHistoryViewportRestore() {
    if (_rawPixelsNearLatest && _stableHistoryPixels > 72) {
      _historyViewportFrozen = true;
      _stableAwayFromLatest = true;
      return;
    }
    _historyViewportFrozen = false;
    _captureStableHistoryViewport();
    _updateStickBottomState();
  }

  int get _listFooterCount => (_locatedMode && _hasNewer) ? 1 : 0;

  /// reverse 列表视觉顶部：加载更早消息入口（对齐 admin-web）。
  int get _listHeaderCount => _hasMore ? 1 : 0;

  _ChatListEntry? _entryForListIndex(int index, List<_ChatListEntry> entries) {
    final footer = _listFooterCount;
    final header = _listHeaderCount;
    if (footer > 0 && index == 0) return null;
    final contentCount = entries.length + footer;
    if (header > 0 && index >= contentCount) return null;
    final adj = index - footer;
    final entryIndex = entries.length - 1 - adj;
    if (entryIndex < 0 || entryIndex >= entries.length) return null;
    return entries[entryIndex];
  }

  ScrollPhysics _chatListScrollPhysics(_ChatScrollMetrics metrics) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return AlwaysScrollableScrollPhysics(
          parent: _ChatScrollPhysics(
            flingVelocityCap: metrics.maxFlingVelocity,
            dragDampingFactor: metrics.dragDamping,
            parent: const BouncingScrollPhysics(),
          ),
        );
      default:
        return AlwaysScrollableScrollPhysics(
          parent: _ChatScrollPhysics(
            flingVelocityCap: metrics.maxFlingVelocity,
            dragDampingFactor: metrics.dragDamping,
            parent: const ClampingScrollPhysics(),
          ),
        );
    }
  }

  _ChatScrollMetrics _scrollMetricsForScreen() {
    if (!mounted) {
      return _ChatScrollMetrics.fromScreenHeight(780);
    }
    return _ChatScrollMetrics.fromScreenHeight(
      MediaQuery.sizeOf(context).height,
    );
  }

  int? _listIndexForMessageId(int messageId, List<_ChatListEntry> entries) {
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].message?.id == messageId ||
          entries[i].imageGroup.any((m) => m.id == messageId)) {
        return _listFooterCount + (entries.length - 1 - i);
      }
    }
    return null;
  }

  int? _findMessageListChildIndex(Key key) {
    final entries = _buildListEntries();
    if (key is ValueKey<int>) {
      return _listIndexForMessageId(key.value, entries);
    }
    if (key is ValueKey<String>) {
      final value = key.value;
      if (value.startsWith('day-')) {
        final label = value.substring(4);
        for (var i = 0; i < entries.length; i++) {
          if (entries[i].dividerLabel == label) {
            return _listFooterCount + (entries.length - 1 - i);
          }
        }
      }
    }
    return null;
  }

  void _scrollToListIndex(int listIndex, List<_ChatListEntry> entries) {
    if (!_scrollController.hasClients) return;
    final total = entries.length + _listFooterCount + _listHeaderCount;
    if (total <= 1 || listIndex < 0 || listIndex >= total) return;
    final max = _scrollController.position.maxScrollExtent;
    final ratio = listIndex / (total - 1);
    _scrollController.jumpTo((max * ratio).clamp(0.0, max));
  }

  /// reverse 列表下默认最新消息贴底，无需再滚到 maxScrollExtent。
  bool get _shouldAnchorMessagesAtTop => false;

  /// 当前应生效的定位消息；「回到最新」后抑制旧 focus。
  int get _effectiveFocusMessageId {
    if (_forceLatestMode) return 0;
    final focusId = widget.focusMessageId ?? 0;
    if (focusId > 0 && focusId == _suppressedFocusMessageId) return 0;
    return focusId;
  }

  bool get _shouldStickToLatestOnLoad {
    if (_locatedMode) return false;
    if (_effectiveFocusMessageId > 0) return false;
    // 用户已上滑看历史时，静默补拉不要强行贴底。
    if (_isBrowsingHistory) {
      return false;
    }
    return _enterStickBottomPending || _isNearBottom;
  }

  void _scrollToLatestOnEnter() {
    if (_locatedMode) return;
    if (_enterStickBottomPending) {
      _clearStableHistoryViewport();
    } else if (_historyViewportFrozen) {
      return;
    }
    setState(_clearPendingNewMessages);
    _ensureScrolledToBottom(attempt: 0);
  }

  /// reverse 列表进入时 scroll=0 即最新；仅图片/GIF 撑高后再补一次。
  void _ensureScrolledToBottom({required int attempt}) {
    if (!mounted || _locatedMode) return;
    if (_historyViewportFrozen && !_enterStickBottomPending) {
      _enterStickBottomPending = false;
      return;
    }
    if (_enterStickBottomPending && _historyViewportFrozen) {
      _clearStableHistoryViewport();
    }
    if (_userInteractedWithScroll && attempt > 0) {
      _enterStickBottomPending = false;
      return;
    }
    _scrollBottom(force: true, gentle: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _locatedMode) return;
      if (_userInteractedWithScroll && attempt > 0) {
        _enterStickBottomPending = false;
        return;
      }
      if (_isNearBottom || attempt >= 6) {
        _enterStickBottomPending = false;
        return;
      }
      final next = attempt + 1;
      final ms = next <= 2 ? 80 : 220;
      Future<void>.delayed(Duration(milliseconds: ms), () {
        if (!mounted || _locatedMode) return;
        _ensureScrolledToBottom(attempt: next);
      });
    });
  }

  void _scrollToPreferredAnchor({
    bool animated = false,
    bool force = false,
    bool gentle = false,
  }) {
    if (_shouldAnchorMessagesAtTop) {
      _scrollTop(animated: animated, force: force);
    } else {
      _scrollBottom(animated: animated, force: force, gentle: gentle);
    }
  }

  void _scrollTop({bool animated = false, bool force = false}) {
    if (_locatedMode && !force) return;
    final gen = ++_scrollBottomGen;

    void doScroll() {
      if (!mounted || gen != _scrollBottomGen) return;
      if (!_scrollController.hasClients) return;
      if (animated) {
        unawaited(
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _scrollController.jumpTo(0);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => doScroll());
  }

  bool _messagePeerRead(NativeChatMessage m) {
    if (m.peerRead) return true;
    if (_peerLastReadMessageId >= m.id) return true;
    return false;
  }

  Future<void> _refreshGroupReadMap(int conversationId) async {
    if (_isPrivate || conversationId <= 0) return;
    try {
      final rows = await _service.fetchGroupReadStatus(conversationId);
      if (!mounted) return;
      final next = <int, int>{};
      for (final row in rows) {
        final uid = (row['userId'] as num?)?.toInt() ?? 0;
        final lastRead =
            (row['lastReadMessageId'] as num?)?.toInt() ??
            (row['readMessageId'] as num?)?.toInt() ??
            (row['lastRead'] as num?)?.toInt() ??
            0;
        if (uid > 0 && uid != widget.session.userId && lastRead > 0) {
          next[uid] = lastRead;
        }
      }
      setState(() => _groupReadMap = next);
    } catch (_) {
      // Best effort only.
    }
  }

  List<Map<String, dynamic>> _groupReadPeers() {
    return _groupMembers
        .where((m) {
          final uid = (m['userId'] as num?)?.toInt() ?? 0;
          return uid > 0 && uid != widget.session.userId;
        })
        .toList(growable: false);
  }

  int _groupReadCountForMessage(int messageId) {
    if (messageId <= 0) return 0;
    var count = 0;
    for (final m in _groupReadPeers()) {
      final uid = (m['userId'] as num?)?.toInt() ?? 0;
      if ((_groupReadMap[uid] ?? 0) >= messageId) count += 1;
    }
    return count;
  }

  /// PC 端气泡悬停快捷磨砂浮条（引用 / 复制 / 转发 / 更多），一步直达高频操作。
  Widget _buildDesktopHoverActions(
    NativeChatMessage m,
    bool mine,
    void Function(Offset anchor) onOpenMore,
  ) {
    final canCopy = m.kind.toUpperCase() == 'TEXT' && !_isSystemKind(m.kind);
    final iconColor = DunesColors.resolve(context, DunesColors.text2);
    final accent = ImVisualTokens.accent(context);

    Widget btn({
      required IconData icon,
      required String tooltip,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 450),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          hoverColor: accent.withValues(alpha: 0.12),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 15, color: iconColor),
          ),
        ),
      );
    }

    return ImFrostedIsland(
      borderRadius: 999,
      blurSigma: 14,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(
            icon: Icons.format_quote_rounded,
            tooltip: '引用',
            onTap: () => _startQuote(m),
          ),
          if (canCopy)
            btn(
              icon: Icons.content_copy_rounded,
              tooltip: '复制',
              onTap: () => unawaited(_copyMessageText(_messageCopyText(m))),
            ),
          btn(
            icon: Icons.shortcut_rounded,
            tooltip: '转发',
            onTap: () => _forwardMessage(m),
          ),
          Builder(
            builder: (btnCtx) => btn(
              icon: Icons.more_horiz_rounded,
              tooltip: '更多',
              onTap: () {
                final box = btnCtx.findRenderObject() as RenderBox?;
                final pos = box != null
                    ? box.localToGlobal(
                        Offset(box.size.width / 2, box.size.height / 2),
                      )
                    : Offset.zero;
                onOpenMore(pos);
              },
            ),
          ),
        ],
      ),
    );
  }

  String? _groupReadLabelForMessage(
    NativeChatMessage message, {
    required bool mine,
  }) {
    if (_isPrivate || !mine || message.id <= 0) return null;
    final peers = _groupReadPeers();
    if (peers.isEmpty) return null;
    final count = _groupReadCountForMessage(message.id);
    if (count <= 0) return '未读';
    if (count >= peers.length) return '全部已读';
    return '$count人已读';
  }

  List<_ChatListEntry> _buildListEntries() {
    final lastId = _messages.isEmpty ? 0 : _messages.last.id;
    if (identical(_cachedListEntriesSource, _messages) &&
        _cachedListEntries != null &&
        _cachedListEntriesLen == _messages.length &&
        _cachedListEntriesLastId == lastId &&
        _cachedListEntriesMultiSelect == _messageMultiSelectMode) {
      return _cachedListEntries!;
    }
    final entries = <_ChatListEntry>[];
    String? lastDivider;
    for (var messageIndex = 0; messageIndex < _messages.length;) {
      final m = _messages[messageIndex];
      final label = InboxFormat.dayDividerLabel(m.createdAt);
      if (label != null && label != lastDivider) {
        entries.add(_ChatListEntry.divider(label));
        lastDivider = label;
      }
      final groupedImages = <NativeChatMessage>[m];
      final isImage = m.kind.toUpperCase() == 'IMAGE' && m.payload != null;
      final isNoCollapseImage =
          m.payload?['noCollapse'] == true || m.payload?['isSticker'] == true;
      final mediaGroupId = (m.payload?['mediaGroupId'] ?? '').toString().trim();
      if (isImage &&
          !isNoCollapseImage &&
          !_messageMultiSelectMode &&
          m.createdAt != null) {
        var nextIndex = messageIndex + 1;
        var previousAt = m.createdAt!;
        while (nextIndex < _messages.length) {
          final next = _messages[nextIndex];
          final nextAt = next.createdAt;
          final nextMediaGroupId = (next.payload?['mediaGroupId'] ?? '')
              .toString()
              .trim();
          if (next.kind.toUpperCase() != 'IMAGE' ||
              next.payload == null ||
              next.payload?['noCollapse'] == true ||
              next.payload?['isSticker'] == true ||
              next.senderUserId != m.senderUserId ||
              (mediaGroupId.isNotEmpty
                  ? nextMediaGroupId != mediaGroupId
                  : nextMediaGroupId.isNotEmpty) ||
              nextAt == null ||
              nextAt.difference(previousAt).isNegative ||
              (mediaGroupId.isEmpty &&
                  nextAt.difference(previousAt) > const Duration(seconds: 5)) ||
              nextAt.year != m.createdAt!.year ||
              nextAt.month != m.createdAt!.month ||
              nextAt.day != m.createdAt!.day) {
            break;
          }
          groupedImages.add(next);
          previousAt = nextAt;
          nextIndex++;
        }
      }
      entries.add(
        _ChatListEntry.message(
          m,
          showSenderMeta: !_isSystemKind(m.kind) && !_isPrivate,
          imageGroup: groupedImages.length > 1 ? groupedImages : const [],
        ),
      );
      messageIndex += groupedImages.length > 1 ? groupedImages.length : 1;
    }
    // KakaoTalk 风格连续消息聚合：同发件人 2 分钟内连发，中间省略头像与时间、收紧间距。
    for (var i = 0; i < entries.length; i++) {
      final cur = entries[i];
      final curMsg = cur.message;
      if (curMsg == null || _isSystemKind(curMsg.kind)) {
        continue;
      }
      var withPrev = false;
      if (i > 0) {
        final prevMsg = entries[i - 1].message;
        if (prevMsg != null &&
            !_isSystemKind(prevMsg.kind) &&
            prevMsg.senderUserId == curMsg.senderUserId &&
            prevMsg.createdAt != null &&
            curMsg.createdAt != null &&
            curMsg.createdAt!.difference(prevMsg.createdAt!).abs() <=
                const Duration(minutes: 2)) {
          withPrev = true;
        }
      }
      var withNext = false;
      if (i + 1 < entries.length) {
        final nextMsg = entries[i + 1].message;
        if (nextMsg != null &&
            !_isSystemKind(nextMsg.kind) &&
            nextMsg.senderUserId == curMsg.senderUserId &&
            nextMsg.createdAt != null &&
            curMsg.createdAt != null &&
            nextMsg.createdAt!.difference(curMsg.createdAt!).abs() <=
                const Duration(minutes: 2)) {
          withNext = true;
        }
      }
      if (withPrev || withNext) {
        entries[i] = _ChatListEntry.message(
          curMsg,
          showSenderMeta: cur.showSenderMeta,
          groupedWithPrev: withPrev,
          groupedWithNext: withNext,
          imageGroup: cur.imageGroup,
        );
      }
    }
    _cachedListEntries = entries;
    _cachedListEntriesSource = _messages;
    _cachedListEntriesLen = _messages.length;
    _cachedListEntriesLastId = lastId;
    _cachedListEntriesMultiSelect = _messageMultiSelectMode;
    return entries;
  }

  /// 刚发出或刚收到的实时新消息（服务端时间 8 秒内）播放柔和入场动效（APP 与 PC 双端生效）。
  DateTime? _sendEnterStartFor(NativeChatMessage m, {required bool mine}) {
    if (m.id <= 0 || _isSystemKind(m.kind)) return null;
    final known = _sendEnterStartedAt[m.id];
    if (known != null) return known;
    final created = m.createdAt;
    if (created == null) return null;
    final now = DateTime.now();
    if (now.difference(created).abs() > const Duration(seconds: 8)) {
      return null;
    }
    return _sendEnterStartedAt[m.id] = now;
  }

  String _privateHeaderSubtitle(NativeConversation conv) {
    if (conv.isSelfMemo) return '';
    final parts = <String>[];
    final dept = conv.peerDepartment?.trim();
    final role = conv.peerRoleLabel?.trim();
    if (dept != null && dept.isNotEmpty) parts.add(dept);
    if (role != null && role.isNotEmpty) parts.add(role);
    // PC 头像角上的绿点已表示在线，文字只在离线时补一句。
    if (!isDesktopCommOnly || !_peerOnline) {
      parts.add(_peerOnline ? '在线' : '离线');
    }
    return parts.join(' · ');
  }

  void _scheduleRealtimeRefresh() {
    if (!mounted ||
        _sending ||
        _uploading ||
        !_isNearBottom ||
        _loadingOlder ||
        _olderScrollRestorePending) {
      return;
    }
    _rtRefreshDebounce?.cancel();
    _rtRefreshDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || _sending || _uploading) return;
      _load(silent: true);
    });
  }

  Future<void> _load({bool silent = false}) async {
    final gen = ++_loadGeneration;
    bool stale() => !mounted || gen != _loadGeneration;
    final focusId = _effectiveFocusMessageId;
    final locating = focusId > 0;
    final forceLatest = _forceLatestMode;
    if (!silent && !_bootstrapped) {
      setState(() {
        _loading = true;
        _locating = locating;
        _error = null;
      });
    } else if (locating) {
      setState(() => _locating = true);
    }
    try {
      final hintId = widget.conversationHint?.id ?? 0;
      final prefetchLatest = hintId > 0 && focusId <= 0;
      final convFuture = _resolveConversation();
      final pageFuture = prefetchLatest
          ? _service.fetchMessagePage(
              hintId,
              size: _scrollMetricsForScreen().initialPageSize,
            )
          : null;
      final conv = await convFuture;
      if (stale()) return;
      if (conv == null) {
        setState(() {
          _loading = false;
          _locating = false;
          _error = _isPrivate ? '未找到私聊会话' : '未找到群聊会话';
        });
        return;
      }
      // 本地占位私聊（尚未发过消息）：不拉历史、不订阅，展示空会话页。
      if (conv.id <= 0) {
        setState(() {
          _conversation = conv;
          _messages = const <NativeChatMessage>[];
          _hasMore = false;
          _hasNewer = false;
          _locatedMode = false;
          _loading = false;
          _locating = false;
          _bootstrapped = true;
          if (!silent) _error = null;
        });
        unawaited(_restoreComposeDraft(conversation: conv));
        if (_isPrivate) {
          final peerId = conv.peerUserId ?? widget.peerUserIdHint ?? 0;
          _realtime.setPresenceContext(conversationId: 0, peerUserId: peerId);
          final online =
              peerId > 0 && _realtime.currentOnlineUsers.contains(peerId);
          if (!stale() && _peerOnline != online) {
            setState(() => _peerOnline = online);
          }
        }
        _focusDesktopComposerIfActive();
        return;
      }
      final NativeMessagePage page;
      if (focusId > 0) {
        page = await _service.fetchMessagesAround(
          conv.id,
          focusId,
          hint: widget.focusMessageHint,
        );
      } else if (pageFuture != null && conv.id == hintId) {
        page = await pageFuture;
      } else {
        page = await _service.fetchMessagePage(
          conv.id,
          size: _scrollMetricsForScreen().initialPageSize,
        );
      }
      if (stale()) return;
      if (!_isPrivate) {
        unawaited(_refreshGroupReadMap(conv.id));
        unawaited(_hydrateGroupMembers(conv.id, gen));
      }
      unawaited(_loadReplySla(conv.id));
      unawaited(_realtime.ensureConversationSubscription(conv.id));
      if (_isPrivate) {
        _realtime.setPresenceContext(
          conversationId: conv.id,
          peerUserId: conv.peerUserId ?? 0,
        );
        final peerId = conv.peerUserId ?? 0;
        final online =
            peerId > 0 && _realtime.currentOnlineUsers.contains(peerId);
        if (!stale() && _peerOnline != online) {
          setState(() => _peerOnline = online);
        }
      }
      if (stale()) return;
      final msgs = _enrichMessages(page.items, conv)
        ..sort((a, b) => a.id.compareTo(b.id));
      final conversationChanged = _conversation?.id != conv.id;
      // 「回到最新」必须整页替换，不能与定位窗口合并，否则仍停在历史位置。
      final preservePaginatedHistory =
          silent &&
          _bootstrapped &&
          !conversationChanged &&
          focusId <= 0 &&
          !forceLatest &&
          (!_isNearBottom || _isBrowsingHistory);
      final nextMessages = preservePaginatedHistory
          ? (_enrichMessages(_mergeMessages(_messages, msgs), conv)
              ..sort((a, b) => a.id.compareTo(b.id)))
          : msgs;
      setState(() {
        if (conversationChanged) {
          _lastMarkedReadNewestId = 0;
          _userInteractedWithScroll = false;
          _enterStickBottomPending = true;
          _clearPendingNewMessages();
          _pinnedMessages = const <NativePinnedMessage>[];
          _pinnedExpanded = false;
        }
        _conversation = conv;
        _messages = nextMessages;
        if (!preservePaginatedHistory) {
          _hasMore = page.hasMore;
          _hasNewer = page.hasNewer;
        }
        _locatedMode = focusId > 0;
        _loading = false;
        _locating = false;
        _bootstrapped = true;
        _peerLastReadMessageId = math.max(
          _peerLastReadMessageId,
          page.peerLastReadMessageId ?? 0,
        );
        if (!silent) _error = null;
      });
      if (!preservePaginatedHistory || conversationChanged) {
        if (conv.id > 0) {
          ChatMessageCache.instance.put(conv.id, nextMessages);
        }
      }
      unawaited(_refreshPinnedMessages());
      unawaited(_refreshDownloadedFileFlags());
      unawaited(_restoreComposeDraft(conversation: conv));
      _focusDesktopComposerIfActive();
      // 有缓存的 silent 首进也要捕获；已捕获过则用 hint/会话未读数取大值补齐。
      final hintUnread = widget.conversationHint?.unreadCount ?? 0;
      final shouldCaptureUnread =
          !silent ||
          conversationChanged ||
          (_sessionUnreadCount <= 0 &&
              !_unreadJumpDismissed &&
              (conv.unreadCount > 0 || hintUnread > 0)) ||
          (_sessionUnreadCount > 0 && _firstUnreadMessageId <= 0);
      if (shouldCaptureUnread) {
        final unreadSource = hintUnread > conv.unreadCount
            ? ConversationInboxRealtime.copyConversation(
                conv,
                unreadCount: hintUnread,
              )
            : conv;
        _captureSessionUnread(unreadSource, nextMessages);
      }
      if (!locating) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _conversation?.id == conv.id) {
            unawaited(_replayLatestUnreadEgg(nextMessages, conv.id));
          }
        });
      }
      final stickLatest = focusId <= 0 && _shouldStickToLatestOnLoad;
      _forceLatestMode = false;
      if (focusId > 0) {
        _highlightAndScroll(focusId);
      } else if (stickLatest || forceLatest) {
        _scrollToLatestOnEnter();
      } else {
        _recountPendingNewMessages();
        if (_isBrowsingHistory) {
          _restoreHistoryViewportAfterForeground();
        }
      }
      // PC 宽屏短会话常未撑满视口，进会话后自动补历史，避免只能点「加载更早」。
      // 看历史/冻结恢复期间不要续拉，否则 reverse 列表会先贴底再被拽乱。
      if (focusId <= 0 && page.hasMore && !_isBrowsingHistory) {
        _scheduleAutoloadOlderToFill();
      }
      if (widget.autoMarkRead) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (stale()) return;
          unawaited(_markReadIfNeeded());
        });
      }
    } catch (e) {
      _forceLatestMode = false;
      if (stale()) return;
      final text = friendlyErrorText(e);
      // 静默刷新 / 已有消息时失败不冲掉当前会话，避免快速切会话后出现空白页。
      if (silent || (_bootstrapped && _messages.isNotEmpty)) {
        setState(() {
          _loading = false;
          _locating = false;
        });
        return;
      }
      setState(() {
        _error = text;
        _loading = false;
        _locating = false;
      });
    }
  }

  Future<void> _hydrateGroupMembers(int convId, int gen) async {
    List<Map<String, dynamic>> members = const <Map<String, dynamic>>[];
    try {
      members = await _service.fetchConversationMembers(convId);
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      try {
        final info = await _service.fetchGroupInfo(convId);
        members = info.members
            .map(
              (m) => <String, dynamic>{
                'userId': m.userId,
                'displayName': m.displayName,
                'name': m.displayName,
                'role': m.role,
                'roleLabel': m.roleLabel,
                'title': m.roleLabel,
                'avatarPreset': m.avatarPreset,
                'avatarObjectKey': m.avatarObjectKey,
              },
            )
            .toList(growable: false);
      } catch (_) {
        return;
      }
    }
    if (!mounted || gen != _loadGeneration) return;
    if ((_conversation?.id ?? 0) != convId) return;
    _groupMembers = members;
    if (_messages.isEmpty) return;
    setState(() {
      _messages = _enrichMessages(_messages);
    });
  }

  int? _topVisibleMessageId() {
    final entries = _buildListEntries();
    final total = entries.length + _listFooterCount + _listHeaderCount;
    if (total <= 0 || !_scrollController.hasClients) return null;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) {
      for (var i = entries.length - 1; i >= 0; i--) {
        final id = entries[i].message?.id;
        if (id != null && id > 0) return id;
      }
      return null;
    }
    // reverse 列表：scroll 越大，视口上沿越靠近更老的消息。
    final topRatio =
        ((pos.pixels + pos.viewportDimension * 0.1) / pos.maxScrollExtent)
            .clamp(0.0, 1.0);
    final listIndex = (topRatio * (total - 1)).round().clamp(0, total - 1);
    return _entryForListIndex(listIndex, entries)?.message?.id;
  }

  /// reverse 列表视口下沿附近的消息（更靠近更新端）。
  int? _bottomVisibleMessageId() {
    final entries = _buildListEntries();
    final total = entries.length + _listFooterCount + _listHeaderCount;
    if (total <= 0 || !_scrollController.hasClients) return null;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) {
      for (final e in entries) {
        final id = e.message?.id;
        if (id != null && id > 0) return id;
      }
      return null;
    }
    final bottomRatio =
        ((pos.pixels + pos.viewportDimension * 0.85) / pos.maxScrollExtent)
            .clamp(0.0, 1.0);
    final listIndex = (bottomRatio * (total - 1)).round().clamp(0, total - 1);
    return _entryForListIndex(listIndex, entries)?.message?.id;
  }

  Key _messageRowKey(int messageId) {
    // 滚动锚点 / 首条未读都需要 GlobalKey：前者供 ensureVisible，
    // 后者供「是否在视口内」判断（否则角标会一直误显）。
    if (_scrollRestoreAnchorId == messageId ||
        _firstUnreadMessageId == messageId ||
        (messageId > 0 && _replySlaJumpTargetId == messageId)) {
      return _scrollRestoreKeys.putIfAbsent(messageId, GlobalKey.new);
    }
    return ValueKey<int>(messageId);
  }

  Future<void> _loadOlder() async {
    final conv = _conversation;
    if (conv == null ||
        _loadingOlder ||
        _olderScrollRestorePending ||
        _messages.isEmpty ||
        !_hasMore) {
      return;
    }
    final oldestId = _messages.first.id;
    if (oldestId <= 0) return;
    final batchSize = _scrollController.hasClients
        ? _ChatScrollMetrics.fromListViewport(
            _scrollController.position.viewportDimension,
          ).batchPageSize
        : _scrollMetricsForScreen().batchPageSize;
    final seq = ++_olderLoadSeq;
    // 切走会话、或列表被整页重载后，这一页已接不上当前列表。
    bool stale() =>
        !mounted ||
        seq != _olderLoadSeq ||
        _conversation?.id != conv.id ||
        _messages.isEmpty ||
        _messages.first.id != oldestId;
    setState(() => _loadingOlder = true);
    try {
      final page = await _service.fetchMessagePage(
        conv.id,
        size: batchSize,
        before: oldestId,
      );
      if (stale()) return;
      _olderLoadFailed = false;
      if (page.items.isEmpty) {
        setState(() => _hasMore = false);
        return;
      }
      final merged = _enrichMessages(_mergeMessages(page.items, _messages));
      if (!mounted) return;
      // 贴底看最新时补历史：只钉在最新端，不要把视口往上拽。
      // 用户已上滑看历史时，绝不能走贴底分支（否则 APP 上滑加载会被拽回最新）。
      final stickBottom =
          !_isBrowsingHistory &&
          !_isScrolledAwayFromLatest &&
          (_enterStickBottomPending || _isNearBottom);
      // reverse 列表的 offset 从最新端算起，更早的消息追加在视觉顶部之外，
      // 视口内容天然不动；不要 hold / ensureVisible，否则会打断惯性并跳到估算锚点。
      _olderScrollRestorePending = true;
      setState(() {
        _messages = merged;
        _hasMore = page.hasMore;
        _loadingOlder = false;
        _refreshFirstUnreadAfterHistory(merged);
      });
      unawaited(_refreshDownloadedFileFlags());
      _releaseOlderScrollRestoreGate();
      if (stickBottom) {
        _scrollBottom(force: true, gentle: false);
      }
      _scheduleUnreadVisibilityCheck();
    } catch (e) {
      if (stale()) return;
      _olderScrollRestorePending = false;
      // 预拉在滚动中反复触发：连续失败只提示一次，并退避后再自动重试。
      if (!_olderLoadFailed) {
        _showToast('加载历史失败：${friendlyErrorText(e)}');
      }
      _olderLoadFailed = true;
      _olderLoadCooldownUntilMs = DateTime.now().millisecondsSinceEpoch + 3000;
    } finally {
      if (mounted && seq == _olderLoadSeq && _loadingOlder) {
        setState(() => _loadingOlder = false);
      }
    }
  }

  void _releaseOlderScrollRestoreGate() {
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      _olderScrollRestorePending = false;
      // 未撑满视口 / 仍贴历史顶时继续补页。
      _scheduleAutoloadOlderToFill();
    });
  }

  Future<void> _loadNewer() async {
    final conv = _conversation;
    if (conv == null || _loadingNewer || _messages.isEmpty || !_hasNewer) {
      return;
    }
    final newestId = _messages.last.id;
    if (newestId <= 0) return;
    final batchSize = _scrollController.hasClients
        ? _ChatScrollMetrics.fromListViewport(
            _scrollController.position.viewportDimension,
          ).batchPageSize
        : _scrollMetricsForScreen().batchPageSize;
    // 锚定当前可见消息，避免 reverse 列表追加更新后视口被拽到最新。
    final anchorId = _bottomVisibleMessageId() ?? newestId;
    final oldPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : 0.0;
    setState(() => _loadingNewer = true);
    try {
      final page = await _service.fetchMessagePage(
        conv.id,
        size: batchSize,
        after: newestId,
      );
      if (!mounted) return;
      if (page.items.isEmpty) {
        setState(() => _hasNewer = false);
        return;
      }
      final merged = _enrichMessages(_mergeMessages(_messages, page.items));
      if (!mounted) return;
      // 兼容旧后端：未返回 hasNewer 时，本页满页则继续认为还有更新。
      final nextHasNewer = page.hasNewer || page.items.length >= batchSize;
      setState(() {
        _messages = merged;
        _hasNewer = nextHasNewer;
      });
      unawaited(_refreshDownloadedFileFlags());
      _newerLoadCooldownUntilMs = DateTime.now().millisecondsSinceEpoch + 600;
      if (_locatedMode) {
        // 定位浏览：只续一页，保持阅读位置，绝不连拉/贴底到全局最新。
        _restoreViewportAfterNewerLoad(
          anchorMessageId: anchorId,
          fallbackPixels: oldPixels,
        );
        return;
      }
      if (_isNearBottom) {
        setState(_clearPendingNewMessages);
        _scrollBottom(gentle: true, force: true);
      } else {
        _recountPendingNewMessages();
      }
    } catch (e) {
      _showToast('加载新消息失败：${friendlyErrorText(e)}');
    } finally {
      if (mounted) setState(() => _loadingNewer = false);
    }
  }

  /// reverse 列表追加更新消息后，尽量钉回加载前看到的那条，防止跳到最底部。
  void _restoreViewportAfterNewerLoad({
    required int anchorMessageId,
    required double fallbackPixels,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final entries = _buildListEntries();
      final listIndex = _listIndexForMessageId(anchorMessageId, entries);
      if (listIndex != null) {
        _scrollToListIndex(listIndex, entries);
        return;
      }
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(fallbackPixels.clamp(0.0, max));
    });
  }

  List<NativeChatMessage> _mergeMessages(
    List<NativeChatMessage> a,
    List<NativeChatMessage> b,
  ) {
    final map = <int, NativeChatMessage>{};
    for (final m in [...a, ...b]) {
      if (m.id > 0) map[m.id] = m;
    }
    return map.values.toList()..sort((x, y) => x.id.compareTo(y.id));
  }

  Future<void> _jumpToLatest() async {
    final focusToSuppress = widget.focusMessageId ?? 0;
    _messageScrollGen++;
    _highlightTimer?.cancel();
    _olderScrollRestorePending = false;
    _scrollRestoreAnchorId = null;
    setState(() {
      _locatedMode = false;
      _highlightMessageId = null;
      _hasNewer = false;
      _forceLatestMode = true;
      _suppressedFocusMessageId = focusToSuppress;
      _enterStickBottomPending = true;
      _userInteractedWithScroll = false;
      _awayFromLatest = false;
      _pendingNewMessageCount = 0;
    });
    _clearStableHistoryViewport();
    _lastUserScrollTowardLatestAt = DateTime.now();
    widget.onClearFocusMessage?.call();
    await _load(silent: _bootstrapped);
    if (!mounted) return;
    _scrollToLatestOnEnter();
  }

  void _preScrollTowardMessage(
    int messageId, {
    bool allowNearLatestShortcut = true,
  }) {
    if (!_scrollController.hasClients) return;
    final msgIndex = _messages.indexWhere((m) => m.id == messageId);
    if (msgIndex < 0) return;
    // 未读跳转时禁止「靠近最新就贴底」，否则永远停在最新消息。
    if (allowNearLatestShortcut && msgIndex >= _messages.length - 2) {
      _scrollBottom(force: true);
      return;
    }
    final entries = _buildListEntries();
    final listIndex = _listIndexForMessageId(messageId, entries);
    if (listIndex != null) {
      _scrollToListIndex(listIndex, entries);
    }
  }

  void _highlightAndScroll(int messageId) {
    final gen = ++_messageScrollGen;
    // 作废进会话时已经排队的贴底 jumpTo，避免 50/150/350ms 后再把定位拽回最新。
    _scrollBottomGen++;
    _messageLocateSettling = true;
    setState(() {
      // 让目标行使用 GlobalKey；粗定位把它构建出来后才能用
      // Scrollable.ensureVisible 按真实行高精确对准。
      _scrollRestoreAnchorId = messageId;
      _highlightMessageId = messageId;
    });
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightMessageId = null);
    });
    unawaited(_ensureLocatedMessageVisible(messageId, gen: gen));
  }

  /// 历史定位滚动：最多一次动画对准，禁止未读跳转那套左右步进逼近。
  Future<void> _ensureLocatedMessageVisible(
    int messageId, {
    required int gen,
  }) async {
    try {
      for (var i = 0; i < 2; i++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _messageScrollGen) return;
      }
      var ctx = _scrollRestoreKeys[messageId]?.currentContext;
      if (ctx == null) {
        _preScrollTowardMessage(messageId, allowNearLatestShortcut: false);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _messageScrollGen) return;
        ctx = _scrollRestoreKeys[messageId]?.currentContext;
      }
      if (ctx == null) return;
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.28,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
      await Future<void>.delayed(const Duration(milliseconds: 160));
      if (!mounted || gen != _messageScrollGen) return;
      ctx = _scrollRestoreKeys[messageId]?.currentContext;
      if (ctx == null) return;
      if (_isMessageTouchedInViewport(messageId)) return;
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.28,
        duration: Duration.zero,
      );
    } finally {
      if (gen == _messageScrollGen) {
        _messageLocateSettling = false;
        _olderLoadCooldownUntilMs = DateTime.now().millisecondsSinceEpoch + 800;
        if (mounted && _scrollRestoreAnchorId == messageId) {
          setState(() => _scrollRestoreAnchorId = null);
        }
      }
    }
  }

  /// 定位落稳判断：任意重叠即可。未读角标那套 45% 高度会让长图永远「未可见」从而反复重试。
  bool _isMessageTouchedInViewport(int messageId) {
    if (messageId <= 0) return false;
    if (_scrollController.hasClients &&
        _scrollController.position.maxScrollExtent <= 1) {
      return _messages.any((m) => m.id == messageId);
    }
    final itemContext = _scrollRestoreKeys[messageId]?.currentContext;
    if (itemContext == null) return false;
    final itemRender = itemContext.findRenderObject();
    if (itemRender is! RenderBox || !itemRender.hasSize) return false;
    final scrollable = Scrollable.maybeOf(itemContext);
    final viewportRender = scrollable?.context.findRenderObject();
    if (viewportRender is! RenderBox || !viewportRender.hasSize) return false;
    final itemRect = itemRender.localToGlobal(Offset.zero) & itemRender.size;
    final viewportRect =
        viewportRender.localToGlobal(Offset.zero) & viewportRender.size;
    return itemRect.overlaps(viewportRect);
  }

  void _captureSessionUnread(
    NativeConversation conv,
    List<NativeChatMessage> messages,
  ) {
    if (_unreadJumpDismissed && _conversation?.id == conv.id) return;
    final hintUnread = widget.conversationHint?.id == conv.id
        ? (widget.conversationHint?.unreadCount ?? 0)
        : 0;
    final unread = math.max(conv.unreadCount, hintUnread);
    if(unread>0&&messages.isNotEmpty&&_turtleEntryNewest==null){
      _turtleEntryUnreadCount=unread;
      _turtleEntryNewest=messages.map((m)=>m.id).reduce((a,b)=>a>b?a:b);
    }
    if (unread <= 0 || messages.isEmpty) {
      // 勿把已展示的会话内未读角标清掉（进会话后服务端/列表可能已把 unreadCount 置 0）。
      if (_sessionUnreadCount > 0 && _firstUnreadMessageId > 0) return;
      if (mounted) {
        setState(() {
          _sessionUnreadCount = 0;
          _firstUnreadMessageId = 0;
          _unreadMessageVisible = false;
          _firstUnreadTruncated = false;
        });
      } else {
        _sessionUnreadCount = 0;
        _firstUnreadMessageId = 0;
        _unreadMessageVisible = false;
        _firstUnreadTruncated = false;
      }
      return;
    }
    // 未读窗口可能超出当前页：先落到当前页估算位置，点击时再向上补拉。
    final target = _resolveFirstUnreadTarget(messages, unread);
    if (target.id <= 0) return;
    if (!mounted) {
      _sessionUnreadCount = unread;
      _firstUnreadMessageId = target.id;
      _firstUnreadTruncated = target.truncated;
      return;
    }
    setState(() {
      _sessionUnreadCount = unread;
      _firstUnreadMessageId = target.id;
      _firstUnreadTruncated = target.truncated;
      _unreadJumpDismissed = false;
      _unreadMessageVisible = false;
    });
    _scheduleUnreadVisibilityCheck();
  }

  bool get _showUnreadJumpBadge {
    // 临时屏蔽会话页右上角「N 条未读」浮动入口。
    return false;
  }

  /// 只在首条未读确实离开消息列表视口时显示跳转提示。
  ///
  /// 不能仅用 scroll offset 推算：消息高度、日期分隔线、图片加载都会改变
  /// 实际位置。使用消息行和 ListView 视口的 global rect 求交集，分页补历史也
  /// 不会改变这个判断。
  bool _isMessageVisibleInViewport(int messageId) {
    if (messageId <= 0) return false;
    // 内容未撑满一屏：所有已加载消息都在视口内。
    if (_scrollController.hasClients) {
      final pos = _scrollController.position;
      if (pos.maxScrollExtent <= 1) {
        return _messages.any((m) => m.id == messageId);
      }
    }
    final itemContext = _scrollRestoreKeys[messageId]?.currentContext;
    if (itemContext == null) return false;
    final itemRender = itemContext.findRenderObject();
    if (itemRender is! RenderBox || !itemRender.hasSize) return false;
    final scrollable = Scrollable.maybeOf(itemContext);
    final viewportRender = scrollable?.context.findRenderObject();
    if (viewportRender is! RenderBox || !viewportRender.hasSize) return false;
    final itemRect = itemRender.localToGlobal(Offset.zero) & itemRender.size;
    final viewportRect =
        viewportRender.localToGlobal(Offset.zero) & viewportRender.size;
    if (!itemRect.overlaps(viewportRect)) return false;
    final top = math.max(itemRect.top, viewportRect.top);
    final bottom = math.min(itemRect.bottom, viewportRect.bottom);
    final visibleHeight = bottom - top;
    final requiredHeight = math.min(40.0, itemRect.height * 0.45);
    return visibleHeight >= requiredHeight;
  }

  void _scheduleUnreadVisibilityCheck() {
    if (_unreadVisibilityCheckPending || _firstUnreadMessageId <= 0) return;
    _unreadVisibilityCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _unreadVisibilityCheckPending = false;
      if (!mounted || _firstUnreadMessageId <= 0) return;
      final targetId = _firstUnreadMessageId;
      final shortList =
          _scrollController.hasClients &&
          _scrollController.position.maxScrollExtent <= 1;
      final keyReady = _scrollRestoreKeys[targetId]?.currentContext != null;
      // setState 刚写入 firstUnread 时，GlobalKey 可能要等本帧重建后才挂上。
      if (!keyReady &&
          !shortList &&
          !_unreadVisibilityKeyRetryUsed &&
          !_isScrolledAwayFromLatest &&
          _messages.any((m) => m.id == targetId)) {
        _unreadVisibilityKeyRetryUsed = true;
        _scheduleUnreadVisibilityCheck();
        return;
      }
      _unreadVisibilityKeyRetryUsed = false;
      final visible = _isMessageVisibleInViewport(targetId);
      if (visible == _unreadMessageVisible) return;
      setState(() => _unreadMessageVisible = visible);
    });
  }

  /// 按未读数从「他人消息」池里取首条未读。
  ///
  /// 当已加载的他人消息不足 [unread] 时，返回当前池最旧一条（仅作继续补拉的锚点，
  /// 此时 [truncated] 为 true，调用方必须继续分页，不能直接拿去定位）。
  ({int id, bool truncated}) _resolveFirstUnreadTarget(
    List<NativeChatMessage> messages,
    int unread,
  ) {
    if (unread <= 0 || messages.isEmpty) {
      return (id: 0, truncated: false);
    }
    final sorted = List<NativeChatMessage>.from(messages)
      ..sort((a, b) => a.id.compareTo(b.id));
    final others = sorted
        .where(
          (m) =>
              m.id > 0 &&
              m.senderUserId != widget.session.userId &&
              !_isSystemKind(m.kind),
        )
        .toList(growable: false);
    final pool = others.isNotEmpty
        ? others
        : sorted.where((m) => m.id > 0).toList(growable: false);
    if (pool.isEmpty) return (id: 0, truncated: false);
    if (pool.length < unread) {
      return (id: pool.first.id, truncated: true);
    }
    return (id: pool[pool.length - unread].id, truncated: false);
  }

  int _resolveFirstUnreadMessageId(
    List<NativeChatMessage> messages,
    int unread,
  ) {
    return _resolveFirstUnreadTarget(messages, unread).id;
  }

  /// 自动补历史后，若已能完整覆盖未读窗口，刷新首条未读 id（供角标可见性判断）。
  void _refreshFirstUnreadAfterHistory(List<NativeChatMessage> messages) {
    if (_unreadJumpDismissed || _sessionUnreadCount <= 0) return;
    final target = _resolveFirstUnreadTarget(messages, _sessionUnreadCount);
    if (target.id <= 0) return;
    _firstUnreadTruncated = target.truncated;
    if (target.id != _firstUnreadMessageId) {
      _firstUnreadMessageId = target.id;
    }
  }

  Future<void> _jumpToFirstUnread() async {
    if (_firstUnreadMessageId <= 0 || _sessionUnreadCount <= 0) return;
    final conv = _conversation;
    if (conv == null || conv.id <= 0) return;
    if (_locating) return;

    _userInteractedWithScroll = true;
    _enterStickBottomPending = false;
    setState(() => _locating = true);

    try {
      // 1) 只在内存里补历史，算出真正的首条未读 id。
      //    不要把整段分页历史直接塞进列表——消息高度不一，比例滚动会严重偏移。
      var working = List<NativeChatMessage>.from(_messages)
        ..sort((a, b) => a.id.compareTo(b.id));
      var hasMore = _hasMore;
      var target = _resolveFirstUnreadTarget(working, _sessionUnreadCount);

      for (var i = 0; i < 256 && mounted && hasMore && target.truncated; i++) {
        final oldestId = working.isEmpty ? 0 : working.first.id;
        if (oldestId <= 0) break;
        final page = await _service.fetchMessagePage(
          conv.id,
          size: 40,
          before: oldestId,
        );
        if (!mounted) return;
        if (page.items.isEmpty) {
          hasMore = false;
          break;
        }
        working = _enrichMessages(_mergeMessages(page.items, working))
          ..sort((a, b) => a.id.compareTo(b.id));
        hasMore = page.hasMore;
        target = _resolveFirstUnreadTarget(working, _sessionUnreadCount);
      }

      final targetId = target.id;
      if (!mounted || targetId <= 0) {
        if (mounted) setState(() => _locating = false);
        return;
      }

      // 2) 用 around 拉「目标附近」窗口，和引用跳转同一套定位路径。
      final page = await _service.fetchMessagesAround(conv.id, targetId);
      if (!mounted) return;
      var msgs = _enrichMessages(page.items, conv)
        ..sort((a, b) => a.id.compareTo(b.id));
      if (!msgs.any((m) => m.id == targetId)) {
        // around 未命中时，退回已补全的 working 窗口，至少保证目标在列表里。
        msgs = working;
      }
      if (!msgs.any((m) => m.id == targetId)) {
        setState(() => _locating = false);
        _showToast('找不到未读消息');
        return;
      }

      final gen = ++_messageScrollGen;
      setState(() {
        _messages = msgs;
        _hasMore = page.hasMore;
        _hasNewer = page.hasNewer || msgs.any((m) => m.id > targetId);
        // 进入定位模式：底部出现「回到最新消息」，避免停在历史窗口出不去。
        _locatedMode = true;
        _locating = false;
        _firstUnreadMessageId = targetId;
        _firstUnreadTruncated = false;
        _unreadJumpDismissed = true;
        _unreadMessageVisible = false;
        _awayFromLatest = true;
        _scrollRestoreAnchorId = targetId;
        _highlightMessageId = targetId;
        if (page.peerLastReadMessageId != null) {
          _peerLastReadMessageId = page.peerLastReadMessageId!;
        }
      });
      ChatMessageCache.instance.put(conv.id, msgs);
      _highlightTimer?.cancel();
      _highlightTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _highlightMessageId = null);
      });
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted || gen != _messageScrollGen) return;
      await _ensureUnreadMessageVisible(targetId, gen: gen);
    } catch (e) {
      if (!mounted) return;
      setState(() => _locating = false);
      _showToast('定位未读失败：${friendlyErrorText(e)}');
    }
  }

  Future<void> _ensureUnreadMessageVisible(
    int messageId, {
    required int gen,
    int attempt = 0,
  }) async {
    if (!mounted || gen != _messageScrollGen) return;
    // 粗定位：比例估算 + 按视口步进逼近，让目标行进入构建范围。
    if (attempt == 0 || attempt == 3 || attempt == 7 || attempt == 12) {
      _preScrollTowardMessage(messageId, allowNearLatestShortcut: false);
      await Future<void>.delayed(const Duration(milliseconds: 32));
      if (!mounted || gen != _messageScrollGen) return;
    } else if (attempt == 5 || attempt == 9 || attempt == 15 || attempt == 20) {
      // 无其它 GlobalKey 可参照时，在历史/最新两个方向交替步进逼近。
      final towardHistory = attempt == 5 || attempt == 15;
      _nudgeScrollTowardUnreadTarget(towardHistory: towardHistory);
      await Future<void>.delayed(const Duration(milliseconds: 32));
      if (!mounted || gen != _messageScrollGen) return;
    }
    final ctx = _scrollRestoreKeys[messageId]?.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        // 首条未读靠近视口上方，贴近微信「以下为未读」阅读位置。
        alignment: 0.12,
        duration: attempt == 0
            ? const Duration(milliseconds: 420)
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      if (!mounted || gen != _messageScrollGen) return;
      // 再确认一次：图片/气泡二次布局后可能仍偏一点。
      if (!_isMessageVisibleInViewport(messageId) && attempt < 22) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await _ensureUnreadMessageVisible(
          messageId,
          gen: gen,
          attempt: attempt + 1,
        );
        return;
      }
      if (mounted && _scrollRestoreAnchorId == messageId) {
        setState(() => _scrollRestoreAnchorId = null);
      }
      return;
    }
    if (attempt < 28) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await _ensureUnreadMessageVisible(
        messageId,
        gen: gen,
        attempt: attempt + 1,
      );
      return;
    }
    if (mounted && _scrollRestoreAnchorId == messageId) {
      setState(() => _scrollRestoreAnchorId = null);
    }
  }

  /// 目标行尚未构建时，按视口高度向历史或最新方向步进，逼它进入构建范围。
  void _nudgeScrollTowardUnreadTarget({required bool towardHistory}) {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    final step = (pos.viewportDimension * 0.85).clamp(120.0, 560.0);
    final next = towardHistory ? pos.pixels + step : pos.pixels - step;
    pos.jumpTo(next.clamp(0.0, pos.maxScrollExtent));
  }

  void _ensureMessageVisible(
    int messageId, {
    int attempt = 0,
    required int gen,
    Duration duration = const Duration(milliseconds: 280),
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _messageScrollGen) return;
      if (attempt == 0) {
        _preScrollTowardMessage(messageId, allowNearLatestShortcut: false);
      }
      final entries = _buildListEntries();
      final listIndex = _listIndexForMessageId(messageId, entries);
      if (listIndex != null && _scrollController.hasClients) {
        final total = entries.length + _listFooterCount + _listHeaderCount;
        if (total > 1) {
          final max = _scrollController.position.maxScrollExtent;
          final ratio = listIndex / (total - 1);
          final target = (max * ratio).clamp(0.0, max);
          if ((_scrollController.position.pixels - target).abs() > 8) {
            _scrollController.animateTo(
              target,
              duration: duration,
              curve: Curves.easeOutCubic,
            );
          }
        }
        return;
      }
      if (attempt < 8) {
        _ensureMessageVisible(
          messageId,
          attempt: attempt + 1,
          gen: gen,
          duration: duration,
        );
        return;
      }
      if (_messages.any((m) => m.id == messageId)) {
        _scrollBottom(force: true);
      }
    });
  }

  Future<NativeConversation?> _resolveConversation() async {
    NativeConversation? conv;
    final hasHint =
        widget.conversationHint != null && widget.conversationHint!.id > 0;
    if (hasHint) {
      conv = widget.conversationHint;
    } else if (_isPrivate) {
      final peerId = widget.peerUserIdHint ?? 0;
      if (peerId > 0) {
        // 只查找已有会话；没有消息活动的空私聊不当作有效会话。
        final convId = await _service.findPrivateConversationForPeer(peerId);
        if (convId != null && convId > 0) {
          conv = await _service.fetchConversation(convId);
        } else {
          // 本地占位：首次发消息再建服务端会话，避免对方提前看到空会话。
          conv = NativeConversation(
            id: 0,
            kind: 'PRIVATE',
            title: '私聊',
            unreadCount: 0,
            preview: '',
            updatedAt: null,
            peerUserId: peerId,
          );
        }
      }
    }
    if (conv == null) {
      final all = await _service.fetchConversations();
      for (final c in all) {
        if (_isPrivate && c.isPrivate) {
          if (!c.hasInboxActivity) continue;
          conv = c;
          break;
        }
        if (!_isPrivate &&
            (c.kind == 'GROUP' ||
                c.kind == 'WORKGROUP' ||
                c.kind == 'WORKGROUP_APPROVAL')) {
          conv = c;
          break;
        }
      }
    }
    if (conv == null) return null;
    var resolved = conv;
    if (resolved.id > 0) {
      try {
        final fresh = await _service.fetchConversation(resolved.id);
        if (fresh != null) resolved = fresh;
      } catch (_) {
        // 列表 hint 可用时，刷新会话详情失败不阻断进会话（频繁切会话时很常见）。
        if (!hasHint || widget.conversationHint!.id != resolved.id) rethrow;
      }
    }
    if (_isPrivate) {
      try {
        return await _enrichPrivateConversation(resolved);
      } catch (_) {
        return resolved;
      }
    }
    return resolved;
  }

  /// 首次发消息时再创建服务端私聊；已有 id 则直接返回。
  Future<NativeConversation?> _ensureConversationReadyForSend() async {
    final current = _conversation;
    if (current != null && current.id > 0) return current;
    if (!_isPrivate) return current;
    if (current?.dissolved == true) return null;
    final peerId = current?.peerUserId ?? widget.peerUserIdHint ?? 0;
    if (peerId <= 0 || peerId == widget.session.userId) {
      throw Exception('无法创建私聊：对方无效');
    }
    final convId = await _service.ensurePrivateConversationForPeer(peerId);
    if (convId == null || convId <= 0) {
      throw Exception('创建私聊失败');
    }
    ChatComposeDraftStore.instance.migratePeerToConversation(peerId, convId);
    var fresh = await _service.fetchConversation(convId);
    fresh ??= NativeConversation(
      id: convId,
      kind: 'PRIVATE',
      title: current?.title ?? '私聊',
      unreadCount: 0,
      preview: current?.preview ?? '',
      updatedAt: DateTime.now(),
      peerUserId: peerId,
      peerDisplayName: current?.peerDisplayName,
      peerEnabled: current?.peerEnabled ?? true,
      peerDepartment: current?.peerDepartment,
      peerRoleLabel: current?.peerRoleLabel,
      peerAvatarPreset: current?.peerAvatarPreset,
      peerAvatarObjectKey: current?.peerAvatarObjectKey,
      peerAvatarUrl: current?.peerAvatarUrl,
      peerImStatus: current?.peerImStatus ?? '',
      peerImStatusText: current?.peerImStatusText ?? '',
      peerImStatusIcon: current?.peerImStatusIcon ?? '',
      peerImStatusColor: current?.peerImStatusColor ?? '',
    );
    final enriched = await _enrichPrivateConversation(fresh);
    if (!mounted) return enriched;
    setState(() {
      _conversation = enriched;
      _composeDraftKey = _draftKeyFor(conversation: enriched);
    });
    unawaited(_realtime.ensureConversationSubscription(enriched.id));
    _realtime.setPresenceContext(
      conversationId: enriched.id,
      peerUserId: enriched.peerUserId ?? peerId,
    );
    return enriched;
  }

  Future<NativeConversation> _enrichPrivateConversation(
    NativeConversation conv,
  ) async {
    var peerId = conv.peerUserId ?? widget.peerUserIdHint ?? 0;
    if (peerId <= 0 || peerId == widget.session.userId) {
      peerId = widget.peerUserIdHint ?? 0;
    }
    if (peerId <= 0 || peerId == widget.session.userId) return conv;
    final needsContact =
        conv.peerUserId == null ||
        conv.peerUserId == widget.session.userId ||
        (conv.peerDisplayName ?? '').trim().isEmpty ||
        conv.displayTitle == widget.session.displayName;
    final needsAvatar =
        (conv.peerAvatarPreset ?? '').trim().isEmpty &&
        (conv.peerAvatarObjectKey ?? '').trim().isEmpty;
    if (!needsContact && !needsAvatar) return conv;
    final contact = await ContactService(
      session: widget.session,
    ).fetchContact(peerId);
    if (contact == null) return conv;
    return NativeConversation(
      id: conv.id,
      kind: conv.kind,
      title: contact.displayName.isNotEmpty ? contact.displayName : conv.title,
      unreadCount: conv.unreadCount,
      preview: conv.preview,
      updatedAt: conv.updatedAt,
      peerUserId: peerId,
      peerDisplayName: contact.displayName,
      peerEnabled: contact.enabled,
      memberCount: conv.memberCount,
      muted: conv.muted,
      pinned: conv.pinned,
      businessType: conv.businessType,
      peerDepartment: (contact.department ?? '').trim().isNotEmpty
          ? contact.department
          : conv.peerDepartment,
      peerRoleLabel: (contact.title ?? '').trim().isNotEmpty
          ? contact.title
          : conv.peerRoleLabel,
      peerAvatarPreset: contact.avatarPreset ?? conv.peerAvatarPreset,
      peerAvatarObjectKey: contact.avatarObjectKey ?? conv.peerAvatarObjectKey,
      dissolved: conv.dissolved,
      replySla: conv.replySla,
      membershipStatus: conv.membershipStatus,
      assistantGenerating: conv.assistantGenerating,
      assistantGeneratingStatus: conv.assistantGeneratingStatus,
      hasUnreadMention: conv.hasUnreadMention,
      hasUnreadAtAll: conv.hasUnreadAtAll,
      markedUnread: conv.markedUnread,
      peerImStatus: conv.peerImStatus,
      peerImStatusText: conv.peerImStatusText,
      peerImStatusIcon: conv.peerImStatusIcon,
      peerImStatusColor: conv.peerImStatusColor,
    );
  }

  void _onInputFocusChanged() {
    if (!_inputFocusNode.hasFocus) {
      _closeDesktopAtPopover();
      return;
    }
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
    }
    // PC 窗口恢复时输入框会被程序自动 requestFocus。此时如果用户正在看
    // 历史 / 历史定位结果，不能把“恢复输入焦点”当成用户点击输入框并强制滚到最新。
    if (_isBrowsingHistory || _locatedMode) return;
    unawaited(_scrollToLatestForInput());
  }

  Future<void> _scrollToLatestForInput({bool userInitiated = false}) async {
    if ((_isBrowsingHistory || _locatedMode) && !userInitiated) return;
    if (_locatedMode && userInitiated) {
      await _jumpToLatest();
      return;
    }
    if (_shouldAnchorMessagesAtTop) return;
    final needsClearRebuild = _pendingNewMessageCount > 0 || _awayFromLatest;
    if (needsClearRebuild) {
      setState(_clearPendingNewMessages);
    } else {
      _clearPendingNewMessages();
    }
    _wasNearBottom = true;
    final alreadyAtBottom =
        _scrollController.hasClients && _scrollController.offset <= 0.5;
    if (alreadyAtBottom) return;
    void snap({bool animated = false}) {
      if (!mounted) return;
      if (_scrollController.hasClients && _scrollController.offset <= 0.5) {
        return;
      }
      _clearStableHistoryViewport();
      _scrollBottom(force: true, animated: animated, gentle: true);
    }

    snap(animated: true);
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (mounted && _inputFocusNode.hasFocus) snap();
    });
  }

  void _scrollToLatestAfterKeyboard() {
    // TextField.onTap 才是用户明确点击输入框；允许其主动回到最新。
    unawaited(_scrollToLatestForInput(userInitiated: true));
  }

  bool _tryApplySentTextMessage(
    NativeChatMessage? sent, {
    required int conversationId,
    required bool locating,
  }) {
    if (locating) return false;
    if (sent == null || sent.id <= 0) return false;
    if ((_conversation?.id ?? 0) != conversationId) return false;
    final enriched = _enrichMessages([sent]);
    final msg = enriched.isEmpty ? sent : enriched.first;
    setState(() {
      _insertLiveMessage(msg);
    });
    _rememberCachedMessages();
    return true;
  }

  Future<void> _send() async {
    final effectOverlay = _supportsMobileEggs
        ? Overlay.maybeOf(context, rootOverlay: true)
        : null;
    if (_desktopComposerAttachments.isNotEmpty) {
      await _sendDesktopStagedBundle();
      return;
    }
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending || _conversation?.dissolved == true) return;
    final mentionIds = _parseMentionUserIds(text);
    final payload = <String, dynamic>{};
    if (mentionIds.isNotEmpty) {
      payload['mentionUserIds'] = mentionIds;
    }
    final quote = _quoteDraft;
    if (quote != null && !quote.isEmpty) {
      payload['quote'] = quote.toPayloadMap();
    }
    final payloadOrNull = payload.isEmpty ? null : payload;
    setState(() => _sending = true);
    // 键盘「发送」会先 unfocus；连发场景下立刻抢回焦点，避免先折叠再展开。
    // 用户点消息区空白后 _composerKeepFocus 会被清掉，后续不再抢回。
    _composerKeepFocus = !isWideChatLayout(context);
    _requestComposerFocusIfKept();
    try {
      var conv = _conversation;
      if (conv == null || conv.id <= 0) {
        final ready = await _ensureConversationReadyForSend();
        if (ready == null || ready.id <= 0) {
          throw Exception('会话未就绪');
        }
        conv = ready;
        // 首次建会话的 await 后补一次焦点，防止键盘被系统收起。
        _requestComposerFocusIfKept();
      }
      final locating = _locatedMode || (_effectiveFocusMessageId > 0);
      final sent = await _service.sendText(
        conv.id,
        text,
        payload: payloadOrNull,
      );
      _inputController.clear();
      _clearComposeDraft();
      setState(() {
        _emojiOpen = false;
        _locatedMode = false;
        _quoteDraft = null;
      });
      if (!_tryApplySentTextMessage(
        sent,
        conversationId: conv.id,
        locating: locating,
      )) {
        await _load(silent: true);
      }
      // 消息已经发出。彩蛋配置读的是本地存储，失败不能再标成发送失败。
      if (_supportsMobileEggs) {
        try {
          await _ensureEggSettings();
        } catch (e, st) {
          debugPrint('[Chat] egg settings failed: $e\n$st');
        }
      }
      final sentEffect = _supportsMobileEggs ? matchImEggEffect(text) : null;
      final activeConversationId = conv.id;
      if (sentEffect != null &&
          ImEggSettings.instance.senderEnabled &&
          _canPlayChatEffect &&
          effectOverlay?.mounted == true &&
          ImEggPlaybackStore.allowEffect(
            userId: widget.session.userId,
            conversationId: activeConversationId,
            maxPer10Minutes: ImEggSettings.instance.maxPer10Minutes,
          )) {
        showImEggEffectOnOverlay(
          effectOverlay!,
          sentEffect,
          seed: sent?.id ?? 0,
        );
      }
      if (mounted) {
        setState(_clearPendingNewMessages);
        _scrollToPreferredAnchor(force: true);
        _requestComposerFocusIfKept();
      }
    } catch (e) {
      _showToast('发送失败：${friendlyErrorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (_composerKeepFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _requestComposerFocusIfKept();
          });
        }
      }
    }
  }

  Future<void> _sendDesktopStagedBundle() async {
    if (_sending || _conversation?.dissolved == true) return;
    final text = _inputController.text.trim();
    if (text.isEmpty && _desktopComposerAttachments.isEmpty) return;

    final mentionIds = _parseMentionUserIds(text);
    final payload = <String, dynamic>{};
    if (mentionIds.isNotEmpty) payload['mentionUserIds'] = mentionIds;
    final quote = _quoteDraft;
    if (quote != null && !quote.isEmpty) {
      payload['quote'] = quote.toPayloadMap();
    }
    final cancel = ChatUploadCancelToken();
    setState(() {
      _sending = true;
      _desktopAttachmentNotice = null;
      _desktopAttachmentFailed = false;
    });
    try {
      await _guardSend(
        () async {
          final conversationId = _requireReadyConversationId();
          final imageAttachmentCount = _desktopComposerAttachments
              .where((attachment) => attachment.isImage)
              .length;
          final mediaGroupId = imageAttachmentCount > 1
              ? 'img-$conversationId-${DateTime.now().microsecondsSinceEpoch}'
              : null;
          // 文本先发，保证所有端都能以既有 TEXT/IMAGE/FILE 消息展示本次内容。
          if (text.isNotEmpty) {
            await _service.sendText(
              conversationId,
              text,
              payload: payload.isEmpty ? null : payload,
            );
            if (mounted) {
              setState(() {
                _inputController.clear();
                _clearComposeDraft();
                _quoteDraft = null;
                _emojiOpen = false;
              });
            }
          }

          var completed = 0;
          while (_desktopComposerAttachments.isNotEmpty) {
            cancel.throwIfCancelled();
            final attachment = _desktopComposerAttachments.first;
            completed++;
            final total = completed + _desktopComposerAttachments.length - 1;
            _beginUpload(
              attachment.isImage
                  ? '上传图片 ($completed/$total)'
                  : '上传文件 ($completed/$total)',
              previewBytes: attachment.isImage ? attachment.bytes : null,
              kind: attachment.isImage ? 'IMAGE' : 'FILE',
              fileName: attachment.fileName,
            );
            if (attachment.isImage) {
              await _service.sendImage(
                conversationId: conversationId,
                bytes: attachment.bytes,
                fileName: attachment.fileName,
                mimeType: attachment.mimeType,
                sourceLabel: attachment.sourceLabel,
                extraPayload: mediaGroupId == null
                    ? null
                    : <String, dynamic>{'mediaGroupId': mediaGroupId},
                preparePreview: () => _prepareChatImagePreview(
                  attachment.bytes,
                  attachment.fileName,
                ),
                onProgress: (p) => _setUploadProgress(p),
                cancelToken: cancel,
              );
            } else {
              await _service.sendFile(
                conversationId: conversationId,
                bytes: attachment.uploadSource == null
                    ? attachment.bytes
                    : null,
                source: attachment.uploadSource,
                fileName: attachment.fileName,
                mimeType: attachment.mimeType,
                onProgress: _setUploadProgress,
                cancelToken: cancel,
              );
            }
            if (!mounted) return;
            setState(() => _desktopComposerAttachments.removeAt(0));
          }
        },
        cancelToken: cancel,
        desktopAttachmentFeedback: true,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _stageDesktopAttachment({
    required Uint8List bytes,
    ChatFileUploadSource? uploadSource,
    required String fileName,
    required String mimeType,
    required bool isImage,
    required String sourceLabel,
  }) {
    if (!isDesktopCommOnly && !kIsWeb) return;
    if (_desktopComposerAttachments.length >= _maxDesktopComposerAttachments) {
      _showToast('一次最多添加 $_maxDesktopComposerAttachments 个附件');
      return;
    }
    setState(() {
      _desktopComposerAttachments.add(
        _DesktopComposerAttachment(
          bytes: bytes,
          uploadSource: uploadSource,
          fileName: fileName,
          mimeType: mimeType,
          isImage: isImage,
          sourceLabel: sourceLabel,
        ),
      );
    });
    _inputFocusNode.requestFocus();
  }

  void _removeDesktopComposerAttachment(_DesktopComposerAttachment attachment) {
    setState(() {
      _desktopComposerAttachments.remove(attachment);
      if (_desktopComposerAttachments.isEmpty) {
        _desktopAttachmentNotice = null;
        _desktopAttachmentFailed = false;
      }
    });
  }

  List<int> _parseMentionUserIds(String text) {
    if (_isPrivate || _groupMembers.isEmpty) return const <int>[];
    const atAll = '所有人';
    final ids = <int>[];
    final seen = <int>{};
    if (text.contains('@$atAll')) {
      for (final m in _groupMembers) {
        final uid = (m['userId'] as num?)?.toInt() ?? 0;
        if (uid <= 0 || uid == widget.session.userId || seen.contains(uid))
          continue;
        seen.add(uid);
        ids.add(uid);
      }
      return ids;
    }
    for (final m in _groupMembers) {
      final name = (m['displayName'] ?? m['name'] ?? '').toString();
      if (name.isEmpty || !text.contains('@$name')) continue;
      final uid = (m['userId'] as num?)?.toInt() ?? 0;
      if (uid <= 0 || seen.contains(uid)) continue;
      seen.add(uid);
      ids.add(uid);
    }
    return ids;
  }

  Future<bool> _ensureCameraPermission() async {
    if (kIsWeb) return true;
    if (await ensureCameraPermission()) return true;
    _showToast(cameraPermissionHint(await Permission.camera.status));
    return false;
  }

  Future<bool> _ensurePhotosPermission() async {
    if (kIsWeb) return true;
    if (await ensureGalleryPickerReady()) return true;
    _showToast(photosPermissionHint(await Permission.photos.status));
    return false;
  }

  /// 单张图片原图大小上限（压缩后仍超过则拒绝）。
  static const int _maxImageBytes = 30 * 1024 * 1024;

  /// 普通文件大小上限。桌面端为 null，表示不按大小拒绝。
  static int? get _maxFileBytes => chatCurrentFileLimitBytes;

  bool _checkSizeLimit(int length, int? maxBytes, String fileName) {
    if (maxBytes == null || length <= maxBytes) return true;
    final mb = (maxBytes / (1024 * 1024)).round();
    _showToast('$fileName 超过 ${mb}MB 上限，无法发送');
    return false;
  }

  Future<({Uint8List bytes, String fileName, String mimeType})?>
  _prepareChatImagePreview(Uint8List bytes, String fileName) async {
    final preview = await buildChatImagePreview(bytes, fileName: fileName);
    if (preview == null) return null;
    return (
      bytes: preview.bytes,
      fileName: preview.fileName,
      mimeType: preview.mimeType,
    );
  }

  /// 统一图片确认：预览 + 原图开关 + 可选编辑。取消返回 null。
  Future<List<ChatImageDraft>?> _confirmImageDrafts(
    List<ChatImageDraft> drafts,
  ) async {
    if (drafts.isEmpty) return null;
    if (!mounted) return null;
    // GIF 无需确认页上的原图选项，但仍走同一预览以便统一发送。
    return openChatImageBatchPreview(context, drafts: drafts);
  }

  Future<void> _emitPreparedImageDrafts(
    List<ChatImageDraft> drafts, {
    required String sourceLabel,
  }) async {
    if (drafts.isEmpty) return;
    if (_useDesktopAttachmentStaging) {
      for (final draft in drafts) {
        final bytes = draft.sendAsOriginal && !draft.edited
            ? draft.sourceBytes
            : draft.bytes;
        final fileName = draft.uploadFileName;
        if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) continue;
        _stageDesktopAttachment(
          bytes: bytes,
          fileName: fileName,
          mimeType:
              lookupMimeType(fileName) ??
              (draft.sendAsOriginal && !draft.edited
                  ? (lookupMimeType(draft.sourceFileName) ?? 'image/*')
                  : 'image/jpeg'),
          isImage: true,
          sourceLabel: sourceLabel,
        );
      }
      return;
    }

    final cancel = ChatUploadCancelToken();
    await _guardSend(() async {
      final total = drafts.length;
      final conversationId = _requireReadyConversationId();
      final mediaGroupId = total > 1
          ? 'img-$conversationId-${DateTime.now().microsecondsSinceEpoch}'
          : null;
      var done = 0;
      for (final draft in drafts) {
        cancel.throwIfCancelled();
        final bytes = draft.sendAsOriginal && !draft.edited
            ? draft.sourceBytes
            : draft.bytes;
        final fileName = draft.uploadFileName;
        if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) {
          done++;
          continue;
        }
        final mimeType =
            lookupMimeType(fileName) ??
            (draft.sendAsOriginal && !draft.edited
                ? (lookupMimeType(draft.sourceFileName) ?? 'image/*')
                : 'image/jpeg');
        final baseDone = done;
        _beginUpload(
          total > 1 ? '上传图片 (${baseDone + 1}/$total)' : '上传图片',
          previewBytes: bytes,
          kind: 'IMAGE',
          fileName: fileName,
        );
        await _service.sendImage(
          conversationId: conversationId,
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          sourceLabel: sourceLabel,
          extraPayload: mediaGroupId == null
              ? null
              : <String, dynamic>{'mediaGroupId': mediaGroupId},
          preparePreview: () => _prepareChatImagePreview(bytes, fileName),
          onProgress: (p) => _setUploadProgress(
            (baseDone + p) / total,
            label: total > 1 ? '上传图片 (${baseDone + 1}/$total)' : '上传图片',
          ),
          cancelToken: cancel,
        );
        done++;
      }
    }, cancelToken: cancel);
  }

  Future<void> _sendImageFrom(ImageSource source, String label) async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    if (source == ImageSource.camera && !await _ensureCameraPermission()) {
      return;
    }
    if (source == ImageSource.gallery && !await _ensurePhotosPermission()) {
      return;
    }
    final picked = await _imagePicker.pickImage(source: source);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final fileName = picked.name.isNotEmpty
        ? picked.name
        : 'image-${DateTime.now().millisecondsSinceEpoch}.jpg';
    if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) return;
    if (chatImageShouldSkipEditor(fileName: fileName)) {
      await _emitPreparedImageDrafts([
        ChatImageDraft(bytes: bytes, fileName: fileName, sendAsOriginal: true),
      ], sourceLabel: label);
      return;
    }
    final confirmed = await _confirmImageDrafts([
      ChatImageDraft(bytes: bytes, fileName: fileName),
    ]);
    if (confirmed == null || confirmed.isEmpty) return;
    await _emitPreparedImageDrafts(confirmed, sourceLabel: label);
  }

  /// 粘贴图片 / 文件（对齐拖入发送；PC 支持从资源管理器复制文件后 Ctrl+V）。
  Future<bool> _attemptPasteImage() async {
    if (_mediaBusy || _conversation == null || _conversation!.dissolved) {
      return false;
    }
    try {
      // 资源管理器复制文件时，剪贴板常同时带上文件名/路径文本。
      // 必须先认 CF_HDROP，否则会被当成正文贴进输入框。
      if (!kIsWeb) {
        try {
          final paths = ChatFileClipboard.existingLocalFiles(
            await Pasteboard.files(),
          );
          if (paths.isNotEmpty) {
            await _pasteLocalFilePaths(paths, sourceLabel: '粘贴');
            return true;
          }
        } catch (e) {
          debugPrint('[Chat] paste files failed: $e');
        }
      }

      try {
        final image = await Pasteboard.image;
        if (image != null && image.isNotEmpty && _looksLikeImageBytes(image)) {
          ChatFileClipboard.clear();
          await _sendPastedImageBytes(image);
          return true;
        }
      } catch (e) {
        debugPrint('[Chat] paste image failed: $e');
      }

      // 剪贴板已有普通文本（用户又复制了文字）时，绝不用旧的图片/文件备份抢粘贴。
      final clipText =
          (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
      final hasRealText =
          clipText.isNotEmpty &&
          !_isImageClipboardPlaceholder(clipText) &&
          !_isFileClipboardPlaceholder(clipText);
      if (hasRealText) {
        ChatImageClipboard.clear();
        ChatFileClipboard.clear();
        return false;
      }

      // 系统剪贴板拿不到时，回退到本应用「复制图片」的进程内备份。
      final mem = ChatImageClipboard.peek();
      if (mem != null) {
        await _sendPastedImageBytes(
          mem.bytes,
          fileName: mem.fileName,
          openEditor: false,
          sourceLabel: '粘贴',
        );
        return true;
      }
      // PC：本应用「复制文件」的进程内备份。
      if (isDesktopCommOnly) {
        final memFile = ChatFileClipboard.peek();
        if (memFile != null) {
          final localPath = (memFile.localPath ?? '').trim();
          if (memFile.bytes.isEmpty &&
              localPath.isNotEmpty &&
              !_isChatImageFileName(memFile.fileName) &&
              !isChatVideoFileName(memFile.fileName)) {
            await _sendFileSource(
              await ChatFileUploadSource.fromFile(XFile(localPath)),
              fileName: memFile.fileName,
              sourceLabel: '粘贴',
            );
            return true;
          }
          Uint8List bytes = memFile.bytes;
          if (bytes.isEmpty && (memFile.localPath ?? '').trim().isNotEmpty) {
            bytes = await XFile(memFile.localPath!.trim()).readAsBytes();
          }
          if (bytes.isNotEmpty) {
            if (_isChatImageFileName(memFile.fileName)) {
              await _sendPastedImageBytes(
                bytes,
                fileName: memFile.fileName,
                openEditor: false,
                sourceLabel: '粘贴',
              );
            } else if (isChatVideoFileName(memFile.fileName)) {
              final path = (memFile.localPath ?? '').trim();
              if (path.isNotEmpty) {
                await _sendVideoXFile(
                  XFile(path, name: memFile.fileName),
                  sourceLabel: '粘贴',
                );
              } else {
                await _sendFileBytes(
                  bytes,
                  fileName: memFile.fileName,
                  sourceLabel: '粘贴',
                );
              }
            } else {
              await _sendFileBytes(
                bytes,
                fileName: memFile.fileName,
                sourceLabel: '粘贴',
              );
            }
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('[Chat] paste attachment failed: $e');
    }
    return false;
  }

  /// 将剪贴板中的本地文件路径粘贴为图片 / 视频 / 文件（与拖入逻辑对齐）。
  Future<bool> _pasteLocalFilePaths(
    List<String> paths, {
    required String sourceLabel,
  }) async {
    final cleaned = paths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (cleaned.isEmpty) return false;

    const maxPaste = 20;
    if (cleaned.length > maxPaste) {
      _showToast('一次最多粘贴 $maxPaste 个文件');
    }
    final toSend = cleaned.take(maxPaste).toList();
    final imageDrafts = <ChatImageDraft>[];
    var handled = false;

    for (final path in toSend) {
      if (!mounted || _conversation == null || _conversation!.dissolved) {
        break;
      }
      final fileName = path.replaceAll('\\', '/').split('/').last;
      try {
        if (isDesktopCommOnly &&
            !_isChatImageFileName(fileName) &&
            !isChatVideoFileName(fileName) &&
            !isChatVideoXFile(XFile(path, name: fileName))) {
          await _sendFileSource(
            await ChatFileUploadSource.fromFile(XFile(path)),
            fileName: fileName,
            sourceLabel: sourceLabel,
          );
          handled = true;
          continue;
        }
        final bytes = await XFile(path).readAsBytes();
        if (bytes.isEmpty) {
          _showToast('$fileName 无法读取');
          continue;
        }
        if (_isChatImageFileName(fileName)) {
          if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) {
            continue;
          }
          imageDrafts.add(ChatImageDraft(bytes: bytes, fileName: fileName));
          handled = true;
        } else if (isDesktopCommOnly &&
            (isChatVideoFileName(fileName) ||
                isChatVideoXFile(XFile(path, name: fileName)))) {
          await _sendVideoXFile(
            XFile(path, name: fileName),
            sourceLabel: sourceLabel,
          );
          handled = true;
        } else if (isDesktopCommOnly) {
          await _sendFileBytes(
            bytes,
            fileName: fileName,
            sourceLabel: sourceLabel,
          );
          handled = true;
        }
      } catch (e) {
        _showToast('$fileName 粘贴失败：${friendlyErrorText(e)}', error: true);
      }
    }

    if (imageDrafts.isNotEmpty) {
      ChatFileClipboard.clear();
      if (imageDrafts.length == 1) {
        await _sendPastedImageBytes(
          imageDrafts.first.bytes,
          fileName: imageDrafts.first.fileName,
          sourceLabel: sourceLabel,
        );
      } else {
        final confirmed = await _confirmImageDrafts(imageDrafts);
        if (confirmed != null && confirmed.isNotEmpty) {
          await _emitPreparedImageDrafts(confirmed, sourceLabel: sourceLabel);
        }
      }
      return true;
    }
    return handled;
  }

  bool _isImageClipboardPlaceholder(String text) {
    final t = text.trim();
    return t == '[图片]' || t == '图片' || t == '发送了一张图片';
  }

  bool _isFileClipboardPlaceholder(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    return t == '[文件]' ||
        t == '文件' ||
        t.startsWith('[文件]') ||
        t.startsWith('[附件]');
  }

  bool _looksLikeImageBytes(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // JPEG
    if (bytes[0] == 0xFF && bytes[1] == 0xD8) return true;
    // PNG
    if (bytes[0] == 0x89 && bytes[1] == 0x50) return true;
    // GIF
    if (bytes[0] == 0x47 && bytes[1] == 0x49) return true;
    // BMP（Windows 剪贴板读回常见）
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return true;
    // WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45) {
      return true;
    }
    return false;
  }

  Future<void> _sendPastedImageBytes(
    Uint8List bytes, {
    String? fileName,
    String sourceLabel = '粘贴',
    bool openEditor = true,
  }) async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    final name =
        fileName ?? 'paste-${DateTime.now().millisecondsSinceEpoch}.png';
    if (!_checkSizeLimit(bytes.length, _maxImageBytes, name)) return;
    if (chatImageShouldSkipEditor(fileName: name)) {
      await _emitPreparedImageDrafts([
        ChatImageDraft(bytes: bytes, fileName: name, sendAsOriginal: true),
      ], sourceLabel: sourceLabel);
      return;
    }
    if (openEditor) {
      final confirmed = await _confirmImageDrafts([
        ChatImageDraft(bytes: bytes, fileName: name),
      ]);
      if (confirmed == null || confirmed.isEmpty) return;
      await _emitPreparedImageDrafts(confirmed, sourceLabel: sourceLabel);
      return;
    }
    // 多文件拖入时直接发送原始图片。
    final outBytes = bytes;
    final outName = name;
    if (!_checkSizeLimit(outBytes.length, _maxImageBytes, outName)) return;
    if (_useDesktopAttachmentStaging) {
      _stageDesktopAttachment(
        bytes: outBytes,
        fileName: outName,
        mimeType: lookupMimeType(outName) ?? 'image/jpeg',
        isImage: true,
        sourceLabel: sourceLabel,
      );
      return;
    }
    final cancel = ChatUploadCancelToken();
    await _guardSend(() async {
      _beginUpload(
        '上传图片',
        previewBytes: outBytes,
        kind: 'IMAGE',
        fileName: outName,
      );
      await _service.sendImage(
        conversationId: _requireReadyConversationId(),
        bytes: outBytes,
        fileName: outName,
        mimeType: lookupMimeType(outName) ?? 'image/jpeg',
        sourceLabel: sourceLabel,
        preparePreview: () => _prepareChatImagePreview(outBytes, outName),
        onProgress: (p) => _setUploadProgress(p),
        cancelToken: cancel,
      );
    }, cancelToken: cancel);
  }

  /// PC：冻屏框选（含本窗口）→ 预览编辑 → 发送。
  Future<void> _desktopScreenshotAndSend() async {
    if (!isDesktopCommOnly || _mediaBusy || _conversation == null) return;
    if (_conversation!.dissolved) {
      _showToast('会话已解散，无法发送');
      return;
    }

    Uint8List? image;
    try {
      image = await captureDesktopRegionScreenshot();
    } catch (e) {
      if (!mounted) return;
      final msg = friendlyErrorText(e);
      if (msg.contains('取消')) return;
      _showToast('截图失败：$msg', error: true);
      return;
    }
    if (!mounted) return;
    if (image == null || image.isEmpty) return;

    await _sendPastedImageBytes(
      image,
      fileName: 'screenshot-${DateTime.now().millisecondsSinceEpoch}.png',
      sourceLabel: '截图',
      openEditor: true,
    );
  }

  /// Ctrl+Alt+A：窗口聚焦时全局可触发（不依赖当前 Focus 落在哪个输入框）。
  bool _onDesktopScreenshotHotkey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyA) return false;
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (!ctrl || !alt) return false;
    if (_mediaBusy || _conversation == null || _conversation!.dissolved) {
      return true;
    }
    unawaited(_desktopScreenshotAndSend());
    return true;
  }

  /// PC：系统文件对话框选图/视频（Windows 上 image_picker 基本选不到视频）。
  Future<List<XFile>> _pickDesktopAlbumOrVideo({
    required bool videoOnly,
  }) async {
    final videos = XTypeGroup(
      label: 'videos',
      extensions: kChatVideoPickExtensions,
    );
    if (videoOnly) {
      try {
        return await openFiles(acceptedTypeGroups: [videos]);
      } catch (_) {
        return openFiles();
      }
    }
    const images = XTypeGroup(
      label: 'images',
      extensions: <String>[
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'bmp',
        'heic',
        'heif',
      ],
    );
    try {
      return await openFiles(acceptedTypeGroups: [images, videos]);
    } catch (_) {
      try {
        return await openFiles(acceptedTypeGroups: [images]);
      } catch (_) {
        return openFiles();
      }
    }
  }

  Future<void> _pickAndSendVideo() async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    List<XFile> picked;
    if (isDesktopCommOnly) {
      picked = await _pickDesktopAlbumOrVideo(videoOnly: true);
    } else {
      if (!await _ensurePhotosPermission()) return;
      final one = await _imagePicker.pickVideo(source: ImageSource.gallery);
      picked = one == null ? const <XFile>[] : <XFile>[one];
    }
    if (picked.isEmpty) return;
    for (final file in picked) {
      if (!mounted || _conversation == null) return;
      if (!isChatVideoXFile(file)) {
        _showToast('请选择视频文件');
        continue;
      }
      await _sendVideoXFile(file, sourceLabel: '视频');
    }
  }

  Future<void> _sendMultiImagesFromGallery() async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;

    // 相册同时可选图片 + 视频（对齐微信）。PC 走文件对话框，避免选不到视频。
    List<XFile> picked;
    if (isDesktopCommOnly) {
      picked = await _pickDesktopAlbumOrVideo(videoOnly: false);
    } else {
      if (!await _ensurePhotosPermission()) return;
      try {
        picked = await _imagePicker.pickMultipleMedia();
      } catch (_) {
        try {
          picked = await _imagePicker.pickMultiImage();
        } catch (e) {
          if (mounted) {
            _showToast('无法打开相册：${friendlyErrorText(e)}', error: true);
          }
          return;
        }
      }
    }
    if (picked.isEmpty) return;

    final imageFiles = <XFile>[];
    final videoFiles = <XFile>[];
    for (final file in picked) {
      if (isChatVideoXFile(file)) {
        videoFiles.add(file);
      } else {
        imageFiles.add(file);
      }
    }

    for (final video in videoFiles) {
      if (!mounted || _conversation == null) return;
      await _sendVideoXFile(video, sourceLabel: '相册');
    }
    if (imageFiles.isEmpty) return;

    final drafts = <ChatImageDraft>[];
    for (final file in imageFiles) {
      final bytes = await file.readAsBytes();
      final fileName = file.name.isNotEmpty
          ? file.name
          : 'image-${DateTime.now().millisecondsSinceEpoch}.jpg';
      if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) continue;
      drafts.add(ChatImageDraft(bytes: bytes, fileName: fileName));
    }
    if (drafts.isEmpty) return;
    if (!mounted) return;

    final confirmed = await _confirmImageDrafts(drafts);
    if (confirmed == null || confirmed.isEmpty) return;
    await _emitPreparedImageDrafts(confirmed, sourceLabel: '多图');
  }

  /// 长按拍照：录制小视频（最长 60 秒）。
  Future<void> _recordAndSendVideo() async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    if (!await _ensureCameraPermission()) return;
    if (!await ensureMicrophonePermission()) {
      _showToast(microphonePermissionHint(await Permission.microphone.status));
      return;
    }
    final picked = await _imagePicker.pickVideo(
      source: ImageSource.camera,
      maxDuration: kChatVideoRecordMaxDuration,
    );
    if (picked == null) return;
    await _sendVideoXFile(picked, sourceLabel: '拍摄');
  }

  Future<void> _sendVideoXFile(
    XFile file, {
    required String sourceLabel,
  }) async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    final fileName = file.name.isNotEmpty
        ? file.name
        : 'video-${DateTime.now().millisecondsSinceEpoch}.mp4';
    final cancel = ChatUploadCancelToken();
    await _guardSend(() async {
      _beginUpload('上传视频', kind: 'VIDEO', fileName: fileName);
      cancel.throwIfCancelled();
      ChatVideoPrepared prepared;
      try {
        if (file.path.isNotEmpty && !kIsWeb) {
          prepared = await prepareChatVideoForSend(
            path: file.path,
            preferredName: fileName,
            onProgress: (p) {
              cancel.throwIfCancelled();
              _setUploadProgress(p * 0.35, label: '压缩视频');
            },
          );
        } else {
          final bytes = await file.readAsBytes();
          cancel.throwIfCancelled();
          prepared = await prepareChatVideoBytesForSend(
            bytes: bytes,
            fileName: fileName,
          );
        }
      } on ChatUploadCancelledException {
        rethrow;
      } catch (e) {
        if (cancel.isCancelled) throw const ChatUploadCancelledException();
        throw Exception(friendlyErrorText(e));
      }
      cancel.throwIfCancelled();
      _beginUpload(
        '上传视频',
        previewBytes: prepared.thumbnailBytes,
        kind: 'VIDEO',
        fileName: prepared.fileName,
        videoDurationSec: prepared.durationSec,
        videoWidth: prepared.width,
        videoHeight: prepared.height,
      );
      await _service.sendVideo(
        conversationId: _requireReadyConversationId(),
        bytes: prepared.bytes,
        fileName: prepared.fileName,
        mimeType: prepared.mimeType,
        durationSec: prepared.durationSec,
        thumbnailBytes: prepared.thumbnailBytes,
        width: prepared.width,
        height: prepared.height,
        onProgress: (p) => _setUploadProgress(0.35 + p * 0.65, label: '上传视频'),
        cancelToken: cancel,
      );
    }, cancelToken: cancel);
  }

  Future<void> _sendFile() async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    final file = await openFile();
    if (file == null) return;
    final fileName = file.name.isNotEmpty
        ? file.name
        : file.path.replaceAll('\\', '/').split('/').last;
    if (isChatVideoXFile(file) || isChatVideoFileName(fileName)) {
      await _sendVideoXFile(
        XFile(
          file.path,
          name: fileName,
          mimeType: file.mimeType ?? lookupMimeType(fileName),
        ),
        sourceLabel: '文件',
      );
      return;
    }
    await _sendFileSource(
      await ChatFileUploadSource.fromFile(file),
      fileName: fileName,
      sourceLabel: '文件',
      declaredMimeType: _useDesktopAttachmentStaging ? file.mimeType : null,
    );
  }

  Future<void> _sendFileSource(
    ChatFileUploadSource source, {
    required String fileName,
    String sourceLabel = '拖入',
    String? declaredMimeType,
  }) async {
    if (!mounted || _conversation == null || _mediaBusy) return;
    if (!_checkSizeLimit(source.length, _maxFileBytes, fileName)) return;
    final mimeType =
        declaredMimeType ??
        lookupMimeType(fileName) ??
        'application/octet-stream';
    if (_useDesktopAttachmentStaging) {
      _stageDesktopAttachment(
        bytes: Uint8List(0),
        uploadSource: source,
        fileName: fileName,
        mimeType: mimeType,
        isImage: false,
        sourceLabel: sourceLabel,
      );
      return;
    }
    final cancel = ChatUploadCancelToken();
    await _guardSend(() async {
      _beginUpload('上传文件', kind: 'FILE', fileName: fileName);
      await ChatFileUploadCoordinator.instance.sendFile(
        session: widget.session,
        conversationId: _requireReadyConversationId(),
        source: source,
        fileName: fileName,
        mimeType: mimeType,
        cancelToken: cancel,
      );
    }, cancelToken: cancel);
  }

  Future<void> _sendFileBytes(
    Uint8List bytes, {
    required String fileName,
    String sourceLabel = '拖入',
  }) async {
    final conv = _conversation;
    if (conv == null || _mediaBusy) return;
    if (!_checkSizeLimit(bytes.length, _maxFileBytes, fileName)) return;
    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    if (_useDesktopAttachmentStaging) {
      _stageDesktopAttachment(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        isImage: false,
        sourceLabel: sourceLabel,
      );
      return;
    }
    final cancel = ChatUploadCancelToken();
    await _guardSend(() async {
      _beginUpload('上传文件', kind: 'FILE', fileName: fileName);
      await ChatFileUploadCoordinator.instance.sendFile(
        session: widget.session,
        conversationId: _requireReadyConversationId(),
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        cancelToken: cancel,
      );
    }, cancelToken: cancel);
  }

  static bool _isChatImageFileName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.heic') ||
        lower.endsWith('.heif');
  }

  Future<void> _onDesktopFilesDropped(DropDoneDetails detail) async {
    final conv = _conversation;
    if (!_supportsDesktopFileDrop ||
        !desktopDropLive(context) ||
        conv == null ||
        conv.dissolved ||
        _messageMultiSelectMode) {
      return;
    }
    if (_mediaBusy) {
      _showToast('正在上传，请稍后再拖入');
      return;
    }

    final accessed = <Uint8List>[];
    try {
      final files = <XFile>[];
      for (final item in detail.files) {
        if (item is DropItemDirectory) continue;
        final bookmark = item.extraAppleBookmark;
        if (bookmark != null && bookmark.isNotEmpty) {
          try {
            final ok = await DesktopDrop.instance
                .startAccessingSecurityScopedResource(bookmark: bookmark);
            if (ok) accessed.add(bookmark);
          } catch (_) {}
        }
        files.add(item);
      }
      if (files.isEmpty) {
        _showToast('请拖入文件或图片（不支持文件夹）');
        return;
      }
      if (!kIsWeb &&
          ChatDesktopFileDragSession.shouldIgnoreChatDrop(
            files.map((f) => f.path),
          )) {
        return;
      }
      const maxDrop = 20;
      if (files.length > maxDrop) {
        _showToast('一次最多拖入 $maxDrop 个文件');
      }
      final toSend = files.take(maxDrop).toList();
      for (var i = 0; i < toSend.length; i++) {
        if (!mounted || _conversation == null || _conversation!.dissolved) {
          return;
        }
        final file = toSend[i];
        final fileName = file.name.isNotEmpty
            ? file.name
            : file.path.replaceAll('\\', '/').split('/').last;
        final isImg = _isChatImageFileName(fileName);
        final isVid = isChatVideoXFile(file) || isChatVideoFileName(fileName);
        if (isVid) {
          await _sendVideoXFile(file, sourceLabel: '拖入');
          continue;
        }
        if (isImg) {
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty) {
            _showToast('$fileName 无法读取');
            continue;
          }
          if (!_checkSizeLimit(bytes.length, _maxImageBytes, fileName)) {
            continue;
          }
          _stageDesktopAttachment(
            bytes: bytes,
            fileName: fileName,
            mimeType: file.mimeType ?? lookupMimeType(fileName) ?? 'image/jpeg',
            isImage: true,
            sourceLabel: '拖入',
          );
          continue;
        }
        if (!kIsWeb) {
          final uploadSource = await ChatFileUploadSource.fromFile(file);
          _stageDesktopAttachment(
            bytes: Uint8List(0),
            uploadSource: uploadSource,
            fileName: fileName,
            mimeType:
                file.mimeType ??
                lookupMimeType(fileName) ??
                'application/octet-stream',
            isImage: false,
            sourceLabel: '拖入',
          );
        } else {
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty) {
            _showToast('$fileName 无法读取');
            continue;
          }
          _stageDesktopAttachment(
            bytes: bytes,
            fileName: fileName,
            mimeType:
                file.mimeType ??
                lookupMimeType(fileName) ??
                'application/octet-stream',
            isImage: false,
            sourceLabel: '拖入',
          );
        }
      }
    } catch (e) {
      _showToast('拖入发送失败：${friendlyErrorText(e)}', error: true);
    } finally {
      for (final bookmark in accessed) {
        try {
          await DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: bookmark,
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _startHoldRecord(Offset focalPoint) async {
    if (_mediaBusy || _recording) return;
    if (MeetingLiveController.instance.isActive) {
      _showToast('会议录音进行中，暂无法发送语音');
      return;
    }
    if (!NativeAudioRecorder.isSupported) {
      _showToast('当前环境不支持录音');
      return;
    }
    if (!kIsWeb) {
      final mic = await ensureMicrophonePermission();
      if (!mic) {
        _showToast('请先允许麦克风权限');
        return;
      }
    }
    try {
      await NativeAudioRecorder.instance.start();
      _recordTicker?.cancel();
      setState(() {
        _recording = true;
        _recordHoldAction = VoiceHoldAction.none;
        _recordFocalPoint = focalPoint;
        _recordDurationMs = 0;
      });
      _recordTicker = Timer.periodic(const Duration(milliseconds: 120), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordDurationMs += 120);
        // 最长 60 秒，到点强制发送语音（忽略当前取消/转文字手势）。
        if (_recordDurationMs >= kVoiceRecordMaxDurationMs) {
          _recordTicker?.cancel();
          _recordHoldAction = VoiceHoldAction.none;
          _showToast('已达最长 60 秒，自动发送');
          unawaited(_finishHoldRecord());
        }
      });
    } catch (e) {
      if (e is NativeAudioRecorderBusyException) {
        _showToast(e.message);
        return;
      }
      _showToast('录音启动失败：${friendlyErrorText(e)}');
    }
  }

  Future<void> _finishHoldRecord() async {
    if (!_recording) return;
    if (_recordWillCancel) {
      await _cancelHoldRecordInternal(showHint: true);
      return;
    }
    final transcribe = !isDesktopCommOnly && _recordWillTranscribe;
    _recordTicker?.cancel();
    setState(() {
      _recording = false;
      _recordHoldAction = VoiceHoldAction.none;
      _recordFocalPoint = null;
    });
    try {
      final recorded = await NativeAudioRecorder.instance.stop();
      if (recorded == null) return;
      if (recorded.durationMs < 500) {
        _showToast('录音时间太短');
        return;
      }
      final conv = _conversation;
      if (conv == null) return;
      final file = XFile(recorded.path);
      final bytes = await file.readAsBytes();
      final fileName = Uri.file(recorded.path).pathSegments.isEmpty
          ? 'voice-${DateTime.now().millisecondsSinceEpoch}.m4a'
          : Uri.file(recorded.path).pathSegments.last;
      final mimeType = lookupMimeType(fileName) ?? 'audio/mp4';
      final durationSec = (recorded.durationMs / 1000).ceil();
      if (transcribe) {
        try {
          // 录音草稿只在当前编辑面板使用，不写入消息转写缓存。
          final text = await _service.transcribeVoice(
            bytes: bytes,
            fileName: fileName,
          );
          if (mounted) {
            await _showVoiceTranscriptComposer(
              text,
              originalBytes: bytes,
              originalFilePath: recorded.path,
              fileName: fileName,
              mimeType: mimeType,
              durationSec: durationSec,
            );
          }
        } catch (e) {
          if (mounted) {
            // ASR 错误已在 ConversationService 里转成中文，避免再被友好文案盖掉。
            final detail = friendlyErrorText(
              e,
              fallback: e.toString().replaceFirst(
                RegExp(r'^Exception:\s*'),
                '',
              ),
            );
            _showToast(
              detail.startsWith('转写') || detail.startsWith('语音')
                  ? detail
                  : '转写失败：$detail',
              error: true,
            );
          }
        }
        return;
      }
      await _guardSend(() async {
        await _service.sendAudio(
          conversationId: _requireReadyConversationId(),
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          durationSec: durationSec,
        );
      });
    } catch (e) {
      _showToast('录音发送失败：${friendlyErrorText(e)}');
    }
  }

  Future<void> _cancelHoldRecordInternal({required bool showHint}) async {
    if (!_recording) return;
    _recordTicker?.cancel();
    setState(() {
      _recording = false;
      _recordHoldAction = VoiceHoldAction.none;
      _recordFocalPoint = null;
      _recordDurationMs = 0;
    });
    try {
      await NativeAudioRecorder.instance.cancel();
    } catch (_) {}
    if (showHint) _showToast('已取消发送');
  }

  void _onRecordMove(LongPressMoveUpdateDetails details) {
    if (!_recording) return;
    final action = resolveVoiceHoldAction(
      details.globalPosition,
      MediaQuery.sizeOf(context),
      transcribeEnabled: !isDesktopCommOnly,
    );
    setState(() {
      _recordHoldAction = action;
      _recordFocalPoint = details.globalPosition;
    });
  }

  void _beginDownload(String fileKey) {
    if (!mounted) return;
    _activeDownloadCancel = ChatUploadCancelToken();
    _downloadProgressClock
      ..reset()
      ..start();
    _lastDownloadProgressUpdate = -200;
    setState(() {
      _downloadingFileKey = fileKey.isEmpty ? '__download__' : fileKey;
      _downloadProgress = 0;
    });
  }

  void _setDownloadProgress(double progress) {
    if (!mounted || !_downloadingMedia) return;
    final now = _downloadProgressClock.elapsedMilliseconds;
    if (progress < 1 && now - _lastDownloadProgressUpdate < 200) return;
    _lastDownloadProgressUpdate = now;
    setState(() {
      _downloadProgress = progress.clamp(0.0, 1.0);
    });
  }

  void _endDownload() {
    if (_activeDownloadCancel != null) {
      _activeDownloadCancel = null;
    }
    if (!mounted) return;
    setState(() {
      _downloadingFileKey = null;
      _downloadProgress = 0;
    });
  }

  void _cancelPendingDownload() {
    _activeDownloadCancel?.cancel();
  }

  bool get _downloadingMedia => _downloadingFileKey != null;

  double? _downloadProgressFor(Map<String, dynamic>? payload) {
    final key = _downloadingFileKey;
    if (key == null) return null;
    final fileKey = _fileCacheKey(payload);
    if (fileKey.isEmpty) {
      return key == '__download__'
          ? (_downloadProgress <= 0 ? 0.01 : _downloadProgress)
          : null;
    }
    if (fileKey != key) return null;
    return _downloadProgress <= 0 ? 0.01 : _downloadProgress;
  }

  VoidCallback? _downloadCancelFor(Map<String, dynamic>? payload) {
    if (_downloadProgressFor(payload) == null) return null;
    return _cancelPendingDownload;
  }

  void _beginUpload(
    String label, {
    Uint8List? previewBytes,
    String kind = '',
    String fileName = '',
    int videoDurationSec = 0,
    int? videoWidth,
    int? videoHeight,
  }) {
    if (!mounted) return;
    setState(() {
      _uploadLabel = label;
      _uploadProgress = 0;
      _pendingUploadBytes = previewBytes;
      _pendingUploadKind = kind.toUpperCase();
      _pendingUploadName = fileName;
      _pendingVideoDurationSec = videoDurationSec;
      _pendingVideoWidth = videoWidth;
      _pendingVideoHeight = videoHeight;
    });
  }

  void _setUploadProgress(double progress, {String? label}) {
    if (!mounted) return;
    setState(() {
      _uploadProgress = progress.clamp(0.0, 1.0);
      if (label != null) _uploadLabel = label;
      if (label == null && _pendingUploadKind == 'FILE') {
        if (progress >= 0.99) {
          _uploadLabel = '正在完成发送';
        } else if (_uploadLabel == '正在完成发送') {
          _uploadLabel = '上传文件';
        }
      }
    });
  }

  void _cancelPendingUpload() {
    _activeUploadCancel?.cancel();
    final conversationId =
        _conversation?.id ?? widget.conversationHint?.id ?? 0;
    if (conversationId > 0) {
      ChatFileUploadCoordinator.instance.cancelForConversation(conversationId);
    }
  }

  Future<void> _sendSticker(Map<String, dynamic> sticker) async {
    if (_uploading || _mediaBusy || (_conversation?.dissolved ?? false)) return;
    final objectKey = (sticker['objectKey'] ?? '').toString().trim();
    if (objectKey.isEmpty) {
      _showToast('表情资源地址无效');
      return;
    }
    await _guardSend(() async {
      final name = (sticker['fileName'] ?? 'sticker').toString();
      await _service.sendMessageRaw(
        conversationId: _requireReadyConversationId(),
        kind: 'IMAGE',
        bodyText: '',
        payload: <String, dynamic>{
          'objectKey': objectKey,
          'fileName': name,
          'mimeType': (sticker['mimeType'] ?? 'image/png').toString(),
          'mediaBucket': 'im-stickers',
          'isSticker': true,
          'noCollapse': true,
          'stickerPackId': sticker['stickerPackId'],
          'stickerPackName': sticker['stickerPackName'],
          'stickerAssetId': sticker['id'],
        },
      );
    });
    if (mounted) setState(() => _emojiOpen = false);
  }

  Future<void> _guardSend(
    Future<void> Function() task, {
    ChatUploadCancelToken? cancelToken,
    bool ensureCurrentConversation = true,
    bool desktopAttachmentFeedback = false,
  }) async {
    _activeUploadCancel = cancelToken;
    setState(() => _uploading = true);
    try {
      if (ensureCurrentConversation && (_conversation?.id ?? 0) <= 0) {
        final ready = await _ensureConversationReadyForSend();
        if (ready == null || ready.id <= 0) {
          throw Exception('会话未就绪');
        }
      }
      await task();
      if (!mounted) return;
      // 与普通文本发送一致：退出定位态，回到最新消息端并贴底。
      setState(() {
        _locatedMode = false;
        _hasNewer = false;
        _forceLatestMode = true;
        _enterStickBottomPending = true;
        _awayFromLatest = false;
      });
      _clearStableHistoryViewport();
      await _load(silent: true);
      if (!mounted) return;
      setState(_clearPendingNewMessages);
      _scrollToPreferredAnchor(force: true);
    } on ChatUploadCancelledException {
      if (mounted) {
        if (desktopAttachmentFeedback &&
            isDesktopCommOnly &&
            _desktopComposerAttachments.isNotEmpty) {
          setState(() {
            _desktopAttachmentNotice = '已取消上传，未发送附件已保留';
            _desktopAttachmentFailed = false;
          });
        }
        _showToast('已取消上传');
      }
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        if (mounted) {
          if (desktopAttachmentFeedback &&
              isDesktopCommOnly &&
              _desktopComposerAttachments.isNotEmpty) {
            setState(() {
              _desktopAttachmentNotice = '已取消上传，未发送附件已保留';
              _desktopAttachmentFailed = false;
            });
          }
          _showToast('已取消上传');
        }
      } else {
        if (mounted &&
            desktopAttachmentFeedback &&
            isDesktopCommOnly &&
            _desktopComposerAttachments.isNotEmpty) {
          setState(() {
            _desktopAttachmentNotice = '发送未完成，未发送附件已保留';
            _desktopAttachmentFailed = true;
          });
        }
        _showToast('发送失败：${friendlyErrorText(e)}');
      }
    } finally {
      if (_activeUploadCancel == cancelToken) {
        _activeUploadCancel = null;
      }
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadLabel = null;
          _uploadProgress = 0;
          _pendingUploadBytes = null;
          _pendingUploadKind = '';
          _pendingUploadName = '';
          _pendingVideoDurationSec = 0;
          _pendingVideoWidth = null;
          _pendingVideoHeight = null;
        });
      }
    }
  }

  int _requireReadyConversationId() {
    final id = _conversation?.id ?? 0;
    if (id <= 0) throw Exception('会话未就绪');
    return id;
  }

  Widget _buildPendingUploadBubble() {
    if (!isDesktopCommOnly) return _buildPendingUploadPreview();
    final progress = _uploadProgress;
    return DesktopAttachmentFeedback(
      label:
          '${_uploadLabel ?? '上传中'} · ${progress <= 0
              ? '准备中'
              : progress >= 1
              ? '正在确认发送'
              : '${(progress * 100).floor()}%'}',
      fileName: _pendingUploadName,
      progress: progress,
      onCancel: _cancelPendingUpload,
    );
  }

  Widget _buildPendingUploadPreview() {
    final progress = _uploadProgress;
    final kind = _pendingUploadKind;
    final name = _pendingUploadName.isNotEmpty
        ? _pendingUploadName
        : (_uploadLabel ?? '上传中');
    final bytes = _pendingUploadBytes;
    if (kind == 'VIDEO') {
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: ChatVideoBubble(
            mine: true,
            thumbnailBytes: bytes,
            durationSec: _pendingVideoDurationSec,
            width: _pendingVideoWidth,
            height: _pendingVideoHeight,
            uploadProgress: progress <= 0 ? 0.01 : progress,
            onTap: () {},
            onCancelUpload: _cancelPendingUpload,
          ),
        ),
      );
    }
    if (kind == 'IMAGE' && bytes != null && bytes.isNotEmpty) {
      final box = chatImageBubbleMaxSize(context);
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: box.width * 0.72,
              height: box.width * 0.72,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(bytes, fit: BoxFit.cover),
                  Container(
                    color: DunesColors.resolve(
                      context,
                      Colors.black45,
                      role: DunesColorRole.surface,
                    ),
                  ),
                  Center(
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: CircularProgressIndicator(
                        value: progress > 0 && progress < 1 ? progress : null,
                        strokeWidth: 3,
                        color: DunesColors.resolve(context, Colors.white),
                        backgroundColor: DunesColors.resolve(
                          context,
                          Colors.white24,
                          role: DunesColorRole.surface,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Material(
                      color: DunesColors.resolve(
                        context,
                        Colors.black,
                        role: DunesColorRole.surface,
                      ).withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _cancelPendingUpload,
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: DunesColors.resolve(context, Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (progress > 0)
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: Text(
                        '${(progress * 100).round()}%',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: DunesColors.resolve(context, Colors.white),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
        child: ChatFileAttach(
          fileName: name,
          mine: true,
          fileSizeBytes: bytes?.length,
          onTap: () {},
          uploadProgress: progress <= 0 ? 0.01 : progress,
          onCancelUpload: _cancelPendingUpload,
        ),
      ),
    );
  }

  static const _recallWindow = Duration(minutes: 10);

  bool _canRecallMessage(NativeChatMessage m) {
    if (m.id <= 0 || m.senderUserId != widget.session.userId) return false;
    final created = m.createdAt;
    if (created == null) return false;
    return DateTime.now().difference(created) < _recallWindow;
  }

  Future<void> _tryRecallMessage(NativeChatMessage m) async {
    final conv = _conversation;
    if (conv == null || m.id <= 0 || m.senderUserId != widget.session.userId)
      return;
    if (!_canRecallMessage(m)) {
      _showToast('撤回失败：已超过可撤回时间');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('撤回消息'),
        content: const Text('确认撤回这条消息吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('撤回'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.recallMessage(conversationId: conv.id, messageId: m.id);
      await _load(silent: true);
      _restoreRecalledTextToComposer(m);
    } catch (e) {
      _showToast('撤回失败：${friendlyErrorText(e)}');
    }
  }

  /// 撤回成功后保留发送前的文本，用户可以修改后重新发送。
  /// 只对文本消息恢复，图片/文件/语音没有可编辑的文本草稿。
  void _restoreRecalledTextToComposer(NativeChatMessage message) {
    if (message.kind.trim().toUpperCase() != 'TEXT') return;
    final text = message.bodyText;
    if (text.trim().isEmpty || !mounted) return;
    if (_inputController.text.trim().isNotEmpty) {
      _showToast('消息已撤回，输入框已有内容，未覆盖现有草稿');
      return;
    }
    _inputController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _lastComposeText = text;
    _persistComposeDraft(flush: true);
    _inputFocusNode.requestFocus();
  }

  Future<void> _showReadReceipts(NativeChatMessage m) async {
    final conv = _conversation;
    if (conv == null || m.id <= 0) return;
    try {
      final members = _groupMembers.isNotEmpty
          ? _groupMembers
          : await _service.fetchConversationMembers(conv.id);
      if (_groupMembers.isEmpty) _groupMembers = members;
      final statusRows = await _service.fetchGroupReadStatus(conv.id);
      final receiptRows = await _service.fetchMessageReadReceipts(
        conversationId: conv.id,
        messageId: m.id,
      );
      final reads = <int, int>{};
      for (final row in statusRows) {
        final uid = (row['userId'] as num?)?.toInt() ?? 0;
        final lastRead =
            (row['lastReadMessageId'] as num?)?.toInt() ??
            (row['readMessageId'] as num?)?.toInt() ??
            (row['lastRead'] as num?)?.toInt() ??
            0;
        if (uid > 0 && uid != widget.session.userId && lastRead > 0) {
          reads[uid] = lastRead;
        }
      }
      for (final row in receiptRows) {
        final uid = (row['userId'] as num?)?.toInt() ?? 0;
        final lastRead =
            (row['lastReadMessageId'] as num?)?.toInt() ??
            (row['readMessageId'] as num?)?.toInt() ??
            (row['lastRead'] as num?)?.toInt() ??
            m.id;
        if (uid > 0 && uid != widget.session.userId && lastRead > 0) {
          final prev = reads[uid] ?? 0;
          if (lastRead > prev) reads[uid] = lastRead;
        }
      }
      if (reads.isNotEmpty && mounted) {
        setState(() => _groupReadMap = Map<int, int>.from(reads));
      }
      final readRows = <_GroupReadPerson>[];
      final unreadRows = <_GroupReadPerson>[];
      for (final member in members) {
        final uid = (member['userId'] as num?)?.toInt() ?? 0;
        if (uid <= 0 || uid == widget.session.userId) continue;
        final person = _GroupReadPerson(
          uid: uid,
          name: (member['displayName'] ?? member['name'] ?? '用户$uid')
              .toString(),
          sub: _memberDeptTitle(member),
          avatarPreset: _memberAvatarPreset(member),
          avatarObjectKey: _memberAvatarObjectKey(member),
        );
        if ((reads[uid] ?? 0) >= m.id) {
          readRows.add(person);
        } else {
          unreadRows.add(person);
        }
      }
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) {
          return _GroupReadSheet(
            readRows: readRows,
            unreadRows: unreadRows,
            avatarService: _service,
          );
        },
      );
    } catch (e) {
      _showToast('读取已读明细失败：${friendlyErrorText(e)}');
    }
  }

  String _memberDeptTitle(Map<String, dynamic> member) {
    final parts = <String>[];
    final dept = (member['department'] ?? member['departmentName'] ?? '')
        .toString()
        .trim();
    final title =
        (member['title'] ?? member['roleLabel'] ?? member['role'] ?? '')
            .toString()
            .trim();
    if (dept.isNotEmpty) parts.add(dept);
    if (title.isNotEmpty) parts.add(title);
    return parts.join(' · ');
  }

  Future<void> _onMessageActions(
    NativeChatMessage m,
    bool mine, {
    Offset? anchor,
    String? selectedText,
  }) async {
    if (_isSystemKind(m.kind)) return;
    if (_messageActionsMenuOpen) return;
    _messageActionsMenuOpen = true;
    try {
      final kind = m.kind.toUpperCase();
      final isFile = kind == 'FILE';
      final isImage = kind == 'IMAGE';
      final isAudio = kind == 'AUDIO';
      final desktop = isDesktopCommOnly;
      final attachmentName = _mediaDownloadFileName(m);
      final fileDownloaded =
          isFile && _isFileDownloaded(m.payload, attachmentName);
      final canSaveFileToKb =
          (isFile || isImage || isAudio) &&
          chatFileSupportsKbUpload(attachmentName, m.payload);
      if (isFile) {
        await _ensureDriveSavedKnown(m.payload);
      }
      final driveSaved = isFile && _isDriveSaved(m.payload);
      final actions = <_MessageQuickAction>[
        if (desktop && isFile) ...[
          const _MessageQuickAction(
            id: 'open_file',
            label: '打开',
            icon: Icons.open_in_new_rounded,
          ),
          const _MessageQuickAction(
            id: 'reveal_file',
            label: '打开文件夹',
            icon: Icons.folder_open_rounded,
          ),
        ],
        if (desktop && isImage) ...[
          const _MessageQuickAction(
            id: 'popup_preview',
            label: '弹框预览',
            icon: Icons.photo_size_select_large_outlined,
          ),
          const _MessageQuickAction(
            id: 'reveal_file',
            label: '打开文件夹',
            icon: Icons.folder_open_rounded,
          ),
        ],
        if (isAudio)
          const _MessageQuickAction(
            id: 'transcribe',
            label: '转文字',
            icon: Icons.text_fields_rounded,
          ),
        const _MessageQuickAction(
          id: 'quote',
          label: '引用',
          icon: Icons.format_quote_outlined,
        ),
        if (kEnableTurtleQuickAsk && widget.session.effectiveTurtleAccess)
          _MessageQuickAction(
            id: 'ask_turtle',
            label: MeetingMinutesChatShare.fromPayload(m.payload) != null
                ? 'AI 分析'
                : '问 Turtle',
            icon: Icons.auto_awesome_rounded,
          ),
        const _MessageQuickAction(
          id: 'forward',
          label: '转发',
          icon: Icons.shortcut_rounded,
        ),
        if (ExternalShareService.instance.isMobileSupported &&
            (isImage || isFile || _messageCopyText(m).isNotEmpty))
          const _MessageQuickAction(
            id: 'share_wechat',
            label: '转发到微信',
            icon: Icons.share_rounded,
          ),
        if (m.id > 0)
          const _MessageQuickAction(
            id: 'favorite',
            label: '收藏',
            icon: Icons.bookmark_border_rounded,
          ),
        if (m.id > 0)
          _MessageQuickAction(
            id: _isMessagePinned(m.id) ? 'unpin' : 'pin',
            label: _isMessagePinned(m.id) ? '取消置顶' : '置顶',
            icon: _isMessagePinned(m.id)
                ? Icons.push_pin_outlined
                : Icons.push_pin_rounded,
          ),
        if (canSaveFileToKb)
          const _MessageQuickAction(
            id: 'save_to_kb',
            label: '存入知识库',
            icon: Icons.cloud_upload_outlined,
          ),
        if (isFile)
          _MessageQuickAction(
            id: 'save_to_drive',
            label: driveSaved ? '再次存入微盘' : '存入微盘',
            icon: driveSaved
                ? Icons.folder_copy_outlined
                : Icons.folder_shared_outlined,
          ),
        if (isImage || (isFile && desktop) || _messageCopyText(m).isNotEmpty)
          const _MessageQuickAction(
            id: 'copy',
            label: '复制',
            icon: Icons.copy_rounded,
          ),
        if (isFile && fileDownloaded)
          const _MessageQuickAction(
            id: 'redownload',
            label: '重新下载',
            icon: Icons.refresh_rounded,
          )
        else if (_canDownloadMessage(m))
          const _MessageQuickAction(
            id: 'download',
            label: '下载',
            icon: Icons.download_rounded,
          ),
        if (_canSelectMessageForMulti(m))
          const _MessageQuickAction(
            id: 'multi_msg',
            label: '多选',
            icon: Icons.checklist_rounded,
          ),
        if (mine && m.id > 0 && _canRecallMessage(m))
          const _MessageQuickAction(
            id: 'recall',
            label: '撤回',
            icon: Icons.undo_rounded,
          ),
      ];
      final action = await _showMessageActionsMenu(actions, anchor: anchor);
      await _runMessageQuickAction(action, m);
    } finally {
      _messageActionsMenuOpen = false;
    }
  }

  Future<void> _runMessageQuickAction(
    String? action,
    NativeChatMessage m,
  ) async {
    final kind = m.kind.toUpperCase();
    final isFile = kind == 'FILE';
    final isImage = kind == 'IMAGE';
    final desktop = isDesktopCommOnly;
    final attachmentName = _mediaDownloadFileName(m);
    switch (action) {
      case 'popup_preview':
        await _openChatImagePopupPreview(m);
        break;
      case 'open_file':
        await _openFileAttachment(m.payload, attachmentName);
        break;
      case 'reveal_file':
        await _revealFileOnDesktop(m.payload, attachmentName);
        break;
      case 'transcribe':
        await _transcribeVoiceMessage(m);
        break;
      case 'quote':
        _startQuote(m);
        break;
      case 'ask_turtle':
        final meetingShare = MeetingMinutesChatShare.fromPayload(m.payload);
        if (meetingShare != null) {
          await _askTurtleAboutMeetingShare(meetingShare);
          break;
        }
        final conv = _conversation;
        final convTitle = conv?.title.trim().isNotEmpty == true
            ? conv!.title.trim()
            : '当前会话';
        final msgText = _messageCopyText(m).trim();
        TurtleBridge.instance.ask(
          context,
          TurtleContextRequest(
            source: 'im',
            objectKey:'${conv?.id}:${m.id}',title: '消息助手 · ${m.senderName}',
            prompt:
                '【沙丘 IM 单条消息上下文】\n会话：$convTitle${conv != null ? ' (#${conv.id})' : ''}\n发送人：${m.senderName}\n消息内容：\n$msgText\n\n请帮我：1）快速提炼这条消息的核心诉求；2）如涉及具体待办，调用 dunes_task_create_draft 生成千机任务确认卡片；3）给出一版简明得体的回复（我可以直接点击「回填沙丘」填入当前聊天框）。',
            onFillBack: (reply) {
              if (!mounted) return;
              _inputController.value = TextEditingValue(
                text: reply,
                selection: TextSelection.collapsed(offset: reply.length),
              );
            },
          ),
        );
        break;
      case 'forward':
        _forwardMessage(m);
        break;
      case 'share_wechat':
        await _shareMessageExternally(m, attachmentName);
        break;
      case 'favorite':
        await _favoriteMessage(m);
        break;
      case 'pin':
        await _pinMessage(m);
        break;
      case 'unpin':
        await _unpinMessage(m.id);
        break;
      case 'save_to_kb':
        await _saveChatAttachmentToKb(m.payload, attachmentName);
        break;
      case 'save_to_drive':
        await _saveChatAttachmentToDrive(m.payload, attachmentName);
        break;
      case 'copy':
        if (isImage) {
          await _copyMessageImage(m);
        } else if (isFile && desktop) {
          await _copyMessageFile(m);
        } else {
          await _copyMessageText(_messageCopyText(m));
        }
        break;
      case 'download':
        await _downloadFile(m.payload, attachmentName);
        break;
      case 'redownload':
        await _redownloadFile(m.payload, attachmentName);
        break;
      case 'multi_msg':
        _enterMessageMultiSelect(initialMessageId: m.id);
        break;
      case 'recall':
        await _tryRecallMessage(m);
        break;
    }
  }

  Future<String?> _showMessageActionsMenu(
    List<_MessageQuickAction> actions, {
    Offset? anchor,
  }) async {
    if (actions.isEmpty) return null;
    if (isDesktopCommOnly) {
      return showDesktopMessageMenu(
        context,
        actions
            .map(
              (item) => DesktopMessageMenuItem(
                id: item.id,
                label: item.label,
                icon: item.icon,
              ),
            )
            .toList(growable: false),
        anchor: anchor,
      );
    }
    final dark = ImVisualTokens.isDark(context);
    return showGeneralDialog<String>(
      context: context,
      barrierLabel: 'message_actions',
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: dark ? 0.30 : 0.12),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, _, _) {
        final media = MediaQuery.of(ctx);
        final size = media.size;
        final safeTop = media.padding.top + 8;
        final safeBottom = size.height - media.padding.bottom - 8;
        final isDark = ImVisualTokens.isDark(ctx);
        final dangerColor = DunesColors.resolve(ctx, DunesColors.coral);
        final textColor = DunesColors.resolve(ctx, DunesColors.text);

        Color toneFor(String id) => switch (id) {
          'recall' || 'delete' => dangerColor,
          'forward' || 'transcribe' => DunesColors.resolve(ctx, DunesColors.blue),
          'favorite' || 'star' || 'pin' || 'unpin' => DunesColors.resolve(
            ctx,
            DunesColors.amber,
          ),
          'save' || 'download' || 'redownload' => DunesColors.resolve(
            ctx,
            DunesColors.green,
          ),
          'multi_msg' ||
          'multi' ||
          'select' ||
          'save_to_kb' ||
          'save_to_drive' => DunesColors.resolve(ctx, DunesColors.accent),
          _ => ImVisualTokens.accent(ctx),
        };

        final colCount = actions.length <= 4 ? actions.length : 4;
        const itemWidth = 74.0;
        const itemSpacing = 4.0;
        const horizontalPadding = 20.0;
        final naturalWidth =
            colCount * itemWidth +
            (colCount - 1) * itemSpacing +
            horizontalPadding;
        final menuWidth = math
            .min(size.width - 24, math.max(naturalWidth, 210.0))
            .toDouble();
        final rowCount = (actions.length / colCount).ceil();
        final estimatedHeight = rowCount * 72.0 + 20.0;
        final left =
            (anchor == null
                    ? (size.width - menuWidth) / 2
                    : (anchor.dx - menuWidth / 2).clamp(
                        12.0,
                        size.width - menuWidth - 12,
                      ))
                .toDouble();
        final preferredTop = anchor == null
            ? size.height * 0.35
            : anchor.dy - estimatedHeight - 16;
        final top = preferredTop
            .clamp(safeTop, math.max(safeTop, safeBottom - estimatedHeight))
            .toDouble();
        return SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ),
              Positioned(
                left: left,
                top: top,
                child: Material(
                  color: Colors.transparent,
                  child: ImFrostedIsland(
                    borderRadius: 20,
                    blurSigma: 24,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: menuWidth - 20),
                      child: Wrap(
                        spacing: itemSpacing,
                        runSpacing: 6,
                        children: actions
                            .map((item) {
                              final isDanger =
                                  item.id == 'recall' || item.id == 'delete';
                              final tone = toneFor(item.id);
                              final topTone =
                                  Color.lerp(tone, Colors.white, 0.22) ?? tone;
                              final bottomTone =
                                  Color.lerp(tone, Colors.black, 0.12) ?? tone;
                              final labelColor = isDanger
                                  ? dangerColor
                                  : textColor;
                              return SizedBox(
                                width: itemWidth,
                                child: ImTapScale(
                                  borderRadius: BorderRadius.circular(14),
                                  pressedScale: 0.91,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    Navigator.of(ctx).pop(item.id);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                      horizontal: 2,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                topTone,
                                                tone,
                                                bottomTone,
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: tone.withValues(
                                                  alpha: isDark ? 0.30 : 0.22,
                                                ),
                                                blurRadius: 7,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          child: Icon(
                                            item.icon,
                                            size: 19,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: DunesTypography.sans(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: labelColor,
                                            context: ctx,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            })
                            .toList(growable: false),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
        );
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
          ),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1).animate(curve),
            child: child,
          ),
        );
      },
    );
  }

  void _startQuote(NativeChatMessage message) {
    setState(() {
      _quoteDraft = ChatMessageQuote.fromMessage(message);
      _voiceMode = false;
      _emojiOpen = false;
    });
    _inputFocusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // 工作群「已读不回」：回复此条 + 已读未回复时长
  // 只在服务端 reply_sla=true 的工作群生效；「回复此条」复用 _startQuote 引用草稿，
  // 发出带 quote 的消息后由服务端关闭义务并推 reply_sla_changed。
  // ---------------------------------------------------------------------------

  Future<void> _loadReplySla(int convId) async {
    final conv = _conversation;
    if (conv == null || conv.id != convId || conv.kind != 'WORKGROUP') {
      if (_replySla.enabled && mounted) {
        setState(() {
          _replySla = ReplySlaSnapshot.empty;
          _replySlaTrackedJumpTarget = 0;
        });
      }
      _syncReplySlaTicker();
      return;
    }
    final seq = ++_replySlaLoadSeq;
    final snap = await _service.fetchReplySla(convId);
    if (!mounted || seq != _replySlaLoadSeq) return;
    if ((_conversation?.id ?? 0) != convId) return;
    setState(() {
      final previousTarget = _replySlaJumpTargetId;
      _replySla = snap;
      final nextTarget = _replySlaJumpTargetId;
      // 同屏的 @ 消息不要先把按钮画出来再藏。目标变了就继续藏着，等视口检测确认离开再显示。
      // 同一条义务刷新（进会话 + 已读回推）保留上次结论，避免连闪两次。
      _replySlaTrackedJumpTarget = nextTarget;
      if (nextTarget <= 0 || nextTarget != previousTarget) {
        _replySlaTargetVisible = true;
        _replySlaVisibilityKeyRetryUsed = false;
      }
    });
    _syncReplySlaTicker();
    _scheduleReplySlaVisibilityCheck();
  }

  void _scheduleReplySlaReload() {
    final convId = _conversation?.id ?? 0;
    if (convId <= 0) return;
    _replySlaReloadDebounce?.cancel();
    _replySlaReloadDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      unawaited(_loadReplySla(convId));
    });
  }

  /// 有「已读未回复」时每 30 秒刷新一次时长显示。
  void _syncReplySlaTicker() {
    if (!mounted || !_replySla.hasPending) {
      _replySlaTicker?.cancel();
      _replySlaTicker = null;
      return;
    }
    _replySlaTicker ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || !_replySla.hasPending) {
        _replySlaTicker?.cancel();
        _replySlaTicker = null;
        return;
      }
      if (windowsTrayIsWindowObscured() ||
          (isDesktopCommOnly && !TickerMode.getValuesNotifier(context).value.enabled)) return;
      final nextTarget = _replySlaJumpTargetId;
      final targetChanged = nextTarget != _replySlaTrackedJumpTarget;
      setState(() {
        if (!targetChanged) return;
        _replySlaTrackedJumpTarget = nextTarget;
        // 旧目标过了 24 小时后改指下一条：先藏住，等视口量完再决定要不要出现。
        _replySlaTargetVisible = true;
        _replySlaVisibilityKeyRetryUsed = false;
      });
      if (targetChanged) _scheduleReplySlaVisibilityCheck();
    });
  }

  String _replySlaStatusText(ReplySlaItem item, DateTime now) {
    final dur = formatReplySlaDuration(item.liveUnreplied(now));
    switch (item.status) {
      case ReplySlaStatus.unread:
        return '未读 ${formatReplySlaDuration(item.liveUnread(now))}';
      case ReplySlaStatus.pending:
        return '已读 · 未回复 $dur';
      case ReplySlaStatus.replied:
        return '已回复 · 用时 $dur';
      case ReplySlaStatus.voided:
        return item.unrepliedSeconds > 0 ? '已失效 · 未回复 $dur' : '已失效';
    }
  }

  Color _replySlaStatusColor(ReplySlaItem item) {
    switch (item.status) {
      case ReplySlaStatus.pending:
        return DunesColors.resolve(context, const Color(0xFFD4380D));
      case ReplySlaStatus.replied:
        return DunesColors.resolve(context, DunesColors.readReceipt);
      case ReplySlaStatus.unread:
      case ReplySlaStatus.voided:
        return DunesColors.resolve(context, DunesColors.text3);
    }
  }

  String _replySlaName(ReplySlaItem i) =>
      i.receiverName.trim().isEmpty ? '成员' : i.receiverName.trim();

  /// 「2人未回 · 3人已读未回 · 1人已回」，按 未回 → 已读未回 → 已回 排。
  String _replySlaSummary(List<ReplySlaItem> items) {
    var unread = 0, pending = 0, replied = 0, voided = 0;
    for (final i in items) {
      switch (i.status) {
        case ReplySlaStatus.unread:
          unread++;
        case ReplySlaStatus.pending:
          pending++;
        case ReplySlaStatus.replied:
          replied++;
        case ReplySlaStatus.voided:
          voided++;
      }
    }
    final parts = <String>[
      if (unread > 0) '$unread人未回',
      if (pending > 0) '$pending人已读未回',
      if (replied > 0) '$replied人已回',
      if (voided > 0) '$voided人已失效',
    ];
    return parts.join(' · ');
  }

  Future<void> _showReplySlaRoster(List<ReplySlaItem> items) async {
    final sorted = List<ReplySlaItem>.from(items)
      ..sort((a, b) => a.sortRank.compareTo(b.sortRank));
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final now = DateTime.now();
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    _replySlaSummary(sorted),
                    style: DunesTypography.sans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      context: ctx,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: sorted.length,
                    itemBuilder: (_, index) {
                      final i = sorted[index];
                      return ListTile(
                        dense: true,
                        title: Text(_replySlaName(i)),
                        trailing: Text(
                          _replySlaStatusText(i, now),
                          style: DunesTypography.mono(
                            fontSize: 12,
                            color: _replySlaStatusColor(i),
                            context: ctx,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 「去回复」目标：我作为被 @ 人最早一条未关、且发出未满 24 小时的义务；工作群已解散则无。
  int get _replySlaJumpTargetId {
    if (!_replySla.enabled || _conversation?.dissolved == true) return 0;
    return _replySla.earliestOpenForReceiver(widget.session.userId);
  }

  /// true=在视口内，false=已离开，null=这一帧还量不准（不要据此把按钮闪出来）。
  bool? _measureReplySlaTargetVisible(int messageId) {
    if (messageId <= 0) return true;
    if (!_scrollController.hasClients) return null;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return null;
    // 内容和 @ 消息在同一屏：已加载即视为可见，不必等 GlobalKey。
    if (pos.maxScrollExtent <= 1) {
      return _messages.any((m) => m.id == messageId);
    }
    final itemContext = _scrollRestoreKeys[messageId]?.currentContext;
    if (itemContext == null) {
      if (!_messages.any((m) => m.id == messageId)) return false;
      return null;
    }
    return _isMessageVisibleInViewport(messageId);
  }

  void _scheduleReplySlaVisibilityCheck() {
    if (_replySlaVisibilityCheckPending) return;
    if (_replySlaJumpTargetId <= 0) return;
    _replySlaVisibilityCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _replySlaVisibilityCheckPending = false;
      if (!mounted) return;
      final target = _replySlaJumpTargetId;
      if (target <= 0) return;
      final measured = _measureReplySlaTargetVisible(target);
      bool? visible = measured;
      if (visible == null) {
        if (!_replySlaVisibilityKeyRetryUsed) {
          _replySlaVisibilityKeyRetryUsed = true;
          _scheduleReplySlaVisibilityCheck();
          return;
        }
        // 重试后行仍未挂上，且列表已撑出一屏：不在构建范围，视为离开视口。
        // 还在布局或本来就一屏装得下时继续藏着，避免和 @ 同屏闪一下。
        if (!_scrollController.hasClients) return;
        final pos = _scrollController.position;
        if (!pos.hasContentDimensions || pos.maxScrollExtent <= 1) return;
        visible = false;
      }
      final bool inViewport = visible ?? false;
      _replySlaVisibilityKeyRetryUsed = false;
      if (inViewport == _replySlaTargetVisible) return;
      setState(() => _replySlaTargetVisible = inViewport);
    });
  }

  /// 只定位不回复：滚到最早一条未关义务，回复仍须点气泡下的「回复此条」并发出引用。
  Future<void> _jumpToReplySlaTarget() async {
    final target = _replySlaJumpTargetId;
    if (target <= 0) return;
    await _jumpToQuotedMessage(target);
  }

  Widget _buildReplySlaJumpButton() {
    return ImTapScale(
      borderRadius: BorderRadius.circular(999),
      onTap: () => unawaited(_jumpToReplySlaTarget()),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE45832), Color(0xFFC93510)],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFD4380D).withValues(alpha: 0.30),
              blurRadius: 14,
              spreadRadius: -2,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.keyboard_arrow_up_rounded,
              size: 16,
              color: Colors.white,
            ),
            SizedBox(width: 2),
            Text(
              '去回复',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 在气泡下方追加「回复此条」与时长。只有被 @ 人与原发送人能看到。
  Widget _withReplySla(NativeChatMessage m, bool mine, Widget content) {
    if (!_replySla.enabled) return content;
    final items = _replySla.byMessage[m.id];
    if (items == null || items.isEmpty) return content;
    final me = widget.session.userId;
    final now = DateTime.now();
    final lines = <Widget>[];
    TextStyle style(Color c) => DunesTypography.mono(
      fontSize: 10.5,
      fontWeight: FontWeight.w500,
      color: c,
      context: context,
    );

    ReplySlaItem? myItem;
    for (final i in items) {
      if (i.isReceiver && i.receiverUserId == me) {
        myItem = i;
        break;
      }
    }
    if (myItem != null) {
      final item = myItem;
      final canReply = item.isOpen && _conversation?.dissolved != true;
      lines.add(
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canReply)
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _startQuote(m),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: ImVisualTokens.accentSoftSurface(context),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: ImVisualTokens.accent(context).withValues(
                        alpha: 0.32,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.reply_rounded,
                        size: 13,
                        color: ImVisualTokens.accentText(context),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '回复此条',
                        style: DunesTypography.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: ImVisualTokens.accentText(context),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Text(
              _replySlaStatusText(item, now),
              style: style(_replySlaStatusColor(item)),
            ),
          ],
        ),
      );
    }
    if (m.senderUserId == me) {
      final others = items.where((i) => !i.isReceiver).toList()
        ..sort((a, b) => a.sortRank.compareTo(b.sortRank));
      if (others.length <= 3) {
        for (final i in others) {
          lines.add(
            Text(
              '@${_replySlaName(i)} ${_replySlaStatusText(i, now)}',
              style: style(_replySlaStatusColor(i)),
            ),
          );
        }
      } else {
        // 超过 3 人（多为 @所有人）：只留一行摘要，点开看名单。
        lines.add(
          InkWell(
            onTap: () => unawaited(_showReplySlaRoster(others)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _replySlaSummary(others),
                    style: style(
                      others.any((i) => i.isOpen)
                          ? DunesColors.resolve(
                              context,
                              const Color(0xFFD4380D),
                            )
                          : DunesColors.resolve(
                              context,
                              DunesColors.readReceipt,
                            ),
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ),
          ),
        );
      }
    }
    if (lines.isEmpty) return content;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        content,
        for (final line in lines)
          Padding(padding: const EdgeInsets.only(top: 4), child: line),
      ],
    );
  }

  void _closeEmojiPicker() {
    if (!_emojiOpen) return;
    setState(() => _emojiOpen = false);
  }

  void _dismissChatKeyboard() {
    _composerKeepFocus = false;
    if (_inputFocusNode.hasFocus) {
      _inputFocusNode.unfocus();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _closeEmojiPicker();
    if (_toolsOpen) setState(() => _toolsOpen = false);
  }

  void _requestComposerFocusIfKept() {
    if (!mounted || !_composerKeepFocus) return;
    _inputFocusNode.requestFocus();
  }

  Widget _buildMultiSelectHeader() {
    final selectedCount = _multiSelectedMessageIds.length;
    final accent = ImVisualTokens.accent(context);
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10),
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
          TextButton(
            onPressed: _exitMessageMultiSelect,
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.resolve(context, DunesColors.text2),
            ),
            child: const Text('取消'),
          ),
          Expanded(
            child: Center(
              child: Text(
                selectedCount > 0 ? '已选择 $selectedCount 条消息' : '多选消息',
                style: DunesTypography.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: selectedCount > 0 ? _forwardSelectedMessages : null,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
            child: const Text('转发'),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiSelectBottomBar() {
    final selectedCount = _multiSelectedMessageIds.length;
    final accent = ImVisualTokens.accent(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        (MediaQuery.paddingOf(context).bottom > 0
                ? MediaQuery.paddingOf(context).bottom
                : 10) +
            2,
      ),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        border: Border(
          top: BorderSide(
            color: ImVisualTokens.hairlineBorder(context),
            width: 0.7,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _multiBarAction(
            icon: Icons.shortcut_rounded,
            label: '转发',
            enabled: selectedCount > 0,
            accentColor: accent,
            onTap: _forwardSelectedMessages,
          ),
          _multiBarAction(
            icon: Icons.more_horiz_rounded,
            label: '更多',
            enabled: true,
            accentColor: accent,
            onTap: _showMultiMoreActions,
          ),
        ],
      ),
    );
  }

  Widget _multiBarAction({
    required IconData icon,
    required String label,
    required bool enabled,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final fg = enabled
        ? accentColor
        : DunesColors.resolve(context, DunesColors.text3);
    return ImTapScale(
      borderRadius: BorderRadius.circular(14),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: enabled
                    ? ImVisualTokens.accentSoftSurface(context)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: fg),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: DunesTypography.sans(
                fontSize: 11.5,
                fontWeight: enabled ? FontWeight.w600 : FontWeight.w400,
                color: enabled
                    ? DunesColors.resolve(context, DunesColors.text2)
                    : DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMultiMoreActions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_all_rounded),
              title: const Text('复制'),
              onTap: () => Navigator.of(context).pop('copy'),
            ),
            ListTile(
              leading: const Icon(Icons.clear_all_rounded),
              title: const Text('清空选择'),
              onTap: () => Navigator.of(context).pop('clear'),
            ),
            ListTile(
              leading: const Icon(Icons.done_rounded),
              title: const Text('完成'),
              onTap: () => Navigator.of(context).pop('done'),
            ),
          ],
        ),
      ),
    );
    switch (action) {
      case 'copy':
        await _copySelectedMessages();
        break;
      case 'clear':
        if (mounted) setState(_multiSelectedMessageIds.clear);
        break;
      case 'done':
        _exitMessageMultiSelect();
        break;
    }
  }

  void _dragPcInputHeight(double deltaDy) {
    setState(() {
      _pcInputHeight = (_pcInputHeight - deltaDy).clamp(
        _pcInputHeightMin,
        _pcInputHeightMax,
      );
    });
  }

  Future<void> _createChatTask({required bool assign}) async {
    _dismissChatKeyboard();
    setState(() {
      _toolsOpen = false;
      _emojiOpen = false;
    });
    final conversation = _conversation;
    Set<int>? members;
    if (!_isPrivate) {
      final id = conversation?.id ?? 0;
      if (id <= 0) return;
      try {
        final people = await _service.fetchConversationMembers(id);
        members = {
          for (final person in people)
            if (person['userId'] is num) (person['userId'] as num).toInt(),
        };
      } catch (_) {
        if (mounted) _showToast('加载群成员失败，请重试', error: true);
        return;
      }
    }
    if (!mounted || _conversation?.id != conversation?.id) return;
    final task = await openTaskEditor(
      context,
      session: widget.session,
      chat: (
        assign: assign,
        peerId: _isPrivate ? conversation?.peerUserId ?? widget.peerUserIdHint : null,
        peerName: _isPrivate ? conversation?.title ?? '' : '',
        memberIds: members,
      ),
    );
    if (mounted && task != null) {
      showDunesActionToast(
        context,
        assign ? (task.status == 'pending_assignment' ? '任务已发出，待对方接收' : '任务已指派') : '协同任务已创建',
        duration: const Duration(seconds: 5),
        actionLabel: '查看任务',
        onTap: () {
          if (mounted) _openCreatedChatTask(task.id);
        },
      );
    }
  }

  void _openCreatedChatTask(int taskId) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (page) => Scaffold(body: SafeArea(child: NativeTaskDetailView(
        session: widget.session,
        taskId: taskId,
        onBack: () => Navigator.of(page).pop(),
        onOpenTask: _openCreatedChatTask,
        backLabel: '聊天',
      ))),
    ));
  }

  Widget _buildComposerDock({required bool locked, required String inputHint}) {
    final wide = isWideChatLayout(context);
    final canCreateTask = !locked && !_mediaBusy && widget.session.userType == 'ORG';
    return TextFieldTapRegion(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_uploadLabel != null) _buildPendingUploadBubble(),
          if (wide &&
              isDesktopCommOnly &&
              !_sending &&
              _desktopComposerAttachments.isNotEmpty &&
              _desktopAttachmentNotice != null)
            DesktopAttachmentFeedback(
              label: _desktopAttachmentNotice!,
              fileName: '可继续发送剩余附件，或从附件栏移除',
              failed: _desktopAttachmentFailed,
              onRetry: locked || _mediaBusy ? null : () => _send(),
            ),
          // PC：整个输入区（工具栏 + 引用条 + 附件 + 输入框）收口到悬浮圆角白卡片里；
          // APP：保持原有原生贴底输入栏与下方工具宫格。
          Builder(
            builder: (context) {
              final composerChildren = <Widget>[
                if (wide)
                  ChatQuickActions(
                    onCamera: locked || _mediaBusy
                        ? () {}
                        : () => _sendImageFrom(ImageSource.camera, '拍照'),
                    onCameraLongPress: locked || _mediaBusy
                        ? null
                        : _recordAndSendVideo,
                    onAlbum: locked || _mediaBusy
                        ? () {}
                        : _sendMultiImagesFromGallery,
                    onScreenshot: !isDesktopCommOnly || locked || _mediaBusy
                        ? null
                        : _desktopScreenshotAndSend,
                    onFile: locked || _mediaBusy ? () {} : _sendFile,
                    onApproval: locked || _mediaBusy
                        ? () {}
                        : () => unawaited(_forwardApprovalToChat()),
                    onCloudDoc:
                        locked || _mediaBusy || widget.session.isExternalUser
                        ? null
                        : () => unawaited(_openCloudDocForChat()),
                    onAt: locked ? null : _pickAtMember,
                    onCreateTask: canCreateTask
                        ? () => unawaited(_createChatTask(assign: false))
                        : null,
                    onAssignTask: canCreateTask
                        ? () => unawaited(_createChatTask(assign: true))
                        : null,
                    onEmoji: locked ? null : _toggleEmojiPicker,
                    onQuickReply: locked ? null : _toggleQuickReply,
                    onVideo: locked || _mediaBusy ? () {} : _pickAndSendVideo,
                    showAt: !_isPrivate,
                    showVideo: true,
                    onHeightDrag: _dragPcInputHeight,
                  ),
                if (_quoteDraft != null && !_quoteDraft!.isEmpty && !locked)
                  ChatQuotePreviewBar(
                    quote: _quoteDraft!,
                    onCancel: _clearQuoteDraft,
                  ),
                if (_desktopComposerAttachments.isNotEmpty)
                  _buildDesktopAttachmentTray(),
                ValueListenableBuilder<bool>(
                  valueListenable: MeetingLiveController.instance.active,
                  builder: (context, meetingLive, _) {
                    // 录音能力仅移动端可用；Chrome/桌面仍显示语音按钮，点击时提示。
                    final voiceSupported =
                        !kIsWeb &&
                        defaultTargetPlatform != TargetPlatform.windows &&
                        defaultTargetPlatform != TargetPlatform.macOS;
                    final voiceBlocked =
                        !voiceSupported || locked || meetingLive;
                    final effectiveVoiceMode =
                        voiceBlocked ? false : _voiceMode;
                    // PC 不展示语音入口；APP 始终展示（不支持时点按提示）。
                    final showVoice = wide ? voiceSupported : true;
                    final inputBar = ChatInputBar(
                      controller: _inputController,
                      focusNode: _inputFocusNode,
                      backgroundColor: wide ? Colors.transparent : null,
                      includeBottomSafeArea: false,
                      onKeyIntercept: wide ? _onComposerKeyIntercept : null,
                      showTopBorder:
                          !wide &&
                          (_quoteDraft == null ||
                              _quoteDraft!.isEmpty ||
                              locked),
                      onInputFocused: () {
                        if (!wide && (_toolsOpen || _quickReplyOpen)) {
                          setState(() {
                            _toolsOpen = false;
                            _quickReplyOpen = false;
                          });
                        }
                        _scrollToLatestAfterKeyboard();
                      },
                      onTapOutside: _dismissChatKeyboard,
                      shouldKeepFocusAfterSend: () => _composerKeepFocus,
                      inputHeight: wide ? _pcInputHeight : null,
                      voiceMode: effectiveVoiceMode,
                      voiceEnabled: showVoice,
                      sending: _sending,
                      enabled: !locked,
                      hintText: inputHint,
                      onAttemptPasteImage: locked ? null : _attemptPasteImage,
                      onToggleVoice: () {
                        if (!wide && _toolsOpen) {
                          setState(() => _toolsOpen = false);
                        }
                        if (meetingLive) {
                          _showToast('会议录音进行中，暂无法发送语音');
                          return;
                        }
                        if (!voiceSupported) {
                          _showToast('当前环境不支持录音');
                          return;
                        }
                        if (locked) return;
                        setState(() {
                          _voiceMode = !_voiceMode;
                          _emojiOpen = false;
                        });
                      },
                      onSend: () {
                        _send();
                      },
                      onPlus: wide || locked || _mediaBusy
                          ? null
                          : () => setState(() {
                              _toolsOpen = !_toolsOpen;
                              if (_toolsOpen) {
                                _emojiOpen = false;
                                _quickReplyOpen = false;
                                FocusScope.of(context).unfocus();
                              }
                            }),
                      plusOpen: _toolsOpen,
                      onQuickReply: wide || locked ? null : _toggleQuickReply,
                      onEmoji: locked
                          ? null
                          : () {
                              if (!wide) {
                                setState(() {
                                  _toolsOpen = false;
                                  _quickReplyOpen = false;
                                });
                              }
                              _toggleEmojiPicker();
                            },
                      recording: _recording,
                      recordWillCancel: _recordWillCancel,
                      recordWillTranscribe: _recordWillTranscribe,
                      recordDurationMs: _recordDurationMs,
                      onVoiceHoldStart: voiceBlocked
                          ? null
                          : (details) =>
                              _startHoldRecord(details.globalPosition),
                      onVoiceHoldMove: _onRecordMove,
                      onVoiceHoldEnd: (_) => _finishHoldRecord(),
                      onVoiceHoldCancel: () =>
                          _cancelHoldRecordInternal(showHint: false),
                    );
                    // 宽窄屏都包一层，避免跨断点时输入框被重建而丢焦点。
                    return OverlayPortal(
                      controller: _desktopQuickReplyPortal,
                      overlayChildBuilder: _buildDesktopQuickReplyOverlay,
                      child: OverlayPortal(
                        controller: _desktopAtPortal,
                        overlayChildBuilder: _buildDesktopAtOverlay,
                        child: CompositedTransformTarget(
                          link: _composerLayerLink,
                          child: inputBar,
                        ),
                      ),
                    );
                  },
                ),
              ];
              if (!wide) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: composerChildren,
                );
              }
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return Container(
                margin: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF211F2D) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFE6E1F4),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? const Color(0x30000000)
                          : const Color(0x10583EA8),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: composerChildren,
                  ),
                ),
              );
            },
          ),
          // APP：微信式工具宫格在输入栏下方展开。
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : ImVisualTokens.smoothAnim,
            curve: ImVisualTokens.iosCurve,
            alignment: Alignment.topCenter,
            child: !wide && _toolsOpen && !locked
                ? ChatQuickActions(
                    onCamera: locked || _mediaBusy
                        ? () {}
                        : () => _sendImageFrom(ImageSource.camera, '拍照'),
                    onCameraLongPress: locked || _mediaBusy
                        ? null
                        : _recordAndSendVideo,
                    onAlbum: locked || _mediaBusy
                        ? () {}
                        : _sendMultiImagesFromGallery,
                    onFile: locked || _mediaBusy ? () {} : _sendFile,
                    onApproval: locked || _mediaBusy
                        ? () {}
                        : () => unawaited(_forwardApprovalToChat()),
                    onCloudDoc:
                        locked || _mediaBusy || widget.session.isExternalUser
                        ? null
                        : () => unawaited(_openCloudDocForChat()),
                    onAt: locked ? null : _pickAtMember,
                    onQuickReply: locked ? null : _toggleQuickReply,
                    onVideo: null,
                    onCreateTask: canCreateTask
                        ? () => unawaited(_createChatTask(assign: false))
                        : null,
                    onAssignTask: canCreateTask
                        ? () => unawaited(_createChatTask(assign: true))
                        : null,
                    showAt: !_isPrivate,
                    showVideo: false,
                  )
                : const SizedBox.shrink(),
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : ImVisualTokens.smoothAnim,
            curve: ImVisualTokens.iosCurve,
            alignment: Alignment.topCenter,
            child: _emojiOpen && !locked
                ? ChatEmojiGifPanel(
                    controller: _inputController,
                    service: _service,
                    onSendSticker: _sendSticker,
                  )
                : const SizedBox.shrink(),
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : ImVisualTokens.smoothAnim,
            curve: ImVisualTokens.iosCurve,
            alignment: Alignment.topCenter,
            child: !wide && _quickReplyOpen && !locked
                ? QuickReplyPanel(
                    store: _quickReplyStore,
                    isDesktop: false,
                    category: _quickReplyCategory,
                    onCategoryChanged: (cat) =>
                        setState(() => _quickReplyCategory = cat),
                    onSelect: _selectQuickReply,
                    onClose: _closeQuickReply,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopAttachmentTray() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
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
      child: SizedBox(
        height:
            66 +
            (MediaQuery.textScalerOf(context).scale(11) - 11).clamp(0, 22) * 2,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _desktopComposerAttachments.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final attachment = _desktopComposerAttachments[index];
            return Tooltip(
              message: attachment.fileName,
              child: SizedBox(
                width: attachment.isImage ? 66 : 190,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            context,
                            Colors.white,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: DunesColors.resolve(
                              context,
                              DunesColors.borderSoft,
                              role: DunesColorRole.border,
                            ),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: attachment.isImage
                              ? Image.memory(
                                  attachment.bytes,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Center(
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    8,
                                    26,
                                    8,
                                  ),
                                  child: Row(
                                    children: [
                                      ChatFileTypeIcon(
                                        fileName: attachment.fileName,
                                        size: 34,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          attachment.fileName,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: DunesTypography.sans(
                                            fontSize: 11,
                                            color: DunesColors.resolve(
                                              context,
                                              DunesColors.text2,
                                            ),
                                            context: context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Material(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFF625B6D),
                          role: DunesColorRole.surface,
                        ),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _sending
                              ? null
                              : () => _removeDesktopComposerAttachment(
                                  attachment,
                                ),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: Icon(
                              Icons.close_rounded,
                              color: DunesColors.resolve(context, Colors.white),
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _clearQuoteDraft() {
    if (_quoteDraft == null) return;
    setState(() => _quoteDraft = null);
  }

  String _messageCopyText(NativeChatMessage message) {
    final forward = _forwardBundleFromPayload(message.payload);
    if (forward != null) {
      return _forwardBundleCopyText(forward);
    }
    if (message.kind.toUpperCase() == 'TEXT') {
      return message.bodyText.trim();
    }
    if (message.kind.toUpperCase() == 'AUDIO') {
      final key = _voiceAsrKey(messageId: message.id, payload: message.payload);
      final transcript = VoiceAsrStore.instance.textFor(key);
      if (transcript != null && transcript.isNotEmpty) return transcript;
    }
    return ChatMessageQuote.previewForMessage(message);
  }

  String _forwardBundleCopyText(_ForwardBundle bundle) {
    final blocks = <String>[];
    for (final e in bundle.entries) {
      final name = e.senderName.trim().isEmpty ? '用户' : e.senderName.trim();
      final meta = [
        name,
        if (e.timeLabel.trim().isNotEmpty) e.timeLabel.trim(),
      ].join(' ');
      final nested = _forwardBundleFromPayload(e.payload);
      final body = nested != null
          ? _forwardBundleCopyText(nested)
          : (e.text.trim().isEmpty ? '[${e.kind}]' : e.text.trim());
      blocks.add(meta.isEmpty ? body : '$meta\n$body');
    }
    final content = blocks.join('\n\n');
    final title = bundle.title.trim();
    if (title.isEmpty) return content;
    return content.isEmpty ? title : '$title\n\n$content';
  }

  /// 图片消息复制：优先用会话里已缓存的预览图，立刻可粘贴；系统剪贴板后台刷新。
  Future<void> _copyMessageImage(NativeChatMessage message) async {
    try {
      final payload = message.payload;
      final preview = ConversationService.previewMediaPayload(payload);
      Uint8List bytes;
      try {
        bytes = await _service.loadCachedChatMediaBytesWithFallback(
          previewPayload: preview,
          originalPayload: payload,
        );
      } catch (_) {
        bytes = await _service.loadFullImageBytes(payload);
      }
      if (bytes.isEmpty) {
        if (mounted) _showToast('图片为空', error: true);
        return;
      }
      final name = ConversationService.mediaFileName(
        payload,
        fallback: 'image.jpg',
      );
      ChatFileClipboard.clear();
      await ChatImageClipboard.write(bytes, fileName: name);
      if (mounted) _showToast('已复制图片');
    } catch (_) {
      if (mounted) _showToast('复制失败，请重试', error: true);
    }
  }

  /// PC：文件消息复制到系统剪贴板，可在会话输入框粘贴发出。
  Future<void> _copyMessageFile(NativeChatMessage message) async {
    try {
      final payload = message.payload;
      final fileName = _mediaDownloadFileName(message);
      final cacheKey = _fileCacheKey(payload);
      final cachedPath = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: _chatConversationId,
      );
      if (cachedPath != null && cachedPath.trim().isNotEmpty) {
        await ChatFileClipboard.writePath(
          cachedPath.trim(),
          fileName: fileName,
        );
        if (mounted) _showToast('已复制文件');
        return;
      }
      final bytes = await _service.loadCachedChatMediaBytes(payload);
      if (bytes.isEmpty) {
        if (mounted) _showToast('文件为空', error: true);
        return;
      }
      await ChatFileClipboard.write(bytes, fileName: fileName);
      if (mounted) _showToast('已复制文件');
    } catch (e) {
      if (mounted) {
        _showToast('复制失败：${friendlyErrorText(e)}', error: true);
      }
    }
  }

  Future<void> _copyMessageText(String text) async {
    final value = text.trim();
    if (value.isEmpty) {
      _showToast('暂无可复制内容');
      return;
    }
    try {
      // 复制文字后清掉图片/文件备份，避免下次粘贴仍发出旧附件。
      ChatImageClipboard.clear();
      ChatFileClipboard.clear();
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) _showToast('已复制');
    } catch (_) {
      if (mounted) _showToast('复制失败，请重试', error: true);
    }
  }

  /// 机器人 / 小饕富文本消息：用一层 SelectionArea 支持跨段落拖选（PC 拖选、APP 长按），
  /// 复制出来的是渲染后的文字，不带 Markdown 符号。APP 在系统「复制 / 全选」之外
  /// 一次列出引用、转发等，不再经过「更多」。
  /// 多选模式下不包选区，保持点击选择消息。
  Widget _robotMarkdownSelectable(
    NativeChatMessage m,
    bool mine,
    Widget child,
  ) {
    if (_messageMultiSelectMode) return child;
    return SelectionArea(
      contextMenuBuilder: (menuContext, selectableRegionState) {
        VoidCallback run(String id) => () {
          selectableRegionState.hideToolbar();
          unawaited(_runMessageQuickAction(id, m));
        };
        if (isDesktopCommOnly) {
          final anchor = selectableRegionState.contextMenuAnchors.primaryAnchor;
          return DunesTextSelectionToolbar.buttonItems(
            anchors: selectableRegionState.contextMenuAnchors,
            buttonItems: <ContextMenuButtonItem>[
              ...selectableRegionState.contextMenuButtonItems,
              ContextMenuButtonItem(
                label: '更多',
                onPressed: () {
                  selectableRegionState.hideToolbar();
                  unawaited(_onMessageActions(m, mine, anchor: anchor));
                },
              ),
            ],
          );
        }
        return DunesTextSelectionToolbar.buttonItems(
          anchors: selectableRegionState.contextMenuAnchors,
          buttonItems: <ContextMenuButtonItem>[
            ...selectableRegionState.contextMenuButtonItems,
            ...chatTextContextMenuButtonItems(
              onCopy: () {},
              onSelectAll: () {},
              includeCopyAndSelectAll: false,
              onQuote: run('quote'),
              onForward: run('forward'),
              onFavorite: m.id > 0 ? run('favorite') : null,
              onPin: m.id > 0
                  ? run(_isMessagePinned(m.id) ? 'unpin' : 'pin')
                  : null,
              isPinned: _isMessagePinned(m.id),
              onMulti: _canSelectMessageForMulti(m) ? run('multi_msg') : null,
              onRecall: mine && m.id > 0 && _canRecallMessage(m)
                  ? run('recall')
                  : null,
            ),
          ],
        );
      },
      child: child,
    );
  }

  bool _isRobotMarkdownPayload(Map<String, dynamic>? payload) {
    final value = payload?['robotMarkdown'];
    return value == true || value.toString().toLowerCase() == 'true';
  }

  bool _canSelectMessageForMulti(NativeChatMessage message) {
    if (message.id <= 0) return false;
    return !_isSystemKind(message.kind);
  }

  Future<void> _favoriteMessage(NativeChatMessage message) async {
    final convId = _conversation?.id ?? widget.conversationHint?.id ?? 0;
    if (convId <= 0 || message.id <= 0) {
      _showToast('收藏失败：会话无效', error: true);
      return;
    }
    if (_isSystemKind(message.kind)) {
      _showToast('该消息无法收藏', error: true);
      return;
    }
    try {
      await _service.favoriteMessage(convId, message.id);
      if (!mounted) return;
      _showToast('已收藏');
    } catch (e) {
      if (!mounted) return;
      _showToast('收藏失败：${friendlyErrorText(e)}', error: true);
    }
  }

  bool _isMessagePinned(int messageId) {
    if (messageId <= 0) return false;
    return _pinnedMessages.any((p) => p.messageId == messageId);
  }

  Future<void> _refreshPinnedMessages() async {
    final convId = _conversation?.id ?? 0;
    if (convId <= 0) return;
    try {
      final items = await _service.fetchPinnedMessages(convId);
      if (!mounted || (_conversation?.id ?? 0) != convId) return;
      setState(() {
        _pinnedMessages = items;
        if (items.length <= 1) _pinnedExpanded = false;
      });
    } catch (_) {
      // 置顶拉取失败不影响会话主流程。
    }
  }

  Future<void> _pinMessage(NativeChatMessage message) async {
    final convId = _conversation?.id ?? widget.conversationHint?.id ?? 0;
    if (convId <= 0) {
      _showToast('置顶失败：会话无效', error: true);
      return;
    }
    if (message.id <= 0 || _isSystemKind(message.kind)) {
      _showToast('该消息无法置顶', error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('置顶消息'),
        content: const Text('确认置顶这条消息吗？置顶后会话内全员可见。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('置顶'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final items = await _service.pinMessage(convId, message.id);
      if (!mounted) return;
      setState(() {
        _pinnedMessages = items;
        if (items.length <= 1) _pinnedExpanded = false;
      });
      _showToast('已置顶');
    } catch (e) {
      if (!mounted) return;
      _showToast('置顶失败：${friendlyErrorText(e)}', error: true);
    }
  }

  Future<void> _unpinMessage(int messageId) async {
    final convId = _conversation?.id ?? widget.conversationHint?.id ?? 0;
    if (convId <= 0 || messageId <= 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('取消置顶'),
        content: const Text('确认取消这条置顶消息吗？取消后会话内全员不再看到该置顶。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('取消置顶'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final items = await _service.unpinMessage(convId, messageId);
      if (!mounted) return;
      setState(() {
        _pinnedMessages = items;
        if (items.length <= 1) _pinnedExpanded = false;
      });
      _showToast('已取消置顶');
    } catch (e) {
      if (!mounted) return;
      _showToast('取消置顶失败：${friendlyErrorText(e)}', error: true);
    }
  }

  Future<void> _jumpToPinnedMessage(NativePinnedMessage pin) async {
    if (pin.messageId <= 0) {
      _showToast('无法定位到原消息');
      return;
    }
    await _jumpToQuotedMessage(
      pin.messageId,
      quote: ChatMessageQuote(
        messageId: pin.messageId,
        senderUserId: pin.senderUserId ?? 0,
        senderName: pin.senderName,
        kind: pin.kind,
        bodyText: pin.bodyText,
        preview: pin.previewText.isNotEmpty ? pin.previewText : pin.bodyText,
      ),
    );
  }

  void _forwardMessage(NativeChatMessage message) {
    final units = _forwardUnitsFromMessages(<NativeChatMessage>[message]);
    if (units.isEmpty) {
      _showToast('暂无可转发内容');
      return;
    }
    unawaited(_startForwardFlow(units, fromMultiSelect: false));
  }

  void _setMessageMultiSelectMode(
    bool enabled, {
    int? initialMessageId,
    bool clearSelection = false,
  }) {
    if (!mounted) return;
    final keepPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : null;
    setState(() {
      _messageMultiSelectMode = enabled;
      if (enabled) {
        if (initialMessageId != null && initialMessageId > 0) {
          _multiSelectedMessageIds.add(initialMessageId);
        }
      } else {
        _multiSelectedMessageIds.clear();
      }
      if (clearSelection) {
        _multiSelectedMessageIds.clear();
      }
    });
    if (keepPixels != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final pos = _scrollController.position;
        final target = keepPixels.clamp(0.0, pos.maxScrollExtent);
        if ((pos.pixels - target).abs() > 0.5) {
          _scrollController.jumpTo(target);
        }
      });
    }
  }

  void _enterMessageMultiSelect({int? initialMessageId}) {
    _setMessageMultiSelectMode(true, initialMessageId: initialMessageId);
  }

  void _exitMessageMultiSelect() {
    _setMessageMultiSelectMode(false, clearSelection: true);
  }

  void _toggleMessageMultiSelected(int messageId) {
    if (messageId <= 0 || !mounted) return;
    setState(() {
      if (_multiSelectedMessageIds.contains(messageId)) {
        _multiSelectedMessageIds.remove(messageId);
      } else {
        _multiSelectedMessageIds.add(messageId);
      }
    });
  }

  List<NativeChatMessage> get _multiSelectedMessages {
    if (_multiSelectedMessageIds.isEmpty) return const <NativeChatMessage>[];
    final picked =
        _messages
            .where((m) => _multiSelectedMessageIds.contains(m.id))
            .toList(growable: false)
          ..sort((a, b) => a.id.compareTo(b.id));
    return picked;
  }

  String _messageForwardText(NativeChatMessage message) {
    if (message.kind.toUpperCase() == 'TEXT') return message.bodyText.trim();
    return ChatMessageQuote.previewForMessage(message);
  }

  List<_ForwardUnit> _forwardUnitsFromMessages(
    List<NativeChatMessage> messages,
  ) {
    return messages
        .map((m) {
          final text = _messageForwardText(m).trim();
          if (text.isEmpty) return null;
          final kind = m.kind.toUpperCase();
          Map<String, dynamic>? payload;
          if (m.payload != null && kind != 'TEXT') {
            payload = Map<String, dynamic>.from(m.payload!);
          } else if (_isRobotMarkdownPayload(m.payload)) {
            // 保留机器人 Markdown 标识，二次转发后仍按富文本消息渲染。
            payload = Map<String, dynamic>.from(m.payload!);
          } else if (m.payload?['forward'] is Map) {
            payload = <String, dynamic>{
              'forward': Map<String, dynamic>.from(
                m.payload!['forward'] as Map,
              ),
            };
          } else if (TaskChatShare.fromPayload(m.payload) != null ||
              TaskChatShareBundle.fromPayload(m.payload) != null) {
            payload = Map<String, dynamic>.from(m.payload!);
          } else if (WeeklySummaryShare.fromPayload(m.payload) != null) {
            payload = Map<String, dynamic>.from(m.payload!);
          }
          return (
            senderName: m.senderName.trim().isEmpty
                ? '用户${m.senderUserId}'
                : m.senderName.trim(),
            timeLabel: InboxFormat.msgTimeLabel(m.createdAt),
            text: text,
            kind: kind,
            payload: payload,
            avatarPreset: m.senderAvatarPreset,
            avatarObjectKey: m.senderAvatarObjectKey,
          );
        })
        .whereType<_ForwardUnit>()
        .toList(growable: false);
  }

  Future<String?> _pickForwardMode() async {
    final selectedCount = _multiSelectedMessageIds.length;
    Widget buildContent(BuildContext sheetCtx, {required bool isDialog}) {
      final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
      final hairline = (1 / MediaQuery.devicePixelRatioOf(sheetCtx))
          .clamp(0.33, 0.5);
      return ImFrostedIsland(
        borderRadius: isDialog ? 20 : 24,
        padding: EdgeInsets.fromLTRB(16, isDialog ? 16 : 12, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isDialog) ...[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '选择转发方式',
                        style: DunesTypography.sans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(
                            sheetCtx,
                            DunesColors.text,
                          ),
                          context: sheetCtx,
                        ),
                      ),
                      if (selectedCount > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          '已选 $selectedCount 条消息',
                          style: DunesTypography.sans(
                            fontSize: 12,
                            color: DunesColors.resolve(
                              sheetCtx,
                              DunesColors.text3,
                            ),
                            context: sheetCtx,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isDialog)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => Navigator.of(sheetCtx).pop(),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: DunesColors.resolve(
                          sheetCtx,
                          DunesColors.text3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _forwardModeCard(
                    icon: Icons.format_list_bulleted_rounded,
                    title: '逐条转发',
                    subtitle: '每条消息独立发送',
                    onTap: () => Navigator.of(sheetCtx).pop('separate'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _forwardModeCard(
                    icon: Icons.layers_outlined,
                    title: '合并转发',
                    subtitle: '打包为聊天记录卡片',
                    onTap: () => Navigator.of(sheetCtx).pop('merged'),
                  ),
                ),
              ],
            ),
            if (!isDialog) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: hairline,
                child: ColoredBox(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 40,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: DunesColors.resolve(
                      sheetCtx,
                      DunesColors.text2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '取消',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (isDesktopCommOnly) {
      return showDialog<String>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.24),
        builder: (dialogCtx) => Center(
          child: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: buildContent(dialogCtx, isDialog: true),
              ),
            ),
          ),
        ),
      );
    }

    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: buildContent(sheetCtx, isDialog: false),
            ),
          ),
        ),
      ),
    );
  }

  Widget _forwardModeCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final accent = ImVisualTokens.accent(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _ForwardModeOptionCard(
      icon: icon,
      accent: accent,
      isDark: isDark,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }

  Future<int?> _pickForwardConversationId() async {
    final currentId = _conversation?.id ?? 0;
    return showConversationPickerSheet(
      context: context,
      service: _service,
      title: '选择会话',
      highlightConversationId: currentId > 0 ? currentId : null,
    );
  }

  Map<String, dynamic> _buildForwardPayload(List<_ForwardUnit> units) {
    final titleName =
        units.isNotEmpty && units.first.senderName.trim().isNotEmpty
        ? units.first.senderName.trim()
        : '聊天';
    return <String, dynamic>{
      'forward': <String, dynamic>{
        'title': '$titleName的聊天记录',
        'items': units
            .map(
              (u) => <String, dynamic>{
                'senderName': u.senderName,
                'timeLabel': u.timeLabel,
                'text': u.text,
                'kind': u.kind,
                'avatarPreset': u.avatarPreset,
                'avatarObjectKey': u.avatarObjectKey,
                if (u.payload != null) 'payload': u.payload,
              },
            )
            .toList(growable: false),
      },
    };
  }

  Future<dynamic> _cloneTaskShareRefsInPayload(
    dynamic value, {
    required int conversationId,
    required TaskApi api,
    required List<String> createdRefs,
  }) async {
    if (value is Map) {
      final input = Map<String, dynamic>.from(value);
      final output = <String, dynamic>{};
      for (final entry in input.entries) {
        if (entry.key == 'taskShareCard' && entry.value is Map) {
          final share = TaskChatShare.fromPayload({
            'taskShareCard': entry.value,
          });
          if (share != null) {
            final nextRef = await api.createTaskShareGrant(
              taskId: share.taskId,
              conversationId: conversationId,
              sourceShareRef: share.shareRef,
            );
            createdRefs.add(nextRef);
            output[entry.key] = share
                .withShareRef(nextRef)
                .toMessagePayload()['taskShareCard'];
            continue;
          }
        }
        output[entry.key] = await _cloneTaskShareRefsInPayload(
          entry.value,
          conversationId: conversationId,
          api: api,
          createdRefs: createdRefs,
        );
      }
      return output;
    }
    if (value is List) {
      final output = <dynamic>[];
      for (final item in value) {
        output.add(
          await _cloneTaskShareRefsInPayload(
            item,
            conversationId: conversationId,
            api: api,
            createdRefs: createdRefs,
          ),
        );
      }
      return output;
    }
    return value;
  }

  List<String> _taskShareRefsInPayload(dynamic value) {
    final refs = <String>{};
    void visit(dynamic item) {
      if (item is Map) {
        final raw = item['taskShareCard'];
        if (raw is Map) {
          final ref = '${raw['shareRef'] ?? ''}'.trim();
          if (ref.isNotEmpty) refs.add(ref);
        }
        for (final child in item.values) {
          visit(child);
        }
      } else if (item is List) {
        for (final child in item) {
          visit(child);
        }
      }
    }

    visit(value);
    return refs.toList(growable: false);
  }

  Future<void> _sendForwardToConversation({
    required int conversationId,
    required List<_ForwardUnit> units,
    required bool merged,
  }) async {
    if (conversationId <= 0 || units.isEmpty) return;
    await _guardSend(() async {
      final api = TaskApi(widget.session);
      final createdRefs = <String>[];
      final boundRefs = <String>{};
      try {
        final forwardedUnits = <_ForwardUnit>[];
        for (final unit in units) {
          final clonedPayload = unit.payload == null
              ? null
              : await _cloneTaskShareRefsInPayload(
                      unit.payload,
                      conversationId: conversationId,
                      api: api,
                      createdRefs: createdRefs,
                    )
                    as Map<String, dynamic>;
          forwardedUnits.add((
            senderName: unit.senderName,
            timeLabel: unit.timeLabel,
            text: unit.text,
            kind: unit.kind,
            payload: clonedPayload,
            avatarPreset: unit.avatarPreset,
            avatarObjectKey: unit.avatarObjectKey,
          ));
        }

        if (merged) {
          final sent = await _service.sendText(
            conversationId,
            '[聊天记录]',
            payload: _buildForwardPayload(forwardedUnits),
          );
          if (createdRefs.isNotEmpty && (sent == null || sent.id <= 0)) {
            throw Exception('IM 没有返回转发消息记录');
          }
          for (final shareRef in createdRefs) {
            await api.bindTaskShareMessage(shareRef, sent!.id);
            boundRefs.add(shareRef);
          }
        } else {
          for (final unit in forwardedUnits) {
            final text = unit.text.trim();
            if (text.isEmpty) continue;
            final kind = unit.kind.trim().isEmpty ? 'TEXT' : unit.kind.trim();
            final refs = _taskShareRefsInPayload(unit.payload);
            if (refs.isEmpty) {
              await _service.sendMessageRaw(
                conversationId: conversationId,
                kind: kind,
                bodyText: text,
                payload: unit.payload,
              );
              continue;
            }
            final sent = await _service.sendText(
              conversationId,
              text,
              payload: unit.payload,
            );
            if (sent == null || sent.id <= 0) {
              throw Exception('IM 没有返回任务名片消息记录');
            }
            for (final shareRef in refs) {
              await api.bindTaskShareMessage(shareRef, sent.id);
              boundRefs.add(shareRef);
            }
          }
        }
      } catch (_) {
        for (final shareRef in createdRefs.where(
          (ref) => !boundRefs.contains(ref),
        )) {
          try {
            await api.revokeTaskShareGrant(shareRef);
          } catch (_) {}
        }
        rethrow;
      }
    }, ensureCurrentConversation: false);
    if (_messageMultiSelectMode) _exitMessageMultiSelect();
    if (mounted) {
      _showToast('已转发${units.length}条');
      setState(_clearPendingNewMessages);
      _scrollToPreferredAnchor(force: true);
    }
  }

  Future<void> _startForwardFlow(
    List<_ForwardUnit> units, {
    required bool fromMultiSelect,
  }) async {
    if (units.isEmpty) {
      _showToast('请先选择消息');
      return;
    }
    final allWeekly = units.every(
      (u) => u.kind.toUpperCase() == 'WEEKLY_SUMMARY',
    );
    final mode = allWeekly ? 'separate' : await _pickForwardMode();
    if (mode == null) return;
    final targetConversationId = await _pickForwardConversationId();
    if (targetConversationId == null || targetConversationId <= 0) return;
    final merged = mode == 'merged';
    await _sendForwardToConversation(
      conversationId: targetConversationId,
      units: units,
      merged: merged,
    );
    if (fromMultiSelect && _messageMultiSelectMode) {
      _exitMessageMultiSelect();
    }
  }

  Future<void> _forwardSelectedMessages() async {
    final units = _forwardUnitsFromMessages(_multiSelectedMessages);
    await _startForwardFlow(units, fromMultiSelect: true);
  }

  Future<void> _copySelectedMessages() async {
    final selected = _multiSelectedMessages;
    if (selected.length == 1 && selected.first.kind.toUpperCase() == 'IMAGE') {
      await _copyMessageImage(selected.first);
      return;
    }
    final texts = selected
        .map(_messageForwardText)
        .where((e) => e.trim().isNotEmpty)
        .toList(growable: false);
    if (texts.isEmpty) {
      _showToast('请先选择消息');
      return;
    }
    ChatImageClipboard.clear();
    await Clipboard.setData(ClipboardData(text: texts.join('\n')));
    if (mounted) _showToast('已复制${texts.length}条消息');
  }

  NativeChatMessage? _quoteHintMessage(ChatMessageQuote quote) {
    if (quote.isEmpty) return null;
    return NativeChatMessage(
      id: quote.messageId,
      senderUserId: quote.senderUserId,
      senderName: quote.senderName,
      kind: quote.kind,
      bodyText: quote.bodyText,
      createdAt: null,
    );
  }

  Future<void> _jumpToQuotedMessage(
    int messageId, {
    ChatMessageQuote? quote,
  }) async {
    if (messageId <= 0) return;
    if (_messages.any((m) => m.id == messageId)) {
      final hasNewerLocal = _messages.any((m) => m.id > messageId);
      setState(() {
        _locatedMode = true;
        if (hasNewerLocal) _hasNewer = true;
      });
      _highlightAndScroll(messageId);
      return;
    }
    final conv = _conversation;
    if (conv == null || conv.id <= 0) {
      _showToast('找不到原消息');
      return;
    }
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final page = await _service.fetchMessagesAround(
        conv.id,
        messageId,
        hint: quote != null ? _quoteHintMessage(quote) : null,
      );
      if (!mounted) return;
      final msgs = _enrichMessages(page.items, conv)
        ..sort((a, b) => a.id.compareTo(b.id));
      if (!msgs.any((m) => m.id == messageId)) {
        setState(() => _locating = false);
        _showToast('找不到原消息');
        return;
      }
      setState(() {
        _messages = msgs;
        _hasMore = page.hasMore;
        _hasNewer = page.hasNewer;
        _locatedMode = true;
        _locating = false;
        if (page.peerLastReadMessageId != null) {
          _peerLastReadMessageId = page.peerLastReadMessageId!;
        }
      });
      _highlightAndScroll(messageId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _locating = false);
      _showToast('定位消息失败：${friendlyErrorText(e)}');
    }
  }

  Widget _wrapQuotedContent(NativeChatMessage m, bool mine, Widget child) {
    final quote = ChatMessageQuote.fromPayload(m.payload);
    if (quote.isEmpty) return child;
    return Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: chatBubbleMaxWidth(constraints.maxWidth),
              ),
              child: ChatQuoteBlock(
                quote: quote,
                mine: mine,
                onTap: () =>
                    _jumpToQuotedMessage(quote.messageId, quote: quote),
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _openChatUrl(Uri uri) async {
    try {
      final opened = await openMaybeAmSsoUrl(widget.session, uri);
      if (!opened) {
        _showToast('无法打开系统浏览器，请检查默认浏览器设置后重试', error: true);
      }
    } catch (e) {
      _showToast(friendlyErrorText(e), error: true);
    }
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    showDunesToast(
      context,
      message,
      kind: error || dunesToastLooksLikeError(message)
          ? DunesToastKind.error
          : DunesToastKind.normal,
    );
  }

  Future<String> _resolveMediaUrl(String source) {
    if (_mediaUrlCache.containsKey(source)) return _mediaUrlCache[source]!;
    final future = _service.resolveMediaUrl(source);
    if (isDesktopCommOnly && _mediaUrlCache.length >= 256) {
      _mediaUrlCache.remove(_mediaUrlCache.keys.first);
    }
    _mediaUrlCache[source] = future;
    return future;
  }

  String _voiceAsrKey({required int messageId, Map<String, dynamic>? payload}) {
    final objectKey = ConversationService.mediaObjectKey(payload).trim();
    if (objectKey.isNotEmpty) return 'ok:$objectKey';
    if (messageId > 0) return 'msg:$messageId';
    final url = ConversationService.mediaDirectUrl(payload).trim();
    if (url.isNotEmpty) return 'url:${url.hashCode}';
    return '';
  }

  Future<Uint8List> _loadVoiceBytes(NativeChatMessage m) async {
    if (ConversationService.hasAuthMedia(m.payload)) {
      return _service.loadCachedChatMediaBytes(m.payload);
    }
    final url = ConversationService.mediaDirectUrl(m.payload).trim();
    if (url.isEmpty) throw Exception('语音地址为空');
    final resp = await http.get(Uri.parse(url));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('下载语音失败 HTTP ${resp.statusCode}');
    }
    return resp.bodyBytes;
  }

  Future<void> _transcribeVoiceMessage(NativeChatMessage m) async {
    if (m.kind.toUpperCase() != 'AUDIO') return;
    final key = _voiceAsrKey(messageId: m.id, payload: m.payload);
    if (key.isEmpty) {
      _showToast('无法转写：语音文件缺失', error: true);
      return;
    }
    final existing = VoiceAsrStore.instance.textFor(key);
    if (existing != null && existing.trim().isNotEmpty) {
      // 已有转写结果：气泡下方已展示，无需再弹编辑发送面板。
      _showToast('已转写');
      return;
    }
    if (VoiceAsrStore.instance.isLoading(key)) {
      _showToast('正在转写…');
      return;
    }
    try {
      await VoiceAsrStore.instance.transcribe(
        key: key,
        request: () async {
          final bytes = await _loadVoiceBytes(m);
          return _service.transcribeVoice(
            bytes: bytes,
            fileName: _mediaDownloadFileName(m),
          );
        },
      );
      if (!mounted) return;
      // 已发送语音只在气泡下展示转写，不走「编辑/发送」草稿面板。
      _showToast('转写完成');
    } catch (e) {
      if (mounted) {
        final detail = friendlyErrorText(
          e,
          fallback: e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
        );
        _showToast(
          detail.startsWith('转写') || detail.startsWith('语音')
              ? detail
              : '转写失败：$detail',
          error: true,
        );
      }
    }
  }

  Future<void> _showVoiceTranscriptComposer(
    String transcript, {
    Uint8List? originalBytes,
    String? originalFilePath,
    Future<Uint8List> Function()? loadOriginal,
    required String fileName,
    required String mimeType,
    required int durationSec,
  }) async {
    if (!mounted || transcript.trim().isEmpty) return;
    // 打开转文字面板前先贴底，和聚焦输入框一样把最新消息顶起来。
    await _scrollToLatestForInput(userInitiated: true);
    if (!mounted) return;
    final result = await showVoiceTranscriptPanel(
      context: context,
      transcript: transcript,
      durationSec: durationSec,
      originalFilePath: originalFilePath,
      originalBytes: originalFilePath == null ? originalBytes : null,
      loadOriginalBytes: originalFilePath == null && originalBytes == null
          ? loadOriginal
          : null,
      fileName: fileName,
    );
    if (!mounted || result == null) return;
    if (result.action == VoiceTranscriptAction.text) {
      await _sendVoiceTranscriptText(result.text);
    } else {
      await _sendOriginalVoice(
        originalBytes: originalBytes,
        loadOriginal: loadOriginal,
        fileName: fileName,
        mimeType: mimeType,
        durationSec: durationSec,
      );
    }
  }

  Future<void> _sendVoiceTranscriptText(String text) async {
    final conv = _conversation;
    final value = text.trim();
    if (conv == null || value.isEmpty || conv.dissolved) return;
    await _guardSend(
      () => _service.sendText(_requireReadyConversationId(), value),
    );
  }

  Future<void> _sendOriginalVoice({
    Uint8List? originalBytes,
    Future<Uint8List> Function()? loadOriginal,
    required String fileName,
    required String mimeType,
    required int durationSec,
  }) async {
    final conv = _conversation;
    if (conv == null || conv.dissolved) return;
    await _guardSend(() async {
      final bytes = originalBytes ?? await loadOriginal!();
      await _service.sendAudio(
        conversationId: _requireReadyConversationId(),
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        durationSec: durationSec,
      );
    });
  }

  String _mediaSource(Map<String, dynamic>? payload) {
    if (payload == null) return '';
    final url = (payload['url'] ?? '').toString().trim();
    if (url.isNotEmpty) return url;
    return (payload['objectKey'] ?? '').toString().trim();
  }

  Future<void> _openMeetingMinutesShare(MeetingMinutesChatShare share) async {
    if (share.meetingId <= 0) {
      _showToast('会议纪要无效', error: true);
      return;
    }
    if (!mounted) return;
    await showNativeMeetingDetail(
      context: context,
      session: widget.session,
      meetingId: share.meetingId,
      summaryOnly: true,
    );
  }

  Future<void> _askTurtleAboutMeetingShare(
    MeetingMinutesChatShare share,
  ) async {
    if (share.meetingId <= 0) {
      _showToast('会议纪要无效', error: true);
      return;
    }
    var resolvedTitle = share.title.trim().isEmpty
        ? '会议纪要 #${share.meetingId}'
        : share.title.trim();
    var meetingDate = '';
    var summaryText = '';
    final meetingSvc = NativeMeetingService(session: widget.session);
    try {
      final detail = await meetingSvc
          .fetchDetail(share.meetingId)
          .timeout(const Duration(seconds: 8));
      if (detail.title.trim().isNotEmpty) {
        resolvedTitle = detail.title.trim();
      }
      meetingDate = detail.meetingDate.trim();
      summaryText = detail.summary.trim();
    } catch (_) {
      // 网络或权限拉取失败时仍保留 meetingId，交由 Turtle 通过会议工具兜底读取。
    }
    if (!mounted) return;

    final buf = StringBuffer()
      ..writeln('【沙丘会议纪要上下文】')
      ..writeln('会议标题：$resolvedTitle')
      ..writeln('会议 ID：${share.meetingId}');
    if (meetingDate.isNotEmpty) {
      buf.writeln('会议时间：$meetingDate');
    }
    if (summaryText.isNotEmpty) {
      final clipped = summaryText.length > 12000
          ? '${summaryText.substring(0, 12000)}\n...(已截断，完整内容可调 dunes_meeting_get_detail 读取)'
          : summaryText;
      buf
        ..writeln('会议摘要：')
        ..writeln(clipped);
    } else {
      buf.writeln(
        '（未直接附带摘要正文，请先调用 dunes_meeting_get_detail(meetingId: ${share.meetingId}) 读取完整会议纪要。）',
      );
    }
    buf.writeln(
      '\n请帮我对这份会议纪要进行深度 AI 分析：\n'
      '1）核心议题与关键结论；\n'
      '2）已达成的决策与待确认的分歧/风险点；\n'
      '3）行动项清单（明确负责人与时间节点，若我后续需要建千机任务再调用建任务工具）。',
    );

    TurtleBridge.instance.ask(
      context,
      TurtleContextRequest(
        source: 'meeting',
        objectKey: '${share.meetingId}',
        autoSend: true,
        title: 'AI 分析 · $resolvedTitle',
        prompt: buf.toString(),
      ),
    );
  }

  Widget _kpiSummaryCard(KpiScoreSummaryData data) {
    return ChatKpiScoreSummaryCard(
      data: data,
      onOpenPerson: (row) => unawaited(_openKpiSummaryPerson(data, row)),
    );
  }

  Future<void> _openKpiSummaryPerson(
    KpiScoreSummaryData data,
    KpiScoreSummaryRow row,
  ) async {
    if (data.month.trim().isEmpty) {
      _showToast('这条是旧转发，重新转发后才能看明细');
      return;
    }
    if (!mounted) return;
    await showKpiSummaryPersonSheet(
      context: context,
      session: widget.session,
      name: row.name,
      month: data.month,
      userId: row.userId,
    );
  }

  Future<void> _forwardApprovalToChat() async {
    final conv = _conversation;
    if (conv == null) {
      _showToast('会话未就绪', error: true);
      return;
    }
    final share = await showApprovalPickerSheet(
      context: context,
      session: widget.session,
    );
    if (share == null || !mounted) return;
    try {
      await _service.sendText(
        conv.id,
        share.bodyText,
        payload: share.toMessagePayload(),
      );
      if (mounted) _showToast('已转发审批');
    } catch (e) {
      if (mounted) {
        _showToast(
          '转发失败：${friendlyErrorText(e, fallback: '请稍后重试')}',
          error: true,
        );
      }
    }
  }

  void _openApprovalShare(ApprovalChatShare share, {int messageId = 0}) {
    final open = widget.onOpenApprovalShare;
    if (open != null) {
      final convId = _conversation?.id ?? 0;
      open(
        messageId > 0 && convId > 0
            ? share.withChatAnchor(conversationId: convId, messageId: messageId)
            : share,
      );
      return;
    }
    _showToast('无法打开审批详情', error: true);
  }

  Future<void> _openCloudDocForChat() async {
    final conv = _conversation;
    if (conv == null) {
      _showToast('会话未就绪', error: true);
      return;
    }
    if (widget.session.isExternalUser) {
      _showToast('外部用户无权访问内部云文档', error: true);
      return;
    }
    if (_toolsOpen) {
      setState(() => _toolsOpen = false);
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeCtx) => NativeDocsPage(
          session: widget.session,
          onBack: () => Navigator.of(routeCtx).pop(),
          targetConversationId: conv.id,
          sendToChatLabel: '发到当前会话',
          onSendToChat: (share) async {
            await _service.sendText(
              conv.id,
              share.bodyText,
              payload: share.toMessagePayload(),
            );
            if (mounted) _showToast('已发送云文档');
          },
        ),
      ),
    );
  }

  Future<void> _openOfficeDocShare(OfficeDocChatShare share) async {
    if (widget.session.isExternalUser) {
      _showToast('外部用户无权访问内部云文档', error: true);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeCtx) => NativeOfficeEditorPage(
          session: widget.session,
          itemId: share.itemId,
          fileName: share.displayName,
          mimeType: share.mimeType,
          sizeBytes: share.sizeBytes,
          onBack: () => Navigator.of(routeCtx).pop(),
        ),
      ),
    );
  }

  void _openTaskShare(TaskChatShare share) {
    final open = widget.onOpenTaskShare;
    if (open != null) {
      open(share);
      return;
    }
    _showToast('无法打开任务详情', error: true);
  }

  void _openTaskShareBundle(TaskChatShareBundle bundle) {
    unawaited(
      showTaskChatShareBundleDetailSheet(
        context: context,
        bundle: bundle,
        onOpenTask: _openTaskShare,
      ),
    );
  }

  void _openGroupReplyPersonShare(Map<String, dynamic>? payload) {
    final person = QianjiGroupReplyShareCard.personFromPayload(payload);
    if (person == null) {
      _showToast('这张群响应名片没有可展示的明细', error: true);
      return;
    }
    unawaited(
      showQianjiGroupReplyPersonDetails(
        context: context,
        session: widget.session,
        person: person,
      ),
    );
  }

  void _openDailyReportPersonShare(Map<String, dynamic>? payload) {
    final data = QianjiDailyReportShareCard.payloadData(payload);
    final report = QianjiDailyReportShareCard.reportFromPayload(payload);
    if (data == null || report == null) {
      _showToast('这张日报名片没有可展示的内容', error: true);
      return;
    }
    unawaited(
      showQianjiDailyReportDetail(
        context: context,
        userName: '${data['userName'] ?? '员工'}',
        departmentName: '${data['departmentName'] ?? ''}',
        report: report,
      ),
    );
  }

  void _openPayrollReportShare(Map<String, dynamic>? payload) {
    final share = PayrollReportShareCardData.fromPayload(payload);
    if (share == null) {
      _showToast('这张工资名片无效或已失效', error: true);
      return;
    }
    unawaited(
      showPayrollReportShareDetails(
        context: context,
        session: widget.session,
        share: share,
      ),
    );
  }

  String _approvalStatusLabel(String status) {
    return detailStatusLabel(status);
  }

  Future<void> _openKbDocShare(KbChatDocShare share) async {
    final docId = share.openDocId;
    if (docId.isEmpty) {
      _showToast('文档无效，无法打开', error: true);
      return;
    }
    try {
      final kb = NativeKbService(session: widget.session);
      final downloaded = await kb.downloadDocumentBytes(
        docId: docId,
        hint: share.toDocument(),
      );
      final fileName = downloaded.fileName.trim().isNotEmpty
          ? downloaded.fileName.trim()
          : (share.fileName.trim().isNotEmpty
                ? share.fileName.trim()
                : share.title);
      final cacheKey = 'kb-forward-$docId';
      final localPath = await file_dl.saveBytesAsCachedFile(
        downloaded.bytes,
        cacheKey,
        fileName,
        conversationId: _chatConversationId,
      );
      if (!mounted) return;
      if (localPath == null || localPath.isEmpty) {
        _showToast('保存文件失败', error: true);
        return;
      }
      final payload = <String, dynamic>{
        'fileName': fileName,
        'mimeType': lookupMimeType(fileName) ?? 'application/octet-stream',
        'size': downloaded.bytes.length,
        ...share.toMessagePayload(),
      };
      await _openKbFileAttachment(
        payload,
        fileName,
        initialLocalPath: localPath,
      );
    } catch (e) {
      if (!mounted) return;
      _showToast(friendlyErrorText(e, fallback: '打开失败，请重新转发该文档'), error: true);
    }
  }

  /// 知识库文件：Markdown / PDF 应用内预览；其它进文件详情页。
  Future<void> _openKbFileAttachment(
    Map<String, dynamic>? payload,
    String fileName, {
    String? initialLocalPath,
  }) async {
    if (chatPayloadIsMarkdown(payload, fileName)) {
      await showChatMarkdownPreview(
        context: context,
        service: _service,
        payload: payload,
        fileName: fileName,
        initialLocalPath: initialLocalPath,
      );
      return;
    }
    if (chatPayloadIsPdf(payload, fileName)) {
      await showChatPdfPreview(
        context: context,
        service: _service,
        payload: payload,
        fileName: fileName,
        saveToKbSession: widget.session,
        saveToDriveSession: widget.session,
      );
      return;
    }
    if (!mounted) return;
    await showChatFilePreview(
      context: context,
      service: _service,
      payload: payload,
      fileName: fileName,
      conversationId: _chatConversationId,
      initialLocalPath: initialLocalPath,
      saveToKbSession: widget.session,
      saveToDriveSession: widget.session,
      onDownloaded: () {
        final key = _downloadedKey(payload, fileName);
        if (key.isEmpty || !mounted) return;
        setState(() => _downloadedFileKeys.add(key));
      },
    );
  }

  Future<void> _openFileAttachment(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    final kbSession = chatFileSupportsKbUpload(fileName, payload)
        ? widget.session
        : null;
    // Markdown 在各端统一应用内预览；其它文件保持原有打开方式。
    if (chatPayloadIsMarkdown(payload, fileName)) {
      await showChatMarkdownPreview(
        context: context,
        service: _service,
        payload: payload,
        fileName: fileName,
      );
      return;
    }
    // PC 上 PDF 与 Excel/Word 等文件保持一致：下载后交给系统默认应用打开，
    // 不再使用应用内 PDF 弹框；移动端仍保留内置预览。
    if (isDesktopCommOnly) {
      await _openOrDownloadFileOnDesktop(payload, fileName);
      return;
    }
    if (chatPayloadIsPdf(payload, fileName)) {
      await showChatPdfPreview(
        context: context,
        service: _service,
        payload: payload,
        fileName: fileName,
        saveToKbSession: kbSession,
        saveToDriveSession: widget.session,
      );
      return;
    }
    // APP：微信式文件页，用其他应用打开。
    if (!mounted) return;
    await showChatFilePreview(
      context: context,
      service: _service,
      payload: payload,
      fileName: fileName,
      conversationId: _chatConversationId,
      saveToKbSession: kbSession,
      saveToDriveSession: widget.session,
      onDownloaded: () {
        final key = _downloadedKey(payload, fileName);
        if (key.isEmpty || !mounted) return;
        setState(() => _downloadedFileKeys.add(key));
      },
    );
  }

  /// 将消息（文本 / 图片 / 文件）通过系统分享面板转发到微信或外部应用。
  Future<void> _shareMessageExternally(
    NativeChatMessage m,
    String attachmentName,
  ) async {
    final kind = m.kind.toUpperCase();
    try {
      if (kind == 'IMAGE' || kind == 'FILE' || kind == 'VIDEO') {
        final payload = m.payload;
        final fallbackName = kind == 'IMAGE'
            ? 'image_${m.id}.jpg'
            : (kind == 'VIDEO' ? 'video_${m.id}.mp4' : 'file_${m.id}');
        final fileName = attachmentName.trim().isNotEmpty
            ? attachmentName.trim()
            : fallbackName;
        final mimeType = (payload?['mimeType'] ?? '').toString().trim();
        if (ConversationService.hasAuthMedia(payload)) {
          _showToast('正在准备分享文件…');
          final bytes = await _service.loadChatMediaBytes(payload);
          if (!mounted) return;
          if (bytes.isEmpty) {
            _showToast('文件内容为空', error: true);
            return;
          }
          await ExternalShareService.instance.shareBytes(
            bytes: bytes,
            fileName: fileName,
            mimeType: mimeType.isEmpty ? null : mimeType,
          );
          return;
        }
        final cacheKey = _fileCacheKey(payload);
        final path = await _saveAttachmentToDisk(
          payload,
          fileName,
          cacheKey: cacheKey,
        );
        if (!mounted) return;
        if (path == null || path.isEmpty) {
          _showToast('无法读取文件内容', error: true);
          return;
        }
        await ExternalShareService.instance.shareFiles(
          <String>[path],
          mimeType: mimeType.isEmpty ? null : mimeType,
        );
        return;
      }

      final text = _messageCopyText(m).trim();
      if (text.isEmpty) {
        _showToast('当前消息暂不支持外部分享', error: true);
        return;
      }
      await ExternalShareService.instance.shareText(text);
    } catch (e) {
      if (!mounted) return;
      _showToast(friendlyErrorText(e, fallback: '调起系统分享失败'), error: true);
    }
  }

  /// 将会话附件存入微盘（可选空间与文件夹）。
  Future<void> _saveChatAttachmentToDrive(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    if (_downloadingMedia) {
      _showToast('正在处理，请稍候…');
      return;
    }
    final pick = await pickDriveSaveLocation(
      context: context,
      session: widget.session,
      fileName: fileName,
    );
    if (pick == null || !mounted) return;

    final cacheKey = _fileCacheKey(payload);
    _beginDownload(cacheKey);
    try {
      List<int> bytes;
      if (ConversationService.hasAuthMedia(payload)) {
        bytes = await _service.loadChatMediaBytes(
          payload,
          onProgress: _setDownloadProgress,
          cancelToken: _activeDownloadCancel,
        );
      } else {
        final path = await _saveAttachmentToDisk(
          payload,
          fileName,
          cacheKey: cacheKey,
        );
        if (path == null || path.isEmpty) {
          throw Exception('无法读取文件内容');
        }
        bytes = await XFile(path).readAsBytes();
        _markFileDownloaded(payload, fileName);
      }
      if (bytes.isEmpty) throw Exception('文件内容为空');
      if (!mounted) return;
      final mimeType = (payload?['mimeType'] ?? '').toString().trim();
      final sourceKey = cacheKey;
      final ok = await uploadBytesToDriveLocation(
        context: context,
        session: widget.session,
        location: pick,
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType.isEmpty ? null : mimeType,
        sourceKey: sourceKey,
      );
      if (ok && sourceKey.isNotEmpty && mounted) {
        setState(() => _driveSavedFileKeys.add(sourceKey));
      }
    } on ChatDownloadCancelledException {
      if (mounted) _showToast('已取消下载');
    } catch (e) {
      if (_activeDownloadCancel?.isCancelled == true) {
        if (mounted) _showToast('已取消下载');
      } else if (mounted) {
        _showToast(friendlyErrorText(e, fallback: '存入微盘失败，请稍后重试'), error: true);
      }
    } finally {
      _endDownload();
    }
  }

  bool _isDriveSaved(Map<String, dynamic>? payload) {
    final key = _fileCacheKey(payload);
    return key.isNotEmpty && _driveSavedFileKeys.contains(key);
  }

  Future<void> _ensureDriveSavedKnown(Map<String, dynamic>? payload) async {
    final key = _fileCacheKey(payload);
    if (key.isEmpty || _driveSavedFileKeys.contains(key)) return;
    final saved = await isChatFileSavedToDrive(
      session: widget.session,
      sourceKey: key,
    );
    if (!saved || !mounted) return;
    setState(() => _driveSavedFileKeys.add(key));
  }

  /// 将会话附件存入当前用户知识库（文档 / 图片 / 语音等）。
  Future<void> _saveChatAttachmentToKb(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    if (!chatFileSupportsKbUpload(fileName, payload)) {
      _showToast('仅支持 $kChatKbUploadSupportLabel', error: true);
      return;
    }
    if (_downloadingMedia) {
      _showToast('正在处理，请稍候…');
      return;
    }
    final title = fileName.trim().isNotEmpty ? fileName.trim() : '文档';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('存入我的知识库'),
        content: Text(
          '将把「$title」存入你的知识库，上传后可检索引用。\n\n是否继续？',
          style: DunesTypography.sans(fontSize: 14, height: 1.55, context: ctx),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认存入'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final cacheKey = _fileCacheKey(payload);
    _beginDownload(cacheKey);
    try {
      List<int> bytes;
      if (ConversationService.hasAuthMedia(payload)) {
        bytes = await _service.loadChatMediaBytes(
          payload,
          onProgress: _setDownloadProgress,
          cancelToken: _activeDownloadCancel,
        );
      } else {
        final path = await _saveAttachmentToDisk(
          payload,
          fileName,
          cacheKey: cacheKey,
        );
        if (path == null || path.isEmpty) {
          throw Exception('无法读取文件内容');
        }
        bytes = await XFile(path).readAsBytes();
        _markFileDownloaded(payload, fileName);
      }
      if (bytes.isEmpty) throw Exception('文件内容为空');
      final kb = NativeKbService(session: widget.session);
      await kb.uploadDocument(bytes: bytes, fileName: fileName, title: title);
      KbDocumentCoordinator.instance.notifyChanged();
      if (!mounted) return;
      _showToast('已存入你的知识库，正在后台解析入库');
    } on ChatDownloadCancelledException {
      if (mounted) _showToast('已取消下载');
    } catch (e) {
      if (_activeDownloadCancel?.isCancelled == true) {
        if (mounted) _showToast('已取消下载');
      } else if (mounted) {
        _showToast(
          friendlyErrorText(e, fallback: '存入知识库失败，请稍后重试'),
          error: true,
        );
      }
    } finally {
      _endDownload();
    }
  }

  String _fileCacheKey(Map<String, dynamic>? payload) {
    if (payload == null) return '';
    final objectKey = (payload['objectKey'] ?? '').toString().trim();
    if (objectKey.isNotEmpty) return objectKey;
    return ConversationService.mediaDirectUrl(payload);
  }

  String _downloadedKey(Map<String, dynamic>? payload, String fileName) {
    final cacheKey = _fileCacheKey(payload);
    if (cacheKey.isNotEmpty) return cacheKey;
    return fileName.trim();
  }

  bool _isFileDownloaded(Map<String, dynamic>? payload, String fileName) {
    final key = _downloadedKey(payload, fileName);
    return key.isNotEmpty && _downloadedFileKeys.contains(key);
  }

  int? get _chatConversationId {
    final id = _conversation?.id ?? 0;
    return id > 0 ? id : null;
  }

  Future<void> _refreshDownloadedFileFlags() async {
    if (kIsWeb) return;
    final conversationId = _chatConversationId;
    final next = <String>{};
    for (final m in _messages) {
      if (m.kind.toUpperCase() != 'FILE') continue;
      final fileName = _mediaDownloadFileName(m);
      final cacheKey = _fileCacheKey(m.payload);
      final cached = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: conversationId,
      );
      if (cached != null && cached.isNotEmpty) {
        final key = _downloadedKey(m.payload, fileName);
        if (key.isNotEmpty) next.add(key);
      }
    }
    if (!mounted) return;
    final changed =
        next.length != _downloadedFileKeys.length ||
        !next.containsAll(_downloadedFileKeys);
    if (!changed) return;
    setState(() {
      _downloadedFileKeys
        ..clear()
        ..addAll(next);
    });
  }

  void _markFileDownloaded(Map<String, dynamic>? payload, String fileName) {
    final key = _downloadedKey(payload, fileName);
    if (key.isEmpty) return;
    if (_downloadedFileKeys.contains(key)) return;
    if (!mounted) {
      _downloadedFileKeys.add(key);
      return;
    }
    setState(() => _downloadedFileKeys.add(key));
  }

  Future<void> _openOrDownloadFileOnDesktop(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    final cacheKey = _fileCacheKey(payload);
    final conversationId = _chatConversationId;
    if (cacheKey.isNotEmpty || conversationId != null) {
      final cached = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: conversationId,
      );
      if (cached != null && cached.isNotEmpty) {
        try {
          await file_dl.openLocalFile(cached);
          _markFileDownloaded(payload, fileName);
          return;
        } catch (_) {
          // 缓存损坏或关联应用失败时重新下载。
        }
      }
    }
    if (_downloadingMedia) {
      _showToast('正在下载，请稍候…');
      return;
    }
    _beginDownload(cacheKey);
    try {
      final savedPath = await _saveAttachmentToDisk(
        payload,
        fileName,
        cacheKey: cacheKey,
      );
      if (!mounted) return;
      if (savedPath == null || savedPath.isEmpty) {
        _showToast('文件已保存，但无法自动打开');
        return;
      }
      _markFileDownloaded(payload, fileName);
      try {
        await file_dl.openLocalFile(savedPath);
      } catch (e) {
        // 已下载成功但系统没有关联应用时，引导用户手动打开。
        if (!mounted) return;
        _showToast('已下载到本地，请用其他应用打开');
        try {
          await file_dl.revealLocalFile(savedPath);
        } catch (_) {}
      }
    } on ChatDownloadCancelledException {
      if (mounted) _showToast('已取消下载');
    } catch (e) {
      if (_activeDownloadCancel?.isCancelled == true) {
        if (mounted) _showToast('已取消下载');
      } else {
        _showToast('打开失败：${friendlyErrorText(e)}', error: true);
      }
    } finally {
      _endDownload();
    }
  }

  /// PC：确保本地有文件后，在资源管理器 / Finder 中选中显示。
  Future<void> _revealFileOnDesktop(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    final cacheKey = _fileCacheKey(payload);
    final conversationId = _chatConversationId;
    String? path;
    if (cacheKey.isNotEmpty || conversationId != null) {
      path = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: conversationId,
      );
    }
    if (path == null || path.isEmpty) {
      if (_downloadingMedia) {
        _showToast('正在下载，请稍候…');
        return;
      }
      _beginDownload(cacheKey);
      try {
        path = await _saveAttachmentToDisk(
          payload,
          fileName,
          cacheKey: cacheKey,
        );
      } on ChatDownloadCancelledException {
        if (mounted) _showToast('已取消下载');
        return;
      } catch (e) {
        if (_activeDownloadCancel?.isCancelled == true) {
          if (mounted) _showToast('已取消下载');
        } else {
          _showToast('下载失败：${friendlyErrorText(e)}', error: true);
        }
        return;
      } finally {
        _endDownload();
      }
    }
    if (!mounted) return;
    if (path == null || path.isEmpty) {
      _showToast('文件未找到', error: true);
      return;
    }
    try {
      await file_dl.revealLocalFile(path);
    } catch (e) {
      _showToast('无法打开文件夹：${friendlyErrorText(e)}', error: true);
    }
  }

  /// PC：拖到桌面 / Finder 前确保本地有一份文件（复制，不删缓存）。
  Future<String?> _resolveChatAttachmentPathForDrag(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    if (kIsWeb || !isDesktopCommOnly || payload == null) return null;
    final cacheKey = _fileCacheKey(payload);
    final conversationId = _chatConversationId;
    try {
      final cached = await file_dl.findCachedChatFile(
        cacheKey,
        fileName,
        conversationId: conversationId,
      );
      if (cached != null && cached.isNotEmpty) return cached;
      if (ConversationService.hasAuthMedia(payload)) {
        final bytes = await _service.loadChatMediaBytes(payload);
        if (bytes.isEmpty) return null;
        final path = await file_dl.saveBytesAsCachedFile(
          bytes,
          cacheKey,
          fileName,
          conversationId: conversationId,
        );
        if (path != null && path.isNotEmpty) {
          _markFileDownloaded(payload, fileName);
        }
        return path;
      }
      final url = ConversationService.mediaDirectUrl(payload);
      if (url.isEmpty) return null;
      final path = await file_dl.openUrlAsFile(
        url,
        fileName,
        cacheKey: cacheKey.isEmpty ? null : cacheKey,
        conversationId: conversationId,
      );
      if (path != null && path.isNotEmpty) {
        _markFileDownloaded(payload, fileName);
      }
      return path;
    } catch (_) {
      return null;
    }
  }

  Widget _wrapDesktopFileDrag({
    required Map<String, dynamic>? payload,
    required String fileName,
    required Widget child,
    bool enabled = true,
  }) {
    if (!isDesktopCommOnly || !enabled || _messageMultiSelectMode) {
      return child;
    }
    return ChatDesktopFileDrag(
      fileName: fileName,
      resolveLocalPath: () =>
          _resolveChatAttachmentPathForDrag(payload, fileName),
      child: child,
    );
  }

  Widget _wrapDesktopImageGroupDrag({
    required List<NativeChatMessage> messages,
    required Widget child,
    bool enabled = true,
  }) {
    if (!isDesktopCommOnly ||
        !enabled ||
        _messageMultiSelectMode ||
        messages.isEmpty) {
      return child;
    }
    final first = messages.first;
    final firstName = ConversationService.mediaFileName(
      first.payload,
      fallback: 'image-${first.id}.jpg',
    );
    return ChatDesktopFileDrag(
      fileName: firstName,
      resolveLocalPaths: () async {
        final paths = await Future.wait<String?>(
          messages.map((msg) {
            final name = ConversationService.mediaFileName(
              msg.payload,
              fallback: 'image-${msg.id}.jpg',
            );
            return _resolveChatAttachmentPathForDrag(msg.payload, name);
          }),
        );
        return paths
            .whereType<String>()
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList(growable: false);
      },
      child: child,
    );
  }

  Future<String?> _saveAttachmentToDisk(
    Map<String, dynamic>? payload,
    String fileName, {
    String cacheKey = '',
  }) async {
    final conversationId = _chatConversationId;
    final cancel = _activeDownloadCancel;
    final path = await file_dl.downloadChatAttachment(
      _service,
      payload,
      fileName,
      onProgress: _setDownloadProgress,
      cacheKey: cacheKey.isEmpty ? null : cacheKey,
      conversationId: conversationId,
      cancelToken: cancel,
    );
    _notifyIfFileSavedAsCopy(fileName, path);
    return path;
  }

  void _notifyIfFileSavedAsCopy(String originalName, String? savedPath) {
    if (savedPath == null || savedPath.isEmpty) return;
    if (!savedChatFileRenamed(originalName, savedPath)) return;
    _showToast('原文件正在使用，已另存为 ${chatFileBasename(savedPath)}');
  }

  Future<bool> _confirmFileDownload(
    String fileName, {
    Map<String, dynamic>? payload,
  }) async {
    final sizeHint = _fileSizeHint(payload);
    final detail = sizeHint == null ? fileName : '$fileName\n$sizeHint';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('下载文件'),
        content: Text(
          '确定要下载以下文件吗？\n\n$detail',
          style: DunesTypography.sans(
            fontSize: 13.5,
            height: 1.5,
            context: ctx,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('下载'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  String? _fileSizeHint(Map<String, dynamic>? payload) {
    if (payload == null) return null;
    final size = payload['size'];
    if (size is! num || size <= 0) return null;
    final bytes = size.toInt();
    if (bytes < 1024) return '大小：$bytes B';
    if (bytes < 1024 * 1024) {
      return '大小：${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '大小：${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _downloadFile(
    Map<String, dynamic>? payload,
    String fileName, {
    bool force = false,
    bool showSuccessDialog = true,
  }) async {
    if (_downloadingMedia) {
      _showToast('正在下载，请稍候…');
      return;
    }
    final cacheKey = _fileCacheKey(payload);
    _beginDownload(cacheKey);
    try {
      // This path always sends a fresh GET, including re-downloads. Keep the
      // previous complete file until the streamed replacement is committed.
      final savedPath = await _saveAttachmentToDisk(
        payload,
        fileName,
        cacheKey: cacheKey,
      );
      if (!mounted) return;
      _markFileDownloaded(payload, fileName);
      if (savedPath == null || savedPath.isEmpty) {
        _showToast('已保存 $fileName');
        return;
      }
      if (showSuccessDialog) {
        _showDownloadSuccessDialog(savedPath, fileName);
      } else {
        _showToast(force ? '已重新下载 $fileName' : '已保存 $fileName');
      }
    } on ChatDownloadCancelledException {
      if (mounted) _showToast('已取消下载');
    } catch (e) {
      if (_activeDownloadCancel?.isCancelled == true) {
        if (mounted) _showToast('已取消下载');
      } else {
        _showToast('下载失败：${friendlyErrorText(e)}', error: true);
      }
    } finally {
      _endDownload();
    }
  }

  Future<void> _redownloadFile(
    Map<String, dynamic>? payload,
    String fileName,
  ) async {
    await _downloadFile(
      payload,
      fileName,
      force: true,
      showSuccessDialog: !isDesktopCommOnly,
    );
  }

  String _formatSavedPath(String path) {
    return path.replaceFirst('/storage/emulated/0', '内部存储');
  }

  void _showDownloadSuccessDialog(String savedPath, String fileName) {
    if (!mounted) return;
    final displayPath = _formatSavedPath(savedPath);
    final desktop = isDesktopCommOnly;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('下载完成'),
        content: Text('文件：$fileName\n保存位置：\n$displayPath'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
          if (desktop) ...[
            TextButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                try {
                  await file_dl.revealLocalFile(savedPath);
                } catch (e) {
                  if (!mounted) return;
                  _showToast('无法打开文件夹：${friendlyErrorText(e)}', error: true);
                }
              },
              child: const Text('打开文件夹'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                try {
                  await file_dl.openLocalFile(savedPath);
                } catch (e) {
                  if (!mounted) return;
                  _showToast('打开失败：${friendlyErrorText(e)}', error: true);
                }
              },
              child: const Text('打开'),
            ),
          ],
        ],
      ),
    );
  }

  /// PC/手机：打开会话图片图集预览，可左右切换同会话其他图片。
  Future<void> _openChatImageGallery(
    NativeChatMessage current, {
    List<NativeChatMessage>? groupMessages,
  }) async {
    final items = <ChatImagePreviewItem>[];
    var initialIndex = 0;
    for (final m in groupMessages ?? _messages) {
      if (m.kind.toUpperCase() != 'IMAGE' || m.payload == null) continue;
      if (m.id == current.id) initialIndex = items.length;
      items.add(
        ChatImagePreviewItem(
          payload: m.payload,
          fileName: ConversationService.mediaFileName(
            m.payload,
            fallback: 'image-${m.id}.jpg',
          ),
          messageId: m.id,
        ),
      );
    }
    if (items.isEmpty && current.payload != null) {
      items.add(
        ChatImagePreviewItem(
          payload: current.payload,
          fileName: ConversationService.mediaFileName(
            current.payload,
            fallback: 'image.jpg',
          ),
          messageId: current.id,
        ),
      );
    }
    if (items.isEmpty || !mounted) return;
    await showChatImagePreview(
      context,
      service: _service,
      items: items,
      initialIndex: initialIndex,
      conversationId: _chatConversationId,
    );
  }

  Future<void> _openChatImagePopupPreview(NativeChatMessage current) async {
    if (!mounted || current.payload == null) return;
    await showChatImagePopupPreview(
      context,
      service: _service,
      payload: current.payload,
      fileName: ConversationService.mediaFileName(
        current.payload,
        fallback: 'image-${current.id}.jpg',
      ),
      conversationId: _chatConversationId,
    );
  }

  String _mediaDownloadFileName(NativeChatMessage m) {
    final payload = m.payload;
    final fromPayload = ConversationService.mediaFileName(payload);
    if (fromPayload.isNotEmpty && fromPayload != 'download') return fromPayload;
    final kind = m.kind.toUpperCase();
    if (kind == 'AUDIO') return 'voice-${m.id}.m4a';
    if (kind == 'FILE') {
      final stripped = m.bodyText
          .replaceAll(RegExp(r'^\[[^\]]+\]\s*'), '')
          .trim();
      if (stripped.isNotEmpty) return stripped;
      return 'file-${m.id}';
    }
    if (kind == 'IMAGE') return 'image-${m.id}.jpg';
    return 'download';
  }

  bool _canDownloadMessage(NativeChatMessage m) {
    final kind = m.kind.toUpperCase();
    if (kind != 'FILE' &&
        kind != 'AUDIO' &&
        kind != 'IMAGE' &&
        kind != 'VIDEO') {
      return false;
    }
    final payload = m.payload;
    if (payload == null) return false;
    return ConversationService.hasAuthMedia(payload) ||
        ConversationService.mediaDirectUrl(payload).isNotEmpty;
  }

  Map<int, ({String? preset, String? objectKey})> get _memberAvatarMap =>
      _service.avatarMapFromMembers(_groupMembers);

  List<NativeChatMessage> _enrichMessages(
    List<NativeChatMessage> msgs, [
    NativeConversation? conv,
  ]) {
    final c = conv ?? _conversation;
    return _service.enrichMessagesWithAvatars(
      msgs,
      avatarByUserId: _memberAvatarMap,
      peerAvatarPreset: c?.peerAvatarPreset,
      peerAvatarObjectKey: c?.peerAvatarObjectKey,
      peerUserId: c?.peerUserId,
      selfUserId: widget.session.userId,
      selfAvatarPreset: _selfAvatarPreset,
      selfAvatarObjectKey: _selfAvatarObjectKey,
    );
  }

  ImUserAvatar _avatarForMessage(NativeChatMessage m, {required bool mine}) {
    final conv = _conversation;
    final size = isDesktopCommOnly
        ? desktopChatRowAvatarSize
        : chatMessageAvatarSize;
    if (mine) {
      final self = widget.session.displayName?.trim();
      final initial = self != null && self.isNotEmpty
          ? self.substring(0, 1)
          : '我';
      return ImUserAvatar(
        initial: initial,
        seed: widget.session.userId,
        size: size,
        avatarPreset: m.senderAvatarPreset ?? _selfAvatarPreset,
        avatarObjectKey: m.senderAvatarObjectKey ?? _selfAvatarObjectKey,
        avatarUrl: _selfAvatarUrl,
        avatarService: _service,
        borderRadius: size * 0.18,
      );
    }
    final name = m.senderName.isNotEmpty
        ? m.senderName
        : (conv?.displayTitle ?? '?');
    final seed = m.senderUserId > 0
        ? m.senderUserId
        : (conv?.peerUserId ?? conv?.id ?? 0);
    final memberAvatars = !_isPrivate && m.senderUserId > 0
        ? _memberAvatarMap[m.senderUserId]
        : null;
    // 群聊的 peerAvatar 只是会话列表里随便取的一名成员，不能回退到消息头像，
    // 否则未设置头像的成员会错用别人的预设/自定义头像。
    final usePeerFallback =
        _isPrivate &&
        (conv?.peerUserId == null ||
            conv!.peerUserId! <= 0 ||
            m.senderUserId == conv.peerUserId);
    final preset =
        m.senderAvatarPreset ??
        memberAvatars?.preset ??
        (usePeerFallback ? conv?.peerAvatarPreset : null);
    final objectKey =
        m.senderAvatarObjectKey ??
        memberAvatars?.objectKey ??
        (usePeerFallback ? conv?.peerAvatarObjectKey : null);
    return ImUserAvatar(
      initial: name.isNotEmpty ? name.substring(0, 1) : '?',
      seed: seed,
      size: size,
      showOnline: false,
      avatarPreset: preset,
      avatarObjectKey: objectKey,
      avatarService: _service,
      borderRadius: size * 0.18,
    );
  }

  Widget _tappableAvatarForMessage(NativeChatMessage m, {required bool mine}) {
    final avatar = _avatarForMessage(m, mine: mine);
    final onOpen = widget.onOpenUser;
    if (onOpen == null && (mine || _messageMultiSelectMode)) return avatar;

    final conv = _conversation;
    final userId = mine
        ? widget.session.userId
        : (m.senderUserId > 0
              ? m.senderUserId
              : (conv?.peerUserId ?? widget.peerUserIdHint ?? 0));
    if (userId <= 0) return avatar;

    final name = mine
        ? (widget.session.displayName?.trim().isNotEmpty == true
              ? widget.session.displayName!.trim()
              : '我')
        : (m.senderName.isNotEmpty ? m.senderName : (conv?.displayTitle ?? ''));
    final canAt =
        !mine &&
        !_isPrivate &&
        !_messageMultiSelectMode &&
        _conversation?.dissolved != true &&
        name.trim().isNotEmpty;
    return GestureDetector(
      onTap: onOpen == null ? null : () => onOpen(userId, name),
      // 只响应对方头像：私聊插入姓名，群聊插入 @姓名；保留点击头像打开资料。
      onLongPress: canAt && !isDesktopCommOnly
          ? () => unawaited(_insertAvatarTarget(name, userId: userId))
          : null,
      onSecondaryTapDown: canAt && isDesktopCommOnly
          ? (details) => unawaited(
              _onAvatarContextMenu(
                details.globalPosition,
                name: name,
                userId: userId,
              ),
            )
          : null,
      behavior: HitTestBehavior.opaque,
      child: avatar,
    );
  }

  Future<void> _onAvatarContextMenu(
    Offset global, {
    required String name,
    required int userId,
  }) async {
    if (!mounted || _isPrivate || _messageMultiSelectMode) return;
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final atLabel = '@${name.trim()}';
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(global.dx, global.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem<String>(value: 'at', child: Text(atLabel)),
        if (widget.onOpenUser != null)
          const PopupMenuItem<String>(value: 'profile', child: Text('查看资料')),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'at') {
      await _insertAvatarTarget(name, userId: userId);
      return;
    }
    if (action == 'profile') {
      widget.onOpenUser?.call(userId, name);
    }
  }

  Future<void> _insertAvatarTarget(String rawName, {int userId = 0}) async {
    if (_messageMultiSelectMode || _conversation?.dissolved == true) return;
    var name = rawName.trim();
    if (!_isPrivate && userId > 0) {
      for (final member in _groupMembers) {
        final memberId = (member['userId'] as num?)?.toInt() ?? 0;
        if (memberId != userId) continue;
        final canonical = (member['displayName'] ?? member['name'] ?? '')
            .toString()
            .trim();
        if (canonical.isNotEmpty) name = canonical;
        break;
      }
    }
    if (name.isEmpty) return;
    final current = _inputController.text.trimRight();
    final prefix = current.isEmpty ? '' : '$current ';
    final value = '$prefix${_isPrivate ? name : '@$name'} ';
    _insertingAtMentions = !_isPrivate;
    _inputController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _insertingAtMentions = false;
    _closeEmojiPicker();
    if (!_voiceMode) {
      _inputFocusNode.requestFocus();
    } else if (mounted) {
      setState(() => _voiceMode = false);
      _inputFocusNode.requestFocus();
    }
  }

  bool _isSystemKind(String kind) {
    final k = kind.toUpperCase();
    return k == 'SYSTEM' ||
        k.startsWith('SYSTEM_') ||
        k == 'MESSAGE_RECALLED' ||
        k == 'RECALL';
  }

  Widget _wrapLighthouseImage(Map<String, dynamic>? payload, Widget child) {
    final metadata = payload?['lighthouseCard'];
    if (metadata is! Map || metadata['version'] != 1) return child;
    return ChatLighthouseLegacyImageCard(metadata: metadata, child: child);
  }

  Widget _buildMessageWidget(NativeChatMessage m, bool mine) {
    final kind = m.kind.toUpperCase();
    if (_isSystemKind(kind)) {
      return ChatSystemPill(text: m.bodyText.isEmpty ? '[系统消息]' : m.bodyText);
    }
    final reconciliation = m.payload?['reconciliationCard'];
    if (reconciliation is Map && reconciliation['version'] == 1) {
      return ChatReconciliationMessage(
        mine: mine,
        session: widget.session,
        data: Map<String, dynamic>.from(reconciliation),
      );
    }
    final forward = _forwardBundleFromPayload(m.payload);
    if (forward != null) {
      return _buildForwardRecordCard(forward, mine: mine);
    }
    final weekly = WeeklySummaryShare.fromPayload(m.payload);
    if (weekly != null) {
      return GestureDetector(
        onTap: () => unawaited(
          showWeeklySummaryDetailSheet(
            context: context,
            session: widget.session,
            data: weekly,
          ),
        ),
        onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
            ? (details) =>
                  _onMessageActions(m, mine, anchor: details.globalPosition)
            : null,
        onLongPress: _messageMultiSelectMode
            ? null
            : () => _onMessageActions(m, mine),
        child: Align(
          alignment: Alignment.centerLeft,
          child: WeeklySummaryPoster(data: weekly),
        ),
      );
    }
    final meetingShare = MeetingMinutesChatShare.fromPayload(m.payload);
    if (meetingShare != null) {
      return ChatMeetingMinutesCard(
        title: meetingShare.title,
        onTap: () => unawaited(_openMeetingMinutesShare(meetingShare)),
        onLongPress: _messageMultiSelectMode
            ? null
            : () => _onMessageActions(m, mine),
        onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
            ? (details) =>
                  _onMessageActions(m, mine, anchor: details.globalPosition)
            : null,
      );
    }
    final dailyReportShare = QianjiDailyReportShareCard.payloadData(m.payload);
    if (dailyReportShare != null) {
      return QianjiDailyReportShareCard(
        session: widget.session,
        payload: dailyReportShare,
        onTap: () => _openDailyReportPersonShare(m.payload),
      );
    }
    final duneShare = DuneShare.parse(m.payload);
    if (duneShare != null) {
      return DuneChatCard(share: duneShare, service: _service);
    }
    final workProfileShare = WorkProfileChatShare.fromPayload(m.payload);
    if (workProfileShare != null) {
      return WorkProfileChatShareCard(
        session: widget.session,
        share: workProfileShare,
      );
    }
    final payrollReportShare = PayrollReportShareCardData.fromPayload(
      m.payload,
    );
    if (payrollReportShare != null) {
      return PayrollReportShareCard(
        data: payrollReportShare,
        onTap: () => _openPayrollReportShare(m.payload),
      );
    }
    final groupReplyShare = QianjiGroupReplyShareCard.payloadData(m.payload);
    if (groupReplyShare != null) {
      return QianjiGroupReplyShareCard(
        session: widget.session,
        payload: groupReplyShare,
        onTap: () => _openGroupReplyPersonShare(m.payload),
      );
    }
    final taskShareBundle = TaskChatShareBundle.fromPayload(m.payload);
    if (taskShareBundle != null) {
      return TaskChatShareBundleCard(
        bundle: taskShareBundle,
        onTap: () => _openTaskShareBundle(taskShareBundle),
      );
    }
    final taskShare = TaskChatShare.fromPayload(m.payload);
    if (taskShare != null) {
      return TaskChatShareCard(
        share: taskShare,
        onTap: () => _openTaskShare(taskShare),
      );
    }
    final approvalShare = ApprovalChatShare.fromPayload(m.payload);
    if (approvalShare != null) {
      if (approvalShare.isProposalIntake) {
        return ProposalIntakeShareCard(
          session: widget.session,
          share: approvalShare,
          onTap: () => _openApprovalShare(approvalShare, messageId: m.id),
          onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
              ? (details) =>
                    _onMessageActions(m, mine, anchor: details.globalPosition)
              : null,
        );
      }
      return ChatApprovalCard(
        title: approvalShare.title,
        statusLabel: approvalShare.isProposalIntake ||
                approvalShare.isFundingProposal
            ? ''
            : _approvalStatusLabel(approvalShare.status),
        subtitle: approvalShare.isFundingProposal
            ? approvalShare.fundingCardLine
            : approvalShare.isProposalIntake
            ? approvalShare.proposalCardLine
            : approvalShare.businessType.toUpperCase() == 'PROPOSAL'
            ? '销售提案'
            : '审批单据',
        brandLabel: approvalShare.isFundingProposal
            ? '资金提案'
            : approvalShare.isProposalIntake
            ? approvalShare.proposalBrandLabel
            : '沙丘审批',
        subtitleMaxLines:
            approvalShare.isProposalIntake || approvalShare.isFundingProposal
            ? 2
            : 1,
        onTap: () => _openApprovalShare(approvalShare, messageId: m.id),
        onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
            ? (details) =>
                  _onMessageActions(m, mine, anchor: details.globalPosition)
            : null,
      );
    }
    final kbDoc = KbChatDocShare.fromPayload(m.payload);
    if (kbDoc != null && kind == 'TEXT') {
      // 旧版仅发卡片未带附件：尽量走文件详情；失败再提示。
      return ChatKbDocCard(
        title: kbDoc.title,
        typeLabel: kbDoc.typeLabel,
        sizeLabel: kbDoc.sizeLabel,
        onTap: () => unawaited(_openKbDocShare(kbDoc)),
        onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
            ? (details) =>
                  _onMessageActions(m, mine, anchor: details.globalPosition)
            : null,
      );
    }
    final officeDoc = OfficeDocChatShare.fromPayload(m.payload);
    if (officeDoc != null && kind == 'TEXT') {
      return _wrapQuotedContent(
        m,
        mine,
        ChatOfficeDocCard(
          share: officeDoc,
          onTap: () => unawaited(_openOfficeDocShare(officeDoc)),
          onLongPressStart: _messageMultiSelectMode
              ? null
              : (details) =>
                    _onMessageActions(m, mine, anchor: details.globalPosition),
          onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
              ? (details) =>
                    _onMessageActions(m, mine, anchor: details.globalPosition)
              : null,
        ),
      );
    }
    final quote = ChatMessageQuote.fromPayload(m.payload);
    final onQuoteTap = quote.isEmpty
        ? null
        : () => _jumpToQuotedMessage(quote.messageId, quote: quote);
    final lighthouseCard = LighthouseSharedCardData.fromPayload(m.payload);
    if (lighthouseCard != null) {
      return _wrapQuotedContent(
        m,
        mine,
        GestureDetector(
          onLongPressStart: _messageMultiSelectMode
              ? null
              : (details) =>
                    _onMessageActions(m, mine, anchor: details.globalPosition),
          onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
              ? (details) =>
                    _onMessageActions(m, mine, anchor: details.globalPosition)
              : null,
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: ChatLighthouseCard(
              session: widget.session,
              data: lighthouseCard,
            ),
          ),
        ),
      );
    }
    if (kind == 'IMAGE') {
      final imageName = ConversationService.mediaFileName(
        m.payload,
        fallback: 'image-${m.id}.jpg',
      );
      return _wrapQuotedContent(
        m,
        mine,
        _wrapDesktopFileDrag(
          payload: m.payload,
          fileName: imageName,
          child: _wrapLighthouseImage(
            m.payload,
            ChatAuthImageBubble(
              service: _service,
              payload: m.payload,
              mine: mine,
              conversationId: _chatConversationId,
              onTap: () => unawaited(_openChatImageGallery(m)),
              onLongPressStart: _messageMultiSelectMode
                  ? null
                  : (details) => unawaited(
                      _onMessageActions(
                        m,
                        mine,
                        anchor: details.globalPosition,
                      ),
                    ),
            ),
          ),
        ),
      );
    }
    if (kind == 'VIDEO') {
      final videoName = ConversationService.mediaFileName(
        m.payload,
        fallback: 'video-${m.id}.mp4',
      );
      return _wrapQuotedContent(
        m,
        mine,
        _wrapDesktopFileDrag(
          payload: m.payload,
          fileName: videoName,
          enabled: _downloadProgressFor(m.payload) == null,
          child: ChatAuthVideoBubble(
            service: _service,
            payload: m.payload,
            mine: mine,
            downloadProgress: _downloadProgressFor(m.payload),
            onCancelDownload: _downloadCancelFor(m.payload),
            onTap: () => unawaited(_openChatVideo(m.payload)),
          ),
        ),
      );
    }
    if (kind == 'FILE') {
      final fileName = ConversationService.mediaFileName(
        m.payload,
        fallback: m.bodyText.isEmpty
            ? '文件'
            : m.bodyText.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), ''),
      );
      final kbDoc = KbChatDocShare.fromPayload(m.payload);
      if (kbDoc != null) {
        return _wrapQuotedContent(
          m,
          mine,
          _wrapDesktopFileDrag(
            payload: m.payload,
            fileName: fileName,
            child: ChatKbDocCard(
              title: kbDoc.title.isNotEmpty ? kbDoc.title : fileName,
              typeLabel: kbDoc.typeLabel,
              sizeLabel: kbDoc.sizeLabel.isNotEmpty
                  ? kbDoc.sizeLabel
                  : _fileSizeHint(m.payload) ?? '',
              onTap: () =>
                  unawaited(_openKbFileAttachment(m.payload, fileName)),
              onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
                  ? (details) => _onMessageActions(
                      m,
                      mine,
                      anchor: details.globalPosition,
                    )
                  : null,
            ),
          ),
        );
      }
      // meetingMinutes already handled above for any kind.
      return _wrapQuotedContent(
        m,
        mine,
        _wrapDesktopFileDrag(
          payload: m.payload,
          fileName: fileName,
          enabled: _downloadProgressFor(m.payload) == null,
          child: ChatFileAttach(
            fileName: fileName,
            mine: mine,
            fileSizeBytes: (m.payload?['size'] as num?)?.toInt(),
            downloaded: _isFileDownloaded(m.payload, fileName),
            downloadProgress: _downloadProgressFor(m.payload),
            onCancelDownload: _downloadCancelFor(m.payload),
            onTap: () => _openFileAttachment(m.payload, fileName),
            onSecondaryTapDown: isDesktopCommOnly && !_messageMultiSelectMode
                ? (details) =>
                      _onMessageActions(m, mine, anchor: details.globalPosition)
                : null,
          ),
        ),
      );
    }
    if (kind == 'AUDIO') {
      final sec = (m.payload?['durationSec'] as num?)?.toInt() ?? 0;
      final source = _mediaSource(m.payload);
      return _wrapQuotedContent(
        m,
        mine,
        ChatVoiceBubble(
          playKey: 'msg-${m.id}',
          durationSec: sec,
          mine: mine,
          asrKey: _voiceAsrKey(messageId: m.id, payload: m.payload),
          resolveUrl: () => _resolveMediaUrl(source),
          onPlayError: (message) => _showToast(message, error: true),
        ),
      );
    }
    if(isHrPerformancePayload(m.payload)){
      return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:HrPerformanceChatCard(payload:m.payload!,session:widget.session));
    }
    if (isTurtleImCardPayload(m.payload)) {
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: TurtleImShareCard(
          markdown: m.bodyText,
          payload: m.payload,
          mine: mine,
        ),
      );
    }
    if (isForwardedDunesWeeklyReport(m.payload) ||
        isDualTreeWeeklyReportPayload(m.payload)) {
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: DunesWeeklyReportShareTile(
          markdown: m.bodyText,
          payload: m.payload,
          onOpenDetail: (
            ctx, {
            int? taskId,
            int? proposalId,
            String proposalKind = '',
          }) => openDunesWeeklyReportLinkedDetail(
            ctx,
            session: widget.session,
            taskId: taskId,
            proposalId: proposalId,
            proposalKind: proposalKind,
          ),
          onForward: () => _forwardMessage(m),
        ),
      );
    }
    if (_isRobotMarkdownPayload(m.payload)) {
      // 工作台转发的月度绩效汇总：渲染成汇总卡，不再把六列表格硬塞进气泡。
      final kpiSummary = KpiScoreSummaryData.fromMessage(m.payload, m.bodyText);
      final wide = isWideChatLayout(context);
      final screenW = MediaQuery.sizeOf(context).width;
      return LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          final double maxW;
          if (wide) {
            final preferredMax = (screenW * 0.55).clamp(420.0, 640.0);
            maxW = available.isFinite && available > 0
                ? (available < preferredMax ? available : preferredMax)
                : preferredMax;
          } else if (shouldExpandChatBubbles) {
            maxW = chatBubbleMaxWidth(
              available.isFinite && available > 0 ? available : 280,
            );
          } else {
            final preferredMax = (screenW - 72).clamp(260.0, 420.0);
            maxW = available.isFinite && available > 0
                ? (available < preferredMax ? available : preferredMax)
                : preferredMax;
          }
          if (kpiSummary != null) {
            return Align(
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: SizedBox(
                width: maxW.clamp(0.0, 400.0),
                child: RepaintBoundary(child: _kpiSummaryCard(kpiSummary)),
              ),
            );
          }
          return Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              // 宽度随内容收缩，只限制最大宽度：短回复不再撑成一整条长气泡。
              constraints: BoxConstraints(maxWidth: maxW),
              clipBehavior: Clip.hardEdge,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                color: mine
                    ? DunesColors.resolve(
                        context,
                        DunesColors.accentSoft,
                        role: DunesColorRole.surface,
                      )
                    : DunesColors.resolve(
                        context,
                        DunesColors.bgApp,
                        role: DunesColorRole.surface,
                      ),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(mine ? 12 : 4),
                  topRight: Radius.circular(mine ? 4 : 12),
                  bottomLeft: const Radius.circular(12),
                  bottomRight: const Radius.circular(12),
                ),
              ),
              child: RepaintBoundary(
                child: _robotMarkdownSelectable(
                  m,
                  mine,
                  RobotMarkdown(
                    markdown: m.bodyText,
                    selectable: false,
                    fitToContent: true,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    return ChatTextBubble(
      text: m.bodyText.isEmpty ? '[${m.kind}]' : m.bodyText,
      mine: mine,
      compactDesktop: isDesktopCommOnly,
      quote: quote.isEmpty ? null : quote,
      onQuoteTap: onQuoteTap,
      onUrlTap: _openChatUrl,
      // 与文件消息同一套深色宫格菜单（PC 右键 / APP 长按）。
      onActionsMenu: (anchor, selectedText) {
        unawaited(
          _onMessageActions(
            m,
            mine,
            anchor: anchor,
            selectedText: selectedText,
          ),
        );
      },
      onTextMenuAction: (action) {
        unawaited(_runMessageQuickAction(action, m));
      },
      showFavorite: m.id > 0,
      showPin: m.id > 0,
      isPinned: _isMessagePinned(m.id),
      showMulti: _canSelectMessageForMulti(m),
      showRecall: mine && m.id > 0 && _canRecallMessage(m),
      enableSelection: !_messageMultiSelectMode,
      selectAllOnLongPress: true,
      preferPartialTextCopy: !isDesktopCommOnly,
    );
  }

  _ForwardBundle? _forwardBundleFromPayload(Map<String, dynamic>? payload) {
    if (payload == null) return null;
    final raw = payload['forward'];
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final itemsRaw = map['items'];
    if (itemsRaw is! List) return null;
    final entries = itemsRaw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .map(
          (e) => _ForwardEntry(
            senderName: (e['senderName'] ?? '').toString().trim(),
            timeLabel: (e['timeLabel'] ?? '').toString().trim(),
            text: (e['text'] ?? '').toString().trim(),
            kind: (e['kind'] ?? 'TEXT').toString().trim().toUpperCase(),
            payload: e['payload'] is Map
                ? Map<String, dynamic>.from(e['payload'] as Map)
                : null,
            avatarPreset: (e['avatarPreset'] ?? '').toString().trim().isEmpty
                ? null
                : (e['avatarPreset'] ?? '').toString().trim(),
            avatarObjectKey:
                (e['avatarObjectKey'] ?? '').toString().trim().isEmpty
                ? null
                : (e['avatarObjectKey'] ?? '').toString().trim(),
          ),
        )
        .where((e) {
          if (e.text.isNotEmpty) return true;
          final k = e.kind.toUpperCase();
          if (k == 'IMAGE' || k == 'FILE' || k == 'AUDIO' || k == 'VIDEO') {
            return e.payload != null;
          }
          return e.payload?['forward'] is Map ||
              e.payload?[DuneShare.key] is Map ||
              e.payload?['workProfileShareCard'] is Map;
        })
        .toList(growable: false);
    if (entries.isEmpty) return null;
    final title = (map['title'] ?? '').toString().trim();
    return _ForwardBundle(
      title: title.isEmpty ? '聊天记录' : title,
      entries: entries,
    );
  }

  Widget _buildForwardEntryContent(_ForwardEntry e, {required bool mine}) {
    final duneShare = DuneShare.parse(e.payload);
    if (duneShare != null) {
      return DuneChatCard(share: duneShare, service: _service);
    }
    final workProfileShare = WorkProfileChatShare.fromPayload(e.payload);
    if (workProfileShare != null) {
      return WorkProfileChatShareCard(
        session: widget.session,
        share: workProfileShare,
      );
    }
    final payrollReportShare = PayrollReportShareCardData.fromPayload(
      e.payload,
    );
    if (payrollReportShare != null) {
      return PayrollReportShareCard(
        data: payrollReportShare,
        onTap: () => _openPayrollReportShare(e.payload),
      );
    }
    final dailyReportShare = QianjiDailyReportShareCard.payloadData(e.payload);
    if (dailyReportShare != null) {
      return QianjiDailyReportShareCard(
        session: widget.session,
        payload: dailyReportShare,
        onTap: () => _openDailyReportPersonShare(e.payload),
      );
    }
    final groupReplyShare = QianjiGroupReplyShareCard.payloadData(e.payload);
    if (groupReplyShare != null) {
      return QianjiGroupReplyShareCard(
        session: widget.session,
        payload: groupReplyShare,
        onTap: () => _openGroupReplyPersonShare(e.payload),
      );
    }
    final taskShareBundle = TaskChatShareBundle.fromPayload(e.payload);
    if (taskShareBundle != null) {
      return TaskChatShareBundleCard(
        bundle: taskShareBundle,
        onTap: () => _openTaskShareBundle(taskShareBundle),
      );
    }
    final taskShare = TaskChatShare.fromPayload(e.payload);
    if (taskShare != null) {
      return TaskChatShareCard(
        share: taskShare,
        onTap: () => _openTaskShare(taskShare),
      );
    }
    final lighthouseCard = LighthouseSharedCardData.fromPayload(e.payload);
    if (lighthouseCard != null) {
      return ChatLighthouseCard(session: widget.session, data: lighthouseCard);
    }
    final nested = _forwardBundleFromPayload(e.payload);
    if (nested != null) {
      return _buildForwardRecordCard(nested, mine: false);
    }
    final kind = e.kind.toUpperCase();
    if (kind == 'IMAGE') {
      final imageName = ConversationService.mediaFileName(
        e.payload,
        fallback: 'image.jpg',
      );
      return _wrapDesktopFileDrag(
        payload: e.payload,
        fileName: imageName,
        child: ChatAuthImageBubble(
          service: _service,
          payload: e.payload,
          mine: mine,
          conversationId: _chatConversationId,
        ),
      );
    }
    if (kind == 'VIDEO') {
      final videoName = ConversationService.mediaFileName(
        e.payload,
        fallback: 'video.mp4',
      );
      return _wrapDesktopFileDrag(
        payload: e.payload,
        fileName: videoName,
        enabled: _downloadProgressFor(e.payload) == null,
        child: ChatAuthVideoBubble(
          service: _service,
          payload: e.payload,
          mine: mine,
          onTap: () => unawaited(_openChatVideo(e.payload)),
        ),
      );
    }
    if (kind == 'FILE') {
      final fileName = ConversationService.mediaFileName(
        e.payload,
        fallback:
            e.text.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), '').trim().isEmpty
            ? '文件'
            : e.text.replaceAll(RegExp(r'^\[[^\]]+\]\s*'), ''),
      );
      return _wrapDesktopFileDrag(
        payload: e.payload,
        fileName: fileName,
        enabled: _downloadProgressFor(e.payload) == null,
        child: ChatFileAttach(
          fileName: fileName,
          mine: mine,
          fileSizeBytes: (e.payload?['size'] as num?)?.toInt(),
          downloadProgress: _downloadProgressFor(e.payload),
          onCancelDownload: _downloadCancelFor(e.payload),
          onTap: () => _openFileAttachment(e.payload, fileName),
        ),
      );
    }
    if (kind == 'AUDIO') {
      final sec = (e.payload?['durationSec'] as num?)?.toInt() ?? 0;
      final source = _mediaSource(e.payload);
      final asrKey = _voiceAsrKey(messageId: 0, payload: e.payload);
      return ChatVoiceBubble(
        playKey: 'forward-${e.senderName}-$sec-${source.hashCode}',
        durationSec: sec,
        mine: mine,
        asrKey: asrKey,
        resolveUrl: () => _resolveMediaUrl(source),
        onPlayError: (message) => _showToast(message, error: true),
      );
    }
    if(isHrPerformancePayload(e.payload)){return HrPerformanceChatCard(payload:e.payload!,session:widget.session);}
    if (isForwardedDunesWeeklyReport(e.payload) ||
        isDualTreeWeeklyReportPayload(e.payload)) {
      return DunesWeeklyReportShareTile(
        markdown: e.text,
        payload: e.payload,
        onOpenDetail: (
          ctx, {
          int? taskId,
          int? proposalId,
          String proposalKind = '',
        }) => openDunesWeeklyReportLinkedDetail(
          ctx,
          session: widget.session,
          taskId: taskId,
          proposalId: proposalId,
          proposalKind: proposalKind,
        ),
      );
    }
    if (_isRobotMarkdownPayload(e.payload)) {
      final kpiSummary = KpiScoreSummaryData.fromMessage(e.payload, e.text);
      if (kpiSummary != null) {
        return RepaintBoundary(child: _kpiSummaryCard(kpiSummary));
      }
      return RepaintBoundary(
        child: RobotMarkdown(markdown: e.text, selectable: true),
      );
    }
    return SelectableText(
      e.text.isEmpty ? '[消息]' : e.text,
      style: DunesTypography.sans(
        fontSize: 14,
        color: DunesColors.resolve(context, DunesColors.text),
        height: 1.5,
        context: context,
      ),
    );
  }

  Widget _buildForwardRecordCard(_ForwardBundle bundle, {required bool mine}) {
    final taskBundle = _taskBundleFromForward(bundle);
    if (taskBundle != null) {
      return TaskChatShareBundleCard(
        bundle: taskBundle,
        onTap: () => _openTaskShareBundle(taskBundle),
      );
    }
    final preview = bundle.entries.take(2).toList(growable: false);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => unawaited(_showForwardBundleDetail(bundle)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Container(
              constraints: BoxConstraints(
                maxWidth: chatBubbleMaxWidth(constraints.maxWidth),
              ),
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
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
                children: [
                  Text(
                    bundle.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text),
                      context: context,
                    ),
                  ),
                  const SizedBox(height: 5),
                  ...preview.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${e.senderName.isEmpty ? '用户' : e.senderName}: ${e.text}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Divider(
                    height: 1,
                    color: DunesColors.resolve(
                      context,
                      Color(0xFFEFEFEF),
                      role: DunesColorRole.border,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '聊天记录',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  TaskChatShareBundle? _taskBundleFromForward(_ForwardBundle bundle) {
    if (bundle.entries.length < 2) return null;
    final shares = bundle.entries
        .map((entry) => TaskChatShare.fromPayload(entry.payload))
        .whereType<TaskChatShare>()
        .toList(growable: false);
    if (shares.length != bundle.entries.length ||
        shares.any((share) => !share.isMain)) {
      return null;
    }
    final ownerName = shares.first.ownerName.trim();
    if (shares.any((share) => share.ownerName.trim() != ownerName)) return null;
    return TaskChatShareBundle(
      ownerName: ownerName,
      sharedAt: shares.first.sharedAt,
      shares: shares,
    );
  }

  Future<void> _showForwardBundleDetail(_ForwardBundle bundle) async {
    final searchController = TextEditingController();
    var keyword = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.92,
          ),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              DunesColors.bgPage,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: StatefulBuilder(
              builder: (context, setModalState) {
                final query = keyword.trim().toLowerCase();
                final entries = query.isEmpty
                    ? bundle.entries
                    : bundle.entries
                          .where(
                            (e) =>
                                e.senderName.toLowerCase().contains(query) ||
                                e.text.toLowerCase().contains(query),
                          )
                          .toList(growable: false);
                return Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          DunesColors.border,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
                      child: Row(
                        children: [
                          Material(
                            color: DunesColors.resolve(
                              context,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            shape: CircleBorder(
                              side: BorderSide(
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.borderSoft,
                                  role: DunesColorRole.border,
                                ),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.of(context).pop(),
                              child: SizedBox(
                                width: 34,
                                height: 34,
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  bundle.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: DunesTypography.sans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text,
                                    ),
                                    context: context,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '共 ${bundle.entries.length} 条记录',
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
                            ),
                          ),
                          Tooltip(
                            message: '复制全部',
                            child: Material(
                              color: DunesColors.resolve(
                                context,
                                Colors.white,
                                role: DunesColorRole.surface,
                              ),
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.borderSoft,
                                    role: DunesColorRole.border,
                                  ),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => unawaited(
                                  _copyMessageText(
                                    _forwardBundleCopyText(bundle),
                                  ),
                                ),
                                child: SizedBox(
                                  width: 34,
                                  height: 34,
                                  child: Icon(
                                    Icons.copy_rounded,
                                    size: 16,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                      child: TextField(
                        controller: searchController,
                        onChanged: (value) =>
                            setModalState(() => keyword = value),
                        style: DunesTypography.sans(
                          fontSize: 14,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                        cursorColor: DunesColors.resolve(
                          context,
                          DunesColors.accent,
                        ),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: '搜索聊天记录',
                          hintStyle: DunesTypography.sans(
                            fontSize: 14,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                            context: context,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 42,
                            minHeight: 38,
                          ),
                          suffixIcon: keyword.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    searchController.clear();
                                    setModalState(() => keyword = '');
                                  },
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.cancel_rounded,
                                    size: 18,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    ),
                                  ),
                                ),
                          suffixIconConstraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                          filled: true,
                          fillColor: DunesColors.resolve(
                            context,
                            Colors.white,
                            role: DunesColorRole.surface,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: DunesColors.resolve(
                                context,
                                DunesColors.borderSoft,
                                role: DunesColorRole.border,
                              ),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: DunesColors.resolve(
                                context,
                                DunesColors.borderSoft,
                                role: DunesColorRole.border,
                              ),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: DunesColors.resolve(
                                context,
                                DunesColors.accentLine,
                                role: DunesColorRole.border,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: entries.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.manage_search_rounded,
                                    size: 40,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    ).withValues(alpha: 0.6),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '未找到相关记录',
                                    style: DunesTypography.sans(
                                      fontSize: 13,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                      context: context,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(14, 2, 14, 18),
                              itemCount: entries.length,
                              itemBuilder: (context, index) =>
                                  _forwardDetailEntryRow(entries[index]),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    ).whenComplete(searchController.dispose);
  }

  Widget _forwardDetailEntryRow(_ForwardEntry e) {
    final name = e.senderName.trim().isEmpty ? '用户' : e.senderName.trim();
    final kind = e.kind.toUpperCase();
    final bareContent =
        kind == 'IMAGE' ||
        kind == 'VIDEO' ||
        kind == 'FILE' ||
        kind == 'AUDIO' ||
        _forwardBundleFromPayload(e.payload) != null;
    final content = _buildForwardEntryContent(e, mine: false);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ImUserAvatar(
            initial: name.substring(0, 1),
            seed: e.senderName.hashCode & 0x7fffffff,
            size: 36,
            avatarPreset: e.avatarPreset,
            avatarObjectKey: e.avatarObjectKey,
            avatarService: _service,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                    if (e.timeLabel.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        e.timeLabel,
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
                const SizedBox(height: 5),
                Align(
                  alignment: Alignment.centerLeft,
                  child: bareContent
                      ? content
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: DunesColors.resolve(
                              context,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(4),
                              topRight: Radius.circular(14),
                              bottomLeft: Radius.circular(14),
                              bottomRight: Radius.circular(14),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: DunesColors.text.withValues(alpha: 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: content,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _scrollBottom({
    bool animated = false,
    bool force = false,
    bool gentle = false,
  }) {
    // 历史定位期间禁止贴底；force 只留给用户点「回到最新」（那时已清掉 locatedMode）。
    if (_locatedMode && !_forceLatestMode) return;
    if (_historyViewportFrozen) return;
    final gen = ++_scrollBottomGen;

    void doScroll() {
      if (!mounted || gen != _scrollBottomGen) return;
      if (!_scrollController.hasClients) return;
      if (_locatedMode && !_forceLatestMode) return;
      // 只拦最小化冻结；用户点「回到最新」时仍在历史位置，不能用
      // `_isBrowsingHistory` 把主动贴底挡掉。
      if (_historyViewportFrozen) return;
      // reverse 列表：0 = 最新消息端（靠近输入框）
      const target = 0.0;
      if (animated) {
        unawaited(
          _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _scrollController.jumpTo(target);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => doScroll());

    if (!gentle) {
      for (final ms in const <int>[50, 150, 350]) {
        Future<void>.delayed(Duration(milliseconds: ms), doScroll);
      }
    }
  }

  String? _memberAvatarPreset(Map<String, dynamic> member) {
    final value = (member['avatarPreset'] ?? '').toString().trim();
    return value.isEmpty ? null : value;
  }

  String? _memberAvatarObjectKey(Map<String, dynamic> member) {
    final value = (member['avatarObjectKey'] ?? '').toString().trim();
    return value.isEmpty ? null : value;
  }

  Future<void> _insertAtMentions(List<String> names) async {
    final picked = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .toList(growable: false);
    if (picked.isEmpty) return;
    final text = _inputController.text;
    final partial = RegExp(r'^(.*)@[^@\s]*$').firstMatch(text);
    final prefix = partial != null
        ? partial.group(1)!
        : '$text${text.isNotEmpty && !RegExp(r'\s$').hasMatch(text) ? ' ' : ''}';
    final tail = '${picked.map((n) => '@$n').join(' ')} ';
    _insertingAtMentions = true;
    _inputController.text = '$prefix$tail';
    _inputController.selection = TextSelection.collapsed(
      offset: _inputController.text.length,
    );
    _insertingAtMentions = false;
    _closeEmojiPicker();
  }

  String? _partialAtFilter(String text) {
    return RegExp(r'@([^@\s]*)$').firstMatch(text)?.group(1);
  }

  void _syncInputAtFilter(String filter) {
    if (_syncingAtFilter) return;
    final partial = RegExp(r'^(.*)@[^@\s]*$').firstMatch(_inputController.text);
    if (partial == null) return;
    _syncingAtFilter = true;
    final newText = '${partial.group(1)}@$filter';
    _inputController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
    _syncingAtFilter = false;
  }

  void _onComposeInputChanged() {
    final text = _inputController.text;
    final previousText = _lastComposeText;
    _lastComposeText = text;
    if (!_restoringComposeDraft) {
      _persistComposeDraft();
    }
    final composingNow = _inputController.value.composing;
    final imeActive = composingNow.isValid && !composingNow.isCollapsed;
    if (!imeActive &&
        isWideChatLayout(context) &&
        _conversation?.dissolved != true &&
        !_restoringComposeDraft) {
      if (text.startsWith('/') && !text.contains('\n')) {
        final nextQuery = text.substring(1);
        final needOpen = !_quickReplyOpen || !_quickReplyTriggeredBySlash;
        _quickReplyTriggeredBySlash = true;
        _quickReplyQuery = nextQuery;
        _quickReplyHighlightIndex = 0;
        if (needOpen) {
          _quickReplyOpen = true;
          _desktopQuickReplyPortal.show();
        }
        if (mounted) setState(() {});
        return;
      } else if (_quickReplyTriggeredBySlash && _quickReplyOpen) {
        _closeQuickReply();
      }
    }
    if (_syncingAtFilter ||
        _insertingAtMentions ||
        _isPrivate ||
        _conversation?.dissolved == true) {
      return;
    }
    // 拼音未上屏时不要弹 @ 面板，避免抢走 IME；上屏后仍按原文自动弹出。
    final composing = _inputController.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return;
    }
    final filter = _partialAtFilter(text);
    if (isWideChatLayout(context)) {
      if (filter == null) {
        _closeDesktopAtPopover();
      } else if (_desktopAtFilter != null) {
        _updateDesktopAtFilter(filter);
      } else if (!_restoringComposeDraft &&
          text.length > previousText.length) {
        _openDesktopAtPopover(filter);
      }
      return;
    }
    if (filter != null) {
      if (_atSheetOpen) {
        _syncingAtFilter = true;
        _atFilterNotifier?.value = filter;
        _syncingAtFilter = false;
      } else if (!_atSheetOpening && text.length > previousText.length) {
        // 仅在用户主动输入（文本变长）时唤出选择器；删除已选 @ 成员
        // 退回到 `@张三` 这类完整提及时不应再次弹出。
        unawaited(_openAtMentionPicker(filter: filter));
      }
    } else if (_atSheetOpen && mounted) {
      _closeAtMentionPicker();
    }
  }

  List<Map<String, dynamic>> _membersExceptSelf(
    List<Map<String, dynamic>> members,
  ) {
    return members
        .where(
          (m) => ((m['userId'] as num?)?.toInt() ?? 0) != widget.session.userId,
        )
        .toList(growable: false);
  }

  List<_DesktopAtCandidate> _desktopAtCandidates() {
    final filter = _desktopAtFilter;
    if (filter == null) return const <_DesktopAtCandidate>[];
    final q = filter.trim().toLowerCase();
    final out = <_DesktopAtCandidate>[];
    if (q.isEmpty || _AtMentionSheet._atAllLabel.contains(q)) {
      out.add(const _DesktopAtCandidate.all());
    }
    for (final m in _desktopAtMembers ?? const <Map<String, dynamic>>[]) {
      final name = (m['displayName'] ?? m['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final dept = (m['department'] ?? m['departmentName'] ?? '')
          .toString()
          .trim();
      final title = (m['title'] ?? m['roleLabel'] ?? m['role'] ?? '')
          .toString()
          .trim();
      if (q.isNotEmpty &&
          !name.toLowerCase().contains(q) &&
          !dept.toLowerCase().contains(q) &&
          !title.toLowerCase().contains(q)) {
        continue;
      }
      out.add(
        _DesktopAtCandidate(
          name: name,
          subtitle: [dept, title].where((s) => s.isNotEmpty).join(' · '),
          member: m,
        ),
      );
    }
    return out;
  }

  void _openDesktopAtPopover(String filter) {
    final conv = _conversation;
    if (conv == null || _isPrivate || conv.dissolved == true) return;
    _desktopAtFilter = filter;
    _desktopAtIndex = 0;
    if (_groupMembers.isNotEmpty) {
      _desktopAtMembers = _membersExceptSelf(_groupMembers);
    }
    _desktopAtRevision.value++;
    if (!_desktopAtPortal.isShowing) _desktopAtPortal.show();
    if (_desktopAtMembers != null) return;
    final seq = ++_desktopAtLoadSeq;
    unawaited(() async {
      try {
        final members = _membersExceptSelf(
          await _service.fetchConversationMembers(conv.id),
        );
        if (!mounted || seq != _desktopAtLoadSeq || _desktopAtFilter == null) {
          return;
        }
        if (_groupMembers.isEmpty) _groupMembers = members;
        _desktopAtMembers = members;
        _desktopAtRevision.value++;
      } catch (e) {
        if (!mounted || seq != _desktopAtLoadSeq) return;
        _closeDesktopAtPopover();
        _showToast('@ 成员加载失败：${friendlyErrorText(e)}');
      }
    }());
  }

  void _updateDesktopAtFilter(String filter) {
    if (_desktopAtFilter == filter) return;
    _desktopAtFilter = filter;
    _desktopAtIndex = 0;
    _desktopAtRevision.value++;
    if (_desktopAtScroll.hasClients) _desktopAtScroll.jumpTo(0);
  }

  void _closeDesktopAtPopover() {
    if (_desktopAtFilter == null) return;
    _desktopAtLoadSeq++;
    _desktopAtFilter = null;
    // 可能在 didUpdateWidget 等构建阶段被调用，portal 的显隐放到帧后。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_desktopAtFilter != null) return;
      if (_desktopAtPortal.isShowing) _desktopAtPortal.hide();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _selectDesktopAtCandidate(_DesktopAtCandidate candidate) {
    _closeDesktopAtPopover();
    unawaited(_insertAtMentions([candidate.name]));
    _inputFocusNode.requestFocus();
  }

  void _moveDesktopAtHighlight(int delta, int count) {
    if (count <= 0) return;
    final next = (_desktopAtIndex + delta) % count;
    _desktopAtIndex = next < 0 ? next + count : next;
    _desktopAtRevision.value++;
    if (!_desktopAtScroll.hasClients) return;
    final pos = _desktopAtScroll.position;
    final top = _desktopAtIndex * _DesktopAtMentionPopover.rowHeight;
    final bottom = top + _DesktopAtMentionPopover.rowHeight;
    if (top < pos.pixels) {
      _desktopAtScroll.jumpTo(top);
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _desktopAtScroll.jumpTo(
        (bottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
      );
    }
  }

  void _toggleQuickReply() {
    if (_quickReplyOpen) {
      _closeQuickReply();
      return;
    }
    final wide = isWideChatLayout(context);
    setState(() {
      _emojiOpen = false;
      _toolsOpen = false;
      _quickReplyOpen = true;
      _quickReplyTriggeredBySlash = false;
      _quickReplyQuery = '';
      _quickReplyHighlightIndex = 0;
    });
    if (wide) {
      _closeDesktopAtPopover();
      _desktopQuickReplyPortal.show();
    } else {
      FocusScope.of(context).unfocus();
    }
  }

  void _closeQuickReply() {
    if (!_quickReplyOpen && !_desktopQuickReplyPortal.isShowing) return;
    _quickReplyOpen = false;
    _quickReplyTriggeredBySlash = false;
    _quickReplyQuery = '';
    _quickReplyHighlightIndex = 0;
    if (_desktopQuickReplyPortal.isShowing) {
      _desktopQuickReplyPortal.hide();
    }
    if (mounted) setState(() {});
  }

  void _selectQuickReply(QuickReplyPhrase phrase) {
    final text = phrase.text;
    _closeQuickReply();
    _inputController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _inputFocusNode.requestFocus();
  }

  Widget _buildDesktopQuickReplyOverlay(BuildContext overlayContext) {
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _composerLayerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        offset: const Offset(16, -6),
        child: TextFieldTapRegion(
          child: !_quickReplyOpen
              ? const SizedBox.shrink()
              : QuickReplyPanel(
                  store: _quickReplyStore,
                  isDesktop: true,
                  category: _quickReplyCategory,
                  searchQuery: _quickReplyQuery,
                  highlightedIndex: _quickReplyHighlightIndex,
                  onCategoryChanged: (cat) => setState(() {
                    _quickReplyCategory = cat;
                    _quickReplyHighlightIndex = 0;
                  }),
                  onSearchChanged: (q) => setState(() {
                    _quickReplyQuery = q;
                    _quickReplyHighlightIndex = 0;
                  }),
                  onHighlightChanged: (i) {
                    if (i == _quickReplyHighlightIndex) return;
                    setState(() => _quickReplyHighlightIndex = i);
                  },
                  onSelect: _selectQuickReply,
                  onClose: _closeQuickReply,
                ),
        ),
      ),
    );
  }

  KeyEventResult _onComposerKeyIntercept(KeyEvent event) {
    if (_quickReplyOpen && isWideChatLayout(context)) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.escape) {
        _closeQuickReply();
        return KeyEventResult.handled;
      }
      final filtered = filterQuickReplies(
        _quickReplyStore.items,
        category: _quickReplyCategory,
        query: _quickReplyQuery,
      );
      if (filtered.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _quickReplyHighlightIndex =
                (_quickReplyHighlightIndex + 1) % filtered.length;
          });
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _quickReplyHighlightIndex =
                (_quickReplyHighlightIndex - 1 + filtered.length) %
                filtered.length;
          });
          return KeyEventResult.handled;
        }
        final confirm =
            key == LogicalKeyboardKey.tab ||
            ((key == LogicalKeyboardKey.enter ||
                    key == LogicalKeyboardKey.numpadEnter) &&
                !HardwareKeyboard.instance.isShiftPressed);
        if (confirm && event is KeyDownEvent) {
          final i = _quickReplyHighlightIndex.clamp(0, filtered.length - 1);
          _selectQuickReply(filtered[i]);
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }
    if (_desktopAtFilter == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _closeDesktopAtPopover();
      return KeyEventResult.handled;
    }
    final candidates = _desktopAtCandidates();
    // 没有可选项时 Enter 仍按原逻辑发送。
    if (candidates.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveDesktopAtHighlight(1, candidates.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveDesktopAtHighlight(-1, candidates.length);
      return KeyEventResult.handled;
    }
    final confirm =
        key == LogicalKeyboardKey.tab ||
        ((key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter) &&
            !HardwareKeyboard.instance.isShiftPressed);
    if (confirm && event is KeyDownEvent) {
      final i = _desktopAtIndex.clamp(0, candidates.length - 1);
      _selectDesktopAtCandidate(candidates[i]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildDesktopAtOverlay(BuildContext overlayContext) {
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _composerLayerLink,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        offset: const Offset(16, -6),
        // 点浮层不算点到输入框外，避免失焦收起。
        child: TextFieldTapRegion(
          child: ValueListenableBuilder<int>(
            valueListenable: _desktopAtRevision,
            builder: (context, _, _) {
              if (_desktopAtFilter == null) return const SizedBox.shrink();
              final candidates = _desktopAtCandidates();
              return _DesktopAtMentionPopover(
                candidates: candidates,
                loading: _desktopAtMembers == null,
                highlightedIndex: candidates.isEmpty
                    ? -1
                    : _desktopAtIndex.clamp(0, candidates.length - 1),
                scrollController: _desktopAtScroll,
                avatarService: _service,
                onHover: (i) {
                  if (i == _desktopAtIndex) return;
                  _desktopAtIndex = i;
                  _desktopAtRevision.value++;
                },
                onSelect: _selectDesktopAtCandidate,
              );
            },
          ),
        ),
      ),
    );
  }

  void _closeAtMentionPicker() {
    if (!_atSheetOpen) return;
    _atSheetOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
    });
  }

  Future<void> _pickAtMember() async {
    if (!_isPrivate && isWideChatLayout(context)) {
      final text = _inputController.text;
      if (_partialAtFilter(text) == null) {
        final needsSpace = text.isNotEmpty && !RegExp(r'\s$').hasMatch(text);
        final newText = '$text${needsSpace ? ' ' : ''}@';
        _inputController.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: newText.length),
        );
      }
      _inputFocusNode.requestFocus();
      final filter = _partialAtFilter(_inputController.text);
      if (filter != null && _desktopAtFilter == null) {
        _openDesktopAtPopover(filter);
      }
      return;
    }
    if (!_isPrivate) {
      final text = _inputController.text;
      if (_partialAtFilter(text) == null) {
        final needsSpace = text.isNotEmpty && !RegExp(r'\s$').hasMatch(text);
        final newText = '$text${needsSpace ? ' ' : ''}@';
        _inputController.text = newText;
        _inputController.selection = TextSelection.collapsed(
          offset: newText.length,
        );
      }
    }
    await _openAtMentionPicker(
      filter: _partialAtFilter(_inputController.text) ?? '',
      focusSearch: true,
    );
  }

  Future<void> _openAtMentionPicker({
    String filter = '',
    bool focusSearch = false,
  }) async {
    final conv = _conversation;
    if (conv == null || _isPrivate) return;
    if (_atSheetOpen || _atSheetOpening) {
      _atFilterNotifier?.value = filter;
      return;
    }
    _atSheetOpening = true;
    try {
      final members =
          (_groupMembers.isNotEmpty
                  ? _groupMembers
                  : await _service.fetchConversationMembers(conv.id))
              .where(
                (m) =>
                    ((m['userId'] as num?)?.toInt() ?? 0) !=
                    widget.session.userId,
              )
              .toList(growable: false);
      if (_groupMembers.isEmpty) _groupMembers = members;
      if (members.isEmpty) {
        _showToast('暂无可 @ 成员');
        return;
      }
      if (!mounted) return;
      _atFilterNotifier = ValueNotifier<String>(filter);
      _atSheetOpen = true;
      final names = await showModalBottomSheet<List<String>>(
        context: context,
        isScrollControlled: true,
        isDismissible: true,
        enableDrag: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => GestureDetector(
          onTap: () => Navigator.pop(sheetContext),
          behavior: HitTestBehavior.opaque,
          child: Stack(
            children: [
              Positioned.fill(
                child: Container(
                  color: DunesColors.resolve(
                    context,
                    Colors.black,
                    role: DunesColorRole.surface,
                  ).withValues(alpha: 0.35),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: GestureDetector(
                  onTap: () {},
                  child: _AtMentionSheet(
                    members: members,
                    showAtAll: true,
                    avatarService: _service,
                    initialFilter: filter,
                    filterListenable: _atFilterNotifier!,
                    focusSearch: focusSearch,
                    onFilterChanged: _syncInputAtFilter,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      _atSheetOpen = false;
      _atFilterNotifier?.dispose();
      _atFilterNotifier = null;
      if (names != null && names.isNotEmpty) {
        await _insertAtMentions(names);
      }
    } catch (e) {
      _showToast('@ 成员加载失败：${friendlyErrorText(e)}');
    } finally {
      _atSheetOpen = false;
      _atSheetOpening = false;
      _atFilterNotifier?.dispose();
      _atFilterNotifier = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_bootstrapped && _loading && _conversation == null) {
      return Scaffold(
        backgroundColor: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_error != null && !_bootstrapped && _conversation == null) {
      return Scaffold(
        backgroundColor: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                style: TextStyle(
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    final conv = _conversation;
    if (conv == null) {
      return Scaffold(
        backgroundColor: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final title = conv.displayTitle;
    final compactHeader = !isWideChatLayout(context);
    final locked = conv.dissolved;
    final memberLabel = conv.memberCount > 0 ? '${conv.memberCount} 人' : '';
    final subtitle = _isPrivate
        ? _privateHeaderSubtitle(conv)
        : conv.isReplySlaWorkgroup
        // 已读不回工作群：顶栏明示「工作群」。
        ? (conv.dissolved
              ? '已解散 · 工作群'
              : memberLabel.isEmpty
              ? '工作群'
              : '工作群 · $memberLabel')
        : memberLabel.isEmpty
        ? '群聊'
        : memberLabel;
    final listEntries = _buildListEntries();
    _scheduleUnreadVisibilityCheck();
    _scheduleReplySlaVisibilityCheck();
    final selecting = _messageMultiSelectMode;
    final scrollMetrics = _ChatScrollMetrics.fromScreenHeight(
      MediaQuery.sizeOf(context).height,
    );
    final listCacheExtent = scrollMetrics.cacheExtent;
    final inputHint = locked
        ? '群聊已解散，无法发送消息'
        : _isPrivate
        ? (title.isNotEmpty ? '给$title发消息…' : '输入消息…')
        : '输入消息 · @人时唤出选择器';

    final scaffold = Scaffold(
      // 由底部独立的 _ChatKeyboardSpacer 单点承接键盘高度变化，避免 Scaffold 与 SafeArea
      // 在键盘升降 30+ 帧里逐帧重建整棵聊天树以及安全区高度跳变。
      resizeToAvoidBottomInset: false,
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.imSurface,
        role: DunesColorRole.surface,
      ),
      body: SafeArea(
        bottom: false,
        child: DropTarget(
          // keep-alive 的 Offstage 会话仍会挂载 DropTarget；desktop_drop 是
          // 窗口级监听。TickerMode 关、或上面盖着提案 Dialog 时关掉，避免误收。
          enable:
              _supportsDesktopFileDrop &&
              !locked &&
              !selecting &&
              desktopDropLive(context),
          onDragEntered: (_) {
            if (!_fileDropHovering) setState(() => _fileDropHovering = true);
          },
          onDragUpdated: (_) {
            if (!_fileDropHovering) setState(() => _fileDropHovering = true);
          },
          onDragExited: (_) {
            if (_fileDropHovering) setState(() => _fileDropHovering = false);
          },
          onDragDone: (detail) {
            if (!desktopDropLive(context)) return;
            if (_fileDropHovering) setState(() => _fileDropHovering = false);
            unawaited(_onDesktopFilesDropped(detail));
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  Expanded(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) => _dismissChatKeyboard(),
                      child: Column(
                        children: [
                          if (selecting)
                            _buildMultiSelectHeader()
                          else
                            ChatConvHeader(
                              title: title,
                              subtitle: subtitle,
                              titleOnly: compactHeader,
                              titleDetail:
                                  compactHeader &&
                                      conv.isGroup &&
                                      memberLabel.isNotEmpty
                                  ? '（$memberLabel）'
                                  : null,
                              titleBadge:
                                  compactHeader && conv.isReplySlaWorkgroup
                                  ? const WorkgroupTag()
                                  : null,
                              onBack: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                widget.onBack();
                              },
                              showBackButton: widget.showBackButton,
                              showBottomBorder: isDesktopCommOnly,
                              onTapTitle: _isPrivate
                                  ? widget.onOpenProfile
                                  : widget.onOpenGroupInfo,
                              imStatus: _isPrivate && !conv.isSelfMemo
                                  ? conv.peerImStatus
                                  : null,
                              imStatusText: _isPrivate && !conv.isSelfMemo
                                  ? conv.peerImStatusText
                                  : null,
                              imStatusIcon: _isPrivate && !conv.isSelfMemo
                                  ? conv.peerImStatusIcon
                                  : null,
                              imStatusColor: _isPrivate && !conv.isSelfMemo
                                  ? conv.peerImStatusColor
                                  : null,
                              showOnlineDot:
                                  _isPrivate &&
                                  !(_conversation?.isSelfMemo ??
                                      widget.conversationHint?.isSelfMemo ??
                                      false) &&
                                  _peerOnline,
                              leadingAvatar: conv.isSelfMemo
                                  ? Container(
                                      width: 45,
                                      height: 45,
                                      decoration: BoxDecoration(
                                        color: DunesColors.resolve(
                                          context,
                                          const Color(0xFF7B5CD8),
                                          role: DunesColorRole.surface,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          45 * 0.18,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.folder_copy_outlined,
                                        color: DunesColors.resolve(
                                          context,
                                          Colors.white,
                                        ),
                                        size: 24,
                                      ),
                                    )
                                  : _isPrivate
                                  ? ImUserAvatar(
                                      initial: title.isNotEmpty
                                          ? title.substring(0, 1)
                                          : '?',
                                      seed: conv.peerUserId ?? conv.id,
                                      showOnline: false,
                                      avatarPreset: conv.peerAvatarPreset,
                                      avatarObjectKey: conv.peerAvatarObjectKey,
                                      avatarService: _service,
                                      size: 45,
                                      borderRadius: 45 * 0.18,
                                    )
                                  : null,
                              actions: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: TurtleAskButton(
                                    label: '问 Turtle',
                                    compact: true,
                                    tooltip: '带入本会话近期聊天记录交给 Turtle 总结、提炼待办或拟回复',
                                    onTap: () {
                                      final recent = _messages
                                          .where(
                                            (m) => m.bodyText.trim().isNotEmpty,
                                          )
                                          .toList();
                                      final tail = recent.length > 20
                                          ? recent.sublist(recent.length - 20)
                                          : recent;
                                      final buf = StringBuffer()
                                        ..writeln('【沙丘 IM 会话上下文】')
                                        ..writeln('会话名称：$title')
                                        ..writeln('会话 ID：${conv.id}')
                                        ..writeln(
                                          '类型：${conv.isGroup ? '群聊' : '单聊'}',
                                        );
                                      if (tail.isNotEmpty) {
                                        buf.writeln('最近 ${tail.length} 条消息：');
                                        for (final m in tail) {
                                          final meetingShare =
                                              MeetingMinutesChatShare.fromPayload(
                                                m.payload,
                                              );
                                          final text = m.bodyText
                                              .replaceAll('\n', ' ')
                                              .trim();
                                          final clipped = text.length > 140
                                              ? '${text.substring(0, 140)}…'
                                              : text;
                                          final suffix = meetingShare != null
                                              ? '（会议ID: ${meetingShare.meetingId}，可调 dunes_meeting_get_detail 读取纪要）'
                                              : '';
                                          buf.writeln(
                                            '- ${m.senderName}: $clipped$suffix',
                                          );
                                        }
                                      }
                                      buf.writeln(
                                        '\n请帮我：1）快速总结当前讨论要点与结论；2）提炼明确待办（如需建千机任务可调用 dunes_task_create_draft）；3）给出一版得体的回复建议（如需直接发送可调用 dunes_im_send_draft 发往会话 ${conv.id}）。',
                                      );
                                      TurtleBridge.instance.ask(
                                        context,
                                        TurtleContextRequest(
                                          source: 'im',
                                          objectKey:'chat:${conv.id}',title: 'IM 助手 · $title',
                                          prompt: buf.toString(),
                                          onFillBack: (reply) {
                                            if (!mounted) return;
                                            _inputController.value =
                                                TextEditingValue(
                                              text: reply,
                                              selection:
                                                  TextSelection.collapsed(
                                                offset: reply.length,
                                              ),
                                            );
                                          },
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                // 私聊：三点进资料（历史/免打扰/置顶在资料页）
                                if (_isPrivate && widget.onOpenProfile != null)
                                  IconButton(
                                    tooltip: '更多',
                                    onPressed: widget.onOpenProfile,
                                    icon: const Icon(Icons.more_vert, size: 20),
                                  ),
                                // 群聊：三点进群信息（历史/媒体在群资料页内，不占头部）
                                if (!_isPrivate &&
                                    widget.onOpenGroupInfo != null)
                                  IconButton(
                                    tooltip: '群信息',
                                    onPressed: widget.onOpenGroupInfo,
                                    icon: const Icon(Icons.more_vert, size: 20),
                                  ),
                              ],
                            ),
                          if (!selecting && !isDesktopCommOnly)
                            _buildScrollAwareHeaderDivider(),
                          if (!selecting &&
                              conv.isGroup &&
                              (_turtleEntryUnreadCount >= 15 ||
                                  conv.unreadCount >= 15) &&
                              widget.session.effectiveTurtleAccess &&
                              !widget.session.isExternalUser)
                            TurtleNudgeStrip(
                              message:
                                  '本群有 ${_turtleEntryUnreadCount >= conv.unreadCount ? _turtleEntryUnreadCount : conv.unreadCount} 条未读，帮你划重点？',
                              actionLabel: '总结未读',
                              onAction: () {
                                final unread=math.max(_turtleEntryUnreadCount,conv.unreadCount);
                                TurtleBridge.instance.ask(
                                  context,
                                  TurtleContextRequest(
                                    source: 'im',
                                    title: '群聊总结 · $title',
                                    objectKey:'unread:${conv.id}',autoSend:true,
                                    unreadContext: (conversationId: conv.id, unread: unread, until: _turtleEntryNewest),
                                    prompt: '总结当前群聊的未读消息',
                                    onFillBack: (reply) {
                                      if (!mounted) return;
                                      _inputController.value = TextEditingValue(
                                        text: reply,
                                        selection: TextSelection.collapsed(
                                          offset: reply.length,
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                          if (!selecting && _pinnedMessages.isNotEmpty)
                            TapRegion(
                              groupId: 'chat-pinned-bar',
                              onTapOutside: (_) {
                                if (!_pinnedExpanded) return;
                                setState(() => _pinnedExpanded = false);
                              },
                              child: ChatPinnedMessagesBar(
                                items: _pinnedMessages,
                                expanded: _pinnedExpanded,
                                onToggleExpand: () {
                                  setState(
                                    () => _pinnedExpanded = !_pinnedExpanded,
                                  );
                                },
                                onTapItem: (pin) {
                                  if (_pinnedExpanded) {
                                    setState(() => _pinnedExpanded = false);
                                  }
                                  unawaited(_jumpToPinnedMessage(pin));
                                },
                                onUnpinItem: (pin) {
                                  unawaited(_unpinMessage(pin.messageId));
                                },
                              ),
                            ),
                          Expanded(
                            child: ColoredBox(
                              color: ImVisualTokens.isDark(context)
                                  ? ImVisualTokens.chatCanvasDark
                                  : ImVisualTokens.chatCanvasLight,
                              child: Stack(
                                children: [
                                if (!_bootstrapped && _loading)
                                  const Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                else if (_error != null && !_bootstrapped)
                                  Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _error!,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: DunesColors.resolve(
                                                context,
                                                DunesColors.text3,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          OutlinedButton(
                                            onPressed: _load,
                                            child: const Text('重试'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  RepaintBoundary(
                                    child: NotificationListener<Notification>(
                                      onNotification: (notification) {
                                        if (notification
                                            is ScrollMetricsNotification) {
                                          if (notification.depth == 0) {
                                            _syncHeaderDivider(
                                              notification.metrics,
                                            );
                                          }
                                          return false;
                                        }
                                        return notification
                                                is ScrollNotification &&
                                            _onMessageListScroll(notification);
                                      },
                                      child: Builder(
                                        builder: (context) {
                                          final wide = isWideChatLayout(
                                            context,
                                          );
                                          // PC 桌面禁用 shrinkWrap：否则短会话 maxScrollExtent≈0，
                                          // 鼠标滚轮无法驱动 ScrollPosition，「上滑加载」失效。
                                          final useShrinkWrap =
                                              wide && !isDesktopCommOnly;
                                          const sidePadding = 12.0;
                                          final list = Listener(
                                          onPointerSignal:
                                              _onMessageListPointerSignal,
                                          child: ListView.builder(
                                            controller: _scrollController,
                                            reverse: true,
                                            // 宽屏 Web 短会话贴顶；桌面端铺满视口以保证滚轮加载历史。
                                            shrinkWrap: useShrinkWrap,
                                            physics: _chatListScrollPhysics(
                                              scrollMetrics,
                                            ),
                                            cacheExtent: listCacheExtent,
                                            addAutomaticKeepAlives: false,
                                            addRepaintBoundaries: true,
                                            findChildIndexCallback:
                                                _findMessageListChildIndex,
                                            keyboardDismissBehavior:
                                                ScrollViewKeyboardDismissBehavior
                                                    .onDrag,
                                            padding: EdgeInsets.fromLTRB(
                                              sidePadding,
                                              12,
                                              sidePadding,
                                              10,
                                            ),
                                            itemCount:
                                                listEntries.length +
                                                _listFooterCount +
                                                _listHeaderCount,
                                            itemBuilder: (_, index) {
                                              final hasNewerFooter =
                                                  _locatedMode && _hasNewer;
                                              if (hasNewerFooter &&
                                                  index == 0) {
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 10,
                                                      ),
                                                  child: Center(
                                                    child: _loadingNewer
                                                        ? const SizedBox(
                                                            width: 18,
                                                            height: 18,
                                                            child:
                                                                CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2,
                                                                ),
                                                          )
                                                        : TextButton(
                                                            onPressed:
                                                                _loadNewer,
                                                            child: const Text(
                                                              '加载更新消息',
                                                            ),
                                                          ),
                                                  ),
                                                );
                                              }
                                              final headerIndex =
                                                  listEntries.length +
                                                  _listFooterCount;
                                              if (_listHeaderCount > 0 &&
                                                  index >= headerIndex) {
                                                // 历史顶入口进入可视区时再兜底拉一次。
                                                WidgetsBinding.instance
                                                    .addPostFrameCallback((_) {
                                                      if (!mounted ||
                                                          !_scrollController
                                                              .hasClients) {
                                                        return;
                                                      }
                                                      if (_shouldAutoloadOlder(
                                                        _scrollController
                                                            .position,
                                                      )) {
                                                        unawaited(_loadOlder());
                                                      }
                                                    });
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 10,
                                                      ),
                                                  child: Center(
                                                    child: _loadingOlder
                                                        ? const SizedBox(
                                                            width: 18,
                                                            height: 18,
                                                            child:
                                                                CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2,
                                                                ),
                                                          )
                                                        : TextButton(
                                                            onPressed:
                                                                _loadOlder,
                                                            child: Text(
                                                              _olderLoadFailed
                                                                  ? '加载失败，点击重试'
                                                                  : '加载更早消息',
                                                            ),
                                                          ),
                                                  ),
                                                );
                                              }
                                              final entry = _entryForListIndex(
                                                index,
                                                listEntries,
                                              );
                                              if (entry == null) {
                                                return const SizedBox.shrink();
                                              }
                                              if (entry.dividerLabel != null) {
                                                return ChatDateDivider(
                                                  key: ValueKey<String>(
                                                    'day-${entry.dividerLabel}',
                                                  ),
                                                  label: entry.dividerLabel!,
                                                );
                                              }
                                              final m = entry.message!;
                                              final mine =
                                                  m.senderUserId ==
                                                  widget.session.userId;
                                              final highlighted =
                                                  _highlightMessageId == m.id;
                                              final timeLabel =
                                                  InboxFormat.messageBubbleTimeLabel(
                                                    m.createdAt,
                                                  );
                                              Widget row;
                                              if (_isSystemKind(m.kind)) {
                                                row = _buildMessageWidget(
                                                  m,
                                                  mine,
                                                );
                                              } else {
                                                final peerRead =
                                                    mine && _isPrivate
                                                    ? _messagePeerRead(m)
                                                    : false;
                                                final desktop =
                                                    isDesktopCommOnly;
                                                final rowAvatar =
                                                    _tappableAvatarForMessage(
                                                      m,
                                                      mine: mine,
                                                    );
                                                final textMessage =
                                                    m.kind.toUpperCase() ==
                                                    'TEXT';
                                                final imageMessage =
                                                    m.kind.toUpperCase() ==
                                                    'IMAGE';
                                                final isForwardMessage =
                                                    _forwardBundleFromPayload(
                                                      m.payload,
                                                    ) !=
                                                    null;
                                                final isRobotMarkdown =
                                                    _isRobotMarkdownPayload(
                                                      m.payload,
                                                    );
                                                // 纯文字气泡由 ChatTextBubble.onActionsMenu
                                                // 走与文件相同的深色宫格，并保留选区信息；
                                                // 行级手势不再接管，避免 PC 右键抢先导致选区丢失。
                                                // 图片单击/长按放在气泡上，避免行级长按吞掉安卓单击。
                                                final useTextBubbleMenu =
                                                    textMessage &&
                                                    !isForwardMessage &&
                                                    m.payload?[DuneShare.key] == null &&
                                                    !isRobotMarkdown;
                                                final canShowActions =
                                                    !_messageMultiSelectMode &&
                                                    !_isSystemKind(m.kind);
                                                final enableLongPress =
                                                    canShowActions &&
                                                    !useTextBubbleMenu &&
                                                    !imageMessage;
                                                final enableSecondaryTap =
                                                    canShowActions &&
                                                    desktop &&
                                                    !useTextBubbleMenu;
                                                void openActions(
                                                  Offset anchor,
                                                ) {
                                                  unawaited(
                                                    _onMessageActions(
                                                      m,
                                                      mine,
                                                      anchor: anchor,
                                                    ),
                                                  );
                                                }

                                                row = ChatMessageRow(
                                                  message: m,
                                                  mine: mine,
                                                  compactDesktop: desktop,
                                                  showSenderMeta:
                                                      entry.showSenderMeta,
                                                  groupedWithPrev:
                                                      entry.groupedWithPrev,
                                                  groupedWithNext:
                                                      entry.groupedWithNext,
                                                  hoverActions:
                                                      desktop &&
                                                          canShowActions &&
                                                          !selecting &&
                                                          _conversation
                                                                  ?.dissolved !=
                                                              true
                                                      ? _buildDesktopHoverActions(
                                                          m,
                                                          mine,
                                                          openActions,
                                                        )
                                                      : null,
                                                  showTimeForMine: mine,
                                                  timeLabel: timeLabel,
                                                  readLabel:
                                                      mine &&
                                                          _isPrivate &&
                                                          _conversation
                                                                  ?.isSelfMemo !=
                                                              true
                                                      ? (peerRead ? '已读' : '未读')
                                                      : null,
                                                  onLongPress: null,
                                                  onLongPressStart:
                                                      enableLongPress
                                                      ? (
                                                          details,
                                                        ) => openActions(
                                                          details
                                                              .globalPosition,
                                                        )
                                                      : null,
                                                  onSecondaryTapDown:
                                                      enableSecondaryTap
                                                      ? (
                                                          details,
                                                        ) => openActions(
                                                          details
                                                              .globalPosition,
                                                        )
                                                      : null,
                                                  onReadTap: mine && !_isPrivate
                                                      ? () =>
                                                            _showReadReceipts(m)
                                                      : null,
                                                  readTapLabel:
                                                      _groupReadLabelForMessage(
                                                        m,
                                                        mine: mine,
                                                      ),
                                                  avatar: !mine
                                                      ? rowAvatar
                                                      : null,
                                                  trailingAvatar: mine
                                                      ? rowAvatar
                                                      : null,
                                                  content: _withReplySla(
                                                    m,
                                                    mine,
                                                    entry.imageGroup.length > 1
                                                        ? _ChatImageGroupContent(
                                                            messages: entry
                                                                .imageGroup,
                                                            service: _service,
                                                            mine: mine,
                                                            conversationId:
                                                                _chatConversationId,
                                                            onOpenImage:
                                                                (
                                                                  image,
                                                                ) => unawaited(
                                                                  _openChatImageGallery(
                                                                    image,
                                                                    groupMessages:
                                                                        entry
                                                                            .imageGroup,
                                                                  ),
                                                                ),
                                                            onLongPressStart:
                                                                _messageMultiSelectMode
                                                                ? null
                                                                : (
                                                                    details,
                                                                  ) => unawaited(
                                                                    _onMessageActions(
                                                                      m,
                                                                      mine,
                                                                      anchor: details
                                                                          .globalPosition,
                                                                    ),
                                                                  ),
                                                            wrapSingleDrag:
                                                                (
                                                                  image,
                                                                  cardChild,
                                                                ) => _wrapDesktopFileDrag(
                                                                  payload: image
                                                                      .payload,
                                                                  fileName: ConversationService.mediaFileName(
                                                                    image
                                                                        .payload,
                                                                    fallback:
                                                                        'image-${image.id}.jpg',
                                                                  ),
                                                                  child:
                                                                      cardChild,
                                                                ),
                                                            wrapGroupDrag:
                                                                (
                                                                  groupImages,
                                                                  cardChild,
                                                                ) => _wrapDesktopImageGroupDrag(
                                                                  messages:
                                                                      groupImages,
                                                                  child:
                                                                      cardChild,
                                                                ),
                                                          )
                                                        : _buildMessageWidget(
                                                            m,
                                                            mine,
                                                          ),
                                                  ),
                                                );
                                                final enterAt =
                                                    _sendEnterStartFor(
                                                      m,
                                                      mine: mine,
                                                    );
                                                if (enterAt != null) {
                                                  row = _ChatSendEnter(
                                                    startedAt: enterAt,
                                                    fromRight: mine,
                                                    child: row,
                                                  );
                                                }
                                                if (!desktop) {
                                                  row = _ChatSwipeToQuote(
                                                    enabled:
                                                        canShowActions &&
                                                        m.payload?[DuneShare.key] == null &&
                                                        _conversation
                                                                ?.dissolved !=
                                                            true,
                                                    onQuote: () =>
                                                        _startQuote(m),
                                                    child: row,
                                                  );
                                                }
                                              }
                                              var rowWidget = highlighted
                                                  ? _ChatLocateHighlightPulse(
                                                      key: _messageRowKey(m.id),
                                                      child: row,
                                                    )
                                                  : KeyedSubtree(
                                                      key: _messageRowKey(m.id),
                                                      child: row,
                                                    );
                                              if (_messageMultiSelectMode &&
                                                  _canSelectMessageForMulti(
                                                    m,
                                                  )) {
                                                final selected =
                                                    _multiSelectedMessageIds
                                                        .contains(m.id);
                                                rowWidget = AnimatedContainer(
                                                  duration:
                                                      ImVisualTokens.fastAnim,
                                                  decoration: BoxDecoration(
                                                    color: selected
                                                        ? ImVisualTokens.accent(
                                                            context,
                                                          ).withValues(
                                                            alpha: 0.06,
                                                          )
                                                        : Colors.transparent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              left: 4,
                                                              right: 8,
                                                              top: 8,
                                                            ),
                                                        child: GestureDetector(
                                                          behavior:
                                                              HitTestBehavior
                                                                  .opaque,
                                                          onTap: () =>
                                                              _toggleMessageMultiSelected(
                                                                m.id,
                                                              ),
                                                          child: ImSelectCircle(
                                                            selected: selected,
                                                          ),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        child: GestureDetector(
                                                          behavior:
                                                              HitTestBehavior
                                                                  .opaque,
                                                          onTap: () =>
                                                              _toggleMessageMultiSelected(
                                                                m.id,
                                                              ),
                                                          child: rowWidget,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }
                                              return rowWidget;
                                            },
                                          ),
                                        );
                                          // 桌面端列表已铺满视口，无需 shrinkWrap+Align。
                                          if (!wide || isDesktopCommOnly) {
                                            return list;
                                          }
                                          return Align(
                                            alignment: Alignment.topCenter,
                                            child: list,
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                if (_locating)
                                  Positioned(
                                    top: 10,
                                    left: 0,
                                    right: 0,
                                    child: Center(
                                      child: ImFrostedIsland(
                                        borderRadius: 999,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 7,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1.8,
                                                color: ImVisualTokens.accent(
                                                  context,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '定位中…',
                                              style: DunesTypography.sans(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                                color: DunesColors.resolve(
                                                  context,
                                                  DunesColors.text2,
                                                ),
                                                context: context,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_showUnreadJumpBadge)
                                  Positioned(
                                    right: 12,
                                    top: 12,
                                    child: ImTapScale(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () =>
                                          unawaited(_jumpToFirstUnread()),
                                      child: ImFrostedIsland(
                                        borderRadius: 999,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 7,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.mark_chat_unread_rounded,
                                              size: 14,
                                              color: ImVisualTokens.accentText(
                                                context,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              '${_sessionUnreadCount > 99 ? '99+' : _sessionUnreadCount} 条未读',
                                              style: DunesTypography.sans(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color:
                                                    ImVisualTokens.accentText(
                                                      context,
                                                    ),
                                                context: context,
                                              ),
                                            ),
                                            const SizedBox(width: 2),
                                            Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                              size: 16,
                                              color: ImVisualTokens.accentText(
                                                context,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if ((_awayFromLatest ||
                                        _pendingNewMessageCount > 0) &&
                                    !_locatedMode)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 12,
                                    child: Center(
                                      child: ImTapScale(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        onTap: _jumpToPendingMessages,
                                        child: _pendingNewMessageCount > 0
                                            ? Builder(
                                                builder: (context) {
                                                  NativeChatMessage? latestPeer;
                                                  for (
                                                    var i =
                                                        _messages.length - 1;
                                                    i >= 0;
                                                    i--
                                                  ) {
                                                    final item = _messages[i];
                                                    if (item.senderUserId !=
                                                            widget
                                                                .session
                                                                .userId &&
                                                        !_isSystemKind(
                                                          item.kind,
                                                        )) {
                                                      latestPeer = item;
                                                      break;
                                                    }
                                                  }
                                                  final senderName =
                                                      (latestPeer?.senderName ??
                                                              '')
                                                          .trim();
                                                  final rawPreview =
                                                      latestPeer == null
                                                      ? ''
                                                      : switch (latestPeer.kind
                                                            .toUpperCase()) {
                                                          'IMAGE' => '[图片]',
                                                          'VIDEO' => '[视频]',
                                                          'VOICE' ||
                                                          'AUDIO' => '[语音]',
                                                          'FILE' => '[文件]',
                                                          _ => latestPeer
                                                              .bodyText
                                                              .replaceAll(
                                                                RegExp(r'\s+'),
                                                                ' ',
                                                              )
                                                              .trim(),
                                                        };
                                                  final countLabel =
                                                      _pendingNewMessageCount >
                                                          99
                                                      ? '99+'
                                                      : '$_pendingNewMessageCount';
                                                  return ConstrainedBox(
                                                    constraints:
                                                        const BoxConstraints(
                                                          maxWidth: 320,
                                                        ),
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              999,
                                                            ),
                                                        gradient: ImVisualTokens
                                                            .primaryGradient(
                                                              context,
                                                            ),
                                                        boxShadow: ImVisualTokens
                                                            .floatingIslandShadow(
                                                              context,
                                                            ),
                                                      ),
                                                      padding:
                                                          const EdgeInsets.fromLTRB(
                                                            8,
                                                            6,
                                                            12,
                                                            6,
                                                          ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          if (latestPeer !=
                                                              null) ...[
                                                            ImUserAvatar(
                                                              initial:
                                                                  senderName
                                                                      .isNotEmpty
                                                                  ? senderName[0]
                                                                  : '新',
                                                              seed: latestPeer
                                                                  .senderUserId,
                                                              size: 22,
                                                              borderRadius: 999,
                                                              avatarPreset:
                                                                  latestPeer
                                                                      .senderAvatarPreset,
                                                              avatarObjectKey:
                                                                  latestPeer
                                                                      .senderAvatarObjectKey,
                                                              avatarService:
                                                                  _service,
                                                            ),
                                                            const SizedBox(
                                                              width: 7,
                                                            ),
                                                          ],
                                                          Flexible(
                                                            child: Text(
                                                              rawPreview
                                                                      .isNotEmpty
                                                                  ? (senderName
                                                                            .isNotEmpty
                                                                        ? '$senderName：$rawPreview'
                                                                        : rawPreview)
                                                                  : '$countLabel 条新消息',
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: DunesTypography.sans(
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                                color: Colors
                                                                    .white,
                                                                context:
                                                                    context,
                                                              ),
                                                            ),
                                                          ),
                                                          if (rawPreview
                                                              .isNotEmpty) ...[
                                                            const SizedBox(
                                                              width: 6,
                                                            ),
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        6,
                                                                    vertical:
                                                                        1.5,
                                                                  ),
                                                              decoration: BoxDecoration(
                                                                color: Colors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.22,
                                                                    ),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      999,
                                                                    ),
                                                              ),
                                                              child: Text(
                                                                countLabel,
                                                                style: const TextStyle(
                                                                  fontSize:
                                                                      10.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: Colors
                                                                      .white,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                          const SizedBox(
                                                            width: 3,
                                                          ),
                                                          const Icon(
                                                            Icons
                                                                .keyboard_arrow_down_rounded,
                                                            size: 16,
                                                            color: Colors.white,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  );
                                                },
                                              )
                                            : ImFrostedIsland(
                                                borderRadius: 999,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 8,
                                                    ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .keyboard_arrow_down_rounded,
                                                      size: 16,
                                                      color: ImVisualTokens
                                                          .accentText(context),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      '回到最新',
                                                      style: DunesTypography.sans(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: ImVisualTokens
                                                            .accentText(
                                                              context,
                                                            ),
                                                        context: context,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                if (_replySlaJumpTargetId > 0 &&
                                    !_replySlaTargetVisible &&
                                    !selecting)
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    child: _buildReplySlaJumpButton(),
                                  ),
                                if (_locatedMode)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 12,
                                    child: Center(
                                      child: ImTapScale(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        onTap: _jumpToLatest,
                                        child: ImFrostedIsland(
                                          borderRadius: 999,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons
                                                    .keyboard_arrow_down_rounded,
                                                size: 16,
                                                color:
                                                    ImVisualTokens.accentText(
                                                      context,
                                                    ),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '回到最新消息',
                                                style: DunesTypography.sans(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      ImVisualTokens.accentText(
                                                        context,
                                                      ),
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
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (selecting)
                    _buildMultiSelectBottomBar()
                  else
                    RepaintBoundary(
                      child: _buildComposerDock(
                        locked: locked,
                        inputHint: inputHint,
                      ),
                    ),
                  if (!selecting) const _ChatKeyboardSpacer(),
                ],
              ),
              if (_recording)
                VoiceRecordingOverlay(
                  durationMs: _recordDurationMs,
                  action: _recordHoldAction,
                  transcribeEnabled: !isDesktopCommOnly,
                  focalPoint: _recordFocalPoint,
                ),
              if (_fileDropHovering)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          DunesColors.accent,
                          role: DunesColorRole.surface,
                        ).withValues(alpha: 0.1),
                        border: Border.all(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.accent,
                            role: DunesColorRole.border,
                          ).withValues(alpha: 0.55),
                          width: 2,
                        ),
                      ),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: DunesColors.resolve(
                              context,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.file_upload_outlined,
                                size: 22,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.accentDeep,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '松开添加到输入框',
                                style: DunesTypography.sans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.accentDeep,
                                  ),
                                  context: context,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (!isDesktopCommOnly) return scaffold;
    // 快捷键由 HardwareKeyboard 处理；这里保留 Shortcuts 作兜底。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(
          LogicalKeyboardKey.keyA,
          control: true,
          alt: true,
        ): () {
          if (locked || _mediaBusy) return;
          unawaited(_desktopScreenshotAndSend());
        },
      },
      child: scaffold,
    );
  }
}

class _GroupReadPerson {
  const _GroupReadPerson({
    required this.uid,
    required this.name,
    required this.sub,
    this.avatarPreset,
    this.avatarObjectKey,
  });

  final int uid;
  final String name;
  final String sub;
  final String? avatarPreset;
  final String? avatarObjectKey;
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.black,
            role: DunesColorRole.surface,
          ).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

class _SheetAvatar extends StatelessWidget {
  const _SheetAvatar({
    required this.initial,
    required this.seed,
    this.avatarPreset,
    this.avatarObjectKey,
    this.avatarService,
  });

  final String initial;
  final int seed;
  final String? avatarPreset;
  final String? avatarObjectKey;
  final ConversationService? avatarService;

  @override
  Widget build(BuildContext context) {
    return ImUserAvatar(
      initial: initial,
      seed: seed,
      size: 40,
      avatarPreset: avatarPreset,
      avatarObjectKey: avatarObjectKey,
      avatarService: avatarService,
      borderRadius: 40 * 0.18,
    );
  }
}

class _DesktopAtCandidate {
  const _DesktopAtCandidate({
    required this.name,
    required this.subtitle,
    required this.member,
  });

  const _DesktopAtCandidate.all()
    : name = _AtMentionSheet._atAllLabel,
      subtitle = '提醒群内所有成员',
      member = null;

  final String name;
  final String subtitle;
  final Map<String, dynamic>? member;

  bool get isAll => member == null;
}

/// PC：输入框上方的 @ 浮层（单选即插入，对齐微信 / 飞书 PC）。
class _DesktopAtMentionPopover extends StatelessWidget {
  const _DesktopAtMentionPopover({
    required this.candidates,
    required this.loading,
    required this.highlightedIndex,
    required this.scrollController,
    required this.avatarService,
    required this.onHover,
    required this.onSelect,
  });

  static const double rowHeight = 44;
  static const int _maxVisibleRows = 6;

  final List<_DesktopAtCandidate> candidates;
  final bool loading;
  final int highlightedIndex;
  final ScrollController scrollController;
  final ConversationService avatarService;
  final ValueChanged<int> onHover;
  final ValueChanged<_DesktopAtCandidate> onSelect;

  @override
  Widget build(BuildContext context) {
    final text3 = DunesColors.resolve(context, DunesColors.text3);
    Widget body;
    if (candidates.isEmpty) {
      body = SizedBox(
        height: rowHeight,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading) ...[
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              loading ? '正在加载成员…' : '未找到匹配成员',
              style: DunesTypography.sans(
                fontSize: 12.5,
                color: text3,
                context: context,
              ),
            ),
          ],
        ),
      );
    } else {
      final visible = math.min(candidates.length, _maxVisibleRows);
      body = SizedBox(
        height: visible * rowHeight,
        child: Scrollbar(
          controller: scrollController,
          child: ListView.builder(
            controller: scrollController,
            padding: EdgeInsets.zero,
            itemExtent: rowHeight,
            itemCount: candidates.length,
            itemBuilder: (context, i) => _buildRow(context, i),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 306,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: ImVisualTokens.cardSurface(context).withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: ImVisualTokens.accent(context).withValues(alpha: 0.22),
                width: 0.8,
              ),
              boxShadow: ImVisualTokens.floatingIslandShadow(context),
            ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
              child: Text(
                '↑↓ 选择 · Enter 确认 · Esc 关闭',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: text3,
                  context: context,
                ),
              ),
            ),
            body,
          ],
        ),
      ),
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, int index) {
    final c = candidates[index];
    final highlighted = index == highlightedIndex;
    final member = c.member;
    final Widget avatar;
    if (member == null) {
      avatar = Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DunesColors.resolve(
                context,
                const Color(0xFFE85D4C),
                role: DunesColorRole.surface,
              ),
              DunesColors.resolve(
                context,
                const Color(0xFFF07A5A),
                role: DunesColorRole.surface,
              ),
            ],
          ),
        ),
        child: Text(
          '@',
          style: DunesTypography.sans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: DunesColors.resolve(context, Colors.white),
            context: context,
          ),
        ),
      );
    } else {
      final preset = (member['avatarPreset'] ?? '').toString().trim();
      final objectKey = (member['avatarObjectKey'] ?? '').toString().trim();
      avatar = ImUserAvatar(
        initial: c.name.substring(0, 1),
        seed: (member['userId'] as num?)?.toInt() ?? 0,
        size: 28,
        avatarPreset: preset.isEmpty ? null : preset,
        avatarObjectKey: objectKey.isEmpty ? null : objectKey,
        avatarService: avatarService,
        borderRadius: 28 * 0.18,
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      // onHover 只在鼠标真的移动时触发，键盘滚动列表时不会抢高亮。
      onHover: (_) => onHover(index),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(c),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: highlighted
                ? DunesColors.resolve(
                    context,
                    const Color(0x14553B96),
                    role: DunesColorRole.surface,
                  )
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  c.isAll ? '@${c.name}' : c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    context: context,
                  ),
                ),
              ),
              if (c.subtitle.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 11.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _AtMentionSheet extends StatefulWidget {
  const _AtMentionSheet({
    required this.members,
    required this.showAtAll,
    required this.avatarService,
    this.initialFilter = '',
    this.filterListenable,
    this.onFilterChanged,
    this.focusSearch = false,
  });

  final List<Map<String, dynamic>> members;
  final bool showAtAll;
  final ConversationService avatarService;
  final String initialFilter;
  final ValueListenable<String>? filterListenable;
  final ValueChanged<String>? onFilterChanged;
  final bool focusSearch;

  static const _atAllLabel = '所有人';

  @override
  State<_AtMentionSheet> createState() => _AtMentionSheetState();
}

class _AtMentionSheetState extends State<_AtMentionSheet> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _selected = <String, bool>{};
  bool _suppressSearchCallback = false;

  @override
  void initState() {
    super.initState();
    _search.text = widget.initialFilter;
    _search.addListener(_onSearchChanged);
    widget.filterListenable?.addListener(_onExternalFilter);
    if (widget.focusSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    widget.filterListenable?.removeListener(_onExternalFilter);
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (_suppressSearchCallback) return;
    setState(() {});
    widget.onFilterChanged?.call(_search.text);
  }

  void _onExternalFilter() {
    final external = widget.filterListenable?.value ?? '';
    if (_search.text == external) return;
    _suppressSearchCallback = true;
    _search.value = TextEditingValue(
      text: external,
      selection: TextSelection.collapsed(offset: external.length),
    );
    _suppressSearchCallback = false;
    setState(() {});
  }

  int get _selectedCount => _selected.values.where((v) => v).length;

  bool _matchesMember(Map<String, dynamic> member, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    final name = (member['displayName'] ?? member['name'] ?? '')
        .toString()
        .toLowerCase();
    final dept = (member['departmentName'] ?? member['department'] ?? '')
        .toString()
        .toLowerCase();
    final title = (member['title'] ?? member['roleLabel'] ?? '')
        .toString()
        .toLowerCase();
    return name.contains(q) || dept.contains(q) || title.contains(q);
  }

  bool _showAtAllRow(String query) {
    if (!widget.showAtAll) return false;
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    return _AtMentionSheet._atAllLabel.contains(q) || '所有人'.contains(q);
  }

  String _memberDeptTitle(Map<String, dynamic> member) {
    final parts = <String>[];
    final dept = (member['department'] ?? member['departmentName'] ?? '')
        .toString()
        .trim();
    final title =
        (member['title'] ?? member['roleLabel'] ?? member['role'] ?? '')
            .toString()
            .trim();
    if (dept.isNotEmpty) parts.add(dept);
    if (title.isNotEmpty) parts.add(title);
    return parts.join(' · ');
  }

  void _toggle(String name, {required bool isAll}) {
    setState(() {
      if (isAll) {
        if (_selected[_AtMentionSheet._atAllLabel] == true) {
          _selected.clear();
        } else {
          _selected
            ..clear()
            ..[_AtMentionSheet._atAllLabel] = true;
        }
        return;
      }
      _selected.remove(_AtMentionSheet._atAllLabel);
      final on = _selected[name] == true;
      if (on) {
        _selected.remove(name);
      } else {
        _selected[name] = true;
      }
    });
  }

  void _confirm() {
    final names = _selected.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList(growable: false);
    if (names.isEmpty) return;
    final picked = names.contains(_AtMentionSheet._atAllLabel)
        ? const [_AtMentionSheet._atAllLabel]
        : names;
    Navigator.pop(context, picked);
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final filtered = widget.members
        .where((m) => _matchesMember(m, query))
        .toList(growable: false);
    final showAll = _showAtAllRow(query);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    final sheetHeight = maxHeight.clamp(320.0, 520.0);

    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: sheetHeight,
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              DunesColors.bgApp,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [
              BoxShadow(
                color: Color(0x1F000000),
                blurRadius: 40,
                offset: Offset(0, -8),
              ),
            ],
          ),
          child: Column(
            children: [
              const _SheetHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择提醒的人',
                    style: DunesTypography.sans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      context: context,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '可多选成员，支持按姓名、部门、职位搜索',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      context: context,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.bgSoft,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: DunesColors.resolve(
                        context,
                        Colors.black,
                        role: DunesColorRole.border,
                      ).withValues(alpha: 0.06),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: 16,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _search,
                          focusNode: _searchFocus,
                          autofocus: false,
                          style: DunesTypography.sans(
                            fontSize: 14,
                            context: context,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '搜索姓名 / 部门 / 职位',
                            hintStyle: DunesTypography.sans(
                              fontSize: 14,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    if (showAll) _buildAtAllRow(),
                    if (filtered.isEmpty && !showAll)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            '未找到匹配成员',
                            style: DunesTypography.sans(
                              fontSize: 13,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                      )
                    else
                      ...filtered.map(_buildMemberRow),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        Colors.black,
                        role: DunesColorRole.border,
                      ).withValues(alpha: 0.06),
                    ),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: _selectedCount > 0
                            ? [
                                DunesColors.resolve(
                                  context,
                                  Color(0xFF7E64BD),
                                  role: DunesColorRole.surface,
                                ),
                                DunesColors.resolve(
                                  context,
                                  Color(0xFF553B96),
                                  role: DunesColorRole.surface,
                                ),
                              ]
                            : [
                                DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                  role: DunesColorRole.surface,
                                ).withValues(alpha: 0.35),
                                DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                  role: DunesColorRole.surface,
                                ).withValues(alpha: 0.35),
                              ],
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _selectedCount > 0 ? _confirm : null,
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: Text(
                              _selectedCount > 0 ? '完成（$_selectedCount）' : '完成',
                              style: DunesTypography.sans(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  Colors.white,
                                ),
                                context: context,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAtAllRow() {
    final selected = _selected[_AtMentionSheet._atAllLabel] == true;
    return _AtMentionSheetRow(
      selected: selected,
      onTap: () => _toggle(_AtMentionSheet._atAllLabel, isAll: true),
      avatar: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              DunesColors.resolve(
                context,
                Color(0xFFE85D4C),
                role: DunesColorRole.surface,
              ),
              DunesColors.resolve(
                context,
                Color(0xFFF07A5A),
                role: DunesColorRole.surface,
              ),
            ],
          ),
        ),
        child: Text(
          '@',
          style: DunesTypography.sans(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: DunesColors.resolve(context, Colors.white),
            context: context,
          ),
        ),
      ),
      name: '@${_AtMentionSheet._atAllLabel}',
      subtitle: '提醒群内所有成员',
    );
  }

  Widget _buildMemberRow(Map<String, dynamic> member) {
    final uid = (member['userId'] as num?)?.toInt() ?? 0;
    final name = (member['displayName'] ?? member['name'] ?? '成员').toString();
    final selected = _selected[name] == true;
    final sub = _memberDeptTitle(member);
    return _AtMentionSheetRow(
      selected: selected,
      onTap: () => _toggle(name, isAll: false),
      avatar: _SheetAvatar(
        initial: name.isNotEmpty ? name.substring(0, 1) : '?',
        seed: uid,
        avatarPreset: (member['avatarPreset'] ?? '').toString().trim().isEmpty
            ? null
            : (member['avatarPreset'] ?? '').toString(),
        avatarObjectKey:
            (member['avatarObjectKey'] ?? '').toString().trim().isEmpty
            ? null
            : (member['avatarObjectKey'] ?? '').toString(),
        avatarService: widget.avatarService,
      ),
      name: name,
      subtitle: sub.isEmpty ? '群成员' : sub,
    );
  }
}

class _AtMentionSheetRow extends StatelessWidget {
  const _AtMentionSheetRow({
    required this.selected,
    required this.onTap,
    required this.avatar,
    required this.name,
    required this.subtitle,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget avatar;
  final String name;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected
            ? DunesColors.resolve(
                context,
                const Color(0x14553B96),
                role: DunesColorRole.surface,
              )
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: selected
                  ? Border.all(
                      color: DunesColors.resolve(
                        context,
                        const Color(0x29553B96),
                        role: DunesColorRole.border,
                      ),
                    )
                  : null,
            ),
            child: Row(
              children: [
                _AtMentionCheck(selected: selected),
                const SizedBox(width: 12),
                avatar,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AtMentionCheck extends StatelessWidget {
  const _AtMentionCheck({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ImSelectCircle(selected: selected, size: 22);
  }
}

class _GroupReadSheet extends StatefulWidget {
  const _GroupReadSheet({
    required this.readRows,
    required this.unreadRows,
    required this.avatarService,
  });

  final List<_GroupReadPerson> readRows;
  final List<_GroupReadPerson> unreadRows;
  final ConversationService avatarService;

  @override
  State<_GroupReadSheet> createState() => _GroupReadSheetState();
}

class _GroupReadSheetState extends State<_GroupReadSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.68;
    final rows = _tab == 0 ? widget.readRows : widget.unreadRows;
    final emptyText = _tab == 0 ? '暂无已读成员' : '全部成员已读';
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight.clamp(300.0, 500.0)),
        decoration: BoxDecoration(
          color: ImVisualTokens.cardSurface(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(
            top: BorderSide(
              color: ImVisualTokens.hairlineBorder(context),
              width: 0.7,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: ImSegmentedPillBar<int>(
                selected: _tab,
                onSelected: (v) => setState(() => _tab = v),
                items: [
                  (value: 0, label: '已读', badgeCount: widget.readRows.length),
                  (value: 1, label: '未读', badgeCount: widget.unreadRows.length),
                ],
              ),
            ),
            Flexible(
              child: rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: ImEmptyState(
                        icon: _tab == 0
                            ? Icons.mark_chat_read_outlined
                            : Icons.done_all_rounded,
                        title: emptyText,
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: rows.length,
                      itemBuilder: (_, index) => _GroupReadSheetRow(
                        person: rows[index],
                        avatarService: widget.avatarService,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupReadSheetRow extends StatelessWidget {
  const _GroupReadSheetRow({required this.person, required this.avatarService});

  final _GroupReadPerson person;
  final ConversationService avatarService;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            _SheetAvatar(
              initial: person.name.isNotEmpty
                  ? person.name.substring(0, 1)
                  : '?',
              seed: person.uid,
              avatarPreset: person.avatarPreset,
              avatarObjectKey: person.avatarObjectKey,
              avatarService: avatarService,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      context: context,
                    ),
                  ),
                  if (person.sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        person.sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 11,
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
            ),
          ],
        ),
      ),
    );
  }
}

/// 聊天列表滚动物理：按屏高限制惯性，配合分页实现「一滑一屏左右」手感。
class _ChatScrollPhysics extends ScrollPhysics {
  const _ChatScrollPhysics({
    super.parent,
    this.flingVelocityCap = 2200,
    this.dragDampingFactor = 0.90,
  });

  final double flingVelocityCap;
  final double dragDampingFactor;

  @override
  _ChatScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _ChatScrollPhysics(
      parent: buildParent(ancestor),
      flingVelocityCap: flingVelocityCap,
      dragDampingFactor: dragDampingFactor,
    );
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    return super.applyPhysicsToUserOffset(position, offset * dragDampingFactor);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final clamped = velocity.clamp(-flingVelocityCap, flingVelocityCap);
    return super.createBallisticSimulation(position, clamped);
  }
}

/// 起点靠近屏幕左缘的拖动让给 iOS 侧滑返回。
class _EdgeSafeHorizontalDragRecognizer
    extends HorizontalDragGestureRecognizer {
  _EdgeSafeHorizontalDragRecognizer({super.debugOwner});

  static const double edgeGuard = 28;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event.position.dx < edgeGuard) return false;
    return super.isPointerAllowed(event);
  }
}

/// APP 消息右滑引用：拖过阈值轻震一下，松手即引用，消息弹回原位。
class _ChatSwipeToQuote extends StatefulWidget {
  const _ChatSwipeToQuote({
    required this.enabled,
    required this.onQuote,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onQuote;
  final Widget child;

  @override
  State<_ChatSwipeToQuote> createState() => _ChatSwipeToQuoteState();
}

class _ChatSwipeToQuoteState extends State<_ChatSwipeToQuote>
    with SingleTickerProviderStateMixin {
  static const _trigger = 56.0;
  static const _max = 84.0;

  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );
  double _dragRaw = 0;
  bool _armed = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _onStart(DragStartDetails _) {
    _offset.stop();
    _dragRaw = _offset.value;
    _armed = false;
  }

  void _onUpdate(DragUpdateDetails details) {
    _dragRaw += details.delta.dx;
    final sign = _dragRaw >= 0 ? 1.0 : -1.0;
    final absRaw = _dragRaw.abs();
    final resisted = absRaw <= _trigger
        ? absRaw
        : _trigger + (absRaw - _trigger) * 0.3;
    _offset.value = sign * resisted.clamp(0.0, _max);
    final armed = absRaw >= _trigger;
    if (armed && !_armed) HapticFeedback.selectionClick();
    _armed = armed;
  }

  void _onEnd([DragEndDetails? _]) {
    if (_armed) widget.onQuote();
    _armed = false;
    _dragRaw = 0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _offset.value = 0;
      return;
    }
    _offset.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: widget.enabled
          ? <Type, GestureRecognizerFactory>{
              _EdgeSafeHorizontalDragRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    _EdgeSafeHorizontalDragRecognizer
                  >(() => _EdgeSafeHorizontalDragRecognizer(debugOwner: this), (
                    recognizer,
                  ) {
                    recognizer
                      ..onStart = _onStart
                      ..onUpdate = _onUpdate
                      ..onEnd = _onEnd
                      ..onCancel = _onEnd;
                  }),
            }
          : const <Type, GestureRecognizerFactory>{},
      child: AnimatedBuilder(
        animation: _offset,
        child: widget.child,
        builder: (context, child) {
          final dx = _offset.value;
          final absDx = dx.abs();
          final progress = (absDx / _trigger).clamp(0.0, 1.0);
          final isArmed = absDx >= _trigger;
          final badge = Opacity(
            opacity: progress,
            child: Transform.scale(
              scale: 0.6 + 0.4 * progress,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: isArmed
                      ? DunesColors.resolve(context, DunesColors.brandPurple)
                      : DunesColors.resolve(
                          context,
                          DunesColors.bgSoft,
                          role: DunesColorRole.surface,
                        ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.reply_rounded,
                  size: 18,
                  color: isArmed
                      ? Colors.white
                      : DunesColors.resolve(
                          context,
                          DunesColors.text2,
                        ),
                ),
              ),
            ),
          );
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (dx > 0)
                Positioned(
                  left: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(child: badge),
                ),
              if (dx < 0)
                Positioned(
                  right: 4,
                  top: 0,
                  bottom: 0,
                  child: Center(child: badge),
                ),
              Transform.translate(offset: Offset(dx, 0), child: child),
            ],
          );
        },
      ),
    );
  }
}

/// 自己发出（右下）或对方实时发来（左下）的新消息柔和弹性入场。
class _ChatSendEnter extends StatefulWidget {
  const _ChatSendEnter({
    required this.startedAt,
    required this.child,
    this.fromRight = true,
  });

  final DateTime startedAt;
  final Widget child;
  final bool fromRight;

  @override
  State<_ChatSendEnter> createState() => _ChatSendEnterState();
}

class _ChatSendEnterState extends State<_ChatSendEnter>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 260);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );
  late final Animation<double> _moveCurve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<double> _scaleCurve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
  );

  @override
  void initState() {
    super.initState();
    final elapsed = DateTime.now().difference(widget.startedAt);
    final from = (elapsed.inMicroseconds / _duration.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    _controller.value = from;
    if (from < 1) _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final dx = widget.fromRight ? 10.0 : -10.0;
    final dy = widget.fromRight ? 16.0 : 12.0;
    final align = widget.fromRight
        ? Alignment.bottomRight
        : Alignment.bottomLeft;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _moveCurve.value;
        final s = _scaleCurve.value;
        return Opacity(
          opacity: (0.15 + 0.85 * t).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(dx * (1 - t), dy * (1 - t)),
            child: Transform.scale(
              scale: (0.92 + 0.08 * s).clamp(0.90, 1.03),
              alignment: align,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// 引用跳转 / 历史搜索定位目标消息时的 2 次品牌紫呼吸高亮脉冲。
class _ChatLocateHighlightPulse extends StatefulWidget {
  const _ChatLocateHighlightPulse({super.key, required this.child});

  final Widget child;

  @override
  State<_ChatLocateHighlightPulse> createState() =>
      _ChatLocateHighlightPulseState();
}

class _ChatLocateHighlightPulseState extends State<_ChatLocateHighlightPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return Container(
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: widget.child,
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        // 两次柔和呼吸波峰（0.25 与 0.75），最后稳态保持轻微底色便于定位。
        final v = _ctrl.value;
        final pulse = (math.sin(v * math.pi * 4 - math.pi / 2) + 1) * 0.5;
        final bgAlpha = 0.08 + pulse * 0.12;
        final borderAlpha = 0.18 + pulse * 0.30;
        return Container(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: bgAlpha),
            border: Border.all(color: accent.withValues(alpha: borderAlpha)),
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: child,
        );
      },
    );
  }
}

class _ForwardModeOptionCard extends StatefulWidget {
  const _ForwardModeOptionCard({
    required this.icon,
    required this.accent,
    required this.isDark,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final bool isDark;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  State<_ForwardModeOptionCard> createState() => _ForwardModeOptionCardState();
}

class _ForwardModeOptionCardState extends State<_ForwardModeOptionCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ImTapScale(
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 15),
          decoration: BoxDecoration(
            color: _hovered
                ? (widget.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFFFAF8FF))
                : ImVisualTokens.cardSurface(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _hovered
                  ? widget.accent.withValues(alpha: 0.55)
                  : ImVisualTokens.hairlineBorder(context),
              width: _hovered ? 1.1 : 0.75,
            ),
            boxShadow: [
              BoxShadow(
                color: _hovered
                    ? widget.accent.withValues(alpha: widget.isDark ? 0.20 : 0.12)
                    : (widget.isDark
                          ? const Color(0x18000000)
                          : const Color(0x0A583EA8)),
                blurRadius: _hovered ? 14 : 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: widget.accent.withValues(
                    alpha: widget.isDark ? 0.20 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, size: 19, color: widget.accent),
              ),
              const SizedBox(height: 12),
              Text(
                widget.title,
                style: DunesTypography.sans(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.subtitle,
                style: DunesTypography.sans(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../ai_workspace/turtle_nudge_strip.dart';
import '../auth/auth_session.dart';
import '../chat/file_download.dart' as file_dl;
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../drive/chat_save_to_drive.dart';
import '../kb/kb_document_coordinator.dart';
import '../kb/native_kb_models.dart';
import '../kb/native_kb_service.dart';
import 'meeting_list_cache.dart';
import 'meeting_minutes_chat_share.dart';
import 'meeting_task_suggestions_section.dart';
import 'meeting_minutes_export.dart';
import 'meeting_direction_summary.dart';
import 'meeting_direction_followup.dart';
import 'meeting_minutes_markdown.dart';
import 'meeting_upload_coordinator.dart';
import 'meeting_upload_storage.dart';
import 'native_meeting_models.dart';
import 'native_meeting_service.dart';

import '../shell/dunes_toast.dart';
enum _MeetingBarAction {
  splitTasks,
  openExternal,
  forward,
  saveDrive,
  uploadKb,
  exportMarkdown,
  exportPlainText,
  exportPdf,
  rename,
  refresh,
  delete,
}

class _RenameTitleDialog extends StatefulWidget {
  const _RenameTitleDialog({required this.current, required this.syncKb});

  final String current;
  final bool syncKb;

  @override
  State<_RenameTitleDialog> createState() => _RenameTitleDialogState();
}

class _RenameTitleDialogState extends State<_RenameTitleDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final next = _controller.text.trim();
    if (next.isEmpty || next == widget.current) return;
    Navigator.pop(context, next);
  }

  @override
  Widget build(BuildContext context) {
    final value = _controller.text.trim();
    final canSave = value.isNotEmpty && value != widget.current;
    return AlertDialog(
      title: const Text('修改名称'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 256,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(hintText: '会议名称'),
          ),
          if (widget.syncKb) ...[
            const SizedBox(height: 8),
            Text(
              '保存后，知识库里的同一份纪要会换成这个名称。',
              style: DunesTypography.sans(
                fontSize: 13,
                height: 1.45,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSave ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// PC 上以对话框打开；移动端全屏推页。
/// [asDialog] 为 true 时手机也用弹框，例如销售提案里点开已绑定的会议纪要。
Future<void> showNativeMeetingDetail({
  required BuildContext context,
  required AuthSession session,
  required int meetingId,
  bool summaryOnly = false,
  bool asDialog = false,
}) {
  Widget pageFor(VoidCallback onBack) => NativeMeetingDetailPage(
    session: session,
    meetingId: meetingId,
    summaryOnly: summaryOnly,
    onBack: onBack,
  );

  if (isDesktopCommOnly || asDialog) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        final size = MediaQuery.sizeOf(ctx);
        final narrow = size.width < 560;
        return Dialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: narrow ? 12 : 40,
            vertical: narrow ? 16 : 28,
          ),
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 840,
              maxHeight: size.height * 0.90,
              minWidth: narrow ? 0 : 480,
              minHeight: narrow ? 0 : 420,
            ),
            child: Material(
              color: DunesColors.resolve(
                ctx,
                DunesColors.bgApp,
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: SelectionArea(
                child: pageFor(() => Navigator.of(ctx).maybePop()),
              ),
            ),
          ),
        );
      },
    );
  }
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (ctx) => pageFor(() => Navigator.of(ctx).pop()),
    ),
  );
}

class NativeMeetingDetailPage extends StatefulWidget {
  const NativeMeetingDetailPage({
    super.key,
    required this.session,
    required this.meetingId,
    required this.onBack,
    this.summaryOnly = false,
    this.readOnly = false,
  });

  final AuthSession session;
  final int meetingId;
  final VoidCallback onBack;

  /// 从会话卡片打开：只展示会议摘要，提供下载。
  final bool summaryOnly;

  /// 监管只读：可查看完整纪要，不可删除/转写/改写。
  final bool readOnly;

  @override
  State<NativeMeetingDetailPage> createState() =>
      _NativeMeetingDetailPageState();
}

class _NativeMeetingDetailPageState extends State<NativeMeetingDetailPage> {
  late final NativeMeetingService _service = NativeMeetingService(
    session: widget.session,
  );
  late final ConversationService _chatService = ConversationService(
    session: widget.session,
  );
  late final NativeKbService _kbService = NativeKbService(
    session: widget.session,
  );
  final AudioPlayer _player = AudioPlayer();
  NativeMeetingDetail? _detail;
  NativeKbDocument? _kbUploadedDoc;
  Timer? _poller;
  bool _loading = true;
  bool _regenerating = false;
  bool _startingTranscription = false;
  bool _downloadingAudio = false;
  bool _forwarding = false;
  bool _savingToDrive = false;
  bool _driveSaved = false;
  bool _uploadingSummaryToKb = false;
  bool _renaming = false;
  bool _kbMarkedStale = false;
  String? _kbSyncedMeetingUpdatedAt;
  double _downloadProgress = 0;
  String? _downloadLabel;
  bool _transcriptExpanded = false;
  int _activeSectionIdx = 0;
  bool _programmaticScrolling = false;
  final ScrollController _detailScrollController = ScrollController();
  final TextEditingController _transcriptSearch = TextEditingController();
  final GlobalKey _scrollViewportKey = GlobalKey();
  final GlobalKey _summarySectionKey = GlobalKey();
  final GlobalKey _tasksSectionKey = GlobalKey();
  final GlobalKey _transcriptSectionKey = GlobalKey();
  int _segmentVisibleCount = 30;
  static const int _segmentPageSize = 30;
  String? _error;

  @override
  void initState() {
    super.initState();
    _detailScrollController.addListener(_syncActiveSectionOnScroll);
    if (widget.meetingId <= 0) {
      _loading = false;
      _error = '无效的会议 ID';
      return;
    }
    _load();
    _poller = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _load(silent: true),
    );
    MeetingUploadCoordinator.instance.attach(widget.session);
    MeetingUploadCoordinator.instance.addListener(_onUploadUpdate);
    unawaited(MeetingUploadCoordinator.instance.resumePending());
    KbDocumentCoordinator.instance.addListener(_onKbDocumentsChanged);
  }

  void _onKbDocumentsChanged() {
    final detail = _detail;
    if (detail == null || !mounted) return;
    unawaited(_refreshKbUploadStatus(detail));
  }

  Future<NativeKbDocument?> _findKbDoc(NativeMeetingDetail detail) {
    return _kbService.findMeetingMinutesDocument(
      meetingId: detail.meetingId,
      kbFileName: MeetingMinutesExport.kbUploadFileName(detail),
      kbTitle: MeetingMinutesExport.kbUploadTitle(detail),
      kbDocumentId: detail.kbUpload?.documentId,
    );
  }

  void _onUploadUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(NativeMeetingDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meetingId == widget.meetingId) return;
    if (widget.meetingId <= 0) {
      setState(() {
        _detail = null;
        _loading = false;
        _error = '无效的会议 ID';
      });
      return;
    }
    setState(() {
      _detail = null;
      _kbUploadedDoc = null;
      _driveSaved = false;
      _loading = true;
      _error = null;
      _transcriptExpanded = false;
      _segmentVisibleCount = _segmentPageSize;
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _detailScrollController.removeListener(_syncActiveSectionOnScroll);
    _detailScrollController.dispose();
    _transcriptSearch.dispose();
    MeetingUploadCoordinator.instance.removeListener(_onUploadUpdate);
    KbDocumentCoordinator.instance.removeListener(_onKbDocumentsChanged);
    _poller?.cancel();
    _player.dispose();
    super.dispose();
  }

  double? _sectionRelativeTop(GlobalKey key) {
    final viewportObj = _scrollViewportKey.currentContext?.findRenderObject();
    final targetObj = key.currentContext?.findRenderObject();
    if (viewportObj is! RenderBox ||
        !viewportObj.hasSize ||
        targetObj is! RenderBox ||
        !targetObj.hasSize) {
      return null;
    }
    return targetObj.localToGlobal(Offset.zero, ancestor: viewportObj).dy;
  }

  double _sectionHeight(GlobalKey key) {
    final targetObj = key.currentContext?.findRenderObject();
    if (targetObj is! RenderBox || !targetObj.hasSize) return 0;
    return targetObj.size.height;
  }

  void _syncActiveSectionOnScroll() {
    if (!mounted || widget.summaryOnly || _programmaticScrolling) return;
    const threshold = 56.0;
    var nextIdx = 0;
    final tasksTop = _sectionRelativeTop(_tasksSectionKey);
    if (!widget.readOnly &&
        _sectionHeight(_tasksSectionKey) > 1 &&
        tasksTop != null &&
        tasksTop <= threshold) {
      nextIdx = 1;
    }
    final transcriptTop = _sectionRelativeTop(_transcriptSectionKey);
    if (transcriptTop != null && transcriptTop <= threshold) {
      nextIdx = 2;
    }
    if (nextIdx != _activeSectionIdx) {
      setState(() => _activeSectionIdx = nextIdx);
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final detail = await _service.fetchDetail(widget.meetingId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        final total = detail.transcriptSegments.length;
        // 静默轮询不要收起逐句转写，否则展开后滑动时会被 5s 刷新打回折叠。
        if (!silent) {
          _transcriptExpanded = false;
          _segmentVisibleCount = math.min(_segmentPageSize, total);
        } else if (_segmentVisibleCount > total) {
          _segmentVisibleCount = total;
        }
      });
      unawaited(_refreshKbUploadStatus(detail));
      unawaited(_refreshDriveSavedStatus(detail.meetingId));
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() => _error = friendlyErrorText(e));
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _downloadAudio() async {
    final detail = _detail;
    if (detail == null || _downloadingAudio) return;

    setState(() {
      _downloadingAudio = true;
      _downloadProgress = 0;
      _downloadLabel = '下载录音';
    });

    try {
      final url = await _service.resolveAudioDownloadUrl(detail);
      if (url.isEmpty) {
        throw Exception('暂无可下载的录音文件');
      }
      final fileName = _service.audioDownloadFileName(detail);
      final savedPath = await file_dl.openUrlAsFile(
        url,
        fileName,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _downloadProgress = p.clamp(0.0, 1.0));
        },
      );
      if (!mounted) return;
      await _showSaveSuccessDialog(fileName: fileName, savedPath: savedPath);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '下载失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() {
          _downloadingAudio = false;
          _downloadProgress = 0;
          _downloadLabel = null;
        });
      }
    }
  }

  bool get _kbUploaded => _kbUploadedDoc != null;

  bool _isKbUploadStale(NativeMeetingDetail detail) {
    // 会话转发打开时，服务端 kbUpload 属于会议归属方，不能用来判断「我的知识库」。
    if (widget.summaryOnly) {
      if (!_kbUploaded) return false;
      final meetingAt = DateTime.tryParse(detail.updatedAt.trim());
      if (meetingAt == null ||
          _kbSyncedMeetingUpdatedAt == null ||
          _kbSyncedMeetingUpdatedAt!.isEmpty) {
        return false;
      }
      final syncedAt = DateTime.tryParse(_kbSyncedMeetingUpdatedAt!);
      if (syncedAt != null) return meetingAt.isAfter(syncedAt);
      return detail.updatedAt != _kbSyncedMeetingUpdatedAt;
    }
    if (detail.kbUpload?.stale == true) return true;
    if (!_kbUploaded && !detail.kbUploaded) return _kbMarkedStale;

    final meetingAt = DateTime.tryParse(detail.updatedAt.trim());
    if (meetingAt != null) {
      final uploadedAtStr = detail.kbUpload?.uploadedAt?.trim();
      if (uploadedAtStr != null && uploadedAtStr.isNotEmpty) {
        final uploadedAt = DateTime.tryParse(uploadedAtStr);
        if (uploadedAt != null) return meetingAt.isAfter(uploadedAt);
      }
      if (_kbSyncedMeetingUpdatedAt != null &&
          _kbSyncedMeetingUpdatedAt!.isNotEmpty) {
        final syncedAt = DateTime.tryParse(_kbSyncedMeetingUpdatedAt!);
        if (syncedAt != null) return meetingAt.isAfter(syncedAt);
        return detail.updatedAt != _kbSyncedMeetingUpdatedAt;
      }
    }
    return _kbMarkedStale;
  }

  Future<void> _refreshKbUploadStatus(NativeMeetingDetail detail) async {
    if (detail.meetingId <= 0) return;
    try {
      await _kbService.ensureNovaReady();
      final doc = await _findKbDoc(detail);
      if (!mounted) return;
      setState(() => _kbUploadedDoc = doc);
    } catch (_) {}
  }

  Future<void> _confirmUploadSummaryToKb() async {
    final detail = _detail;
    if (detail == null || _uploadingSummaryToKb) return;
    if (!MeetingMinutesExport.canExport(detail)) {
      showDunesToast(context, '纪要尚未生成，暂无法上传知识库');
      return;
    }
    final toOwnKb = widget.summaryOnly;
    if (_kbUploaded || _isKbUploadStale(detail)) {
      final title = detail.title.trim().isNotEmpty
          ? detail.title.trim()
          : '未命名会议';
      final stale = _isKbUploadStale(detail);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(stale ? '更新知识库文档' : '重新上传到知识库'),
          content: Text(
            stale
                ? '「$title」的纪要已重新生成，你知识库中的版本可能仍是旧内容。重新上传将删除旧文档并替换为最新摘要与待办（不含原始逐句转写）。\n\n是否继续？'
                : '「$title」已在你的知识库中。重新上传将删除旧版本并替换为仅含摘要与待办的新文档（不含原始逐句转写）。\n\n是否继续？',
            style: DunesTypography.sans(
              fontSize: 14,
              height: 1.55,
              context: ctx,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('重新上传'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await _uploadSummaryToKb(replaceExisting: true);
      return;
    }

    final title = detail.title.trim().isNotEmpty
        ? detail.title.trim()
        : '未命名会议';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(toOwnKb ? '存入我的知识库' : '上传到知识库'),
        content: Text(
          toOwnKb
              ? '将把「$title」的会议摘要与待办存入你的知识库（不含原始逐句转写），上传后可检索引用。\n\n是否继续？'
              : '将把「$title」的会议摘要与待办上传至知识库（不含原始逐句转写），上传后可在知识库中检索引用。\n\n是否继续？',
          style: DunesTypography.sans(fontSize: 14, height: 1.55, context: ctx),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(toOwnKb ? '确认存入' : '确认上传'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _uploadSummaryToKb();
  }

  Future<NativeKbDocument?> _waitKbDocument(NativeMeetingDetail detail) async {
    for (var i = 0; i < 6; i++) {
      final doc = await _findKbDoc(detail);
      if (doc != null) return doc;
      if (i < 5) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  Future<void> _uploadSummaryToKb({bool replaceExisting = false}) async {
    if (_detail == null || _uploadingSummaryToKb) return;

    setState(() => _uploadingSummaryToKb = true);
    try {
      await _kbService.ensureNovaReady();

      final fresh = await _service.fetchDetail(widget.meetingId);
      if (!mounted) return;
      setState(() => _detail = fresh);
      final detail = fresh;

      final shouldReplace = replaceExisting || _isKbUploadStale(detail);
      final existing = _kbUploadedDoc ?? await _findKbDoc(detail);
      if (existing != null && !shouldReplace) {
        if (mounted) {
          setState(() => _kbUploadedDoc = existing);
          showDunesToast(context, '该会议纪要已在你的知识库中');
        }
        return;
      }
      if (existing != null && shouldReplace) {
        try {
          await _kbService.deleteDocument(existing.id, doc: existing);
        } catch (e) {
          if (mounted) {
            showDunesToast(context, '删除旧 Nova 文档失败：${friendlyErrorText(e)}，将继续尝试上传');
          }
        }
        if (mounted) setState(() => _kbUploadedDoc = null);
      }

      // 会话转发的摘要页：直接把 Markdown 上传到当前用户知识库（不依赖会议归属方的 upload-to-kb）。
      if (widget.summaryOnly) {
        final md = MeetingMinutesExport.buildKbUploadMarkdown(detail);
        final bytes = Uint8List.fromList(utf8.encode(md));
        await _kbService.uploadDocument(
          bytes: bytes,
          fileName: MeetingMinutesExport.kbUploadFileName(detail),
          title: MeetingMinutesExport.kbUploadTitle(detail),
        );
        NativeKbDocument? uploaded = await _findKbDoc(detail);
        uploaded ??= await _waitKbDocument(detail);
        if (!mounted) return;
        if (uploaded == null) {
          throw Exception('上传已完成，但知识库列表尚未同步，请稍后刷新知识库页查看');
        }
        setState(() {
          _kbUploadedDoc = uploaded;
          _kbMarkedStale = false;
          _kbSyncedMeetingUpdatedAt = detail.updatedAt;
        });
        KbDocumentCoordinator.instance.notifyChanged();
        showDunesToast(context, shouldReplace
                  ? '已更新到你的知识库（不含逐句转写），正在后台解析入库'
                  : '已存入你的知识库，正在后台解析入库');
        return;
      }

      await _service.uploadToKb(widget.meetingId);

      if (!mounted) return;
      final updated = await _service.fetchDetail(widget.meetingId);
      setState(() => _detail = updated);

      NativeKbDocument? uploaded = await _findKbDoc(updated);
      uploaded ??= await _waitKbDocument(updated);

      if (!mounted) return;
      if (uploaded == null && updated.kbUpload?.uploaded == true) {
        throw Exception('上传已完成，但知识库列表尚未同步，请稍后刷新知识库页查看');
      }
      if (uploaded == null) {
        throw Exception('上传知识库失败，请稍后重试');
      }

      setState(() {
        _kbUploadedDoc = uploaded;
        _kbMarkedStale = false;
        _kbSyncedMeetingUpdatedAt = updated.updatedAt;
      });
      KbDocumentCoordinator.instance.notifyChanged();
      showDunesToast(context, shouldReplace ? '已更新知识库文档（不含逐句转写），正在后台解析入库' : '已上传至知识库，正在后台解析入库');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '上传知识库失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _uploadingSummaryToKb = false);
    }
  }

  Future<void> _exportSummary(MeetingExportFormat format) async {
    final detail = _detail;
    if (detail == null || _downloadingAudio || _forwarding) return;
    if (!MeetingMinutesExport.canExport(detail)) {
      showDunesToast(context, '纪要尚未生成，暂无法导出');
      return;
    }

    setState(() {
      _downloadingAudio = true;
      _downloadProgress = 0;
      _downloadLabel = '导出${format.label}';
    });

    try {
      final fileName = MeetingMinutesExport.fileName(detail, format);
      final Uint8List bytes;
      if (format.isServerPdf) {
        bytes = await _service.exportPdfBytes(detail.meetingId);
      } else {
        final content = format == MeetingExportFormat.markdown
            ? MeetingMinutesExport.buildMarkdown(detail)
            : MeetingMinutesExport.buildPlainText(detail);
        bytes = Uint8List.fromList(utf8.encode(content));
      }
      final savedPath = await file_dl.saveBytesAsFile(bytes, fileName);
      if (!mounted) return;
      setState(() => _downloadProgress = 1);
      await _showSaveSuccessDialog(fileName: fileName, savedPath: savedPath);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '导出失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() {
          _downloadingAudio = false;
          _downloadProgress = 0;
          _downloadLabel = null;
        });
      }
    }
  }

  /// 导出 PDF 后唤起系统「用其他应用打开」（与聊天附件预览一致）。
  Future<void> _openSummaryWithOtherApp() async {
    final detail = _detail;
    if (detail == null ||
        _downloadingAudio ||
        _forwarding ||
        _savingToDrive ||
        _uploadingSummaryToKb) {
      return;
    }
    if (!MeetingMinutesExport.canExport(detail)) {
      showDunesToast(context, '纪要尚未生成，暂无法打开');
      return;
    }

    setState(() {
      _downloadingAudio = true;
      _downloadProgress = 0;
      _downloadLabel = '准备打开';
    });

    try {
      final fileName = MeetingMinutesExport.pdfFileName(detail);
      final bytes = await _service.exportPdfBytes(detail.meetingId);
      if (!mounted) return;
      setState(() => _downloadProgress = 0.85);
      final savedPath = await file_dl.saveBytesAsFile(bytes, fileName);
      if (!mounted) return;
      if (savedPath == null || savedPath.isEmpty) {
        showDunesToast(context, '无法保存文件以供打开');
        return;
      }
      setState(() => _downloadProgress = 1);
      await file_dl.openLocalFile(savedPath);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '无法用其他应用打开'));
    } finally {
      if (mounted) {
        setState(() {
          _downloadingAudio = false;
          _downloadProgress = 0;
          _downloadLabel = null;
        });
      }
    }
  }

  Future<void> _forwardMeetingMinutes() async {
    final detail = _detail;
    if (detail == null || _forwarding || _downloadingAudio || _savingToDrive) {
      return;
    }
    if (!MeetingMinutesExport.canExport(detail)) {
      showDunesToast(context, '纪要尚未生成，暂无法转发');
      return;
    }

    final conversationId = await showConversationPickerSheet(
      context: context,
      service: _chatService,
      title: '转发至',
    );
    if (conversationId == null || conversationId <= 0 || !mounted) return;

    setState(() {
      _forwarding = true;
      _downloadProgress = 0;
      _downloadLabel = '生成 PDF';
    });

    try {
      final share = MeetingMinutesChatShare.fromDetail(detail);
      final bytes = await _service.exportPdfBytes(detail.meetingId);
      if (!mounted) return;
      setState(() => _downloadLabel = '发送中');
      final fileName = MeetingMinutesExport.pdfFileName(detail);
      await _chatService.sendFile(
        conversationId: conversationId,
        bytes: bytes,
        fileName: fileName,
        mimeType: 'application/pdf',
        extraPayload: share.toMessagePayload(),
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _downloadProgress = p.clamp(0.0, 1.0));
        },
      );
      if (!mounted) return;
      showDunesToast(context, '已转发到会话');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '转发失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() {
          _forwarding = false;
          _downloadProgress = 0;
          _downloadLabel = null;
        });
      }
    }
  }

  Future<void> _refreshDriveSavedStatus(int meetingId) async {
    if (meetingId <= 0) return;
    final saved = await isChatFileSavedToDrive(
      session: widget.session,
      sourceKey: 'meeting-$meetingId',
    );
    if (!mounted) return;
    if (_driveSaved != saved) {
      setState(() => _driveSaved = saved);
    }
  }

  Future<void> _saveMeetingToDrive() async {
    final detail = _detail;
    if (detail == null ||
        _savingToDrive ||
        _forwarding ||
        _downloadingAudio ||
        _uploadingSummaryToKb) {
      return;
    }
    if (!MeetingMinutesExport.canExport(detail)) {
      showDunesToast(context, '纪要尚未生成，暂无法存入微盘');
      return;
    }

    setState(() {
      _savingToDrive = true;
      _downloadProgress = 0;
      _downloadLabel = '生成 PDF';
    });
    try {
      final bytes = await _service.exportPdfBytes(detail.meetingId);
      if (!mounted) return;
      final fileName = MeetingMinutesExport.pdfFileName(detail);
      setState(() => _downloadLabel = '存入微盘');
      final sourceKey = 'meeting-${detail.meetingId}';
      final ok = await saveBytesToDrive(
        context: context,
        session: widget.session,
        bytes: bytes,
        fileName: fileName,
        mimeType: 'application/pdf',
        sourceKey: sourceKey,
      );
      if (ok && mounted) {
        setState(() => _driveSaved = true);
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '存入微盘失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() {
          _savingToDrive = false;
          _downloadProgress = 0;
          _downloadLabel = null;
        });
      }
    }
  }

  String _formatSavedLocation(String? savedPath) {
    if (savedPath == null || savedPath.isEmpty) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? '可在「文件」App → 本应用 中查看'
          : '下载文件夹';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return '已保存至应用文档目录\n可在「文件」App → 本应用 中查看\n\n$savedPath';
    }
    return savedPath.replaceFirst('/storage/emulated/0', '内部存储');
  }

  Future<void> _showSaveSuccessDialog({
    required String fileName,
    String? savedPath,
  }) async {
    if (!mounted) return;
    if (savedPath == null || savedPath.isEmpty) {
      showDunesToast(context, '已保存 $fileName');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存完成'),
        content: Text(
          '文件：$fileName\n保存位置：\n${_formatSavedLocation(savedPath)}',
          style: DunesTypography.sans(
            fontSize: 13.5,
            height: 1.55,
            context: ctx,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Widget? _buildSummaryKbUploadButton(NativeMeetingDetail d) {
    if (!MeetingMinutesExport.canExport(d)) return null;
    final uploaded = _kbUploaded;
    final stale = _isKbUploadStale(d);
    final toOwnKb = widget.summaryOnly;
    return IconButton(
      tooltip: stale
          ? '更新知识库（纪要已变更）'
          : uploaded
          ? '重新上传到知识库'
          : (toOwnKb ? '存入我的知识库' : '上传到知识库'),
      onPressed: _uploadingSummaryToKb ? null : _confirmUploadSummaryToKb,
      icon: _uploadingSummaryToKb
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              stale
                  ? Icons.cloud_sync_outlined
                  : uploaded
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_upload_outlined,
              size: 20,
              color: stale
                  ? DunesColors.resolve(context, DunesColors.brandPurpleDeep)
                  : uploaded
                  ? DunesColors.resolve(context, DunesColors.readReceipt)
                  : null,
            ),
    );
  }

  Widget? _buildSummarySectionTrailing(NativeMeetingDetail d) {
    final uploadBtn = _buildSummaryKbUploadButton(d);
    final exportMenu = _buildSummaryExportMenu(d);
    if (uploadBtn == null && exportMenu == null) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (uploadBtn != null) uploadBtn,
        if (exportMenu != null) exportMenu,
      ],
    );
  }

  Widget? _buildSummaryExportMenu(NativeMeetingDetail d) {
    if (!MeetingMinutesExport.canExport(d)) return null;
    return PopupMenuButton<MeetingExportFormat>(
      tooltip: '导出纪要',
      enabled: !_downloadingAudio,
      icon: const Icon(Icons.download_outlined, size: 20),
      onSelected: _exportSummary,
      itemBuilder: (ctx) => const [
        PopupMenuItem(
          value: MeetingExportFormat.pdf,
          child: Text('下载 PDF (.pdf)'),
        ),
        PopupMenuItem(
          value: MeetingExportFormat.markdown,
          child: Text('下载 Markdown (.md)'),
        ),
        PopupMenuItem(
          value: MeetingExportFormat.plainText,
          child: Text('下载文本 (.txt)'),
        ),
      ],
    );
  }

  Future<void> _playAudio() async {
    final detail = _detail;
    if (detail == null) return;
    var url = detail.audioPlayUrl.trim();
    if (url.isEmpty) {
      url = await _service.resolveAudioDownloadUrl(detail);
    }
    if (url.isEmpty) return;

    if (_player.playing) {
      await _player.pause();
    } else {
      if (_player.duration == null ||
          _player.processingState == ProcessingState.completed) {
        await _player.setUrl(url);
      }
      await _player.play();
    }
    if (mounted) setState(() {});
  }

  Future<void> _seekAndPlay(int startMs) async {
    final detail = _detail;
    if (detail == null) return;
    var url = detail.audioPlayUrl.trim();
    if (url.isEmpty) {
      url = await _service.resolveAudioDownloadUrl(detail);
    }
    if (url.isEmpty) return;
    try {
      if (_player.duration == null ||
          _player.processingState == ProcessingState.idle) {
        await _player.setUrl(url);
      }
      await _player.seek(Duration(milliseconds: startMs.clamp(0, 24 * 60 * 60 * 1000)));
      if (!_player.playing) {
        await _player.play();
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) showDunesToast(context, '录音跳转播放失败');
    }
  }

  Future<void> _regenerate() async {
    final detail = _detail;
    if (detail == null) return;
    final hadKbUpload = _kbUploaded || detail.kbUploaded;
    try {
      setState(() => _regenerating = true);
      await _service.regenerate(widget.meetingId);
      await _load();
      if (!mounted) return;
      if (hadKbUpload) {
        setState(() => _kbMarkedStale = true);
      }
      final refreshed = _detail;
      final restarted =
          refreshed != null &&
          refreshed.transcriptSegments.isEmpty &&
          refreshed.status.toUpperCase() == 'TRANSCRIBING';
      showDunesToast(context, restarted
                ? '已开始重新转写，请稍候查看进度'
                : hadKbUpload
                ? '已重新生成纪要，请重新上传以更新知识库'
                : '已重新生成纪要');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '重新生成失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }

  Future<void> _startTranscriptionFromDraft() async {
    final detail = _detail;
    if (detail == null) return;
    try {
      setState(() => _startingTranscription = true);
      await _service.startTranscriptionForDraft(detail);
      await _load();
      if (!mounted) return;
      showDunesToast(context, '已开始转写并生成会议纪要');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '开始转写失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _startingTranscription = false);
    }
  }

  bool _isDraftWithAudio(NativeMeetingDetail detail) {
    return detail.status.toUpperCase() == 'DRAFT' &&
        detail.audioObjectKey.trim().isNotEmpty;
  }

  bool _canRegenerate(NativeMeetingDetail detail) {
    final status = detail.status.toUpperCase();
    if (status == 'DRAFT' ||
        status == 'TRANSCRIBING' ||
        status == 'GENERATING') {
      return false;
    }
    return detail.transcriptSegments.isNotEmpty ||
        detail.audioObjectKey.trim().isNotEmpty;
  }

  String _regenerateLabel(NativeMeetingDetail detail) {
    if (detail.transcriptSegments.isEmpty &&
        detail.audioObjectKey.trim().isNotEmpty) {
      return '重新转写并生成纪要';
    }
    return '重新生成纪要';
  }

  Future<void> _renameMeeting() async {
    final detail = _detail;
    if (detail == null || !_canRenameTitle(detail) || _renaming) return;
    final current = detail.title.trim();
    final hadKb = detail.kbUploaded;
    final next = await _promptMeetingTitle(current, syncKb: hadKb);
    if (next == null || !mounted || next == current) return;

    setState(() => _renaming = true);
    try {
      final result = await _service.patchMeetingTitle(detail.meetingId, next);
      MeetingListCache.instance.renameMeeting(detail.meetingId, next);
      var kbSynced = !hadKb || result.kbTitleSynced;
      Object? kbError;
      if (hadKb && !result.kbTitleSynced) {
        try {
          await _service.uploadToKb(detail.meetingId, skipTaskBind: true);
          kbSynced = true;
        } catch (e) {
          kbError = e;
        }
      }
      if (!mounted) return;
      await _load();
      if (kbSynced && hadKb) {
        KbDocumentCoordinator.instance.notifyChanged();
      }
      if (!mounted) return;
      final message = kbError != null
          ? '名称已更新。知识库未能同步：${friendlyErrorText(kbError, fallback: '请稍后点更新知识库')}'
          : hadKb
          ? '名称已更新，知识库里的同一份纪要已换成新名称，正在重新解析'
          : '名称已更新';
      showDunesToast(context, message);
    } catch (e) {
      if (!mounted) return;
      final message = friendlyErrorText(e, fallback: '修改名称失败，请稍后重试');
      if (message.contains('会议名称已保存')) {
        MeetingListCache.instance.renameMeeting(detail.meetingId, next);
        await _load();
      }
      if (!mounted) return;
      showDunesToast(context, message);
    } finally {
      if (mounted) setState(() => _renaming = false);
    }
  }

  Future<String?> _promptMeetingTitle(String current, {required bool syncKb}) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _RenameTitleDialog(current: current, syncKb: syncKb),
    );
  }

  Future<void> _delete() async {
    final title = _detail?.title.isNotEmpty == true ? _detail!.title : '未命名会议';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除会议纪要'),
        content: Text('确定删除「$title」吗？此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.resolve(
                ctx,
                DunesColors.coral,
                role: DunesColorRole.surface,
              ),
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.deleteMeeting(widget.meetingId);
      if (!mounted) return;
      MeetingListCache.instance.removeMeeting(widget.meetingId);
      widget.onBack();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '删除失败，请稍后重试'));
    }
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    if (duration.inHours > 0) {
      return '${twoDigits(duration.inHours)}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _summaryText(NativeMeetingDetail d) {
    final uploadJob = MeetingUploadCoordinator.instance.jobForMeeting(
      d.meetingId,
    );
    if (uploadJob != null) {
      return switch (uploadJob.phase) {
        MeetingUploadPhase.failed => '录音上传失败：${uploadJob.error ?? '请稍后重试'}',
        MeetingUploadPhase.pending =>
          uploadJob.error != null && uploadJob.error!.isNotEmpty
              ? '录音上传失败，系统将自动重试...'
              : '正在准备上传录音...',
        MeetingUploadPhase.uploading =>
          uploadJob.uploadProgressPercent <= 0
              ? '正在压缩并准备上传录音，完成后${uploadJob.generate ? '将自动开始转写' : '可在本页开始转写'}。您可以先离开做其他事情。'
              : '录音正在后台上传（${uploadJob.uploadProgressPercent}%），完成后${uploadJob.generate ? '将自动开始转写' : '可在本页开始转写'}。您可以先离开做其他事情。',
        MeetingUploadPhase.attaching => '录音已上传，正在保存到云端...',
        _ => '录音后台处理中，请稍候...',
      };
    }
    if (d.summary.isNotEmpty) return d.summary;
    return switch (d.status.toUpperCase()) {
      'DRAFT' =>
        d.audioObjectKey.trim().isNotEmpty
            ? '录音已保存为草稿，尚未开始转写。请点击下方「开始转写并生成纪要」，系统将自动生成会议摘要与待办事项。'
            : '草稿尚未关联录音文件，请返回补充录音后再开始转写。',
      'TRANSCRIBING' || 'GENERATING' => '正在智能生成会议摘要，请稍候...',
      'FAILED' => '纪要生成失败，可尝试重新转写或重新生成。',
      _ => '暂无会议摘要',
    };
  }

  String _summaryDisplayMarkdown(
    NativeMeetingDetail d, {
    bool includeMeta = false,
  }) {
    final summary = d.summary.trim();
    final items = d.actionItems
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    final buf = StringBuffer();
    if (includeMeta) {
      if (d.meetingDate.trim().isNotEmpty) {
        buf.writeln('- 会议日期：${d.meetingDate.trim()}');
      }
      buf.writeln('- 记录时间：${d.displayTime}');
      buf.writeln();
    }

    if (summary.isNotEmpty) {
      buf.writeln(summary);
      buf.writeln();
    }
    if (items.isNotEmpty) {
      buf.writeln('## 待办事项');
      buf.writeln();
      for (final item in items) {
        buf.writeln('- $item');
      }
    }
    return buf.toString().trimRight();
  }

  String _transcriptEmptyText(NativeMeetingDetail d) {
    return switch (d.status.toUpperCase()) {
      'DRAFT' => '尚未开始转写。开始转写后，原始逐句内容将显示在这里。',
      'TRANSCRIBING' || 'GENERATING' => '当前会议暂无逐句转写内容（可能仍在处理中）',
      _ => '当前会议暂无逐句转写内容',
    };
  }

  String _statusLabel(String status) {
    return switch (status.toUpperCase()) {
      'GENERATED' => '已生成',
      'TRANSCRIBING' => '转写中',
      'GENERATING' => '生成中',
      'FAILED' => '失败',
      'DRAFT' => '草稿',
      _ => status.isEmpty ? '处理中' : status,
    };
  }

  Color _statusColor(String status) {
    return switch (status.toUpperCase()) {
      'GENERATED' => DunesColors.resolve(context, DunesColors.green),
      'TRANSCRIBING' ||
      'GENERATING' => DunesColors.resolve(context, DunesColors.amber),
      'FAILED' => DunesColors.resolve(context, DunesColors.coral),
      _ => DunesColors.resolve(context, DunesColors.text3),
    };
  }

  Color _speakerColor(String speaker) {
    const palette = <Color>[
      Color(0xFF6B5CE7),
      Color(0xFF2B7FD9),
      Color(0xFF1F9D73),
      Color(0xFFD97706),
      Color(0xFFC24178),
      Color(0xFF0E8FA8),
    ];
    var hash = 0;
    for (final code in speaker.codeUnits) {
      hash = (hash * 31 + code) & 0x7FFFFFFF;
    }
    return DunesColors.resolve(context, palette[hash % palette.length]);
  }

  String _formatMillis(int ms) {
    final d = Duration(milliseconds: ms.clamp(0, 24 * 60 * 60 * 1000));
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _loadMoreSegments() {
    final total = _detail?.transcriptSegments.length ?? 0;
    if (_segmentVisibleCount >= total) return;
    setState(() {
      _segmentVisibleCount = math.min(
        total,
        _segmentVisibleCount + _segmentPageSize,
      );
    });
  }

  Widget _buildUploadBanner(MeetingUploadJob job) {
    final failed = job.phase == MeetingUploadPhase.failed;
    final attaching = job.phase == MeetingUploadPhase.attaching;
    final pending = job.phase == MeetingUploadPhase.pending;
    final uploading = job.phase == MeetingUploadPhase.uploading;
    final label = failed
        ? '录音上传失败'
        : attaching
        ? '正在保存录音...'
        : pending
        ? (job.error != null && job.error!.isNotEmpty ? '录音上传重试中' : '正在准备上传')
        : (job.uploadProgressPercent <= 0 ? '正在准备上传' : '录音后台上传中');
    final detail = failed
        ? (job.error ?? '请检查网络后重试')
        : attaching
        ? '即将完成，请稍候'
        : pending
        ? (job.error != null && job.error!.isNotEmpty
              ? '${job.error} · 系统将自动重试'
              : '正在压缩录音并开始传输')
        : (job.uploadProgressPercent <= 0
              ? '正在压缩录音并开始传输'
              : '当前进度 ${job.uploadProgressPercent}% · 上传完成后将自动继续，您可先使用其他功能');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: failed
            ? DunesColors.resolve(
                context,
                DunesColors.coral,
                role: DunesColorRole.surface,
              ).withValues(alpha: 0.08)
            : DunesColors.resolve(
                context,
                DunesColors.brandPurpleSoft,
                role: DunesColorRole.surface,
              ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: failed
              ? DunesColors.resolve(
                  context,
                  DunesColors.coral,
                  role: DunesColorRole.border,
                ).withValues(alpha: 0.35)
              : DunesColors.resolve(
                  context,
                  DunesColors.borderSoft,
                  role: DunesColorRole.border,
                ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!failed)
            const Padding(
              padding: EdgeInsets.only(top: 2, right: 10),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: DunesTypography.sans(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: failed
                        ? DunesColors.resolve(context, DunesColors.coral)
                        : DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    height: 1.45,
                    context: context,
                  ),
                ),
                if (!failed && !attaching && uploading) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: job.uploadProgressPercent / 100,
                    minHeight: 4,
                    backgroundColor: DunesColors.resolve(
                      context,
                      DunesColors.borderSoft,
                      role: DunesColorRole.surface,
                    ),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      DunesColors.resolve(context, DunesColors.brandPurple),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (failed)
            TextButton(
              onPressed: () =>
                  MeetingUploadCoordinator.instance.retry(job.meetingId),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    final summaryOnly = widget.summaryOnly;
    final readOnly = widget.readOnly;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compactAppBar = !isDesktopCommOnly;
    // 移动端窄屏或放大字体时，把「拆任务」收入右上角更多菜单，避免挤压标题或盖住返回箭头。
    final foldSplitTasksInMenu =
        compactAppBar && (screenWidth < 390 || textScale > 1.1);

    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        titleSpacing: compactAppBar ? 0 : null,
        title: Text(
          summaryOnly ? '会议摘要' : '会议纪要',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (d != null) ...[
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: TurtleAskButton(
                  label: 'AI 分析',
                  compact: true,
                  tooltip: '把本场会议纪要交给 Turtle 深度分析核心结论、风险分歧与行动项',
                  onTap: () => _askTurtleAnalyze(d),
                ),
              ),
            ),
            if (!foldSplitTasksInMenu)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: TurtleAskButton(
                    label: '拆任务',
                    compact: true,
                    tooltip: '把本场会议纪要交给 Turtle 提炼待办并生成千机任务',
                    onTap: () => _askTurtleSplitTasks(d),
                  ),
                ),
              ),
          ],
          if (compactAppBar)
            _buildAppDetailMenu(
              d,
              readOnly,
              summaryOnly: summaryOnly,
              includeSplitTasks: foldSplitTasksInMenu,
            )
          else if (!summaryOnly) ...[
            if (d != null && MeetingMinutesExport.canExport(d)) ...[
              IconButton(
                onPressed: (_forwarding || _savingToDrive)
                    ? null
                    : _saveMeetingToDrive,
                icon: _savingToDrive
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _driveSaved
                            ? Icons.folder_copy_outlined
                            : Icons.folder_shared_outlined,
                      ),
                tooltip: _driveSaved ? '再次存入微盘' : '存入微盘',
              ),
              IconButton(
                onPressed: (_forwarding || _savingToDrive)
                    ? null
                    : _forwardMeetingMinutes,
                icon: _forwarding
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.forward_outlined),
                tooltip: '转发',
              ),
            ],
            if (_canRenameTitle(d))
              IconButton(
                onPressed: _detailActionsBusy
                    ? null
                    : () => unawaited(_renameMeeting()),
                icon: _renaming
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.drive_file_rename_outline),
                tooltip: '修改名称',
              ),
            if (!readOnly)
              IconButton(
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: '删除',
              ),
          ],
          if (isDesktopCommOnly &&
              summaryOnly &&
              d != null &&
              MeetingMinutesExport.canExport(d)) ...[
            IconButton(
              onPressed: (_savingToDrive || _uploadingSummaryToKb)
                  ? null
                  : _saveMeetingToDrive,
              icon: _savingToDrive
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _driveSaved
                          ? Icons.folder_copy_outlined
                          : Icons.folder_shared_outlined,
                    ),
              tooltip: _driveSaved ? '再次存入微盘' : '存入微盘',
            ),
            IconButton(
              tooltip: _kbUploaded
                  ? (_isKbUploadStale(d) ? '更新我的知识库' : '重新存入知识库')
                  : '存入我的知识库',
              onPressed: (_uploadingSummaryToKb || _savingToDrive)
                  ? null
                  : _confirmUploadSummaryToKb,
              icon: _uploadingSummaryToKb
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _isKbUploadStale(d)
                          ? Icons.cloud_sync_outlined
                          : _kbUploaded
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_upload_outlined,
                    ),
            ),
            IconButton(
              tooltip: '打开',
              onPressed:
                  (_savingToDrive ||
                      _uploadingSummaryToKb ||
                      _downloadingAudio ||
                      _forwarding)
                  ? null
                  : _openSummaryWithOtherApp,
              icon: const Icon(Icons.open_in_new_rounded),
            ),
            PopupMenuButton<MeetingExportFormat>(
              tooltip: '下载',
              icon: const Icon(Icons.download_outlined),
              onSelected: _exportSummary,
              itemBuilder: (ctx) => [
                for (final format in MeetingExportFormat.values)
                  PopupMenuItem(
                    value: format,
                    child: Text('下载 ${format.label}'),
                  ),
              ],
            ),
          ],
          if (isDesktopCommOnly)
            IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (d != null &&
                  d.summary.trim().isNotEmpty &&
                  widget.session.effectiveTurtleAccess &&
                  !widget.session.isExternalUser)
                TurtleNudgeStrip(
                  message: '会议行动项太多？一键批量拆成千机任务',
                  actionLabel: '批量拆任务',
                  onAction: () {
                    final summaryText = _summaryDisplayMarkdown(d, includeMeta: true);
                    final prompt = StringBuffer()
                      ..writeln('【沙丘会议纪要上下文】')
                      ..writeln('会议标题：${d.title}')
                      ..writeln('会议 ID：${widget.meetingId}')
                      ..writeln('会议摘要：')
                      ..writeln(
                        summaryText,
                      )
                      ..writeln(
                        '\n请帮我提炼本场会议的核心结论与全部行动项，并优先调用 dunes_task_batch_create_draft（仅使用原文明确的负责人、截止日与优先级，缺失项留空待确认，无行动项时不调用工具）一次性生成可勾选的「批量创建千机任务」待确认清单。',
                      );
                    TurtleBridge.instance.ask(
                      context,
                      TurtleContextRequest(
                        source: 'meeting', objectKey:'${widget.meetingId}', autoSend:true,batchTasks:true,
                        title: '会议拆任务 · ${d.title}',
                        prompt: prompt.toString(),
                      ),
                    );
                  },
                ),
              Expanded(child: _buildBody(d)),
            ],
          ),
          if (_downloadingAudio || _forwarding || _savingToDrive)
            _buildDownloadOverlay(),
        ],
      ),
      bottomNavigationBar: (!isDesktopCommOnly &&
              d != null &&
              MeetingMinutesExport.canExport(d))
          ? _buildMobileQuickActionBar(d)
          : null,
    );
  }

  Future<void> _copyMeetingSummary(NativeMeetingDetail d) async {
    final text = _summaryDisplayMarkdown(d, includeMeta: true).trim();
    if (text.isEmpty) {
      showDunesToast(context, '暂无可复制的会议纪要');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    showDunesToast(context, '已复制会议纪要');
  }

  void _jumpToDetailSection(int idx) {
    HapticFeedback.selectionClick();
    final needsExpand = idx == 2 && !_transcriptExpanded;
    setState(() {
      _activeSectionIdx = idx;
      if (needsExpand) {
        _transcriptExpanded = true;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_detailScrollController.hasClients) return;
      final key = switch (idx) {
        0 => _summarySectionKey,
        1 => _tasksSectionKey,
        _ => _transcriptSectionKey,
      };
      if (idx == 1 && _sectionHeight(_tasksSectionKey) <= 1) {
        showDunesToast(context, '当前会议暂无任务建议');
      }
      final deltaY = _sectionRelativeTop(key);
      if (deltaY == null) return;
      final pos = _detailScrollController.position;
      final targetOffset = (_detailScrollController.offset + deltaY - 12).clamp(
        0.0,
        pos.maxScrollExtent,
      );
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260);
      _programmaticScrolling = true;
      if (duration == Duration.zero) {
        _detailScrollController.jumpTo(targetOffset);
        _programmaticScrolling = false;
      } else {
        _detailScrollController
            .animateTo(
              targetOffset,
              duration: duration,
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              _programmaticScrolling = false;
            });
      }
    });
  }

  Widget _buildStickySectionBar(NativeMeetingDetail d, bool readOnly) {
    final items = <(int, String)>[
      (0, '会议摘要'),
      if (!readOnly) (1, '任务建议'),
      (2, d.transcriptSegments.isEmpty ? '逐句转写' : '逐句转写 (${d.transcriptSegments.length})'),
    ];
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final muted = DunesColors.resolve(context, DunesColors.text2);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: border, width: 0.6)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _jumpToDetailSection(items[i].$1),
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: _activeSectionIdx == items[i].$1
                        ? accentSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    items[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      fontSize: 12.5,
                      fontWeight: _activeSectionIdx == items[i].$1
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: _activeSectionIdx == items[i].$1 ? accent : muted,
                      context: context,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileQuickActionBar(NativeMeetingDetail d) {
    final busy = _forwarding || _savingToDrive;
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final text = DunesColors.resolve(context, DunesColors.text);

    Widget btn({
      required IconData icon,
      required String label,
      required VoidCallback? onTap,
      bool primary = false,
    }) {
      return Expanded(
        child: Material(
          color: primary
              ? accent
              : DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: primary ? Colors.white : text),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: DunesTypography.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: primary ? Colors.white : text,
                      context: context,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          color: bg,
          border: Border(top: BorderSide(color: border, width: 0.6)),
        ),
        child: Row(
          children: [
            btn(
              icon: Icons.copy_rounded,
              label: '复制纪要',
              onTap: () => unawaited(_copyMeetingSummary(d)),
            ),
            const SizedBox(width: 8),
            btn(
              icon: Icons.folder_shared_outlined,
              label: _driveSaved ? '再存微盘' : '存微盘',
              onTap: busy ? null : _saveMeetingToDrive,
            ),
            const SizedBox(width: 8),
            btn(
              icon: Icons.forward_to_inbox_rounded,
              label: '转发群聊',
              primary: true,
              onTap: busy ? null : _forwardMeetingMinutes,
            ),
          ],
        ),
      ),
    );
  }

  bool get _detailActionsBusy =>
      _forwarding ||
      _savingToDrive ||
      _downloadingAudio ||
      _uploadingSummaryToKb ||
      _renaming;

  bool _canRenameTitle(NativeMeetingDetail? detail) {
    if (widget.summaryOnly || widget.readOnly || detail == null) return false;
    final ownerId = detail.organizerUserId;
    return ownerId != null && ownerId > 0 && ownerId == widget.session.userId;
  }

  void _askTurtleAnalyze(NativeMeetingDetail d) {
    final summaryText = _summaryDisplayMarkdown(d, includeMeta: true);
    final prompt = StringBuffer()
      ..writeln('【沙丘会议纪要上下文】')
      ..writeln('会议标题：${d.title}')
      ..writeln('会议 ID：${widget.meetingId}');
    if (summaryText.isNotEmpty) {
      prompt
        ..writeln('会议摘要：')
        ..writeln(summaryText);
    } else {
      prompt.writeln(
        '（未附带摘要正文，请先调用 dunes_meeting_get_detail(meetingId: ${widget.meetingId}) 读取完整纪要。）',
      );
    }
    prompt.writeln(
      '\n请帮我对这份会议纪要进行深度 AI 分析：\n'
      '1）核心议题与关键结论；\n'
      '2）已达成的决策与待确认的分歧/风险点；\n'
      '3）行动项清单（明确负责人与时间节点，若我后续需要建千机任务再调用建任务工具）。',
    );
    TurtleBridge.instance.ask(
      context,
      TurtleContextRequest(
        source: 'meeting',
        objectKey: '${widget.meetingId}',
        autoSend: true,
        title: 'AI 分析 · ${d.title}',
        prompt: prompt.toString(),
      ),
    );
  }

  void _askTurtleSplitTasks(NativeMeetingDetail d) {
    final summaryText = _summaryDisplayMarkdown(d, includeMeta: true);
    final prompt = StringBuffer()
      ..writeln('【沙丘会议纪要上下文】')
      ..writeln('会议标题：${d.title}')
      ..writeln('会议 ID：${widget.meetingId}');
    if (summaryText.isNotEmpty) {
      prompt
        ..writeln('会议摘要：')
        ..writeln(summaryText);
    }
    prompt.writeln(
      '\n请帮我提炼本场会议的核心结论与全部行动项，并优先调用 dunes_task_batch_create_draft（仅使用原文明确的负责人、截止日与优先级，缺失项留空待确认，无行动项时不调用工具）一次性生成可勾选的「批量创建千机任务」待确认清单。',
    );
    TurtleBridge.instance.ask(
      context,
      TurtleContextRequest(
        source: 'meeting',
        objectKey: '${widget.meetingId}',
        autoSend: true,
        batchTasks: true,
        title: '会议拆任务 · ${d.title}',
        prompt: prompt.toString(),
      ),
    );
  }

  Widget _buildAppDetailMenu(
    NativeMeetingDetail? d,
    bool readOnly, {
    required bool summaryOnly,
    bool includeSplitTasks = false,
  }) {
    final canExport = d != null && MeetingMinutesExport.canExport(d);
    final busy = _detailActionsBusy;
    final showSplitTasks =
        includeSplitTasks &&
        d != null &&
        kEnableTurtleQuickAsk &&
        widget.session.effectiveTurtleAccess;
    return PopupMenuButton<_MeetingBarAction>(
      tooltip: '更多',
      icon: const Icon(Icons.more_vert),
      onSelected: (action) {
        switch (action) {
          case _MeetingBarAction.splitTasks:
            if (d != null) _askTurtleSplitTasks(d);
          case _MeetingBarAction.openExternal:
            unawaited(_openSummaryWithOtherApp());
          case _MeetingBarAction.forward:
            unawaited(_forwardMeetingMinutes());
          case _MeetingBarAction.saveDrive:
            unawaited(_saveMeetingToDrive());
          case _MeetingBarAction.uploadKb:
            unawaited(_confirmUploadSummaryToKb());
          case _MeetingBarAction.exportMarkdown:
            unawaited(_exportSummary(MeetingExportFormat.markdown));
          case _MeetingBarAction.exportPlainText:
            unawaited(_exportSummary(MeetingExportFormat.plainText));
          case _MeetingBarAction.exportPdf:
            unawaited(_exportSummary(MeetingExportFormat.pdf));
          case _MeetingBarAction.rename:
            unawaited(_renameMeeting());
          case _MeetingBarAction.refresh:
            unawaited(_load());
          case _MeetingBarAction.delete:
            unawaited(_delete());
        }
      },
      itemBuilder: (context) => [
        if (showSplitTasks)
          _detailMenuItem(
            value: _MeetingBarAction.splitTasks,
            icon: Icons.auto_awesome_rounded,
            label: '拆任务',
          ),
        if (canExport) ...[
          _detailMenuItem(
            value: _MeetingBarAction.openExternal,
            icon: Icons.open_in_new_rounded,
            label: '用其他应用打开',
            enabled: !busy,
          ),
          if (!summaryOnly)
            _detailMenuItem(
              value: _MeetingBarAction.forward,
              icon: Icons.forward_outlined,
              label: '转发',
              enabled: !busy,
            ),
          _detailMenuItem(
            value: _MeetingBarAction.saveDrive,
            icon: _driveSaved
                ? Icons.folder_copy_outlined
                : Icons.folder_shared_outlined,
            label: _driveSaved ? '再次存入微盘' : '存入微盘',
            enabled: !busy,
          ),
          if (summaryOnly) ...[
            _detailMenuItem(
              value: _MeetingBarAction.uploadKb,
              icon: _isKbUploadStale(d)
                  ? Icons.cloud_sync_outlined
                  : _kbUploaded
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_upload_outlined,
              label: _kbUploaded
                  ? (_isKbUploadStale(d) ? '更新我的知识库' : '重新存入知识库')
                  : '存入我的知识库',
              enabled: !busy,
            ),
            _detailMenuItem(
              value: _MeetingBarAction.exportMarkdown,
              icon: Icons.download_outlined,
              label: '下载 Markdown',
              enabled: !busy,
            ),
            _detailMenuItem(
              value: _MeetingBarAction.exportPlainText,
              icon: Icons.download_outlined,
              label: '下载 文本',
              enabled: !busy,
            ),
            _detailMenuItem(
              value: _MeetingBarAction.exportPdf,
              icon: Icons.download_outlined,
              label: '下载 PDF',
              enabled: !busy,
            ),
          ],
        ],
        if (!summaryOnly && _canRenameTitle(d))
          _detailMenuItem(
            value: _MeetingBarAction.rename,
            icon: Icons.drive_file_rename_outline,
            label: '修改名称',
            enabled: !busy,
          ),
        _detailMenuItem(
          value: _MeetingBarAction.refresh,
          icon: Icons.refresh_rounded,
          label: '刷新',
        ),
        if (!summaryOnly && !readOnly) ...[
          const PopupMenuDivider(),
          _detailMenuItem(
            value: _MeetingBarAction.delete,
            icon: Icons.delete_outline_rounded,
            label: '删除',
            enabled: !busy,
            danger: true,
          ),
        ],
      ],
    );
  }

  PopupMenuItem<_MeetingBarAction> _detailMenuItem({
    required _MeetingBarAction value,
    required IconData icon,
    required String label,
    bool enabled = true,
    bool danger = false,
  }) {
    final color = !enabled
        ? DunesColors.resolve(context, DunesColors.text3)
        : danger
        ? DunesColors.resolve(context, DunesColors.coral)
        : DunesColors.resolve(context, DunesColors.text);
    return PopupMenuItem<_MeetingBarAction>(
      value: value,
      enabled: enabled,
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: DunesColors.resolveNullable(context, color),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              color: DunesColors.resolveNullable(context, color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(NativeMeetingDetail? d) {
    final summaryOnly = widget.summaryOnly;
    final readOnly = widget.readOnly;
    if (_loading && d == null) {
      return const DunesListSkeleton(itemCount: 4);
    }
    if (_error != null && d == null) return _buildErrorState();
    if (d == null) return _buildEmptyState();
    final listView = Scrollbar(
      key: _scrollViewportKey,
      controller: _detailScrollController,
      thumbVisibility: isDesktopCommOnly,
      child: SingleChildScrollView(
        controller: _detailScrollController,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          isDesktopCommOnly ? 40 : 100,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          if (!summaryOnly) ...[
            if (MeetingUploadCoordinator.instance.jobForMeeting(d.meetingId)
                case final job?)
              _buildUploadBanner(job),
            _buildHero(d),
            const SizedBox(height: 12),
            if (d.audioPlayUrl.isNotEmpty ||
                d.audioObjectKey.isNotEmpty) ...[
              _buildAudioCard(),
              const SizedBox(height: 12),
            ],
          ],
          KeyedSubtree(
            key: _summarySectionKey,
            child: _buildSection(
              title: '会议摘要',
              icon: Icons.auto_awesome_outlined,
              trailing: summaryOnly || readOnly
                  ? (summaryOnly
                        // AppBar 已提供「存入我的知识库」与下载，避免重复入口。
                        ? null
                        : _buildSummaryExportMenu(d))
                  : _buildSummarySectionTrailing(d),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_summaryDisplayMarkdown(
                    d,
                    includeMeta: summaryOnly,
                  ).isNotEmpty)
                    MeetingMinutesMarkdown(
                      markdown: _summaryDisplayMarkdown(
                        d,
                        includeMeta: summaryOnly,
                      ),
                    )
                  else
                    Text(
                      _summaryText(d),
                      style: DunesTypography.sans(
                        fontSize: 14,
                        color: d.status.toUpperCase() == 'DRAFT'
                            ? DunesColors.resolve(
                                context,
                                DunesColors.brandPurpleDeep,
                              )
                            : DunesColors.resolve(context, DunesColors.text2),
                        height: 1.7,
                        context: context,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!summaryOnly &&
              !readOnly &&
              d.organizerUserId == widget.session.userId)
            MeetingDirectionFollowup(
              session: widget.session,
              meetingId: d.meetingId,
              summary: d.summary,
            )
          else if (!summaryOnly)
            MeetingDirectionSummary(summary: d.summary),
          // 任务建议与联动：组织者可见（非组织者拿到空数据，整块不渲染）
          if (!summaryOnly && !readOnly)
            KeyedSubtree(
              key: _tasksSectionKey,
              child: MeetingTaskSuggestionsSection(
                session: widget.session,
                meetingId: d.meetingId,
                canLinkTasks: d.organizerUserId == widget.session.userId,
                meeting: d,
              ),
            ),
          if (!summaryOnly) ...[
            const SizedBox(height: 14),
            KeyedSubtree(
              key: _transcriptSectionKey,
              child: _buildTranscriptSection(d),
            ),
            const SizedBox(height: 18),
            if (!readOnly && _isDraftWithAudio(d)) ...[
              FilledButton.icon(
                onPressed: _startingTranscription
                    ? null
                    : _startTranscriptionFromDraft,
                icon: _startingTranscription
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: DunesColors.resolve(context, Colors.white),
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(
                  _startingTranscription ? '启动中...' : '开始转写并生成纪要',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: DunesColors.resolve(
                    context,
                    DunesColors.brandPurple,
                    role: DunesColorRole.surface,
                  ),
                  foregroundColor: DunesColors.resolve(
                    context,
                    Colors.white,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (!readOnly && _canRegenerate(d)) ...[
              OutlinedButton.icon(
                onPressed: _regenerating ? null : _regenerate,
                icon: _regenerating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
                label: Text(_regenerating ? '处理中...' : _regenerateLabel(d)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: DunesColors.resolve(
                    context,
                    DunesColors.brandPurpleDeep,
                  ),
                  side: BorderSide(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.brandPurpleLine,
                      role: DunesColorRole.border,
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ],
        ),
      ),
    );
    if (summaryOnly) return listView;
    return Column(
      children: [
        _buildStickySectionBar(d, readOnly),
        Expanded(child: listView),
      ],
    );
  }

  Widget _buildTranscriptSection(NativeMeetingDetail d) {
    final hasAudio =
        d.audioPlayUrl.isNotEmpty || d.audioObjectKey.isNotEmpty;
    final query = _transcriptSearch.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? d.transcriptSegments
        : d.transcriptSegments
              .where(
                (seg) =>
                    seg.text.toLowerCase().contains(query) ||
                    seg.speaker.toLowerCase().contains(query),
              )
              .toList(growable: false);
    final visibleSegments = query.isEmpty
        ? filtered.take(_segmentVisibleCount).toList(growable: false)
        : filtered;

    return _buildSection(
      title: d.transcriptSegments.isEmpty
          ? '原始逐句转写'
          : '原始逐句转写 (${d.transcriptSegments.length})',
      icon: Icons.article_outlined,
      trailing: d.transcriptSegments.isNotEmpty
          ? TextButton.icon(
              onPressed: () {
                setState(() => _transcriptExpanded = !_transcriptExpanded);
              },
              icon: Icon(
                _transcriptExpanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 18,
              ),
              label: Text(_transcriptExpanded ? '收起' : '展开'),
            )
          : null,
      child: d.transcriptSegments.isEmpty
          ? Text(
              _transcriptEmptyText(d),
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            )
          : !_transcriptExpanded
          ? InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _transcriptExpanded = true),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.bgSoft,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '共 ${d.transcriptSegments.length} 条逐句转写，点击展开查看${hasAudio ? '（支持点击时间点跳播录音）' : ''}',
                        style: DunesTypography.sans(
                          fontSize: 12.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.transcriptSegments.length > 5) ...[
                  SizedBox(
                    height: 36,
                    child: TextField(
                      controller: _transcriptSearch,
                      onChanged: (_) => setState(() {}),
                      style: DunesTypography.sans(
                        fontSize: 12.5,
                        color: DunesColors.resolve(context, DunesColors.text),
                        context: context,
                      ),
                      decoration: InputDecoration(
                        hintText: '搜索发言人或原话…',
                        hintStyle: DunesTypography.sans(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 16,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.close_rounded, size: 15),
                                onPressed: () {
                                  _transcriptSearch.clear();
                                  setState(() {});
                                },
                              ),
                        filled: true,
                        fillColor: DunesColors.resolve(
                          context,
                          DunesColors.bgSoft,
                          role: DunesColorRole.surface,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (visibleSegments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '未找到包含「${_transcriptSearch.text.trim()}」的转写内容',
                      style: DunesTypography.sans(
                        fontSize: 12.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                  )
                else
                  StreamBuilder<Duration>(
                    stream: _player.positionStream,
                    builder: (context, posSnap) {
                      final posMs = (posSnap.data ?? Duration.zero)
                          .inMilliseconds;
                      final playingOrSeeked = posMs > 0 || _player.playing;
                      return Column(
                        children: [
                          for (final seg in visibleSegments)
                            _buildTranscriptSegmentRow(
                              seg,
                              hasAudio: hasAudio,
                              isActive:
                                  playingOrSeeked &&
                                  posMs >= seg.startMs &&
                                  (seg.endMs <= seg.startMs ||
                                      posMs <= seg.endMs),
                            ),
                        ],
                      );
                    },
                  ),
                if (query.isEmpty &&
                    _segmentVisibleCount < d.transcriptSegments.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: _loadMoreSegments,
                      icon: const Icon(Icons.expand_more_rounded, size: 18),
                      label: Text(
                        '加载更多（$_segmentVisibleCount/${d.transcriptSegments.length}）',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildTranscriptSegmentRow(
    NativeTranscriptSegment seg, {
    required bool hasAudio,
    required bool isActive,
  }) {
    final speaker = seg.speaker.trim().isEmpty ? '发言人' : seg.speaker.trim();
    final speakerColor = _speakerColor(speaker);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      decoration: BoxDecoration(
        color: isActive
            ? DunesColors.resolve(
                context,
                DunesColors.brandPurpleSoft,
                role: DunesColorRole.surface,
              )
            : DunesColors.resolve(
                context,
                DunesColors.bgSoft,
                role: DunesColorRole.surface,
              ),
        borderRadius: BorderRadius.circular(10),
        border: isActive
            ? Border.all(color: accent.withValues(alpha: 0.45))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    speakerColor.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  speaker,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: speakerColor,
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: hasAudio ? () => unawaited(_seekAndPlay(seg.startMs)) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasAudio) ...[
                        Icon(
                          isActive
                              ? Icons.volume_up_rounded
                              : Icons.play_arrow_rounded,
                          size: 13,
                          color: isActive
                              ? accent
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                        const SizedBox(width: 2),
                      ],
                      Text(
                        _formatMillis(seg.startMs),
                        style: DunesTypography.mono(
                          fontSize: 11,
                          color: isActive
                              ? accent
                              : DunesColors.resolve(context, DunesColors.text3),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            seg.text,
            style: DunesTypography.sans(
              fontSize: 13.5,
              color: DunesColors.resolve(context, DunesColors.text2),
              height: 1.55,
              context: context,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadOverlay() {
    final label = _downloadLabel ?? '下载中';
    final hasProgress = _downloadProgress > 0;
    final pct = (_downloadProgress * 100).round();
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: DunesColors.resolve(
            context,
            Colors.black26,
            role: DunesColorRole.surface,
          ),
          alignment: Alignment.center,
          child: Container(
            width: 240,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: DunesColors.resolve(
                context,
                const Color(0xE61F2421),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hasProgress ? '$label  $pct%' : '$label…',
                  style: TextStyle(
                    color: DunesColors.resolve(context, Colors.white),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: hasProgress ? _downloadProgress : null,
                    minHeight: 6,
                    backgroundColor: DunesColors.resolve(
                      context,
                      Colors.white24,
                      role: DunesColorRole.surface,
                    ),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      DunesColors.resolve(context, DunesColors.brandPurpleLine),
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

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_note_outlined,
              size: 48,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无会议详情',
              style: DunesTypography.sans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '请返回列表重新进入，或下拉刷新重试',
              textAlign: TextAlign.center,
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              style: FilledButton.styleFrom(
                backgroundColor: DunesColors.resolve(
                  context,
                  DunesColors.brandPurple,
                  role: DunesColorRole.surface,
                ),
                foregroundColor: DunesColors.resolve(context, Colors.white),
              ),
              child: const Text('重新加载'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: DunesColors.resolve(context, DunesColors.coral),
            ),
            const SizedBox(height: 12),
            Text(
              '加载会议详情失败',
              style: DunesTypography.sans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? '',
              textAlign: TextAlign.center,
              style: DunesTypography.sans(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              style: FilledButton.styleFrom(
                backgroundColor: DunesColors.resolve(
                  context,
                  DunesColors.brandPurple,
                  role: DunesColorRole.surface,
                ),
                foregroundColor: DunesColors.resolve(context, Colors.white),
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(NativeMeetingDetail? d) {
    final status = d?.status ?? '';
    final upperStatus = status.toUpperCase();
    final statusColor = _statusColor(status);
    final isProcessing =
        upperStatus == 'TRANSCRIBING' || upperStatus == 'GENERATING';
    final showProgress =
        isProcessing &&
        (d?.asrProgress ?? 0) > 0 &&
        (d?.asrProgress ?? 0) < 100;
    final durationSecs = d?.audioDurationSeconds ?? 0;
    final hasKb = d != null && (_kbUploaded || _isKbUploadStale(d));
    final kbStale = d != null && _isKbUploadStale(d);
    final kbColor = kbStale
        ? DunesColors.resolve(context, DunesColors.brandPurpleDeep)
        : DunesColors.resolve(context, DunesColors.readReceipt);
    final muted = DunesColors.resolve(context, DunesColors.text3);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  d?.title.isNotEmpty == true ? d!.title : '未命名会议',
                  style: DunesTypography.sans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.text),
                    height: 1.35,
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    statusColor.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _statusLabel(status),
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    context: context,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.schedule_rounded, size: 13.5, color: muted),
                  const SizedBox(width: 4),
                  Text(
                    d?.displayTime ?? '未设置时间',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      color: muted,
                      context: context,
                    ),
                  ),
                ],
              ),
              if (durationSecs > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.graphic_eq_rounded, size: 13.5, color: muted),
                    const SizedBox(width: 4),
                    Text(
                      _formatDuration(Duration(seconds: durationSecs)),
                      style: DunesTypography.mono(
                        fontSize: 11.5,
                        color: muted,
                        context: context,
                      ),
                    ),
                  ],
                ),
              if (hasKb)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      kbColor.withValues(alpha: 0.10),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        kbStale
                            ? Icons.cloud_sync_outlined
                            : Icons.cloud_done_outlined,
                        size: 12.5,
                        color: kbColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        kbStale ? '知识库待更新' : '已同步知识库',
                        style: DunesTypography.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: kbColor,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (d!.asrProgress.clamp(0, 100)) / 100,
                      minHeight: 5,
                      backgroundColor: DunesColors.resolve(
                        context,
                        DunesColors.bgSoft,
                        role: DunesColorRole.surface,
                      ),
                      color: statusColor,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '转写进度 ${d.asrProgress}%',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: statusColor,
                    context: context,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAudioCard() {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        children: [
          StreamBuilder<PlayerState>(
            stream: _player.playerStateStream,
            builder: (context, snapshot) {
              final playing = snapshot.data?.playing ?? false;
              return Material(
                color: DunesColors.resolve(
                  context,
                  DunesColors.brandPurple,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _playAudio,
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: DunesColors.resolve(context, Colors.white),
                      size: 22,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: StreamBuilder<Duration?>(
              stream: _player.durationStream,
              builder: (context, snapshot) {
                final detail = _detail;
                final fallbackTotal = Duration(
                  seconds: (detail?.audioDurationSeconds ?? 0).clamp(
                    0,
                    24 * 60 * 60,
                  ),
                );
                final total =
                    (snapshot.data ?? _player.duration ?? fallbackTotal);
                final totalMs = total.inMilliseconds;
                return StreamBuilder<Duration>(
                  stream: _player.positionStream,
                  builder: (context, posSnap) {
                    final position = posSnap.data ?? Duration.zero;
                    final posMs = position.inMilliseconds.clamp(
                      0,
                      totalMs > 0 ? totalMs : 0,
                    );
                    return Row(
                      children: [
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3.5,
                              activeTrackColor: accent,
                              inactiveTrackColor: DunesColors.resolve(
                                context,
                                DunesColors.borderSoft,
                                role: DunesColorRole.surface,
                              ),
                              thumbColor: accent,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                            ),
                            child: Slider(
                              value: posMs.toDouble(),
                              min: 0,
                              max: totalMs > 0 ? totalMs.toDouble() : 1,
                              onChanged: totalMs > 0
                                  ? (v) => _player.seek(
                                      Duration(milliseconds: v.round()),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_formatDuration(position)} / ${_formatDuration(total)}',
                          style: DunesTypography.mono(
                            fontSize: 11.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                            context: context,
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _downloadingAudio ? null : _downloadAudio,
            icon: const Icon(Icons.download_rounded, size: 20),
            color: accent,
            tooltip: '下载录音',
          ),
        ],
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required IconData icon,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: DunesColors.resolve(context, DunesColors.brandPurple),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: DunesTypography.sans(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              trailing ?? const SizedBox.shrink(),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/org_folder_bar.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../auth/auth_session.dart';
import '../chat/chat_file_upload_coordinator.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../drive/chat_save_to_drive.dart';
import '../drive/native_drive_service.dart';
import '../kb/kb_upload_coordinator.dart';
import '../kb/native_kb_service.dart';
import '../shell/dunes_toast.dart';
import 'external_share_service.dart';

bool _intakeSheetOpen = false;

/// 统一的外部文件/文本接收弹窗（来自微信「用其他应用打开 / 系统分享」）。
///
/// 支持：
/// - 勾选「同时收入知识库」（可与发 IM / 存微盘并行执行）
/// - 去向：发送到沙丘聊天、存入沙丘微盘、仅收入知识库、交给 Turtle 分析
Future<void> showExternalShareIntakeSheet({
  required BuildContext context,
  required AuthSession session,
  required SharedIncomingPayload payload,
}) async {
  if (payload.isEmpty || _intakeSheetOpen) return;
  _intakeSheetOpen = true;
  try {
    final result = await showModalBottomSheet<_IntakeSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ExternalShareIntakeSheet(
        session: session,
        payload: payload,
      ),
    );
    if (result == null || !context.mounted) return;
    await _executeIntakeAction(
      context: context,
      session: session,
      payload: payload,
      selection: result,
    );
  } finally {
    _intakeSheetOpen = false;
  }
}

enum _IntakeTarget { im, drive, kbOnly, turtle }

class _IntakeSelection {
  const _IntakeSelection({
    required this.target,
    required this.alsoIngestKb,
    this.kbFolderId,
    this.kbFolderName,
  });

  final _IntakeTarget target;
  final bool alsoIngestKb;
  final int? kbFolderId;
  final String? kbFolderName;
}

class _ExternalShareIntakeSheet extends StatefulWidget {
  const _ExternalShareIntakeSheet({
    required this.session,
    required this.payload,
  });

  final AuthSession session;
  final SharedIncomingPayload payload;

  @override
  State<_ExternalShareIntakeSheet> createState() =>
      _ExternalShareIntakeSheetState();
}

class _ExternalShareIntakeSheetState extends State<_ExternalShareIntakeSheet> {
  bool _alsoIngestKb = false;
  List<OrgFolderItem> _kbFolders = const <OrgFolderItem>[];
  bool _loadingKbFolders = false;
  int? _selectedKbFolderId;
  String? _selectedKbFolderName;

  bool get _canUseKb => !widget.session.isExternalUser;
  bool get _canUseTurtle =>
      !widget.session.isExternalUser && widget.session.effectiveTurtleAccess;

  @override
  void initState() {
    super.initState();
    if (_canUseKb) {
      unawaited(_loadKbFolders());
    }
  }

  Future<void> _loadKbFolders() async {
    setState(() => _loadingKbFolders = true);
    final kb = NativeKbService(session: widget.session);
    try {
      final list = await kb.listFolders();
      if (!mounted) return;
      setState(() {
        _kbFolders = list;
        _loadingKbFolders = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingKbFolders = false);
    } finally {
      kb.close();
    }
  }

  void _pickTarget(_IntakeTarget target) {
    Navigator.of(context).pop(
      _IntakeSelection(
        target: target,
        alsoIngestKb: target == _IntakeTarget.kbOnly ? true : _alsoIngestKb,
        kbFolderId: _selectedKbFolderId,
        kbFolderName: _selectedKbFolderName,
      ),
    );
  }

  Future<void> _pickKbFolder() async {
    if (_kbFolders.isEmpty) return;
    final picked = await showModalBottomSheet<OrgFolderItem?>(
      context: context,
      useSafeArea: true,
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: DunesColors.resolve(context, DunesColors.border),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '选择知识库目录',
              style: DunesTypography.sans(
                context: ctx,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded),
                    title: const Text('默认根目录'),
                    trailing: _selectedKbFolderId == null
                        ? Icon(
                            Icons.check_rounded,
                            color: DunesColors.resolve(ctx, DunesColors.accent),
                          )
                        : null,
                    onTap: () => Navigator.of(ctx).pop(
                      const OrgFolderItem(id: -1, name: '默认根目录'),
                    ),
                  ),
                  for (final f in _kbFolders)
                    ListTile(
                      leading: const Icon(Icons.folder_rounded),
                      title: Text(f.name),
                      trailing: _selectedKbFolderId == f.id
                          ? Icon(
                              Icons.check_rounded,
                              color: DunesColors.resolve(
                                ctx,
                                DunesColors.accent,
                              ),
                            )
                          : null,
                      onTap: () => Navigator.of(ctx).pop(f),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.id < 0) {
        _selectedKbFolderId = null;
        _selectedKbFolderName = null;
      } else {
        _selectedKbFolderId = picked.id;
        _selectedKbFolderName = picked.name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = DunesColors.resolve(
      context,
      DunesColors.bgApp,
      role: DunesColorRole.surface,
    );
    final surface2 = DunesColors.resolve(
      context,
      DunesColors.bgSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(context, DunesColors.border);
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);
    final accent = DunesColors.resolve(context, DunesColors.accent);
    final files = widget.payload.files;
    final sharedText = widget.payload.text;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  files.isNotEmpty
                      ? '选择发送位置（共 ${files.length} 个文件）'
                      : '选择外部文本去向',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: text,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, color: text2, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 精简文件/文本预览条
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border.withValues(alpha: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final f in files.take(2)) ...[
                  _FilePreviewRow(file: f),
                  if (f != files.take(2).last) const SizedBox(height: 8),
                ],
                if (files.length > 2) ...[
                  const SizedBox(height: 5),
                  Text(
                    '等共 ${files.length} 个文件',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11.5,
                      color: text2,
                    ),
                  ),
                ],
                if (sharedText.isNotEmpty) ...[
                  if (files.isNotEmpty) const Divider(height: 14),
                  Text(
                    sharedText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      color: text,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          // 一排清晰快捷宫格（高度紧凑、一步直达）
          Row(
            children: [
              Expanded(
                child: _GridActionButton(
                  icon: Icons.chat_bubble_rounded,
                  color: const Color(0xFF07C160),
                  label: '发给联系人',
                  onTap: () => _pickTarget(_IntakeTarget.im),
                ),
              ),
              if (files.isNotEmpty)
                Expanded(
                  child: _GridActionButton(
                    icon: Icons.cloud_upload_rounded,
                    color: const Color(0xFF2563EB),
                    label: '存微盘',
                    onTap: () => _pickTarget(_IntakeTarget.drive),
                  ),
                ),
              if (_canUseKb)
                Expanded(
                  child: _GridActionButton(
                    icon: Icons.library_books_rounded,
                    color: const Color(0xFF7045B2),
                    label: '收入知识库',
                    onTap: () => _pickTarget(_IntakeTarget.kbOnly),
                  ),
                ),
              if (_canUseTurtle)
                Expanded(
                  child: _GridActionButton(
                    icon: Icons.auto_awesome_rounded,
                    color: const Color(0xFFD97706),
                    label: '问 Turtle',
                    onTap: () => _pickTarget(_IntakeTarget.turtle),
                  ),
                ),
            ],
          ),
          // 底部轻量一行复选框：发聊天/存微盘时可选顺便入库
          if (_canUseKb) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: border.withValues(alpha: 0.55)),
            const SizedBox(height: 8),
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _alsoIngestKb = !_alsoIngestKb),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: _alsoIngestKb,
                          activeColor: accent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          ),
                          onChanged: (v) =>
                              setState(() => _alsoIngestKb = v ?? false),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '发聊天/存微盘时同时收入知识库',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12.5,
                          color: _alsoIngestKb ? text : text2,
                          fontWeight: _alsoIngestKb
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (_kbFolders.isNotEmpty)
                  GestureDetector(
                    onTap: _pickKbFolder,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _selectedKbFolderName ?? '默认目录',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 11.5,
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 14,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_loadingKbFolders)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: text2,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FilePreviewRow extends StatelessWidget {
  const _FilePreviewRow({required this.file});

  final SharedIncomingFile file;

  @override
  Widget build(BuildContext context) {
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);
    final accent = DunesColors.resolve(context, DunesColors.accent);
    final exists = File(file.path).existsSync();

    return Row(
      children: [
        if (file.isImage && exists)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              File(file.path),
              width: 40,
              height: 40,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _docIcon(accent),
            ),
          )
        else
          _docIcon(accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: text,
                ),
              ),
              if (file.formattedSize.isNotEmpty)
                Text(
                  file.formattedSize,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 11.5,
                    color: text2,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _docIcon(Color accent) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.insert_drive_file_rounded, color: accent, size: 20),
    );
  }
}

class _GridActionButton extends StatelessWidget {
  const _GridActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = DunesColors.resolve(context, DunesColors.text);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(15),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                context: context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _executeIntakeAction({
  required BuildContext context,
  required AuthSession session,
  required SharedIncomingPayload payload,
  required _IntakeSelection selection,
}) async {
  Future<void> triggerKbIngest({required bool showToastOnStart}) async {
    final xFiles = await _buildKbXFiles(payload);
    if (xFiles.isEmpty) return;
    if (showToastOnStart && context.mounted) {
      showDunesCenterToast(
        context,
        xFiles.length == 1
            ? '正在收入知识库「${xFiles.first.name}」…'
            : '正在收入 ${xFiles.length} 个文件到知识库…',
      );
    }
    unawaited(
      KbUploadCoordinator.instance
          .enqueue(
            session: session,
            files: xFiles,
            folderId: selection.kbFolderId,
          )
          .then((_) {
            final toast = KbUploadCoordinator.instance.takeToast();
            if (toast != null && context.mounted) {
              showDunesCenterToast(
                context,
                toast.message,
                kind: toast.error
                    ? DunesToastKind.error
                    : DunesToastKind.normal,
              );
            }
          }),
    );
  }

  switch (selection.target) {
    case _IntakeTarget.kbOnly:
      await triggerKbIngest(showToastOnStart: true);
      return;

    case _IntakeTarget.im:
      final ok = await _sendIncomingToIm(
        context: context,
        session: session,
        payload: payload,
      );
      if (ok && selection.alsoIngestKb) {
        await triggerKbIngest(showToastOnStart: false);
      }
      return;

    case _IntakeTarget.drive:
      final ok = await _saveIncomingToDrive(
        context: context,
        session: session,
        payload: payload,
      );
      if (ok && selection.alsoIngestKb) {
        await triggerKbIngest(showToastOnStart: false);
      }
      return;

    case _IntakeTarget.turtle:
      if (selection.alsoIngestKb) {
        await triggerKbIngest(showToastOnStart: false);
      }
      if (!context.mounted) return;
      await _openIncomingInTurtle(
        context: context,
        payload: payload,
        alsoIngestedKb: selection.alsoIngestKb,
      );
      return;
  }
}

Future<List<XFile>> _buildKbXFiles(SharedIncomingPayload payload) async {
  final result = <XFile>[];
  for (final f in payload.files) {
    if (File(f.path).existsSync()) {
      result.add(XFile(f.path, name: f.name, mimeType: f.mimeType));
    }
  }
  if (result.isEmpty && payload.text.trim().isNotEmpty) {
    final title = payload.subject.trim().isNotEmpty
        ? payload.subject.trim()
        : '外部导入笔记_${DateTime.now().millisecondsSinceEpoch}';
    final safeName =
        '${title.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_')}.txt';
    final bytes = Uint8List.fromList(utf8.encode(payload.text.trim()));
    result.add(XFile.fromData(bytes, name: safeName, mimeType: 'text/plain'));
  }
  return result;
}

Future<bool> _sendIncomingToIm({
  required BuildContext context,
  required AuthSession session,
  required SharedIncomingPayload payload,
}) async {
  final chat = ConversationService(session: session);
  var showingProgress = false;
  try {
    final conversationId = await showConversationPickerSheet(
      context: context,
      service: chat,
      title: '发送到沙丘聊天',
    );
    if (conversationId == null || conversationId <= 0 || !context.mounted) {
      return false;
    }

    showingProgress = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(strokeWidth: 2.6),
        ),
      ),
    );

    for (final f in payload.files) {
      final file = File(f.path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      if (f.isImage) {
        await chat.sendImage(
          conversationId: conversationId,
          bytes: bytes,
          fileName: f.name,
          mimeType: f.mimeType,
          sourceLabel: '图片',
        );
      } else {
        await ChatFileUploadCoordinator.instance.sendFile(
          session: session,
          conversationId: conversationId,
          bytes: bytes,
          fileName: f.name,
          mimeType: f.mimeType,
        );
      }
    }

    if (payload.text.trim().isNotEmpty) {
      await chat.sendText(conversationId, payload.text.trim());
    }

    if (!context.mounted) return true;
    Navigator.of(context, rootNavigator: true).maybePop();
    showingProgress = false;
    showDunesCenterToast(context, '已发送到沙丘聊天');
    return true;
  } catch (e) {
    if (context.mounted) {
      if (showingProgress) {
        Navigator.of(context, rootNavigator: true).maybePop();
      }
      showDunesCenterToast(
        context,
        friendlyErrorText(e, fallback: '发送失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    }
    return false;
  } finally {
    chat.close();
  }
}

Future<bool> _saveIncomingToDrive({
  required BuildContext context,
  required AuthSession session,
  required SharedIncomingPayload payload,
}) async {
  if (payload.files.isEmpty) return false;
  final first = payload.files.first;
  final pick = await pickDriveSaveLocation(
    context: context,
    session: session,
    fileName: payload.files.length == 1
        ? first.name
        : '${first.name} 等 ${payload.files.length} 个文件',
  );
  if (pick == null || !context.mounted) return false;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(
      child: SizedBox(
        width: 36,
        height: 36,
        child: CircularProgressIndicator(strokeWidth: 2.6),
      ),
    ),
  );

  final drive = NativeDriveService(session: session);
  var okCount = 0;
  try {
    for (final f in payload.files) {
      final file = File(f.path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      await drive.uploadBytes(
        spaceId: pick.space.id,
        parentId: pick.parentId,
        bytes: bytes,
        fileName: f.name,
        mimeType: f.mimeType,
      );
      okCount++;
    }
    if (!context.mounted) return okCount > 0;
    Navigator.of(context, rootNavigator: true).maybePop();
    showDunesCenterToast(
      context,
      okCount == 1
          ? '已存入微盘「${pick.space.name}」'
          : '已存入 $okCount 个文件到微盘「${pick.space.name}」',
    );
    return okCount > 0;
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).maybePop();
      showDunesCenterToast(
        context,
        friendlyErrorText(e, fallback: '存入微盘失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    }
    return false;
  } finally {
    drive.close();
  }
}

Future<void> _openIncomingInTurtle({
  required BuildContext context,
  required SharedIncomingPayload payload,
  required bool alsoIngestedKb,
}) async {
  final buf = StringBuffer();
  buf.writeln('请帮我分析以下从外部（微信等）传入沙丘的内容，提炼核心要点与行动项：');
  if (payload.files.isNotEmpty) {
    buf.writeln('');
    buf.writeln('【传入文件】');
    for (final f in payload.files) {
      buf.writeln('- ${f.name}（${f.formattedSize.isEmpty ? f.mimeType : f.formattedSize}）');
      if (f.isTextLike && f.size > 0 && f.size <= 32 * 1024) {
        try {
          final content = await File(f.path).readAsString();
          if (content.trim().isNotEmpty) {
            buf.writeln('```');
            buf.writeln(
              content.length > 8000 ? '${content.substring(0, 8000)}…' : content,
            );
            buf.writeln('```');
          }
        } catch (_) {}
      }
    }
    if (alsoIngestedKb) {
      buf.writeln('（注：上述文件已同步提交收入知识库，解析完成后可通过知识库工具深度检索全文。）');
    }
  }
  if (payload.text.trim().isNotEmpty) {
    buf.writeln('');
    buf.writeln('【传入文本】');
    buf.writeln(payload.text.trim());
  }
  if (!context.mounted) return;
  final title = payload.files.isNotEmpty
      ? payload.files.first.name
      : '外部传入内容';
  TurtleBridge.instance.ask(
    context,
    TurtleContextRequest(
      source: 'external_share',
      title: '外部文件：$title',
      prompt: buf.toString(),
      autoSend: false,
    ),
  );
}

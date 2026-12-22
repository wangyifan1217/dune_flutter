import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../auth/auth_session_coordinator.dart';
import '../chat/file_download.dart';
import '../dunes_requirement/dunes_requirement_service.dart';
import '../shell/dunes_toast.dart';
import 'turtle_bridge.dart';

/// Turtle 内嵌的安全写操作确认浮层：
/// 支持单条确认（建任务 / 更新任务 / 发 IM / 存微盘 / 存知识库）与批量可勾选确认（如会议纪要一次拆多条千机任务）。
class TurtlePendingActionDock extends StatefulWidget {
  const TurtlePendingActionDock({super.key});

  @override
  State<TurtlePendingActionDock> createState() =>
      _TurtlePendingActionDockState();
}

class _TurtlePendingActionDockState extends State<TurtlePendingActionDock> {
  final Set<String> _runningIds = <String>{};
  final Set<String> _downloadingIds = <String>{};
  final Set<String> _uploadingIds = <String>{};
  final Map<String, Set<String>> _batchSelections = <String, Set<String>>{};
  final Map<String, List<({DunesReqImage image, Uint8List previewBytes})>>
  _uploadedImages =
      <String, List<({DunesReqImage image, Uint8List previewBytes})>>{};

  Future<void> _pickAndUploadImages(TurtlePendingAction action) async {
    if (_uploadingIds.contains(action.id) || _runningIds.contains(action.id)) {
      return;
    }
    final session = AuthSessionCoordinator.instance.session;
    if (session == null) {
      showDunesToast(context, '请先登录沙丘后再上传图片');
      return;
    }
    final current = _uploadedImages.putIfAbsent(action.id, () => []);
    if (current.length >= 9) {
      showDunesToast(context, '最多支持上传 9 张图片');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    setState(() => _uploadingIds.add(action.id));
    final svc = DunesRequirementService(session);
    try {
      for (final file in picked.files) {
        if (current.length >= 9) break;
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        final uploaded = await svc.uploadImage(
          bytes: bytes,
          filename: file.name,
        );
        if (!mounted) return;
        setState(() {
          current.add((image: uploaded, previewBytes: bytes));
        });
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '图片上传失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => _uploadingIds.remove(action.id));
      }
    }
  }

  Set<String> _selectionFor(TurtlePendingAction action) {
    return _batchSelections.putIfAbsent(
      action.id,
      () => action.batchItems
          .where((item) => item.defaultSelected)
          .map((item) => item.id)
          .toSet(),
    );
  }

  Future<void> _confirm(TurtlePendingAction action) async {
    if (_runningIds.contains(action.id)) return;
    final selected = action.isBatch
        ? _selectionFor(action).toList(growable: false)
        : null;
    if (action.isBatch && (selected == null || selected.isEmpty)) {
      showDunesToast(context, '请至少勾选一条要执行的事项');
      return;
    }
    setState(() => _runningIds.add(action.id));
    try {
      final imgs = (_uploadedImages[action.id] ?? const [])
          .map((e) => e.image.toJson())
          .toList(growable: false);
      final result = await TurtleBridge.instance.executePendingAction(
        action.id,
        selectedBatchIds: selected,
        uploadedImages: imgs,
      );
      _batchSelections.remove(action.id);
      _uploadedImages.remove(action.id);
      if (!mounted) return;
      showDunesToast(context, result);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '执行失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => _runningIds.remove(action.id));
      }
    }
  }

  Future<void> _downloadLocally(TurtlePendingAction action) async {
    final fileName = action.downloadFileName?.trim() ?? '';
    final bytes = action.downloadBytes;
    if (fileName.isEmpty || bytes == null || bytes.isEmpty) return;
    if (_downloadingIds.contains(action.id)) return;
    setState(() => _downloadingIds.add(action.id));
    try {
      final savedPath = await saveBytesAsFile(bytes, fileName);
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        showDunesToast(context, '已下载 $fileName');
        try {
          await openLocalFile(savedPath);
        } catch (_) {
          // File is already saved even if system open fails.
        }
      } else {
        showDunesToast(context, '已开始下载 $fileName');
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '下载失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) {
        setState(() => _downloadingIds.remove(action.id));
      }
    }
  }

  IconData _iconFor(String kind) => switch (kind) {
    'create_task' || 'batch_create_task' => Icons.task_alt_rounded,
    'create_subtask' => Icons.subdirectory_arrow_right_rounded,
    'update_task' => Icons.edit_note_rounded,
    'send_im' => Icons.send_rounded,
    'save_drive' => Icons.cloud_upload_rounded,
    'save_kb' => Icons.menu_book_rounded,
    'submit_dunes_requirement' => Icons.lightbulb_outline_rounded,
    _ => Icons.bolt_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<TurtlePendingAction>>(
      valueListenable: TurtleBridge.instance.pendingActions,
      builder: (context, actions, _) {
        if (actions.isEmpty) return const SizedBox.shrink();
        final action = actions.first;
        final running = _runningIds.contains(action.id);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1F1C2B) : Colors.white;
        final border = isDark
            ? const Color(0xFF3A3252)
            : kTurtleBridgePurple.withValues(alpha: 0.28);
        final selectedIds = action.isBatch ? _selectionFor(action) : null;

        return Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 540),
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: kTurtleBridgePurple.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          _iconFor(action.kind),
                          size: 16,
                          color: kTurtleBridgePurple,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${action.title}${actions.length > 1 ? '（另有 ${actions.length - 1} 项待确认）' : ''}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          '需人工确认',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (action.isBatch)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: action.batchItems.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          color: border.withValues(alpha: 0.45),
                        ),
                        itemBuilder: (_, i) {
                          final item = action.batchItems[i];
                          final checked = selectedIds!.contains(item.id);
                          return InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: running
                                ? null
                                : () {
                                    setState(() {
                                      if (checked) {
                                        selectedIds.remove(item.id);
                                      } else {
                                        selectedIds.add(item.id);
                                      }
                                    });
                                  },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: Checkbox(
                                      value: checked,
                                      activeColor: kTurtleBridgePurple,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onChanged: running
                                          ? null
                                          : (_) {
                                              setState(() {
                                                if (checked) {
                                                  selectedIds.remove(item.id);
                                                } else {
                                                  selectedIds.add(item.id);
                                                }
                                              });
                                            },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (item.subtitle.isNotEmpty)
                                          Text(
                                            item.subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.56),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    ...action.details.entries.map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 68,
                              child: Text(
                                '${e.key}：',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.56),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                e.value,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (action.supportsImageUpload) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (
                          var i = 0;
                          i < (_uploadedImages[action.id]?.length ?? 0);
                          i++
                        )
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  _uploadedImages[action.id]![i].previewBytes,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: -6,
                                right: -6,
                                child: GestureDetector(
                                  onTap: running
                                      ? null
                                      : () => setState(() {
                                          _uploadedImages[action.id]!.removeAt(
                                            i,
                                          );
                                        }),
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF1F2937),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed:
                              running || _uploadingIds.contains(action.id)
                              ? null
                              : () => _pickAndUploadImages(action),
                          icon: _uploadingIds.contains(action.id)
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                  ),
                                )
                              : const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: 15,
                                ),
                          label: Text(
                            _uploadingIds.contains(action.id)
                                ? '上传中...'
                                : '添加图片（${_uploadedImages[action.id]?.length ?? 0}/9）',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (action.isBatch)
                        Text(
                          '已选 ${selectedIds!.length} / ${action.batchItems.length} 项',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.65),
                          ),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: running
                            ? null
                            : () {
                                _batchSelections.remove(action.id);
                                _uploadedImages.remove(action.id);
                                TurtleBridge.instance
                                    .dismissPendingAction(action.id);
                              },
                        child: const Text('取消'),
                      ),
                      if (action.canDownloadLocally) ...[
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kTurtleBridgePurple,
                            side: BorderSide(
                              color: kTurtleBridgePurple.withValues(alpha: 0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed:
                              (running || _downloadingIds.contains(action.id))
                              ? null
                              : () => _downloadLocally(action),
                          icon: _downloadingIds.contains(action.id)
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 16),
                          label: Text(
                            _downloadingIds.contains(action.id)
                                ? '下载中...'
                                : '下载到本地',
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: kTurtleBridgePurple,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: running ? null : () => _confirm(action),
                        icon: running
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 16),
                        label: Text(
                          running
                              ? '执行中...'
                              : (action.isBatch
                                    ? '确认批量执行'
                                    : (action.kind == 'save_drive'
                                          ? '存入微盘'
                                          : '确认执行')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/auth_session.dart';
import 'turtle_mac_file_actions.dart';

/// Polished attachment card rendered below Turtle assistant replies when
/// isolated runner tasks generate deliverable files (HTML, PDF, PPTX, etc.).
class TurtleGeneratedFilesCard extends StatefulWidget {
  const TurtleGeneratedFilesCard({
    super.key,
    required this.session,
    required this.files,
  });

  final AuthSession session;
  final List<TurtleMacFileRef> files;

  static Widget? maybeBuild(
    BuildContext context, {
    required AuthSession session,
    required String rawMessageContent,
  }) {
    final files = parseTurtleMacFilesFromMessage(rawMessageContent);
    if (files.isEmpty) return null;
    return TurtleGeneratedFilesCard(session: session, files: files);
  }

  @override
  State<TurtleGeneratedFilesCard> createState() =>
      _TurtleGeneratedFilesCardState();
}

class _TurtleGeneratedFilesCardState extends State<TurtleGeneratedFilesCard> {
  final Set<String> _busyKeys = <String>{};
  final Set<String> _savedLocalKeys = <String>{};
  final Set<String> _savedDriveKeys = <String>{};
  String? _hoveredKey;
  bool _batchBusy = false;

  String _keyOf(TurtleMacFileRef f) => '${f.taskId}/${f.name}';

  Future<void> _runForFile(
    TurtleMacFileRef file,
    Future<bool> Function() action, {
    bool markLocal = false,
    bool markDrive = false,
  }) async {
    final key = _keyOf(file);
    if (_busyKeys.contains(key)) return;
    setState(() => _busyKeys.add(key));
    try {
      final ok = await action();
      if (ok && mounted) {
        setState(() {
          if (markLocal) _savedLocalKeys.add(key);
          if (markDrive) _savedDriveKeys.add(key);
        });
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(key));
    }
  }

  Future<void> _runBatch(
    Future<bool> Function() action, {
    bool markLocal = false,
    bool markDrive = false,
  }) async {
    if (_batchBusy) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await action();
      if (ok && mounted) {
        setState(() {
          for (final f in widget.files) {
            final k = _keyOf(f);
            if (markLocal) _savedLocalKeys.add(k);
            if (markDrive) _savedDriveKeys.add(k);
          }
        });
      }
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final cardBg = isDark
        ? cs.surfaceContainerHigh.withValues(alpha: 0.72)
        : cs.surface;
    final headerBg = isDark
        ? cs.surfaceContainerHighest.withValues(alpha: 0.42)
        : cs.primary.withValues(alpha: 0.035);
    final borderColor = cs.outlineVariant.withValues(
      alpha: isDark ? 0.34 : 0.62,
    );
    final files = widget.files;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 0.9),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: headerBg,
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    Icons.folder_special_outlined,
                    size: 13.5,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    files.length == 1
                        ? '已生成交付文件'
                        : '已生成 ${files.length} 个交付文件',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
                if (files.length > 1) ...[
                  _MiniHeaderButton(
                    icon: Icons.download_rounded,
                    label: '全部下载',
                    busy: _batchBusy,
                    onTap: () => unawaited(
                      _runBatch(
                        () => saveTurtleMacFilesLocally(
                          context,
                          widget.session,
                          files,
                        ),
                        markLocal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _MiniHeaderButton(
                    icon: Icons.drive_folder_upload_rounded,
                    label: '全部存微盘',
                    busy: _batchBusy,
                    onTap: () => unawaited(
                      _runBatch(
                        () => saveTurtleMacFilesToDrive(
                          context,
                          widget.session,
                          files,
                        ),
                        markDrive: true,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: borderColor.withValues(alpha: 0.7),
          ),
          for (var i = 0; i < files.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 64,
                thickness: 0.5,
                color: borderColor.withValues(alpha: 0.55),
              ),
            _buildFileRow(context, files[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildFileRow(BuildContext context, TurtleMacFileRef file) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final key = _keyOf(file);
    final busy = _busyKeys.contains(key);
    final savedLocal = _savedLocalKeys.contains(key);
    final savedDrive = _savedDriveKeys.contains(key);
    final hovered = _hoveredKey == key;
    final badge = _fileBadgeStyle(file.ext, cs);

    void handlePrimaryTap() {
      if (file.isHtml) {
        unawaited(previewTurtleMacHtmlFile(context, widget.session, file));
      } else {
        unawaited(
          _runForFile(
            file,
            () => saveTurtleMacFilesLocally(
              context,
              widget.session,
              <TurtleMacFileRef>[file],
            ),
            markLocal: true,
          ),
        );
      }
    }

    return MouseRegion(
      cursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) {
        if (_hoveredKey != key) setState(() => _hoveredKey = key);
      },
      onExit: (_) {
        if (_hoveredKey == key) setState(() => _hoveredKey = null);
      },
      child: InkWell(
        onTap: busy ? null : handlePrimaryTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          color: hovered
              ? cs.primary.withValues(alpha: isDark ? 0.08 : 0.04)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // 42x42 squircle file-type badge
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: badge.bgColor,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: badge.fgColor.withValues(alpha: 0.22),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(badge.icon, size: 18, color: badge.fgColor),
                    const SizedBox(height: 1),
                    Text(
                      file.shortTag,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        color: badge.fgColor,
                        height: 1.0,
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
                      file.baseName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          file.sizeLabel.isNotEmpty
                              ? '${file.typeLabel} · ${file.sizeLabel}'
                              : file.typeLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (savedDrive)
                          const _DoneBadge(label: '已存微盘')
                        else if (savedLocal)
                          const _DoneBadge(label: '已下载'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (file.isHtml)
                      _PrimaryFileButton(
                        icon: Icons.visibility_outlined,
                        label: '预览',
                        accentColor: badge.fgColor,
                        onTap: handlePrimaryTap,
                      )
                    else
                      _PrimaryFileButton(
                        icon: Icons.open_in_new_rounded,
                        label: '打开',
                        accentColor: cs.primary,
                        onTap: handlePrimaryTap,
                      ),
                    const SizedBox(width: 4),
                    if (file.isHtml) ...[
                      _IconActionButton(
                        icon: Icons.open_in_browser_rounded,
                        tooltip: '用浏览器打开',
                        onTap: () => unawaited(
                          _runForFile(
                            file,
                            () => saveTurtleMacFilesLocally(
                              context,
                              widget.session,
                              <TurtleMacFileRef>[file],
                              openAfterSave: true,
                            ),
                            markLocal: true,
                          ),
                        ),
                      ),
                      _IconActionButton(
                        icon: Icons.download_rounded,
                        tooltip: '仅下载到本地',
                        onTap: () => unawaited(
                          _runForFile(
                            file,
                            () => saveTurtleMacFilesLocally(
                              context,
                              widget.session,
                              <TurtleMacFileRef>[file],
                              openAfterSave: false,
                            ),
                            markLocal: true,
                          ),
                        ),
                      ),
                    ],
                    _IconActionButton(
                      icon: savedDrive
                          ? Icons.cloud_done_rounded
                          : Icons.drive_folder_upload_rounded,
                      tooltip: savedDrive ? '已存入微盘（点击重新上传）' : '存入微盘',
                      iconColor: savedDrive ? const Color(0xFF16A34A) : null,
                      onTap: () => unawaited(
                        _runForFile(
                          file,
                          () => saveTurtleMacFilesToDrive(
                            context,
                            widget.session,
                            <TurtleMacFileRef>[file],
                          ),
                          markDrive: true,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

({IconData icon, Color fgColor, Color bgColor}) _fileBadgeStyle(
  String ext,
  ColorScheme cs,
) {
  switch (ext) {
    case 'html':
    case 'htm':
      return (
        icon: Icons.language_rounded,
        fgColor: const Color(0xFF4F46E5),
        bgColor: const Color(0xFF4F46E5).withValues(alpha: 0.10),
      );
    case 'pdf':
      return (
        icon: Icons.picture_as_pdf_rounded,
        fgColor: const Color(0xFFDC2626),
        bgColor: const Color(0xFFDC2626).withValues(alpha: 0.10),
      );
    case 'pptx':
    case 'ppt':
      return (
        icon: Icons.slideshow_rounded,
        fgColor: const Color(0xFFEA580C),
        bgColor: const Color(0xFFEA580C).withValues(alpha: 0.10),
      );
    case 'xlsx':
    case 'xls':
    case 'csv':
      return (
        icon: Icons.table_chart_rounded,
        fgColor: const Color(0xFF16A34A),
        bgColor: const Color(0xFF16A34A).withValues(alpha: 0.10),
      );
    case 'docx':
    case 'doc':
      return (
        icon: Icons.description_rounded,
        fgColor: const Color(0xFF2563EB),
        bgColor: const Color(0xFF2563EB).withValues(alpha: 0.10),
      );
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
    case 'gif':
    case 'svg':
      return (
        icon: Icons.image_outlined,
        fgColor: const Color(0xFF9333EA),
        bgColor: const Color(0xFF9333EA).withValues(alpha: 0.10),
      );
    case 'zip':
    case 'tar':
    case 'gz':
      return (
        icon: Icons.folder_zip_outlined,
        fgColor: const Color(0xFFD97706),
        bgColor: const Color(0xFFD97706).withValues(alpha: 0.10),
      );
    case 'md':
    case 'markdown':
    case 'json':
    case 'txt':
      return (
        icon: Icons.article_outlined,
        fgColor: const Color(0xFF0D9488),
        bgColor: const Color(0xFF0D9488).withValues(alpha: 0.10),
      );
    default:
      return (
        icon: Icons.insert_drive_file_outlined,
        fgColor: cs.primary,
        bgColor: cs.primary.withValues(alpha: 0.10),
      );
  }
}

class _DoneBadge extends StatelessWidget {
  const _DoneBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFF16A34A).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_rounded,
            size: 11,
            color: Color(0xFF16A34A),
          ),
          const SizedBox(width: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF16A34A),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryFileButton extends StatelessWidget {
  const _PrimaryFileButton({
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accentColor.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: accentColor),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconActionButton extends StatelessWidget {
  const _IconActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6.5),
          child: Icon(
            icon,
            size: 17,
            color: iconColor ?? cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _MiniHeaderButton extends StatelessWidget {
  const _MiniHeaderButton({
    required this.icon,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: cs.primary),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

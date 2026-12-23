import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'quick_reply_store.dart';

Future<void> showQuickReplyEditorDialog(
  BuildContext context, {
  required QuickReplyStore store,
  QuickReplyPhrase? existing,
}) async {
  final isEdit = existing != null;
  final controller = TextEditingController(text: existing?.text ?? '');
  var selectedCat = existing?.category ?? '自定义';
  if (!kQuickReplyEditableCategories.contains(selectedCat)) {
    selectedCat = '自定义';
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final canSave = controller.text.trim().isNotEmpty;
          return AlertDialog(
            title: Text(
              isEdit ? '编辑常用语' : '新增自定义常用语',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '分类',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final cat in kQuickReplyEditableCategories)
                        ChoiceChip(
                          label: Text(cat),
                          selected: selectedCat == cat,
                          onSelected: (_) => setState(() => selectedCat = cat),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '常用语内容',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: 4,
                    minLines: 2,
                    maxLength: 200,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: '例如：已收到，预计今天 18:00 前处理完毕并同步您。',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: canSave
                    ? () {
                        final text = controller.text.trim();
                        if (isEdit) {
                          unawaited(
                            store.updatePhrase(
                              existing.id,
                              category: selectedCat,
                              text: text,
                            ),
                          );
                        } else {
                          unawaited(
                            store.addPhrase(
                              category: selectedCat,
                              text: text,
                            ),
                          );
                        }
                        Navigator.of(ctx).pop();
                      }
                    : null,
                child: const Text('保存'),
              ),
            ],
          );
        },
      );
    },
  );
  controller.dispose();
}

/// Shared Quick Reply panel used in both:
/// - App (mobile): inline bottom panel beneath the input bar
/// - PC (desktop): floating popover above the composer with search & keyboard nav
class QuickReplyPanel extends StatefulWidget {
  const QuickReplyPanel({
    super.key,
    required this.store,
    required this.isDesktop,
    required this.onSelect,
    this.onClose,
    this.searchQuery = '',
    this.onSearchChanged,
    this.highlightedIndex = -1,
    this.onHighlightChanged,
    this.category = '全部',
    this.onCategoryChanged,
  });

  final QuickReplyStore store;
  final bool isDesktop;
  final ValueChanged<QuickReplyPhrase> onSelect;
  final VoidCallback? onClose;
  final String searchQuery;
  final ValueChanged<String>? onSearchChanged;
  final int highlightedIndex;
  final ValueChanged<int>? onHighlightChanged;
  final String category;
  final ValueChanged<String>? onCategoryChanged;

  @override
  State<QuickReplyPanel> createState() => _QuickReplyPanelState();
}

class _QuickReplyPanelState extends State<QuickReplyPanel> {
  late String _localCategory = widget.category;
  late final TextEditingController _searchCtrl = TextEditingController(
    text: widget.searchQuery,
  );

  @override
  void didUpdateWidget(covariant QuickReplyPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.category != oldWidget.category) {
      _localCategory = widget.category;
    }
    if (widget.searchQuery != oldWidget.searchQuery &&
        _searchCtrl.text != widget.searchQuery) {
      _searchCtrl.value = TextEditingValue(
        text: widget.searchQuery,
        selection: TextSelection.collapsed(offset: widget.searchQuery.length),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final bgColor = isDark ? const Color(0xFF1F1F24) : Colors.white;
    final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.38 : 0.6);

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final effectiveCat = widget.onCategoryChanged != null
            ? widget.category
            : _localCategory;
        final filtered = filterQuickReplies(
          widget.store.items,
          category: effectiveCat,
          query: widget.isDesktop ? widget.searchQuery : '',
        );

        final body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 16,
                    color: DunesColors.brandPurple,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '常用语',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '(${widget.store.items.length})',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontSize: 11.5,
                    ),
                  ),
                  if (widget.isDesktop) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 28,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: widget.onSearchChanged,
                          style: const TextStyle(fontSize: 12),
                          decoration: InputDecoration(
                            hintText: '搜索关键词或输入框敲 / 唤起…',
                            hintStyle: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: cs.surfaceContainerHighest.withValues(
                              alpha: isDark ? 0.5 : 0.6,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: DunesColors.brandPurple,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => unawaited(
                      showQuickReplyEditorDialog(
                        context,
                        store: widget.store,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text(
                      '新增',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.6, color: borderColor),
            // Category pills
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  for (final cat in kQuickReplyCategories) ...[
                    _CategoryPill(
                      label: cat,
                      selected: cat == effectiveCat,
                      onTap: () {
                        if (widget.onCategoryChanged != null) {
                          widget.onCategoryChanged!(cat);
                        } else {
                          setState(() => _localCategory = cat);
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.5, color: borderColor),
            // Phrase list
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: widget.isDesktop ? 210 : 185,
              ),
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          '暂无匹配常用语，点击右上角「+ 新增」创建',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        thickness: 0.5,
                        color: borderColor.withValues(alpha: 0.55),
                      ),
                      itemBuilder: (context, index) {
                        final phrase = filtered[index];
                        final highlighted =
                            widget.isDesktop && index == widget.highlightedIndex;
                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: widget.isDesktop
                              ? (_) => widget.onHighlightChanged?.call(index)
                              : null,
                          child: InkWell(
                            onTap: () => widget.onSelect(phrase),
                            child: Container(
                              color: highlighted
                                  ? DunesColors.brandPurple.withValues(
                                      alpha: isDark ? 0.18 : 0.08,
                                    )
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          phrase.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: cs.onSurface,
                                            height: 1.35,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: cs
                                                    .surfaceContainerHighest
                                                    .withValues(alpha: 0.7),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                phrase.category,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            if (!phrase.isBuiltin) ...[
                                              const SizedBox(width: 6),
                                              Text(
                                                '自定义',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: DunesColors.brandPurple,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: '编辑',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      size: 15,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    onPressed: () => unawaited(
                                      showQuickReplyEditorDialog(
                                        context,
                                        store: widget.store,
                                        existing: phrase,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '删除',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    onPressed: () => unawaited(
                                      widget.store.deletePhrase(phrase.id),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (widget.isDesktop) ...[
              Divider(height: 1, thickness: 0.6, color: borderColor),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                color: cs.surfaceContainerHighest.withValues(
                  alpha: isDark ? 0.35 : 0.45,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '↑↓ 切换 · Enter 填入输入框 · Esc 关闭',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '点击即填框，不直发',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );

        if (widget.isDesktop) {
          return Material(
            color: Colors.transparent,
            child: Container(
              width: 440,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor, width: 0.9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: body,
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              top: BorderSide(color: borderColor, width: 0.7),
            ),
          ),
          child: SafeArea(top: false, child: body),
        );
      },
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? DunesColors.brandPurple
              : cs.surfaceContainerHighest.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? Colors.white : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

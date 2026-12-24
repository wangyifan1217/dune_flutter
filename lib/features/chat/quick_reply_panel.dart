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
          final cs = Theme.of(ctx).colorScheme;
          final canSave = controller.text.trim().isNotEmpty;
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            actionsPadding: const EdgeInsets.fromLTRB(20, 4, 16, 14),
            title: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: DunesColors.brandPurple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    isEdit ? Icons.edit_rounded : Icons.bolt_rounded,
                    size: 16,
                    color: DunesColors.brandPurple,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  isEdit ? '编辑常用语' : '新增自定义常用语',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '分类',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final cat in kQuickReplyEditableCategories)
                        _CategoryPill(
                          label: cat,
                          selected: selectedCat == cat,
                          onTap: () => setState(() => selectedCat = cat),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '常用语内容',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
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
                    style: const TextStyle(fontSize: 13.5, height: 1.45),
                    decoration: InputDecoration(
                      hintText: '例如：已收到，预计今天 18:00 前处理完毕并同步您。',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                      ),
                      filled: true,
                      fillColor: cs.surfaceContainerHighest.withValues(
                        alpha: 0.35,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: cs.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: DunesColors.brandPurple,
                          width: 1.3,
                        ),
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
                style: FilledButton.styleFrom(
                  backgroundColor: DunesColors.brandPurple,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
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
  int _hoveredIndex = -1;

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

  static Color _categoryTint(String cat) => switch (cat) {
    '审批' => const Color(0xFFD97706),
    '自定义' => DunesColors.brandPurple,
    _ => const Color(0xFF3B82F6),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final bgColor = isDark ? const Color(0xFF1C1C22) : Colors.white;
    final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.34 : 0.55);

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
            // Header + Search
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: DunesColors.brandPurple.withValues(
                        alpha: isDark ? 0.22 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 14,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '常用语',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5.5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${widget.store.items.length}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (widget.isDesktop) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 30,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: widget.onSearchChanged,
                          style: const TextStyle(fontSize: 12),
                          decoration: InputDecoration(
                            hintText: '搜索关键词或敲 / 唤起…',
                            hintStyle: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant.withValues(
                                alpha: 0.68,
                              ),
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 14,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () {
                                      _searchCtrl.clear();
                                      widget.onSearchChanged?.call('');
                                    },
                                    child: Icon(
                                      Icons.cancel_rounded,
                                      size: 14,
                                      color: cs.onSurfaceVariant.withValues(
                                        alpha: 0.6,
                                      ),
                                    ),
                                  )
                                : null,
                            suffixIconConstraints: const BoxConstraints(
                              minWidth: 26,
                              minHeight: 26,
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: cs.surfaceContainerHighest.withValues(
                              alpha: isDark ? 0.45 : 0.52,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: BorderSide(
                                color: DunesColors.brandPurple.withValues(
                                  alpha: 0.45,
                                ),
                                width: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(
                      showQuickReplyEditorDialog(
                        context,
                        store: widget.store,
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.2 : 0.1,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: DunesColors.brandPurple.withValues(
                            alpha: isDark ? 0.35 : 0.22,
                          ),
                          width: 0.8,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 14,
                            color: DunesColors.brandPurple,
                          ),
                          SizedBox(width: 2),
                          Text(
                            '新增',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.brandPurple,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.onClose != null) ...[
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: '关闭',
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
                ],
              ),
            ),
            // Category tabs
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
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
            Divider(height: 1, thickness: 0.6, color: borderColor),
            // Phrase list
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: widget.isDesktop ? 264 : 210,
              ),
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 30),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 22,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.45),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '暂无匹配常用语，点击右上角「+ 新增」创建',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final phrase = filtered[index];
                        final isActive =
                            widget.isDesktop &&
                            (index == widget.highlightedIndex ||
                                index == _hoveredIndex);
                        final showCatTag = effectiveCat == '全部';
                        final catColor = _categoryTint(phrase.category);
                        final showActions = !widget.isDesktop || isActive;

                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: widget.isDesktop
                              ? (_) {
                                  setState(() => _hoveredIndex = index);
                                  widget.onHighlightChanged?.call(index);
                                }
                              : null,
                          onExit: widget.isDesktop
                              ? (_) {
                                  if (_hoveredIndex == index) {
                                    setState(() => _hoveredIndex = -1);
                                  }
                                }
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: Material(
                              color: isActive
                                  ? DunesColors.brandPurple.withValues(
                                      alpha: isDark ? 0.16 : 0.075,
                                    )
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(9),
                                onTap: () => widget.onSelect(phrase),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    8,
                                    6,
                                    8,
                                  ),
                                  child: Row(
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 120,
                                        ),
                                        width: 3,
                                        height: isActive ? 18 : 0,
                                        margin: const EdgeInsets.only(right: 8),
                                        decoration: BoxDecoration(
                                          color: DunesColors.brandPurple,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          phrase.text,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: cs.onSurface,
                                            fontWeight: isActive
                                                ? FontWeight.w500
                                                : FontWeight.w400,
                                            height: 1.38,
                                          ),
                                        ),
                                      ),
                                      if (showCatTag) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: catColor.withValues(
                                              alpha: isDark ? 0.18 : 0.1,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                          ),
                                          child: Text(
                                            phrase.category,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: catColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                      const SizedBox(width: 4),
                                      AnimatedOpacity(
                                        duration: const Duration(
                                          milliseconds: 120,
                                        ),
                                        opacity: showActions ? 1.0 : 0.0,
                                        child: IgnorePointer(
                                          ignoring: !showActions,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _RowActionButton(
                                                tooltip: '编辑',
                                                icon: Icons.edit_outlined,
                                                color: cs.onSurfaceVariant,
                                                hoverColor:
                                                    DunesColors.brandPurple,
                                                onTap: () => unawaited(
                                                  showQuickReplyEditorDialog(
                                                    context,
                                                    store: widget.store,
                                                    existing: phrase,
                                                  ),
                                                ),
                                              ),
                                              _RowActionButton(
                                                tooltip: '删除',
                                                icon: Icons
                                                    .delete_outline_rounded,
                                                color: cs.onSurfaceVariant,
                                                hoverColor: cs.error,
                                                onTap: () => unawaited(
                                                  widget.store.deletePhrase(
                                                    phrase.id,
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
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (widget.isDesktop) ...[
              Divider(height: 1, thickness: 0.6, color: borderColor),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                color: cs.surfaceContainerHighest.withValues(
                  alpha: isDark ? 0.28 : 0.36,
                ),
                child: Row(
                  children: [
                    const _KeyCap(label: '↑↓'),
                    const SizedBox(width: 4),
                    Text(
                      '切换',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const _KeyCap(label: 'Enter'),
                    const SizedBox(width: 4),
                    Text(
                      '填入输入框',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const _KeyCap(label: 'Esc'),
                    const SizedBox(width: 4),
                    Text(
                      '关闭',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '点击即填框 · 不直发',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.72),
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
              width: 468,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: borderColor, width: 0.9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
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

class _RowActionButton extends StatefulWidget {
  const _RowActionButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.hoverColor,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final Color hoverColor;
  final VoidCallback onTap;

  @override
  State<_RowActionButton> createState() => _RowActionButtonState();
}

class _RowActionButtonState extends State<_RowActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(
              widget.icon,
              size: 15,
              color: _hovered
                  ? widget.hoverColor
                  : widget.color.withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2B2B33) : Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: isDark ? 0.5 : 0.8),
          width: 0.8,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: cs.onSurfaceVariant,
        ),
      ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected
              ? DunesColors.brandPurple
              : cs.surfaceContainerHighest.withValues(
                  alpha: isDark ? 0.5 : 0.55,
                ),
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

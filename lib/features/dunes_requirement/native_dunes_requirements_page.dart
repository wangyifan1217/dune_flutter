import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'dunes_requirement_service.dart';

const _brandPurple = Color(0xFF7B5CD8);

/// 工作台子版块：沙丘需求池（受权限控制台 `dunesRequirementAccess` 控制）。
class NativeDunesRequirementsPage extends StatefulWidget {
  const NativeDunesRequirementsPage({
    super.key,
    required this.session,
    this.embedded = true,
  });

  final AuthSession session;
  final bool embedded;

  @override
  State<NativeDunesRequirementsPage> createState() =>
      _NativeDunesRequirementsPageState();
}

class _NativeDunesRequirementsPageState
    extends State<NativeDunesRequirementsPage> {
  late final DunesRequirementService _svc = DunesRequirementService(
    widget.session,
  );
  final TextEditingController _searchCtrl = TextEditingController();

  String _status = 'all';
  String _module = 'all';
  String _sort = 'latest';
  bool _loading = true;
  String? _error;
  List<DunesRequirementItem> _items = const [];
  Map<String, int> _stats = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _svc.fetchList(
        status: _status,
        module: _module,
        q: _searchCtrl.text.trim(),
        sort: _sort,
      );
      if (!mounted) return;
      setState(() {
        _items = res.items;
        _stats = res.stats;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _toggleVote(DunesRequirementItem item) async {
    try {
      await _svc.toggleVote(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '操作失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  Future<void> _openCreateDialog() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => _CreateRequirementDialog(session: widget.session),
    );
    if (created == true) {
      await _load();
    }
  }

  Future<void> _openDetail(DunesRequirementItem item) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _RequirementDetailDialog(session: widget.session, reqId: item.id),
    );
    if (changed == true) {
      await _load();
    }
  }

  void _previewImage(String url) {
    if (url.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(20),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image.network(
                  url,
                  headers: {'Authorization': 'Bearer ${widget.session.token}'},
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      '图片加载失败',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1A26) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFEAE6F3);

    final body = Column(
      children: [
        // 顶部筛选与操作条
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          decoration: BoxDecoration(
            color: cardBg,
            border: Border(bottom: BorderSide(color: borderColor, width: 0.8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 36,
                      child: TextField(
                        controller: _searchCtrl,
                        onSubmitted: (_) => _load(),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: '搜索沙丘需求标题、描述或提报人...',
                          hintStyle: const TextStyle(fontSize: 12.5),
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _load();
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButtonHideUnderline(
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        border: Border.all(color: borderColor),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: DropdownButton<String>(
                        value: _module,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text('全部模块'),
                          ),
                          ...kDunesReqModuleOptions.map(
                            (m) => DropdownMenuItem(
                              value: m.value,
                              child: Text(m.label),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _module = v);
                          _load();
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(
                      _sort == 'votes' ? '按呼声' : '按最新',
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _sort == 'votes',
                    onSelected: (_) {
                      setState(
                        () => _sort = _sort == 'votes' ? 'latest' : 'votes',
                      );
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _brandPurple,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _openCreateDialog,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('提需求', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _statusChip('all', '全部', _stats['all'] ?? 0),
                    for (final st in kDunesReqStatusOptions) ...[
                      const SizedBox(width: 6),
                      _statusChip(st.value, st.label, _stats[st.value] ?? 0),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        // 列表区
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _load,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                )
              : _items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 40,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '暂无沙丘需求，可在 Turtle 对话或右上角直接提报',
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _buildCard(_items[i], cardBg, borderColor),
                  ),
                ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('沙丘需求池')),
      body: body,
    );
  }

  Widget _statusChip(String value, String label, int count) {
    final selected = _status == value;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        setState(() => _status = value);
        _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? _brandPurple
              : _brandPurple.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : _brandPurple,
          ),
        ),
      ),
    );
  }

  Widget _buildCard(
    DunesRequirementItem item,
    Color cardBg,
    Color borderColor,
  ) {
    final statusColor = dunesReqStatusColor(item.status);
    final typeColor = dunesReqTypeColor(item.reqType);
    final priColor = dunesReqPriorityColor(item.priority);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openDetail(item),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _tag(dunesReqStatusLabel(item.status), statusColor),
                const SizedBox(width: 6),
                _tag(dunesReqTypeLabel(item.reqType), typeColor),
                const SizedBox(width: 6),
                _tag(dunesReqModuleLabel(item.module), const Color(0xFF475569)),
                const SizedBox(width: 6),
                _tag('优先级·${dunesReqPriorityLabel(item.priority)}', priColor),
                if (item.source == 'turtle') ...[
                  const SizedBox(width: 6),
                  _tag('Turtle 提报', _brandPurple),
                ],
                if (item.aiTriage != null &&
                    item.aiTriage!.platformsLabel.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _tag(item.aiTriage!.platformsLabel, const Color(0xFF0F766E)),
                ],
                if (item.aiTriage != null &&
                    item.aiTriage!.complexityLabel.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _tag(
                    item.aiTriage!.complexityLabel,
                    item.aiTriage!.complexityColor,
                  ),
                ],
                const Spacer(),
                Text(
                  '#${item.id}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            if (item.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                item.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.8,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
            ],
            if (item.images.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 54,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: item.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final resolved = item.images[idx].resolveUrl(widget.session);
                    return GestureDetector(
                      onTap: () => _previewImage(resolved),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          resolved,
                          width: 54,
                          height: 54,
                          fit: BoxFit.cover,
                          headers: {
                            'Authorization': 'Bearer ${widget.session.token}',
                          },
                          errorBuilder: (_, _, _) => Container(
                            width: 54,
                            height: 54,
                            color: Colors.grey.withValues(alpha: 0.2),
                            child: const Icon(
                              Icons.broken_image_outlined,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            if (item.officialReply.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _brandPurple.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '官方回复：${item.officialReply}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: _brandPurple),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '${item.creatorName}${item.creatorDepartment.isNotEmpty ? ' · ${item.creatorDepartment}' : ''} · ${item.createdAt}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 14,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.5),
                ),
                const SizedBox(width: 3),
                Text(
                  '${item.commentCount}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(width: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _toggleVote(item),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: item.hasVoted
                          ? _brandPurple
                          : _brandPurple.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.thumb_up_alt_rounded,
                          size: 13,
                          color: item.hasVoted ? Colors.white : _brandPurple,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '+${item.voteCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: item.hasVoted ? Colors.white : _brandPurple,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );
}

class _CreateRequirementDialog extends StatefulWidget {
  const _CreateRequirementDialog({required this.session});
  final AuthSession session;

  @override
  State<_CreateRequirementDialog> createState() =>
      _CreateRequirementDialogState();
}

class _CreateRequirementDialogState extends State<_CreateRequirementDialog> {
  late final DunesRequirementService _svc = DunesRequirementService(
    widget.session,
  );
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _expectCtrl = TextEditingController();

  String _reqType = 'feature';
  String _module = 'workbench';
  String _priority = 'mid';
  bool _uploading = false;
  bool _submitting = false;
  final List<({DunesReqImage image, Uint8List bytes})> _images = [];

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _expectCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    if (_uploading || _images.length >= 9) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      for (final f in picked.files) {
        if (_images.length >= 9) break;
        final bytes = f.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        final uploaded = await _svc.uploadImage(bytes: bytes, filename: f.name);
        if (!mounted) return;
        setState(() => _images.add((image: uploaded, bytes: bytes)));
      }
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '上传图片失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showDunesToast(context, '请填写需求标题');
      return;
    }
    setState(() => _submitting = true);
    try {
      await _svc.createRequirement(
        title: title,
        reqType: _reqType,
        module: _module,
        description: _descCtrl.text.trim(),
        expectedEffect: _expectCtrl.text.trim(),
        priority: _priority,
        source: 'manual',
        images: _images.map((e) => e.image).toList(growable: false),
      );
      if (!mounted) return;
      showDunesToast(context, '已提交至沙丘需求池');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '提交失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('提交沙丘需求', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: '需求标题 *',
                  hintText: '一句话概括想要的新功能或优化点',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _reqType,
                      decoration: const InputDecoration(labelText: '类型'),
                      items: kDunesReqTypeOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.value,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _reqType = v ?? 'feature'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _module,
                      decoration: const InputDecoration(labelText: '所属模块'),
                      items: kDunesReqModuleOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.value,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _module = v ?? 'other'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _priority,
                      decoration: const InputDecoration(labelText: '优先级'),
                      items: kDunesReqPriorityOptions
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.value,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _priority = v ?? 'mid'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '背景与痛点',
                  hintText: '现在卡在哪、复现步骤或使用场景',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _expectCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '期望效果',
                  hintText: '希望改成什么样',
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var i = 0; i < _images.length; i++)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _images[i].bytes,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: -6,
                          right: -6,
                          child: GestureDetector(
                            onTap: () => setState(() => _images.removeAt(i)),
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: const BoxDecoration(
                                color: Colors.black87,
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
                    onPressed: _uploading ? null : _pickImages,
                    icon: _uploading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 16,
                          ),
                    label: Text(
                      _uploading ? '上传中...' : '上传截图（${_images.length}/9）',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _brandPurple),
          onPressed: _submitting || _uploading ? null : _submit,
          child: Text(_submitting ? '提交中...' : '提交入池'),
        ),
      ],
    );
  }
}

class _RequirementDetailDialog extends StatefulWidget {
  const _RequirementDetailDialog({required this.session, required this.reqId});
  final AuthSession session;
  final int reqId;

  @override
  State<_RequirementDetailDialog> createState() =>
      _RequirementDetailDialogState();
}

class _RequirementDetailDialogState extends State<_RequirementDetailDialog> {
  late final DunesRequirementService _svc = DunesRequirementService(
    widget.session,
  );
  final _replyCtrl = TextEditingController();
  final _commentCtrl = TextEditingController();

  DunesRequirementDetailResult? _detail;
  bool _loading = true;
  bool _saving = false;
  bool _triaging = false;
  bool _dispatching = false;
  bool _dirty = false;
  String _status = 'pending';
  String _priority = 'mid';
  String _targetRepo = 'both';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _svc.fetchDetail(widget.reqId);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _status = d.requirement.status;
        _priority = d.requirement.priority;
        _replyCtrl.text = d.requirement.officialReply;
        final plats = d.requirement.aiTriage?.platforms ?? const <String>[];
        if (plats.isNotEmpty) {
          final hasBackend = plats.contains('backend');
          final hasClient = plats.contains('app') || plats.contains('pc');
          if (hasBackend && !hasClient) {
            _targetRepo = 'backend';
          } else if (hasClient && !hasBackend) {
            _targetRepo = 'frontend';
          } else {
            _targetRepo = 'both';
          }
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '加载详情失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
      Navigator.of(context).pop(_dirty);
    }
  }

  String _moduleRepoHint(String module) {
    return switch (module) {
      'approval' =>
        '客户端 `lib/features/xflow/` & `lib/features/b1_*/`；后端 `flow-go/internal/app/xflow*`',
      'im' =>
        '客户端 `lib/features/chat/` & `lib/features/conversation/`；后端 `im-go/cmd/im-svc/`',
      'meeting' =>
        '客户端 `lib/features/meeting/`；后端 `flow-go/internal/app/meeting*`',
      'kb' => '客户端 `lib/features/kb/`；后端 `kb-go/`',
      'drive' =>
        '客户端 `lib/features/drive/` & `lib/features/docs/`；后端 `drive-go/cmd/drive-go/`',
      'tag4' =>
        '客户端 `lib/features/reconciliation/` & `lib/features/qianji/`；后端 `flow-go/internal/app/reconciliation*`',
      'turtle' =>
        '客户端 `lib/features/ai_workspace/` & `packages/kelivo/`；后端 `im-go/cmd/im-svc/turtle*` & `dunes-mcp-go/`',
      'workbench' =>
        '客户端 `lib/features/workbench/` & `lib/features/hr_performance/`；后端 `flow-go/internal/app/`',
      _ => '客户端 `/Users/wang/duneapp`；后端 `/Users/wang/dunego`',
    };
  }

  String _buildAiDevPrompt(DunesRequirementDetailResult detail) {
    final r = detail.requirement;
    final buf = StringBuffer()
      ..writeln('# 沙丘需求开发工单 #${r.id}：${r.title}')
      ..writeln()
      ..writeln(
        '- **需求类型**：${dunesReqTypeLabel(r.reqType)}｜**归属模块**：${dunesReqModuleLabel(r.module)}｜**优先级**：${dunesReqPriorityLabel(r.priority)}｜**状态**：${dunesReqStatusLabel(_status)}',
      )
      ..writeln(
        '- **提报人**：${r.creatorName}${r.creatorDepartment.isEmpty ? '' : '（${r.creatorDepartment}）'}｜**附议数**：${r.voteCount}',
      )
      ..writeln('- **参考代码位置**：${_moduleRepoHint(r.module)}')
      ..writeln()
      ..writeln('## 需求描述 / 痛点背景')
      ..writeln(r.description.trim().isEmpty ? '（未填写）' : r.description.trim());

    if (r.expectedEffect.trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 预期效果')
        ..writeln(r.expectedEffect.trim());
    }
    final triage = r.aiTriage;
    if (triage != null) {
      buf
        ..writeln()
        ..writeln('## AI 分诊建议')
        ..writeln(
          '- **涉及端**：${triage.platformsLabel.isEmpty ? '待定' : triage.platformsLabel}｜**预估复杂度**：${triage.complexityLabel.isEmpty ? '待定' : triage.complexityLabel}',
        );
      if (triage.summary.isNotEmpty) {
        buf.writeln('- **落地建议**：${triage.summary}');
      }
      if (triage.acceptanceCriteria.isNotEmpty) {
        buf.writeln('- **建议验收标准**：');
        for (final ac in triage.acceptanceCriteria) {
          buf.writeln('  - $ac');
        }
      }
    }
    final reply = _replyCtrl.text.trim().isNotEmpty
        ? _replyCtrl.text.trim()
        : r.officialReply.trim();
    if (reply.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 产品拍板 / 官方说明')
        ..writeln(reply);
    }
    if (detail.comments.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 补充讨论与附议场景（${detail.comments.length} 条）');
      for (final c in detail.comments) {
        buf.writeln('- **${c.userName}**（${c.createdAt}）：${c.content.trim()}');
      }
    }
    final imageUrls = <String>[
      for (final img in r.images)
        if (img.resolveUrl(widget.session).isNotEmpty)
          img.resolveUrl(widget.session),
      for (final c in detail.comments)
        for (final img in c.images)
          if (img.resolveUrl(widget.session).isNotEmpty)
            img.resolveUrl(widget.session),
    ];
    if (imageUrls.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 附图链接');
      for (final u in imageUrls) {
        buf.writeln('- $u');
      }
    }
    buf
      ..writeln()
      ..writeln('## 开发执行要求')
      ..writeln('1. 先检查对应模块现有实现与权限/边界逻辑，不破坏现有功能；')
      ..writeln('2. 完成前后端（如涉及）最小必要改动；')
      ..writeln('3. 补齐并运行相关单测与静态检查（`go test` / `dart analyze`），输出改动清单与部署提醒。');
    return buf.toString();
  }

  Future<void> _copyAiDevPrompt() async {
    final d = _detail;
    if (d == null) return;
    await Clipboard.setData(ClipboardData(text: _buildAiDevPrompt(d)));
    if (!mounted) return;
    showDunesToast(context, '已复制 AI 开发提示词，可直接粘贴给开发助手执行');
  }

  Future<void> _runAiTriage() async {
    if (_triaging) return;
    setState(() => _triaging = true);
    try {
      await _svc.triage(widget.reqId);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, 'AI 分诊打标已更新');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          'AI 分诊失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _triaging = false);
    }
  }

  Widget _buildAiTriageSection(DunesRequirementItem r) {
    final triage = r.aiTriage;
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.62);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _brandPurple.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _brandPurple.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 15,
                color: _brandPurple,
              ),
              const SizedBox(width: 6),
              const Text(
                'AI 自动分诊',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: _brandPurple,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _triaging ? null : _runAiTriage,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: _triaging
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : const Icon(Icons.refresh_rounded, size: 14),
                label: Text(
                  _triaging
                      ? '分诊中...'
                      : (triage == null ? '立即 AI 分诊' : '重新分诊'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (triage == null)
            Text(
              '尚未生成分诊结果，点击右上角「立即 AI 分诊」可自动评估涉及端、复杂度与验收标准。',
              style: TextStyle(fontSize: 12, color: muted),
            )
          else ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (triage.platformsLabel.isNotEmpty)
                  _triageChip(
                    '端别：${triage.platformsLabel}',
                    const Color(0xFF0F766E),
                  ),
                if (triage.complexityLabel.isNotEmpty)
                  _triageChip(
                    '复杂度：${triage.complexityLabel}',
                    triage.complexityColor,
                  ),
                if (triage.suggestedModule.isNotEmpty)
                  _triageChip(
                    '建议模块：${dunesReqModuleLabel(triage.suggestedModule)}',
                    const Color(0xFF475569),
                  ),
              ],
            ),
            if (triage.summary.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                triage.summary,
                style: const TextStyle(fontSize: 12.5, height: 1.45),
              ),
            ],
            if (triage.acceptanceCriteria.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final ac in triage.acceptanceCriteria)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '• $ac',
                    style: TextStyle(fontSize: 12, color: muted, height: 1.4),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _triageChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Future<void> _dispatchToAiDev() async {
    if (_dispatching) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('派发给 AI 自动研发'),
        content: Text(
          '将创建一条 AI 研发工单（目标仓库：${_targetRepo == 'backend' ? '仅后端' : _targetRepo == 'frontend' ? '仅客户端' : '前后端全栈'}）。\n'
          'Runner 会在独立特性分支 feat/req-${widget.reqId} 上修改代码并跑检查，不会直接改动 main 分支，完成后会通过 IM 通知你审阅合并。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _brandPurple),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认派发'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _dispatching = true);
    try {
      await _svc.dispatchDev(widget.reqId, targetRepo: _targetRepo);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, '已派发 AI 研发任务，等待 Runner 拉取执行');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '派发失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _dispatching = false);
    }
  }

  Future<void> _cancelAiDev() async {
    if (_dispatching) return;
    setState(() => _dispatching = true);
    try {
      await _svc.cancelDev(widget.reqId);
      _dirty = true;
      await _load();
      if (mounted) showDunesToast(context, '已取消 AI 研发任务');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '取消失败：$e',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _dispatching = false);
    }
  }

  Widget _buildAiDevDispatchSection(DunesRequirementDetailResult d) {
    final latest = d.devJobs.isNotEmpty ? d.devJobs.first : null;
    final hasActive = latest != null && latest.isActive;
    final canRetry =
        latest != null &&
        (latest.status == 'failed' || latest.status == 'cancelled');
    final runner = d.runnerStatus;
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.62);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E).withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF0F766E).withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.rocket_launch_outlined,
                size: 15,
                color: Color(0xFF0F766E),
              ),
              const SizedBox(width: 6),
              const Text(
                'AI 自动研发派发（独立分支 + PR 审阅）',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F766E),
                ),
              ),
              const Spacer(),
              if (latest != null) _triageChip(latest.statusLabel, latest.statusColor),
            ],
          ),
          if (runner != null && runner.hint.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: runner.online
                        ? const Color(0xFF059669)
                        : const Color(0xFFD97706),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    runner.hint,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: runner.online
                          ? const Color(0xFF059669)
                          : const Color(0xFFB45309),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _targetRepo,
                  decoration: const InputDecoration(
                    labelText: '目标仓库',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'both', child: Text('前后端全栈')),
                    DropdownMenuItem(value: 'backend', child: Text('仅后端 (dunego)')),
                    DropdownMenuItem(value: 'frontend', child: Text('仅客户端 (duneapp)')),
                  ],
                  onChanged: hasActive
                      ? null
                      : (v) => setState(() => _targetRepo = v ?? 'both'),
                ),
              ),
              const SizedBox(width: 10),
              if (hasActive)
                OutlinedButton(
                  onPressed: _dispatching ? null : _cancelAiDev,
                  child: const Text('取消派发'),
                )
              else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                  ),
                  onPressed: _dispatching ? null : _dispatchToAiDev,
                  icon: Icon(
                    canRetry
                        ? Icons.refresh_rounded
                        : Icons.play_arrow_rounded,
                    size: 17,
                  ),
                  label: Text(
                    _dispatching
                        ? '派发中...'
                        : (canRetry ? '重试派发' : '派发 AI 研发'),
                  ),
                ),
            ],
          ),
          if (latest != null) ...[
            const SizedBox(height: 8),
            Text(
              '工单 #${latest.id} · ${latest.targetRepoLabel} · 分支 ${latest.branchName} · 派发人 ${latest.createdByName} (${latest.createdAt})',
              style: TextStyle(fontSize: 11.5, color: muted),
            ),
            if (latest.prUrl.isNotEmpty) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: latest.prUrl));
                  if (mounted) showDunesToast(context, '已复制 PR / 分支对比链接');
                },
                child: Text(
                  'PR / 对比链接（点击复制）：${latest.prUrl}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF2563EB),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
            if (latest.summary.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                latest.summary,
                style: TextStyle(fontSize: 12, color: muted, height: 1.45),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _saveAdminChanges() async {
    setState(() => _saving = true);
    try {
      await _svc.updateRequirement(
        widget.reqId,
        status: _status,
        priority: _priority,
        officialReply: _replyCtrl.text.trim(),
      );
      _dirty = true;
      await _load();
      if (!mounted) return;
      showDunesToast(context, '已保存状态与回复');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '保存失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty) return;
    try {
      await _svc.addComment(widget.reqId, content: text);
      _commentCtrl.clear();
      _dirty = true;
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '发送失败：${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              d == null ? '需求详情' : '#${d.requirement.id} ${d.requirement.title}',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(_dirty),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: _loading || d == null
            ? const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '提报人：${d.requirement.creatorName}  ·  模块：${dunesReqModuleLabel(d.requirement.module)}  ·  类型：${dunesReqTypeLabel(d.requirement.reqType)}  ·  ${d.requirement.createdAt}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    if (d.requirement.description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        '背景与痛点',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        d.requirement.description,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                    if (d.requirement.expectedEffect.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        '期望效果',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        d.requirement.expectedEffect,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                    if (d.requirement.images.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: d.requirement.images.map((img) {
                          final url = img.resolveUrl(widget.session);
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              url,
                              width: 110,
                              height: 110,
                              fit: BoxFit.cover,
                              headers: {
                                'Authorization':
                                    'Bearer ${widget.session.token}',
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const Divider(height: 24),
                    _buildAiTriageSection(d.requirement),
                    const SizedBox(height: 12),
                    _buildAiDevDispatchSection(d),
                    const Divider(height: 24),
                    const Text(
                      '处理状态与官方回复',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _status,
                            decoration: const InputDecoration(
                              labelText: '状态',
                              isDense: true,
                            ),
                            items: kDunesReqStatusOptions
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e.value,
                                    child: Text(e.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _status = v ?? _status),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _priority,
                            decoration: const InputDecoration(
                              labelText: '优先级',
                              isDense: true,
                            ),
                            items: kDunesReqPriorityOptions
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e.value,
                                    child: Text(e.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _priority = v ?? _priority),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _replyCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '官方回复 / 排期说明',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _copyAiDevPrompt,
                            icon: const Icon(
                              Icons.auto_awesome_outlined,
                              size: 16,
                            ),
                            label: const Text('复制 AI 开发提示词'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: _brandPurple,
                            ),
                            onPressed: _saving ? null : _saveAdminChanges,
                            child: Text(_saving ? '保存中...' : '保存处理结果'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 24),
                    Text(
                      '补充说明与讨论（${d.comments.length}）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final c in d.comments)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: DunesColors.resolve(
                              context,
                              const Color(0xFFF6F4FB),
                            ).withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${c.userName} · ${c.createdAt}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                c.content,
                                style: const TextStyle(fontSize: 12.8),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _commentCtrl,
                            decoration: const InputDecoration(
                              hintText: '补充使用场景或跟进备注...',
                              isDense: true,
                            ),
                            onSubmitted: (_) => _sendComment(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _sendComment,
                          child: const Text('发送'),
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

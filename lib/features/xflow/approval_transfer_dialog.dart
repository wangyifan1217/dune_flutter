import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import 'xflow_service.dart';

class ApprovalTransferChoice {
  const ApprovalTransferChoice({
    required this.userId,
    required this.userName,
    required this.reason,
  });

  final int userId;
  final String userName;
  final String reason;
}

Future<ApprovalTransferChoice?> showApprovalTransferDialog(
  BuildContext context, {
  required XflowService service,
  Set<int> excludeUserIds = const {},
}) {
  return showDialog<ApprovalTransferChoice>(
    context: context,
    builder: (_) => _ApprovalTransferDialog(
      service: service,
      excludeUserIds: excludeUserIds,
    ),
  );
}

class _ApprovalTransferDialog extends StatefulWidget {
  const _ApprovalTransferDialog({
    required this.service,
    required this.excludeUserIds,
  });

  final XflowService service;
  final Set<int> excludeUserIds;

  @override
  State<_ApprovalTransferDialog> createState() =>
      _ApprovalTransferDialogState();
}

class _ApprovalTransferDialogState extends State<_ApprovalTransferDialog> {
  final _searchCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const [];
  bool _searching = false;
  String _error = '';
  int _selectedId = 0;
  String _selectedName = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    _debounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_runSearch(q));
    });
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _searching = true;
      _error = '';
    });
    try {
      final rows = await widget.service.searchOrgUsers(query);
      if (!mounted || _searchCtrl.text.trim() != query) return;
      final filtered = rows.where((row) {
        final id = int.tryParse('${row['userId'] ?? row['id'] ?? ''}') ?? 0;
        return id > 0 && !widget.excludeUserIds.contains(id);
      }).toList(growable: false);
      setState(() {
        _results = filtered;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = friendlyErrorText(e, fallback: '搜索员工失败');
      });
    }
  }

  void _confirm() {
    if (_selectedId <= 0) {
      setState(() => _error = '请先选择转签对象');
      return;
    }
    final reason = _reasonCtrl.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = '请填写转签原因');
      return;
    }
    Navigator.of(context).pop(
      ApprovalTransferChoice(
        userId: _selectedId,
        userName: _selectedName,
        reason: reason,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('节点转签'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: '搜索转签对象（姓名/工号/手机）',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
              ),
              if (_selectedId > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFF1EEFB),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.person_outline, size: 16),
                      const SizedBox(width: 6),
                      Expanded(child: Text('已选：$_selectedName')),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setState(() {
                          _selectedId = 0;
                          _selectedName = '';
                        }),
                      ),
                    ],
                  ),
                ),
              ],
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _results.length,
                    itemBuilder: (_, idx) {
                      final row = _results[idx];
                      final id =
                          int.tryParse('${row['userId'] ?? row['id'] ?? ''}') ??
                          0;
                      final name =
                          (row['displayName'] ?? row['name'] ?? '').toString();
                      final dept = (row['departmentName'] ?? '').toString();
                      final title = (row['title'] ?? '').toString();
                      final subtitle = [
                        if (dept.isNotEmpty) dept,
                        if (title.isNotEmpty) title,
                      ].join(' · ');
                      return ListTile(
                        dense: true,
                        selected: id == _selectedId,
                        title: Text(name.isEmpty ? '用户 $id' : name),
                        subtitle: subtitle.isEmpty ? null : Text(subtitle),
                        onTap: () => setState(() {
                          _selectedId = id;
                          _selectedName = name.isEmpty ? '用户 $id' : name;
                          _error = '';
                        }),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _reasonCtrl,
                minLines: 2,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: '请填写转签原因（必填）',
                ),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  _error,
                  style: TextStyle(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.coral),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('确认转签'),
        ),
      ],
    );
  }
}

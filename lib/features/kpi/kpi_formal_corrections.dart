import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../profile/work_profile_kpi.dart';

Future<void> showKpiFormalCorrections(
  BuildContext context,
  AuthSession session, {
  required String month,
  WorkProfileKpiPerson? person,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) =>
        _CorrectionsDialog(session: session, month: month, person: person),
  );
}

class _CorrectionsDialog extends StatefulWidget {
  const _CorrectionsDialog({
    required this.session,
    required this.month,
    this.person,
  });
  final AuthSession session;
  final String month;
  final WorkProfileKpiPerson? person;
  @override
  State<_CorrectionsDialog> createState() => _CorrectionsDialogState();
}

class _CorrectionsDialogState extends State<_CorrectionsDialog> {
  late Future<List<Map<String, dynamic>>> _items;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  dynamic _unwrap(dynamic response) {
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        (decoded is Map && decoded['success'] == false)) {
      throw Exception(
        decoded is Map
            ? (decoded['message'] ?? decoded['error'] ?? '操作失败')
            : '操作失败',
      );
    }
    return decoded is Map && decoded.containsKey('data')
        ? decoded['data']
        : decoded;
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final query = Uri(queryParameters: {'month': widget.month}).query;
    final data = _unwrap(
      await dunesHttpGet(widget.session, '/kpi/formal/corrections?$query'),
    );
    return (data as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  void _refresh() {
    _items = _load();
  }

  Future<void> _submit() async {
    final person = widget.person;
    if (person == null) return;
    final score = TextEditingController(text: '${person.mainScore}');
    final coefficient = TextEditingController(text: '${person.coefficient}');
    final reason = TextEditingController();
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('申请更正正式绩效'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${person.userName} · ${widget.month}\n申请通过主管和 HR 审核后生效。'),
              TextField(
                controller: score,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '更正后总分（0–100）'),
              ),
              TextField(
                controller: coefficient,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '更正后绩效系数'),
              ),
              TextField(
                controller: reason,
                maxLines: 3,
                decoration: const InputDecoration(labelText: '更正原因'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final s = double.tryParse(score.text.trim());
              final c = double.tryParse(coefficient.text.trim());
              if (s == null ||
                  !s.isFinite ||
                  s < 0 ||
                  s > 100 ||
                  c == null ||
                  !c.isFinite ||
                  c < 0 ||
                  reason.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('请填写有效分数、系数和更正原因')),
                );
                return;
              }
              Navigator.pop(ctx, {
                'month': widget.month,
                'userId': person.userId,
                'score': s,
                'coefficient': c,
                'reason': reason.text.trim(),
              });
            },
            child: const Text('提交申请'),
          ),
        ],
      ),
    );
    if (data == null || !mounted) return;
    await _perform('/kpi/formal/corrections', data);
  }

  Future<void> _decide(Map<String, dynamic> item, bool approve) async {
    final note = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? '确认通过' : '确认驳回'),
        content: TextField(
          controller: note,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '审批意见（必填）'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (note.text.trim().isNotEmpty) {
                Navigator.pop(ctx, note.text.trim());
              }
            },
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    await _perform('/kpi/formal/corrections/${item['id']}/decision', {
      'decision': approve ? 'approve' : 'reject',
      'note': value,
    });
  }

  Future<void> _perform(String path, Map<String, dynamic> data) async {
    setState(() => _busy = true);
    try {
      _unwrap(
        await dunesHttpPost(widget.session, path, body: jsonEncode(data)),
      );
      if (!mounted) return;
      setState(_refresh);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('操作已提交')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.month} · 绩效更正'),
    content: SizedBox(
      width: 600,
      height: 400,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (ctx, snapshot) {
          if (snapshot.hasError) return Text('加载失败：${snapshot.error}');
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.data!;
          if (items.isEmpty) return const Center(child: Text('暂无更正申请'));
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (ctx, i) {
              final item = items[i];
              final status = '${item['status']}';
              final canReview =
                  (status == 'supervisor' &&
                      item['supervisorId'] == widget.session.userId) ||
                  (status == 'hr' && widget.session.hrPerformanceHrAccess);
              final label =
                  const {
                    'supervisor': '待直属主管审批',
                    'hr': '待 HR 审核',
                    'approved': '已通过',
                    'rejected': '已驳回',
                  }[status] ??
                  status;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item['userName'] ?? item['userId']} · $label',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '分数：${item['previousScore'] ?? '—'} → ${item['proposedScore']}   系数：${item['previousCoefficient'] ?? '—'} → ${item['proposedCoefficient']}',
                      ),
                      Text('原因：${item['reason']}'),
                      Text(
                        '申请人：${item['requesterName'] ?? '—'} · ${item['createdAt'] ?? ''}',
                      ),
                      if ('${item['supervisorNote'] ?? ''}'.isNotEmpty)
                        Text(
                          '主管意见（${item['supervisorActorName'] ?? '跳过'} ${item['supervisorAt'] ?? ''}）：${item['supervisorNote']}',
                        ),
                      if ('${item['hrNote'] ?? ''}'.isNotEmpty)
                        Text(
                          'HR 意见（${item['hrActorName'] ?? ''} ${item['hrAt'] ?? ''}）：${item['hrNote']}',
                        ),
                      if (canReview)
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _decide(item, false),
                              child: const Text('驳回'),
                            ),
                            FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () => _decide(item, true),
                              child: const Text('通过'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
    actions: [
      if (widget.person?.formalLocked == true)
        TextButton(
          onPressed: _busy ? null : _submit,
          child: const Text('申请更正'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}

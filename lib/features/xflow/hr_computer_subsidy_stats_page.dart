import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../shell/dunes_toast.dart';
import '../auth/auth_session.dart';
import 'xflow_service.dart';

/// 电脑补贴统计与定期核查页（沙丘 / IPGUARD 监管）。
class HrComputerSubsidyStatsPage extends StatefulWidget {
  const HrComputerSubsidyStatsPage({
    super.key,
    required this.session,
    this.onBack,
  });

  final AuthSession session;
  final VoidCallback? onBack;

  @override
  State<HrComputerSubsidyStatsPage> createState() =>
      _HrComputerSubsidyStatsPageState();
}

class _HrComputerSubsidyStatsPageState
    extends State<HrComputerSubsidyStatsPage> {
  late final XflowService _service = XflowService(session: widget.session);
  bool _loading = true;
  bool _canManage = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.fetchComputerSubsidies();
      if (!mounted) return;
      final rawItems = (data['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
      setState(() {
        _canManage = data['canManage'] == true;
        _items = rawItems;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _changeStatus(int id, String status, String label) async {
    try {
      await _service.updateComputerSubsidyStatus(
        id: id,
        status: status,
        reason: label,
      );
      if (!mounted) return;
      showDunesToast(context, '已更新补贴状态为：$label');
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, e.toString(), kind: DunesToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final ink = DunesColors.resolve(context, const Color(0xFF1D1B29));
    final sub = DunesColors.resolve(context, DunesColors.text3);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        leading: widget.onBack == null
            ? null
            : BackButton(onPressed: widget.onBack),
        title: const Text('电脑补贴统计与核查'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Text(_error!, style: TextStyle(color: sub)),
            )
          : _items.isEmpty
          ? Center(
              child: Text(
                '暂无电脑补贴台账记录',
                style: TextStyle(fontSize: 14, color: sub),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = _items[index];
                final id = (item['id'] as num?)?.toInt() ?? 0;
                final status = '${item['status'] ?? 'PENDING'}';
                final applicant = '${item['applicantName'] ?? ''}';
                final dept = '${item['departmentName'] ?? ''}';
                final postCat = '${item['postCategory'] ?? ''}';
                final brand = '${item['brand'] ?? ''}';
                final model = '${item['model'] ?? ''}';
                final serial = '${item['serialNo'] ?? ''}';
                final monthly = (item['monthlyYuan'] as num? ?? 0)
                    .toStringAsFixed(2);
                final remaining =
                    (item['remainingMonths'] as num?)?.toInt() ?? 0;
                final ipguard = '${item['itIpguardCompat'] ?? ''}';

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: DunesColors.resolve(context, DunesColors.border),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$applicant · $dept（$postCat）',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ),
                          _statusChip(status),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '设备：$brand $model  ·  序列号：${serial.isEmpty ? '—' : serial}',
                        style: TextStyle(fontSize: 12.5, color: sub),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '月补贴：$monthly 元/月  ·  剩余期数：$remaining 个月  ·  IPGUARD：${ipguard.isEmpty ? '待核查' : ipguard}',
                        style: TextStyle(fontSize: 12.5, color: sub),
                      ),
                      if (_canManage && id > 0) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (status != 'PAUSED')
                              OutlinedButton(
                                onPressed: () =>
                                    _changeStatus(id, 'PAUSED', '人事暂停核查'),
                                child: const Text('暂停'),
                              ),
                            if (status == 'PAUSED')
                              FilledButton.tonal(
                                onPressed: () =>
                                    _changeStatus(id, 'ACTIVE', '人事确认恢复'),
                                child: const Text('恢复'),
                              ),
                            if (status != 'TERMINATED')
                              OutlinedButton(
                                onPressed: () =>
                                    _changeStatus(id, 'TERMINATED', '人事确认终止'),
                                child: const Text('终止'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _statusChip(String status) {
    final (label, color) = switch (status) {
      'ACTIVE' => ('发放中', const Color(0xFF1F9D68)),
      'PAUSED' => ('已暂停', const Color(0xFFD9822B)),
      'TERMINATED' => ('已终止', const Color(0xFFD14343)),
      _ => ('审批中', const Color(0xFF6B4FD1)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

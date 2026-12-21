import 'package:flutter/material.dart';

import '../../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import 'payroll_report_service.dart';

class PayslipCard extends StatefulWidget {
  const PayslipCard({
    super.key,
    required this.session,
    required this.month,
    this.masked = true,
    this.onRequestUnlock,
    this.loadAmounts,
  });

  final AuthSession session;
  final String month;
  final bool masked;
  final VoidCallback? onRequestUnlock;
  final Future<Map<String, dynamic>> Function(String month)? loadAmounts;

  @override
  State<PayslipCard> createState() => _PayslipCardState();
}

class _PayslipCardState extends State<PayslipCard> {
  Map<String, dynamic>? _amounts;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.masked) {
      _loadPayslip();
    }
  }

  @override
  void didUpdateWidget(covariant PayslipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final monthChanged = oldWidget.month != widget.month;
    final unlockedNow = oldWidget.masked && !widget.masked;
    if (monthChanged) {
      _amounts = null;
      _error = null;
    }
    if (widget.masked) {
      return;
    }
    if (monthChanged ||
        unlockedNow ||
        (_amounts == null && !_loading && _error == null)) {
      _loading = true;
      _error = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.masked) {
          _loadPayslip();
        }
      });
    }
  }

  Future<void> _loadPayslip() async {
    final month = widget.month;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final load =
          widget.loadAmounts ?? PayslipService(widget.session).fetchMyPayslip;
      final amounts = await load(month);
      if (!mounted || widget.month != month) return;
      setState(() {
        _amounts = amounts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || widget.month != month) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF1A1728) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE7E1F4);
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);

    const groups = <String, (Color, List<String>)>{
      '应发项': (
        Color(0xFF6B4FD1),
        [
          '基本工资',
          '绩效工资',
          '交通补贴',
          '差旅补贴',
          '社保补贴',
          '通讯补贴',
          '全勤奖励',
          '岗位津贴',
          '其他应发',
        ],
      ),
      '应扣项': (Color(0xFFD9822B), ['其他应扣']),
      '代扣项': (Color(0xFF2F7E9E), ['社保代扣', '公积金代扣', '本期个税']),
    };

    final amounts = _amounts;
    bool visible(String key) =>
        (num.tryParse('${amounts?[key] ?? ''}') ?? 0) != 0;

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1F1738).withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: DunesColors.brandPurple.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.receipt_long_rounded,
                  size: 17,
                  color: DunesColors.brandPurple,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '本月工资条',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    Text(
                      widget.masked ? '已开启隐私脱敏保护' : '来自 HR 导入的本月工资明细',
                      style: TextStyle(fontSize: 11.5, color: sub),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFFF3F0FA),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  widget.month,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white70 : DunesColors.brandPurple,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (widget.masked) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? const [Color(0xFF251F3D), Color(0xFF1E1A30)]
                      : const [Color(0xFFF7F4FE), Color(0xFFF1ECFC)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: DunesColors.brandPurple.withValues(alpha: 0.18),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '实发金额',
                          style: TextStyle(fontSize: 12, color: sub),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '¥****',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onRequestUnlock != null)
                    FilledButton.icon(
                      onPressed: widget.onRequestUnlock,
                      style: FilledButton.styleFrom(
                        backgroundColor: DunesColors.brandPurple,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text(
                        '解锁查看明细',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ] else if (_loading) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: DunesColors.brandPurple,
                ),
              ),
            ),
          ] else if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : const Color(0xFFFAF9FD),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 18, color: sub),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(fontSize: 13, color: sub),
                    ),
                  ),
                  TextButton(onPressed: _loadPayslip, child: const Text('重试')),
                ],
              ),
            ),
          ] else if (amounts != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF281D4F), Color(0xFF4B32A8)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '实发金额',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '¥ ${amounts['实发金额'] ?? '—'}',
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      '已同步',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9CF2DF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final group in groups.entries)
              if (group.value.$2.any(visible)) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : const Color(0xFFFAF9FD),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: group.value.$1,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            group.key,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final key in group.value.$2.where(visible))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.5),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  key,
                                  style: TextStyle(fontSize: 13, color: sub),
                                ),
                              ),
                              Text(
                                '¥ ${amounts[key]}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';

/// All imported amounts stay visible here, except zero-valued wage items.
/// Values come from the import and are never recalculated by the client.
class PayslipAmountDetails extends StatelessWidget {
  const PayslipAmountDetails({super.key, required this.amounts});

  final Map<String, dynamic> amounts;

  static const groups = <String, List<String>>{
    '应发项': [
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
    '应扣项': ['其他应扣'],
    '代扣项': ['社保代扣', '公积金代扣', '本期个税'],
    '人力成本参考': ['公司社保', '公司公积金', '服务费及税费'],
  };

  bool _visible(String key) {
    final value = amounts[key]?.toString().trim() ?? '';
    if (value.isEmpty) return false;
    final number = num.tryParse(value);
    return number == null || number != 0;
  }

  @override
  Widget build(BuildContext context) {
    Color color(
      Color value, {
      DunesColorRole role = DunesColorRole.foreground,
    }) => DunesColors.resolve(context, value, role: role);
    final known = {'实发金额', ...groups.values.expand((fields) => fields)};
    final sections = {
      ...groups,
      '其他导入项': amounts.keys.where((key) => !known.contains(key)).toList(),
    };
    Widget amountRow(String key, {bool prominent = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            key,
            style: TextStyle(fontSize: 13, color: color(DunesColors.text2)),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: SelectableText(
            '¥ ${amounts[key] ?? '—'}',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: prominent ? 20 : 13,
              fontWeight: FontWeight.w700,
              color: color(
                prominent ? DunesColors.brandPurpleDeep : DunesColors.text,
              ),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color(
              DunesColors.brandPurpleSoft,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: amountRow('实发金额', prominent: true),
        ),
        for (final section in sections.entries)
          if (section.value.any(_visible))
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    section.key,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: color(DunesColors.brandPurpleDeep),
                    ),
                  ),
                  if (section.key == '人力成本参考')
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '仅供计算人力成本使用',
                        style: TextStyle(
                          fontSize: 11,
                          color: color(DunesColors.text3),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 600 ? 2 : 1;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 24) / columns;
                      return Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        children: [
                          for (final key in section.value.where(_visible))
                            SizedBox(width: width, child: amountRow(key)),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

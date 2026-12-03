import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:dunes_app/features/xflow/xflow_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('劳动合同结束日期按周年前一天计算，闰日按目标月最后一天处理', () {
    expect(xflowLaborContractEndDate('2026-11-02', '3'), '2029-11-01');
    expect(xflowLaborContractEndDate('2024-02-29', '1'), '2025-02-27');
    expect(xflowLaborContractEndDate('2024-02-29', '4'), '2028-02-28');
    expect(xflowLaborContractEndDate('', '3'), '');
    expect(xflowLaborContractEndDate('2026-11-02', ''), '');
  });

  test('签约类型不含劳动合同时，员工卡片的合同日期不必填', () {
    const dateCond = 'laborSigningTypes=劳动合同';
    final field = XflowField.fromJson({
      'key': 'laborContractParties',
      'label': '签约主体',
      'type': 'dynamicList',
      'itemLayout': 'card',
      'itemTitle': '员工',
      'minItems': 1,
      'columns': [
        {'key': 'partyA', 'label': '甲方', 'required': true},
        {'key': 'partyB', 'label': '乙方', 'required': true},
        {
          'key': 'contractStartDate',
          'label': '合同开始日期',
          'type': 'date',
          'required': true,
          'visibleWhen': dateCond,
        },
        {
          'key': 'contractEndDate',
          'label': '合同结束日期',
          'type': 'date',
          'required': true,
          'visibleWhen': dateCond,
        },
      ],
    });
    final rows = [
      {'partyA': '某某有限公司', 'partyB': '员工一'},
    ];
    expect(
      field.missingRequiredGroupLabels(rows, {
        'laborSigningTypes': ['保密协议'],
      }),
      isEmpty,
    );
    expect(
      field.missingRequiredGroupLabels(rows, {
        'laborSigningTypes': ['劳动合同', '保密协议'],
      }),
      ['员工1合同开始日期', '员工1合同结束日期'],
    );
  });
}

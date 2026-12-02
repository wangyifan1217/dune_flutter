import 'package:dunes_app/features/xflow/xflow_form_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('劳动合同结束日期按周年前一天计算，闰日按目标月最后一天处理', () {
    expect(xflowLaborContractEndDate('2026-11-02', '3'), '2029-11-01');
    expect(xflowLaborContractEndDate('2024-02-29', '1'), '2025-02-27');
    expect(xflowLaborContractEndDate('2024-02-29', '4'), '2028-02-28');
    expect(xflowLaborContractEndDate('', '3'), '');
    expect(xflowLaborContractEndDate('2026-11-02', ''), '');
  });
}

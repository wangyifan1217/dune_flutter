import 'package:dunes_app/features/payroll/payroll_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('import instants are displayed in Beijing time', () {
    expect(
      payrollImportBeijingTime('2026-12-10T10:30:15Z'),
      '2026-12-10 18:30:15',
    );
    expect(
      payrollImportBeijingTime('2026-12-10T18:30:15+08:00'),
      '2026-12-10 18:30:15',
    );
    expect(
      payrollImportBeijingTime('2026-12-10T20:30:15+00:00'),
      '2026-12-11 04:30:15',
    );
    expect(
      payrollImportBeijingTime('2026-12-10T05:30:15-05:00'),
      '2026-12-10 18:30:15',
    );
  });

  test('missing or unknown formats are not guessed', () {
    expect(payrollImportBeijingTime(null), '—');
    expect(
      payrollImportBeijingTime('2026-12-10 10:30:15'),
      '2026-12-10 10:30:15',
    );
    expect(payrollImportBeijingTime('invalid'), 'invalid');
  });
}

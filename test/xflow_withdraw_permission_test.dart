import 'package:dunes_app/features/xflow/xflow_detail_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('withdraw is limited to the creator and approval initiator', () {
    bool allowed({
      int userId = 1,
      int creator = 1,
      int initiator = 1,
      String status = 'PENDING',
      bool hasTrail = true,
      bool isApprover = false,
    }) => canWithdrawXflowSubmission(
      userId: userId,
      createdById: creator,
      initiatorId: initiator,
      status: status,
      hasTrail: hasTrail,
      isApprover: isApprover,
    );

    expect(allowed(), isTrue);
    expect(allowed(userId: 2), isFalse);
    expect(allowed(initiator: 2), isFalse);
    expect(allowed(creator: 2), isFalse);
    expect(allowed(userId: 0, creator: 0, initiator: 0), isFalse);
    expect(allowed(status: 'APPROVED'), isFalse);
    expect(allowed(hasTrail: false), isFalse);
    expect(allowed(isApprover: true), isFalse);
  });
}

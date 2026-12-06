import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/providers/user_provider.dart';
import '../../../packages/kelivo/test/support/business_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'host identity is read only and never loads or writes local profile',
    () async {
    final harness = await createBusinessTestHarness();
    final user = UserProvider(preferences: harness.preferences, hostName: '王奕凡');
      user.setDefaultNameIfUnset('User');
      await user.setName('其他姓名');
      await user.setAvatarUrl('https://example.com/avatar.png');
      await user.setAvatarEmoji('😀');
      await user.resetAvatar();
      expect(user.name, '王奕凡');
      expect(user.avatarValue, isNull);
      user.dispose();
    },
  );
}

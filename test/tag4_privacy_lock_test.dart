import 'package:dunes_app/features/profile/tag4/tag4_privacy_lock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Tag4PrivacyLockStore saves, verifies, locks, and clears', () async {
    SharedPreferences.setMockInitialValues({});
    const uid = 42;

    expect(await Tag4PrivacyLockStore.configuredMethod(uid), isNull);
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isFalse);

    await Tag4PrivacyLockStore.saveSecret(
      userId: uid,
      method: Tag4LockMethod.pattern,
      secret: '0-1-2-5',
    );
    expect(
      await Tag4PrivacyLockStore.configuredMethod(uid),
      Tag4LockMethod.pattern,
    );
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isTrue);

    Tag4PrivacyLockStore.lock(uid);
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isFalse);

    expect(
      await Tag4PrivacyLockStore.verifySecret(userId: uid, secret: '0-1-2-4'),
      isFalse,
    );
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isFalse);

    expect(
      await Tag4PrivacyLockStore.verifySecret(userId: uid, secret: '0-1-2-5'),
      isTrue,
    );
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isTrue);

    await Tag4PrivacyLockStore.clearSecret(uid);
    expect(await Tag4PrivacyLockStore.configuredMethod(uid), isNull);
    expect(Tag4PrivacyLockStore.isSessionUnlocked(uid), isFalse);
  });
}

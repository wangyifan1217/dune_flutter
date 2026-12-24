import 'package:flutter_test/flutter_test.dart';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/conversation/conversation_service.dart';
import 'package:dunes_app/features/profile/tag4/tag4_dune_avatar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final service = ConversationService(
    session: AuthSession.fromJson(const {
      'userId': 1,
      'apiBase': 'http://localhost:8080',
    }),
  );

  test('取图顺序：直链 > objectKey > 预设 > 没有', () {
    expect(
      DuneAvatar.resolve(
        service: service,
        url: 'https://cdn.example.com/a.png',
        objectKey: 'b.png',
        preset: 'cartoon-01',
      )!.url,
      'https://cdn.example.com/a.png',
    );
    expect(
      DuneAvatar.resolve(
        service: service,
        objectKey: 'b.png',
        preset: 'cartoon-01',
      )!.url,
      contains('objectKey=b.png'),
    );
    expect(
      DuneAvatar.resolve(service: service, preset: 'cartoon-01')!.svg,
      isNotNull,
    );
    expect(DuneAvatar.resolve(service: service), isNull);
    expect(DuneAvatar.resolve(service: service, preset: '不存在'), isNull);
  });

  testWidgets('预设头像会画成图并通知画布', (tester) async {
    final avatar = DuneAvatar.resolve(service: service, preset: 'cartoon-03')!;
    var notified = 0;
    void listen() => notified++;
    DuneAvatarStore.instance.addListener(listen);
    addTearDown(() => DuneAvatarStore.instance.removeListener(listen));
    await tester.runAsync(() async {
      DuneAvatarStore.instance.request([avatar]);
      for (var i = 0; i < 50 && notified == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(notified, 1);
    expect(DuneAvatarStore.instance.imageOf(avatar)!.width, 128);
  });
}

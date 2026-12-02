import 'dart:convert';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/qianji/qianji_chat_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const session = AuthSession(
  phone: '',
  userId: 7,
  token: 'test',
  apiBase: 'https://example.com',
  roles: [],
);

void main() {
  test('decodes fragmented UTF-8 events and final result', () async {
    final bytes = utf8.encode(
      'event: progress\ndata: {"message":"正在检索"}\n\nevent: delta\ndata: {"text":"已核对","meetingSources":[{"meetingId":42}]}\n\nevent: done\ndata: {"id":5,"reply":"已核对"}\n\n',
    );
    final service = QianjiChatService(
      session,
      clientFactory: () => MockClient.streaming((request, body) async {
        expect(request.headers['Accept'], 'text/event-stream');
        return http.StreamedResponse(
          Stream.fromIterable([
            for (final byte in bytes) [byte],
          ]),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
    );
    final progress = <String>[];
    final deltas = <String>[];
    final result = await service.sendStreaming(
      1,
      '会议纪要',
      '问题',
      onProgress: progress.add,
      onDelta: (text, sources) {
        deltas.add(text);
        expect(sources.single['meetingId'], 42);
      },
    );
    expect(progress, ['正在检索']);
    expect(deltas, ['已核对']);
    expect(result['id'], 5);
  });

  test(
    'fails closed on truncated stream and supports old JSON server',
    () async {
      for (final complete in [false, true]) {
        final service = QianjiChatService(
          session,
          clientFactory: () => MockClient(
            (request) async => complete
                ? http.Response(
                    '{"success":true,"data":{"id":9,"reply":"结果"}}',
                    200,
                    headers: {'content-type': 'application/json; charset=utf-8'},
                  )
                : http.Response(
                    'event: progress\ndata: {"message":"查询"}\n\n',
                    200,
                    headers: {'content-type': 'text/event-stream; charset=utf-8'},
                  ),
          ),
        );
        final future = service.sendStreaming(
          1,
          '会议纪要',
          '问题',
          onProgress: (_) {},
          onDelta: (_, _) {},
        );
        if (complete) {
          expect((await future)['id'], 9);
        } else {
          await expectLater(future, throwsException);
        }
      }
    },
  );
}

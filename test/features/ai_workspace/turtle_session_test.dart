import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/ai_workspace/kelivo_host.dart';
import 'package:dunes_app/features/auth/auth_session.dart';

AuthSession session({
  int id = 1,
  String token = 'token',
  String base = 'https://example.com',
  String type = 'ORG',
}) => AuthSession(
  phone: '',
  userId: id,
  token: token,
  apiBase: base,
  roles: const [],
  userType: type,
);

void main() {
  test('Turtle follows the current signed-in Dune account', () {
    final original = session();
    expect(turtleSessionMatches(original, null), isFalse);
    expect(turtleSessionMatches(original, session(token: '')), isFalse);
    expect(turtleSessionMatches(original, session(id: 2)), isFalse);
    expect(
      turtleSessionMatches(original, session(base: 'https://other.com')),
      isFalse,
    );
    expect(turtleSessionMatches(original, session(type: 'EXTERNAL')), isFalse);
    expect(
      turtleSessionMatches(
        original,
        session(token: 'refreshed', base: 'https://example.com/'),
      ),
      isTrue,
    );
  });
}

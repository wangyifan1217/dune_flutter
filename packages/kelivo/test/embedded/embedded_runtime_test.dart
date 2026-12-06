import 'dart:io';

import 'package:Kelivo/embedded/embedded_runtime.dart';
import 'package:Kelivo/utils/app_directories.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('opens and closes an isolated account database', () async {
    final root = await Directory.systemTemp.createTemp('kelivo-embedded-test-');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    final runtime = await KelivoEmbeddedRuntime.open(root);
    expect((await AppDirectories.getAppDataDirectory()).path, root.path);
    await expectLater(KelivoEmbeddedRuntime.open(root), throwsStateError);
    await runtime.close();
    await runtime.close();
  });
}

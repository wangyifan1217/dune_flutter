import 'dart:io';

import 'package:Kelivo/utils/app_directories.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    AppDirectories.setEmbeddedDirectory(null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('embedded assets use the host-provided directory', () async {
    final root = Directory('test-account-directory').absolute;
    AppDirectories.setEmbeddedDirectory(root);

    expect((await AppDirectories.getAppDataDirectory()).path, root.path);
    expect((await AppDirectories.getUploadDirectory()).parent.path, root.path);
  });

  test('embedded iOS content does not escape into shared Documents', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final root = Directory('test-account-directory').absolute;
    AppDirectories.setEmbeddedDirectory(root);

    expect((await AppDirectories.getContentDirectory()).path, root.path);
    debugDefaultTargetPlatformOverride = null;
  });
}

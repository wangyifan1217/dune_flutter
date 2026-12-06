import 'dart:io';

import 'package:Kelivo/embedded/embedded_asset_bundle.dart';
import 'package:Kelivo/utils/app_directories.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class RecordingBundle extends CachingAssetBundle {
  String? lastKey;
  @override
  Future<ByteData> load(String key) async {
    lastKey = key;
    return ByteData(0);
  }
}

void main() {
  tearDown(() => AppDirectories.setEmbeddedDirectory(null));

  test(
    'qualifies original asset and shader paths only when embedded',
    () async {
      expect(
        resolveKelivoAssetKey('assets/icons/list.svg'),
        'assets/icons/list.svg',
      );
      AppDirectories.setEmbeddedDirectory(Directory('embedded-account'));
      final delegate = RecordingBundle();
      await KelivoEmbeddedAssetBundle(delegate).load('assets/icons/list.svg');
      expect(delegate.lastKey, 'packages/Kelivo/assets/icons/list.svg');
      expect(
        resolveKelivoAssetKey('shaders/browser_switch_lens.frag'),
        'packages/Kelivo/shaders/browser_switch_lens.frag',
      );
      expect(resolveKelivoAssetKey('AssetManifest.bin'), 'AssetManifest.bin');
    },
  );
}

import 'package:flutter/services.dart';

import '../utils/app_directories.dart';

/// Assets in a dependency package use Flutter's package-qualified keys.
String resolveKelivoAssetKey(String key) =>
    AppDirectories.isEmbedded &&
        (key.startsWith('assets/') || key.startsWith('shaders/'))
    ? 'packages/Kelivo/$key'
    : key;

class KelivoEmbeddedAssetBundle extends CachingAssetBundle {
  KelivoEmbeddedAssetBundle(this.delegate);

  final AssetBundle delegate;

  @override
  Future<ByteData> load(String key) =>
      delegate.load(resolveKelivoAssetKey(key));
}

import 'dart:typed_data';

import 'tag4_dune_avatar_disk_stub.dart'
    if (dart.library.io) 'tag4_dune_avatar_disk_io.dart'
    as impl;

/// 沙丘头像的小图落在本机缓存目录，下次打开直接读，不用再下载一遍。
/// 只存裁好的头像，不存姓名、分数、工资。读不到或出错都返回 null。
Future<Uint8List?> readDuneAvatarFile(String key) =>
    impl.readDuneAvatarFile(key);

Future<void> writeDuneAvatarFile(String key, Uint8List bytes) =>
    impl.writeDuneAvatarFile(key, bytes);

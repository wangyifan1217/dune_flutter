import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// 过期后重新下载，免得有人换了头像还一直显示旧的。
const Duration _maxAge = Duration(days: 3);

Future<Directory>? _directory;

Future<Directory> _open() async {
  // 系统缓存目录：空间不够时由系统清理。
  final root = await getTemporaryDirectory();
  return Directory(
    '${root.path}${Platform.pathSeparator}tag4-dune-avatar',
  ).create(recursive: true);
}

Future<File> _fileOf(String key) async {
  final directory = await (_directory ??= _open());
  final name = sha1.convert(utf8.encode(key)).toString();
  return File('${directory.path}${Platform.pathSeparator}$name.png');
}

Future<Uint8List?> readDuneAvatarFile(String key) async {
  try {
    final file = await _fileOf(key);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    if (DateTime.now().difference(stat.modified) > _maxAge) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Future<void> writeDuneAvatarFile(String key, Uint8List bytes) async {
  try {
    final file = await _fileOf(key);
    // 先写临时文件再改名，写到一半退出也不会留下坏图。
    final draft = File('${file.path}.part');
    await draft.writeAsBytes(bytes, flush: true);
    await draft.rename(file.path);
  } catch (_) {
    // 缓存写不进去不影响显示。
  }
}

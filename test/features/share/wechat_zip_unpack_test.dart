import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dunes_app/features/share/external_share_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('自动拆包微信导出的 聊天记录_*.zip，提取真实 GIF 并过滤占位文本', () async {
    final tmp = await Directory.systemTemp.createTemp('wechat_zip_test_');
    addTearDown(() => tmp.delete(recursive: true));

    final gifBytes = <int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0];
    final txtBytes = utf8.encode('张三 2026-12-21 20:00:12: [图片]\n');

    final archive = Archive()
      ..addFile(ArchiveFile('聊天记录.txt', txtBytes.length, txtBytes))
      ..addFile(
        ArchiveFile(
          '聊天记录内的图片、视频和文件/funny.gif',
          gifBytes.length,
          gifBytes,
        ),
      );
    final zipData = ZipEncoder().encode(archive);
    final zipFile = File('${tmp.path}/聊天记录_20261221_200012.zip');
    await zipFile.writeAsBytes(zipData);

    final normalized = await ExternalShareService.normalizeIncomingPayload(
      SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: zipFile.path,
            name: '聊天记录_20261221_200012.zip',
            mimeType: 'application/zip',
            size: zipData.length,
          ),
        ],
      ),
      extractBaseDir: tmp,
    );

    expect(normalized.files.length, 1);
    expect(normalized.files.first.name, 'funny.gif');
    expect(normalized.files.first.mimeType, 'image/gif');
    expect(normalized.files.first.isImage, isTrue);
    expect(normalized.text, isEmpty);
  });

  test('普通用户 zip 压缩包保持原样不误拆', () async {
    final tmp = await Directory.systemTemp.createTemp('normal_zip_test_');
    addTearDown(() => tmp.delete(recursive: true));

    final docBytes = utf8.encode('hello');
    final archive = Archive()
      ..addFile(ArchiveFile('notes.txt', docBytes.length, docBytes));
    final zipData = ZipEncoder().encode(archive);
    final zipFile = File('${tmp.path}/项目资料.zip');
    await zipFile.writeAsBytes(zipData);

    final normalized = await ExternalShareService.normalizeIncomingPayload(
      SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: zipFile.path,
            name: '项目资料.zip',
            mimeType: 'application/zip',
            size: zipData.length,
          ),
        ],
      ),
      extractBaseDir: tmp,
    );

    expect(normalized.files.length, 1);
    expect(normalized.files.first.name, '项目资料.zip');
  });

  test('微信直接转发图片或文件附带 ·[图片]/·[文件] 文件名占位文本时自动过滤', () async {
    final imgNormalized = await ExternalShareService.normalizeIncomingPayload(
      const SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: '/tmp/微信图片_202612232128_1.jpg',
            name: '微信图片_202612232128_1.jpg',
            mimeType: 'image/jpeg',
            size: 1024,
          ),
        ],
        text: '·[图片] 微信图片_202612232128_1.jpg',
      ),
    );
    expect(imgNormalized.files.length, 1);
    expect(imgNormalized.text, isEmpty);

    final fileNormalized = await ExternalShareService.normalizeIncomingPayload(
      const SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: '/tmp/能源科技业务港股并购BP_移动修复版.html',
            name: '能源科技业务港股并购BP_移动修复版.html',
            mimeType: 'text/html',
            size: 48300,
          ),
        ],
        text: '·[文件] 能源科技业务港股并购BP_移动修复版.html',
      ),
    );
    expect(fileNormalized.files.length, 1);
    expect(fileNormalized.text, isEmpty);

    final bareNameNormalized =
        await ExternalShareService.normalizeIncomingPayload(
      const SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: '/tmp/季度报告.pdf',
            name: '季度报告.pdf',
            mimeType: 'application/pdf',
            size: 2048,
          ),
        ],
        text: '季度报告.pdf',
      ),
    );
    expect(bareNameNormalized.text, isEmpty);
  });

  test('转发文件同时附带用户真实留言时保留留言文本', () async {
    final normalized = await ExternalShareService.normalizeIncomingPayload(
      const SharedIncomingPayload(
        files: [
          SharedIncomingFile(
            path: '/tmp/能源科技业务港股并购BP_移动修复版.html',
            name: '能源科技业务港股并购BP_移动修复版.html',
            mimeType: 'text/html',
            size: 48300,
          ),
        ],
        text: '麻烦今天看一下这个BP',
      ),
    );
    expect(normalized.files.length, 1);
    expect(normalized.text, '麻烦今天看一下这个BP');
  });
}

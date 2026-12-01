import 'dart:typed_data';

import 'package:dunes_app/features/chat/chat_image_batch_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('未编辑图片默认使用原始字节和文件名', () async {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final draft = ChatImageDraft(bytes: bytes, fileName: 'photo.png');

    expect(draft.sendAsOriginal, isTrue);
    expect(draft.uploadFileName, 'photo.png');
    expect(await draft.bytesForUpload(), bytes);
  });
}

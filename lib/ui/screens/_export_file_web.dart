// 把 bytes 转成 share_plus 可分享的 XFile (web 实现).
//
// web 没 dart:io. cross_file 的 XFile.fromData 会用 blob URL, share_plus 走 Web Share API
// (浏览器支持时) 或者 fallback 触发下载.

import 'dart:typed_data';

// XFile 是 cross_file 的, 但 share_plus 已经 re-export, 直接从这拿就不用加新 dep.
import 'package:share_plus/share_plus.dart';

Future<XFile> bytesToShareableFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
}) async {
  return XFile.fromData(
    bytes,
    mimeType: mimeType,
    name: name,
    length: bytes.length,
  );
}

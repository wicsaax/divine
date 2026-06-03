// 把 bytes 转成 share_plus 可分享的 XFile (web 实现).
//
// web 没 dart:io. cross_file 的 XFile.fromData 会用 blob URL, share_plus 走 Web Share API
// (浏览器支持时) 或者 fallback 触发下载.

import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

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

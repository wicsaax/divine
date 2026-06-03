// 把 bytes 转成 share_plus 可分享的 XFile (native 实现).
//
// 在 Android/iOS/macOS/Windows/Linux, share_plus 的 shareXFiles 经过 OS 分享 intent,
// 需要一个真实文件路径才稳. XFile.fromData(...).path 是空, 跨进程分享时拿不到内容.
// 所以这里写到 Directory.systemTemp.

import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

Future<XFile> bytesToShareableFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
}) async {
  final dir = Directory.systemTemp.createTempSync('divine_export_');
  final path = '${dir.path}/$name';
  await File(path).writeAsBytes(bytes);
  return XFile(path, mimeType: mimeType, name: name);
}

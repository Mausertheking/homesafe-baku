import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Mobile: hand the file to the share sheet (save to Files, send, print).
Future<void> saveFile(Uint8List bytes, String fileName, String mimeType) =>
    SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, name: fileName, mimeType: mimeType)]));

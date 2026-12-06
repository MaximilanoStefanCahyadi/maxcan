import 'dart:typed_data';

import 'web_download_stub.dart'
    if (dart.library.js_interop) 'web_download_web.dart' as platform;

void downloadBytes(Uint8List bytes, String fileName, String mimeType) =>
    platform.downloadBytes(bytes, fileName, mimeType);

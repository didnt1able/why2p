import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class PickedBytes {
  const PickedBytes({required this.name, required this.bytes});
  final String name;
  final List<int> bytes;
}

Future<PickedBytes?> pickTorrentBytes() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.torrent,application/x-bittorrent';
  final completer = Completer<PickedBytes?>();
  input.oncancel = (web.Event _) {
    if (!completer.isCompleted) completer.complete(null);
  }.toJS;
  input.onchange = (web.Event _) {
    final files = input.files;
    if (files == null || files.length == 0) {
      completer.complete(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      completer.complete(null);
      return;
    }
    file.arrayBuffer().toDart.then((buffer) {
      final bytes = Uint8List.view(buffer.toDart);
      completer.complete(PickedBytes(name: file.name, bytes: bytes));
    }).catchError((_) {
      completer.complete(null);
    });
  }.toJS;
  input.click();
  return completer.future;
}

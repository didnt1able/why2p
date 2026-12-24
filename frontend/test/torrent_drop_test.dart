import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/torrent_drop.dart';

void main() {
  test('normalizes file URIs and keeps plain paths', () {
    expect(normalizeDroppedPath(' /tmp/demo.torrent '), '/tmp/demo.torrent');
    expect(
      normalizeDroppedPath('file:///tmp/I2P%20Guide.torrent'),
      '/tmp/I2P Guide.torrent',
    );
    expect(normalizeDroppedPath(''), '');
  });

  test('accepts .torrent files and rejects other files and folders', () {
    final decision = decideTorrentFileDrop(const [
      DroppedPath('/tmp/one.torrent'),
      DroppedPath('/tmp/TWO.TORRENT'),
      DroppedPath('/tmp/notes.txt'),
      DroppedPath('/tmp/share-folder', isDirectory: true),
    ]);
    expect(decision.accepted, ['/tmp/one.torrent', '/tmp/TWO.TORRENT']);
    expect(decision.message, contains('notes.txt'));
    expect(decision.message, contains('share-folder'));
    expect(decision.message, contains('.torrent'));
  });

  test('rejects a drop that has no .torrent files', () {
    final decision = decideTorrentFileDrop(const [
      DroppedPath('/tmp/photo.png'),
      DroppedPath('/tmp/docs', isDirectory: true),
    ]);
    expect(decision.accepted, isEmpty);
    expect(decision.message, contains('Drop a .torrent file'));
    expect(decision.message, contains('photo.png'));
    expect(decision.message, contains('docs'));
  });

  test('treats an existing directory as a folder even without the flag', () {
    final dir = Directory.systemTemp.createTempSync('i2pd-drop-dir');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final decision = decideTorrentFileDrop([DroppedPath(dir.path)]);
    expect(decision.accepted, isEmpty);
    expect(decision.message, contains('Drop a .torrent file'));
  });

  test('share drop accepts files and folders', () {
    final decision = decideShareDrop(const [
      DroppedPath('/tmp/notes.txt'),
      DroppedPath('/tmp/project', isDirectory: true),
    ]);
    expect(decision.accepted, ['/tmp/notes.txt', '/tmp/project']);
    expect(decision.message, isNull);
  });

  test('share drop asks for a file or folder when nothing usable arrived', () {
    final decision = decideShareDrop(const [DroppedPath('   ')]);
    expect(decision.accepted, isEmpty);
    expect(decision.message, 'Drop a file or folder to share');
  });

  test('share dialog drop uses the first usable path', () {
    final decision = decideShareDialogDrop(const [
      DroppedPath('file:///tmp/share-folder', isDirectory: true),
      DroppedPath('/tmp/notes.txt'),
    ]);
    expect(decision, isNotNull);
    expect(decision!.path, '/tmp/share-folder');
    expect(decision.isDirectory, isTrue);
    expect(decision.note, contains('first of 2'));
  });

  test('share dialog drop ignores empty paths', () {
    expect(decideShareDialogDrop(const [DroppedPath('   ')]), isNull);
  });

  test('typed share paths treat a trailing slash as a folder', () {
    expect(sharePathLooksLikeDirectory('/tmp/project/'), isTrue);
    expect(sharePathLooksLikeDirectory('/tmp/notes.txt'), isFalse);
    expect(
      sharePathLooksLikeDirectory('/tmp/share-folder', hintedDirectory: true),
      isTrue,
    );
  });

  test('formats API drop errors for the snackbar', () {
    expect(
      torrentActionError(Exception('API 400: {"error":"trailing bencode"}')),
      'trailing bencode',
    );
    expect(torrentActionError(Exception('disk full')), 'disk full');
  });
}

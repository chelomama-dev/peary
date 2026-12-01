import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';
import 'package:peary/features/attachments/data/attachment_session.dart';

void main() {
  late Directory root;
  late Directory cacheDir;
  late AttachmentCache cache;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('peary_cache_test');
    cacheDir = await Directory('${root.path}/cache').create();
    cache = AttachmentCache(() async => cacheDir);
  });

  tearDown(() => root.delete(recursive: true));

  File put(String relative) => File('${cacheDir.path}/$relative')
    ..createSync(recursive: true)
    ..writeAsStringSync('x');

  final bytes = Uint8List.fromList([1, 2, 3]);

  test('writes the download inside the cache, under its attachment', () async {
    final path = await cache.write('8c9d0e1f', 'volante.pdf', bytes);

    expect(path, '${cacheDir.path}/attachments/8c9d0e1f/volante.pdf');
    expect(File(path).readAsBytesSync(), bytes);
  });

  test('a file name cannot leave its folder, and stays a PDF', () async {
    for (final (name, expected) in [
      ('../../databases/x.pdf', 'x.pdf'),
      (r'a\..\b.pdf', 'b.pdf'),
      ('..', 'adjunto.pdf'),
      ('', 'adjunto.pdf'),
      ('informe', 'informe.pdf'),
    ]) {
      final path = await cache.write('../..', name, bytes);

      expect(path, '${cacheDir.path}/attachments/_____/$expected');
    }
  });

  test('a very long name is cut to what a file system takes', () async {
    final path = await cache.write('id', '${'ñ' * 200}.pdf', bytes);

    expect(path, endsWith('.pdf'));
    expect(File(path).existsSync(), isTrue);
  });

  test('remove deletes one attachment', () async {
    final one = await cache.write('one', 'a.pdf', bytes);
    final two = await cache.write('two', 'b.pdf', bytes);

    await cache.remove('one');

    expect(File(one).existsSync(), isFalse);
    expect(File(two).existsSync(), isTrue);
  });

  test('clear deletes downloads and what the pickers left, nothing else',
      () async {
    final download = await cache.write('one', 'a.pdf', bytes);
    final personal = [
      // file_picker, the photo picker and the camera (image_picker).
      put('file_picker/1d2e3f4a/volante.pdf'),
      put('0c9a7e52-3b1f-4d6a-8e2c-1f2a3b4c5d6e/IMG_0001.jpg'),
      put('4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d8812345.jpg'),
    ];
    final other = put('some_other_cache/data.bin');

    await cache.clear();

    expect(File(download).existsSync(), isFalse);
    for (final file in personal) {
      expect(file.existsSync(), isFalse, reason: file.path);
    }
    expect(other.existsSync(), isTrue);
  });

  test('clear never throws', () async {
    final broken = AttachmentCache(() async => throw Exception('no cache'));

    await broken.clear();
    await cache.clear();
    cacheDir.deleteSync(recursive: true);
    await cache.clear();
    cacheDir.createSync();
  });

  test('discard deletes only files inside the cache', () async {
    final copy = put('abc/foto.jpg');
    final original = File('${root.path}/foto.jpg')..writeAsStringSync('x');

    await cache.discard(copy.path);
    await cache.discard(original.path);
    await cache.discard('${cacheDir.path}/../foto.jpg');

    expect(copy.existsSync(), isFalse);
    expect(original.existsSync(), isTrue);
  });

  test('discard recognises the cache through a symbolic link', () async {
    // Android gives /data/data/... and /data/user/0/... for the same folder.
    final link = Link('${root.path}/linked')..createSync(cacheDir.path);
    final copy = put('abc/foto.jpg');

    await cache.discard('${link.path}/abc/foto.jpg');

    expect(copy.existsSync(), isFalse);
  });

  test('ending a session cancels its requests and clears the files', () async {
    final session = AttachmentSession(cache);
    final download = await cache.write('one', 'a.pdf', bytes);
    final first = session.newToken();
    final released = session.newToken();
    session.release(released);

    session.end();
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(first.isCancelled, isTrue);
    expect(released.isCancelled, isFalse);
    expect(File(download).existsSync(), isFalse);
    expect(session.newToken().isCancelled, isFalse);
  });
}

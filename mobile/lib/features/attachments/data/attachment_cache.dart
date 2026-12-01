import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// The attachment files in the app's private cache directory: the PDFs
/// downloaded to be opened, and the copies the pickers leave there (photos with
/// their metadata included). All of it is personal and short lived.
class AttachmentCache {
  const AttachmentCache([this._cacheDirectory = getTemporaryDirectory]);

  final Future<Directory> Function() _cacheDirectory;

  static const _downloads = 'attachments';

  /// Where `file_picker` copies what is picked.
  static const _pickedFiles = 'file_picker';

  /// `image_picker` names its folders and camera files with a UUID.
  static final _uuidName = RegExp(
    '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    '[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
  );

  /// Writes a downloaded PDF and returns its path.
  Future<String> write(
    String attachmentId,
    String fileName,
    Uint8List bytes,
  ) async {
    final folder = Directory(await _folderOf(attachmentId));
    await folder.create(recursive: true);
    final file = File('${folder.path}/${_safePdfName(fileName)}');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> remove(String attachmentId) async {
    try {
      await _delete(Directory(await _folderOf(attachmentId)));
    } on Object catch (error) {
      debugPrint('Attachment not removed: ${error.runtimeType}');
    }
  }

  /// Deletes every attachment file. Best effort: it never throws.
  Future<void> clear() async {
    try {
      final cache = await _cacheDirectory();
      await for (final entry in cache.list(followLinks: false)) {
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (name != _downloads &&
            name != _pickedFiles &&
            !_uuidName.hasMatch(name)) {
          continue;
        }
        try {
          await _delete(entry);
        } on FileSystemException catch (error) {
          debugPrint('Cache entry not deleted: ${error.runtimeType}');
        }
      }
    } on Object catch (error) {
      debugPrint('Attachment cache not cleared: ${error.runtimeType}');
    }
  }

  /// Deletes a picker's copy. A file outside the cache is left alone: it could
  /// be the user's own.
  Future<void> discard(String path) async {
    try {
      final cache = await (await _cacheDirectory()).resolveSymbolicLinks();
      final file = await File(path).resolveSymbolicLinks();
      if (!file.startsWith('$cache${Platform.pathSeparator}')) return;
      await File(file).delete();
    } on Object catch (error) {
      debugPrint('Picked file not deleted: ${error.runtimeType}');
    }
  }

  Future<String> _folderOf(String attachmentId) async {
    // IDs are opaque: nothing in one may change the folder.
    final safe = attachmentId.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    return '${(await _cacheDirectory()).path}/$_downloads/$safe';
  }

  Future<void> _delete(FileSystemEntity entity) async {
    if (await FileSystemEntity.type(entity.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return;
    }
    await entity.delete(recursive: true);
  }

  static String _safePdfName(String fileName) {
    var name = fileName
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'^\.+'), '')
        .trim();
    if (name.toLowerCase().endsWith('.pdf')) {
      name = name.substring(0, name.length - 4);
    }
    if (name.isEmpty) name = 'adjunto';
    // A file name takes 255 bytes, and a letter can be several.
    final runes = name.runes.toList();
    while (utf8.encode(String.fromCharCodes(runes)).length > 120) {
      runes.removeLast();
    }
    return '${String.fromCharCodes(runes)}.pdf';
  }
}

final attachmentCacheProvider = Provider<AttachmentCache>(
  (ref) => const AttachmentCache(),
);

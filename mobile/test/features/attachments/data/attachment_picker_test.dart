import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:peary/features/attachments/data/attachment_cache.dart';
import 'package:peary/features/attachments/data/attachment_picker.dart';

class _FakeImagePicker extends ImagePickerPlatform {
  XFile? result;
  Object? error;
  ImageSource? source;
  ImagePickerOptions? options;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    this.source = source;
    this.options = options;
    if (error != null) throw error!;
    return result;
  }
}

final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile(this._file);

  final File _file;

  @override
  String get name => _file.uri.pathSegments.last;

  @override
  Uri get uri => _file.uri;

  @override
  XFile get xFile => XFile(_file.path);

  @override
  int? lengthSync() => _file.lengthSync();

  @override
  Future<int?> length() => _file.length();

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      _file.openRead().map(Uint8List.fromList);
}

class _FakeFilePicker extends FilePickerPlatform {
  PlatformFile? result;
  FileType? type;
  List<String>? allowedExtensions;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    return result;
  }
}

void main() {
  late Directory cacheDir;
  late _FakeImagePicker images;
  late _FakeFilePicker files;
  late AttachmentPicker picker;

  setUp(() async {
    cacheDir = await Directory.systemTemp.createTemp('peary_picker_test');
    images = _FakeImagePicker();
    files = _FakeFilePicker();
    ImagePickerPlatform.instance = images;
    FilePickerPlatform.instance = files;
    picker = DeviceAttachmentPicker(
      AttachmentCache(() async => cacheDir),
      now: () => DateTime(2026, 12, 1, 18, 5, 9),
    );
  });

  tearDown(() => cacheDir.delete(recursive: true));

  File cached(String name) =>
      File('${cacheDir.path}/$name')..writeAsStringSync('abc');

  for (final (source, expected) in [
    (AttachmentSource.camera, ImageSource.camera),
    (AttachmentSource.gallery, ImageSource.gallery),
  ]) {
    test('a photo from the ${source.name} is taken as it is', () async {
      final file = cached('IMG_20261201_casa.heic');
      images.result = XFile(file.path);

      final picked = (await picker.pick(source))!;

      expect(images.source, expected);
      // Resizing in the plugin would copy the EXIF back: we do it ourselves.
      expect(images.options!.maxWidth, isNull);
      expect(images.options!.maxHeight, isNull);
      expect(images.options!.imageQuality, isNull);
      expect(images.options!.requestFullMetadata, isFalse);
      // The original name can say too much: the app names its photos.
      expect(picked.fileName, 'foto-20261201-180509.jpg');
      expect(await picked.length(), 3);
      expect(await picked.read(), 'abc'.codeUnits);

      await picked.discard();
      expect(file.existsSync(), isFalse);
    });
  }

  test('a PDF is picked by extension and keeps its name', () async {
    final file = cached('Volante dentista.pdf');
    files.result = _FakePlatformFile(file);

    final picked = (await picker.pick(AttachmentSource.pdf))!;

    expect(files.type, FileType.custom);
    expect(files.allowedExtensions, ['pdf']);
    expect(picked.fileName, 'Volante dentista.pdf');
    expect(await picked.length(), 3);
    expect(await picked.read(), 'abc'.codeUnits);

    await picked.discard();
    expect(file.existsSync(), isFalse);
  });

  test('cancelling the picker gives nothing', () async {
    for (final source in AttachmentSource.values) {
      expect(await picker.pick(source), isNull);
    }
  });

  test('a picker that fails says so in Spanish', () async {
    images.error = PlatformException(code: 'no_available_camera');

    await expectLater(
      picker.pick(AttachmentSource.camera),
      throwsA(
        isA<AttachmentPickException>().having(
          (e) => e.message,
          'message',
          'No se ha podido abrir la cámara.',
        ),
      ),
    );
  });

  test('on Android the gallery is the photo picker', () {
    final android = ImagePickerAndroid();
    ImagePickerPlatform.instance = android;

    useAndroidPhotoPicker();

    expect(android.useAndroidPhotoPicker, isTrue);
  });
}

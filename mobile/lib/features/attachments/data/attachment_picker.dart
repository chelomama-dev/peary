import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:intl/intl.dart';

import 'attachment_cache.dart';

enum AttachmentSource {
  camera,
  gallery,
  pdf;

  bool get isPhoto => this != pdf;
}

/// What was picked: a copy in the app's cache, to read once and [discard].
class PickedAttachment {
  const PickedAttachment({
    required this.fileName,
    required this.length,
    required this.read,
    required this.discard,
  });

  final String fileName;
  final Future<int> Function() length;
  final Future<Uint8List> Function() read;
  final Future<void> Function() discard;
}

class AttachmentPickException implements Exception {
  const AttachmentPickException(this.message);

  /// Spanish message for the user.
  final String message;
}

abstract interface class AttachmentPicker {
  /// `null` if the user backed out.
  Future<PickedAttachment?> pick(AttachmentSource source);
}

/// The system camera, photo picker and document picker: none of them needs a
/// permission.
class DeviceAttachmentPicker implements AttachmentPicker {
  const DeviceAttachmentPicker(this._cache, {this._now = DateTime.now});

  final AttachmentCache _cache;
  final DateTime Function() _now;

  @override
  Future<PickedAttachment?> pick(AttachmentSource source) async {
    try {
      return source.isPhoto ? await _photo(source) : await _pdf();
    } on PlatformException {
      throw AttachmentPickException(
        switch (source) {
          AttachmentSource.camera => 'No se ha podido abrir la cámara.',
          AttachmentSource.gallery => 'No se han podido abrir tus fotos.',
          AttachmentSource.pdf => 'No se ha podido elegir el PDF.',
        },
      );
    }
  }

  Future<PickedAttachment?> _photo(AttachmentSource source) async {
    // No size or quality: with them the plugin copies the EXIF back, GPS
    // included. photo_processor.dart does that part.
    final photo = await ImagePicker().pickImage(
      source: source == AttachmentSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (photo == null) return null;
    return PickedAttachment(
      // Not the original's name, which can say where or what.
      fileName: 'foto-${DateFormat('yyyyMMdd-HHmmss').format(_now())}.jpg',
      length: photo.length,
      read: photo.readAsBytes,
      discard: () => _cache.discard(photo.path),
    );
  }

  Future<PickedAttachment?> _pdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;
    return PickedAttachment(
      fileName: file.name,
      length: () async => await file.length() ?? 0,
      read: file.readAsBytes,
      discard: () async {
        if (file.path case final path?) await _cache.discard(path);
      },
    );
  }
}

/// Android 15 and below would otherwise open the file browser for photos.
void useAndroidPhotoPicker() {
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;
}

final attachmentPickerProvider = Provider<AttachmentPicker>(
  (ref) => DeviceAttachmentPicker(ref.watch(attachmentCacheProvider)),
);

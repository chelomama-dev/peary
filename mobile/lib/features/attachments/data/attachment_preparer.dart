import 'dart:typed_data';

import 'attachment_dtos.dart';
import 'attachment_picker.dart';
import 'attachments_repository.dart';

const String kInvalidOrTooLargeAttachmentMessage =
    'El archivo no es válido o supera los 10 MB.';

/// Turns what was picked into the file to upload: a photo shrunk and without
/// metadata (by [processPhoto]), a PDF as it is.
///
/// Returns `null` as soon as [cancelled] says so. Throws
/// [AttachmentPickException] with [kInvalidOrTooLargeAttachmentMessage] if the
/// file is empty or over 10 MB, and lets `UnreadablePhotoException` through.
Future<AttachmentFile?> prepareAttachment(
  PickedAttachment picked,
  AttachmentSource source, {
  required Future<Uint8List> Function(Uint8List original) processPhoto,
  bool Function()? cancelled,
}) async {
  bool stop() => cancelled?.call() ?? false;
  bool invalid(int length) => length <= 0 || length > kAttachmentMaxBytes;
  const invalidFile = AttachmentPickException(
    kInvalidOrTooLargeAttachmentMessage,
  );

  if (source.isPhoto) {
    final raw = await picked.read();
    if (stop()) return null;
    final processed = await processPhoto(raw);
    if (stop()) return null;
    if (invalid(processed.length)) throw invalidFile;
    return AttachmentFile(
      fileName: picked.fileName,
      contentType: 'image/jpeg',
      bytes: processed,
    );
  }

  // The length first, so a huge PDF is never read into memory.
  final length = await picked.length();
  if (stop()) return null;
  if (invalid(length)) throw invalidFile;
  final bytes = await picked.read();
  if (stop()) return null;
  if (invalid(bytes.length)) throw invalidFile;
  return AttachmentFile(
    fileName: picked.fileName,
    contentType: 'application/pdf',
    bytes: bytes,
  );
}

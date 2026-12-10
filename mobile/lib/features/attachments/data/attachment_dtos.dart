import 'package:json_annotation/json_annotation.dart';

import '../../../core/models/user_ref.dart';

part 'attachment_dtos.g.dart';

/// Limits of `docs/api.md`: 10 MB each and 10 per errand.
const int kAttachmentMaxBytes = 10485760;
const int kAttachmentMaxPerErrand = 10;

/// The attachment object of `docs/api.md`.
@JsonSerializable()
class Attachment {
  const Attachment({
    required this.attachmentId,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
    required this.uploadedBy,
    required this.uploadedAt,
  });

  factory Attachment.fromJson(Map<String, dynamic> json) =>
      _$AttachmentFromJson(json);

  final String attachmentId;
  final String fileName;

  /// `image/jpeg`, `image/png`, `image/webp` or `application/pdf`.
  final String contentType;
  final int sizeBytes;
  final UserRef? uploadedBy;
  final DateTime uploadedAt;

  bool get isImage => contentType.startsWith('image/');

  Map<String, dynamic> toJson() => _$AttachmentToJson(this);
}

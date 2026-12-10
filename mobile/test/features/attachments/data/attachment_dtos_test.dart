import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/attachments/data/attachment_dtos.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/core/models/user_ref.dart';

/// The attachment object of docs/api.md.
const _attachmentJson = <String, dynamic>{
  'attachmentId': '8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f',
  'fileName': 'volante-dentista.pdf',
  'contentType': 'application/pdf',
  'sizeBytes': 245760,
  'uploadedBy': {
    'userId': '6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c',
    'name': 'Roberto',
  },
  'uploadedAt': '2026-12-01T18:10:00Z',
};

Map<String, dynamic> _errandJson() => {
      'errandId': '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d',
      'title': 'Dentista de Pablo',
      'category': 'health',
      'notes': null,
      'assignee': null,
      'date': '2026-12-02',
      'startTime': null,
      'endTime': null,
      'location': null,
      'recurrence': 'none',
      'reminder': 'none',
      'attachmentCount': 2,
      'status': 'open',
      'completedAt': null,
      'completedBy': null,
      'createdBy': {'userId': 'u', 'name': 'Roberto'},
      'createdAt': '2026-11-25T18:10:00Z',
      'updatedAt': '2026-11-25T18:10:00Z',
    };

void main() {
  test('Attachment reads every field of the contract example', () {
    final attachment = Attachment.fromJson(_attachmentJson);

    expect(attachment.attachmentId, '8c9d0e1f-2a3b-4c5d-8e6f-7a8b9c0d1e2f');
    expect(attachment.fileName, 'volante-dentista.pdf');
    expect(attachment.contentType, 'application/pdf');
    expect(attachment.sizeBytes, 245760);
    expect(attachment.uploadedBy?.displayName, 'Roberto');
    expect(attachment.uploadedAt, DateTime.utc(2026, 12, 1, 18, 10));
    expect(attachment.isImage, isFalse);
  });

  test('Attachment of a deleted account has no uploadedBy', () {
    final attachment =
        Attachment.fromJson({..._attachmentJson, 'uploadedBy': null});

    expect(attachment.uploadedBy, isNull);
    expect(attachment.uploadedBy.authorName, 'Cuenta eliminada');
  });

  test('Attachment tells photos from PDFs by content type', () {
    for (final type in ['image/jpeg', 'image/png', 'image/webp']) {
      final photo =
          Attachment.fromJson({..._attachmentJson, 'contentType': type});
      expect(photo.isImage, isTrue, reason: type);
    }
  });

  test('Errand reads attachmentCount', () {
    expect(Errand.fromJson(_errandJson()).attachmentCount, 2);
  });

  test('Errand without attachmentCount (an older API) has none', () {
    final json = _errandJson()..remove('attachmentCount');

    expect(Errand.fromJson(json).attachmentCount, 0);
  });
}

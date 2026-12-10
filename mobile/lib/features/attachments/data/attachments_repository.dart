import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import 'attachment_dtos.dart';

/// A file ready to be uploaded: a photo already shrunk and without metadata,
/// or a PDF as it is.
class AttachmentFile {
  const AttachmentFile({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
}

/// The attachments of an errand (`docs/api.md`, "Attachments"). Progress goes
/// from 0 to 1. Cancelling [CancelToken] ends the request.
abstract interface class AttachmentsRepository {
  /// Oldest first.
  Future<List<Attachment>> list(String groupId, String errandId);

  Future<Attachment> upload(
    String groupId,
    String errandId,
    AttachmentFile file, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  });

  Future<Uint8List> download(
    String groupId,
    String errandId,
    String attachmentId, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  });

  Future<void> delete(String groupId, String errandId, String attachmentId);
}

class HttpAttachmentsRepository implements AttachmentsRepository {
  const HttpAttachmentsRepository(this._client);

  final ApiClient _client;

  String _path(String groupId, String errandId) =>
      '/api/groups/$groupId/errands/$errandId/attachments';

  @override
  Future<List<Attachment>> list(String groupId, String errandId) async {
    final json = await _client.getJson(_path(groupId, errandId));
    return [
      for (final item in json['items'] as List<dynamic>)
        Attachment.fromJson(item as Map<String, dynamic>),
    ];
  }

  @override
  Future<Attachment> upload(
    String groupId,
    String errandId,
    AttachmentFile file, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final json = await _client.postMultipart(
      _path(groupId, errandId),
      FormData.fromMap({
        'file': MultipartFile.fromBytes(
          file.bytes,
          filename: file.fileName,
          contentType: DioMediaType.parse(file.contentType),
        ),
      }),
      onSendProgress: _report(onProgress),
      cancelToken: cancelToken,
    );
    return Attachment.fromJson(json);
  }

  @override
  Future<Uint8List> download(
    String groupId,
    String errandId,
    String attachmentId, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) =>
      _client.getBytes(
        '${_path(groupId, errandId)}/$attachmentId/content',
        onReceiveProgress: _report(onProgress),
        cancelToken: cancelToken,
      );

  @override
  Future<void> delete(String groupId, String errandId, String attachmentId) =>
      _client.deleteNoContent('${_path(groupId, errandId)}/$attachmentId');

  /// Nothing is reported while the total is unknown.
  ProgressCallback? _report(void Function(double progress)? onProgress) {
    if (onProgress == null) return null;
    return (done, total) {
      if (total > 0) onProgress((done / total).clamp(0, 1).toDouble());
    };
  }
}

/// In memory, for `DEMO=true`.
class DemoAttachmentsRepository implements AttachmentsRepository {
  const DemoAttachmentsRepository(this._store);

  final DemoStore _store;

  @override
  Future<List<Attachment>> list(String groupId, String errandId) async =>
      _store.listAttachments(groupId, errandId);

  @override
  Future<Attachment> upload(
    String groupId,
    String errandId,
    AttachmentFile file, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final created =
        _store.addAttachment(groupId, errandId, file.fileName, file.bytes);
    onProgress?.call(1);
    return created;
  }

  @override
  Future<Uint8List> download(
    String groupId,
    String errandId,
    String attachmentId, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final bytes = _store.attachmentContent(groupId, errandId, attachmentId);
    onProgress?.call(1);
    return bytes;
  }

  @override
  Future<void> delete(
    String groupId,
    String errandId,
    String attachmentId,
  ) async =>
      _store.deleteAttachment(groupId, errandId, attachmentId);
}

final attachmentsRepositoryProvider = Provider<AttachmentsRepository>((ref) {
  if (ref.watch(appConfigProvider).demoMode) {
    return DemoAttachmentsRepository(ref.watch(demoStoreProvider));
  }
  return HttpAttachmentsRepository(ref.watch(apiClientProvider));
});

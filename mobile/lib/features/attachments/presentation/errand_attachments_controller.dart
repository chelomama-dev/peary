import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../me/data/me_repository.dart';
import '../../errands/data/errands_providers.dart';
import '../data/attachment_cache.dart';
import '../data/attachment_dtos.dart';
import '../data/attachment_picker.dart';
import '../data/attachment_session.dart';
import '../data/attachments_repository.dart';
import '../data/pdf_opener.dart';
import '../data/photo_processor.dart';

const String kInvalidOrTooLargeAttachmentMessage =
    'El archivo no es válido o supera los 10 MB.';

typedef ErrandAttachmentsKey = ({String groupId, String errandId});

class AttachmentUploadProgress {
  const AttachmentUploadProgress({
    required this.fileName,
    required this.progress,
  });

  final String fileName;

  /// `null` while preparing/compressing the file; `0.0` to `1.0` while sending.
  final double? progress;
}

class ErrandAttachmentsState {
  const ErrandAttachmentsState({
    required this.items,
    this.upload,
    this.busyIds = const {},
  });

  final List<Attachment> items;
  final AttachmentUploadProgress? upload;
  final Set<String> busyIds;

  bool get isAtLimit => items.length >= kAttachmentMaxPerErrand;
  bool get isUploading => upload != null;
  bool get canAdd => !isAtLimit && !isUploading;

  ErrandAttachmentsState copyWith({
    List<Attachment>? items,
    AttachmentUploadProgress? Function()? upload,
    Set<String>? busyIds,
  }) =>
      ErrandAttachmentsState(
        items: items ?? this.items,
        upload: upload != null ? upload() : this.upload,
        busyIds: busyIds ?? this.busyIds,
      );
}

class ErrandAttachmentsController extends AsyncNotifier<ErrandAttachmentsState> {
  ErrandAttachmentsController(this.key);

  final ErrandAttachmentsKey key;

  CancelToken? _activeUploadToken;
  final Set<CancelToken> _activeDownloadTokens = {};

  @override
  Future<ErrandAttachmentsState> build() async {
    ref.onDispose(_cancelAll);
    final items = await ref
        .watch(attachmentsRepositoryProvider)
        .list(key.groupId, key.errandId);
    return ErrandAttachmentsState(items: items);
  }

  void _cancelAll() {
    _activeUploadToken?.cancel();
    _activeUploadToken = null;
    for (final token in _activeDownloadTokens.toList()) {
      token.cancel();
    }
    _activeDownloadTokens.clear();
  }

  void cancelUpload() {
    _activeUploadToken?.cancel();
  }

  /// Picks, prepares and uploads one attachment. Returns a Spanish error
  /// message to show the user, or `null` when it succeeded or was cancelled.
  Future<String?> uploadFrom(AttachmentSource source) async {
    final current = state.value;
    if (current == null || !current.canAdd) return null;

    final PickedAttachment? picked;
    try {
      picked = await ref.read(attachmentPickerProvider).pick(source);
    } on AttachmentPickException catch (error) {
      return error.message;
    } catch (error) {
      return userErrorMessage(error);
    }

    if (picked == null || !ref.mounted) return null;

    final session = ref.read(attachmentSessionProvider);
    final token = session.newToken();
    _activeUploadToken = token;

    try {
      _setUpload(
        AttachmentUploadProgress(fileName: picked.fileName, progress: null),
      );

      final AttachmentFile file;
      if (source.isPhoto) {
        final raw = await picked.read();
        if (!ref.mounted || token.isCancelled) return null;
        final processed = await ref.read(photoProcessorProvider)(raw);
        if (!ref.mounted || token.isCancelled) return null;
        if (processed.isEmpty || processed.length > kAttachmentMaxBytes) {
          return kInvalidOrTooLargeAttachmentMessage;
        }
        file = AttachmentFile(
          fileName: picked.fileName,
          contentType: 'image/jpeg',
          bytes: processed,
        );
      } else {
        final length = await picked.length();
        if (!ref.mounted || token.isCancelled) return null;
        if (length <= 0 || length > kAttachmentMaxBytes) {
          return kInvalidOrTooLargeAttachmentMessage;
        }
        final bytes = await picked.read();
        if (!ref.mounted || token.isCancelled) return null;
        if (bytes.isEmpty || bytes.length > kAttachmentMaxBytes) {
          return kInvalidOrTooLargeAttachmentMessage;
        }
        file = AttachmentFile(
          fileName: picked.fileName,
          contentType: 'application/pdf',
          bytes: bytes,
        );
      }

      _setUpload(
        AttachmentUploadProgress(fileName: file.fileName, progress: 0),
      );

      final created = await ref.read(attachmentsRepositoryProvider).upload(
            key.groupId,
            key.errandId,
            file,
            cancelToken: token,
            onProgress: (progress) {
              if (!ref.mounted || !identical(_activeUploadToken, token)) return;
              _setUpload(
                AttachmentUploadProgress(
                  fileName: file.fileName,
                  progress: progress,
                ),
              );
            },
          );

      if (!ref.mounted || token.isCancelled) return null;

      final latest = state.value;
      if (latest != null) {
        final alreadyThere =
            latest.items.any((a) => a.attachmentId == created.attachmentId);
        state = AsyncData(
          latest.copyWith(
            items: alreadyThere ? latest.items : [...latest.items, created],
            upload: () => null,
          ),
        );
      }
      unawaited(ref.read(errandsListProvider.notifier).refresh());
      return null;
    } on UnreadablePhotoException {
      return 'No se ha podido leer la foto.';
    } on ApiException catch (error) {
      if (token.isCancelled || !ref.mounted) return null;
      if (error.statusCode == 400 || error.statusCode == 413) {
        return kInvalidOrTooLargeAttachmentMessage;
      }
      if (error.isConflict) {
        return error.detail ?? userErrorMessage(error);
      }
      if (error.isNotFound) {
        unawaited(
          ref.read(meProvider.notifier).refreshAfterGroupNotFound(key.groupId),
        );
      }
      return userErrorMessage(error);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel ||
          token.isCancelled ||
          !ref.mounted) {
        return null;
      }
      return userErrorMessage(ApiException.fromDioException(error));
    } catch (error) {
      if (token.isCancelled || !ref.mounted) return null;
      return userErrorMessage(error);
    } finally {
      session.release(token);
      if (identical(_activeUploadToken, token)) {
        _activeUploadToken = null;
      }
      if (ref.mounted) {
        _setUpload(null);
      }
      unawaited(picked.discard());
    }
  }

  Future<String?> deleteAttachment(Attachment attachment) async {
    final current = state.value;
    if (current == null || current.busyIds.contains(attachment.attachmentId)) {
      return null;
    }

    _setBusy(attachment.attachmentId, true);
    try {
      await ref
          .read(attachmentsRepositoryProvider)
          .delete(key.groupId, key.errandId, attachment.attachmentId);
      if (!ref.mounted) return null;

      final latest = state.value;
      if (latest != null) {
        state = AsyncData(
          latest.copyWith(
            items: latest.items
                .where((a) => a.attachmentId != attachment.attachmentId)
                .toList(),
            busyIds: {...latest.busyIds}..remove(attachment.attachmentId),
          ),
        );
      }
      unawaited(ref.read(attachmentCacheProvider).remove(attachment.attachmentId));
      unawaited(ref.read(errandsListProvider.notifier).refresh());
      return null;
    } on ApiException catch (error) {
      if (!ref.mounted) return null;
      if (error.isNotFound) {
        unawaited(
          ref.read(meProvider.notifier).refreshAfterGroupNotFound(key.groupId),
        );
      }
      return userErrorMessage(error);
    } catch (error) {
      if (!ref.mounted) return null;
      return userErrorMessage(error);
    } finally {
      if (ref.mounted) {
        _setBusy(attachment.attachmentId, false);
      }
    }
  }

  Future<String?> openPdf(Attachment attachment) async {
    final current = state.value;
    if (current == null || current.busyIds.contains(attachment.attachmentId)) {
      return null;
    }

    final session = ref.read(attachmentSessionProvider);
    final token = session.newToken();
    _activeDownloadTokens.add(token);
    _setBusy(attachment.attachmentId, true);

    try {
      final bytes = await ref.read(attachmentsRepositoryProvider).download(
            key.groupId,
            key.errandId,
            attachment.attachmentId,
            cancelToken: token,
          );
      if (!ref.mounted || token.isCancelled) return null;

      final path = await ref.read(attachmentCacheProvider).write(
            attachment.attachmentId,
            attachment.fileName,
            bytes,
          );
      if (!ref.mounted || token.isCancelled) return null;

      await ref.read(pdfOpenerProvider).open(path);
      return null;
    } on PdfOpenException catch (error) {
      if (token.isCancelled || !ref.mounted) return null;
      return error.message;
    } on ApiException catch (error) {
      if (token.isCancelled || !ref.mounted) return null;
      if (error.isNotFound) {
        unawaited(
          ref.read(meProvider.notifier).refreshAfterGroupNotFound(key.groupId),
        );
      }
      return userErrorMessage(error);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel ||
          token.isCancelled ||
          !ref.mounted) {
        return null;
      }
      return userErrorMessage(ApiException.fromDioException(error));
    } catch (error) {
      if (token.isCancelled || !ref.mounted) return null;
      return userErrorMessage(error);
    } finally {
      session.release(token);
      _activeDownloadTokens.remove(token);
      if (ref.mounted) {
        _setBusy(attachment.attachmentId, false);
      }
    }
  }

  void _setUpload(AttachmentUploadProgress? upload) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(upload: () => upload));
  }

  void _setBusy(String attachmentId, bool busy) {
    final current = state.value;
    if (current == null) return;
    final next = {...current.busyIds};
    if (busy) {
      next.add(attachmentId);
    } else {
      next.remove(attachmentId);
    }
    state = AsyncData(current.copyWith(busyIds: next));
  }
}

final errandAttachmentsProvider = AsyncNotifierProvider.autoDispose.family<
    ErrandAttachmentsController, ErrandAttachmentsState, ErrandAttachmentsKey>(
  ErrandAttachmentsController.new,
);

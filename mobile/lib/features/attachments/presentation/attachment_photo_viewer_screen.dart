import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../data/attachment_dtos.dart';
import '../data/attachment_session.dart';
import '../data/attachments_repository.dart';

/// Full-screen photo viewer with pinch/pan zoom. Downloads the image bytes
/// through [AttachmentsRepository] (using the user's bearer token) and cancels
/// if closed or signed out.
class AttachmentPhotoViewerScreen extends ConsumerStatefulWidget {
  const AttachmentPhotoViewerScreen({
    super.key,
    required this.groupId,
    required this.errandId,
    required this.attachment,
  });

  final String groupId;
  final String errandId;
  final Attachment attachment;

  @override
  ConsumerState<AttachmentPhotoViewerScreen> createState() =>
      _AttachmentPhotoViewerScreenState();
}

class _AttachmentPhotoViewerScreenState
    extends ConsumerState<AttachmentPhotoViewerScreen> {
  CancelToken? _token;
  Uint8List? _bytes;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _token?.cancel();
    final session = ref.read(attachmentSessionProvider);
    final token = session.newToken();
    _token = token;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final bytes = await ref.read(attachmentsRepositoryProvider).download(
            widget.groupId,
            widget.errandId,
            widget.attachment.attachmentId,
            cancelToken: token,
          );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    } finally {
      session.release(token);
      if (identical(_token, token)) {
        _token = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.attachment.fileName,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const LoadingView(message: 'Cargando foto…');
    }
    if (_error != null || _bytes == null) {
      return Theme(
        data: ThemeData.dark(),
        child: ErrorView(
          error: _error ?? 'No se ha podido cargar la foto.',
          onRetry: _load,
        ),
      );
    }
    return Center(
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Image.memory(
          _bytes!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Theme(
            data: ThemeData.dark(),
            child: ErrorView(
              error: 'No se ha podido mostrar la foto.',
              onRetry: _load,
            ),
          ),
        ),
      ),
    );
  }
}

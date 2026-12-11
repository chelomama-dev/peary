import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../data/attachment_dtos.dart';
import '../data/attachment_picker.dart';
import 'attachment_photo_viewer_screen.dart';
import 'errand_attachments_controller.dart';
import '../../../core/models/user_ref.dart';

/// Displays and manages the attachments of an existing errand (open or done).
///
/// Adding or deleting an attachment is its own API request, independent from
/// saving the errand form.
class ErrandAttachmentsSection extends ConsumerWidget {
  const ErrandAttachmentsSection({
    super.key,
    required this.groupId,
    required this.errandId,
  });

  final String groupId;
  final String errandId;

  ErrandAttachmentsKey get _key => (groupId: groupId, errandId: errandId);

  void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showAddSheet(BuildContext context, WidgetRef ref) async {
    final source = await showAttachmentSourceSheet(context);
    if (source == null || !context.mounted) return;
    final error = await ref
        .read(errandAttachmentsProvider(_key).notifier)
        .uploadFrom(source);
    if (error != null && context.mounted) {
      _showSnackBar(context, error);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Attachment attachment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar adjunto'),
        content: Text('¿Seguro que quieres eliminar "${attachment.fileName}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await ref
        .read(errandAttachmentsProvider(_key).notifier)
        .deleteAttachment(attachment);
    if (error != null && context.mounted) {
      _showSnackBar(context, error);
    }
  }

  Future<void> _openAttachment(
    BuildContext context,
    WidgetRef ref,
    Attachment attachment,
  ) async {
    if (attachment.isImage) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AttachmentPhotoViewerScreen(
            groupId: groupId,
            errandId: errandId,
            attachment: attachment,
          ),
        ),
      );
      return;
    }
    final error = await ref
        .read(errandAttachmentsProvider(_key).notifier)
        .openPdf(attachment);
    if (error != null && context.mounted) {
      _showSnackBar(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final attachmentsAsync = ref.watch(errandAttachmentsProvider(_key));
    final data = attachmentsAsync.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Adjuntos', style: theme.textTheme.titleMedium),
            if (data != null && data.items.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                '${data.items.length}/$kAttachmentMaxPerErrand',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const Spacer(),
            if (data != null && !data.isAtLimit)
              TextButton.icon(
                onPressed: data.isUploading
                    ? null
                    : () => _showAddSheet(context, ref),
                icon: const Icon(Icons.attach_file, size: 18),
                label: const Text('Añadir'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        attachmentsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text('Cargando adjuntos…'),
              ],
            ),
          ),
          error: (error, _) => Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    userErrorMessage(error),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () =>
                        ref.invalidate(errandAttachmentsProvider(_key)),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
          data: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.upload case final upload?)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                upload.progress == null
                                    ? 'Preparando ${upload.fileName}…'
                                    : 'Subiendo ${upload.fileName}…',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cancelar subida',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => ref
                                  .read(errandAttachmentsProvider(_key).notifier)
                                  .cancelUpload(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(value: upload.progress),
                      ],
                    ),
                  ),
                ),
              if (state.items.isEmpty && state.upload == null)
                Text(
                  'Sin adjuntos.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              for (final attachment in state.items)
                _AttachmentTile(
                  attachment: attachment,
                  busy: state.busyIds.contains(attachment.attachmentId),
                  onTap: () => _openAttachment(context, ref, attachment),
                  onDelete: () => _confirmDelete(context, ref, attachment),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.attachment,
    required this.busy,
    required this.onTap,
    required this.onDelete,
  });

  final Attachment attachment;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = [
      formatAttachmentSize(attachment.sizeBytes),
      attachment.uploadedBy.authorName,
      formatUtcTimestampLocal(attachment.uploadedAt),
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          attachment.isImage
              ? Icons.image_outlined
              : Icons.picture_as_pdf_outlined,
          color: theme.colorScheme.primary,
        ),
        title: Text(
          attachment.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : IconButton(
                tooltip: 'Eliminar adjunto',
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
        onTap: busy ? null : onTap,
      ),
    );
  }
}

/// Asks where the file comes from: camera, photos or a PDF. `null` if the
/// user backs out.
Future<AttachmentSource?> showAttachmentSourceSheet(BuildContext context) =>
    showModalBottomSheet<AttachmentSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Hacer foto'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(AttachmentSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Elegir foto'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(AttachmentSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Elegir PDF'),
              onTap: () => Navigator.of(sheetContext).pop(AttachmentSource.pdf),
            ),
          ],
        ),
      ),
    );

String formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    final kb = bytes / 1024;
    return '${NumberFormat('0.#', kSpanishLocale).format(kb)} KB';
  }
  final mb = bytes / (1024 * 1024);
  return '${NumberFormat('0.#', kSpanishLocale).format(mb)} MB';
}

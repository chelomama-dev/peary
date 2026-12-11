import 'package:material_ui/material_ui.dart';

import '../data/attachment_dtos.dart';
import '../data/attachments_repository.dart';
import 'errand_attachments_section.dart';

/// The files chosen for an errand that doesn't exist yet. They stay on the
/// phone and are uploaded once the errand is saved; the form owns the list.
class PendingAttachmentsSection extends StatelessWidget {
  const PendingAttachmentsSection({
    super.key,
    required this.files,
    required this.preparing,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  final List<AttachmentFile> files;

  /// A file is being read or shrunk.
  final bool preparing;
  final bool enabled;
  final VoidCallback onAdd;
  final void Function(int index) onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final atLimit = files.length >= kAttachmentMaxPerErrand;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Adjuntos', style: theme.textTheme.titleMedium),
            if (files.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text('${files.length}/$kAttachmentMaxPerErrand', style: muted),
            ],
            const Spacer(),
            if (!atLimit)
              TextButton.icon(
                onPressed: enabled && !preparing ? onAdd : null,
                icon: const Icon(Icons.attach_file, size: 18),
                label: const Text('Añadir'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (preparing)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          ),
        if (files.isEmpty && !preparing)
          Text('Fotos o PDF. Se suben al guardar.', style: muted),
        for (final (index, file) in files.indexed)
          Card(
            child: ListTile(
              leading: Icon(
                file.contentType.startsWith('image/')
                    ? Icons.image_outlined
                    : Icons.picture_as_pdf_outlined,
                color: theme.colorScheme.primary,
              ),
              title: Text(
                file.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${formatAttachmentSize(file.bytes.length)} · Se sube al guardar',
                style: muted,
              ),
              trailing: IconButton(
                tooltip: 'Quitar adjunto',
                icon: const Icon(Icons.close),
                onPressed: enabled ? () => onRemove(index) : null,
              ),
            ),
          ),
      ],
    );
  }
}

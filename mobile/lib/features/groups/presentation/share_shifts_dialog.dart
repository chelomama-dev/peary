import 'package:material_ui/material_ui.dart';

/// Asks before sharing my shifts with a group: sharing is off by default and
/// never turned on without asking (ADR 0004). `true` if the user accepts.
Future<bool> confirmShareShifts(
  BuildContext context, {
  required String groupName,
}) async {
  final share = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('¿Compartir tus turnos con «$groupName»?'),
      content: const Text(
        'Así verán en el calendario qué días trabajas. Puedes cambiarlo cuando quieras en Grupo.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Compartir'),
        ),
      ],
    ),
  );
  return share ?? false;
}

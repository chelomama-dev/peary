import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef DirtyCheck = bool Function();

/// Tracks open screens with unsaved edits so programmatic navigation (such as
/// tapping a push notification) can ask before discarding them.
class UnsavedChangesGuard {
  final Set<DirtyCheck> _checks = {};

  bool get hasUnsavedChanges => _checks.any((check) => check());

  void register(DirtyCheck check) => _checks.add(check);

  void unregister(DirtyCheck check) => _checks.remove(check);
}

final unsavedChangesGuardProvider = Provider<UnsavedChangesGuard>(
  (ref) => UnsavedChangesGuard(),
);

/// Asks the user whether to discard unsaved edits. Returns `true` only when
/// they confirm.
Future<bool> confirmDiscardChanges(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('¿Descartar los cambios?'),
      content: const Text(
        'Tienes cambios sin guardar. Si continúas, se perderán.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Seguir editando'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Descartar'),
        ),
      ],
    ),
  );
  return result == true;
}

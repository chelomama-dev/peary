import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/auth/auth_state.dart';

/// Explains what deleting the account does and, once confirmed, deletes it.
Future<void> confirmAndDeleteAccount(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _DeleteAccountDialog(),
  );
}

/// The menu entry for "Eliminar cuenta", in the error color.
class DeleteAccountMenuLabel extends StatelessWidget {
  const DeleteAccountMenuLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.person_remove_outlined, color: color),
      title: Text('Eliminar cuenta', style: TextStyle(color: color)),
    );
  }
}

/// Overflow menu of the app bars that offer signing out with a button of its
/// own.
class AccountMenuButton extends StatelessWidget {
  const AccountMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<void>(
      tooltip: 'Más opciones',
      itemBuilder: (_) => [
        PopupMenuItem<void>(
          onTap: () => confirmAndDeleteAccount(context),
          child: const DeleteAccountMenuLabel(),
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  bool _deleting = false;
  Object? _error;

  Future<void> _delete() async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(authStateProvider.notifier).deleteAccount();
    } catch (error) {
      // Gone if the session expired meanwhile: the sign-in screen says so.
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = error;
      });
      return;
    }
    // Usually the router has taken it away together with the screen under it.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  /// Once `DELETE /api/me` may have reached the server, nothing else can be
  /// asked with this session: leaving signs out, without calling the API.
  void _cancel() {
    final auth = ref.read(authStateProvider.notifier);
    if (auth.isDeletionUnconfirmed) {
      unawaited(auth.signOutAfterAccountDeletion(confirmed: false));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final unconfirmed =
        ref.read(authStateProvider.notifier).isDeletionUnconfirmed;

    return PopScope(
      canPop: !_deleting && !unconfirmed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_deleting && unconfirmed) _cancel();
      },
      child: AlertDialog(
        title: const Text('Eliminar cuenta'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tu cuenta se eliminará para siempre: no se puede deshacer.',
            ),
            const SizedBox(height: 16),
            Text('Se borra', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            const Text(
              'Tu nombre, tu correo y tu cuenta de acceso, tus turnos y tipos '
              'de turno, tus móviles registrados, tus ajustes y los grupos en '
              'los que solo estás tú, con todo su contenido.',
            ),
            const SizedBox(height: 16),
            Text(
              'Se queda en tus grupos compartidos',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            const Text(
              'Las tareas, citas y adjuntos que creaste, sin tu nombre. Tus '
              'tareas quedan sin asignar y sales de las citas en las que '
              'participabas. Si eres el último administrador, lo será el '
              'miembro que lleve más tiempo en el grupo.',
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 16),
              Text(
                unconfirmed
                    ? 'No sabemos si tu cuenta se eliminó: no ha llegado la '
                          'respuesta. Pulsa Reintentar, o Cancelar para cerrar '
                          'la sesión.'
                    : userErrorMessage(error),
                style: TextStyle(color: colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _deleting ? null : _cancel,
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: _deleting ? null : _delete,
            child: _deleting
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: 'Eliminando la cuenta',
                    ),
                  )
                : Text(_error == null ? 'Eliminar mi cuenta' : 'Reintentar'),
          ),
        ],
      ),
    );
  }
}

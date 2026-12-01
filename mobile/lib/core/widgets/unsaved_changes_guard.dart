import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Tracks the open forms so programmatic navigation (such as tapping a push
/// notification) can wait for their saves and ask before discarding edits.
class UnsavedChangesGuard {
  final Set<GuardedForm> _forms = {};

  bool get hasUnsavedChanges => _forms.any((form) => form.hasUnsavedChanges);

  /// Waits for the save under way, if any. `false` if it failed and its form
  /// is still there with the error.
  Future<bool> settled() async {
    for (final form in _forms.toList()) {
      if (!await (form._save ?? Future.value(true))) return false;
    }
    return true;
  }

  void discardAll() {
    for (final form in _forms) {
      form._discard();
    }
  }
}

final unsavedChangesGuardProvider = Provider<UnsavedChangesGuard>(
  (ref) => UnsavedChangesGuard(),
);

/// A form that creates or changes an [Item], known to [UnsavedChangesGuard].
mixin GuardedForm<W extends ConsumerStatefulWidget, Item> on ConsumerState<W> {
  final formKey = GlobalKey<FormState>();
  late final UnsavedChangesGuard _guard;
  Future<bool>? _save;

  /// Saved or discarded: what is still on screen is on its way out.
  bool _finished = false;

  /// What is being changed, once loaded; `null` for something new.
  Item? original;

  /// Whether the fields differ from [original], or from an empty form.
  bool get hasEdits;

  /// Fills the fields in with [item].
  void fillIn(Item item);

  bool get saving => _save != null;

  bool get hasUnsavedChanges => !_finished && hasEdits;

  @override
  void initState() {
    super.initState();
    _guard = ref.read(unsavedChangesGuardProvider).._forms.add(this);
  }

  @override
  void dispose() {
    _guard._forms.remove(this);
    super.dispose();
  }

  void populate(Item item) {
    original = item;
    fillIn(item);
  }

  /// Shows newer data unless the user has edits of their own.
  void showRefreshed(AsyncValue<Item> next) {
    if (next.isLoading || next.hasError || original == null) return;
    if (hasUnsavedChanges) return;
    setState(() => populate(next.value as Item));
  }

  void _discard() {
    if (original case final item?) {
      formKey.currentState?.clearError();
      setState(() => populate(item));
    } else {
      _finished = true;
    }
  }

  /// Runs [action] with [saving] on, unless something is being saved already.
  Future<void> save(
    Future<void> Function() action, {
    required FutureOr<void> Function(Object error) onError,
  }) async {
    if (saving) return;
    final done = Completer<bool>();
    // A block: setState refuses a closure that returns a future.
    setState(() {
      _save = done.future;
    });
    var ok = true;
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ok = false;
      await onError(error);
    } finally {
      if (mounted) setState(() => _save = null);
      done.complete(ok);
    }
  }

  /// Everything is saved: there is nothing left to lose.
  void finish() => _finished = true;

  /// Finishes and goes back, unless another screen is on top by now.
  void close() {
    finish();
    final navigator = Navigator.of(context);
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? false;
    if (isCurrent && navigator.canPop()) navigator.pop();
  }
}

/// Keeps the cursor where it is, and a space being typed.
void setText(TextEditingController controller, String text) {
  if (controller.text.trim() == text) return;
  final cursor = controller.selection;
  controller.value = TextEditingValue(
    text: text,
    selection: cursor.isValid
        ? TextSelection.collapsed(offset: min(cursor.baseOffset, text.length))
        : cursor,
  );
}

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

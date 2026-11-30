import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/shift_dtos.dart';
import 'calendar_widgets.dart';

/// Mis turnos: the shift types I paint on my calendar.
class ShiftTypesScreen extends ConsumerStatefulWidget {
  const ShiftTypesScreen({super.key});

  @override
  ConsumerState<ShiftTypesScreen> createState() => _ShiftTypesScreenState();
}

class _ShiftTypesScreenState extends ConsumerState<ShiftTypesScreen> {
  String? _deletingId;

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    final error = await ref.read(myShiftTypesProvider.notifier).refresh();
    if (mounted && error != null) _showSnackBar(userErrorMessage(error));
  }

  Future<void> _confirmDelete(ShiftType type) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: Text('¿Borrar «${type.name}»?'),
          content: const Text('Se borrarán también los días con este turno.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Borrar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingId = type.shiftTypeId);
    try {
      await ref.read(myShiftTypesProvider.notifier).delete(type.shiftTypeId);
      if (!mounted) return;
      _showSnackBar('Has borrado el turno «${type.name}».');
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final typesAsync = ref.watch(myShiftTypesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mis turnos')),
      body: typesAsync.when(
        loading: () => const LoadingView(message: 'Cargando tus turnos…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: () => ref.read(myShiftTypesProvider.notifier).refresh(),
        ),
        data: (types) => RefreshIndicator(
          onRefresh: _refresh,
          child: types.isEmpty
              ? LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: const EmptyView(
                        icon: Icons.work_outline,
                        title: 'Aún no has creado ningún turno',
                        message: 'Crea tus turnos (Mañana, Noche, Libre…) y píntalos en el calendario. Solo los verán los grupos con los que los compartas.',
                      ),
                    ),
                  ),
                )
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < types.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            _ShiftTypeTile(
                              type: types[i],
                              busy: _deletingId == types[i].shiftTypeId,
                              onTap: () => context.push(
                                '/calendar/shift-types/${types[i].shiftTypeId}',
                              ),
                              onDelete: () => _confirmDelete(types[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/calendar/shift-types/new'),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo turno'),
      ),
    );
  }
}

class _ShiftTypeTile extends StatelessWidget {
  const _ShiftTypeTile({
    required this.type,
    required this.busy,
    required this.onTap,
    required this.onDelete,
  });

  final ShiftType type;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: SizedBox(
        width: 40,
        child: Center(child: ShiftCodeChip.forType(type, height: 28)),
      ),
      title: Text(type.name, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(formatShiftHours(type.startTime, type.endTime)),
      onTap: onTap,
      trailing: busy
          ? const SizedBox(
              width: 24,
              height: 24,
              child: Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : IconButton(
              tooltip: 'Borrar turno',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
    );
  }
}

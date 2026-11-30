import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../groups/presentation/share_shifts_dialog.dart';
import '../../me/data/me_repository.dart';
import '../../tasks/data/task_dtos.dart' show PatchField;
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/form_errors.dart';
import '../data/shift_dtos.dart';
import '../data/shift_validation.dart';
import 'calendar_widgets.dart';

/// The names of [PearyPalette.shiftSwatchValues], for screen readers.
const List<String> _swatchNames = [
  'Arena',
  'Sol',
  'Menta',
  'Cielo',
  'Noche',
  'Lavanda',
  'Rosa',
  'Turquesa',
  'Gris',
];

/// Create or change one of my shift types.
class ShiftTypeFormScreen extends ConsumerStatefulWidget {
  const ShiftTypeFormScreen({super.key, this.shiftTypeId});

  final String? shiftTypeId;

  bool get isEditing => shiftTypeId != null;

  @override
  ConsumerState<ShiftTypeFormScreen> createState() =>
      _ShiftTypeFormScreenState();
}

class _ShiftTypeFormScreenState extends ConsumerState<ShiftTypeFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();

  ShiftType? _original;
  bool _initialized = false;
  bool _saving = false;
  String _color = PearyPalette.shiftSwatchValues.first;
  bool _noHours = false;
  TimeOfDay _start = const TimeOfDay(hour: 7, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 15, minute: 0);
  late final UnsavedChangesGuard _unsavedGuard;

  @override
  void initState() {
    super.initState();
    _unsavedGuard = ref.read(unsavedChangesGuardProvider);
    _unsavedGuard.register(_isDirty);
  }

  @override
  void dispose() {
    _unsavedGuard.unregister(_isDirty);
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  bool _isDirty() {
    if (_saving) return false;
    final name = _nameController.text.trim();
    final code = _codeController.text.trim();
    if (!widget.isEditing) {
      return name.isNotEmpty ||
          code.isNotEmpty ||
          _color != PearyPalette.shiftSwatchValues.first ||
          _noHours ||
          _start != const TimeOfDay(hour: 7, minute: 0) ||
          _end != const TimeOfDay(hour: 15, minute: 0);
    }
    final original = _original;
    if (original == null) return false;
    return name != original.name ||
        code != original.code ||
        _color != original.color.toUpperCase() ||
        _noHours != !original.hasHours ||
        (!_noHours &&
            (formatApiTime(_start) != original.startTime ||
                formatApiTime(_end) != original.endTime));
  }

  void _populate(ShiftType type) {
    if (_initialized) return;
    _initialized = true;
    _original = type;
    _nameController.text = type.name;
    _codeController.text = type.code;
    _color = type.color.toUpperCase();
    _noHours = !type.hasHours;
    _start = parseApiTime(type.startTime) ?? _start;
    _end = parseApiTime(type.endTime) ?? _end;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
      helpText: start ? 'Hora de entrada' : 'Hora de salida',
    );
    if (picked == null) return;
    setState(() => start ? _start = picked : _end = picked);
  }

  Future<void> _save(List<ShiftType> mine) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final name = _nameController.text.trim();
    final code = _codeController.text.trim();
    final startTime = _noHours ? null : formatApiTime(_start);
    final endTime = _noHours ? null : formatApiTime(_end);
    final notifier = ref.read(myShiftTypesProvider.notifier);

    setState(() => _saving = true);
    try {
      final original = _original;
      if (original == null) {
        final wasFirst = mine.isEmpty;
        await notifier.create(
          CreateShiftTypeRequest(
            name: name,
            code: code,
            color: _color,
            startTime: startTime,
            endTime: endTime,
          ),
        );
        if (!mounted) return;
        if (wasFirst) {
          // Saved: no spinner behind the question.
          setState(() => _saving = false);
          await _offerSharing();
        }
        if (!mounted) return;
        _showSnackBar('Turno «$name» creado.');
      } else {
        final hoursChanged =
            original.startTime != startTime || original.endTime != endTime;
        final request = UpdateShiftTypeRequest(
          name: name != original.name ? name : null,
          code: code != original.code ? code : null,
          color: _color != original.color.toUpperCase() ? _color : null,
          // The contract wants both times or neither, so send both.
          startTime: hoursChanged
              ? PatchField.value(startTime)
              : const PatchField.absent(),
          endTime: hoursChanged
              ? PatchField.value(endTime)
              : const PatchField.absent(),
        );
        if (!request.isEmpty) {
          await notifier.edit(original.shiftTypeId, request);
        }
        if (!mounted) return;
        _showSnackBar('Turno «$name» guardado.');
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(formErrorMessage(error, shiftTypeFieldErrorEs));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// After the first shift type, ask once whether the open group should see
  /// my shifts. Sharing is never turned on without asking (ADR 0004).
  Future<void> _offerSharing() async {
    final GroupDetail group;
    final String? groupId;
    try {
      await ref.read(meProvider.future);
      groupId = ref.read(currentGroupIdProvider);
      final loaded = await ref.read(currentGroupProvider.future);
      if (loaded == null) return;
      group = loaded;
    } catch (_) {
      return; // Without the group there's nothing to offer; never guess.
    }
    if (!mounted) return;
    final meId = ref.read(meProvider).value?.userId;
    if (groupId == null || group.groupId != groupId) return;
    final me = group.members.where((m) => m.userId == meId).firstOrNull;
    if (me == null || me.sharesShifts) return;

    final share = await confirmShareShifts(context, groupName: group.name);
    if (!share || !mounted) return;
    try {
      await ref.read(currentGroupProvider.notifier).setSharesShifts(true);
      ref.invalidate(calendarMonthProvider);
    } catch (error) {
      if (mounted) _showSnackBar(userErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final typesAsync = ref.watch(myShiftTypesProvider);
    final title = widget.isEditing ? 'Editar turno' : 'Nuevo turno';

    return typesAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const LoadingView(message: 'Cargando tus turnos…'),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ErrorView(
          error: error,
          onRetry: () => ref.read(myShiftTypesProvider.notifier).refresh(),
        ),
      ),
      data: (types) {
        if (widget.isEditing) {
          final type = types
              .where((t) => t.shiftTypeId == widget.shiftTypeId)
              .firstOrNull;
          if (type == null && _original == null) {
            return Scaffold(
              appBar: AppBar(title: Text(title)),
              body: ErrorView(
                title: 'Este turno ya no existe',
                error: const ApiException(
                  statusCode: 404,
                  message: 'Puede que lo hayas borrado desde otro móvil.',
                ),
                onRetry: () =>
                    ref.read(myShiftTypesProvider.notifier).refresh(),
              ),
            );
          }
          if (type != null) _populate(type);
        }
        return _buildForm(context, title, types);
      },
    );
  }

  Widget _buildForm(BuildContext context, String title, List<ShiftType> types) {
    final theme = Theme.of(context);
    final palette = PearyPalette.of(context);
    final swatches = [
      if (PearyPalette.shiftSwatchIndexOf(_color) == null) _color,
      ...PearyPalette.shiftSwatchValues,
    ];
    final endsNextDay =
        !_noHours &&
        shiftEndsNextDay(formatApiTime(_start), formatApiTime(_end));

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _formKey,
        // Not lazy: the Form validates only the fields that are built.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ShiftCodeChip(
                  code: _codeController.text.trim().isEmpty
                      ? '?'
                      : _codeController.text.trim(),
                  color: _color,
                  height: 40,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                enabled: !_saving,
                maxLength: kShiftTypeNameMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre',
                  hintText: 'Ej. Mañana',
                ),
                validator: (value) => validateShiftTypeName(
                  value,
                  mine: types,
                  editingId: widget.shiftTypeId,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _codeController,
                enabled: !_saving,
                maxLength: kShiftTypeCodeMaxLength,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Abreviatura',
                  hintText: 'Ej. M',
                  helperText: 'Es lo que se ve en cada día del calendario.',
                ),
                onChanged: (_) => setState(() {}),
                validator: validateShiftTypeCode,
              ),
              const SizedBox(height: 16),
              Text('Color', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in swatches)
                    _SwatchButton(
                      hex: hex,
                      name: switch (PearyPalette.shiftSwatchIndexOf(hex)) {
                        final i? => _swatchNames[i],
                        null => 'Color actual',
                      },
                      selected: hex == _color,
                      colors: palette.shiftColorsFor(hex),
                      onTap: _saving
                          ? null
                          : () => setState(() => _color = hex),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sin horario'),
                subtitle: const Text('Para días como Libre o Vacaciones.'),
                value: _noHours,
                onChanged: _saving ? null : (v) => setState(() => _noHours = v),
              ),
              if (!_noHours) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.login_outlined),
                  title: const Text('Entrada'),
                  subtitle: Text(formatApiTime(_start)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _saving ? null : () => _pickTime(start: true),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout_outlined),
                  title: const Text('Salida'),
                  subtitle: Text(
                    endsNextDay
                        ? '${formatApiTime(_end)} del día siguiente'
                        : formatApiTime(_end),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _saving ? null : () => _pickTime(start: false),
                ),
                const SizedBox(height: 4),
                Text(
                  'Horas de tu trabajo, tal cual: no cambian con la zona horaria del grupo.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : () => _save(types),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        widget.isEditing ? 'Guardar cambios' : 'Crear turno',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwatchButton extends StatelessWidget {
  const _SwatchButton({
    required this.hex,
    required this.name,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String hex;
  final String name;
  final bool selected;
  final (Color, Color) colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (fill, onFill) = colors;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: name,
      selected: selected,
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: name,
        child: InkResponse(
          key: ValueKey('swatch-$hex'),
          onTap: onTap,
          radius: 26,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? scheme.onSurface : Colors.transparent,
                width: 2,
              ),
            ),
            padding: const EdgeInsets.all(4),
            child: DecoratedBox(
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: selected
                  ? Icon(Icons.check, color: onFill, size: 20)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

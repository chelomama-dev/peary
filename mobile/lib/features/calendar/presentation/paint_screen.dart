import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/shift_dtos.dart';
import '../data/shift_paint_controller.dart';
import '../data/shifts_repository.dart';
import 'calendar_widgets.dart';

/// Modo pintar: pick one of my shift types (or the eraser) and tap or drag
/// across the days of my month. Painting is optimistic and saved in batches
/// (see [ShiftPaintController]); leaving the mode saves what is left.
class PaintScreen extends ConsumerStatefulWidget {
  const PaintScreen({super.key, this.now, this.debounce});

  /// Fixed "now" for tests.
  final DateTime? now;

  /// Save delay after the last tap; 600 ms by default.
  final Duration? debounce;

  @override
  ConsumerState<PaintScreen> createState() => _PaintScreenState();
}

class _PaintScreenState extends ConsumerState<PaintScreen> {
  late final ShiftPaintController _controller;
  late final AppLifecycleListener _lifecycle;
  late DateTime _today;
  late DateTime _month;

  String? _tool;
  bool _erasing = false;
  bool _leaving = false;

  bool _monthLoading = true;
  Object? _monthError;
  int _loadGeneration = 0;
  String? _lastPaintedDate;

  @override
  void initState() {
    super.initState();
    final repository = ref.read(shiftsRepositoryProvider);
    _controller = ShiftPaintController(
      send: repository.paintShifts,
      debounce: widget.debounce ?? const Duration(milliseconds: 600),
      onError: _showSaveError,
    );
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(_controller.flush()),
    );
    _today = todayInTimeZone(null, now: widget.now);
    _month = monthOf(_today);
    _loadMonth();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final controller = _controller;
    if (controller.hasUnsavedChanges) {
      // Leaving some other way (sign out, a deep link): save what's left.
      controller.onError = null;
      unawaited(controller.flush().whenComplete(controller.dispose));
    } else {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMonth() async {
    final generation = ++_loadGeneration;
    final grid = MonthGrid(_month);
    setState(() {
      _monthLoading = true;
      _monthError = null;
    });
    try {
      final days = await ref
          .read(shiftsRepositoryProvider)
          .listMyShifts(from: grid.fromApi, to: grid.toApi);
      if (!mounted || generation != _loadGeneration) return;
      _controller.load(days, from: grid.fromApi, to: grid.toApi);
      setState(() => _monthLoading = false);
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _monthLoading = false;
        _monthError = error;
      });
    }
  }

  void _changeMonth(int delta) {
    setState(() => _month = addMonths(_month, delta));
    _loadMonth();
  }

  void _showSaveError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'No se han guardado los últimos días. ${userErrorMessage(error)}',
          ),
          action: SnackBarAction(
            label: 'Reintentar',
            onPressed: () => unawaited(_controller.retry()),
          ),
        ),
      );
  }

  /// Saves what is left and goes back to the calendar; stays if it fails.
  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final error = await _controller.flush();
    if (!mounted) return;
    setState(() => _leaving = false);
    if (error != null) return;
    ref.invalidate(calendarMonthProvider);
    Navigator.of(context).pop();
  }

  void _paintDay(DateTime day) {
    if (_monthLoading || _monthError != null) return;
    final typeId = _erasing ? null : _tool;
    if (!_erasing && typeId == null) return;
    _controller.paint(formatApiDate(day), typeId);
  }

  void _paintAt(Offset position, Size size, MonthGrid grid) {
    final cellWidth = size.width / 7;
    final cellHeight = size.height / MonthGrid.weeks;
    if (position.dx < 0 || position.dy < 0) return;
    final col = (position.dx / cellWidth).floor();
    final row = (position.dy / cellHeight).floor();
    if (col > 6 || row >= MonthGrid.weeks) return;
    final day = grid.dayAt(row * 7 + col);
    final date = formatApiDate(day);
    if (date == _lastPaintedDate) return;
    _lastPaintedDate = date;
    _paintDay(day);
  }

  Future<void> _openShiftTypes() async {
    await context.push('/calendar/shift-types');
    if (mounted) _loadMonth();
  }

  @override
  Widget build(BuildContext context) {
    final typesAsync = ref.watch(myShiftTypesProvider);
    final types = typesAsync.value;
    if (types != null) {
      final ids = {for (final type in types) type.shiftTypeId};
      if (_tool == null || !ids.contains(_tool)) {
        _tool = types.isEmpty ? null : types.first.shiftTypeId;
      }
    }

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => PopScope(
        canPop: !_controller.hasUnsavedChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            ref.invalidate(calendarMonthProvider);
          } else {
            unawaited(_leave());
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Pintar mis turnos'),
            actions: [
              IconButton(
                tooltip: 'Mis turnos',
                icon: const Icon(Icons.work_outline),
                onPressed: _openShiftTypes,
              ),
              TextButton(
                onPressed: _leaving ? null : _leave,
                child: const Text('Listo'),
              ),
            ],
          ),
          body: typesAsync.when(
            loading: () => const LoadingView(message: 'Cargando tus turnos…'),
            error: (error, _) => ErrorView(
              error: error,
              onRetry: () => ref.read(myShiftTypesProvider.notifier).refresh(),
            ),
            data: (types) => types.isEmpty
                ? EmptyView(
                    icon: Icons.work_outline,
                    title: 'Aún no has creado ningún turno',
                    message: 'Crea tus turnos (Mañana, Noche, Libre…) y luego píntalos en el calendario.',
                    action: FilledButton.icon(
                      onPressed: () =>
                          context.push('/calendar/shift-types/new'),
                      icon: const Icon(Icons.add),
                      label: const Text('Crear turno'),
                    ),
                  )
                : _buildPainter(context, types),
          ),
        ),
      ),
    );
  }

  Widget _buildPainter(BuildContext context, List<ShiftType> types) {
    final theme = Theme.of(context);
    final grid = MonthGrid(_month);
    final byId = {for (final type in types) type.shiftTypeId: type};

    final String status;
    if (_controller.hasUnsavedChanges || _controller.isSaving) {
      status = 'Guardando…';
    } else if (_controller.lastError != null) {
      status = 'No se han guardado los últimos días.';
    } else {
      status = 'Toca o arrastra sobre los días para pintar.';
    }

    return Column(
      children: [
        MonthHeader(
          month: _month,
          onPrevious: () => _changeMonth(-1),
          onNext: () => _changeMonth(1),
        ),
        const WeekdayHeader(),
        Expanded(
          child: _monthError != null
              ? ErrorView(
                  title: 'No se han podido cargar tus turnos',
                  error: _monthError!,
                  onRetry: _loadMonth,
                )
              : Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final cellHeight =
                              (constraints.maxHeight / MonthGrid.weeks).clamp(
                                48.0,
                                72.0,
                              );
                          final size = Size(
                            constraints.maxWidth,
                            cellHeight * MonthGrid.weeks,
                          );
                          return Align(
                            alignment: Alignment.topCenter,
                            child: GestureDetector(
                              key: const ValueKey('paint-grid'),
                              behavior: HitTestBehavior.opaque,
                              // Paint from where the finger went down, not
                              // from where the drag was recognised.
                              dragStartBehavior: DragStartBehavior.down,
                              onTapUp: (details) {
                                _lastPaintedDate = null;
                                _paintAt(details.localPosition, size, grid);
                              },
                              onPanStart: (details) {
                                _lastPaintedDate = null;
                                _paintAt(details.localPosition, size, grid);
                              },
                              onPanUpdate: (details) =>
                                  _paintAt(details.localPosition, size, grid),
                              onPanEnd: (_) => _lastPaintedDate = null,
                              child: SizedBox.fromSize(
                                size: size,
                                child: MonthGridView(
                                  grid: grid,
                                  cellHeight: cellHeight,
                                  padding: EdgeInsets.zero,
                                  cellBuilder: (context, day) {
                                    final date = formatApiDate(day);
                                    return _PaintDayCell(
                                      key: ValueKey('paint-day-$date'),
                                      day: day,
                                      inMonth: grid.isInMonth(day),
                                      isToday: isSameDate(day, _today),
                                      type: byId[_controller.typeOn(date)],
                                      onSemanticTap: () => _paintDay(day),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_monthLoading)
                      const Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color:
                  _controller.lastError != null &&
                      !_controller.hasUnsavedChanges
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        _ToolBar(
          types: types,
          selectedTypeId: _erasing ? null : _tool,
          erasing: _erasing,
          onSelectType: (id) => setState(() {
            _tool = id;
            _erasing = false;
          }),
          onSelectEraser: () => setState(() => _erasing = true),
        ),
      ],
    );
  }
}

class _PaintDayCell extends StatelessWidget {
  const _PaintDayCell({
    super.key,
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.type,
    required this.onSemanticTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final ShiftType? type;
  final VoidCallback onSemanticTap;

  @override
  Widget build(BuildContext context) {
    final shift = type;
    return Semantics(
      label: '${formatAgendaDate(day)}: ${shift?.name ?? 'sin turno'}',
      button: true,
      excludeSemantics: true,
      onTap: onSemanticTap,
      child: Opacity(
        opacity: inMonth ? 1 : 0.55,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Column(
            children: [
              DayNumber(day: day, isToday: isToday, inMonth: inMonth),
              const SizedBox(height: 2),
              Expanded(
                child: shift == null
                    ? const SizedBox.expand()
                    : ShiftCodeChip.forType(
                        shift,
                        height: double.infinity,
                        expand: true,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolBar extends StatelessWidget {
  const _ToolBar({
    required this.types,
    required this.selectedTypeId,
    required this.erasing,
    required this.onSelectType,
    required this.onSelectEraser,
  });

  final List<ShiftType> types;
  final String? selectedTypeId;
  final bool erasing;
  final ValueChanged<String> onSelectType;
  final VoidCallback onSelectEraser;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              // The eraser stays in reach however many types there are.
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: ChoiceChip(
                  key: const ValueKey('tool-eraser'),
                  showCheckmark: false,
                  selected: erasing,
                  onSelected: (_) => onSelectEraser(),
                  avatar: const Icon(Icons.backspace_outlined),
                  label: const Text('Borrar'),
                ),
              ),
              const VerticalDivider(width: 1, indent: 16, endIndent: 16),
              Expanded(
                child: SingleChildScrollView(
                  // At most 20 types: build them all, no need to be lazy.
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                  child: Row(
                    children: [
                      for (final type in types) ...[
                        ChoiceChip(
                          key: ValueKey('tool-${type.shiftTypeId}'),
                          showCheckmark: false,
                          selected:
                              !erasing && selectedTypeId == type.shiftTypeId,
                          onSelected: (_) => onSelectType(type.shiftTypeId),
                          tooltip: formatShiftTypeLine(type),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ShiftCodeChip.forType(type, height: 24),
                              const SizedBox(width: 8),
                              Text(type.name),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

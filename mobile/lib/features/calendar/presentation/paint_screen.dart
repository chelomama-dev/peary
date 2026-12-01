import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/auth/auth_state.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../data/calendar_dates.dart';
import '../data/calendar_formatting.dart';
import '../data/calendar_providers.dart';
import '../data/shift_dtos.dart';
import '../data/shift_paint_controller.dart';
import '../data/shift_validation.dart' show kCalendarMaxDate, kCalendarMinDate;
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
  static const double _minCellHeight = 48;
  static const double _maxCellHeight = 72;

  late final ShiftPaintController _controller;
  late final AppLifecycleListener _lifecycle;
  late DateTime _today;
  late DateTime _month;

  /// Kept to refresh the calendar once `ref` is gone (see [dispose]).
  late final ProviderContainer _container;

  /// Outlives the screen while what is left is being sent.
  late final ProviderSubscription<AsyncValue<AuthState>> _session;

  /// Something was sent since the calendar was last refreshed.
  bool _calendarStale = false;

  String? _tool;
  bool _erasing = false;
  bool _leaving = false;

  /// The "Reintentar" on screen, if any. It must not outlive [_controller].
  late ScaffoldMessengerState _messenger;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _errorSnackBar;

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
      onSaved: () => _calendarStale = true,
    );
    _controller.addListener(_hideSolvedError);
    _container = ProviderScope.containerOf(context, listen: false);
    _session = _container.listen(authStateProvider, (_, next) {
      // What was painted must not go out with the next user's token.
      if (next.value?.status == AuthStatus.signedOut) _controller.abandon();
    });
    final types = ref.read(myShiftTypesProvider).value;
    if (types != null) _tool = _toolAmong(types);
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(_controller.flush()),
    );
    _today = todayInTimeZone(null, now: widget.now);
    _month = monthOf(_today);
    _loadMonth();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final controller = _controller..removeListener(_hideSolvedError);
    _hideErrorSnackBar();
    if (controller.hasUnsavedChanges || controller.lastError != null) {
      // Leaving some other way (a notification): save what's left, also what
      // failed before, and tell if that doesn't work.
      controller.onError = null;
      _calendarStale = true;
      final messenger = _messenger;
      unawaited(
        controller.retry().then((error) {
          if (error != null && messenger.mounted) {
            messenger.showSnackBar(SnackBar(content: Text(_notSaved(error))));
          }
          _session.close();
          controller.dispose();
          _refreshCalendar();
        }),
      );
    } else {
      _session.close();
      controller.dispose();
      _refreshCalendar();
    }
    super.dispose();
  }

  /// Reloads the calendar if anything was sent since the last time.
  void _refreshCalendar() {
    if (!_calendarStale) return;
    _calendarStale = false;
    // Later: the route can go away while the tree is being built.
    scheduleMicrotask(() {
      try {
        _container.invalidate(calendarMonthProvider);
      } on StateError {
        // The whole app is gone: there is no calendar to refresh.
      }
    });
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
    final month = addMonths(_month, delta);
    if (month.isBefore(kCalendarFirstMonth) ||
        month.isAfter(kCalendarLastMonth)) {
      return;
    }
    setState(() => _month = month);
    _loadMonth();
  }

  String _notSaved(Object error) =>
      'No se han guardado los últimos días. ${userErrorMessage(error)}';

  void _showSaveError(Object error) {
    _calendarStale = true; // Part of it may have been saved.
    if (!mounted) return;
    _messenger.hideCurrentSnackBar();
    final snackBar = _errorSnackBar = _messenger.showSnackBar(
      SnackBar(
        content: Text(_notSaved(error)),
        action: SnackBarAction(
          label: 'Reintentar',
          onPressed: () => unawaited(_controller.retry()),
        ),
      ),
    );
    unawaited(
      snackBar.closed.then((_) {
        if (_errorSnackBar == snackBar) _errorSnackBar = null;
      }),
    );
  }

  /// The failed days were saved, painted again or forgotten: nothing to retry.
  void _hideSolvedError() {
    if (_controller.lastError == null) _hideErrorSnackBar();
  }

  void _hideErrorSnackBar() {
    final snackBar = _errorSnackBar;
    if (snackBar == null) return;
    _errorSnackBar = null;
    // Later: the route can go away while the tree is being built.
    scheduleMicrotask(() {
      if (_messenger.mounted) snackBar.close();
    });
  }

  /// Saves what is left and goes back to the calendar; stays if it fails.
  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    final error = await _controller.flush();
    if (!mounted) return;
    setState(() => _leaving = false);
    if (error != null) return;
    _refreshCalendar();
    // "Mis turnos" may have been opened while it was saving.
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
  }

  void _paintDay(DateTime day) {
    if (_monthLoading || _monthError != null) return;
    final typeId = _erasing ? null : _tool;
    if (!_erasing && typeId == null) return;
    // The grid's first and last days can fall outside the contract's range.
    if (day.isBefore(kCalendarMinDate) || day.isAfter(kCalendarMaxDate)) return;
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
    if (!mounted) return;
    _syncTypes(ref.read(myShiftTypesProvider));
    _loadMonth();
  }

  /// The chosen type while it exists, or the first one.
  String? _toolAmong(List<ShiftType> types) {
    if (types.any((type) => type.shiftTypeId == _tool)) return _tool;
    return types.isEmpty ? null : types.first.shiftTypeId;
  }

  /// Follows changes to my shift types: forgets the days of deleted types and
  /// picks another one to paint with. A list that is loading or failed says
  /// nothing about which types exist.
  void _syncTypes(AsyncValue<List<ShiftType>> state) {
    final types = state.value;
    if (types == null || state.isLoading || state.hasError) return;
    _controller.forgetTypesNotIn({for (final type in types) type.shiftTypeId});
    final tool = _toolAmong(types);
    if (tool != _tool) setState(() => _tool = tool);
  }

  @override
  Widget build(BuildContext context) {
    final typesAsync = ref.watch(myShiftTypesProvider);
    ref.listen(myShiftTypesProvider, (_, next) => _syncTypes(next));

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => PopScope(
        canPop: !_controller.hasUnsavedChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            // With something unsaved, [dispose] saves it and refreshes.
            if (!_controller.hasUnsavedChanges) _refreshCalendar();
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
        Expanded(
          child: CustomScrollView(
            // Only scrolls when the six weeks don't fit (landscape, split
            // screen); otherwise dragging always paints.
            primary: false,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    MonthHeader(
                      month: _month,
                      onPrevious: _month.isAfter(kCalendarFirstMonth)
                          ? () => _changeMonth(-1)
                          : null,
                      onNext: _month.isBefore(kCalendarLastMonth)
                          ? () => _changeMonth(1)
                          : null,
                    ),
                    const WeekdayHeader(),
                  ],
                ),
              ),
              if (_monthError != null)
                SliverToBoxAdapter(
                  child: ErrorView(
                    title: 'No se han podido cargar tus turnos',
                    error: _monthError!,
                    onRetry: _loadMonth,
                  ),
                )
              else
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final available =
                        constraints.viewportMainAxisExtent -
                        constraints.precedingScrollExtent;
                    // Whole dp, so that rounding never makes it scroll.
                    final cellHeight = (available / MonthGrid.weeks)
                        .floorToDouble()
                        .clamp(_minCellHeight, _maxCellHeight);
                    return SliverToBoxAdapter(
                      child: _buildGrid(
                        grid,
                        byId,
                        Size(
                          constraints.crossAxisExtent - 16,
                          cellHeight * MonthGrid.weeks,
                        ),
                      ),
                    );
                  },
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

  Widget _buildGrid(MonthGrid grid, Map<String, ShiftType> byId, Size size) {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: GestureDetector(
            key: const ValueKey('paint-grid'),
            behavior: HitTestBehavior.opaque,
            // Paint from where the finger went down, not from where the drag
            // was recognised.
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
                cellHeight: size.height / MonthGrid.weeks,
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
        ),
        if (_monthLoading)
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: LinearProgressIndicator(minHeight: 2),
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

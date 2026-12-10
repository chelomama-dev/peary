import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/formatting/date_formatting.dart';
import '../../../core/models/user_ref.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/stale_notice.dart';
import '../../groups/data/groups_repository.dart';
import '../../groups/presentation/group_switcher.dart';
import '../../me/data/me_repository.dart';
import '../data/errand_dtos.dart';
import '../data/errand_formatting.dart';
import '../data/errand_grouping.dart';
import '../data/errands_providers.dart';

/// Recados: the open group's errands by day, or the done ones.
class ErrandsScreen extends ConsumerStatefulWidget {
  const ErrandsScreen({super.key, this.now, this.clock});

  /// Fixed "now" for tests.
  final DateTime? now;

  /// Live clock for tests; takes precedence over [now].
  final DateTime Function()? clock;

  @override
  ConsumerState<ErrandsScreen> createState() => _ErrandsScreenState();
}

class _ErrandsScreenState extends ConsumerState<ErrandsScreen> {
  final Set<String> _busy = {};
  late final AppLifecycleListener _lifecycle;
  Timer? _midnightTimer;
  String? _timeZone;
  DateTime? _today;

  DateTime _currentNow() =>
      widget.clock?.call() ?? widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _syncToday);
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Draws again when the day has changed: at midnight, or back in the app.
  void _syncToday() {
    if (!mounted) return;
    _scheduleMidnight();
    if (todayInTimeZone(_timeZone, now: _currentNow()) != _today) {
      setState(() {});
    }
  }

  void _scheduleMidnight() {
    _midnightTimer?.cancel();
    // A fixed "now" never reaches it.
    if (widget.clock == null && widget.now != null) return;
    _midnightTimer = Timer(
      durationUntilNextMidnight(_timeZone, now: _currentNow()),
      _syncToday,
    );
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    final error = await ref.read(errandsListProvider.notifier).refresh();
    if (!mounted || error == null) return;
    _showSnackBar(userErrorMessage(error));
  }

  Future<void> _loadMore() async {
    final error = await ref.read(errandsListProvider.notifier).loadMore();
    if (!mounted || error == null) return;
    _showSnackBar(userErrorMessage(error));
  }

  Future<void> _toggle(Errand errand) async {
    if (!_busy.add(errand.errandId)) return;
    setState(() {});
    try {
      final notifier = ref.read(errandsListProvider.notifier);
      if (errand.isDone) {
        await notifier.reopenErrand(errand.errandId);
        if (mounted) _showSnackBar('Recado reabierto.');
      } else {
        final next = (await notifier.completeErrand(errand.errandId)).next;
        if (!mounted) return;
        _showSnackBar(
          next == null
              ? 'Recado hecho.'
              : 'Recado hecho. Siguiente: '
                    '${formatDayLabel(next.date, time: next.startTime, today: _today)}',
        );
      }
    } catch (error) {
      if (mounted) _showSnackBar(userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy.remove(errand.errandId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final status = ref.watch(errandsStatusFilterProvider);
    final mine = ref.watch(errandsMineFilterProvider);
    final category = ref.watch(errandsCategoryFilterProvider);
    final errandsAsync = ref.watch(errandsListProvider);
    final groupAsync = ref.watch(currentGroupProvider);
    final group = groupAsync.value?.groupId == groupId
        ? groupAsync.value
        : null;
    // The days are the group's: nothing is sorted into them before it loads.
    final waitingForGroup =
        groupId != null && group == null && groupAsync.isLoading;
    final invitations = ref.watch(meProvider).value?.invitations.length ?? 0;

    if (_midnightTimer == null || _timeZone != group?.timeZone) {
      _timeZone = group?.timeZone;
      _scheduleMidnight();
    }
    final today = todayInTimeZone(_timeZone, now: _currentNow());
    _today = today;

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          if (invitations > 0)
            IconButton(
              tooltip: 'Invitaciones pendientes',
              icon: Badge.count(
                count: invitations,
                child: const Icon(Icons.mail_outlined),
              ),
              onPressed: () => context.push('/invitations'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ErrandStatus>(
                segments: const [
                  ButtonSegment(
                    value: ErrandStatus.open,
                    label: Text('Pendientes'),
                    icon: Icon(Icons.radio_button_unchecked),
                  ),
                  ButtonSegment(
                    value: ErrandStatus.done,
                    label: Text('Hechos'),
                    icon: Icon(Icons.check_circle_outline),
                  ),
                ],
                selected: {status},
                onSelectionChanged: (selection) => ref
                    .read(errandsStatusFilterProvider.notifier)
                    .set(selection.first),
              ),
            ),
          ),
          _FilterBar(mine: mine, category: category),
          if (errandsAsync.value?.isStale ?? false)
            StaleNotice(onRetry: _refresh),
          Expanded(
            child: errandsAsync.when(
              loading: () => const LoadingView(message: 'Cargando recados…'),
              error: (error, _) => ErrorView(
                error: error,
                onRetry: () => ref.read(errandsListProvider.notifier).refresh(),
              ),
              data: (list) => waitingForGroup
                  ? const LoadingView(message: 'Cargando recados…')
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: list.items.isEmpty
                          ? _Empty(
                              status: status,
                              filtered: mine || category != null,
                            )
                          : _list(list, status, today),
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // The tabs stay alive together: each button needs its own tag.
        heroTag: 'errands-fab',
        onPressed: () => context.push('/errands/new'),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo recado'),
      ),
    );
  }

  Widget _list(ErrandsListState list, ErrandStatus status, DateTime today) {
    Widget card(Errand errand) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _ErrandCard(
        key: ValueKey(errand.errandId),
        errand: errand,
        today: today,
        busy: _busy.contains(errand.errandId),
        onToggle: () => _toggle(errand),
        onTap: () => context.push('/errands/${errand.errandId}'),
      ),
    );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (status == ErrandStatus.done)
          ...list.items.map(card)
        else
          for (final section in groupOpenErrands(list.items, today: today)) ...[
            _SectionHeader(section: section),
            const SizedBox(height: 6),
            ...section.errands.map(card),
            const SizedBox(height: 8),
          ],
        if (list.hasMore)
          _LoadMoreFooter(
            isLoadingMore: list.isLoadingMore,
            error: list.loadMoreError,
            onLoadMore: _loadMore,
          ),
      ],
    );
  }
}

/// "Míos" and the categories, in one scrolling row.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.mine, required this.category});

  final bool mine;
  final ErrandCategory? category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      key: const ValueKey('errand-filters'),
      height: 56,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            FilterChip(
              label: const Text('Míos'),
              selected: mine,
              onSelected: (selected) =>
                  ref.read(errandsMineFilterProvider.notifier).set(selected),
            ),
            const SizedBox(height: 32, child: VerticalDivider(width: 24)),
            for (final item in ErrandCategory.values) ...[
              FilterChip(
                label: Text('${item.emoji} ${item.labelEs}'),
                selected: category == item,
                onSelected: (selected) => ref
                    .read(errandsCategoryFilterProvider.notifier)
                    .set(selected ? item : null),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.status, required this.filtered});

  final ErrandStatus status;
  final bool filtered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = status == ErrandStatus.open;
    final view = filtered
        ? EmptyView(
            icon: Icons.filter_list_off,
            title: 'No hay recados con este filtro',
            message: 'Prueba con otro filtro o míralos todos.',
            action: OutlinedButton(
              onPressed: () {
                ref.read(errandsMineFilterProvider.notifier).set(false);
                ref.read(errandsCategoryFilterProvider.notifier).set(null);
              },
              child: const Text('Ver todos'),
            ),
          )
        : EmptyView(
            icon: open ? Icons.task_alt : Icons.history,
            title: open
                ? 'Nada pendiente. ¡Qué tranquilidad!'
                : 'Todavía no hay recados hechos',
            message: open
                ? 'Cuando haya algo que hacer, apúntalo con "Nuevo recado".'
                : 'Cuando termines un recado aparecerá aquí.',
          );
    // Scrollable, so it can be pulled to refresh.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: view,
        ),
      ),
    );
  }
}

class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter({
    required this.isLoadingMore,
    required this.error,
    required this.onLoadMore,
  });

  final bool isLoadingMore;
  final Object? error;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Cargando más recados…'),
            ],
          ),
        ),
      );
    }
    if (error case final error?) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(
              userErrorMessage(error),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onLoadMore,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: OutlinedButton(
          onPressed: onLoadMore,
          child: const Text('Cargar más'),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});

  final ErrandSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          Text(
            section.kind.titleEs,
            style: theme.textTheme.titleSmall?.copyWith(
              color: section.kind == ErrandSectionKind.overdue
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${section.errands.length}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrandCard extends StatelessWidget {
  const _ErrandCard({
    super.key,
    required this.errand,
    required this.today,
    required this.busy,
    required this.onToggle,
    required this.onTap,
  });

  final Errand errand;
  final DateTime today;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;

    final todayKey = formatApiDate(today);
    final dateColor = errand.isDone
        ? muted
        : errand.date.compareTo(todayKey) < 0
        ? scheme.error
        : errand.date == todayKey
        ? scheme.tertiary
        : muted;
    final completedAt = errand.completedAt;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                height: 40,
                child: busy
                    ? const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Checkbox(
                        semanticLabel: 'Hecho: ${errand.title}',
                        value: errand.isDone,
                        onChanged: (_) => onToggle(),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            errand.category.emoji,
                            semanticsLabel: errand.category.labelEs,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              errand.title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                decoration: errand.isDone
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: errand.isDone ? muted : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (errand.notes case final notes?) ...[
                        const SizedBox(height: 2),
                        Text(
                          notes,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          _MetaBadge(
                            icon: Icons.event_outlined,
                            label: formatDayLabel(
                              errand.date,
                              time: formatErrandTimes(errand),
                              today: today,
                            ),
                            color: dateColor,
                          ),
                          if (errand.location case final location?)
                            _MetaBadge(
                              icon: Icons.place_outlined,
                              label: location,
                              color: muted,
                            ),
                          _MetaBadge(
                            icon: Icons.person_outline,
                            label: errand.assigneeName,
                            color: muted,
                          ),
                          if (errand.recurrence != ErrandRecurrence.none)
                            _MetaBadge(
                              icon: Icons.repeat,
                              label: errand.recurrence.labelEs,
                              color: muted,
                            ),
                          if (errand.reminder != ErrandReminder.none)
                            _MetaBadge(
                              icon: Icons.notifications_outlined,
                              label: errand.reminder.label(wholeDay: errand.isAllDay),
                              color: scheme.tertiary,
                            ),
                          if (errand.attachmentCount > 0)
                            _MetaBadge(
                              icon: Icons.attach_file,
                              label: '${errand.attachmentCount}',
                              color: muted,
                            ),
                          if (errand.isDone)
                            _MetaBadge(
                              icon: Icons.check_circle_outline,
                              label: [
                                'Hecho por ${errand.completedBy.authorName}',
                                if (completedAt != null)
                                  formatUtcTimestampLocal(completedAt),
                              ].join(' · '),
                              color: muted,
                            ),
                        ],
                      ),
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

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        // A long place wraps instead of overflowing.
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

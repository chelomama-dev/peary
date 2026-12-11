import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../groups/data/groups_repository.dart';
import '../../groups/presentation/group_switcher.dart';
import '../../me/data/me_repository.dart';
import '../data/device_location.dart';
import '../data/location_dtos.dart';
import '../data/location_formatting.dart';
import '../data/location_providers.dart';
import '../data/location_repository.dart';
import 'api_tile_provider.dart';
import 'background_permission_screen.dart';
import 'device_setup_screen.dart';
import 'location_sharing.dart';

/// The clock the map measures ages with; tests fix it.
final mapClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The "Mapa" tab: where the members who share their location are (ADR 0011).
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  bool _refreshing = false;

  /// Once a minute: "hace N min" and the grey after an hour move on their
  /// own, without anything new from the API.
  late final Timer _ticker;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    // Back from Settings, the permission may have changed.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(locationAccessProvider),
    );
    // Opening the map, or another group on it, asks for fresh positions.
    ref.listenManual<String?>(currentGroupIdProvider, (previous, next) {
      if (next == null || next == previous) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refreshNow(quiet: true));
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _ticker.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refreshNow({bool quiet = false}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final error =
          await ref.read(groupLocationsProvider.notifier).refreshNow();
      if (!mounted || error == null || quiet) return;
      if (ref.read(groupLocationsProvider).hasValue) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(currentGroupProvider).value;
    final locations = ref.watch(groupLocationsProvider);
    final now = ref.watch(mapClockProvider)();
    final myUserId = ref.watch(meProvider).value?.userId;
    final me = group == null ? null : myMembership(group, myUserId);
    final iShare = me?.sharesLocation ?? false;
    final access = iShare ? ref.watch(locationAccessProvider).value : null;

    return Scaffold(
      appBar: AppBar(
        title: const GroupSwitcherTitle(),
        actions: [
          IconButton(
            tooltip: 'Actualizar ahora',
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: _refreshing ? null : () => _refreshNow(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (group != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Card(child: LocationSharingSwitch(group: group)),
            ),
          // With "while in use" it is only sent while Peary is open: that,
          // not the battery, is why it is old.
          if (iShare && access == LocationAccess.whileInUse)
            const _BackgroundPermissionHint()
          else if (iShare &&
              access == LocationAccess.always &&
              locations.hasValue &&
              !locations.isLoading &&
              _myPositionIsStale(locations.value, myUserId, now))
            const _StaleHint(),
          Expanded(
            child: switch ((locations.value, locations.error)) {
              (final value?, _) => value.members.isEmpty
                  ? _EmptyMap(
                      iShare: me?.sharesLocation ?? false,
                      onRefresh: _refreshNow,
                    )
                  : _MembersMap(
                      key: ValueKey(group?.groupId),
                      locations: value,
                      myUserId: myUserId,
                      now: now,
                      onRefresh: _refreshNow,
                    ),
              (null, final error?) when !locations.isLoading => ErrorView(
                  title: 'No se ha podido cargar el mapa',
                  error: error,
                  onRetry: () =>
                      ref.read(groupLocationsProvider.notifier).reload(),
                ),
              _ => const LoadingView(message: 'Buscando a tu grupo…'),
            },
          ),
        ],
      ),
    );
  }
}

/// I share with "Permitir todo el tiempo", but my own position is older than
/// an hour: the background task is probably being stopped by the phone. No
/// position at all is not stale: sharing was just turned on, or the phone
/// has had no fix to send yet.
bool _myPositionIsStale(
  GroupLocations? locations,
  String? myUserId,
  DateTime now,
) {
  if (locations == null || myUserId == null) return false;
  for (final member in locations.members) {
    if (member.userId == myUserId) {
      return isLocationStale(member.capturedAt, now);
    }
  }
  return false;
}

/// I share, but only "Mientras se usa la app": my position goes only while
/// Peary is open.
class _BackgroundPermissionHint extends ConsumerWidget {
  const _BackgroundPermissionHint();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Card(
        color: scheme.secondaryContainer,
        child: ListTile(
          key: const ValueKey('background-permission-hint'),
          leading: Icon(
            Icons.share_location_outlined,
            color: scheme.onSecondaryContainer,
          ),
          title: Text(
            'Solo se envía con Peary abierta',
            style: TextStyle(color: scheme.onSecondaryContainer),
          ),
          subtitle: Text(
            'Para que se envíe también con la app cerrada, elige «Permitir '
            'todo el tiempo».',
            style: TextStyle(color: scheme.onSecondaryContainer),
          ),
          trailing: TextButton(
            onPressed: () async {
              await Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<LocationAccess>(
                  builder: (_) => const BackgroundPermissionScreen(),
                ),
              );
              if (context.mounted) ref.invalidate(locationAccessProvider);
            },
            child: const Text('Permitir'),
          ),
        ),
      ),
    );
  }
}

class _StaleHint extends StatelessWidget {
  const _StaleHint();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Card(
        color: scheme.tertiaryContainer,
        child: ListTile(
          key: const ValueKey('stale-location-hint'),
          leading: Icon(
            Icons.battery_alert_outlined,
            color: scheme.onTertiaryContainer,
          ),
          title: Text(
            'Tu ubicación no se ha enviado en la última hora',
            style: TextStyle(color: scheme.onTertiaryContainer),
          ),
          subtitle: Text(
            'Puede que el móvil esté parando Peary para ahorrar batería.',
            style: TextStyle(color: scheme.onTertiaryContainer),
          ),
          trailing: TextButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) => const DeviceSetupScreen(),
              ),
            ),
            child: const Text('Revisar'),
          ),
        ),
      ),
    );
  }
}

class _EmptyMap extends StatelessWidget {
  const _EmptyMap({required this.iShare, required this.onRefresh});

  final bool iShare;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: EmptyView(
              icon: Icons.location_off_outlined,
              title: 'Nadie comparte su ubicación en este grupo',
              message: iShare
                  ? 'Tu posición aparecerá aquí en cuanto el móvil la envíe. '
                      'Los demás pueden activarlo desde su móvil, en Mapa o '
                      'en Grupo.'
                  : 'Activa «Compartir mi ubicación con este grupo» arriba '
                      'para empezar. Los demás pueden hacer lo mismo desde '
                      'su móvil.',
            ),
          ),
        ),
      ),
    );
  }
}

/// The map, with a list of the same members below it.
class _MembersMap extends ConsumerStatefulWidget {
  const _MembersMap({
    super.key,
    required this.locations,
    required this.myUserId,
    required this.now,
    required this.onRefresh,
  });

  final GroupLocations locations;
  final String? myUserId;
  final DateTime now;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<_MembersMap> createState() => _MembersMapState();
}

class _MembersMapState extends ConsumerState<_MembersMap> {
  final _controller = MapController();
  Timer? _attributionDebounce;
  String? _attributionKey;
  String? _attribution;
  bool _ready = false;

  @override
  void dispose() {
    _attributionDebounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onCameraChanged(MapCamera camera) {
    if (!ref.read(mapsRepositoryProvider).hasTiles) return;
    _attributionDebounce?.cancel();
    _attributionDebounce = Timer(
      const Duration(milliseconds: 800),
      () => _loadAttribution(camera),
    );
  }

  /// Azure Maps asks to show the copyright it returns for what is on screen.
  Future<void> _loadAttribution(MapCamera camera) async {
    final zoom = camera.zoom.round();
    final b = camera.visibleBounds;
    final bounds = (
      west: b.west,
      south: b.south,
      east: b.east,
      north: b.north,
    );
    // Moving a little doesn't change the copyright.
    final key = '$zoom ${[b.west, b.south, b.east, b.north].map(
          (v) => v.toStringAsFixed(1),
        ).join(',')}';
    if (key == _attributionKey) return;
    _attributionKey = key;
    try {
      final attribution = await ref
          .read(mapsRepositoryProvider)
          .getAttribution(zoom: zoom, bounds: bounds);
      if (mounted) setState(() => _attribution = attribution.text);
    } on Object {
      // Keeps the last one; the next move tries again.
      _attributionKey = null;
    }
  }

  void _focus(MemberLocation member) {
    if (!_ready) return;
    _controller.move(
      LatLng(member.latitude, member.longitude),
      _controller.camera.zoom < 14 ? 15 : _controller.camera.zoom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maps = ref.watch(mapsRepositoryProvider);
    final members = widget.locations.members;
    final points = [
      for (final m in members) LatLng(m.latitude, m.longitude),
    ];
    final attribution = _attribution;

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter: points.first,
                  initialZoom: 14,
                  initialCameraFit: points.length > 1
                      ? CameraFit.coordinates(
                          coordinates: points,
                          padding: const EdgeInsets.all(56),
                          maxZoom: 16,
                        )
                      : null,
                  minZoom: 3,
                  maxZoom: 19,
                  backgroundColor: scheme.surfaceContainerHigh,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onMapReady: () {
                    _ready = true;
                    _onCameraChanged(_controller.camera);
                  },
                  onPositionChanged: (camera, _) => _onCameraChanged(camera),
                ),
                children: [
                  if (maps.hasTiles)
                    TileLayer(
                      tileProvider: ApiTileProvider(maps),
                      maxNativeZoom: 20,
                      maxZoom: 19,
                    ),
                  CircleLayer(
                    circles: [
                      for (final m in members)
                        CircleMarker(
                          point: LatLng(m.latitude, m.longitude),
                          radius: m.accuracy,
                          useRadiusInMeter: true,
                          color: _colorFor(m, scheme).withValues(alpha: 0.15),
                          borderColor:
                              _colorFor(m, scheme).withValues(alpha: 0.5),
                          borderStrokeWidth: 1,
                        ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      for (final m in members)
                        Marker(
                          point: LatLng(m.latitude, m.longitude),
                          width: 112,
                          height: 64,
                          alignment: const Alignment(0, 0.4),
                          child: _MemberMarker(
                            member: m,
                            isMe: m.userId == widget.myUserId,
                            stale: isLocationStale(m.capturedAt, widget.now),
                            age: formatLocationAge(m.capturedAt, widget.now),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (attribution != null && attribution.isNotEmpty)
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: _Attribution(text: attribution),
                ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                for (final m in members)
                  _MemberTile(
                    member: m,
                    isMe: m.userId == widget.myUserId,
                    now: widget.now,
                    onTap: () => _focus(m),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Color _colorFor(MemberLocation m, ColorScheme scheme) =>
      isLocationStale(m.capturedAt, widget.now)
          ? scheme.outline
          : scheme.primary;
}

String _initial(MemberLocation member) {
  final name = member.displayName.trim();
  return name.isEmpty ? '?' : name.characters.first.toUpperCase();
}

class _MemberMarker extends StatelessWidget {
  const _MemberMarker({
    required this.member,
    required this.isMe,
    required this.stale,
    required this.age,
  });

  final MemberLocation member;
  final bool isMe;
  final bool stale;
  final String age;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = stale ? scheme.outline : scheme.primary;
    final foreground = stale ? scheme.surface : scheme.onPrimary;
    return Semantics(
      label: '${isMe ? 'Tú' : member.displayName}, '
          '${stale ? 'desactualizada, ' : ''}$age',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: scheme.surface, width: 2),
            ),
            child: CircleAvatar(
              radius: 16,
              backgroundColor: background,
              foregroundColor: foreground,
              child: Text(_initial(member)),
            ),
          ),
          const SizedBox(height: 2),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Text(
                stale ? 'desactualizada' : age,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: stale ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.isMe,
    required this.now,
    required this.onTap,
  });

  final MemberLocation member;
  final bool isMe;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stale = isLocationStale(member.capturedAt, now);
    final age = formatLocationAge(member.capturedAt, now);
    return ListTile(
      key: ValueKey('member-location-${member.userId}'),
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: stale ? scheme.outline : scheme.primary,
        foregroundColor: stale ? scheme.surface : scheme.onPrimary,
        child: Text(_initial(member)),
      ),
      title: Text(isMe ? '${member.displayName} (tú)' : member.displayName),
      subtitle: Text(
        stale
            ? 'Desactualizada · $age (${formatLocationTime(member.capturedAt)})'
            : age,
        style: stale ? TextStyle(color: scheme.onSurfaceVariant) : null,
      ),
      trailing: Text(
        formatAccuracy(member.accuracy),
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(text, style: theme.textTheme.labelSmall),
      ),
    );
  }
}

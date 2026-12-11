import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_exception.dart';
import '../../groups/data/group_dtos.dart';
import '../../groups/data/groups_repository.dart';
import '../../me/data/me_repository.dart';
import '../data/device_location.dart';
import '../data/location_providers.dart';
import 'background_permission_screen.dart';
import 'device_setup_screen.dart';
import 'location_disclosure_screen.dart';

/// My own membership in [group], if I am in it.
GroupMember? myMembership(GroupDetail group, String? myUserId) {
  for (final member in group.members) {
    if (member.userId == myUserId) return member;
  }
  return null;
}

/// Turning sharing on, in order (ADR 0011): the disclosure, the foreground
/// permission, the PATCH, "Permitir todo el tiempo" and "Que funcione en tu
/// móvil". Returns a message for the user, or `null` if they stepped back.
Future<String?> turnOnLocationSharing(
  BuildContext context,
  WidgetRef ref,
  GroupDetail group,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final accepted = await navigator.push<bool>(
    MaterialPageRoute(
      builder: (_) => LocationDisclosureScreen(groupName: group.name),
    ),
  );
  if (accepted != true || !context.mounted) return null;
  // Only the group the user was told about.
  if (ref.read(currentGroupIdProvider) != group.groupId) return null;

  final device = ref.read(deviceLocationProvider);
  var access = await device.requestForeground();
  if (!context.mounted) return null;
  if (!access.allowsForeground) {
    if (access == LocationAccess.deniedForever) {
      await _offerSettings(context, device);
    }
    return 'Sin permiso de ubicación no se puede compartir.';
  }

  await ref.read(currentGroupProvider.notifier).setSharesLocation(true);
  // The task starts when /api/me says so (LocationHost).
  unawaited(ref.read(meProvider.notifier).refresh());
  unawaited(_sendNow(ref));
  if (!context.mounted) return null;

  if (access != LocationAccess.always) {
    access = await navigator.push<LocationAccess>(
          MaterialPageRoute(builder: (_) => const BackgroundPermissionScreen()),
        ) ??
        access;
    if (!context.mounted) return null;
  }
  if (access == LocationAccess.always) {
    await navigator.push<void>(
      MaterialPageRoute(builder: (_) => const DeviceSetupScreen()),
    );
    return 'Compartes tu ubicación con «${group.name}».';
  }
  return 'Compartes tu ubicación con «${group.name}» solo mientras Peary '
      'está abierta.';
}

/// My first position, so the map shows me at once.
Future<void> _sendNow(WidgetRef ref) async {
  final reporter = ref.read(locationReporterProvider);
  final locations = ref.read(groupLocationsProvider.notifier);
  await reporter.report();
  await locations.reload();
}

Future<void> _offerSettings(BuildContext context, DeviceLocation device) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Permiso de ubicación desactivado'),
      content: const Text(
        'Has denegado el permiso de ubicación. Puedes activarlo en los '
        'ajustes de Peary, en Permisos › Ubicación.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Abrir ajustes'),
        ),
      ],
    ),
  );
  if (open == true) await device.openAppSettings();
}

/// "Compartir mi ubicación con este grupo", on the map and on the group
/// screen. Turning it off is only the PATCH: the API deletes the position
/// when it was the last group.
class LocationSharingSwitch extends ConsumerStatefulWidget {
  const LocationSharingSwitch({super.key, required this.group});

  final GroupDetail group;

  @override
  ConsumerState<LocationSharingSwitch> createState() =>
      _LocationSharingSwitchState();
}

class _LocationSharingSwitchState extends ConsumerState<LocationSharingSwitch> {
  bool _busy = false;

  Future<void> _onChanged(bool value) async {
    final group = widget.group;
    setState(() => _busy = true);
    String? message;
    try {
      if (value) {
        message = await turnOnLocationSharing(context, ref, group);
      } else {
        await ref.read(currentGroupProvider.notifier).setSharesLocation(false);
        unawaited(ref.read(meProvider.notifier).refresh());
        unawaited(ref.read(groupLocationsProvider.notifier).reload());
        message = 'Has dejado de compartir tu ubicación con «${group.name}».';
      }
    } catch (error) {
      message = userErrorMessage(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final me = myMembership(
      widget.group,
      ref.watch(meProvider).value?.userId,
    );
    return SwitchListTile(
      key: const ValueKey('share-location-switch'),
      secondary: _busy
          ? const SizedBox(
              width: 24,
              height: 24,
              child: Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : const Icon(Icons.share_location_outlined),
      title: const Text('Compartir mi ubicación con este grupo'),
      subtitle: const Text(
        'Verán en el mapa dónde estás. Solo la última posición.',
      ),
      value: me?.sharesLocation ?? false,
      onChanged: (me == null || _busy) ? null : _onChanged,
    );
  }
}

/// Used by the group screen next to the shifts card: my switch and who shares.
class LocationSharingCard extends StatelessWidget {
  const LocationSharingCard({
    super.key,
    required this.group,
    required this.meUserId,
  });

  final GroupDetail group;
  final String? meUserId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sharing = [
      for (final member in group.members)
        if (member.sharesLocation)
          member.userId == meUserId ? 'tú' : member.displayName,
    ];
    final who = sharing.isEmpty
        ? 'Nadie comparte su ubicación todavía.'
        : 'Comparten su ubicación: ${sharing.join(', ')}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Ubicación', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              LocationSharingSwitch(group: group),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: Text(who),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

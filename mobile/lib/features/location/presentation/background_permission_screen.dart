import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/device_location.dart';

/// Second step: explains "Permitir todo el tiempo" and sends the user to
/// Settings for it. Pops with the access there is in the end; with only the
/// foreground one, Peary still shares while it is open.
class BackgroundPermissionScreen extends ConsumerStatefulWidget {
  const BackgroundPermissionScreen({super.key});

  @override
  ConsumerState<BackgroundPermissionScreen> createState() =>
      _BackgroundPermissionScreenState();
}

class _BackgroundPermissionScreenState
    extends ConsumerState<BackgroundPermissionScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _sentToSettings = false;
  bool _busy = false;

  DeviceLocation get _device => ref.read(deviceLocationProvider);

  @override
  void initState() {
    super.initState();
    // Back from Settings: did the user choose it?
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_sentToSettings || !mounted) return;
    final access = await _device.access();
    if (mounted && access == LocationAccess.always) {
      Navigator.of(context).pop(access);
    }
  }

  Future<void> _openSettings() async {
    setState(() => _busy = true);
    try {
      // Android 11+ opens the location page of Peary's settings for this.
      final access = await _device.requestBackground();
      if (!mounted) return;
      if (access == LocationAccess.always) {
        Navigator.of(context).pop(access);
        return;
      }
      // Refused before, so Android won't ask again: Peary's settings page.
      _sentToSettings = true;
      await _device.openAppSettings();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onlyWhileOpen() async {
    final access = await _device.access();
    if (mounted) Navigator.of(context).pop(access);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onlyWhileOpen());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Con la app cerrada')),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    Icon(
                      Icons.share_location_outlined,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Ya compartes tu ubicación mientras Peary está abierta.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Para que también se envíe con la app cerrada, Android '
                      'necesita el permiso «Permitir todo el tiempo».',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'En la pantalla que se abre, entra en Permisos › '
                      'Ubicación y elige «Permitir todo el tiempo». Después '
                      'vuelve a Peary.',
                    ),
                    if (_sentToSettings) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Aún no está en «Permitir todo el tiempo».',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _openSettings,
                      child: const Text('Abrir ajustes'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : _onlyWhileOpen,
                      child: const Text('Solo con la app abierta'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

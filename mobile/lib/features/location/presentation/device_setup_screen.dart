import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/device_settings.dart';

/// "Que funcione en tu móvil": guides the user to keep the background task
/// alive, opening the settings screens where Android allows it (ADR 0011).
/// Xiaomi, Redmi and Poco in detail; other brands in general words.
class DeviceSetupScreen extends ConsumerStatefulWidget {
  const DeviceSetupScreen({super.key});

  @override
  ConsumerState<DeviceSetupScreen> createState() => _DeviceSetupScreenState();
}

class _DeviceSetupScreenState extends ConsumerState<DeviceSetupScreen> {
  late Future<DeviceBrand> _brand;

  DeviceSettings get _settings => ref.read(deviceSettingsProvider);

  @override
  void initState() {
    super.initState();
    _brand = _settings.detectBrand();
  }

  Future<void> _open(Future<SettingsScreen> Function() open) async {
    final opened = await open();
    if (!mounted || opened != SettingsScreen.none) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'No se ha podido abrir. Sigue los pasos escritos.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Que funcione en tu móvil')),
      body: SafeArea(
        child: FutureBuilder<DeviceBrand>(
          future: _brand,
          builder: (context, snapshot) {
            final xiaomi = snapshot.data == DeviceBrand.xiaomi;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      Text(
                        'Algunos móviles detienen las apps en segundo plano '
                        'para ahorrar batería, y entonces tu ubicación deja '
                        'de enviarse. Dos ajustes lo evitan:',
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 16),
                      if (xiaomi) ...[
                        _Step(
                          number: 1,
                          title: 'Ahorro de batería: «Sin restricciones»',
                          text: 'Elige «Sin restricciones» para Peary. Si no '
                              'se abre esa pantalla: Ajustes › Aplicaciones › '
                              'Administrar aplicaciones › Peary › Ahorro de '
                              'batería › Sin restricciones.',
                          action: 'Abrir ahorro de batería',
                          onPressed: () => _open(_settings.openBatterySaver),
                        ),
                        _Step(
                          number: 2,
                          title: 'Inicio automático: activado',
                          text: 'Busca Peary en la lista y activa su '
                              'interruptor. Si no se abre esa pantalla: '
                              'Ajustes › Aplicaciones › Administrar '
                              'aplicaciones › Peary › Inicio automático.',
                          action: 'Abrir inicio automático',
                          onPressed: () => _open(_settings.openAutostart),
                        ),
                      ] else ...[
                        _Step(
                          number: 1,
                          title: 'Batería: «Sin restricciones»',
                          text: 'En los ajustes de Peary, entra en Batería y '
                              'elige «Sin restricciones» (en algunos móviles, '
                              '«No optimizar» o «Permitir actividad en segundo '
                              'plano»).',
                          action: 'Abrir ajustes de Peary',
                          onPressed: () => _open(_settings.openBatterySaver),
                        ),
                        const _Step(
                          number: 2,
                          title: 'Inicio automático',
                          text: 'Si tu móvil tiene una opción de «Inicio '
                              'automático» o de apps que pueden ejecutarse en '
                              'segundo plano, actívala para Peary.',
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        'Peary no muestra ninguna notificación fija: solo '
                        'envía tu posición unas pocas veces por hora.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Hecho'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.title,
    required this.text,
    this.action,
    this.onPressed,
  });

  final int number;
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 14,
              child: Text('$number', style: theme.textTheme.labelLarge),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(text),
                  if (action != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: onPressed, child: Text(action!)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

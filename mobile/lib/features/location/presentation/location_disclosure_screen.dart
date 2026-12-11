import 'package:material_ui/material_ui.dart';

/// The prominent disclosure Google Play asks for before the location
/// permissions (ADR 0011): what is shared, with whom, how often, what is kept
/// and how to stop. `true` when the user accepts.
class LocationDisclosureScreen extends StatelessWidget {
  const LocationDisclosureScreen({super.key, required this.groupName});

  final String groupName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Compartir tu ubicación')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Text(
                    'Antes de empezar, esto es lo que pasará si compartes tu '
                    'ubicación con «$groupName»:',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                  const _Point(
                    icon: Icons.place_outlined,
                    title: 'Qué se comparte',
                    text: 'Dónde está tu móvil: su última posición, con qué '
                        'precisión y a qué hora se tomó. Nada más.',
                  ),
                  _Point(
                    icon: Icons.group_outlined,
                    title: 'Con quién',
                    text: 'Solo con los miembros de «$groupName», en el mapa '
                        'del grupo. En cada grupo decides por separado.',
                  ),
                  const _Point(
                    icon: Icons.schedule_outlined,
                    title: 'Cuándo',
                    text: 'Más o menos cada 15 minutos, también con Peary '
                        'cerrada, y cuando alguien del grupo abre el mapa.',
                  ),
                  const _Point(
                    icon: Icons.history_toggle_off_outlined,
                    title: 'Qué se guarda',
                    text: 'Solo la última posición, sin historial de por dónde '
                        'has ido. Se borra a las 24 horas si no se actualiza, '
                        'al dejar de compartirla en todos tus grupos y al '
                        'cerrar sesión.',
                  ),
                  const _Point(
                    icon: Icons.toggle_off_outlined,
                    title: 'Cómo parar',
                    text: 'Desactiva «Compartir mi ubicación con este grupo» '
                        'en Mapa o en Grupo cuando quieras.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'A continuación Android te pedirá permiso para usar la '
                    'ubicación. Para que funcione con la app cerrada, después '
                    'te ayudaremos a elegir «Permitir todo el tiempo».',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('Aceptar y continuar'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Ahora no'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

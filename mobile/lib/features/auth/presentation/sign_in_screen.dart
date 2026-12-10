import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/auth/auth_state.dart';
import '../../../core/auth/authenticator.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _submitting = false;
  Object? _error;

  Future<void> _startSignIn() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authStateProvider.notifier).signIn();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider).value;
    final isUnconfigured = authState?.status == AuthStatus.unconfigured;
    final sessionExpired = authState?.sessionExpired ?? false;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        Icons.groups_outlined,
                        size: 40,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Peary',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Organiza los recados y turnos de tu familia en un solo lugar.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isUnconfigured)
                    _MessageCard(
                      icon: Icons.settings_outlined,
                      title: 'Configuración incompleta',
                      message: AuthConfigurationException.defaultMessage,
                      containerColor: colorScheme.errorContainer,
                      foregroundColor: colorScheme.onErrorContainer,
                    )
                  else ...[
                    if (sessionExpired && _error == null) ...[
                      _MessageCard(
                        icon: Icons.info_outline,
                        title: 'Sesión caducada',
                        message:
                            'Tu sesión ha caducado. Vuelve a iniciar sesión.',
                        containerColor: colorScheme.secondaryContainer,
                        foregroundColor: colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_error != null) ...[
                      _MessageCard(
                        icon: Icons.error_outline,
                        title: 'No se pudo iniciar sesión',
                        message: userErrorMessage(_error!),
                        containerColor: colorScheme.errorContainer,
                        foregroundColor: colorScheme.onErrorContainer,
                        action: TextButton(
                          onPressed: _submitting ? null : _startSignIn,
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.onErrorContainer,
                          ),
                          child: const Text('Reintentar'),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    FilledButton(
                      onPressed: _submitting ? null : _startSignIn,
                      child: _submitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Iniciar sesión'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _submitting ? null : _startSignIn,
                      child: const Text('Crear cuenta'),
                    ),
                    if (_submitting) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Abriendo el navegador…',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.containerColor,
    required this.foregroundColor,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color containerColor;
  final Color foregroundColor;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: containerColor,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: foregroundColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foregroundColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foregroundColor,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: action,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

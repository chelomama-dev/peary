import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/api/api_exception.dart';
import '../core/auth/auth_state.dart';
import '../features/me/data/me_repository.dart';
import 'location_host.dart';
import 'push_host.dart';
import 'router.dart';
import 'theme.dart';

class PearyApp extends ConsumerStatefulWidget {
  const PearyApp({super.key});

  @override
  ConsumerState<PearyApp> createState() => _PearyAppState();
}

class _PearyAppState extends ConsumerState<PearyApp> {
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _onAppResumed);
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _onAppResumed() async {
    final auth = ref.read(authStateProvider).value;
    if (auth == null || !auth.isSignedIn) return;
    // The account is being deleted: there is nothing to ask for.
    if (ref.read(apiGateProvider).isClosed) return;
    final current = ref.read(meProvider);
    if (current.isLoading) return;
    final hadValue = current.hasValue;
    final error = await ref.read(meProvider.notifier).refresh();
    if (!mounted || error == null || !hadValue) return;
    _scaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    // Here and not on the sign-in screen: it is said once, when it happens.
    ref.listen(authStateProvider, (previous, next) {
      final notice = _accountDeletionNotice(next.value);
      if (notice == null || notice == _accountDeletionNotice(previous?.value)) {
        return;
      }
      _scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
    });
    return PushHost(
      router: router,
      messengerKey: _scaffoldMessengerKey,
      child: LocationHost(
        child: MaterialApp.router(
          scaffoldMessengerKey: _scaffoldMessengerKey,
          title: 'Peary',
          debugShowCheckedModeBanner: false,
          theme: PearyTheme.light(),
          darkTheme: PearyTheme.dark(),
          themeMode: ThemeMode.system,
          locale: const Locale('es', 'ES'),
          supportedLocales: const [Locale('es', 'ES')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
  }
}

String? _accountDeletionNotice(AuthState? auth) {
  if (auth == null) return null;
  if (auth.accountDeleted) return 'Tu cuenta se ha eliminado';
  if (auth.accountDeletionUnconfirmed) {
    // Signing in while the Entra account still exists would create an empty
    // user again (ADR 0007): the deletion of the Entra account takes minutes
    return 'No sabemos si tu cuenta se eliminó. Espera unos minutos antes de '
        'volver a entrar.';
  }
  return null;
}

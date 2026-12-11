import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/auth_state.dart';
import '../core/widgets/error_view.dart';
import '../core/widgets/loading_view.dart';
import '../features/auth/presentation/sign_in_screen.dart';
import '../features/auth/presentation/sign_out_action.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/calendar/presentation/day_screen.dart';
import '../features/calendar/presentation/paint_screen.dart';
import '../features/calendar/presentation/shift_type_form_screen.dart';
import '../features/calendar/presentation/shift_types_screen.dart';
import '../features/errands/presentation/errand_form_screen.dart';
import '../features/errands/presentation/errands_screen.dart';
import '../features/groups/presentation/group_screen.dart';
import '../features/invitations/presentation/pending_invitations_screen.dart';
import '../features/location/presentation/map_screen.dart';
import '../features/me/data/me_dtos.dart';
import '../features/me/data/me_repository.dart';
import '../features/me/presentation/delete_account_action.dart';
import '../features/me/presentation/onboarding_screen.dart';
import 'shell.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

enum _RouterGateState {
  loading,
  signIn,
  error,
  onboarding,
  ready,
}

_RouterGateState _gateStateFor({
  required AsyncValue<AuthState> authState,
  required AsyncValue<MeResponse>? meState,
  required bool hasMeDataForSession,
}) {
  if (authState.isLoading && !authState.hasValue) {
    return _RouterGateState.loading;
  }

  final auth = authState.value;
  if (auth == null || auth.status == AuthStatus.checking) {
    return authState.hasError
        ? _RouterGateState.signIn
        : _RouterGateState.loading;
  }

  if (auth.status != AuthStatus.signedIn) {
    return _RouterGateState.signIn;
  }

  if (meState == null ||
      meState.isReloading ||
      (meState.isLoading && (!meState.hasValue || !hasMeDataForSession))) {
    return _RouterGateState.loading;
  }
  if (meState.hasError && (!meState.hasValue || !hasMeDataForSession)) {
    return _RouterGateState.error;
  }
  final me = meState.value;
  if (me == null || !hasMeDataForSession) {
    return _RouterGateState.loading;
  }
  return me.groups.isEmpty
      ? _RouterGateState.onboarding
      : _RouterGateState.ready;
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ProviderSubscription<AsyncValue<MeResponse>>? meSubscription;
  AsyncValue<MeResponse>? latestMeState;
  var hasMeDataForSession = false;

  var lastGate = _gateStateFor(
    authState: ref.read(authStateProvider),
    meState: null,
    hasMeDataForSession: false,
  );

  void syncGate() {
    final nextGate = _gateStateFor(
      authState: ref.read(authStateProvider),
      meState: latestMeState,
      hasMeDataForSession: hasMeDataForSession,
    );
    if (nextGate != lastGate) {
      lastGate = nextGate;
      refreshNotifier.trigger();
    }
  }

  void ensureMeSubscription(AsyncValue<AuthState> authState) {
    final isSignedIn = authState.value?.isSignedIn ?? false;
    if (isSignedIn) {
      meSubscription ??= ref.listen<AsyncValue<MeResponse>>(
        meProvider,
        (_, next) {
          latestMeState = next;
          if (!next.isLoading && !next.hasError && next.hasValue) {
            hasMeDataForSession = true;
          }
          syncGate();
        },
        fireImmediately: true,
      );
    } else {
      meSubscription?.close();
      meSubscription = null;
      latestMeState = null;
      hasMeDataForSession = false;
    }
  }

  ref.listen<AsyncValue<AuthState>>(
    authStateProvider,
    (_, next) {
      ensureMeSubscription(next);
      syncGate();
    },
    fireImmediately: true,
  );

  ref.onDispose(() {
    meSubscription?.close();
    refreshNotifier.dispose();
  });

  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/loading',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final isSignedIn = authState.value?.isSignedIn ?? false;
      final gate = _gateStateFor(
        authState: authState,
        meState: isSignedIn ? ref.read(meProvider) : null,
        hasMeDataForSession: hasMeDataForSession,
      );
      final location = state.matchedLocation;

      switch (gate) {
        case _RouterGateState.loading:
          return location == '/loading' ? null : '/loading';
        case _RouterGateState.signIn:
          return location == '/sign-in' ? null : '/sign-in';
        case _RouterGateState.error:
          return location == '/error' ? null : '/error';
        case _RouterGateState.onboarding:
          return location == '/onboarding' ? null : '/onboarding';
        case _RouterGateState.ready:
          if (location == '/loading' ||
              location == '/sign-in' ||
              location == '/error' ||
              location == '/onboarding') {
            return '/errands';
          }
          return null;
      }
    },
    routes: [
      GoRoute(
        path: '/loading',
        builder: (context, state) => const Scaffold(
          body: LoadingView(message: 'Cargando tu espacio…'),
        ),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(
        path: '/error',
        builder: (context, state) => const _StartupErrorScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/invitations',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const PendingInvitationsScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/errands',
                builder: (context, state) => const ErrandsScreen(),
                routes: [
                  GoRoute(
                    path: 'new',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => ErrandFormScreen(
                      initialDate: state.uri.queryParameters['date'],
                    ),
                  ),
                  GoRoute(
                    path: ':errandId',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => ErrandFormScreen(
                      // A link to another errand must not reuse this one's
                      // fields.
                      key: ValueKey(state.pathParameters['errandId']),
                      errandId: state.pathParameters['errandId'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/calendar',
                builder: (context, state) => const CalendarScreen(),
                routes: [
                  GoRoute(
                    path: 'day/:date',
                    parentNavigatorKey: _rootNavigatorKey,
                    redirect: (context, state) =>
                        calendarDayFromPath(state.pathParameters['date']) ==
                            null
                        ? '/calendar'
                        : null,
                    pageBuilder: (context, state) => calendarDayPage(state),
                  ),
                  GoRoute(
                    path: 'paint',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const PaintScreen(),
                  ),
                  GoRoute(
                    path: 'shift-types',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const ShiftTypesScreen(),
                    routes: [
                      GoRoute(
                        path: 'new',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: (context, state) =>
                            const ShiftTypeFormScreen(),
                      ),
                      GoRoute(
                        path: ':shiftTypeId',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: (context, state) => ShiftTypeFormScreen(
                          shiftTypeId: state.pathParameters['shiftTypeId'],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/map',
                builder: (context, state) => const MapScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/group',
                builder: (context, state) => const GroupScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

class _StartupErrorScreen extends ConsumerWidget {
  const _StartupErrorScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(meProvider).error ?? 'Error al cargar los datos.';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Peary'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: () => confirmAndSignOut(context, ref),
          ),
          const AccountMenuButton(),
        ],
      ),
      body: ErrorView(
        title: 'No se pudo iniciar',
        error: error,
        onRetry: () => ref.read(meProvider.notifier).refresh(),
      ),
    );
  }
}

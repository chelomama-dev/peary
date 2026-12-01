import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/auth_state.dart';
import '../core/push/push_messaging.dart';
import '../core/push/push_registration.dart';
import '../core/push/push_store.dart';
import '../core/push/push_target.dart';
import '../core/widgets/unsaved_changes_guard.dart';
import '../features/calendar/data/calendar_providers.dart';
import '../features/groups/data/groups_repository.dart';
import '../features/me/data/me_dtos.dart';
import '../features/me/data/me_repository.dart';
import '../features/tasks/data/tasks_repository.dart';

/// Screens the router holds the user on until the app is ready for a link.
const _gateLocations = {'', '/loading', '/sign-in', '/error', '/onboarding'};

/// Connects push notifications to the app: registers the phone with the
/// session, shows what arrives while the app is open and opens what was tapped.
class PushHost extends ConsumerStatefulWidget {
  const PushHost({
    super.key,
    required this.router,
    required this.messengerKey,
    required this.child,
  });

  final GoRouter router;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  ConsumerState<PushHost> createState() => _PushHostState();
}

class _PushHostState extends ConsumerState<PushHost> {
  final _subscriptions = <StreamSubscription<PushMessage>>[];
  ProviderSubscription<AsyncValue<MeResponse>>? _meSubscription;
  AppLifecycleListener? _lifecycleListener;

  /// A tap waiting for the app to be ready.
  PushTarget? _pending;

  /// Counts the ended sessions, so nothing started in one finishes in another.
  int _session = 0;
  bool _opening = false;

  PushRegistration get _registration => ref.read(pushRegistrationProvider);

  AuthStatus? get _authStatus => ref.read(authStateProvider).value?.status;

  /// Nobody is signed in, or it could not be read who is.
  bool get _hasNoSession {
    final auth = ref.read(authStateProvider);
    return switch (auth.value?.status) {
      AuthStatus.signedOut || AuthStatus.unconfigured => true,
      null => auth.hasError,
      _ => false,
    };
  }

  @override
  void initState() {
    super.initState();
    final messaging = ref.read(pushMessagingProvider);
    if (messaging.platform == null) return;

    _subscriptions
      ..add(messaging.onForegroundMessage.listen(_onForeground))
      ..add(messaging.onMessageOpened.listen(_onBackgroundTap));
    widget.router.routerDelegate.addListener(_openPendingSoon);
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        // A token that could not be deleted offline.
        if (_authStatus == AuthStatus.signedOut) _registration.release();
      },
    );
    ref.listenManual(authStateProvider, _onAuth, fireImmediately: true);
    unawaited(_takeInitialMessage(messaging));
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    widget.router.routerDelegate.removeListener(_openPendingSoon);
    _lifecycleListener?.dispose();
    super.dispose();
  }

  Future<void> _takeInitialMessage(PushMessaging messaging) async {
    final session = _session;
    try {
      final message = await messaging.takeInitialMessage();
      if (message == null) return;
      final id = message.id;
      if (id != null && !await _claimInitialTap(id)) return;
      if (mounted && session == _session) _onTap(message);
    } on Object catch (error) {
      debugPrint('Push initial message failed: ${error.runtimeType}');
    }
  }

  Future<bool> _claimInitialTap(String id) async {
    try {
      return await ref.read(pushStoreProvider).claimInitialTap(id);
    } on Object catch (error) {
      // Opening it twice is better than never.
      debugPrint('Push tap not claimed: ${error.runtimeType}');
      return true;
    }
  }

  void _onAuth(AsyncValue<AuthState>? previous, AsyncValue<AuthState> next) {
    final status = next.value?.status;
    if (status == AuthStatus.signedIn) {
      if (previous?.value?.status == AuthStatus.signedOut) {
        // What came in since the sign-out was for the previous user.
        unawaited(_registration.clearNotifications());
      } else if (previous != null && previous.hasError && !previous.isLoading) {
        // Nor is it known whose session the unreadable one was.
        unawaited(_registration.release());
      }
      // Only now: listening while signed out would call /api/me.
      _meSubscription ??= ref.listenManual(
        meProvider,
        (_, me) => _onMe(me),
        fireImmediately: true,
      );
      return;
    }
    _meSubscription?.close();
    _meSubscription = null;
    if (!_hasNoSession) return;

    if (previous?.value?.status == AuthStatus.signedIn) {
      widget.messengerKey.currentState?.clearSnackBars();
    }
    // Always drop any pending tap when signed out so a different user who signs
    // in next cannot open the previous user's notification.
    _session++;
    _pending = null;
    if (status != AuthStatus.signedOut) return;
    unawaited(_registration.release());
  }

  void _onMe(AsyncValue<MeResponse> me) {
    if (me.isLoading || me.hasError || !me.hasValue) return;
    unawaited(_registration.register());
    _openPendingSoon();
  }

  void _onForeground(PushMessage message) {
    if (!mounted || _authStatus != AuthStatus.signedIn) return;
    final target = PushTarget.fromData(message.data);
    // Only the open group is on screen. Before the app is ready there is none.
    final groupId = ref.read(currentGroupIdProvider);
    if ((message.data['groupId'] ?? groupId) == groupId) {
      switch (target) {
        case TaskPushTarget(:final taskId):
          unawaited(ref.read(tasksListProvider.notifier).refresh());
          ref.invalidate(taskDetailProvider(taskId));
          ref.invalidate(calendarMonthProvider);
        case EventPushTarget(:final groupId, :final eventId):
          ref.invalidate(calendarMonthProvider);
          ref.invalidate(
            eventDetailProvider((groupId: groupId, eventId: eventId)),
          );
        case null:
          unawaited(ref.read(tasksListProvider.notifier).refresh());
      }
    }
    final text = [message.title, message.body].nonNulls.join('\n');
    if (text.isEmpty) return;
    widget.messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 8),
          // With an action it would otherwise stay until dismissed.
          persist: false,
          action: target == null
              ? null
              : SnackBarAction(label: 'Ver', onPressed: () => _onTap(message)),
        ),
      );
  }

  void _onBackgroundTap(PushMessage message) {
    if (message.id case final id?) {
      unawaited(
        ref.read(pushStoreProvider).rememberTap(id).catchError((Object error) {
          debugPrint('Push tap not remembered: ${error.runtimeType}');
        }),
      );
    }
    _onTap(message);
  }

  void _onTap(PushMessage message) {
    if (_hasNoSession) return;
    final target = PushTarget.fromData(message.data);
    if (target == null) return;
    _pending = target;
    _openPendingSoon();
  }

  bool get _isReady {
    if (_authStatus != AuthStatus.signedIn) return false;
    final me = ref.read(meProvider);
    if (me.value?.groups.isEmpty ?? true) return false;
    final location = widget.router.routerDelegate.currentConfiguration.uri.path;
    return !_gateLocations.contains(location);
  }

  /// Not inline: this runs from router and provider notifications, where
  /// navigating is not allowed.
  void _openPendingSoon() {
    if (_pending != null) scheduleMicrotask(_openPending);
  }

  Future<void> _openPending() async {
    if (!mounted || _opening || _pending == null || !_isReady) return;
    _opening = true;
    try {
      while (mounted && _pending != null && _isReady) {
        final target = _pending!;
        _pending = null;
        await _open(target);
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _open(PushTarget target) async {
    bool isMember() =>
        ref
            .read(meProvider)
            .value
            ?.groups
            .any((g) => g.groupId == target.groupId) ??
        false;

    final session = _session;
    // The group may have been joined since /api/me was last read.
    if (!isMember()) await ref.read(meProvider.notifier).refresh();
    if (!mounted || session != _session || !_isReady) return;

    final guard = ref.read(unsavedChangesGuardProvider);
    final saved = await guard.settled();
    if (!mounted || session != _session || !_isReady) return;
    if (!saved) {
      // Staying there: nor what was tapped meanwhile.
      _pending = null;
      return;
    }
    if (guard.hasUnsavedChanges) {
      final navigatorContext =
          widget.router.routerDelegate.navigatorKey.currentContext;
      if (navigatorContext != null && navigatorContext.mounted) {
        final discarded = await confirmDiscardChanges(navigatorContext);
        if (!mounted || session != _session || !_isReady) return;
        if (!discarded) {
          _pending = null;
          return;
        }
        guard.discardAll();
      }
    }

    if (isMember()) {
      ref.read(selectedGroupIdProvider.notifier).select(target.groupId);
    }
    // Not a member any more: the screen shows its own "not found" state.
    switch (target) {
      case TaskPushTarget(:final taskId):
        ref.invalidate(taskDetailProvider(taskId));
        widget.router.go(target.location);
      case EventPushTarget(:final groupId, :final eventId):
        ref.invalidate(
          eventDetailProvider((groupId: groupId, eventId: eventId)),
        );
        // The event route stands alone: the calendar goes underneath.
        widget.router.go('/calendar');
        unawaited(widget.router.push(target.location));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/auth_state.dart';
import '../core/push/push_messaging.dart';
import '../core/push/push_registration.dart';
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

  @override
  void initState() {
    super.initState();
    final messaging = ref.read(pushMessagingProvider);
    if (messaging.platform == null) return;

    _subscriptions
      ..add(messaging.onForegroundMessage.listen(_onForeground))
      ..add(messaging.onMessageOpened.listen(_onTap));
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
    try {
      final message = await messaging.takeInitialMessage();
      if (mounted && message != null) _onTap(message);
    } on Object catch (error) {
      debugPrint('Push initial message failed: ${error.runtimeType}');
    }
  }

  void _onAuth(AsyncValue<AuthState>? previous, AsyncValue<AuthState> next) {
    final status = next.value?.status;
    if (status == AuthStatus.signedIn) {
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
    if (status != AuthStatus.signedOut) return;

    if (previous?.value?.status == AuthStatus.signedIn) {
      _session++;
      widget.messengerKey.currentState?.clearSnackBars();
    }
    // Always drop any pending tap when signed out so a different user who signs
    // in next cannot open the previous user's notification.
    _pending = null;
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
    if (_isReady) {
      switch (target) {
        case TaskPushTarget(:final taskId):
          unawaited(ref.read(tasksListProvider.notifier).refresh());
          ref.invalidate(taskDetailProvider(taskId));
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

  void _onTap(PushMessage message) {
    if (_authStatus == AuthStatus.signedOut ||
        _authStatus == AuthStatus.unconfigured) {
      return;
    }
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
    var skipUnsavedPrompt = false;
    try {
      while (mounted && _pending != null && _isReady) {
        final target = _pending!;
        _pending = null;
        final discarded = await _open(
          target,
          skipUnsavedPrompt: skipUnsavedPrompt,
        );
        if (discarded) skipUnsavedPrompt = true;
      }
    } finally {
      _opening = false;
    }
  }

  /// Opens [target], returning `true` when the user confirmed discarding an
  /// open dirty form so a tap queued behind the dialog does not prompt again.
  Future<bool> _open(
    PushTarget target, {
    required bool skipUnsavedPrompt,
  }) async {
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
    if (!mounted || session != _session || !_isReady) return false;

    var discarded = skipUnsavedPrompt;
    if (!skipUnsavedPrompt &&
        ref.read(unsavedChangesGuardProvider).hasUnsavedChanges) {
      final navigatorContext =
          widget.router.routerDelegate.navigatorKey.currentContext;
      if (navigatorContext != null && navigatorContext.mounted) {
        discarded = await confirmDiscardChanges(navigatorContext);
        if (!discarded || !mounted || session != _session || !_isReady) {
          return false;
        }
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
    return discarded;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

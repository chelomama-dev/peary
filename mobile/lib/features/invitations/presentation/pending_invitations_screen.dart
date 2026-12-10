import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/widgets/empty_view.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../me/data/me_dtos.dart';
import '../../me/data/me_repository.dart';
import '../data/invitation_dtos.dart';
import 'pending_invitation_card.dart';

/// Screen showing the signed-in user's pending invitations (from `GET /api/me`).
class PendingInvitationsScreen extends ConsumerStatefulWidget {
  const PendingInvitationsScreen({super.key});

  @override
  ConsumerState<PendingInvitationsScreen> createState() =>
      _PendingInvitationsScreenState();
}

class _PendingInvitationsScreenState
    extends ConsumerState<PendingInvitationsScreen> {
  String? _busyInvitationId;

  Future<void> _refresh() async {
    final error = await ref.read(meProvider.notifier).refresh();
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
  }

  Future<void> _acceptInvitation(PendingInvitation invitation) async {
    setState(() => _busyInvitationId = invitation.invitationId);
    try {
      await ref
          .read(meProvider.notifier)
          .acceptInvitation(invitation.invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Te has unido a "${invitation.group.name}".'),
        ),
      );
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/errands');
        }
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(invitationActionErrorMessage(error))),
      );
    } finally {
      if (mounted) {
        setState(() => _busyInvitationId = null);
      }
    }
  }

  Future<void> _declineInvitation(PendingInvitation invitation) async {
    setState(() => _busyInvitationId = invitation.invitationId);
    try {
      await ref
          .read(meProvider.notifier)
          .declineInvitation(invitation.invitationId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invitación a "${invitation.group.name}" rechazada.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(invitationActionErrorMessage(error))),
      );
    } finally {
      if (mounted) {
        setState(() => _busyInvitationId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final meAsync = ref.watch(meProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Invitaciones pendientes')),
      body: meAsync.when(
        skipError: true,
        loading: () => const LoadingView(message: 'Cargando invitaciones…'),
        error: (error, _) => ErrorView(
          error: error,
          onRetry: () => ref.read(meProvider.notifier).refresh(),
        ),
        data: (me) {
          if (me.invitations.isEmpty) {
            final email = me.email?.trim();
            final emptyMessage = email != null && email.isNotEmpty
                ? 'Cuando alguien te invite a un grupo con tu correo ($email), aparecerá aquí.'
                : 'Cuando alguien te invite a un grupo con tu correo electrónico, aparecerá aquí.';
            return RefreshIndicator(
              onRefresh: _refresh,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: EmptyView(
                        icon: Icons.mail_outline,
                        title: 'No tienes invitaciones pendientes',
                        message: emptyMessage,
                      ),
                    ),
                  );
                },
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: me.invitations.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final invitation = me.invitations[index];
                return PendingInvitationCard(
                  invitation: invitation,
                  busy: _busyInvitationId == invitation.invitationId,
                  onAccept: () => _acceptInvitation(invitation),
                  onDecline: () => _declineInvitation(invitation),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
